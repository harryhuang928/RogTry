extends SceneTree
## Same seed, same recruits, same boosts. Change one placement or bench slot.
## This is a counterfactual lab, not a campaign auto-player.
const ORDERS := preload("res://scripts/run/field_order.gd")
const ROSTER := RunFlowState.STARTER_ROSTER
const RELICS: Array[StringName] = [&"crit_sigil",&"counter_bastion",&"echo_hourglass",&"cleave_mark"]
const MARKS := {3:["守望","震荡"], 8:["蚀魔","震荡"], 12:["守望","续战"], 16:["接力","续战"], 5:["接力",""]}
const CORE := {2:8,4:3,5:12,6:16,8:5}
var act := preload("res://scripts/run/third_act_content.gd").create_act()
var units := {}
var layouts: Dictionary = {}
var failed := false

func _initialize() -> void:
	var gear := EquipmentInventory.new()
	# Recreate the promoted, fully forged core from the original workshop route.
	for owner: int in [8,3,12,16]:
		var items: Array = {8:["E02","E01","R10"],3:["E03"],12:["R06"],16:["R03"]}[owner]
		for slot in items.size():
			var uid := gear.acquire(items[slot])
			gear.instances[uid].owner = owner
			gear.instances[uid].slot = slot
	for index in ROSTER.characters.size():
		var record := {}
		if MARKS.has(index):
			var marks := {"basic":MARKS[index][0]}
			if MARKS[index][1] != "": marks.ultimate = MARKS[index][1]
			record = {"grade":3,"tier":2,"route":"A","imprints":marks}
		var unit := RecruitmentShop.make_recruit(ROSTER.characters[index],record,StringName("test_%d" % index))
		gear.apply_to(unit,index)
		units[index] = unit
	layouts["fixed"] = CORE
	for a: int in CORE:
		for b: int in CORE:
			if b <= a: continue
			var swapped := CORE.duplicate()
			swapped[a] = CORE[b]
			swapped[b] = CORE[a]
			layouts["swap%d%d" % [a,b]] = swapped
	for rookie in [0,1,2,4,6,11,13,14,15]:
		var changed := CORE.duplicate()
		changed[8] = rookie
		layouts["C%d" % rookie] = changed
	var report := []
	var total := {}
	var cells := 0
	for i in range(3):
		var map := ActMapGenerator.generate(act,"act-one-%d" % i)
		ORDERS.prepare_map(map,act)
		for node in ActMapGenerator.sorted_nodes(map):
			if node.encounter == null or node.row < 5: continue
			var fight: EncounterDefinition = node.encounter
			var seed_value := RunRandom.derive_seed(map.seed,act.id,&"battle",node.id)
			var team := fight.create_party()
			var record := {"map":map.seed,"id":node.id,"row":node.row,"order":fight.order,"enemy":fight.id,"buffs":fight.battle_buffs,"wins":[]}
			for key in layouts:
				if _fight(team,layouts[key],seed_value):
					record.wins.append(key)
					total[key] = int(total.get(key,0))+1
				cells += 1
			report.append(record)
	var position_flips := 0
	var reserve_flips := 0
	for row in report:
		if "fixed" in row.wins: continue
		if row.wins.any(func(key): return key.begins_with("swap")): position_flips += 1
		if row.wins.any(func(key): return key.begins_with("C")): reserve_flips += 1
	print("REVERSED BY A SINGLE CHANGE: positions ",position_flips," reserves ",reserve_flips)
	if position_flips == 0 or reserve_flips == 0:
		push_error("No losses reversed by positioning or an unequipped reserve")
		failed = true
	var file := FileAccess.open("res://.godot/order-matchups.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(report))
	file.close()
	print("MATCHUPS ", report.size(), " fights / ",cells," pairings, wins ",total)
	quit(1 if failed else 0)

func _fight(enemy: Dictionary, layout: Dictionary, seed_value: int) -> bool:
	var party := {}
	for slot: int in layout: party[slot] = units[layout[slot]]
	var sim := BattleSimulation.new()
	sim.rules = act.battle_rules
	sim.formation = act.formation
	if not sim.start(party,enemy,seed_value,RELICS):
		push_error(sim.last_error)
		failed = true
		return false
	return sim.run_to_end() == &"ally"
