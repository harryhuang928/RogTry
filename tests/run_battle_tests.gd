extends SceneTree

const ROSTER := preload("res://data/characters/starter_roster.tres")
const FORMATION := preload("res://data/battle/block_formation.tres")
const RULES := preload("res://data/battle/prototype_battle_rules.tres")
const SCENE := preload("res://scenes/battle/minimal_battle.tscn")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	var cases: Array[StringName] = [
		&"test_formation_and_validation", &"test_speed_and_entry", &"test_round_order",
		&"test_dead_candidate", &"test_control_skip", &"test_targeting",
		&"test_damage_short_circuit", &"test_damage_channels", &"test_morale",
		&"test_confirmed_damage_parameters", &"test_subtraction_rounding_and_minimum",
		&"test_critical_and_block_damage",
		&"test_terminal_state", &"test_fresh_battle_initialization",
		&"test_round_overtime_boundary", &"test_action_overtime_boundary",
		&"test_overtime_bypasses_damage", &"test_overtime_rounding_and_death",
		&"test_overtime_double_death", &"test_skips_do_not_count_as_actions",
		&"test_overtime_reset", &"test_reproducibility",
	]
	for case: StringName in cases:
		if call(case) != true:
			_failures += 1
			push_error("%s did not complete" % case)
	if await test_scene_interaction() != true:
		_failures += 1
		push_error("Scene interaction test did not complete")
	print("BATTLE_TESTS: %d cases, %d checks, %d failures" % [cases.size() + 1, _checks, _failures])
	quit(1 if _failures > 0 else 0)


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(message)


func recruit(team: StringName, slot: int) -> RunUnit:
	var definition := ROSTER.characters[1].duplicate(true) as CharacterDefinition
	definition.base_stats = ROSTER.characters[1].base_stats.copy()
	definition.base_stats.max_hp = 10000000
	# Formula fixtures use explicit inputs independent from roster balance.
	definition.base_stats.physical_attack = 5000
	definition.base_stats.magic_attack = 500
	definition.base_stats.speed = 100 if team == &"ally" else 10
	definition.base_stats.hit_rate = 1.0
	definition.base_stats.evasion_rate = 0.0
	definition.base_stats.critical_rate = 0.0
	definition.base_stats.block_rate = 0.0
	definition.base_stats.break_rate = 0.0
	definition.entry_passives = []
	definition.hero_skill = null
	return RunUnit.create(definition, StringName("%s_%d" % [team, slot]))


func party(team: StringName, slots: Array[int]) -> Dictionary:
	var result: Dictionary = {}
	for slot: int in slots:
		result[slot] = recruit(team, slot)
	return result


func battle(ally_slots: Array[int] = [2, 4], enemy_slots: Array[int] = [2, 4]) -> BattleSimulation:
	var sim := BattleSimulation.new()
	sim.formation = FORMATION.duplicate(true) as FormationDefinition
	sim.rules = RULES.duplicate(true) as BattleRules
	sim.rules.max_rounds = 2
	check(sim.start(party(&"ally", ally_slots), party(&"enemy", enemy_slots), 7), "Valid battle starts")
	return sim


func test_formation_and_validation() -> bool:
	check(FORMATION.ordered_slots == PackedInt32Array([2, 4, 5, 6, 8]), "Block formation has five correct slots")
	check(FORMATION.action_order(2) == 1 and FORMATION.action_order(8) == 5, "Formation owns normal order")
	var sim := BattleSimulation.new()
	sim.formation = FORMATION
	sim.rules = RULES
	check(not sim.start(party(&"ally", [1]), party(&"enemy", [2]), 7), "Closed slot rejected")
	check(sim.units.is_empty(), "Invalid start is atomic")
	var duplicated := party(&"ally", [2])
	duplicated[4] = duplicated[2]
	check(not sim.start(duplicated, party(&"enemy", [2]), 7), "Duplicate recruit rejected")
	check(not sim.start({}, party(&"enemy", [2]), 7), "Empty party rejected")
	return true


func test_speed_and_entry() -> bool:
	var sim := BattleSimulation.new()
	sim.formation = FORMATION
	sim.rules = RULES
	var ally: Dictionary = {}
	for i: int in range(5):
		ally[FORMATION.ordered_slots[i]] = RunUnit.create(ROSTER.characters[i], StringName("roster_%d" % i))
	check(sim.start(ally, party(&"enemy", [2]), 123), "Authored roster starts")
	check(sim.first_team == &"ally" and sim.team_speeds[&"ally"] == 3200, "Speed sum selects side, not individual")
	check(sim.get_unit(&"ally", 2).current_hp == 50000, "Hero grants HP during battle entry")
	check(sim.get_unit(&"ally", 8).current_hp == 32000, "Standardbearer retains authored stats and hero bonus")
	check(sim.get_unit(&"ally", 2).get_stats().physical_attack == 6600, "Entry passive reused")
	check(ROSTER.characters[0].base_stats.max_hp == 40000, "Battle entry does not mutate authored data")
	return true


func test_round_order() -> bool:
	var sim := battle([2, 4, 8], [2])
	var actual: Array[StringName] = []
	for i: int in range(4):
		actual.append(sim.step().actor)
	check(actual == [&"ally:2", &"enemy:2", &"ally:4", &"ally:8"], "Exhausted side does not manufacture empty actions")
	var next := sim.step()
	check(next.actor == &"ally:2" and next.round == 2, "Next round rebuilds normal opportunities")
	return true


func test_dead_candidate() -> bool:
	var sim := battle()
	var dead := sim.get_unit(&"enemy", 2)
	dead.apply_damage(dead.current_hp)
	check(sim.step().actor == &"ally:2", "First ally acts")
	check(sim.step().actor == &"enemy:4", "Dead candidate skipped within same side opportunity")
	check(sim.step().actor == &"ally:4", "Normal rotation resumes after skip")
	return true


func test_control_skip() -> bool:
	var sim := battle()
	sim.skip_normal_once(&"enemy:2")
	sim.step()
	var skipped := sim.step()
	check(skipped.type == &"action_skipped" and skipped.actor == &"enemy:2", "Controlled candidate consumes opportunity")
	check(sim.get_unit(&"enemy", 2).current_morale == 75, "Control skip grants no attack morale")
	check(sim.step().actor == &"ally:4", "Control passes window to opposite side")
	return true


func test_targeting() -> bool:
	var sim := battle([2, 4], [2, 4, 5, 6, 8])
	var actor := sim.get_unit(&"ally", 2)
	check(sim.select_target(actor).slot_id == &"2", "Same row front selected first")
	var front := sim.get_unit(&"enemy", 2)
	front.apply_damage(front.current_hp)
	check(sim.select_target(actor).slot_id == &"5", "Same row middle follows front")
	var middle := sim.get_unit(&"enemy", 5)
	middle.apply_damage(middle.current_hp)
	check(sim.select_target(actor).slot_id == &"8", "Same row back remains protected until middle dies")
	var back := sim.get_unit(&"enemy", 8)
	back.apply_damage(back.current_hp)
	check(sim.select_target(actor).slot_id == &"4", "Empty row falls back by depth and slot")
	return true


func modifier(unit: BattleUnit, field: StringName, value: float) -> void:
	unit.add_temporary_modifier(StatModifier.create(field, &"test", field, value))


func test_damage_short_circuit() -> bool:
	var sim := battle([2], [2])
	var attacker := sim.get_unit(&"ally", 2)
	var target := sim.get_unit(&"enemy", 2)
	modifier(attacker, &"critical_rate", 1.0)
	modifier(target, &"evasion_rate", 1.0)
	modifier(target, &"block_rate", 1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 15
	var initial_rng_state := rng.state
	var miss := DamageResolver.resolve(attacker, target, attacker.prepare_basic_attack(), sim.rules, rng)
	check(miss.outcome == &"MISS" and miss.damage == 0, "Guaranteed miss deals zero")
	check(miss.block == &"not_checked" and miss.critical == &"not_checked", "Miss short circuits both later stages")
	check(miss.block_probability == null and miss.critical_probability == null,
		"Miss does not evaluate later probability comparisons")
	check(not miss.has("defense") and not miss.has("damage_before_rounding"),
		"Miss does not calculate damage or receive minimum damage")
	check(rng.state == initial_rng_state, "Probability 0/1 does not consume RNG")
	target.remove_temporary_from_source(&"test")
	modifier(target, &"block_rate", 1.0)
	var blocked := DamageResolver.resolve(attacker, target, attacker.prepare_basic_attack(), sim.rules, rng)
	check(blocked.outcome == &"BLOCK" and blocked.critical == &"not_checked", "Block preempts guaranteed critical")
	check(blocked.critical_probability == null, "Block does not evaluate critical comparison")
	target.remove_temporary_from_source(&"test")
	var crit := DamageResolver.resolve(attacker, target, attacker.prepare_basic_attack(), sim.rules, rng)
	check(crit.outcome == &"CRITICAL", "Unblocked attack reaches critical stage")
	return true


func test_damage_channels() -> bool:
	var sim := battle([2], [2])
	var attacker := sim.get_unit(&"ally", 2)
	var target := sim.get_unit(&"enemy", 2)
	modifier(target, &"physical_defense", 9500)
	var rng := RandomNumberGenerator.new()
	var physical := DamageResolver.resolve(attacker, target, attacker.prepare_basic_attack(), sim.rules, rng)
	check(physical.defense == 10000 and physical.damage == 100, "Defense above physical power still takes minimum hit damage")
	modifier(attacker, &"magic_attack", 9600)
	var magic := DamageResolver.resolve(attacker, target, attacker.prepare_basic_attack(), sim.rules, rng)
	check(magic.damage_type == AttackPayload.DamageType.MAGIC and magic.defense == 500, "Higher magic attack switches channel")
	check(magic.damage == 4550, "Magic power 5050 minus defense 500 yields 4550")
	return true


func test_confirmed_damage_parameters() -> bool:
	check(is_equal_approx(RULES.critical_multiplier, 2.0), "Authored critical damage is 200%")
	check(is_equal_approx(RULES.block_damage_reduction, 0.25), "Authored block reduction is 25%")
	check(RULES.minimum_damage == 100, "Authored minimum hit damage is 100")
	var defaults := BattleRules.new()
	check(is_equal_approx(defaults.critical_multiplier, RULES.critical_multiplier)
		and is_equal_approx(defaults.block_damage_reduction, RULES.block_damage_reduction)
		and defaults.minimum_damage == RULES.minimum_damage,
		"New rule resources use the same confirmed defaults")
	defaults.minimum_damage = 0
	check(not defaults.validation_errors().is_empty(), "Invalid minimum damage is rejected")
	return true


func test_subtraction_rounding_and_minimum() -> bool:
	var sim := battle([2], [2])
	var attacker := sim.get_unit(&"ally", 2)
	var target := sim.get_unit(&"enemy", 2)
	var rng := RandomNumberGenerator.new()
	var payload := attacker.prepare_basic_attack()
	var expected := [[2750.0, 2250], [1734.5, 1235], [625.0, 125], [525.0, 100], [500.0, 100], [400.0, 100], [0.0, 100]]
	for pair: Array in expected:
		payload.base_power = float(pair[0])
		var resolution := DamageResolver.resolve(attacker, target, payload, sim.rules, rng)
		check(resolution.damage == int(pair[1]), "Subtraction and minimum for power %s" % pair[0])
		check(resolution.outcome == &"NORMAL", "Minimum damage does not change the attack outcome")
	payload = attacker.prepare_basic_attack()
	var skill_damage := DamageResolver.resolve(attacker, target, payload, sim.rules, rng)
	check(skill_damage.damage == 2000, "Skill power is attack 5000 times 0.5, then minus defense 500")
	return true


func test_critical_and_block_damage() -> bool:
	var sim := battle([2], [2])
	var attacker := sim.get_unit(&"ally", 2)
	var target := sim.get_unit(&"enemy", 2)
	var rng := RandomNumberGenerator.new()
	var payload := attacker.prepare_basic_attack()
	payload.base_power = 2750
	modifier(attacker, &"critical_rate", 1.0)
	var critical := DamageResolver.resolve(attacker, target, payload, sim.rules, rng)
	check(critical.outcome == &"CRITICAL" and critical.damage == 4500,
		"Critical: (2750 - 500) times 2 equals 4500")
	modifier(target, &"block_rate", 1.0)
	var blocked := DamageResolver.resolve(attacker, target, payload, sim.rules, rng)
	check(blocked.outcome == &"BLOCK" and blocked.damage == 1688,
		"Block: (2750 - 500) times 0.75 rounds upward from 1687.5 to 1688")
	check(blocked.critical == &"not_checked", "A successful block does not multiply by critical damage")
	target.remove_temporary_from_source(&"test")
	payload.base_power = 625
	var fractional := DamageResolver.resolve(attacker, target, payload, sim.rules, rng)
	check(fractional.damage == 250, "Preserve precision in the new unit: (625 - 500) times 2 equals 250")
	payload.base_power = 525
	var tiny := DamageResolver.resolve(attacker, target, payload, sim.rules, rng)
	check(tiny.damage == 100, "Minimum is applied after critical: ceil(25 times 2) is below the 100 minimum")
	payload.base_power = 400
	check(DamageResolver.resolve(attacker, target, payload, sim.rules, rng).damage == 100,
		"Defense exceeding power does not create negative or healing damage")
	return true


func test_morale() -> bool:
	var sim := battle([2], [2])
	var actor := sim.get_unit(&"ally", 2)
	var target := sim.get_unit(&"enemy", 2)
	var basic := sim.step()
	check(not basic.ultimate and actor.current_morale == 75, "Normal attack grants configured morale")
	check(target.current_morale == 75, "Living hit target gains morale")
	sim.step()
	actor.gain_morale(100)
	var ultimate := sim.step()
	check(ultimate.ultimate and ultimate.actor_morale_before == 100, "Threshold automatically chooses ultimate")
	check(ultimate.actor_morale_after == 0, "Ultimate pays once without basic attack income")
	var miss_sim := battle([2], [2])
	modifier(miss_sim.get_unit(&"enemy", 2), &"evasion_rate", 1.0)
	var missed := miss_sim.step()
	check(missed.actor_morale_after == 75 and missed.target_morale_after == 50, "Miss grants attack income but not received-hit income")
	return true


func test_terminal_state() -> bool:
	var sim := battle([2], [2])
	var target := sim.get_unit(&"enemy", 2)
	target.apply_damage(target.current_hp - 1)
	var event := sim.step()
	check(event.hp_lost == 1 and event.resolution.damage > 1, "Computed damage and actual HP loss stay distinct")
	check(target.current_morale == 50, "Dead target gains no morale")
	check(sim.result == &"ally" and sim.phase == &"finished", "Last death ends fight immediately")
	var count := sim.events.size()
	check(sim.step().is_empty() and sim.events.size() == count, "Ended battle cannot act or duplicate result")
	var loss := battle([2], [2])
	loss.get_unit(&"ally", 2).apply_damage(10000000)
	loss.step()
	check(loss.result == &"enemy", "Defeat path")
	var draw := battle([2], [2])
	for unit: BattleUnit in draw.units:
		unit.apply_damage(unit.current_hp)
	draw.step()
	check(draw.result == &"draw", "Both dead is draw")
	return true


func test_fresh_battle_initialization() -> bool:
	check(RULES.initial_morale == 50 and RULES.max_rounds == 20 and RULES.max_actions == 200,
		"Confirmed initialization and overtime thresholds are authored")
	check(is_equal_approx(RULES.overtime_hp_loss_ratio, 0.2), "Overtime removes 20 percent of max HP")
	var sim := battle([2], [2])
	for fighter: BattleUnit in sim.units:
		check(fighter.current_hp == fighter.get_stats().max_hp and fighter.current_morale == 50,
			"Both sides enter full HP and 50 morale")
	# The battle contract overrides per-character initial morale from legacy resources.
	var definition := ROSTER.characters[0].duplicate(true) as CharacterDefinition
	definition.resource_profile = definition.resource_profile.copy()
	definition.resource_profile.initial_morale = 0
	var recruits := {2: RunUnit.create(definition, &"legacy_zero")}
	var fresh := BattleSimulation.new()
	fresh.formation = FORMATION
	fresh.rules = RULES
	check(fresh.start(recruits, party(&"enemy", [2]), 7), "Legacy resource can enter battle")
	check(fresh.get_unit(&"ally", 2).current_morale == 50, "Battle initial morale overrides stale character profile")
	check(recruits[2].get_resource_profile().initial_morale == 0, "Battle initialization does not mutate recruit")
	return true


func test_round_overtime_boundary() -> bool:
	var sim := battle([2], [2])
	sim.rules.max_rounds = 20
	sim.rules.max_actions = 999
	var event: Dictionary
	for index: int in range(40):
		event = sim.step()
	check(sim.round_number == 20 and sim.action_number == 40 and not sim.overtime_active,
		"Completing round 20 does not charge its last action")
	check(event.direct_hp_lost == 0 and sim.phase == &"running", "Threshold no longer ends battle")
	event = sim.step()
	check(event.round == 21 and sim.overtime_active, "Round 21 activates overtime independently of action cap")
	check(event.direct_hp_lost == 2000000 and event.actor == &"ally:2", "Acting ally loses 20 percent maximum HP")
	event = sim.step()
	check(event.direct_hp_lost == 2000000 and event.actor == &"enemy:2", "Same overtime rule applies to enemy")
	return true


func test_action_overtime_boundary() -> bool:
	var sim := battle([2], [2])
	sim.rules.max_rounds = 999
	sim.rules.max_actions = 200
	var event: Dictionary
	for index: int in range(200):
		event = sim.step()
	check(sim.action_number == 200 and not sim.overtime_active and event.direct_hp_lost == 0,
		"Action 200 completes without overtime HP loss")
	event = sim.step()
	check(sim.action_number == 201 and sim.overtime_active and sim.round_number < 999,
		"Action 201 activates overtime without waiting for round cap")
	check(event.direct_hp_lost == 2000000, "Action threshold charges current actor")
	var activations := 0
	for item: Dictionary in sim.events:
		if item.type == &"overtime_started":
			activations += 1
	check(activations == 1, "Overtime activation recorded exactly once")
	return true


func test_overtime_bypasses_damage() -> bool:
	var sim := battle([2], [2])
	sim.rules.max_actions = 1
	for unit: BattleUnit in sim.units:
		modifier(unit, &"hit_rate", -1.0)
		modifier(unit, &"physical_defense", 99999900)
		modifier(unit, &"block_rate", 1.0)
	sim.step()
	var enemy := sim.get_unit(&"enemy", 2)
	var before := enemy.current_hp
	var event := sim.step()
	check(event.resolution.outcome == &"MISS" and event.hp_lost == 0, "Miss still counts as a completed action")
	check(before - enemy.current_hp == 2000000, "Self HP loss bypasses accuracy, defense and block")
	check(enemy.current_morale == 75, "Direct HP loss gives no received-hit morale")
	var direct_event: Dictionary = {}
	for item: Dictionary in sim.events:
		if item.type == &"overtime_hp_lost":
			direct_event = item
	check(not direct_event.is_empty() and not direct_event.has("resolution"), "Direct loss uses a separate non-damage event")
	check(direct_event.hp_before == before and direct_event.hp_after == enemy.current_hp,
		"Direct loss record preserves actual before/after HP")
	return true


func test_overtime_rounding_and_death() -> bool:
	var sim := battle([2], [2])
	sim.rules.max_actions = 1
	sim.step()
	var actor := sim.get_unit(&"enemy", 2)
	modifier(actor, &"max_hp", 3.0)
	var event := sim.step()
	check(event.direct_hp_lost == 2000001, "20 percent of 10000003 max HP rounds upward")
	var fatal := battle([2], [2])
	fatal.rules.max_actions = 1
	fatal.step()
	var doomed := fatal.get_unit(&"enemy", 2)
	doomed.apply_damage(doomed.current_hp - 1)
	event = fatal.step()
	check(event.type == &"attack" and event.actor == &"enemy:2", "Doomed actor finishes its skill before self-cost")
	check(event.direct_hp_lost == 1 and doomed.current_hp == 0, "Direct loss clamps at remaining HP")
	check(fatal.phase == &"finished" and fatal.result == &"ally", "Self-cost death participates in normal victory checks")
	var count := fatal.events.size()
	check(fatal.step().is_empty() and fatal.events.size() == count, "Fatal cost cannot duplicate terminal result")
	return true


func test_overtime_double_death() -> bool:
	var sim := battle([2], [2])
	sim.rules.max_actions = 1
	sim.step()
	for unit: BattleUnit in sim.units:
		unit.apply_damage(unit.current_hp - 1)
	var event := sim.step()
	check(event.hp_after == 0 and event.actor_hp_after_cost == 0,
		"Last enemy kill does not waive the actor's self-cost")
	check(sim.result == &"draw" and sim.events.back().type == &"battle_ended",
		"Both deaths settle before terminal evaluation")
	return true


func test_skips_do_not_count_as_actions() -> bool:
	var sim := battle()
	sim.rules.max_actions = 1
	sim.skip_normal_once(&"ally:2")
	var skipped := sim.step()
	check(skipped.type == &"action_skipped" and sim.action_number == 0,
		"Control consumes normal opportunity without counting a completed action")
	var first := sim.step()
	check(first.action == 1 and first.direct_hp_lost == 0, "Skipped opportunity cannot advance action threshold")
	var second := sim.step()
	check(second.action == 2 and second.direct_hp_lost == 2000000, "Second actual skill pays cost")
	sim.skip_normal_once(&"enemy:4")
	var unit := sim.get_unit(&"enemy", 4)
	var before := unit.current_hp
	skipped = sim.step()
	check(skipped.type == &"action_skipped" and sim.action_number == 2 and unit.current_hp == before,
		"Control skip in overtime pays no self-cost")
	return true


func test_overtime_reset() -> bool:
	var sim := battle([2], [2])
	sim.rules.max_rounds = 1
	check(sim.run_to_end() in [&"ally", &"enemy", &"draw"], "Overtime eventually reaches a living-unit result")
	check(sim.overtime_active, "First battle reached overtime")
	check(sim.start(party(&"ally", [2]), party(&"enemy", [2]), 7), "Same simulation can start a fresh battle after finishing")
	check(not sim.overtime_active and sim.action_number == 0 and sim.round_number == 1,
		"New battle resets overtime and all counters")
	for unit: BattleUnit in sim.units:
		check(unit.current_hp == 10000000 and unit.current_morale == 50, "New battle restores full HP and 50 morale")
	return true


func test_reproducibility() -> bool:
	var a := battle()
	var b := battle()
	for sim: BattleSimulation in [a, b]:
		modifier(sim.get_unit(&"ally", 2), &"critical_rate", 0.5)
		modifier(sim.get_unit(&"enemy", 2), &"evasion_rate", 0.5)
		sim.run_to_end()
	check(a.events == b.events, "Same seed/state produces identical full event trace")
	return true


func test_scene_interaction() -> bool:
	var ui := SCENE.instantiate() as Control
	root.add_child(ui)
	await process_frame
	check(ui.mode == &"formation", "Scene opens in formation mode")
	var enemy_ids: Array[StringName] = []
	for slot: int in FORMATION.ordered_slots:
		var guard: BattleUnit = ui.simulation.get_unit(&"enemy", slot)
		check(guard != null and guard.definition_id == &"guard", "Every enemy formation slot holds a guard")
		if guard == null:
			return false
		check(guard.source_run_unit_id not in enemy_ids, "Same-species enemies have independent recruit identities")
		enemy_ids.append(guard.source_run_unit_id)
		check(guard.current_hp == 40000 and guard.current_morale == 50, "Each guard enters full HP and 50 morale")
	check(ui.place_character(2, 2), "Mage can be moved to front")
	check(ui.placements[2] == 2 and ui.placements[8] == 0, "Occupied positions swap without duplicates")
	check(not ui.place_character(0, 1), "UI rejects blocked formation slot")
	(ui.get_node("%StartButton") as Button).pressed.emit()
	(ui.get_node("ActionTimer") as Timer).stop()
	check(ui.mode == &"battle" and (ui.get_node("%StartButton") as Button).disabled, "Start locks formation")
	check(not ui.place_character(0, 4), "Battle input cannot move a fighter")
	var safety := 0
	while ui.mode == &"battle" and safety < 1100:
		ui._advance_battle()
		safety += 1
	check(ui.mode == &"result" and ui.simulation.result in [&"ally", &"enemy", &"draw"],
		"Five-guard test encounter finishes with a valid battle result")
	check(not (ui.get_node("%ReturnButton") as Button).disabled, "Result enables formation return")
	(ui.get_node("%ReturnButton") as Button).pressed.emit()
	check(ui.mode == &"formation" and ui.simulation.action_number == 0, "Reforming resets battle progress")
	check(ui.simulation.get_unit(&"ally", 2).current_hp == 30000, "New entry resets HP without stacking hero effect")
	check(ui.simulation.get_unit(&"ally", 2).current_morale == 50, "New entry resets morale to 50")
	check(ui.placements[2] == 2, "Reforming preserves player's arrangement")
	await process_frame
	check(ui.get_node("%StartButton").get_global_rect().end.y <= ui.size.y + 1.0, "Main controls fit viewport")
	ui.queue_free()
	await process_frame
	return true
