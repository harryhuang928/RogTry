extends SceneTree
const REPORT = preload("res://scripts/analysis/first_act_strategy_report.gd")
const INTEGRATION = preload("res://scripts/analysis/first_act_integration_report.gd")
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func run() -> void:
	await process_frame
	create_timer(240).timeout.connect(func() -> void: push_error("P1 timeout"); quit(1))
	if "--analysis-only" in OS.get_cmdline_user_args():
		if not analysis_tests(): failures += 1
	elif "--replay-only" in OS.get_cmdline_user_args():
		if await replay_probe() != true: failures += 1
	elif await suite() != true: failures += 1
	print("FIRST_ACT_STRATEGY_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func replay_probe() -> bool:
	var runner = REPORT.new()
	var first: Dictionary = await runner.run_one(self, 0, "public_threat")
	var second: Dictionary = await runner.run_one(self, 0, "public_threat")
	for sample: Dictionary in [first, second]:
		for battle: Dictionary in sample.battles: battle.erase("headless_processing_ms")
	REPORT.save(first, "replay-first.json")
	REPORT.save(second, "replay-second.json")
	for key in first:
		if first[key] != second[key]: print("REPLAY_DIFFERENCE: ", key)
	check(first == second, "Repeated policy has deterministic report")
	return true

func suite() -> bool:
	var runner = REPORT.new()
	var before := REPORT.fingerprint()
	var act: ActDefinition = REPORT.ACT
	var label := "regression"
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--act="): act = load(argument.trim_prefix("--act="))
		if argument.begins_with("--label="): label = argument.trim_prefix("--label=").validate_filename()
	if INTEGRATION.is_frozen_label(label):
		check(false, "Historical evidence label is protected; use regression or a new explicit label")
		return false
	check(act != null, "Act resource loads")
	if act == null: return false
	var baseline_input := INTEGRATION.optional_document(INTEGRATION.BASELINE)
	var baseline: Dictionary = baseline_input.data
	if baseline_input.status != "missing":
		check(baseline_input.status == "available" and baseline_input.get("sha256") == INTEGRATION.BASELINE_SHA256, "Provided baseline is the frozen P1 evidence")
		if baseline_input.status != "available" or baseline_input.get("sha256") != INTEGRATION.BASELINE_SHA256: return false
	var v1_input := INTEGRATION.optional_document(INTEGRATION.INTEGRATED_V1)
	if v1_input.status != "missing":
		check(v1_input.status == "available" and v1_input.get("sha256") == INTEGRATION.INTEGRATED_V1_SHA256, "Provided integrated-v1 is the frozen evidence")
		if v1_input.status != "available" or v1_input.get("sha256") != INTEGRATION.INTEGRATED_V1_SHA256: return false
	var ui_evidence_path := "res://.godot/milestone-20261202/public-threat/native.json"
	var ui_input := INTEGRATION.optional_document(ui_evidence_path)
	var ui_evidence: Dictionary = ui_input.data
	before[act.resource_path] = FileAccess.get_sha256(act.resource_path)
	var report := {"schema": "first-act-strategy-v1", "engine": Engine.get_version_info(), "config_version": JSON.stringify(before, "", true).sha256_text(),
		"source_sha256": before, "act_path": act.resource_path, "label": label, "runs": [],
		"public_information_validation": {"baseline_ui_gap": true, "integrated_ui_verified": ui_evidence.get("visual", false) and int(ui_evidence.get("failures", -1)) == 0,
			"evidence_owner": "I1 coordinator", "evidence_status": ui_input.status, "evidence_path": ui_evidence_path, "evidence_sha256": ui_input.get("sha256"), "native_report": ui_evidence},
		"limitations": ["Headless playback duration is not measured.", "P1 UI lacked equivalent threat access; integrated native UI evidence is from the coordinator, not a P2 native test.", "Greedy heuristics, no optimal-play claim; no bench substitution or equipment transfer optimization.", "Unknown rooms are never inspected before reveal.", "Post-boss shop purchases intentionally skipped." ]}
	for seed_index in range(5):
		for policy: String in REPORT.POLICIES:
			var sample: Dictionary = await runner.run_one(self, seed_index, policy, act)
			check(not sample.is_empty(), "Run returned a report")
			if sample.is_empty(): return false
			check(sample.phase in [&"won", &"lost"], "Genuine terminal state")
			for battle: Dictionary in sample.battles:
				check(battle.counts.actual_actions == battle.counts.basic + battle.counts.ultimate, "Skill action accounting")
				check(battle.counts.actual_actions == battle.engine_action_number, "Event count matches actual engine actions")
				check(battle.counts.extra <= battle.counts.actual_actions, "Extra actions are a subset")
				check(battle.native_playback_seconds == null, "No invented playback timing")
				check(battle.before.roster.size() <= 5, "Formation capacity")
				if &"first_act_candidate" in battle.encounter_manifest.tags:
					check(not battle.encounter_manifest.mechanisms.is_empty(), "Candidate mechanism role was recognized")
				check(battle.mechanism_analysis.causal_counter_success == null, "Observations do not assert causal success")
			for visit: Dictionary in sample.shops:
				if not visit.threat.known: check(visit.threat.kinds.is_empty(), "No hidden encounter features")
				for position in range(sample.visits.size() - 1):
					if sample.visits[position].node_id == visit.at.node:
						check(visit.threat.node == sample.visits[position + 1].node_id, "Threat preview matches actual next route node")
				for decision: Dictionary in visit.decisions:
					if decision.kind == "character":
						check(decision.supply_before.characters[int(decision.slot)].id == decision.quote.card_id, "Purchased card was actually offered")
						check(int(decision.supply_before.gold) - int(decision.gold_after) == int(decision.quote.price), "Character cost matches wallet")
					elif decision.kind == "equipment":
						check(decision.supply_before.equipment[int(decision.slot)] == decision.definition, "Equipment was actually offered")
						check(int(decision.supply_before.gold) - int(decision.gold_after) == int(decision.price), "Equipment cost matches wallet")
					else: check(int(decision.supply_before.gold) - int(decision.gold_after) == int(decision.price), "Refresh cost matches wallet")
			check(REPORT.save(sample, "%s-%s-%s.json" % [label, sample.seed, policy]) == OK, "Save sample checkpoint")
			report.runs.append(sample)
	check(report.runs.size() == 15, "All fifteen runs")
	for seed_index in range(5):
		var reference: Array = report.runs[seed_index * 3].visits.map(func(v): return v.node_id)
		for offset in [1, 2]:
			var route: Array = report.runs[seed_index * 3 + offset].visits.map(func(v): return v.node_id)
			check(reference.slice(0, mini(reference.size(), route.size())) == route.slice(0, mini(reference.size(), route.size())), "Paired runs follow identical route until termination")
	var repeat: Dictionary = await runner.run_one(self, 0, "public_threat", act)
	var original: Dictionary = report.runs[2].duplicate(true)
	for sample: Dictionary in [repeat, original]:
		for battle: Dictionary in sample.battles: battle.erase("headless_processing_ms")
	check(repeat == original, "Same seed and policy reproduce all decisions and battle events")
	var after := REPORT.fingerprint()
	after[act.resource_path] = FileAccess.get_sha256(act.resource_path)
	check(before == after, "Source files unchanged during run")
	check(runner.errors.is_empty(), "No runtime contract violations")
	report["errors"] = runner.errors
	report["integration_schema"] = "first-act-integration-v1"
	report["integration_summary"] = INTEGRATION.summarize(report)
	if baseline_input.status == "available":
		report["baseline_comparison"] = INTEGRATION.compare(baseline, report)
		report.baseline_comparison["status"] = "complete"
		check(report.baseline_comparison.pairs.size() == 15, "Fifteen baseline pairs exist")
		check(FileAccess.get_sha256(INTEGRATION.BASELINE) == INTEGRATION.BASELINE_SHA256, "Baseline remains immutable after integrated run")
	else:
		report["baseline_comparison"] = {"status": "skipped_missing_historical_baseline", "pairs": [], "path": INTEGRATION.BASELINE,
			"note": "Current gameplay checks ran; historical comparison requires restoring the archived P1 evidence. No baseline was regenerated."}
	if v1_input.status == "available":
		report["integrated_v1_comparison"] = INTEGRATION.compare(v1_input.data, report, INTEGRATION.INTEGRATED_V1)
		report.integrated_v1_comparison["status"] = "complete"
		check(report.integrated_v1_comparison.pairs.size() == 15, "Fifteen integrated-v1 pairs exist")
		check(FileAccess.get_sha256(INTEGRATION.INTEGRATED_V1) == INTEGRATION.INTEGRATED_V1_SHA256, "Integrated-v1 remains immutable")
	else:
		report["integrated_v1_comparison"] = {"status": "skipped_missing_integrated_v1", "pairs": [], "path": INTEGRATION.INTEGRATED_V1}
	report["checks"] = checks
	report["failures"] = failures
	check(REPORT.save(report, label + ".json") == OK, "Save suite report")
	return true

func analysis_tests() -> bool:
	check(not INTEGRATION.is_frozen_label("regression"), "Ordinary regression label stays rerunnable")
	check(INTEGRATION.is_frozen_label("baseline"), "Explicit baseline label is protected")
	check(INTEGRATION.is_frozen_label("integrated"), "Explicit integrated label is protected")
	check(INTEGRATION.optional_document(INTEGRATION.OUTPUT + "__absent_optional_evidence__.json").status == "missing", "Missing optional evidence is a reported state, not a parse error")
	# Synthetic event fixtures exercise reporting only, never the actual supply run.
	var manifest := {"mechanisms": [{"entity": "enemy:5", "category": "heal"}]}
	var events := [
		{"type": "control_applied", "sequence": 1, "round": 1, "action": 1, "owner": "ally:2", "target": "enemy:5"},
		{"type": "keyword_effect", "sequence": 2, "round": 2, "action": 4, "owner": "enemy:5", "target": "enemy:2", "keyword": "heal", "applied": true, "requested": 100, "actual": 0},
		{"type": "skill", "sequence": 3, "round": 2, "action": 4, "actor": "enemy:5", "ultimate": true},
		{"type": "unit_died", "sequence": 4, "round": 2, "action": 5, "entity": "enemy:5"}]
	var row := {"encounter_manifest": manifest, "events": events, "survivors": [{"id": "ally:2", "team": "ally"}]}
	var analysis := INTEGRATION.analyze_battle(row)
	check(analysis.mechanisms[0].activation_status == "activated_without_observed_payoff", "Zero actual healing is not useful healing")
	check(analysis.mechanisms[0].first_attempt.sequence == 2, "Effect precedes skill summary in event order")
	check(analysis.mechanisms[0].counter_relations[0].relative_to_activation == "before_mechanism", "Counter timing is preserved")
	check(analysis.mechanisms[0].counter_relations[0].targets_mechanism, "Counter targets are explicit")
	check(analysis.causal_counter_success == null, "Temporal precedence is not a causal claim")
	row.events = events + [{"type": "immunity_consumed", "sequence": 5, "round": 2, "action": 6, "owner": "ally:2", "shared": true, "protected": ["ally:2", "ally:4"]}]
	analysis = INTEGRATION.analyze_battle(row)
	check(not analysis.mechanisms[0].counter_relations[-1].targets_mechanism, "Multi-target immunity with null target is not a targeted counter")
	row.events = [events[0], events[3]]
	analysis = INTEGRATION.analyze_battle(row)
	check(analysis.mechanisms[0].killed_before_activation, "Death before activation retained")
	row.events = []
	check(INTEGRATION.analyze_battle(row).mechanisms[0].activation_status == "battle_ended_without_activation", "No event does not imply death")
	row.encounter_manifest.mechanisms[0].category = "ward"
	row.events = [{"type": "keyword_effect", "sequence": 1, "round": 1, "action": 0, "owner": "enemy:5", "keyword": "shared_ward", "applied": true},
		{"type": "immunity_consumed", "sequence": 2, "round": 1, "action": 1, "owner": "enemy:5", "shared": true, "protected": ["enemy:2", "enemy:5", "enemy:6"]}]
	analysis = INTEGRATION.analyze_battle(row)
	check(analysis.mechanisms[0].immunity_consumed == 1, "Multi-target shared immunity consumes one charge")
	check(analysis.mechanisms[0].first_observed_payoff.sequence == 2, "Ward payoff is consumption, not just granting")
	row.encounter_manifest.mechanisms[0].category = "damage"
	row.events = [{"type": "attack", "sequence": 1, "round": 1, "action": 1, "actor": "enemy:5", "ultimate": true, "targets": [{"hp_lost": 0}]}]
	check(INTEGRATION.analyze_battle(row).mechanisms[0].activation_status == "activated_without_observed_payoff", "Immune ultimate is cast but deals no HP damage")
	row.events[0].targets[0].hp_lost = 123
	check(INTEGRATION.analyze_battle(row).mechanisms[0].damage_hp_lost == 123, "Actual HP loss is measured")
	check(INTEGRATION.analyze_battle({"events": []}).manifest_status == "not_recorded", "Old reports do not invent mechanism metadata")
	var item := {"definition": "T01", "owner": 2, "slot": 0, "layers": 0, "completed": false, "progress": 5}
	var finished: Dictionary = item.duplicate(true)
	finished.completed = true
	finished.progress = 6
	var first := {"at": {"row": 5}, "before": {"equipment": {1: item}, "roster": [{"index": 2, "id": "mage", "slot": 2}]},
		"after": {"equipment": {1: finished}}, "events": [{"type": "attack", "sequence": 1, "round": 1, "action": 1, "actor": "ally:2"}]}
	var run_fixture := {"end": {"equipment": {1: finished}}, "shops": [{"at": {"row": 2}, "after": {"equipment": {1: item}}}], "battles": [first]}
	var progress: Dictionary = INTEGRATION.lifecycle(run_fixture)[0]
	check(progress.completed_at.row == 5 and progress.acquired_at.row == 2, "Acquisition and completion are separate")
	check(progress.first_post_completion_deployment == null, "Completing battle cannot use its victory reward")
	var second: Dictionary = first.duplicate(true)
	second.at.row = 6
	second.before.equipment[1] = finished
	run_fixture.battles.append(second)
	progress = INTEGRATION.lifecycle(run_fixture)[0]
	check(progress.first_post_completion_deployment.row == 6, "First later deployment is observed")
	check(progress.first_post_completion_relevant_event.at.row == 6, "Roster slot maps inventory owner to event entity")
	check(progress.first_actual_benefit == null, "No invented marginal equipment benefit")
	var baseline_input := INTEGRATION.optional_document(INTEGRATION.BASELINE)
	if baseline_input.status == "missing":
		check(REPORT.save({"stage": "analysis_preparation_only", "baseline_comparison": "skipped_missing_historical_baseline", "checks_before_save": checks,
			"failures": failures, "integrated_runs_executed": 0}, "preparation.json") == OK, "Save missing baseline boundary explicitly")
		return true
	check(baseline_input.status == "available" and baseline_input.get("sha256") == INTEGRATION.BASELINE_SHA256, "Frozen baseline SHA")
	if baseline_input.status != "available" or baseline_input.get("sha256") != INTEGRATION.BASELINE_SHA256: return false
	var baseline: Dictionary = baseline_input.data
	var archived := baseline.duplicate(true)
	for run_report: Dictionary in archived.runs: INTEGRATION.annotate_run(run_report)
	var summary := INTEGRATION.summarize(archived)
	check(summary.runs == 15, "Archived fifteen runs can be analyzed without resimulation")
	check(summary.policies.equipment.battles == 64, "Archived battle count remains unchanged")
	check(summary.equipment.get("not_completed", 0) == 1, "Archived G03 non-completion is retained")
	var comparison := INTEGRATION.compare(baseline, archived)
	check(comparison.pairs.size() == 15, "Comparison pairs by seed and policy")
	check(comparison.pairs[0].battle_pairs.size() == 14, "Comparison pairs battles by node")
	check(comparison.pairs[0].battle_pairs[0].before_actions == comparison.pairs[0].battle_pairs[0].after_actions, "Unchanged archived actions compare equally")
	var v1_input := INTEGRATION.optional_document(INTEGRATION.INTEGRATED_V1)
	if v1_input.status == "available":
		check(v1_input.sha256 == INTEGRATION.INTEGRATED_V1_SHA256, "Integrated-v1 archive has expected hash")
		var v1_comparison := INTEGRATION.compare(v1_input.data, v1_input.data, INTEGRATION.INTEGRATED_V1)
		check(v1_comparison.baseline_sha256 == INTEGRATION.INTEGRATED_V1_SHA256, "Second reference uses its own SHA, not P1 SHA")
		var mechanism_pairs: Array = v1_comparison.pairs[0].battle_pairs.filter(func(pair): return not pair.before_mechanisms.is_empty())
		check(not mechanism_pairs.is_empty() and mechanism_pairs[0].before_mechanisms == mechanism_pairs[0].after_mechanisms, "Per-node mechanism details survive reference comparison")
		check(v1_comparison.pairs[7].before_equipment_lifecycle == v1_comparison.pairs[7].after_equipment_lifecycle, "Natural equipment progress survives comparison")
	check(FileAccess.get_sha256(INTEGRATION.BASELINE) == INTEGRATION.BASELINE_SHA256, "Read-only analysis did not overwrite baseline")
	check(REPORT.save({"stage": "analysis_preparation_only", "baseline_sha256": INTEGRATION.BASELINE_SHA256, "summary": summary,
		"checks_before_save": checks, "failures": failures, "integrated_runs_executed": 0}, "preparation.json") == OK, "Save preparation evidence separately")
	return true
