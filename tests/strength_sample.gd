extends "res://tests/run_rotation_routes.gd"
## Independent, read-only calibration. The parent owns all campaign decisions.
## godot --headless --path . --script res://tests/strength_sample.gd -- 1000 4 pilot fixed,five,selective
const BASE := "res://.godot/strength/"
const ORDER := preload("res://scripts/run/field_order.gd")
var anchors := []
var seen := {}
var sample := {}
var meta := {}
var root_label := ""
var failed := false
var total := 0
var handle: FileAccess
var detailed := false

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	detailed = args.size() == 5 and args[4] == "detail" and args[3] == "selective"
	if (args.size() != 4 and not detailed) or int(args[1]) <= 0 or int(args[0]) < 0:
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(BASE))
	handle = FileAccess.open(BASE + args[2].validate_filename() + ".jsonl",FileAccess.WRITE)
	if handle == null or not _setup_bank():
		quit(1)
		return
	var start_time := Time.get_ticks_msec()
	for i in range(int(args[0]), int(args[0])+int(args[1])):
		for method in args[3].split(","):
			if method not in ["fixed","five","selective","blind"]:
				quit(2)
				return
			policy = method
			root_label = "act-one-%d" % i
			seen = {}
			if not _campaign(root_label) or failed or flow.phase not in [&"won",&"lost"]:
				push_error("Incomplete run %s %s" % [root_label,method])
				quit(1)
				return
			handle.store_line(JSON.stringify({"seed":i,"policy":method,"cleared":flow.cleared_act_ids.size(),
				"max_hearts":RunFlowState.MAX_HEARTS,"hearts_left":flow.hearts,"fights":route}))
			handle.flush()
		print("SAMPLE ",i," elapsed_ms=",Time.get_ticks_msec()-start_time," probes=",total)
	handle.close()
	quit(0)

# Six fixed matchups, shared across all acts. No encounter roll or actual outcome
# enters the score. Each anchor uses two common random numbers across lineups.
func _setup_bank() -> bool:
	for spec in [[0,6,"monster",0,[]],[0,16,"boss",0,["vitality","triage","impatience"]],
			[1,10,"elite",1,["damage"]],[1,16,"boss",0,["initiative","bastion","damage"]],
			[2,10,"monster",2,[]],[2,16,"boss",1,["rebirth","initiative","vitality"]]]:
		var chapter: ActDefinition = acts[spec[0]]
		var bank := chapter.encounter_pool(spec[2],spec[1])
		if bank.size() <= spec[3]: return false
		var e := chapter.scaled_encounter(bank[spec[3]],spec[1],spec[2])
		for id in spec[4]: e.battle_buffs.append(StringName(id))
		var n := RunMapNode.new()
		n.id = StringName("benchmark%d" % anchors.size())
		n.map_type = StringName(spec[2])
		n.row = spec[1]
		# Include all five orders so physical/magical defense isn't oversampled.
		for salt in 128:
			ORDER.assign(e,"benchmark-v1-%d" % salt,chapter.id,n)
			if e.order.kind == ["mirror","drum","iron","ward","triage","drum"][anchors.size()]: break
		anchors.append({"name":e.display_name,"id":e.id,"order":e.order,"buffs":e.battle_buffs,"act":spec[0]+1,"row":spec[1],"kind":spec[2],"party":e.create_party()})
		if anchors[-1].party.is_empty(): return false
	var labels := []
	for a: Dictionary in anchors:
		var clean := a.duplicate()
		clean.erase("party")
		labels.append(clean)
	handle.store_line(JSON.stringify({"bank":labels}))
	return true

func _trial(party: Dictionary, enemies: Dictionary, formation: FormationDefinition, roll: int, metric := false) -> Dictionary:
	var sim := BattleSimulation.new()
	sim.formation = formation
	sim.rules = flow.act.battle_rules
	if not sim.start(party,enemies,roll,flow.relic_ids):
		push_error(sim.last_error)
		failed = true
		return {}
	var winner := sim.run_to_end()
	total += 1
	if winner not in [&"ally",&"enemy",&"draw"]: failed = true
	var margin := 0.0
	if metric:
		var hp := {&"ally":0.0,&"enemy":0.0}
		var cap := {&"ally":0.0,&"enemy":0.0}
		for u in sim.units:
			hp[u.team_id] += u.current_hp
			cap[u.team_id] += u.get_stats().max_hp
		margin = hp.ally / cap.ally - hp.enemy / cap.enemy
	return {"won":int(winner == &"ally"),"actions":sim.action_number,"margin":margin,"draw":winner==&"draw"}

func _formation() -> bool:
	if not super._formation(): return false
	var e := flow.current_encounter()
	var kind := String(flow.current_room_type())
	var row := flow.inspect_node(flow.current_node_id).row
	var key := "%d-%s" % [flow.act_index, kind]
	var checkpoint := not seen.has(key) and (kind != "monster" or row >= 6)
	if flow.act_index == 0 and row == 1:
		key = "opening"
		checkpoint = not seen.has(key)
	sample = {}
	meta = {"type":kind,"label":e.display_name,"strength_order":e.order.get("kind",""),"relic_count":flow.relic_ids.size(),
		"attempt":flow.battle_attempt,"hearts_before":flow.hearts}
	if detailed:
		audit = flow.battle_attempt == 1
		meta["roll"] = flow.battle_seed()
		meta["builds"] = {}
		meta["relic_ids"] = flow.relic_ids.duplicate()
		for member in flow.player_layout.values():
			var unit_data := {"name":ROSTER.characters[member].display_name,
				"route":flow.shop.owned[member].get("route",""),
				"marks":flow.shop.owned[member].get("imprints",{}).duplicate(),"items":[]}
			for item in flow.shop.equipment.instances.values():
				if item.owner == member: unit_data.items.append(item.definition)
			meta.builds[member] = unit_data
	if not checkpoint: return true
	audit = true
	seen[key] = true
	var party := {}
	var medium := "无通灵师"
	var seals := 0
	var pieces := 0
	for slot in flow.player_layout:
		var member: int = flow.player_layout[slot]
		party[slot] = _recruit(member)
		if member in MEDIA: medium = ROSTER.characters[member].display_name
		seals += flow.shop.owned[member].get("imprints",{}).size()
		pieces += _worn(member)
	var form := flow.active_formation()
	var margins := []
	for j in anchors.size():
		var bench_form := acts[anchors[j].act-1].formation.with_pattern(form.display_name)
		for salt in 2:
			var probe := _trial(party,anchors[j].party,bench_form,410000+100*j+salt,true)
			if probe.is_empty(): return false
			margins.append(snappedf(probe.margin,0.00001))
	var foe := e.create_party()
	var roll := flow.battle_seed()
	var check := _trial(party,foe,form,roll)
	var rerolls := []
	for salt in [1,2,3]:
		rerolls.append(_trial(party,foe,form,("trial-%s-%s-%d"%[root_label,key,salt]).hash()).won)
	var hp := []
	for factor in [0.9,1.1]:
		var variant := e.duplicate() as EncounterDefinition
		variant.hp_multiplier = e.hp_multiplier * factor
		hp.append(_trial(party,variant.create_party(),form,roll).won)
	sample = {"margins":margins,"reroll":rerolls,"health":hp,"control":check,"medium":medium,"seals":seals,"gear":pieces,"relics":flow.relic_ids.duplicate()}
	if detailed and kind == "boss":
		# Keep the original squad, order and random numbers for each paired replay.
		var rolls := [roll]
		for salt in range(1,8):
			var extra := ("trial-%s-%s-%d"%[root_label,key,salt]).hash()
			rolls.append(extra)
			if salt > 3: sample.reroll.append(_trial(party,foe,form,extra).won)
		sample["rolls"] = rolls
		sample["changes"] = {}
		for change in ["hp90","hp110"] + Array(e.battle_buffs):
			var alt := e.duplicate() as EncounterDefinition
			alt.battle_buffs = e.battle_buffs.duplicate()
			var results := []
			if change in ["hp90","hp110"]:
				alt.hp_multiplier = e.hp_multiplier * (0.9 if change == "hp90" else 1.1)
				results.append(hp[0 if change == "hp90" else 1])
			else:
				alt.battle_buffs.erase(change)
			var alt_party := alt.create_party()
			for i in range(results.size(), 3):
				results.append(_trial(party,alt_party,form,rolls[i]).won)
			sample.changes[change] = results
		if e.battle_buffs.size() != 3: return false
	return not failed

func _battle() -> bool:
	# The default run compares at checkpoints. Detail mode compares every first attempt.
	audit = false
	if not super._battle(): return false
	var b: Dictionary = route[-1]
	b.merge(meta)
	if not sample.is_empty():
		if sample.control.won != int(b.outcome == &"victory") or sample.control.actions != b.actions or sample.control.draw != (b.outcome == &"draw"):
			push_error("Actual combat differs from isolated replay")
			return false
		b["sample"] = sample
	return true
