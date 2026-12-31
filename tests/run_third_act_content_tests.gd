extends SceneTree
## Fixed B/A + three ordinary/rare equipment fixture. Not a natural-supply claim.
const CONTENT = preload("res://scripts/run/third_act_content.gd")
const ROSTER = preload("res://data/characters/starter_roster.tres")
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
	check(act.validation_errors().is_empty(), "Third act validates: " + str(act.validation_errors()))
	check(act.id == &"third_act" and act.rows + 1 == 11 and act.columns == 7 and act.treasure_row == 9, "Independent complete chapter")
	check(not act.teaching_encounters_enabled and not act.exam_encounters_enabled and not act.content_encounters_enabled,
		"No first-act content leaks")
	check(act.weak_encounters.size() == 8 and act.regular_encounters.size() == 8 and act.elite_encounters.size() == 4 and act.boss_encounters.size() == 2,
		"Six ordinary, four elite, two final bosses")
	check(act.events.size() == 6 and act.events[0].choice_kind == &"crossroad_supplies", "Six themed events with unconditional supplies")
	var all: Array[EncounterDefinition] = act.regular_encounters.duplicate()
	all.append_array(act.elite_encounters)
	all.append_array(act.boss_encounters)
	var summaries: Array[Dictionary] = []
	for index in range(all.size()):
		var source := all[index]
		check(source.enemy_characters.size() == 5 and source.battle_buffs.is_empty(), "Five roles and map-owned BUFF draw: " + String(source.id))
		check(source.has_meta(&"content_threat") and not source.description.is_empty(), "Public counterplay exists")
		for character in source.enemy_characters:
			check(character.definition_id != &"soldier" and character.base_stats.max_hp >= 34000, "No deleted character or first-act weak panel")
		var kind: StringName = &"boss" if source in act.boss_encounters else &"elite" if source in act.elite_encounters else &"monster"
		var scaled := act.scaled_encounter(source, act.rows + 1 if kind == &"boss" else 10, kind)
		check(scaled.description.contains(source.description), "Threat survives chapter scale")
		summaries.append(simulate(act, scaled))
	# Healing/seal/pierce belong to the original nexus, not every alternative boss.
	var boss_summary: Dictionary = summaries.filter(func(value: Dictionary) -> bool: return value.id == "third_final_nexus")[0]
	check(boss_summary.seal_applied > 0, "Final boss actually applies spirit seal")
	check(boss_summary.enemy_healing > 0, "Final boss actually heals damage")
	check(boss_summary.allied_damage > 0, "Final boss deals actual damage")
	var nexus: EncounterDefinition = act.boss_encounters.filter(func(value: EncounterDefinition) -> bool: return value.id == &"third_final_nexus")[0]
	var lower_growth := simulate(act, act.scaled_encounter(nexus, act.rows + 1, &"boss"), true)
	check(boss_summary.piercing_hits + lower_growth.piercing_hits > 0, "Final boss actually lands a piercing attack in the B/A fixtures")
	lower_growth["fixture"] = "2A3B, same equipment and relics"
	summaries.append(lower_growth)
	var map := ActMapGenerator.generate(act, "third-act-20261208")
	check(map.is_valid(), "Third-act map generates: " + str(map.errors))
	for node: RunMapNode in map.nodes.values():
		if node.encounter == null: continue
		check(String(node.encounter.id).begins_with("third_"), "Only third-act enemies assigned")
		if node.map_type in [&"elite", &"boss"]:
			check(node.encounter.battle_buffs.size() == (1 if node.map_type == &"elite" else 3), "Map draws elite1/boss3 BUFF")
	var fresh: ActDefinition = CONTENT.create_act()
	act.boss_encounters[0].enemy_characters[0].base_stats.max_hp = 1
	check(fresh.boss_encounters[0].enemy_characters[0].base_stats.max_hp == 55000, "Fresh factory owns independent panels")
	print("THIRD_ACT_PRESSURE: " + JSON.stringify(summaries))
	print("THIRD_ACT_CONTENT_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func make_party(lower_growth: bool = false) -> Dictionary:
	var party := {}
	var owners: Dictionary = {0: {}, 1: {}, 14: {}, 8: {}, 2: {}}
	var indices := [0, 1, 14, 8, 2]
	var tiers := [2, 2, 1, 2, 1]
	if lower_growth: tiers.assign([2, 1, 1, 1, 2])
	var inventory := EquipmentInventory.new()
	for index in range(indices.size()):
		var owner: int = indices[index]
		var items: Array[String] = []
		items.assign(["R03", "R04", "C06"] if index == 0 else ["R01", "C07", "R03"] if index in [1, 3] else ["R02", "C08", "R03"])
		for slot in range(3):
			var uid := inventory.acquire(items[slot])
			check(inventory.move(uid, owner, slot, owners, inventory.revision), "Fixture equips real item")
		var recruit := RunUnit.create(ROSTER.characters[owner], StringName("third_fixture:%d" % owner))
		for _tier in range(tiers[index]): check(recruit.promote(&"A"), "Fixture promotion exists")
		inventory.apply_to(recruit, owner)
		party[[2, 4, 5, 6, 8][index]] = recruit
	return party

func simulate(act: ActDefinition, encounter: EncounterDefinition, lower_growth: bool = false) -> Dictionary:
	var sim := BattleSimulation.new()
	sim.formation = act.formation
	sim.rules = act.battle_rules
	var relics: Array[StringName] = [&"counter_bastion", &"field_medicine"]
	check(sim.start(make_party(lower_growth), encounter.create_party(), 20261208, relics), "Encounter starts: " + String(encounter.id))
	var advances := 0
	while sim.phase == &"running" and advances < 1600:
		sim.step()
		advances += 1
	check(sim.phase == &"finished", "Encounter terminates: " + String(encounter.id))
	var summary := {"id": String(encounter.id), "result": String(sim.result), "rounds": sim.round_number,
		"actions": sim.action_number, "seal_applied": 0, "enemy_healing": 0, "piercing_hits": 0, "allied_damage": 0, "allied_deaths": 0}
	for event: Dictionary in sim.events:
		if event.get("type") == &"keyword_effect" and String(event.get("owner", "")).begins_with("enemy:"):
			if event.get("keyword") == &"spirit_seal" and event.get("applied", false): summary.seal_applied += 1
			if event.get("keyword") == &"heal": summary.enemy_healing += int(event.get("actual", 0))
		if event.get("type") == &"attack" and event.get("team") == &"enemy":
			for resolution: Dictionary in event.get("targets", []):
				summary.allied_damage += int(resolution.hp_lost)
				if resolution.resolution.get("immunity_pierce", false) and int(resolution.hp_lost) > 0: summary.piercing_hits += 1
	for fighter: BattleUnit in sim.units:
		if fighter.team_id == &"ally" and not fighter.is_alive(): summary.allied_deaths += 1
	return summary
