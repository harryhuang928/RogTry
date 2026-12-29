extends SceneTree
const ROSTER = preload("res://data/characters/starter_roster.tres")
func _initialize() -> void:
	var samples := {}
	var path := "res://../../.validation/migration-20261217/original-godot-cache/build-relics-20261214/adventure/headless.json"
	if FileAccess.file_exists(path):
		for snap in JSON.parse_string(FileAccess.get_file_as_string(path)).route:
			samples[String(snap.act)+str(int(snap.row))] = snap
	var acts := [load("res://data/run/first_act.tres"),preload("res://scripts/run/second_act_content.gd").create_act(),preload("res://scripts/run/third_act_content.gd").create_act()]
	for chapter in 3:
		var act: ActDefinition = acts[chapter]
		assert(act.validation_errors().is_empty())
		for spec in [[1,&"monster"],[3,&"monster"],[6,&"monster"],[12,&"monster"],[10,&"elite"],[16,&"boss"]]:
			var row: int = spec[0]
			var kind: StringName = spec[1]
			var sample: Dictionary = samples.get("second_act16" if chapter == 2 else String(act.id)+str(row),{})
			if sample.is_empty(): sample = samples.get(String(act.id)+str(row-1),{})
			if sample.is_empty(): sample = samples.get(String(act.id)+str(row+1),{})
			var wins := [0,0,0,0,0]
			var sizes := {}
			var tests := 0
			for source in act.encounter_pool(kind,row):
				var fight := act.scaled_encounter(source,row,kind)
				sizes[fight.enemy_slots.size()] = true
				assert(fight.validation_errors(act.allowed_enemy_slots).is_empty())
				for seed_id in 2:
					var rng := RandomNumberGenerator.new()
					rng.seed = 41+seed_id+tests
					if kind != &"monster": fight.battle_buffs = EncounterBuffCatalog.roll(3 if kind == &"boss" else 1,rng)
					tests += 1
					for team in (4 if sample.is_empty() else 5):
						var allies := {}
						var n := 3 if team == 0 else 5
						for i in n:
							var id: int = [0,1,2,4,5][i]
							var u := RunUnit.create(ROSTER.characters[id],StringName("test%d"%i))
							var tier := 0 if team < 2 else (1 if i in [0,2] else 0) if team == 2 else 2
							for j in tier: u.promote(&"A")
							allies[[2,4,5,6,8][i]] = u
						var relics: Array[StringName] = []
						if team == 4:
							allies = actual_party(sample)
							relics.assign(sample.relics)
						var sim := BattleSimulation.new()
						sim.formation = act.formation
						sim.rules = act.battle_rules
						var ok := sim.start(allies,fight.create_party(),22+seed_id,relics)
						assert(ok,sim.last_error)
						assert(sim.units.size() == allies.size()+fight.enemy_slots.size())
						if sim.run_to_end() == &"ally": wins[team] += 1
						assert(sim.result != &"error")
			print("MATRIX ",chapter+1," ",kind,row," ",sizes.keys()," ",wins," /",tests)
	quit()

func actual_party(sample: Dictionary) -> Dictionary:
	var result := {}
	var equipment := {}
	for key in sample.party.equipment: equipment[int(key)] = sample.party.equipment[key]
	var catalog := EquipmentDefinition.load_catalog()
	for slot in sample.party.layout:
		var owner := int(sample.party.layout[slot])
		var recruit := RecruitmentShop.make_recruit(ROSTER.characters[owner],sample.party.owned[str(owner)],StringName("ally:%s" % ROSTER.characters[owner].definition_id))
		EquipmentInventory.apply_snapshot(recruit,owner,equipment,catalog)
		result[int(slot)] = recruit
	return result

