extends SceneTree
## Isolated configuration and combat-contract checks, not natural-supply balance.
const FACTORY = preload("res://scripts/run/first_act_exam_encounters.gd")
const TEACHING = preload("res://scripts/run/first_act_enemy_candidates.gd")
const ACT = preload("res://data/run/first_act.tres")
const ROSTER = preload("res://data/characters/starter_roster.tres")
var checks := 0
var failures := 0
var battle_count := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(label)

func run() -> void:
	create_timer(120).timeout.connect(func(): quit(1))
	var teaching = TEACHING.new()
	var original := fingerprint(teaching.template(&"healing_patrol"))
	var guard_hp: int = ROSTER.characters[0].base_stats.max_hp
	var elites: Array[EncounterDefinition] = FACTORY.elite_pool()
	var bosses: Array[EncounterDefinition] = FACTORY.boss_pool()
	check(elites.size() == 2 and bosses.size() == 1, "Exactly two elite exams and one boss")
	check(elites[0].id == &"exam_heavy_elite" and elites[1].id == &"exam_ward_elite"
		and bosses[0].id == &"exam_healing_boss", "Stable exam identities")
	check(elites[0].enemy_characters[1].ultimate_skill.multiplier == 1.5, "Heavy remains grade I")
	check(int(elites[1].enemy_characters[1].ultimate_skill.bindings[0].effect.parameters.get("amount", 0)) == 1,
		"Ward remains one shared attack immunity")
	check(bosses[0].enemy_characters[2].base_stats.max_hp == 48000, "Calibrated healing panel adopted once")
	check(bosses[0].enemy_characters[0].build_path == ROSTER.characters[0].build_path,
		"Boss escort uses existing guard skills")
	var all: Array[EncounterDefinition] = []
	all.append_array(elites)
	all.append_array(bosses)
	for source in all:
		check(source.validation_errors().is_empty(), "Legal exam " + String(source.id))
		check(source.hp_multiplier == 1.0 and source.attack_multiplier == 1.0, "Factory is unscaled")
		check(not source.has_meta(&"candidate_id") and source.has_meta(&"exam_threat"), "Exam metadata is distinct from teaching")
		var kind: StringName = &"boss" if source.id == &"exam_healing_boss" else &"elite"
		var row := 16 if kind == &"boss" else 10
		var rank: float = ACT.boss_stat_multiplier if kind == &"boss" else ACT.elite_stat_multiplier
		var baseline := fingerprint(source)
		var scaled: EncounterDefinition = ACT.scaled_encounter(source, row, kind)
		var expected_hp := (ACT.enemy_hp_start + (row - 1) * ACT.enemy_hp_per_row) * rank
		var expected_attack := (ACT.enemy_attack_start + (row - 1) * ACT.enemy_attack_per_row) * rank
		expected_hp *= ACT.post_treasure_hp_multiplier * (1.29 if kind == &"elite" else 1.0)
		expected_attack *= ACT.post_treasure_attack_multiplier * (1.20 if kind == &"elite" else 1.0)
		check(is_equal_approx(scaled.hp_multiplier, expected_hp), "Exact chapter HP scale")
		check(is_equal_approx(scaled.attack_multiplier, expected_attack), "Exact chapter attack scale")
		check(fingerprint(ACT.scaled_encounter(scaled, row, kind)) == fingerprint(scaled), "Repeated wrapper does not compound")
		check(scaled.get_meta(&"exam_threat") == source.get_meta(&"exam_threat"), "Threat survives chapter wrapper")
		for seed_value in range(20261204, 20261209):
			var first := simulate(scaled, seed_value)
			var second := simulate(scaled, seed_value)
			check(first == second, "Exam battle is replayable")
		check(fingerprint(source) == baseline, "Battles leave authored template unchanged")
		scaled.enemy_characters[0].base_stats.max_hp = 1
		scaled.enemy_characters[0].ultimate_skill.multiplier = 99.0
		check(fingerprint(source) == baseline, "Scaled resources isolated from template")
		var fresh: Array[EncounterDefinition] = FACTORY.boss_pool() if kind == &"boss" else FACTORY.elite_pool()
		var expected := fresh[0] if kind == &"boss" or source.id == &"exam_heavy_elite" else fresh[1]
		check(fingerprint(expected) == baseline, "Factory creates fresh graphs")
	bosses[0].enemy_characters[0].base_stats.max_hp = 7
	check(bosses[0].enemy_characters[1].base_stats.max_hp == guard_hp, "Two guards do not share mutable stats")
	check(ROSTER.characters[0].base_stats.max_hp == guard_hp, "Roster guard remains unchanged")
	check(fingerprint(teaching.template(&"healing_patrol")) == original, "Teaching templates remain unchanged")
	print("FIRST_ACT_EXAM_TESTS: %d checks, %d isolated executions (15 cases + 15 replays), %d failures" % [checks, battle_count, failures])
	quit(1 if failures else 0)

func fingerprint(encounter: EncounterDefinition) -> String:
	var result: Array = [encounter.id, encounter.enemy_slots, encounter.hp_multiplier, encounter.attack_multiplier]
	for unit in encounter.enemy_characters:
		var stats := {}
		for field in UnitStats.NUMERIC_FIELDS + UnitStats.RATE_FIELDS:
			stats[String(field)] = unit.base_stats.get(field)
		result.append([unit.definition_id, stats, RunUnit.create(unit, &"fingerprint").describe_build()])
	return JSON.stringify(result)

func simulate(encounter: EncounterDefinition, seed_value: int) -> String:
	var allies := {}
	var indices := [0, 1, 2, 5, 6]
	for index in range(ACT.formation.ordered_slots.size()):
		allies[ACT.formation.ordered_slots[index]] = RunUnit.create(ROSTER.characters[indices[index]], StringName("fixture:%d" % index))
	var sim := BattleSimulation.new()
	sim.formation = ACT.formation
	sim.rules = ACT.battle_rules
	check(sim.start(allies, encounter.create_party(), seed_value), "Isolated exam battle starts")
	var advances := 0
	while sim.phase == &"running" and advances < 1500:
		sim.step()
		advances += 1
	check(sim.phase == &"finished", "Isolated exam battle terminates")
	battle_count += 1
	return JSON.stringify([sim.result, sim.round_number, sim.action_number, sim.events])
