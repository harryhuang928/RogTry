extends SceneTree

const ROSTER := preload("res://data/characters/starter_roster.tres")
const FIELDS: Array[StringName] = [
	&"max_hp", &"physical_attack", &"magic_attack", &"physical_defense", &"magic_defense",
	&"speed", &"hit_rate", &"critical_rate", &"break_rate", &"evasion_rate",
	&"anti_critical_rate", &"block_rate",
]

var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	var cases: Array[StringName] = [
		&"test_retired_role_absent",
		&"test_exact_authored_roster", &"test_entry_and_skill_powers",
		&"test_hero_team_scope", &"test_repeat_entry_is_rejected",
		&"test_current_attack_selection", &"test_active_selection_is_dynamic",
		&"test_skill_resources_are_isolated", &"test_invalid_entry_is_atomic",
		&"test_explicit_wounds_are_not_overwritten",
	]
	for case: StringName in cases:
		if call(case) != true:
			_failures += 1
			push_error("%s did not complete" % case)
	if await test_roster_scene() != true:
		_failures += 1
		push_error("Roster scene test did not complete")
	print("STARTER_ROSTER_TESTS: %d cases, %d checks, %d failures" % [
		cases.size() + 1, _checks, _failures,
	])
	quit(1 if _failures > 0 else 0)


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(message)


func _create_party(prefix: String = "party") -> Array[BattleUnit]:
	var party: Array[BattleUnit] = []
	for index: int in range(ROSTER.characters.size()):
		var unit := RunUnit.create(ROSTER.characters[index], StringName("%s_run_%d" % [prefix, index]))
		party.append(BattleUnit.create_from_run(
			unit, StringName("%s_entity_%d" % [prefix, index]), &"ally", StringName("slot_%d" % index)
		))
	return party


func test_exact_authored_roster() -> bool:
	check(ROSTER.validation_errors().is_empty(), "Starter roster validates")
	check(ROSTER.characters.size() == 17, "Seventeen characters in the library")
	var names := ["守卫", "剑士", "法师", "勇者"]
	var professions := [0, 1, 1, 2]
	var expected := [
		[40000, 6000, 3000, 2000, 2000, 500, 1, 0.05, 0, 0, 0, 0.1],
		[20000, 15000, 1500, 500, 500, 700, 1, 0.05, 0.05, 0, 0, 0],
		[20000, 1500, 15000, 500, 500, 700, 1, 0.05, 0, 0.05, 0, 0],
		[20000, 6000, 6000, 2000, 2000, 700, 1, 0, 0, 0, 0, 0],
	]
	for index: int in range(4):
		var definition: CharacterDefinition = ROSTER.characters[index]
		check(definition.display_name == names[index], "Character name matches table")
		check(definition.profession == professions[index], "Profession matches table")
		for field_index: int in range(FIELDS.size()):
			check(is_equal_approx(float(definition.base_stats.get(FIELDS[field_index])),
				float(expected[index][field_index])), "%s.%s matches table" % [names[index], FIELDS[field_index]])
		check(is_equal_approx(definition.basic_skill.multiplier, 0.5), "Basic multiplier is 50%")
		check(is_equal_approx(definition.ultimate_skill.multiplier, 1.0), "Ultimate multiplier is 100%")
		check(definition.entry_passives.size() == 1 and is_equal_approx(
			definition.entry_passives[0].amount, 0.1), "Each character has its 10% entry passive")
		check((definition.hero_skill != null) == (index == 3), "Only hero has the hero skill")
	return true


func test_retired_role_absent() -> bool:
	check(not FileAccess.file_exists("res://data/characters/soldier.tres"), "Retired character resource removed")
	for character in ROSTER.characters:
		check(character.definition_id != &"soldier" and character.display_name != "小兵", "Retired role cannot be selected")
	# Includes legacy encounter resources, not only the current first-act pools.
	for file in DirAccess.get_files_at("res://data/run"):
		if not file.ends_with(".tres"): continue
		var resource = load("res://data/run/" + file)
		if resource is EncounterDefinition:
			check(resource.validation_errors().is_empty(), "Encounter remains valid: " + file)
			for character in resource.enemy_characters:
				check(character.definition_id != &"soldier" and character.display_name != "小兵", "Retired role cannot be an enemy: " + file)
	for seed_value in [8,42,293]:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var shop := RecruitmentShop.new()
		shop.initialize(ROSTER,rng)
		shop.open_shop(true)
		check(shop.stock.size() == 102, "Seventeen roles supply 102 cards")
		for card: Dictionary in shop.stock + shop.offers + shop.event_recruit_candidates():
			if card.is_empty(): continue
			check(ROSTER.characters[int(card.index)].definition_id != &"soldier", "Shop, refresh supply and event recruitment exclude retired role")
	return true


func test_entry_and_skill_powers() -> bool:
	var party := _create_party()
	check(BattleEntrySetup.apply(party), "Entry succeeds")
	var hp := [50000, 30000, 30000, 30000]
	var physical := [6600, 16500, 1500, 6600]
	var magic := [3000, 1500, 16500, 6000]
	var power := [6600.0, 16500.0, 16500.0, 6600.0]
	for index: int in range(4):
		var unit := party[index]
		check(unit.get_stats().max_hp == hp[index] and unit.current_hp == hp[index],
			"Hero grants +10000 max HP, then initializes full HP")
		check(unit.get_stats().physical_attack == physical[index], "Entry physical attack")
		check(unit.get_stats().magic_attack == magic[index], "Entry magic attack")
		var basic := unit.prepare_basic_attack()
		var ultimate := unit.prepare_ultimate_attack()
		check(is_equal_approx(basic.base_power, power[index] * 0.5), "Basic uses current higher attack")
		check(is_equal_approx(ultimate.base_power, power[index]), "Ultimate uses current higher attack")
		check(basic.damage_type == (AttackPayload.DamageType.MAGIC if index == 2
			else AttackPayload.DamageType.PHYSICAL), "Damage channel follows selected attack")
		check(ROSTER.characters[index].base_stats.max_hp == (40000 if index == 0 else 20000),
			"Entry effect does not modify shared definitions")
	return true


func test_hero_team_scope() -> bool:
	var party := _create_party()
	var enemy := BattleUnit.create_from_run(
		RunUnit.create(ROSTER.characters[0], &"enemy_run"), &"enemy_entity", &"enemy", &"front"
	)
	party.append(enemy)
	check(BattleEntrySetup.apply(party), "Mixed teams enter together")
	check(enemy.get_stats().max_hp == 40000 and enemy.current_hp == 40000, "Hero does not buff opponents")
	check(party[3].current_hp == 30000, "Hero buff includes the hero itself")
	return true


func test_repeat_entry_is_rejected() -> bool:
	var party := _create_party()
	BattleEntrySetup.apply(party)
	party[0].apply_damage(5000)
	check(not BattleEntrySetup.apply(party), "Entry cannot be replayed on the same entities")
	check(party[0].get_stats().max_hp == 50000 and party[0].current_hp == 45000,
		"Repeated entry cannot stack HP or refill wounds")
	check(party[1].get_stats().physical_attack == 16500, "Entry attack buff is not reapplied")
	return true


func test_current_attack_selection() -> bool:
	var individual := RunUnit.create(ROSTER.characters[2], &"upgraded_mage")
	individual.add_upgrade(StatModifier.create(&"attack_reward", &"reward", &"physical_attack", 30000))
	var unit := BattleUnit.create_from_run(individual, &"mage_entity", &"ally", &"front")
	var party: Array[BattleUnit] = [unit]
	BattleEntrySetup.apply(party)
	check(unit.get_stats().physical_attack == 34650 and unit.get_stats().magic_attack == 15000,
		"Passive selects current attack after run upgrades, not original character role")
	check(individual.get_stats().physical_attack == 31500, "Entry passive does not write into run")
	check(unit.prepare_basic_attack().damage_type == AttackPayload.DamageType.PHYSICAL,
		"Upgraded mage can use physical scaling")
	return true


func test_active_selection_is_dynamic() -> bool:
	var party := _create_party()
	BattleEntrySetup.apply(party)
	var unit := party[1]
	unit.add_temporary_modifier(StatModifier.create(&"magic_buff", &"buff", &"magic_attack", 30000))
	var attack := unit.prepare_basic_attack()
	check(attack.scaling_stat == &"magic_attack" and is_equal_approx(attack.base_power, 15750.0),
		"Active skill reads current values and preserves fractional skill power")
	check(unit.get_stats().physical_attack == 16500 and unit.get_stats().magic_attack == 31500,
		"Entry passive does not move to a different stat after entry")
	return true


func test_skill_resources_are_isolated() -> bool:
	var individual := RunUnit.create(ROSTER.characters[0], &"run")
	var returned := individual.get_basic_skill()
	returned.multiplier = 9.0
	check(is_equal_approx(individual.get_basic_skill().multiplier, 0.5), "Returned skill is defensive")
	var passives := individual.get_entry_passives()
	passives[0].amount = 9.0
	check(is_equal_approx(individual.get_entry_passives()[0].amount, 0.1), "Returned passive is defensive")
	var unit := BattleUnit.create_from_run(individual, &"unit", &"ally", &"front")
	check(is_equal_approx(unit.prepare_basic_attack().base_power, 3000.0), "Skill snapshot is independent")
	var party: Array[BattleUnit] = [unit]
	BattleEntrySetup.apply(party)
	check(is_equal_approx(unit.prepare_basic_attack().base_power, 3300.0), "Passive runs at explicit entry")
	return true


func test_invalid_entry_is_atomic() -> bool:
	var party := _create_party()
	party.append(party[0])
	check(not BattleEntrySetup.apply(party), "Duplicate battle entities are rejected")
	check(not party[0].entry_completed and party[0].get_stats().physical_attack == 6000,
		"Rejected entry does not partially mutate the party")
	return true


func test_explicit_wounds_are_not_overwritten() -> bool:
	var hero := BattleUnit.create_from_run(RunUnit.create(ROSTER.characters[3], &"hero_run"),
		&"hero_entity", &"ally", &"back")
	var wounded := BattleUnit.create_from_run(RunUnit.create(ROSTER.characters[0], &"guard_run"),
		&"guard_entity", &"ally", &"front", 8000)
	var party: Array[BattleUnit] = [hero, wounded]
	check(BattleEntrySetup.apply(party), "Explicit entry values are supported")
	check(wounded.get_stats().max_hp == 50000 and wounded.current_hp == 8000,
		"Explicit wounded entry remains caller-owned; normal new fights use full HP")
	return true


func test_roster_scene() -> bool:
	var packed := load("res://scenes/demo/starter_roster_demo.tscn") as PackedScene
	check(packed != null, "Roster scene loads")
	if packed == null:
		return false
	var demo := packed.instantiate() as Control
	root.add_child(demo)
	await process_frame
	var list := demo.get_node("%CharacterList") as ItemList
	var title := demo.get_node("%CharacterTitle") as Label
	var values := demo.get_node("%BattleValues") as Label
	var skills := demo.get_node("%SkillValues") as Label
	check(list.item_count == ROSTER.characters.size(), "Roster scene shows every selectable character")
	check(title.text.contains("守卫") and values.text.contains("50000 / 50000"), "Guard preview includes hero bonus")
	list.select(2)
	list.item_selected.emit(2)
	check(title.text.contains("法师") and skills.text.contains("8250.0（魔法）"), "Mage preview uses magical skill power")
	list.select(3)
	list.item_selected.emit(3)
	check(skills.text.contains("英雄技："), "Hero preview shows its own hero skill")
	list.select(0)
	list.item_selected.emit(0)
	check(values.text.contains("50000 / 50000") and skills.text.contains("3300.0（物理）"), "Guard preview includes HP and physical attack")
	var rebuild := demo.get_node("Margin/Layout/Footer/Rebuild") as Button
	rebuild.pressed.emit()
	check(values.text.contains("50000 / 50000"), "Rebuilding does not stack entry effects")
	demo.queue_free()
	await process_frame
	return true
