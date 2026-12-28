extends SceneTree
const BASE = preload("res://scripts/analysis/first_act_strategy_report.gd")
const INTEGRATION = preload("res://scripts/analysis/first_act_integration_report.gd")
const EXAM = preload("res://scripts/analysis/first_act_exam_strategy_report.gd")
const REFERENCE := "res://.godot/milestone-20261202/pacing-integration/calibrated-20261203.json"
const REFERENCE_SHA := "a9999f7d5fb75886d3ac089de51c2650078802e6e949aef42fd1e543b32aa404"
const OUTPUT := "res://.godot/milestone-20261204/exam-strategy/"
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func run() -> void:
	await process_frame
	create_timer(300).timeout.connect(func() -> void: push_error("EXAM_STRATEGY timeout"); quit(1))
	if await suite() != true: failures += 1
	print("FIRST_ACT_EXAM_STRATEGY_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func suite() -> bool:
	var label := "candidate-v1"
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--label="): label = argument.trim_prefix("--label=").validate_filename()
	var directory := OUTPUT + label + "/"
	check(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(directory)), "New version output only; never overwrite evidence")
	if failures: return false
	var reference := INTEGRATION.optional_document(REFERENCE)
	check(reference.status == "available" and reference.get("sha256") == REFERENCE_SHA, "Frozen calibrated reference SHA256")
	if failures: return false
	var before := EXAM.fingerprint()
	var runner = BASE.new()
	var report := {"schema": "first-act-exam-strategy-v1", "date": "2026-12-04", "label": label,
		"engine": Engine.get_version_info(), "source_sha256": before, "config_version": JSON.stringify(before, "", true).sha256_text(),
		"runs": [], "reference_path": REFERENCE, "reference_sha256": REFERENCE_SHA,
		"cohorts": {"paired": "act-one-0..4 x 3 unchanged policies", "candidate_validation": "act-one-5..7 x 3 unchanged policies; first use after candidate runtime freeze"},
		"limitations": ["Fixed greedy policies are unchanged and are not optimal or newly BUFF-aware strategies.", "All defeats and early core deaths are retained; no resources are injected.", "24 runs share 8 maps; policy runs are not independent maps.", "Headless seconds are not normal playback or human decision time.", "Passive buff effects are not inferred from missing trigger events.", "Any later tuning using seeds 5..7 forfeits their independent-validation status."]}
	for seed_index in range(8):
		for policy: String in BASE.POLICIES:
			var sample: Dictionary = await runner.run_one(self, seed_index, policy)
			check(not sample.is_empty(), "Run returns evidence")
			if sample.is_empty(): return false
			check(sample.phase in [&"won", &"lost"], "Real terminal state including defeat")
			EXAM.annotate(sample)
			for row: Dictionary in sample.battles:
				check(row.counts.actual_actions == row.counts.basic + row.counts.ultimate, "Skill accounting")
				check(row.counts.actual_actions == row.engine_action_number, "Events match actual engine actions")
				check(row.native_playback_seconds == null, "No invented playback timing")
				check(row.before.roster.size() <= 5, "Formation capacity")
				var expected := 3 if row.type == "boss" else 1 if row.type == "elite" else 0
				check(row.battle_buffs.size() == expected, "BUFF counts by room type")
				check(row.battle_buffs == row.buff_observation.started_ids, "Reconstructed map BUFFs equal real runtime start event")
				for event: Dictionary in row.buff_observation.trigger_events: check(event.buff_id in row.battle_buffs, "Only assigned BUFF triggers")
				check(row.mechanism_analysis.causal_counter_success == null, "Observations are not causal claims")
			for visit: Dictionary in sample.shops:
				if not visit.threat.known: check(visit.threat.kinds.is_empty(), "No hidden unknown threat")
				for decision: Dictionary in visit.decisions:
					if decision.kind == "character":
						check(decision.supply_before.characters[int(decision.slot)].id == decision.quote.card_id, "Actually offered character")
						check(int(decision.supply_before.gold) - int(decision.gold_after) == int(decision.quote.price), "Character purchase wallet")
					elif decision.kind == "equipment":
						check(decision.supply_before.equipment[int(decision.slot)] == decision.definition, "Actually offered equipment")
						check(int(decision.supply_before.gold) - int(decision.gold_after) == int(decision.price), "Equipment purchase wallet")
					else: check(int(decision.supply_before.gold) - int(decision.gold_after) == int(decision.price), "Refresh wallet")
			check(BASE.save(sample, "%s-%s.json" % [sample.seed, policy], directory) == OK, "New sample checkpoint")
			report.runs.append(sample)
	check(report.runs.size() == 24, "All 24 preselected runs retained")
	for seed_index in range(8):
		var route: Array = report.runs[seed_index * 3].visits.map(func(v): return v.node_id)
		for offset in [1, 2]:
			var other: Array = report.runs[seed_index * 3 + offset].visits.map(func(v): return v.node_id)
			check(route.slice(0, mini(route.size(), other.size())) == other.slice(0, mini(route.size(), other.size())), "Same fixed route until terminal state")
	var paired := {"config_version": report.config_version, "runs": report.runs.slice(0, 15)}
	report["calibrated_comparison"] = INTEGRATION.compare(reference.data, paired, REFERENCE)
	check(report.calibrated_comparison.pairs.size() == 15 and report.calibrated_comparison.missing_pairs.is_empty(), "All 15 historical pairs")
	report["integration_summary"] = INTEGRATION.summarize(report)
	report["exam_summary"] = EXAM.summarize(report)
	report["source_sha256_after"] = EXAM.fingerprint()
	check(before == report.source_sha256_after, "Sources unchanged throughout run")
	check(FileAccess.get_sha256(REFERENCE) == REFERENCE_SHA, "Historical input unchanged")
	check(runner.errors.is_empty(), "No runtime contract violations")
	report["errors"] = runner.errors
	report["checks_before_report_save"] = checks
	report["failures"] = failures
	check(BASE.save(report, "report.json", directory) == OK, "Save new aggregate evidence")
	print("EXAM_REPORT_SHA256: ", FileAccess.get_sha256(directory + "report.json"))
	return true
