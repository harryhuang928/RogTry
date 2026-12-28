extends SceneTree
## Panel-only calibration, deliberately excluding entry passives and skill modules.
const ROSTER = preload("res://data/characters/starter_roster.tres")
const BASIC = preload("res://data/skills/higher_attack_basic.tres")
const RULES = preload("res://data/battle/prototype_battle_rules.tres")
var checks := 0
var failures := 0
var samples: Array = []

func _initialize() -> void:
	call_deferred(&"run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func fighter(index: int, tier: int, route: StringName, gear: Array, team: StringName) -> BattleUnit:
	var recruit := RunUnit.create(ROSTER.characters[index],StringName("panel_%d" % index))
	for stage in range(tier): check(recruit.promote(route),"Promotion applies to real panel")
	var inv := EquipmentInventory.new()
	for slot in range(gear.size()):
		var uid := inv.acquire(gear[slot])
		check(inv.move(uid,index,slot,{index:{}},inv.revision),"Real three-slot loadout")
	inv.apply_to(recruit,index)
	var unit := BattleUnit.create_from_run(recruit,StringName("%s:%d" % [team,index]),team,&"2")
	unit.add_temporary_modifier(StatModifier.create(&"no_crit",&"calibration",&"critical_rate",-unit.get_stats().critical_rate))
	unit.add_temporary_modifier(StatModifier.create(&"no_block",&"calibration",&"block_rate",-unit.get_stats().block_rate))
	return unit

func run() -> void:
	var physical := [["C01","C07","C09"],["R01","R07","R09"],["E01","R01","R09"]]
	var magical := [["C02","C08","C10"],["R02","R08","R10"],["E02","R02","R10"]]
	var armor := [["C03","C04","C05"],["R04","R05","R06"],["E03","R05","E06"]]
	var rng := RandomNumberGenerator.new()
	for tier in range(3):
		for route: StringName in [&"A",&"B"]:
			for team: StringName in [&"ally",&"enemy"]:
				for attacker_index in [1,2]:
					var attacker := fighter(attacker_index,tier,route,physical[tier] if attacker_index == 1 else magical[tier],team)
					var skill := BASIC.copy()
					skill.multiplier = 1.0
					var payload := skill.prepare(attacker.get_stats())
					for target_index in [1,2,0,10,14]:
						var tank: bool = target_index in [0,10,14]
						var gear: Array = armor[tier] if tank else physical[tier] if target_index == 1 else magical[tier]
						var target := fighter(target_index,tier,route,gear,&"enemy" if team == &"ally" else &"ally")
						var result := DamageResolver.resolve(attacker,target,payload,RULES,rng,{"hit_passed":true})
						var htk := ceili(float(target.current_hp)/result.damage)
						check(htk == (3 if tank else 1),"Panel HTK tier=%d route=%s attacker=%d target=%d actual=%d" % [tier,route,attacker_index,target_index,htk])
						check(result.outcome == &"NORMAL", "Calibration excludes probability outcomes")
						if route == &"A" and team == &"ally" and attacker_index == 1:
							samples.append({"tier":tier,"target":target_index,"attack":attacker.get_stats().physical_attack,"hp":target.current_hp,"defense":target.get_stats().physical_defense,"damage":result.damage,"htk":htk})
	# Current roster and every promoted route fit legible full-party speed totals.
	for tier in range(3):
		for route: StringName in [&"A",&"B"]:
			var speeds: Array[int] = []
			for index in range(ROSTER.characters.size()):
				var recruit := RunUnit.create(ROSTER.characters[index],&"speed")
				for stage in range(tier): recruit.promote(route)
				speeds.append(recruit.get_stats().speed)
			speeds.sort()
			var low := 0
			var high := 0
			for index in range(5):
				low += speeds[index]
				high += speeds[speeds.size()-1-index]
			check(speeds[0] >= 100 and low >= 100 and high <= 9999,"Every one-to-five-character speed sum has 3-4 digits")
	var output := FileAccess.open("res://.godot/htk-panel-report.json",FileAccess.WRITE)
	output.store_string(JSON.stringify(samples,"\t"))
	print("NUMERIC_BASELINE_TESTS: 2 cases, %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)
