extends "res://tests/run_promotion_tests.gd"
## Paired unpromoted parties with no gear, relics, or stat changes.
## Only the repeat/expiry probes below use forced turns.

const SHEET := preload("res://scripts/ui/skill_sheet.gd")
const GUARD := 0
const SWORD := 1
const RAIN := 8
const SERIN := 10
const SPEAR := 11
const WARLOCK := 12
const APOTHECARY := 13
const ESCORT := 16


func run() -> void:
	for probe: StringName in [&"escort_entry", &"spear_order", &"warlock_lane", &"order_counters", &"limited_effects"]:
		check(call(probe) == true, String(probe) + " completed")
	print("BENCH_UTILITY_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func escort_entry() -> bool:
	for slot: int in [4, 5]:
		var priest := RunUnit.create(EnemySkillCatalog.new().character("seal_2"), &"priest")
		var sim := battle({2:unit(RAIN),slot:unit(ESCORT)}, {2:priest})
		var medium := sim.get_unit(&"ally", 2)
		var aligned := slot == 5
		check(medium.blocks(&"spirit") != aligned, "Only the directly adjacent escort prevents entry seal")
		check(events(sim, &"control_blocked" if aligned else &"control_applied").size() == 1, "Entry seal resolves once")
		check(sim.effects.state(medium).get("control_guard", []).is_empty(), "No protection remains after seal")
		print("Escort at %d, spirit sealed = %s" % [slot, medium.blocks(&"spirit")])
	return true


func spear_order() -> bool:
	for slot: int in [2, 4]:
		var sim := battle({slot:unit(SPEAR),6-slot:unit(SWORD)}, {2:unit(GUARD),8:unit(SERIN)})
		var first := sim.step()
		check(first.actor == &"ally:2" and first.target == &"enemy:2", "Same opening target into Serin")
		check((first.hp_lost > 0) == (slot == 2), "Only spear can damage the opening target through shared protection")
		check(sim.effects.shared[&"enemy"].size() == (1 if slot == 2 else 0), "Piercing preserves the shared charge for the next attacker")
		print("Spear at %d, first attack damage = %d, shared charges left = %d" % [slot, first.hp_lost, sim.effects.shared[&"enemy"].size()])
	var text: String = SHEET.build(unit(SPEAR)).body
	check("主目标" in text and "免疫穿透" in text and "每大回合最多 1 次" in text, "Spear sheet specifies target and limit")
	return true


func warlock_lane() -> bool:
	for slot: int in [2, 4]:
		var sim := battle({slot:unit(WARLOCK),6-slot:unit(GUARD)}, {2:unit(GUARD),4:unit(APOTHECARY)})
		var primary := sim.get_unit(&"enemy", slot)
		var other := sim.get_unit(&"enemy", 6-slot)
		for turn in range(4): sim.step()
		check(sim.effects.state(primary).has("magic_down") and not primary.is_healing_blocked, "First hit only marks the target")
		for turn in range(3): sim.step()
		check(primary.is_healing_blocked and not other.is_healing_blocked, "Second hit denies healing only to the marked primary")
		var before := primary.current_hp
		var other_before := other.current_hp
		var heal := sim.step()
		check(heal.actor == &"enemy:4" and heal.ultimate, "Enemy apothecary casts a real two-target heal")
		check(primary.current_hp == before and other.current_hp > other_before, "Only the other patient receives healing")
		print("Warlock at %d, healing to primary/other = %d/%d" % [slot, primary.current_hp-before, other.current_hp-other_before])
	var text: String = SHEET.build(unit(WARLOCK)).body
	check("目标已有" in text and "蚀魔" in text and "禁疗" in text and "每战最多 1 次" in text, "Warlock sheet specifies prerequisite and limit")
	return true


func leader(kind: String) -> RunUnit:
	var recruit := unit(GUARD)
	recruit.field_order = {"kind":kind, "slot":2, "attack":35, "cover":25}
	return recruit


func order_counters() -> bool:
	for aligned: bool in [false, true]:
		var slot := 5 if aligned else 4
		var drum := battle({2:unit(SWORD),slot:unit(ESCORT)}, {2:leader("drum")})
		var first := drum.step()
		check(first.type == (&"attack" if aligned else &"action_skipped"), "Escort faces the drummer's lane to preserve the first turn")
		var party := {2:unit(SPEAR),4:unit(SWORD)} if aligned else {2:unit(SWORD),4:unit(SPEAR)}
		var ward := battle(party, {2:leader("ward")})
		check((ward.step().hp_lost > 0) == aligned, "Only spear can open against the warded leader")
	var triage := battle({2:unit(GUARD),5:unit(WARLOCK)}, {2:leader("triage")})
	var enemy := triage.get_unit(&"enemy", 2)
	for next_round: int in [2, 3]:
		while triage.round_number < next_round and triage.phase == &"running":
			var before := enemy.current_hp
			var attack := triage.step()
			if triage.round_number == next_round:
				check(attack.target == enemy.entity_id and before > 0 and before < enemy.get_stats().max_hp, "Injured leader survives until the next round")
				check((attack.hp_before > before) == (next_round == 2), "Single warlock allows round two recovery and denies round three")
				print("Triage recovery round %d = %d" % [next_round, attack.hp_before-before])
		check(triage.round_number == next_round, "Reached triage round %d" % next_round)
	return true


func limited_effects() -> bool:
	var sim := battle({2:unit(SPEAR)})
	var actor := sim.get_unit(&"ally", 2)
	var front := sim.get_unit(&"enemy", 2)
	var rear := sim.get_unit(&"enemy", 5)
	effect(sim, front, front, "ward")
	effect(sim, rear, rear, "ward")
	var attack := act(sim, actor)
	check(attack.hp_lost > 0 and attack.targets[1].resolution.outcome == &"IMMUNE", "Secondary target retains normal ward resolution")
	check(act(sim, actor, false).resolution.outcome == &"IMMUNE", "Same-round repeat consumes the untouched primary ward")
	sim = battle({2:unit(WARLOCK)})
	actor = sim.get_unit(&"ally", 2)
	front = sim.get_unit(&"enemy", 2)
	act(sim, actor, false)
	effect(sim, front, front, "ward")
	act(sim, actor, false)
	check(not front.is_healing_blocked, "An immune hit cannot apply the healing block")
	act(sim, actor, false)
	check(front.is_healing_blocked, "The next real hit can still apply it")
	sim.round_number += 2
	sim.effects.begin_round()
	check(not front.is_healing_blocked, "Healing is restored after the following round")
	act(sim, actor, false)
	act(sim, actor, false)
	check(not front.is_healing_blocked, "Building erosion again cannot reapply the once-per-battle block")
	return true
