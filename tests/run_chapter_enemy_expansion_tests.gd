extends SceneTree
## Point checks reuse acquired second-act assets; third-act carry is not natural arrival.
const SECOND = preload("res://scripts/run/second_act_content.gd")
const THIRD = preload("res://scripts/run/third_act_content.gd")
const ROSTER = preload("res://data/characters/starter_roster.tres")
const INPUT := "res://../../.validation/migration-20261217/original-godot-cache/growth-20261211/adventure/headless.json"
const OUTPUT := "res://.godot/ordinary-expansion-20261217/existing-enemies/"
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
	if not FileAccess.file_exists(INPUT):
		push_error("Actual acquired party snapshot required: " + INPUT)
		quit(1)
		return
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(INPUT))
	var sample: Dictionary = {}
	for row: Dictionary in data.route:
		if row.act == "second_act" and row.kind == "boss": sample = row
	if sample.is_empty():
		push_error("Second-act boss snapshot missing")
		quit(1)
		return
	var reports: Array[Dictionary] = []
	for act: ActDefinition in [SECOND.create_act(), THIRD.create_act()]:
		check(act.validation_errors().is_empty(), "Chapter validates: " + String(act.id))
		check(act.regular_encounters.size() == 8 and act.weak_encounters.size() == 8 and act.boss_encounters.size() == 2 and act.elite_encounters.size() == 4, "8/4/2 formal pools")
		var map := ActMapGenerator.generate(act, "content-expansion-20261211")
		check(map.is_valid(), "Expanded chapter map generates")
		check(map.get_node(map.boss_id).encounter.battle_buffs.size() == 3, "Map owns three boss buffs")
		var targets: Array[EncounterDefinition] = [act.regular_encounters[4], act.regular_encounters[5], act.boss_encounters[1]]
		for index in range(targets.size()):
			var source := targets[index]
			check(source.validation_errors().is_empty() and source.enemy_characters.size() == 5, "New enemy validates: " + String(source.id))
			check(source.battle_buffs.is_empty(), "Authored enemy does not predraw buffs")
			var encounter := act.scaled_encounter(source, 16 if index == 2 else 10, &"boss" if index == 2 else &"monster")
			var report := simulate(act, encounter, sample, false)
			reports.append(report)
			if index == 2:
				var alternative := simulate(act, encounter, sample, true)
				reports.append(alternative)
				check(report.allied_damage != alternative.allied_damage or report.drain != alternative.drain, "Same assets, changed formation changes combat")
				if act.id == &"second_act":
					check(report.drain > 0, "Commander actually removes morale")
				else:
					check(report.pursuit_grants > 0 and report.volley_hits > 0, "Warlord actually executes pursuit and multi-target volley")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var file := FileAccess.open(OUTPUT + "results.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"source": INPUT, "scope": "Actual second-act final assets, carried unchanged into third-act point checks; no random buffs to isolate authored mechanisms; no natural third-act arrival or balance claim", "checks": checks, "failures": failures, "battles": reports}, "\t"))
	print("CHAPTER_ENEMY_EXPANSION: " + JSON.stringify(reports))
	print("CHAPTER_ENEMY_EXPANSION_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func int_keys(value: Dictionary) -> Dictionary:
	var result := {}
	for key: Variant in value: result[int(key)] = value[key]
	return result

func make_party(sample: Dictionary, swap: bool) -> Dictionary:
	var result := {}
	var owned := int_keys(sample.party.owned)
	var layout := int_keys(sample.party.layout)
	var equipment := int_keys(sample.party.equipment)
	if swap:
		var original: Variant = layout[2]
		layout[2] = layout[4]
		layout[4] = original
	var catalog := EquipmentDefinition.load_catalog()
	for slot: int in layout:
		var owner := int(layout[slot])
		var recruit := RecruitmentShop.make_recruit(ROSTER.characters[owner], owned[owner], StringName("ally:%s" % ROSTER.characters[owner].definition_id))
		EquipmentInventory.apply_snapshot(recruit, owner, equipment, catalog)
		result[slot] = recruit
	return result

func simulate(act: ActDefinition, encounter: EncounterDefinition, sample: Dictionary, swap: bool) -> Dictionary:
	var sim := BattleSimulation.new()
	sim.formation = act.formation
	sim.rules = act.battle_rules
	var relics: Array[StringName] = []
	for id: String in sample.relics: relics.append(StringName(id))
	check(sim.start(make_party(sample, swap), encounter.create_party(), int(sample.seed), relics), "Starts " + String(encounter.id))
	var steps := 0
	while sim.phase == &"running" and steps < 1500:
		sim.step()
		steps += 1
	check(sim.phase == &"finished" and not sim.overtime_active, "Normal finish: " + String(encounter.id))
	var report := {"id": String(encounter.id), "swap_2_4": swap, "result": String(sim.result), "rounds": sim.round_number, "actions": sim.action_number, "drain": 0, "pursuit_grants": 0, "volley_hits": 0, "allied_damage": 0, "ally_deaths": 0, "damage_by_target": {}, "enemy_ultimates": {}, "drain_events": [], "allied_ultimate_actions": [], "pursuit_events": []}
	var pursuit_rounds := {}
	for event: Dictionary in sim.events:
		if event.get("type") == &"keyword_effect" and event.get("keyword") == &"drain" and String(event.get("owner", "")).begins_with("enemy:"):
			report.drain += int(event.get("actual", 0))
			report.drain_events.append(event)
		if event.get("type") == &"extra_action_granted" and String(event.get("actor", "")).begins_with("enemy:"):
			report.pursuit_grants += 1
			report.pursuit_events.append(event)
			var key := "%s:%s" % [event.get("actor"), event.get("round")]
			pursuit_rounds[key] = int(pursuit_rounds.get(key, 0)) + 1
			check(pursuit_rounds[key] <= 1, "Pursuit grants at most once per actor per round")
		if event.get("type") in [&"attack", &"skill"] and event.get("team") == &"ally" and event.get("ultimate", false):
			report.allied_ultimate_actions.append({"actor": event.actor, "skill": event.skill_id, "action": event.action})
		if event.get("type") in [&"attack", &"skill"] and event.get("team") == &"enemy":
			if event.get("ultimate", false):
				var id := String(event.skill_id)
				report.enemy_ultimates[id] = int(report.enemy_ultimates.get(id, 0)) + 1
			for hit: Dictionary in event.get("targets", []):
				var hp_lost := int(hit.hp_lost)
				report.allied_damage += hp_lost
				var target := String(hit.get("target", "unknown"))
				report.damage_by_target[target] = int(report.damage_by_target.get(target, 0)) + hp_lost
				if event.get("skill_id") == &"third_split_volley" and hp_lost > 0: report.volley_hits += 1
	for unit: BattleUnit in sim.units:
		if unit.team_id == &"ally" and not unit.is_alive(): report.ally_deaths += 1
	return report
