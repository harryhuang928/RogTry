extends "res://tests/run_promotion_tests.gd"
## C1: report coverage + high-value semantic boundaries, without changing production data.
const REPORT = preload("res://scripts/analysis/character_capability_report.gd")
const SHOP = preload("res://scripts/run/recruitment_shop.gd")
var report: Dictionary = {}

func run() -> void:
	create_timer(120).timeout.connect(func(): quit(1))
	var cases := [&"report_coverage", &"grade_boundaries", &"control_and_healing_boundary",
		&"shared_ward_boundary", &"morale_startup", &"deterministic_startup_probes"]
	for case: StringName in cases:
		if call(case) != true:
			failures += 1
			push_error("Incomplete C1 case: " + String(case))
	# The file is written before its own I/O assertion; keep that boundary explicit.
	report["runner_sha256"] = FileAccess.get_sha256("res://tests/run_character_capability_tests.gd")
	report["test_result"] = {"cases": cases.size(), "checks_before_report_write": checks, "failures": failures,
		"scope": "Final console total additionally includes the report-write check."}
	check(REPORT.save_report(report) == OK, "Report saved to line-owned output")
	print("CHARACTER_CAPABILITY_TESTS: %d cases, %d checks, %d failures" % [cases.size(), checks, failures])
	quit(1 if failures else 0)

func report_coverage() -> bool:
	report = REPORT.generate()
	check(report.variants.size() == ROSTER.characters.size() * 7, "17 unique bases plus 102 promoted variants")
	var forms := 0
	var routes := {}
	var healing_blocks: Array = []
	for row: Dictionary in report.variants:
		check(not row.has("error"), "All variants construct")
		forms += row.forms.size()
		if row.tier > 0: routes[str(row.id) + str(row.route)] = true
		for form: String in row.forms:
			for key: String in row.forms[form]:
				check(row.forms[form][key].validation_errors.is_empty(), "Valid effective skill")
		for binding: Dictionary in row.bindings:
			check(binding.validation_errors.is_empty(), "Valid effective binding")
			if binding.effect.kind == "healing_block": healing_blocks.append(row)
	check(forms == 147 and routes.size() == 34, "147 form panels and 34 distinct routes")
	var control_blocks := healing_blocks.filter(func(row): return row.id == &"zhuli")
	var erosion_blocks := healing_blocks.filter(func(row): return row.id == &"warlock")
	check(control_blocks.size() == 2 and control_blocks.all(func(row): return row.route == &"B" and row.tier == 2), "Zhuli B2 supplies control-triggered healing block at A and S")
	check(erosion_blocks.size() == 7 and healing_blocks.size() == 9, "Warlock retains conditional healing block across all grades")
	check(REPORT.generate() == report, "Resource report repeats identically without mutation")
	return true

func grade_boundaries() -> bool:
	for index in range(ROSTER.characters.size()):
		for route: String in ["A", "B"]:
			var a := SHOP.make_recruit(ROSTER.characters[index], {"grade":2,"tier":2,"route":route}, &"a")
			var s := SHOP.make_recruit(ROSTER.characters[index], {"grade":3,"tier":2,"route":route}, &"s")
			check(a != null and s != null, "Both A/S records accepted")
			check(s.is_s_grade and not a.is_s_grade and a.promotion_route == s.promotion_route and s.promotion_tier == 2, "S keeps the chosen two-step build")
			var base := a.get_stats()
			var upgraded := s.get_stats()
			check(upgraded.max_hp == roundi(base.max_hp * 1.15) and upgraded.physical_attack == roundi(base.physical_attack * 1.12)
				and upgraded.magic_attack == roundi(base.magic_attack * 1.12), "S improves health and both attacks")
			var snapshot := REPORT.snapshot(index, StringName(route), 3)
			check(snapshot.grade == "S" and snapshot.stats == REPORT.stats_of(upgraded), "S audit follows the live recruit path")
	return true

func control_and_healing_boundary() -> bool:
	var sim := battle({2:unit(9,&"B",2)})
	var actor := sim.get_unit(&"ally",2)
	var victim := sim.get_unit(&"enemy",2)
	check(effect(sim,victim,victim,"control_guard"), "Protection fixture applied")
	act(sim,actor)
	check(actor.spirit_souls == 2 and not victim.is_controlled, "Protected control still gives two souls")
	check(not victim.is_healing_blocked, "Blocked control cannot apply Zhuli B2 healing block")
	sim = battle({2:unit(9,&"B",2)})
	actor = sim.get_unit(&"ally",2)
	victim = sim.get_unit(&"enemy",2)
	act(sim,actor)
	check(victim.is_controlled and victim.is_healing_blocked, "Landed ultimate stun applies healing block")
	check(victim.heal(1000) == 0, "Actual healing is prevented")
	var medic := unit(13)
	var inert := medic.get_bindings().filter(func(b): return b.effect.kind == &"cleanse")
	check(inert.size() == 1 and not inert[0].effect.parameters.get("control", false) and not inert[0].effect.parameters.get("healing", false), "Base medic cleanse placeholder clears neither category")
	return true

func shared_ward_boundary() -> bool:
	var sim := battle({2:unit(8)})
	var actor := sim.get_unit(&"ally",2)
	var victim := sim.get_unit(&"enemy",2)
	check(effect(sim,victim,victim,"shared_ward",3), "Three shared charges fixture")
	var before := events(sim,&"immunity_consumed").size()
	act(sim,actor)
	check(events(sim,&"immunity_consumed").size() == before+1 and sim.effects.shared[&"enemy"].size() == 2, "Three-target ultimate consumes one shared charge")
	sim = battle({2:unit(7,&"B",2)})
	actor = sim.get_unit(&"ally",2)
	victim = sim.get_unit(&"enemy",2)
	check(effect(sim,victim,victim,"shared_ward",3), "Followup fixture")
	act(sim,actor)
	check(sim.effects.shared[&"enemy"].size() == 2, "Amy B followup is part of same hit, not another ward consumption")
	sim = battle({2:unit(10)})
	check(sim.effects.shared[&"ally"].size() == 1, "Base Serin provides protection on entry")
	return true

func morale_startup() -> bool:
	# Select only the actor, preserving earned morale. Durable opponents do not act.
	var sim := battle({2:unit(1)})
	var actor := sim.get_unit(&"ally",2)
	var actual: Array = []
	for turn in range(3):
		sim._orders[&"ally"] = [actor]
		sim._cursors[&"ally"] = 0
		sim._remaining[actor.entity_id] = true
		sim._current_team = &"ally"
		actual.append(sim.step().ultimate)
	check(actual == [false,false,true], "Unassisted 50->75->100: first ultimate on third own action")
	sim = battle({2:unit(1),5:unit(3,&"A",2),8:unit(4,&"A",2)})
	check(sim.get_unit(&"ally",5).current_morale == 95, "Hero entry 20 plus adjacent flag entry 25 is still below 100")
	return true

func deterministic_startup_probes() -> bool:
	var probes := REPORT.startup_probes()
	check(probes.size() == 48, "Four archetypes, four grades, three existing lab I threats")
	for probe: Dictionary in probes:
		check(not probe.has("error") and probe.phase == &"finished", "Probe ends under bounded progression")
		var recorded_actions := 0
		for actor: Dictionary in probe.combatants:
			recorded_actions += actor.actions
			check((actor.spirit_count > 0) == (actor.first_spirit != null), "Transform evidence read before battle reset")
		check(recorded_actions == probe.actual_actions, "Actual actions derived from committed events, not step calls")
	check(probes == REPORT.startup_probes(), "All probes reproduce full events at fixed seed")
	report["startup_probes"] = probes
	return true
