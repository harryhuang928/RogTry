extends RefCounted
## E1 local counterfactuals only. No production resources, prices or chapter writes.
const ROSTER = preload("res://data/characters/starter_roster.tres")
## Historical analysis fixture copied from a368cd7. Never use the live chapter's
## evolving pools to regenerate evidence consumed by the E2 historical replay.
const ACT = preload("res://scripts/analysis/fixtures/first_act_equipment_20261201.tres")
const FORMATION = preload("res://data/battle/block_formation.tres")
const RULES = preload("res://data/battle/prototype_battle_rules.tres")
const BASIC = preload("res://data/skills/higher_attack_basic.tres")
const Inventory = preload("res://scripts/equipment/equipment_inventory.gd")
const Shop = preload("res://scripts/run/recruitment_shop.gd")
const Resolver = preload("res://scripts/battle/damage_resolver.gd")
const Simulation = preload("res://scripts/battle/battle_simulation.gd")
const OUT := "res://.godot/milestone-20261203/equipment-value-regression/"
const HISTORICAL_INPUTS := [
	"res://.godot/milestone-20261201/equipment/report.json",
	"res://.godot/milestone-20261201/pacing/baseline.json",
	"res://.godot/milestone-20261203/precalibration/equipment-counterplay.json",
	"res://.godot/milestone-20261203/precalibration/manifest.json",
	"res://.godot/milestone-20261203/equipment-history/e1-selected-reconstructed.json",
	"res://.godot/milestone-20261203/equipment-history/manifest.json"]
# Static catalog reference sets. The gloves now provide morale and critical
# chance, so the physical benchmark uses an attack/accuracy piece instead.
const PHYSICAL := [["C01","C11","C09"],["R01","R07","R09"],["E01","R01","R09"]]
const MAGICAL := [["C02","C08","C10"],["R02","R08","R10"],["E02","R02","R10"]]
const ARMOR := [["C03","C04","C05"],["R04","R05","R06"],["E03","R05","E06"]]
const SPECIAL := ["G01","G02","G03","T01","T02","T03"]
var catalog: Dictionary = Inventory.new().catalog
var prices: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Shop.RULES_PATH)).prices
var errors: Array[String] = []
var battles := 0
var _references: Dictionary = {}

func require(ok: bool, label: String) -> void:
	if not ok: errors.append(label)

func recruit(index: int, grade: int, route: String = "A", gear: Array = [], mature: bool = false) -> RunUnit:
	var has_route: bool = not ROSTER.characters[index].build_path.is_empty()
	var record := {"grade":grade,"tier":mini(grade,2) if has_route else 0,"route":route if grade > 0 and has_route else ""}
	var unit: RunUnit = Shop.make_recruit(ROSTER.characters[index],record,StringName("ally:%s" % ROSTER.characters[index].definition_id))
	require(unit != null,"Valid recruit %d/%d/%s" % [index,grade,route])
	var inv := Inventory.new()
	for slot in range(gear.size()):
		var uid: int = inv.acquire(gear[slot])
		require(inv.move(uid,index,slot,{index:record},inv.revision),"Equip " + gear[slot])
		if mature:
			inv.instances[uid].layers = 6
			inv.instances[uid].completed = true
	inv.apply_to(unit,index)
	return unit

func stats(unit: RunUnit) -> Dictionary:
	var result := {}
	for field: StringName in UnitStats.NUMERIC_FIELDS + UnitStats.RATE_FIELDS:
		result[String(field)] = unit.get_stats().get(field)
	return result

func loadout(index: int, grade: int) -> Array:
	return (ARMOR if index == 0 else PHYSICAL if index == 1 else MAGICAL)[mini(grade,2)].duplicate()

## Enumerate the real resolver's three landed outcomes; never round expected HP loss first.
## Probabilities are recorded separately so a counter's threshold is not hidden in its mean.
func damage(attacker: RunUnit, target: RunUnit, multiplier: float) -> Dictionary:
	var a := BattleUnit.create_from_run(attacker,&"probe_a",&"ally",&"2")
	var t := BattleUnit.create_from_run(target,&"probe_t",&"enemy",&"2")
	var ast := a.get_stats()
	var tst := t.get_stats()
	var hit := clampf(ast.hit_rate-tst.evasion_rate,0,1)
	var block := clampf(tst.block_rate-ast.break_rate,0,1)
	var crit := clampf(ast.critical_rate-tst.anti_critical_rate,0,1)
	var skill := BASIC.copy()
	skill.multiplier = multiplier
	var payload := skill.prepare(ast)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1201
	var values: Array[int] = []
	for mode in range(3):
		a.remove_temporary_from_source(&"probe")
		t.remove_temporary_from_source(&"probe")
		a.add_temporary_modifier(StatModifier.create(&"crit",&"probe",&"critical_rate",(1.0+tst.anti_critical_rate if mode == 1 else 0.0)-ast.critical_rate))
		t.add_temporary_modifier(StatModifier.create(&"block",&"probe",&"block_rate",(1.0+ast.break_rate if mode == 2 else 0.0)-tst.block_rate))
		var resolved: Dictionary = Resolver.resolve(a,t,payload,RULES,rng,{"hit_passed":true})
		require(resolved.outcome == [&"NORMAL",&"CRITICAL",&"BLOCK"][mode],"Resolver branch")
		values.append(int(resolved.damage))
	var expected := hit*(block*values[2]+(1-block)*(crit*values[1]+(1-crit)*values[0]))
	return {"normal":values[0],"critical":values[1],"blocked":values[2],"expected":expected,
		"hit_probability":hit,"block_probability":block,"critical_given_unblocked":crit,
		"normal_htk":ceili(float(tst.max_hp)/values[0]),"hp_over_expected":float(tst.max_hp)/expected if expected > 0 else -1.0}

func reference_unit(index: int, grade: int) -> RunUnit:
	var key := "%d:%d" % [index,grade]
	if not _references.has(key): _references[key] = recruit(index,grade,"A",loadout(index,grade))
	return _references[key]

func measure(unit: RunUnit, target_grade: int) -> Dictionary:
	var target := reference_unit(0,target_grade)
	return {"stats":stats(unit),"standard":damage(unit,target,1.0),"half":damage(unit,target,0.5),
		"actual_basic_payload":damage(unit,target,unit.get_basic_skill().multiplier),
		"physical_in":damage(reference_unit(1,target_grade),unit,0.5),"magic_in":damage(reference_unit(2,target_grade),unit,0.5),
		"physical_standard_in":damage(reference_unit(1,target_grade),unit,1.0),"magic_standard_in":damage(reference_unit(2,target_grade),unit,1.0),
		"skill_description":unit.describe_build()}

func panel_rows() -> Array:
	var result: Array = []
	for index in [1,2,0]:
		for grade in range(4):
			var base := measure(recruit(index,grade),grade)
			for id: String in catalog:
				for mature: bool in ([false] if catalog[id].kind == "static" else [false,true]):
					result.append({"role":index,"grade":grade,"item":id,"mature_theoretical":mature,
						"price":catalog[id].price,"shop_allowed":catalog[id].shop_allowed,"before":base,
						"after":measure(recruit(index,grade,"A",[id],mature),grade)})
	return result

func summarize_battle(sim: BattleSimulation, steps: int) -> Dictionary:
	var totals := {"ally":{},"enemy":{}}
	var types := {}
	var by_actor := {}
	for event: Dictionary in sim.events:
		var kind := String(event.type)
		types[kind] = int(types.get(kind,0))+1
		if kind not in ["attack","skill"]: continue
		var actor := String(event.actor)
		var team := "ally" if actor.begins_with("ally:") else "enemy"
		var row: Dictionary = by_actor.get(actor,{"actions":0,"basic":0,"ultimate":0,"extra":0,"hp_lost_dealt":0,"resolved_damage":0})
		row.actions += 1
		row["ultimate" if event.ultimate else "basic"] += 1
		if event.get("source") == &"extra": row.extra += 1
		for target: Dictionary in event.get("targets",[]):
			row.hp_lost_dealt += int(target.hp_lost)
			row.resolved_damage += int(target.resolution.damage)
		by_actor[actor] = row
	for team: String in totals:
		var row := {"actions":0,"basic":0,"ultimate":0,"extra":0,"hp_lost_dealt":0,"resolved_damage":0,"hp_remaining":0}
		for actor: String in by_actor:
			if actor.begins_with(team+":"):
				for key: String in by_actor[actor]: row[key] += by_actor[actor][key]
		for fighter: BattleUnit in sim.units:
			if String(fighter.team_id) == team: row.hp_remaining += fighter.current_hp
		totals[team] = row
	return {"seed":sim.battle_seed,"result":String(sim.result),"rounds":sim.round_number,"advance_steps":steps,
		"action_counter":sim.action_number,"teams":totals,"actors":by_actor,"events":types,
		"overtime":sim.overtime_active,"native_playback_seconds":null,"equipment_metrics":Inventory.battle_metrics(sim,ROSTER)}

func fight(ally: Dictionary, enemy: Dictionary, seed_value: int, relics: Array[StringName] = [],
		formation: FormationDefinition = FORMATION, rules: BattleRules = RULES) -> BattleSimulation:
	var sim := Simulation.new()
	sim.formation = formation
	sim.rules = rules
	require(sim.start(ally,enemy,seed_value,relics),"Start combat: " + sim.last_error)
	var steps := 0
	while sim.phase == &"running" and steps < 4000:
		sim.step()
		steps += 1
	require(sim.phase != &"running" and sim.result != &"error","Finite combat")
	sim.set_meta(&"advance_steps",steps)
	battles += 1
	return sim

func controlled_battle(focus: int, unit: RunUnit, grade: int, route: String, gear: Array, seed_value: int) -> Dictionary:
	var ally := {}
	var enemy := {}
	for pair in [[2,0],[4,1],[5,2]]:
		ally[pair[0]] = unit if pair[1] == focus else recruit(pair[1],grade,route,gear if pair[1] == focus else [])
		enemy[pair[0]] = recruit(pair[1],grade,"A",loadout(pair[1],grade))
	var sim := fight(ally,enemy,seed_value)
	return summarize_battle(sim,int(sim.get_meta(&"advance_steps")))

func budget_rows() -> Array:
	var result: Array = []
	for role in [1,2,0]:
		for grade in range(3):
			for route: String in ["A","B"]:
				for full: bool in [false,true]:
					var base_gear: Array = loadout(role,maxi(0,grade-1)) if full else []
					var budget := int(prices[Shop.GRADES[grade]])
					var common: String = "C04" if role == 0 else "C01" if role == 1 else "C02"
					var rare: String = "R04" if role == 0 else "R01" if role == 1 else "R02"
					var epic: String = "E03" if role == 0 else "E01" if role == 1 else "E02"
					var variants := [{"kind":"hold","items":[],"spent":0,"grade":grade},
						{"kind":"promotion","items":[],"spent":budget,"grade":grade+1},
						{"kind":"equipment","items":[common if grade == 0 else rare if grade == 1 else epic],"spent":[12,24,40][grade],"grade":grade}]
					if grade > 0 and not full:
						var complement: String = "R05" if role == 0 else "R09" if role == 1 else "R10"
						variants.append({"kind":"equipment_bundle","items":[common,common] if grade == 1 else [rare,complement],"spent":24 if grade == 1 else 48,"grade":grade})
					for variant: Dictionary in variants:
						var gear := base_gear.duplicate()
						var displaced: Array = []
						for item: String in variant.items:
							if gear.size() == 3:
								displaced.append(gear[0])
								gear[0] = item
							else: gear.append(item)
						var unit := recruit(role,int(variant.grade),route,gear)
						var receiver: int = 14 if role == 0 else 5 if role == 1 else 6
						var transfer := {}
						if not displaced.is_empty():
							transfer = {"recipient":receiver,"grade":grade,"before":measure(recruit(receiver,grade,route),grade),"after":measure(recruit(receiver,grade,route,displaced),grade),"fee":0}
						var observations: Array = []
						for seed_value in [120100,120101,120102]:
							observations.append(controlled_battle(role,unit,grade,route,gear,seed_value))
						result.append({"role":role,"grade_before":grade,"route":route,"full_slots_before":full,"budget":budget,
							"scenario":"known_available_items_no_search_cost","option":variant.kind,"spent":variant.spent,"remaining":budget-int(variant.spent),
							"gear_before":base_gear,"gear_after":gear,"displaced":displaced,"grade_after":variant.grade,
							"before":measure(recruit(role,grade,route,base_gear),grade),"after":measure(unit,grade),"transfer":transfer,"battles":observations})
	return result

func encounter_party(encounter: EncounterDefinition) -> Dictionary:
	var result := {}
	for i in range(encounter.enemy_slots.size()):
		var unit := RunUnit.create(encounter.enemy_characters[i],StringName("foe_%d" % i))
		unit.add_upgrade(StatModifier.create(&"encounter_hp",&"encounter",&"max_hp",encounter.hp_multiplier-1,StatModifier.Operation.PERCENT))
		for stat: StringName in [&"physical_attack",&"magic_attack"]:
			unit.add_upgrade(StatModifier.create(StringName("encounter_"+String(stat)),&"encounter",stat,encounter.attack_multiplier-1,StatModifier.Operation.PERCENT))
		result[encounter.enemy_slots[i]] = unit
	return result

## Standalone E1 keeps the fixed fixture. E2 may instead request live pools and
## retain the original event stream in memory for an independent exact replay.
func growth_series(item: String, acquired_at: int, seed_offset: int, live_act: ActDefinition = null) -> Dictionary:
	var chapter: ActDefinition = ACT if live_act == null else live_act
	var inv := Inventory.new()
	var owner: int = 1 if item in ["G01","T01"] else 2 if item in ["G02","T02"] else 0
	var support: Array = ["R07","R09"] if owner == 1 else ["R08","R10"] if owner == 2 else ["R13","R14"]
	var uid := -1
	var records: Array = []
	var first_reward := -1
	var first_completed := -1
	var effective_fights := 0
	var rows := [1,2,3,4,6,7,8,9,11,12,14,16]
	for turn in range(12):
		var grade := 0 if turn < 4 else 1 if turn < 8 else 2
		if turn+1 == acquired_at:
			uid = inv.acquire(item)
			require(inv.move(uid,owner,0,{owner:{}},inv.revision),"Timing item equips")
			for i in range(2):
				var supporting: int = inv.acquire(support[i])
				require(inv.move(supporting,owner,i+1,{owner:{}},inv.revision),"Timing support equips")
		var ally := {}
		for pair in [[2,0],[4,1],[5,2]]:
			var unit := recruit(pair[1],grade,"A",[] if pair[1] == owner else [["C04"],["C01"],["C02"]][pair[1]])
			if pair[1] == owner: inv.apply_to(unit,owner)
			ally[pair[0]] = unit
		var kind: StringName = &"boss" if turn == 11 else &"elite" if turn == 9 else &"monster"
		var pool: Array = chapter.encounter_pool(kind,rows[turn])
		if pool.is_empty():
			require(false,"No growth fixture at %s / %s" % [kind,rows[turn]])
			break
		var encounter: EncounterDefinition = chapter.scaled_encounter(pool[turn % pool.size()],rows[turn],kind)
		var before := inv.snapshot()
		if uid > 0 and (int(before[uid].layers) > 0 or bool(before[uid].completed)): effective_fights += 1
		var enemy := encounter_party(encounter) if live_act == null else encounter.create_party()
		var sim := fight(ally,enemy,1201000+seed_offset*100+turn,[],chapter.formation,chapter.battle_rules)
		var battle := summarize_battle(sim,int(sim.get_meta(&"advance_steps")))
		if live_act != null: battle.trace = sim.events.duplicate(true)
		var committed := false
		if sim.result == &"ally": committed = inv.commit_victory("battle-%d" % turn,battle.equipment_metrics)
		if uid > 0:
			if first_reward < 0 and (int(inv.instances[uid].layers) > 0 or bool(inv.instances[uid].completed)): first_reward = turn+1
			if first_completed < 0 and (int(inv.instances[uid].layers) == 6 or bool(inv.instances[uid].completed)): first_completed = turn+1
		records.append({"fight":turn+1,"row":rows[turn],"node":"local-fixture-%d" % (turn+1),"encounter":String(encounter.id),"kind":String(kind),
			"hp_multiplier":encounter.hp_multiplier,"attack_multiplier":encounter.attack_multiplier,"grade":grade,
			"layout":{"2":0,"4":1,"5":2},"route":"A","equipment_before":before,"equipment_after":inv.snapshot(),
			"purchase_cost":catalog[item].price if turn+1 == acquired_at else 0,"support_fixture_cost":48 if turn+1 == acquired_at else 0,
			"gold":null,"committed":committed,"battle":battle})
		if sim.result != &"ally": break
	var final_state: Dictionary = inv.instances.get(uid,{})
	return {"item":item,"owner":owner,"acquired_at":acquired_at,"seed_offset":seed_offset,"support_gear":support,
		"scope":"local_encounter_series_not_an_adventure_or_shop_policy","first_reward_after_fight":first_reward,
		"mature_after_fight":first_completed,"fights_using_reward":effective_fights,"final_state":final_state,
		"initial_values":catalog[item].values({}),"realized_values":catalog[item].values(final_state),
		"mature_theoretical_values":catalog[item].values({"layers":6,"completed":true}),"records":records}

func supply_rows() -> Dictionary:
	var shop_rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/equipment/shop_rules.json"))
	var counts := {}
	for id: String in catalog:
		if catalog[id].shop_allowed: counts[catalog[id].quality] = int(counts.get(catalog[id].quality,0))+1
	var items: Array = []
	for id: String in catalog:
		var item: EquipmentDefinition = catalog[id]
		if not item.shop_allowed: continue
		var p := float(shop_rules.quality_weights[item.quality])/100.0/float(counts[item.quality])
		items.append({"id":id,"per_slot":p,"three_slots":1-pow(1-p,3),"price":item.price})
	var searches: Array = []
	for spec in [["C01",int(prices.C)],["R01",int(prices.B)],["E01",int(prices.A)],["physical_any",int(prices.B)]]:
		for sample in range(100):
			var shop := Shop.new()
			shop.initialize(ROSTER,RunRandom.create_rng("e1-search-%d" % sample,&"e1",&"recruitment"),RunRandom.create_rng("e1-search-%d" % sample,&"e1",&"equipment"))
			shop.owned[1] = {"grade":0,"tier":0,"route":""}
			shop.gold = spec[1]
			shop.open_shop()
			var visits: Array = []
			var bought := ""
			var refresh_spent := 0
			while true:
				visits.append(shop.equipment_offers.duplicate())
				for slot in range(shop.equipment_offers.size()):
					var id: String = shop.equipment_offers[slot]
					var item: EquipmentDefinition = catalog[id]
					var suitable: bool = id == spec[0] or (spec[0] == "physical_any" and float(item.stats.get("pa",0)) > 0)
					if suitable and shop.gold >= item.price:
						require(shop.buy_equipment(slot,shop.revision),"Search purchase")
						bought = id
						break
				if not bought.is_empty(): break
				var reserve: int = 12 if spec[0] == "physical_any" else catalog[spec[0]].price
				if shop.gold-shop.refresh_cost() < reserve: break
				refresh_spent += shop.refresh_cost()
				require(shop.refresh(shop.revision),"Search refresh")
			searches.append({"target":spec[0],"budget":spec[1],"seed":"e1-search-%d" % sample,"bought":bought,"refresh_spent":refresh_spent,
				"purchase_spent":int(spec[1])-shop.gold-refresh_spent,"remaining":shop.gold,"offers":visits,"refreshes":shop.refresh_count})
	return {"quality_counts":counts,"rules":shop_rules,"item_probabilities":items,"searches":searches}

func exceptional_rows() -> Array:
	var result: Array = []
	for role in [0,1,2]:
		for route in ["A", "B"]:
			result.append({"role":role,"route":route,"grade_before":2,"grade_after":3,
				"price":int(prices.A),"direct_purchase_price":int(prices.S),
				"before":measure(recruit(role,2,route),2),"after":measure(recruit(role,3,route),2)})
	return result

func counter_rows() -> Array:
	var result: Array = []
	for type: String in ["evasion","block"]:
		for role in [1,2]:
			for gate in [0.0,0.1,0.3]:
				var target := recruit(0,1)
				var field: StringName = &"evasion_rate" if type == "evasion" else &"block_rate"
				target.add_upgrade(StatModifier.create(&"gate",&"probe",field,gate-float(target.get_stats().get(field))))
				var options: Array = [[],["C11" if role == 1 else "C10"],["R01" if role == 1 else "R02"]] if type == "evasion" else [[],["C09" if role == 1 else "R10"],["R09" if role == 1 else "R10"]]
				for gear: Array in options:
					var attack := recruit(role,1,"A",gear)
					result.append({"role":role,"enemy_attribute":type,"gate":gate,"gear":gear,"damage":damage(attack,target,0.5)})
	return result

func fingerprints() -> Dictionary:
	var result := {}
	var pending: Array[String] = ["res://data","res://scripts/units","res://scripts/battle","res://scripts/equipment","res://scripts/skills"]
	while not pending.is_empty():
		var directory := pending.pop_back() as String
		for sub: String in DirAccess.get_directories_at(directory): pending.append(directory+"/"+sub)
		for file: String in DirAccess.get_files_at(directory):
			if file.get_extension() in ["json","tres","gd"]:
				result[directory+"/"+file] = FileAccess.get_sha256(directory+"/"+file)
	for file in ["res://scripts/run/recruitment_shop.gd","res://scripts/run/act_definition.gd","res://scripts/analysis/equipment_value_report.gd",ACT.resource_path]:
		result[file] = FileAccess.get_sha256(file)
	return result

func historical_hashes() -> Dictionary:
	var result := {}
	for path: String in HISTORICAL_INPUTS:
		result[path] = FileAccess.get_sha256(path) if FileAccess.file_exists(path) else "missing"
	return result

func generate() -> Dictionary:
	var initial_hashes := fingerprints()
	var result := {"schema":3,"date":"2026-12-30","config_baseline":"a368cd7 historical chapter fixture / current battle implementation","engine":Engine.get_version_info().string,
		"provenance":{"kind":"historical_configuration_rerun_not_original_bytes","original_e1_sha256":"0119cdc44d05c84736275f4a8b5ca2461017f4517cea3c1120ee1bae39329061",
			"chapter_fixture":ACT.resource_path,"chapter_source":"git:a368cd7:data/run/first_act.tres","original_evidence_date":"2026-12-01"},
		"scope":"Static catalog lab, including items outside the workshop. S uses the same reference gear as A. Chapter progression and shop availability are outside this comparison.","hashes":initial_hashes,
		"panel":panel_rows(),"budgets":budget_rows(),"exceptions":exceptional_rows(),"counters":counter_rows(),"supply":supply_rows(),"growth":[]}
	for item: String in SPECIAL:
		for at in [1,6,10]:
			for seed_offset in range(5): result.growth.append(growth_series(item,at,seed_offset))
		print("E1 report: %s timing complete; %d real battles" % [item,battles])
	require(fingerprints() == initial_hashes,"Source resources unchanged during report")
	result.battles = battles
	result.errors = errors.duplicate()
	return result

func write(report: Dictionary) -> bool:
	if DirAccess.make_dir_recursive_absolute(OUT) != OK: return false
	var file := FileAccess.open(OUT+"report.json",FileAccess.WRITE)
	if file == null: return false
	file.store_string(JSON.stringify(report,"\t"))
	return true
