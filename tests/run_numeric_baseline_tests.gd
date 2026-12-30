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

func panel_recruit(index: int, grade: int, route: StringName) -> RunUnit:
	var recruit := RecruitmentShop.make_recruit(ROSTER.characters[index],
		{"grade":grade, "tier":mini(grade, 2), "route":route if grade > 0 else &""}, StringName("panel_%d" % index))
	check(recruit != null and recruit.is_s_grade == (grade == 3), "Promotion applies to the real panel")
	return recruit

func fighter(index: int, grade: int, route: StringName, gear: Array, team: StringName) -> BattleUnit:
	var recruit := panel_recruit(index, grade, route)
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
	# The 100% benchmark measures raw attack against armor. Keep the gloves
	# as a separate control, because their 10% crit is intentionally disabled.
	const REFERENCE := preload("res://scripts/analysis/equipment_value_report.gd")
	var rng := RandomNumberGenerator.new()
	var glove := fighter(1,0,&"",["C01","C07","C09"],&"ally")
	check(glove.get_stats().physical_attack == 19800 and glove.current_morale == 70, "Gloves give 20 morale and no flat attack")
	for target_index in [1, 0]:
		var target := fighter(target_index,0,&"",REFERENCE.ARMOR[0] if target_index == 0 else REFERENCE.PHYSICAL[0],&"enemy")
		var probe := BASIC.copy()
		probe.multiplier = 1.0
		var hit := DamageResolver.resolve(glove,target,probe.prepare(glove.get_stats()),RULES,rng,{"hit_passed":true})
		check(ceili(float(target.current_hp) / hit.damage) == (4 if target_index == 0 else 2), "Gloves trade raw damage for opening morale and crit")
	for grade in range(4):
		var slot_set := mini(grade, 2)
		var physical: Array = REFERENCE.PHYSICAL[slot_set]
		var magical: Array = REFERENCE.MAGICAL[slot_set]
		var armor: Array = REFERENCE.ARMOR[slot_set]
		for route: StringName in [&"A",&"B"]:
			for team: StringName in [&"ally",&"enemy"]:
				for attacker_index in [1,2]:
					var attacker := fighter(attacker_index,grade,route,physical if attacker_index == 1 else magical,team)
					var skill := BASIC.copy()
					skill.multiplier = 1.0
					var payload := skill.prepare(attacker.get_stats())
					for target_index in [1,2,0,10,14]:
						var tank: bool = target_index in [0,10,14]
						var gear: Array = armor if tank else physical if target_index == 1 else magical
						var target := fighter(target_index,grade,route,gear,&"enemy" if team == &"ally" else &"ally")
						var result := DamageResolver.resolve(attacker,target,payload,RULES,rng,{"hit_passed":true})
						var htk := ceili(float(target.current_hp)/result.damage)
						check(htk == (3 if tank else 1),"Panel HTK grade=%d route=%s attacker=%d target=%d actual=%d" % [grade,route,attacker_index,target_index,htk])
						check(result.outcome == &"NORMAL", "Calibration excludes probability outcomes")
						if route == &"A" and team == &"ally" and attacker_index == 1:
							samples.append({"grade":RecruitmentShop.GRADES[grade],"tier":mini(grade, 2),"target":target_index,"attack":attacker.get_stats().physical_attack,"hp":target.current_hp,"defense":target.get_stats().physical_defense,"damage":result.damage,"htk":htk})
	# Current roster and every promoted route fit legible full-party speed totals.
	for grade in range(4):
		for route: StringName in [&"A",&"B"]:
			var speeds: Array[int] = []
			for index in range(ROSTER.characters.size()):
				var recruit := panel_recruit(index, grade, route)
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
