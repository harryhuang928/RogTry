extends RefCounted
## Read-only postprocessing. Sequence order is evidence, never proof of causation.
const OUTPUT := "res://.godot/milestone-20261202/pacing-integration/"
const BASELINE := "res://.godot/milestone-20261201/pacing/baseline.json"
const BASELINE_SHA256 := "7e7f7fa2cff692e7b49984a608673aeab7242fe2cf09ca96ef986f802611e10a"
const INTEGRATED_V1 := OUTPUT + "integrated.json"
const INTEGRATED_V1_SHA256 := "99067a115f644ab70ff88f45eea4573007dec8940c9816905fa2b22decaa6394"

static func is_frozen_label(label: String) -> bool:
	return label in ["baseline", "integrated"] or (label.begins_with("calibrated-") and FileAccess.file_exists(OUTPUT + label + ".json"))

static func optional_document(path: String) -> Dictionary:
	if not FileAccess.file_exists(path): return {"status": "missing", "path": path, "data": {}}
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path)) != OK or not parser.data is Dictionary:
		return {"status": "invalid", "path": path, "data": {}}
	return {"status": "available", "path": path, "sha256": FileAccess.get_sha256(path), "data": parser.data}

static func moment(event: Dictionary) -> Dictionary:
	return {"sequence": event.get("sequence"), "round": event.get("round"), "action": event.get("action"),
		"type": event.get("type"), "actor": event.get("actor", event.get("owner", event.get("entity"))),
		"target": event.get("target"), "keyword": event.get("keyword"), "applied": event.get("applied")}

static func hp_loss(event: Dictionary) -> int:
	var result := 0
	for hit: Dictionary in event.get("targets", []): result += int(hit.get("hp_lost", 0))
	return result

static func relation(counter: Dictionary, activation: Variant) -> String:
	if activation == null: return "mechanism_not_observed"
	if counter.sequence == activation.sequence: return "same_event"
	return "before_mechanism" if int(counter.sequence) < int(activation.sequence) else "after_mechanism"

static func analyze_battle(row: Dictionary) -> Dictionary:
	var result := {"schema": "battle-mechanisms-v1", "mechanisms": [], "counter_events": [],
		"manifest_status": "recorded" if row.has("encounter_manifest") else "not_recorded",
		"causal_counter_success": null}
	var events: Array = row.get("events", [])
	var manifest: Dictionary = row.get("encounter_manifest", {})
	var teams := {}
	for unit: Dictionary in row.get("combatants", []): teams[String(unit.entity)] = String(unit.team)
	# Older baseline reports have survivor identities but not mechanism manifests.
	for unit: Dictionary in row.get("survivors", []): teams[String(unit.id)] = String(unit.team)
	for unit: Dictionary in manifest.get("mechanisms", []):
		var record := {"entity": unit.entity, "category": unit.category, "first_attempt": null,
			"first_activation": null, "first_observed_payoff": null, "death": null,
			"damage_hp_lost": 0, "healing_actual": 0, "healing_requested": 0, "immunity_consumed": 0,
			"killed_before_activation": false, "activation_status": "not_observed", "counter_relations": []}
		for event: Dictionary in events:
			var kind := String(event.type)
			var actor := String(event.get("actor", event.get("owner", "")))
			if kind == "unit_died" and String(event.get("entity")) == String(unit.entity) and record.death == null:
				record.death = moment(event)
			if actor != String(unit.entity): continue
			if kind in ["attack", "skill"] and event.get("ultimate", false) and record.first_attempt == null:
				record.first_attempt = moment(event)
			var activated := false
			var payoff := false
			if unit.category == "damage" and kind == "attack" and event.get("ultimate", false):
				activated = true
				var amount := hp_loss(event)
				record.damage_hp_lost += amount
				payoff = amount > 0
			elif unit.category == "heal" and kind == "keyword_effect" and event.get("keyword") == "heal":
				if record.first_attempt == null: record.first_attempt = moment(event)
				activated = bool(event.get("applied", false))
				record.healing_requested += int(event.get("requested", 0))
				record.healing_actual += int(event.get("actual", 0))
				payoff = int(event.get("actual", 0)) > 0
			elif unit.category == "ward":
				if kind == "keyword_effect" and event.get("keyword") == "shared_ward" and record.first_attempt == null: record.first_attempt = moment(event)
				activated = kind == "keyword_effect" and event.get("keyword") == "shared_ward" and bool(event.get("applied", false))
				if kind == "immunity_consumed" and event.get("shared", false):
					record.immunity_consumed += 1
					payoff = true
			if activated and record.first_activation == null: record.first_activation = moment(event)
			if payoff and record.first_observed_payoff == null: record.first_observed_payoff = moment(event)
		if record.first_activation != null:
			record.activation_status = "activated_with_payoff" if record.first_observed_payoff != null else "activated_without_observed_payoff"
			if record.death != null: record.killed_before_activation = int(record.death.sequence) < int(record.first_activation.sequence)
		elif record.death != null:
			record.killed_before_activation = true
			record.activation_status = "killed_before_activation"
		else: record.activation_status = "battle_ended_without_activation"
		result.mechanisms.append(record)
	for event: Dictionary in events:
		var actor := String(event.get("actor", event.get("owner", "")))
		if teams.get(actor, "") != "ally": continue
		var kind := String(event.type)
		var category := ""
		if kind in ["control_applied", "control_blocked"]: category = kind
		elif kind == "keyword_effect" and String(event.get("keyword", "")) in ["healing_block", "cleanse", "ward", "shared_ward", "heal", "immunity_pierce", "ultimate_seal"]:
			category = String(event.keyword)
		elif kind in ["attack", "skill"] and event.get("source") == "extra": category = "extra_action"
		elif kind == "immunity_consumed": category = "ally_protection_consumed"
		if category.is_empty(): continue
		var counter := moment(event)
		counter["category"] = category
		counter["actual"] = event.get("actual")
		counter["note"] = "Observed event; may target another unit and does not prove causal prevention."
		result.counter_events.append(counter)
	for mechanism: Dictionary in result.mechanisms:
		for counter: Dictionary in result.counter_events:
			mechanism.counter_relations.append({"counter": counter, "relative_to_activation": relation(counter, mechanism.first_activation),
				"targets_mechanism": counter.get("target") != null and String(counter.target) == String(mechanism.entity),
				"before_death": mechanism.death == null or int(counter.sequence) < int(mechanism.death.sequence)})
	return result

static func item_at(items: Dictionary, uid: Variant) -> Dictionary:
	return items.get(uid, items.get(str(uid), items.get(int(uid), {})))

static func complete(item: Dictionary) -> bool:
	return bool(item.get("completed", false)) or int(item.get("layers", 0)) >= 6

static func lifecycle(run: Dictionary) -> Array:
	var result: Array = []
	for uid: Variant in run.get("end", {}).get("equipment", {}):
		var final: Dictionary = item_at(run.end.equipment, uid)
		var id := String(final.definition)
		if not id.begins_with("G") and not id.begins_with("T"): continue
		var record := {"uid": uid, "definition": id, "acquired_at": null, "first_growth_at": null,
			"completed_at": null, "first_post_completion_deployment": null,
			"first_post_completion_relevant_event": null, "first_actual_benefit": null,
			"benefit_status": "not_completed", "progress_timeline": [],
			"attribution_limit": "Deployment and relevant actions are observed; marginal damage/healing/survival from reward stats is not attributable from current event logs."}
		for shop: Dictionary in run.get("shops", []):
			if record.acquired_at == null and not item_at(shop.get("after", {}).get("equipment", {}), uid).is_empty(): record.acquired_at = shop.at
		for row: Dictionary in run.get("battles", []):
			var before := item_at(row.before.equipment, uid)
			var after := item_at(row.after.equipment, uid)
			if after.is_empty(): continue
			record.progress_timeline.append({"at": row.at, "before": before, "after": after})
			if int(after.get("layers", 0)) > int(before.get("layers", 0)) and record.first_growth_at == null: record.first_growth_at = row.at
			if complete(after) and record.completed_at == null: record.completed_at = row.at
			# Victory reward is applied only after the battle; never credit its own completing battle.
			if not complete(before) or int(before.get("owner", -1)) < 0: continue
			var entity := ""
			for hero: Dictionary in row.before.roster:
				if int(hero.index) == int(before.owner): entity = "ally:%d" % int(hero.slot)
			if entity.is_empty(): continue
			if record.first_post_completion_deployment == null: record.first_post_completion_deployment = row.at
			record.benefit_status = "deployed_after_completion_marginal_benefit_unmeasured"
			if record.first_post_completion_relevant_event != null: continue
			for event: Dictionary in row.events:
				var relevant := false
				if event.type in ["attack", "skill"] and String(event.get("actor")) == entity:
					relevant = id in ["G01", "G02", "T01", "T02"]
				if event.type == "attack" and id in ["G03", "T03"]:
					for hit: Dictionary in event.get("targets", []):
						if String(hit.target) == entity and int(hit.get("hp_lost", 0)) > 0: relevant = true
				if relevant:
					record.first_post_completion_relevant_event = {"at": row.at, "event": moment(event)}
					break
		if record.completed_at != null and record.first_post_completion_deployment == null: record.benefit_status = "completed_without_later_deployment"
		result.append(record)
	return result

static func annotate_run(run: Dictionary) -> void:
	for row: Dictionary in run.get("battles", []): row["mechanism_analysis"] = analyze_battle(row)
	run["equipment_lifecycle"] = lifecycle(run)

static func summarize(report: Dictionary) -> Dictionary:
	var result := {"runs": report.get("runs", []).size(), "policies": {}, "mechanisms": {}, "equipment": {},
		"coverage_missing": [], "native_playback_seconds": null}
	for run: Dictionary in report.get("runs", []):
		if not result.policies.has(run.policy): result.policies[run.policy] = {"won": 0, "lost": 0, "battles": 0, "rounds": 0, "actual_actions": 0, "spending": {}}
		var policy: Dictionary = result.policies[run.policy]
		policy[String(run.phase)] = int(policy.get(String(run.phase), 0)) + 1
		for category: String in run.spending: policy.spending[category] = int(policy.spending.get(category, 0)) + int(run.spending[category])
		for row: Dictionary in run.battles:
			policy.battles += 1
			policy.rounds += int(row.rounds)
			policy.actual_actions += int(row.counts.actual_actions)
			for mechanism: Dictionary in row.get("mechanism_analysis", {}).get("mechanisms", []):
				if not result.mechanisms.has(mechanism.category): result.mechanisms[mechanism.category] = {}
				var bucket: Dictionary = result.mechanisms[mechanism.category]
				bucket[mechanism.activation_status] = int(bucket.get(mechanism.activation_status, 0)) + 1
		for equipment: Dictionary in run.get("equipment_lifecycle", []):
			result.equipment[equipment.benefit_status] = int(result.equipment.get(equipment.benefit_status, 0)) + 1
	for category: String in ["damage", "heal", "ward"]:
		if not result.mechanisms.has(category): result.coverage_missing.append(category)
	return result

static func compare(baseline: Dictionary, integrated: Dictionary, reference_path: String = BASELINE) -> Dictionary:
	var result := {"baseline_config": baseline.get("config_version"), "integrated_config": integrated.get("config_version"),
		"reference_path": reference_path, "baseline_sha256": FileAccess.get_sha256(reference_path), "pairs": [], "missing_pairs": [],
		"baseline_summary": summarize(baseline), "integrated_summary": summarize(integrated),
		"note": "Paired by seed/policy. Changed pool may change encounters, income and terminal route length; differences are not isolated causal effects."}
	for current: Dictionary in integrated.get("runs", []):
		var previous := {}
		for candidate: Dictionary in baseline.get("runs", []):
			if candidate.seed == current.seed and candidate.policy == current.policy: previous = candidate; break
		if previous.is_empty(): result.missing_pairs.append([current.seed, current.policy]); continue
		var spending_delta := {}
		for category: String in current.spending: spending_delta[category] = int(current.spending[category]) - int(previous.spending[category])
		var nodes := {}
		for battle: Dictionary in previous.battles:
			nodes[String(battle.at.node)] = {"node": battle.at.node, "before_encounter": battle.encounter,
				"before_rounds": battle.rounds, "before_actions": battle.counts.actual_actions,
				"before_mechanisms": battle.get("mechanism_analysis", {}).get("mechanisms", []),
				"after_encounter": null, "after_rounds": null, "after_actions": null, "after_mechanisms": null}
		for battle: Dictionary in current.battles:
			var node := String(battle.at.node)
			if not nodes.has(node): nodes[node] = {"node": node, "before_encounter": null, "before_rounds": null, "before_actions": null, "before_mechanisms": null}
			nodes[node].after_encounter = battle.encounter
			nodes[node].after_rounds = battle.rounds
			nodes[node].after_actions = battle.counts.actual_actions
			nodes[node].after_mechanisms = battle.get("mechanism_analysis", {}).get("mechanisms", [])
		result.pairs.append({"seed": current.seed, "policy": current.policy, "before_phase": previous.phase, "after_phase": current.phase,
			"before_battles": previous.battles.size(), "after_battles": current.battles.size(), "spending_delta": spending_delta,
			"battle_pairs": nodes.values(), "before_income": previous.income_excluding_opening, "after_income": current.income_excluding_opening,
			"before_boss": previous.boss_entry, "after_boss": current.boss_entry,
			"before_equipment_lifecycle": previous.get("equipment_lifecycle", lifecycle(previous)),
			"after_equipment_lifecycle": current.get("equipment_lifecycle", lifecycle(current)),
			"before_milestones": previous.milestones, "after_milestones": current.milestones})
	return result
