extends SceneTree
## Focused live-pool and combat smoke checks; not a balance or victory-rate gate.
const CONTENT = preload("res://scripts/run/first_act_content_encounters.gd")
const ACT = preload("res://data/run/first_act.tres")
const ROSTER = preload("res://data/characters/starter_roster.tres")
const THREAT = preload("res://scripts/run/public_threat_info.gd")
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
	check(ACT.validation_errors().is_empty(), "Official chapter validates")
	check(ACT.content_encounters_enabled and ACT.relics_enabled, "Official content switches enabled")
	check(not ActDefinition.new().content_encounters_enabled and not ActDefinition.new().relics_enabled,
		"Old chapters do not opt in by default")
	check(ACT.encounter_pool(&"elite", 10).size() == 4, "Four official elites")
	check(ACT.encounter_pool(&"boss", 16).size() == 2, "Two official bosses")
	var legacy := ACT.duplicate(true) as ActDefinition
	legacy.content_encounters_enabled = false
	check(legacy.encounter_pool(&"elite", 10).size() == 2 and legacy.encounter_pool(&"boss", 16).size() == 1,
		"Existing exam pools remain available without content")
	for row in [3, 5, 6, 7, 8, 10, 15]:
		var expected := 0 if row < 6 else 1 if row < 7 else 2 if row < 8 else 3 if row < 10 else 4
		var live := ACT.encounter_pool(&"monster", row)
		var new_entries := live.filter(func(entry): return entry.has_meta(&"content_threat"))
		check(new_entries.size() == expected, "Ordinary content enters at authored rows %d" % row)
		for entry: EncounterDefinition in new_entries:
			check(entry.weight == 1.0 and not entry.has_meta(&"candidate_id"), "Content has ordinary rotation weight")
	var all: Array[EncounterDefinition] = CONTENT.ordinary_pool(15)
	all.append_array(CONTENT.elite_pool())
	all.append_array(CONTENT.boss_pool())
	var summaries: Array[Dictionary] = []
	for index in range(all.size()):
		var source := all[index]
		check(source.validation_errors(ACT.allowed_enemy_slots).is_empty(), "Valid content: " + String(source.id))
		var kind: StringName = &"monster" if index < 4 else &"elite" if index < 6 else &"boss"
		var row := 10 if kind != &"boss" else 16
		var scaled: EncounterDefinition = ACT.scaled_encounter(source, row, kind)
		check(scaled.description.contains(source.description), "Scaling preserves public threat")
		check(THREAT.describe_encounter(scaled, ACT.battle_rules).contains(source.description), "Player preview includes counterplay")
		check(ACT.scaled_encounter(scaled, row, kind).description == scaled.description, "Threat is not duplicated on repeated scaling")
		summaries.append(simulate(scaled))
		var original_hp := source.enemy_characters[0].base_stats.max_hp
		scaled.enemy_characters[0].base_stats.max_hp = 1
		check(source.enemy_characters[0].base_stats.max_hp == original_hp, "Runtime leaves authored stats untouched")
	var map := ActMapGenerator.generate(ACT, "content-20261207")
	check(map.is_valid(), "Official map generation: " + str(map.errors))
	var present: Array[StringName] = []
	for node: RunMapNode in map.nodes.values():
		if node.encounter == null: continue
		if node.encounter.has_meta(&"content_threat"): present.append(node.encounter.id)
		if node.map_type in [&"elite", &"boss"]:
			check(node.encounter.battle_buffs.size() == (1 if node.map_type == &"elite" else 3), "Unchanged battle BUFF count")
	check(not present.is_empty(), "New enemies naturally assigned to official map")
	print("FIRST_ACT_CONTENT_BATTLES: " + JSON.stringify(summaries))
	print("FIRST_ACT_CONTENT_MAP: " + JSON.stringify(present))
	print("FIRST_ACT_CONTENT_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func simulate(encounter: EncounterDefinition) -> Dictionary:
	var allies := {}
	var indices := [0, 1, 2, 5, 7]
	for index in range(ACT.formation.ordered_slots.size()):
		allies[ACT.formation.ordered_slots[index]] = RunUnit.create(ROSTER.characters[indices[index]], StringName("content_fixture:%d" % index))
	var sim := BattleSimulation.new()
	sim.formation = ACT.formation
	sim.rules = ACT.battle_rules
	check(sim.start(allies, encounter.create_party(), 20261207), "New encounter starts: " + String(encounter.id))
	if encounter.id in [&"content_seal_patrol", &"content_spirit_gate_boss"]:
		check(sim.get_unit(&"ally", ACT.formation.ordered_slots[4]).blocks(&"spirit"), "Authored entry seal reaches allied medium")
	var advances := 0
	while sim.phase == &"running" and advances < 1500:
		sim.step()
		advances += 1
	check(sim.phase == &"finished", "New encounter terminates: " + String(encounter.id))
	return {"id": String(encounter.id), "result": sim.result, "rounds": sim.round_number, "actions": sim.action_number}
