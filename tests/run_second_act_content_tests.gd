extends SceneTree
## Authored B/A + three equipped items fixture, not a naturally purchased campaign.
const CONTENT = preload("res://scripts/run/second_act_content.gd")
const ROSTER = preload("res://data/characters/starter_roster.tres")
const OUTPUT := "res://.godot/supply-choices-20261218/act-two/"
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(label)

func run() -> void:
	var act: ActDefinition = CONTENT.create_act()
	check(act.validation_errors().is_empty(), "Second act validates: " + str(act.validation_errors()))
	check(act.weak_encounters.size() == 8 and act.regular_encounters.size() == 8 and act.elite_encounters.size() == 4 and act.boss_encounters.size() == 2, "Expanded chapter pools")
	check(act.rows + 1 == 12 and act.columns == 7 and act.treasure_row == 9, "Twelve stops including the boss")
	check(not act.teaching_encounters_enabled and not act.exam_encounters_enabled and not act.content_encounters_enabled, "No first-act pool leakage")
	check(act.relics_enabled and act.encounter_buffs_enabled and not act.rest_enabled and not act.standalone_shops, "Chapter gameplay flags")
	check(act.events.size() == 6 and act.events[0].choice_kind == &"crossroad_supplies", "Six events with unconditional fallback")
	var map := ActMapGenerator.generate(act, "second-content-20261208")
	check(map.is_valid(), "Second act map: " + str(map.errors))
	for node: RunMapNode in map.nodes.values():
		if node.encounter == null: continue
		check(String(node.encounter.id).begins_with("second_"), "New chapter contains no first-act enemies")
		if node.map_type in [&"elite", &"boss"]:
			check(node.encounter.battle_buffs.size() == (1 if node.map_type == &"elite" else 3), "Random encounter BUFF count retained")
	var all: Array[EncounterDefinition] = act.regular_encounters.duplicate()
	all.append_array(act.elite_encounters)
	all.append_array(act.boss_encounters)
	var summaries: Array[Dictionary] = []
	var seen_wards := 0
	var seen_seals := 0
	var seen_drains := 0
	for index in range(all.size()):
		var source := all[index]
		check(source.enemy_slots.size() == 5 and source.validation_errors().is_empty(), "Five valid enemy units " + String(source.id))
		var kind: StringName = &"boss" if source in act.boss_encounters else &"elite" if source in act.elite_encounters else &"monster"
		var scaled: EncounterDefinition = act.scaled_encounter(source, act.rows + 1 if kind == &"boss" else 8, kind)
		check(scaled.description.contains(source.description), "Public counterplay survives scaling")
		var result := simulate(act, scaled)
		summaries.append(result)
		seen_wards += int(result.enemy_ward_consumptions)
		seen_seals += int(result.allied_ultimate_sealed)
		seen_drains += int(result.enemy_drain_effects)
	check(seen_wards > 0, "Shared protection consumes allied attack opportunities in actual combat")
	check(seen_seals > 0, "Silence actually forces allied basic actions")
	check(seen_drains > 0, "Drain actually removes allied morale")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var file := FileAccess.open(OUTPUT + "pressure.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"fixture": "Guard A, swordsman B, mage A, musician B, Amy B; three real static items each; war_banner; authored fixture, not naturally purchased", "battles": summaries}, "\t"))
	print("SECOND_ACT_PRESSURE: " + JSON.stringify(summaries))
	print("SECOND_ACT_CONTENT_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func party() -> Dictionary:
	var result := {}
	var inventory := EquipmentInventory.new()
	var owned := {}
	var indices := [0, 1, 2, 6, 7]
	var tiers := [2, 1, 2, 1, 1]
	var gear := [["R03", "C04", "C05"], ["R01", "C01", "C03"], ["R02", "C02", "C03"], ["R02", "C02", "C03"], ["R03", "C04", "C05"]]
	for index in range(indices.size()):
		owned[indices[index]] = {"grade": tiers[index], "tier": tiers[index], "route": "A"}
	for index in range(indices.size()):
		var recruit := RunUnit.create(ROSTER.characters[indices[index]], StringName("second_fixture_%d" % index))
		for tier in range(tiers[index]): check(recruit.promote(&"A"), "Fixture legal promotion")
		for slot in range(3):
			var uid := inventory.acquire(gear[index][slot])
			check(inventory.move(uid, indices[index], slot, owned, inventory.revision), "Fixture equips real catalog item")
		inventory.apply_to(recruit, indices[index])
		result[[2, 4, 5, 6, 8][index]] = recruit
	return result

func simulate(act: ActDefinition, encounter: EncounterDefinition) -> Dictionary:
	var sim := BattleSimulation.new()
	sim.formation = act.formation
	sim.rules = act.battle_rules
	var relics: Array[StringName] = [&"war_banner"]
	check(sim.start(party(), encounter.create_party(), 20261208, relics), "Starts " + String(encounter.id))
	var steps := 0
	var lowest := {}
	while sim.phase == &"running" and steps < 1000:
		sim.step()
		steps += 1
		for unit: BattleUnit in sim.units:
			if unit.team_id == &"ally": lowest[String(unit.entity_id)] = minf(float(lowest.get(String(unit.entity_id), 1.0)), float(unit.current_hp) / unit.get_stats().max_hp)
	check(sim.phase == &"finished", "Battle finishes " + String(encounter.id))
	check(not sim.overtime_active, "No overtime " + String(encounter.id))
	var report := {"id": String(encounter.id), "result": String(sim.result), "rounds": sim.round_number, "actions": sim.action_number,
		"enemy_ward_consumptions": 0, "allied_ultimate_sealed": 0, "enemy_drain_effects": 0, "ally_deaths": 0, "enemy_deaths": 0, "lowest_hp_ratios": lowest}
	for event: Dictionary in sim.events:
		if event.type == &"immunity_consumed" and bool(event.get("shared", false)):
			for id: StringName in event.get("protected", []):
				if String(id).begins_with("enemy:"): report.enemy_ward_consumptions += 1; break
		if event.type == &"ultimate_sealed" and String(event.get("actor", "")).begins_with("ally:"): report.allied_ultimate_sealed += 1
		if event.type == &"keyword_effect" and event.get("keyword") == &"drain" and String(event.get("owner", "")).begins_with("enemy:"):
			report.enemy_drain_effects += int(event.get("actual", 0) > 0)
	for unit: BattleUnit in sim.units:
		if not unit.is_alive(): report["ally_deaths" if unit.team_id == &"ally" else "enemy_deaths"] += 1
	return report
