extends RefCounted
## P1: real supply only. All mutations go through production purchase/flow APIs.
const SCENE = preload("res://scenes/run/adventure.tscn")
const FLOW = preload("res://scripts/run/run_flow_state.gd")
const SHOP = preload("res://scripts/run/recruitment_shop.gd")
const ACT = preload("res://data/run/first_act.tres")
const INTEGRATION = preload("res://scripts/analysis/first_act_integration_report.gd")
const THREAT_INFO = preload("res://scripts/run/public_threat_info.gd")
const OUTPUT := "res://.godot/milestone-20261201/pacing/"
const POLICIES := ["recruitment", "equipment", "public_threat"]
var errors: Array[String] = []

func require(value: bool, message: String) -> bool:
	if not value:
		errors.append(message)
		push_error(message)
	return value

static func sources(path: String, result: Dictionary) -> void:
	for filename in DirAccess.get_files_at(path):
		if filename.get_extension() in ["gd", "tres", "json", "tscn"]:
			result[path + "/" + filename] = FileAccess.get_sha256(path + "/" + filename)
	for folder in DirAccess.get_directories_at(path): sources(path + "/" + folder, result)

static func fingerprint() -> Dictionary:
	var result := {}
	for path in ["res://data", "res://scripts/battle", "res://scripts/run", "res://scripts/ui", "res://scripts/units", "res://scripts/skills", "res://scripts/equipment", "res://scenes/run", "res://scenes/battle"]: sources(path, result)
	for path in ["res://scripts/analysis/first_act_strategy_report.gd", "res://scripts/analysis/first_act_integration_report.gd", "res://tests/run_first_act_strategy_tests.gd"]: result[path] = FileAccess.get_sha256(path)
	return result

static func save(value: Dictionary, filename: String, directory: String = INTEGRATION.OUTPUT) -> Error:
	var status := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	if status != OK: return status
	var file := FileAccess.open(directory + filename, FileAccess.WRITE)
	if file == null: return FileAccess.get_open_error()
	file.store_string(JSON.stringify(value, "\t", true))
	return OK

static func mark(flow: RunFlowState) -> Dictionary:
	return {"node": flow.current_node_id, "row": flow.inspect_node(flow.current_node_id).row,
		"visit": flow.visit_id, "gold": flow.shop.gold}

static func snapshot(flow: RunFlowState) -> Dictionary:
	var roster: Array = []
	var grades := {"C": 0, "B": 0, "A": 0, "S": 0}
	for slot: int in flow.player_layout:
		var index: int = flow.player_layout[slot]
		var record: Dictionary = flow.shop.owned[index]
		var unit := SHOP.make_recruit(FLOW.STARTER_ROSTER.characters[index], record, &"report")
		flow.shop.equipment.apply_to(unit, index)
		var stats := {}
		for key in ["max_hp", "physical_attack", "magic_attack", "physical_defense", "magic_defense", "speed"]: stats[key] = unit.get_stats().get(key)
		var grade: String = SHOP.GRADES[int(record.grade)]
		grades[grade] += 1
		roster.append({"index": index, "id": unit.definition_id, "name": unit.display_name, "slot": slot,
			"grade": grade, "route": record.route, "tier": record.tier, "stats_with_equipment_before_entry": stats})
	return {"roster": roster, "grades": grades, "owned": flow.shop.owned.duplicate(true),
		"equipment": flow.shop.equipment.snapshot(), "gold": flow.shop.gold}

static func kinds(unit: RunUnit) -> Array[String]:
	var result: Array[String] = []
	for binding: SkillBinding in unit.get_bindings():
		var kind := String(binding.effect.kind)
		if kind not in result: result.append(kind)
	return result

static func public_threat(flow: RunFlowState, seed_index: int) -> Dictionary:
	# Read only the publicly known next node on the fixed route. Never resolve a question mark.
	var children: Array[StringName] = THREAT_INFO.next_nodes(flow)
	var result := {"node": null, "known": false, "kinds": [], "enemy_count": 0, "physical": 0.0, "magical": 0.0}
	if children.is_empty(): return result
	var node := flow.inspect_node(children[seed_index % children.size()])
	result.node = node.id
	if node.map_type == &"unknown": return result
	var encounter: EncounterDefinition = THREAT_INFO.encounter_for(node)
	if encounter == null: return result
	result.known = true
	result.enemy_count = encounter.enemy_characters.size()
	for tag: StringName in encounter.tags:
		if String(tag) not in result.kinds: result.kinds.append(String(tag))
	for definition: CharacterDefinition in encounter.enemy_characters:
		var unit := RunUnit.create(definition, &"public_preview")
		for kind in kinds(unit):
			if kind not in result.kinds: result.kinds.append(kind)
		result.physical += definition.base_stats.physical_attack * encounter.attack_multiplier
		result.magical += definition.base_stats.magic_attack * encounter.attack_multiplier
	return result

static func counter_score(unit: RunUnit, threat: Dictionary) -> float:
	if not threat.known: return 0.0
	var effects := kinds(unit)
	var score := 0.0
	if "heal" in threat.kinds and "healing_block" in effects: score += 35
	# Follow-up damage stays in the same attack and cannot consume another ward charge.
	if ("shared_ward" in threat.kinds or "ward" in threat.kinds) and ("extra" in effects or "relay" in effects): score += 25
	if "stun" in threat.kinds and "cleanse" in effects: score += 25
	if "damage" in threat.kinds and ("shared_ward" in effects or "heal" in effects or "stun" in effects): score += 20
	return score

static func item_value(values: Dictionary, unit: RunUnit, threat: Dictionary, reactive: bool) -> float:
	var stats := unit.get_stats()
	var magic := stats.magic_attack > stats.physical_attack
	var score := 0.0
	for key: String in values:
		var amount := float(values[key])
		match key:
			"pa": score += amount / maxf(1, stats.physical_attack) if not magic else 0.0
			"ma": score += amount / maxf(1, stats.magic_attack) if magic else 0.0
			"hp": score += amount / stats.max_hp * 0.6
			"pd", "md":
				var relevant: bool = (key == "pd") == (float(threat.physical) >= float(threat.magical))
				score += amount / stats.max_hp * (1.2 if reactive and threat.known and relevant else 0.4)
			_: score += amount / 100.0 * 0.5
	return score

static func equipment_choice(flow: RunFlowState, definition: EquipmentDefinition, threat: Dictionary, reactive: bool) -> Dictionary:
	var best := {"gain": 0.04, "owner": -1, "slot": -1}
	for index: int in flow.player_layout.values():
		var unit := SHOP.make_recruit(FLOW.STARTER_ROSTER.characters[index], flow.shop.owned[index], &"equipment_policy")
		for slot in range(3):
			var old := 0.0
			for record: Dictionary in flow.shop.equipment.instances.values():
				if int(record.owner) == index and int(record.slot) == slot:
					old = item_value(flow.shop.equipment.catalog[record.definition].values(record), unit, threat, reactive)
			var gain := item_value(definition.values({}), unit, threat, reactive) - old
			if gain > float(best.gain): best = {"gain": gain, "owner": index, "slot": slot}
	return best

func consume_shop(flow: RunFlowState, policy: String, seed_index: int, report: Dictionary) -> void:
	var threat := public_threat(flow, seed_index)
	var visit := {"at": mark(flow), "threat": threat, "decisions": [], "skipped": {"unaffordable": 0, "team_limit": 0, "low_equipment_gain": 0}}
	# Only the final boss has no remaining combat; intermediate shops fund later acts.
	if flow.current_room_type() == &"boss" and not flow.has_next_act():
		visit["reason"] = "post_boss_no_remaining_combat"
		report.shops.append(visit)
		return
	for step in range(30):
		var choice := {"score": -INF, "kind": "none"}
		var supply := {"characters": flow.shop.offers.duplicate(true), "equipment": flow.shop.equipment_offers.duplicate(), "gold": flow.shop.gold}
		var count := flow.player_layout.size()
		for slot in range(flow.shop.offers.size()):
			var quote := flow.shop.quote(slot)
			if quote.is_empty(): continue
			if int(quote.price) > flow.shop.gold:
				visit.skipped.unaffordable += 1
				continue
			var index := int(quote.index)
			var existing := flow.shop.owned.has(index)
			var definition: CharacterDefinition = FLOW.STARTER_ROSTER.characters[index]
			var medium := definition.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM
			var has_medium := false
			for owned: int in flow.shop.owned:
				if FLOW.STARTER_ROSTER.characters[owned].profession == CharacterDefinition.Profession.SPIRIT_MEDIUM: has_medium = true
			if not existing and (count >= 5 or (medium and has_medium)):
				visit.skipped.team_limit += 1
				continue
			var score := 100.0 - float(quote.price) * 0.3 if count < 3 and not existing else 45.0 if not existing else 38.0
			if policy == "equipment" and count >= 3: score -= 20
			if int(quote.target_grade) == 3: score -= 22
			if definition.build_path.is_empty() and existing: continue
			# Strictly prefer every eligible recruit/promotion over equipment in this arm.
			if policy == "recruitment": score += 100
			var route := "A" if quote.needs_route else String(quote.route)
			if policy == "public_threat":
				var best_counter := -1.0
				for option: String in ["A", "B"] if quote.needs_route else [route]:
					var unit := SHOP.make_recruit(definition, {"grade": quote.target_grade, "route": option, "tier": mini(2, int(quote.target_grade)) if not option.is_empty() else 0}, &"policy")
					var bonus := counter_score(unit, threat)
					if bonus > best_counter:
						best_counter = bonus
						route = option
				score += best_counter
			if score > float(choice.score): choice = {"kind": "character", "score": score, "slot": slot, "quote": quote, "route": route}
		if count >= 3:
			for slot in range(flow.shop.equipment_offers.size()):
				var definition: EquipmentDefinition = flow.shop.equipment.catalog.get(flow.shop.equipment_offers[slot])
				if definition == null: continue
				if definition.price > flow.shop.gold:
					visit.skipped.unaffordable += 1
					continue
				var fit := equipment_choice(flow, definition, threat, policy == "public_threat")
				if int(fit.owner) < 0:
					visit.skipped.low_equipment_gain += 1
					continue
				var score := 20.0 + minf(25, float(fit.gain) * 30) - definition.price * 0.1
				if policy == "equipment": score += 25
				if score > float(choice.score): choice = {"kind": "equipment", "score": score, "slot": slot, "definition": String(definition.id), "fit": fit, "price": definition.price}
		if choice.kind == "character":
			var quote: Dictionary = choice.quote
			var category := "recruitment" if quote.kind == "招募" else "promotion" if quote.kind == "晋升" else "replacement"
			if not require(flow.buy_character(choice.slot, flow.shop.revision, flow.run_id, StringName(choice.route) if quote.needs_route else &""), "Real character purchase failed"): break
			report.spending[category] += int(quote.price)
			if int(quote.target_grade) > 0 and report.milestones.first_above_c == null: report.milestones.first_above_c = mark(flow)
			if category == "promotion" and report.milestones.first_promotion == null: report.milestones.first_promotion = mark(flow)
			if int(quote.target_grade) == 3 and report.milestones.first_s == null: report.milestones.first_s = mark(flow)
		elif choice.kind == "equipment":
			if not require(flow.buy_equipment(choice.slot, flow.shop.revision, flow.run_id), "Real equipment purchase failed"): break
			var uid := int(flow.shop.transactions[-1].instance)
			if not require(flow.move_equipment(uid, choice.fit.owner, choice.fit.slot, flow.shop.equipment.revision, flow.run_id), "Paid equipment equip failed"): break
			report.spending.equipment += int(choice.price)
			if report.milestones.first_equipment == null: report.milestones.first_equipment = mark(flow)
		else:
			if flow.shop.refresh_count >= 2 or flow.shop.gold < 15 + flow.shop.refresh_cost(): break
			var fee := flow.shop.refresh_cost()
			if not flow.refresh_shop(flow.shop.revision, flow.run_id): break
			report.spending.refresh += fee
			choice = {"kind": "refresh", "price": fee}
		choice["gold_after"] = flow.shop.gold
		choice["supply_before"] = supply
		visit.decisions.append(choice)
		if flow.player_layout.size() == 5 and report.milestones.full_team == null: report.milestones.full_team = mark(flow)
	visit["after"] = snapshot(flow)
	report.shops.append(visit)

static func battle_counts(sim: BattleSimulation) -> Dictionary:
	var counts := {"actual_actions": 0, "basic": 0, "ultimate": 0, "extra": 0, "skipped": 0, "spirit": 0, "by_team": {}, "event_types": {}}
	for team: String in ["ally", "enemy"]: counts.by_team[team] = {"actual_actions": 0, "basic": 0, "ultimate": 0, "extra": 0, "spirit": 0}
	var teams := {}
	for unit: BattleUnit in sim.units: teams[String(unit.entity_id)] = String(unit.team_id)
	for event: Dictionary in sim.events:
		var kind := String(event.type)
		counts.event_types[kind] = int(counts.event_types.get(kind, 0)) + 1
		if kind in ["attack", "skill"]:
			var team := String(event.team)
			for key: String in ["actual_actions", "ultimate" if event.ultimate else "basic"]:
				counts[key] += 1
				counts.by_team[team][key] += 1
			if event.source == &"extra":
				counts.extra += 1
				counts.by_team[team].extra += 1
		elif kind == "action_skipped": counts.skipped += 1
		elif kind == "spirit_transformed":
			counts.spirit += 1
			counts.by_team[teams[String(event.entity)]].spirit += 1
	return counts

func run_one(tree: SceneTree, seed_index: int, policy: String, act: ActDefinition = ACT) -> Dictionary:
	var ui = SCENE.instantiate()
	ui.act = act
	tree.root.add_child(ui)
	ui.start_new_run("act-one-%d" % seed_index)
	var flow: RunFlowState = ui.flow
	var report := {"seed": flow.root_seed, "policy": policy, "spending": {"recruitment": 0, "promotion": 0, "replacement": 0, "equipment": 0, "refresh": 0},
		"milestones": {"full_team": null, "first_promotion": null, "first_above_c": null, "first_equipment": null, "first_s": null}, "shops": [], "battles": [], "boss_entry": null}
	var iterations := 0
	while iterations < 100 and flow.phase not in [&"won", &"lost", &"error"]:
		iterations += 1
		match flow.phase:
			&"shopping":
				consume_shop(flow, policy, seed_index, report)
				ui.shop_view.sync()
				ui.shop_view.leave_shop()
			&"choosing":
				var choices := flow.get_available_nodes()
				ui.select_node(choices[seed_index % choices.size()])
				ui.confirm_enter()
			&"in_room": ui.continue_room()
			&"preparing_battle":
				var battle = ui.battle_view
				var row := {"at": mark(flow), "type": flow.current_room_type(), "encounter": String(flow.current_encounter().id), "before": snapshot(flow), "native_playback_seconds": null}
				if flow.current_room_type() == &"boss": report.boss_entry = row.before.duplicate(true)
				battle.start_battle()
				battle.get_node("ActionTimer").stop()
				row["combatants"] = []
				row["encounter_manifest"] = {"tags": flow.current_encounter().tags.duplicate(), "mechanisms": []}
				for unit: BattleUnit in battle.simulation.units:
					row.combatants.append({"entity": unit.entity_id, "definition": unit.definition_id, "team": unit.team_id, "slot": unit.slot_id})
					if unit.team_id != &"enemy" or not String(unit.definition_id).ends_with("_mechanism"): continue
					if &"first_act_candidate" not in flow.current_encounter().tags: continue
					for category: StringName in [&"damage", &"heal", &"ward"]:
						if category in flow.current_encounter().tags:
							row.encounter_manifest.mechanisms.append({"entity": unit.entity_id, "definition": unit.definition_id, "category": category})
				var steps := 0
				var start := Time.get_ticks_usec()
				while battle.mode == &"battle" and steps < 5000:
					battle._advance_battle()
					steps += 1
				row["headless_processing_ms"] = (Time.get_ticks_usec() - start) / 1000.0
				row["simulation_steps"] = steps
				var sim: BattleSimulation = battle.simulation
				row["rounds"] = sim.round_number
				row["engine_action_number"] = sim.action_number
				row["counts"] = battle_counts(sim)
				row["result"] = sim.result
				row["overtime"] = sim.overtime_active
				row["events"] = sim.events.duplicate(true)
				row["survivors"] = []
				for unit: BattleUnit in sim.units:
					row.survivors.append({"id": unit.entity_id, "team": unit.team_id, "hp": unit.current_hp, "max_hp": unit.get_stats().max_hp})
				if not require(battle.mode == &"result" and flow.get_pending_result() != null, "Battle did not produce real result"): break
				row["equipment_metrics"] = flow.get_pending_result().equipment_metrics.duplicate(true)
				battle.return_to_formation()
				row["after"] = snapshot(flow)
				report.battles.append(row)
				if sim.result != &"ally": report["loss_evidence"] = {"node": row.at.node, "rounds": row.rounds, "counts": row.counts, "survivors": row.survivors, "note": "Observed defeat; causal attribution requires a controlled counterfactual."}
			_: require(false, "Unexpected phase: " + String(flow.phase)); break
		await tree.process_frame
	report["phase"] = flow.phase
	report["end"] = snapshot(flow)
	report["visits"] = flow.visit_history.duplicate(true)
	report["income_excluding_opening"] = 0
	for visit: Dictionary in flow.visit_history: report.income_excluding_opening += int(visit.get(&"gold_reward", 0))
	var spent := 0
	for amount: int in report.spending.values(): spent += amount
	require(flow.shop.gold == 50 + int(report.income_excluding_opening) - spent, "Gold conservation failed")
	require(flow.phase in [&"won", &"lost"], "Run failed to terminate")
	report["transactions"] = flow.shop.transactions.duplicate(true)
	INTEGRATION.annotate_run(report)
	print("P1_RUN: %s %s %s fights=%d spend=%s" % [report.seed, policy, report.phase, report.battles.size(), report.spending])
	ui.free()
	await tree.process_frame
	return report
