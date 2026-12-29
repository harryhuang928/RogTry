extends "res://tests/run_opening_rewards_tests.gd"
## Controlled combat comparisons, separate from the natural shop journeys.
## Each C recruit faces every opening formation under all three starting relics.
const ROSTER := RunFlowState.STARTER_ROSTER
const ORIGINAL_GUARD := preload("res://data/characters/guard.tres")

func opening_rooms() -> Dictionary:
	var rooms := {}
	for i in 32:
		var map := ActMapGenerator.generate(ACT, "supply-%d" % i, true)
		check(map.is_valid(), "Generate supply map")
		for node in ActMapGenerator.sorted_nodes(map):
			if node.encounter == null: continue
			if node.row <= 3:
				for enemy in node.encounter.enemy_characters:
					if enemy.definition_id != &"guard": continue
					var stats := enemy.base_stats
					var supply := node.row < 3
					check(stats.max_hp == (25000 if supply else 40000) and stats.physical_defense == (1000 if supply else 2000)
						and stats.magic_defense == stats.physical_defense, "Only the two supply rooms use lighter guards")
					if supply:
						check(enemy != ORIGINAL_GUARD and stats != ORIGINAL_GUARD.base_stats, "No shared guard resource in supply rooms")
			if node.opening_gold:
				var key := "%d-%s" % [node.row,node.encounter.id]
				if not rooms.has(key): rooms[key] = node.encounter
		if rooms.size() == ACT.weak_encounters.size() * 2: break
	check(rooms.size() == ACT.weak_encounters.size() * 2, "Every weak encounter appears in both rows")
	check(ORIGINAL_GUARD.base_stats.max_hp == 40000 and ORIGINAL_GUARD.base_stats.physical_defense == 2000
		and ORIGINAL_GUARD.base_stats.magic_defense == 2000, "Player and later guards keep full stats")
	return rooms

func simulate(fight: EncounterDefinition, recruit: RunUnit, relic: StringName, battle_seed: int) -> BattleSimulation:
	var sim := BattleSimulation.new()
	sim.formation = ACT.formation
	sim.rules = ACT.battle_rules
	check(sim.start({2:recruit},fight.create_party(),battle_seed,[relic]), "Start controlled fight")
	for step in 500:
		if sim.phase != &"running": break
		sim.step()
	return sim

func run() -> void:
	var rooms := opening_rooms()
	var totals := {}
	for key: String in rooms:
		var current: EncounterDefinition = rooms[key]
		var prior := current.duplicate(true) as EncounterDefinition
		# Same row modifiers, slots, skills and opponents. Restore only the old guard stat line.
		for i in prior.enemy_characters.size():
			if prior.enemy_characters[i].definition_id == &"guard":
				prior.enemy_characters[i] = ORIGINAL_GUARD
		for role in ROSTER.characters:
			var recruit := RunUnit.create(role,&"solo")
			if not totals.has(role.definition_id):
				totals[role.definition_id] = {"count":0,"old_rounds":0,"rounds":0,"old_max":0,"max":0,"old_longest":0,"longest":0,"old_losses":0}
			var row: Dictionary = totals[role.definition_id]
			for relic in RunFlowState.RELICS.opening_ids():
				var label := "%s-%s-%s" % [key,role.definition_id,relic]
				var seed_value := RunRandom.derive_seed(label, ACT.id, &"battle")
				var old := simulate(prior,recruit,relic,seed_value)
				var now := simulate(current,recruit,relic,seed_value)
				check(now.result == &"ally" and now.round_number <= 13, "Solo supply victory without a long stall " + label)
				row.count += 1
				row.old_losses += int(old.result != &"ally")
				row.old_rounds += old.round_number
				row.rounds += now.round_number
				row.old_max = maxi(row.old_max,old.round_number)
				row.max = maxi(row.max,now.round_number)
				row.old_longest = maxi(row.old_longest,old.action_number)
				row.longest = maxi(row.longest,now.action_number)
	for role in totals:
		var row: Dictionary = totals[role]
		if role in [&"escort",&"standardbearer",&"warder",&"apothecary",&"musician"]:
			check(row.rounds < row.old_rounds and row.max < row.old_max, "Reduce average and longest fight for " + String(role))
		print("SUPPLY_ROLE ",role," ",row)
	print("OPENING_PACE_TESTS: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)
