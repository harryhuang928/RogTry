extends SceneTree
## Run with: godot --headless --path . --script res://tests/run_unit_model_tests.gd

const SAMPLE := preload("res://data/characters/sample_guard.tres")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	var cases: Array[StringName] = [
		&"test_authored_resource", &"test_recruits_are_independent",
		&"test_modifier_ownership", &"test_modifier_math_and_replacement",
		&"test_probability_values", &"test_battle_snapshot",
		&"test_battle_temporary_isolation", &"test_health_boundaries",
		&"test_morale_boundaries", &"test_explicit_entry_state",
		&"test_invalid_model_input",
	]
	for case: StringName in cases:
		if call(case) != true:
			_failures += 1
			push_error("%s did not complete" % case)
	if await test_demo_controls() != true:
		_failures += 1
		push_error("Demo interaction test did not complete")
	print("UNIT_MODEL_TESTS: %d cases, %d checks, %d failures" % [
		cases.size() + 1, _checks, _failures,
	])
	quit(1 if _failures > 0 else 0)


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(message)


func test_authored_resource() -> bool:
	check(SAMPLE is CharacterDefinition, "Sample loads as CharacterDefinition")
	check(SAMPLE.validation_errors().is_empty(), "Sample base values validate")
	check(UnitStats.NUMERIC_FIELDS.size() == 6 and UnitStats.RATE_FIELDS.size() == 6,
		"The model exposes the agreed twelve core stats")
	check(is_equal_approx(SAMPLE.base_stats.hit_rate, 1.1), "Hit is authored, not implicitly added")
	return true


func test_recruits_are_independent() -> bool:
	var a := RunUnit.create(SAMPLE, &"run_a")
	var b := RunUnit.create(SAMPLE, &"run_b")
	check(a.add_upgrade(StatModifier.create(&"hp_up", &"reward", &"max_hp", 20000)),
		"A accepts a run upgrade")
	check(a.get_stats().max_hp == 140000, "A receives the upgrade")
	check(b.get_stats().max_hp == 120000, "B does not inherit A's upgrade")
	check(SAMPLE.base_stats.max_hp == 120000, "Shared definition is unchanged")
	check(a.definition_id == b.definition_id and a.run_unit_id != b.run_unit_id,
		"Same character definition can have distinct individual IDs")
	return true


func test_modifier_ownership() -> bool:
	var unit := RunUnit.create(SAMPLE, &"run")
	var modifier := StatModifier.create(&"attack_up", &"reward", &"physical_attack", 2000)
	unit.add_upgrade(modifier)
	modifier.amount = 999
	check(unit.get_stats().physical_attack == 14000, "Installed upgrade owns its values")
	var entries := unit.get_upgrades()
	entries[0].amount = 777
	check(unit.get_stats().physical_attack == 14000, "Returned upgrade list is defensive")
	var stats := unit.get_stats()
	stats.physical_attack = 88800
	check(unit.get_stats().physical_attack == 14000, "Returned stats cannot mutate the unit")
	var profile := unit.get_resource_profile()
	profile.morale_capacity = 999
	check(unit.get_resource_profile().morale_capacity == 100, "Resource profile is defensive")
	return true


func test_modifier_math_and_replacement() -> bool:
	var unit := RunUnit.create(SAMPLE, &"run")
	unit.add_upgrade(StatModifier.create(&"percent", &"reward", &"physical_attack", 0.25,
		StatModifier.Operation.PERCENT))
	unit.add_upgrade(StatModifier.create(&"flat", &"reward", &"physical_attack", 2000))
	check(unit.get_stats().physical_attack == 17500, "Flat bonuses are applied before percent")
	unit.add_upgrade(StatModifier.create(&"flat", &"reward", &"physical_attack", 4000))
	check(unit.get_stats().physical_attack == 20000, "Same modifier ID replaces, not duplicates")
	check(unit.get_upgrades().size() == 2, "Replacement keeps a single installed modifier")
	check(unit.remove_upgrades_from_source(&"reward") == 2, "Source removal removes its effects")
	check(unit.get_stats().physical_attack == 12000, "Removing a source restores the base")
	unit.add_upgrade(StatModifier.create(&"fraction", &"test", &"physical_attack", 0.9))
	check(unit.get_stats().physical_attack == 12000, "Numeric values are floored")
	unit.add_upgrade(StatModifier.create(&"negative", &"test", &"physical_defense", -99900))
	check(unit.get_stats().physical_defense == 0, "Defense cannot fall below zero")
	return true


func test_probability_values() -> bool:
	var unit := RunUnit.create(SAMPLE, &"run")
	unit.add_upgrade(StatModifier.create(&"hit_up", &"reward", &"hit_rate", 0.5))
	unit.add_upgrade(StatModifier.create(&"crit_down", &"effect", &"critical_rate", -0.3))
	check(is_equal_approx(unit.get_stats().hit_rate, 1.6), "Rate overflow is retained")
	check(is_equal_approx(unit.get_stats().critical_rate, -0.2), "Rate debuffs retain negative values")
	check(not unit.add_upgrade(StatModifier.create(&"bad", &"reward", &"hit_rate", 0.2,
		StatModifier.Operation.PERCENT)), "Relative probability multiplication is rejected")
	check(is_equal_approx(SAMPLE.base_stats.hit_rate, 1.1), "Probability template remains unchanged")
	return true


func test_battle_snapshot() -> bool:
	var unit := RunUnit.create(SAMPLE, &"run")
	var first := BattleUnit.create_from_run(unit, &"entity_a", &"ally", &"front")
	unit.add_upgrade(StatModifier.create(&"attack_up", &"reward", &"physical_attack", 2000))
	var next := BattleUnit.create_from_run(unit, &"entity_b", &"ally", &"front")
	check(first.get_stats().physical_attack == 12000, "Existing battle is a frozen entry snapshot")
	check(next.get_stats().physical_attack == 14000, "Next battle takes the new run values")
	check(first.source_run_unit_id == unit.run_unit_id, "Battle tracks its source individual")
	var returned := first.get_stats()
	returned.max_hp = 99900
	check(first.get_stats().max_hp == 120000, "Returned battle stats are defensive")
	return true


func test_battle_temporary_isolation() -> bool:
	var unit := RunUnit.create(SAMPLE, &"run")
	var a := BattleUnit.create_from_run(unit, &"a", &"ally", &"front")
	var b := BattleUnit.create_from_run(unit, &"b", &"enemy", &"front")
	var modifier := StatModifier.create(&"battle_up", &"buff", &"physical_attack", 0.5,
		StatModifier.Operation.PERCENT)
	check(a.add_temporary_modifier(modifier), "Battle accepts a temporary buff")
	modifier.amount = 9.0
	check(a.get_stats().physical_attack == 18000, "Battle owns its temporary modifier")
	check(b.get_stats().physical_attack == 12000, "Other entity is unaffected")
	check(unit.get_stats().physical_attack == 12000, "Battle buff does not write into run")
	var returned := a.get_temporary_modifiers()
	returned[0].amount = 8.0
	check(a.get_stats().physical_attack == 18000, "Returned battle modifiers are defensive")
	check(a.remove_temporary_from_source(&"buff") == 1, "Temporary source can be removed")
	check(a.get_stats().physical_attack == 12000, "Removing temporary effects restores entry values")
	return true


func test_health_boundaries() -> bool:
	var unit := RunUnit.create(SAMPLE, &"run")
	var battle := BattleUnit.create_from_run(unit, &"a", &"ally", &"front")
	check(battle.apply_damage(40000) == 40000 and battle.current_hp == 80000, "Damage affects current HP")
	check(battle.apply_damage(-10000) == 0 and battle.current_hp == 80000, "Negative damage cannot heal")
	check(battle.heal(100000) == 40000 and battle.current_hp == 120000, "Heal respects max HP")
	battle.add_temporary_modifier(StatModifier.create(&"hp_up", &"buff", &"max_hp", 20000))
	check(battle.current_hp == 120000 and battle.get_stats().max_hp == 140000,
		"Increasing max HP does not implicitly heal")
	battle.heal(20000)
	battle.remove_temporary_from_source(&"buff")
	check(battle.current_hp == 120000, "Removing max-HP buff clamps excess current HP")
	check(battle.apply_damage(999900) == 120000 and not battle.is_alive(), "Overkill returns actual HP loss")
	check(battle.heal(10000) == 0 and battle.current_hp == 0, "Ordinary healing does not revive")
	check(unit.get_stats().max_hp == 120000, "Death does not change the run template")
	return true


func test_morale_boundaries() -> bool:
	var battle := BattleUnit.create_from_run(RunUnit.create(SAMPLE, &"run"), &"a", &"ally", &"front")
	check(battle.current_morale == 50, "Initial morale comes from authored profile")
	check(battle.gain_morale(80) == 50 and battle.current_morale == 100, "Morale respects capacity")
	check(not battle.try_spend_morale(101) and battle.current_morale == 100,
		"Failed payment is atomic")
	check(not battle.try_spend_morale(-1), "Negative resource payment is rejected")
	check(battle.try_spend_morale(75) and battle.current_morale == 25, "Valid payment deducts once")
	check(battle.gain_morale(-10) == 0 and battle.current_morale == 25, "Negative gain cannot spend")
	return true


func test_explicit_entry_state() -> bool:
	var unit := RunUnit.create(SAMPLE, &"run")
	var wounded := BattleUnit.create_from_run(unit, &"a", &"ally", &"front", 30000, 20)
	check(wounded.current_hp == 30000 and wounded.current_morale == 20,
		"Caller can supply battle entry values without fixing a carryover policy")
	var fresh := BattleUnit.create_from_run(unit, &"b", &"ally", &"front")
	check(fresh.current_hp == 120000 and fresh.current_morale == 50,
		"New battle does not inherit previous runtime damage or morale")
	var capped := BattleUnit.create_from_run(unit, &"c", &"ally", &"front", 999900, 9999)
	check(capped.current_hp == 120000 and capped.current_morale == 100, "Explicit entry is bounded")
	var dead := BattleUnit.create_from_run(unit, &"d", &"ally", &"front", 0, 0)
	check(not dead.is_alive() and dead.current_morale == 0, "Explicit zero values are preserved")
	return true


func test_invalid_model_input() -> bool:
	check(RunUnit.create(SAMPLE, &"") == null, "Individual ID is required")
	check(RunUnit.create(null, &"run") == null, "Definition is required")
	var definition := CharacterDefinition.new()
	check(not definition.validation_errors().is_empty(), "Missing authoring data reports validation errors")
	var unit := RunUnit.create(SAMPLE, &"run")
	check(not unit.add_upgrade(StatModifier.create(&"unknown", &"reward", &"luck", 1)),
		"Unknown stats are rejected")
	check(not unit.add_upgrade(StatModifier.create(&"invalid", &"reward", &"speed", NAN)),
		"Non-finite modifiers are rejected")
	check(BattleUnit.create_from_run(unit, &"entity", &"", &"front") == null,
		"Battle team is required")
	check(BattleUnit.create_from_run(unit, &"entity", &"ally", &"front", -2) == null,
		"Unsupported negative entry values are rejected")
	return true


func test_demo_controls() -> bool:
	var packed := load("res://scenes/demo/unit_model_demo.tscn") as PackedScene
	check(packed != null, "Demo scene loads")
	if packed == null:
		return false
	var demo := packed.instantiate() as Control
	root.add_child(demo)
	await process_frame
	var definition_label := demo.get_node("%DefinitionValues") as Label
	var run_label := demo.get_node("%RunValues") as Label
	var battle_label := demo.get_node("%BattleValues") as Label
	var unchanged_definition := definition_label.text
	_press(demo, "UpgradeAttack")
	_press(demo, "UpgradeHp")
	check(run_label.text.contains("14000 / 5000") and run_label.text.contains("140000"),
		"Demo run upgrade buttons update the individual")
	check(battle_label.text.contains("12000 / 5000") and battle_label.text.contains("120000 / 120000"),
		"Demo keeps existing battle snapshot until rebuilding")
	_press(demo, "Rebuild")
	check(battle_label.text.contains("14000 / 5000") and battle_label.text.contains("140000 / 140000"),
		"Demo rebuild uses upgraded individual")
	_press(demo, "Buff")
	check(battle_label.text.contains("16800 / 5000"), "Demo temporary buff applies")
	_press(demo, "Damage")
	check(battle_label.text.contains("130000 / 140000"), "Demo damage button updates current HP")
	_press(demo, "Heal")
	check(battle_label.text.contains("140000 / 140000"), "Demo heal button updates current HP")
	_press(demo, "Morale")
	check(battle_label.text.contains("75 / 100"), "Demo morale button updates the resource")
	_press(demo, "RemoveBuff")
	check(battle_label.text.contains("14000 / 5000"), "Demo removal restores entry attack")
	check(definition_label.text == unchanged_definition, "Demo interactions leave template unchanged")
	_press(demo, "Reset")
	check(run_label.text.contains("12000 / 5000") and battle_label.text.contains("120000 / 120000"),
		"Demo reset creates clean individuals and battle state")
	demo.queue_free()
	await process_frame
	return true


func _press(demo: Control, button_name: String) -> void:
	var button := demo.get_node("Margin/Layout/Actions/" + button_name) as Button
	button.pressed.emit()
