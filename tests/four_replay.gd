extends SceneTree
## Only reconstruct recorded encounters in isolation. No RunFlowState instance or shop writes.
const DIR := "res://.godot/four/"
const ROSTER := RunFlowState.STARTER_ROSTER
var acts: Array[ActDefinition] = [preload("res://data/run/first_act.tres"),
	preload("res://scripts/run/second_act_content.gd").create_act(),preload("res://scripts/run/third_act_content.gd").create_act()]
var catalog := EquipmentDefinition.load_catalog()
var pools := {}
var failed := false
var previous := {}
var refs := {}

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size()!=2 or not args[0].is_valid_int() or args[1] not in ["check","model"]:
		quit(1)
		return
	var source := FileAccess.open(DIR+"in"+args[0]+".jsonl",FileAccess.READ)
	var output := FileAccess.open(DIR+args[1]+args[0]+".jsonl",FileAccess.WRITE)
	if not source or not output:
		quit(2)
		return
	var templates: Dictionary = JSON.parse_string(source.get_line())
	for a in templates:
		refs[a]=[]
		for b in templates[a]: refs[a].append(_player(b))
	while not source.eof_reached():
		var line := source.get_line()
		if line.is_empty(): continue
		var b: Dictionary = JSON.parse_string(line)
		var row := _measure(b,args[1]=="model")
		if failed or row.is_empty():
			push_error("Cannot reconstruct %s %s" % [b.key,b.enemy])
			quit(3)
			return
		output.store_line(JSON.stringify(row))
		if b.type=="boss": output.flush()
	output.close()
	quit(0)

func _player(b: Dictionary, omit := "") -> Dictionary:
	var team := {}
	var number := 0
	for pos in b.party:
		var idx := int(b.party[pos])
		var key := str(idx)
		var spec: Dictionary = b.builds[key]
		var grade := 0 if omit=="grades" else int(b.grades[key])
		var definition: CharacterDefinition = ROSTER.characters[idx]
		var unit := RecruitmentShop.make_recruit(definition,{"grade":grade,"tier":mini(2,grade),
			"route":spec.route if grade>0 else "","imprints":{} if omit=="marks" else spec.marks},StringName("ally:%s"%definition.definition_id))
		if not unit or definition.display_name!=spec.name:
			failed=true
			return {}
		var items := {}
		if omit!="gear":
			for item in spec.items:
				if not catalog.has(item) or catalog[item].kind!="static": failed=true
				number+=1
				items[number]={"definition":item,"owner":idx}
		EquipmentInventory.apply_snapshot(unit,idx,items,catalog)
		team[int(pos)]=unit
	var relics: Array[StringName] = []
	if omit!="relics": relics.assign(b.relic_ids)
	return {"party":team,"pattern":b.pattern,"relics":relics}

func _enemies(b: Dictionary, act: ActDefinition) -> Dictionary:
	var key := "%d-%d-%s"%[int(b.act),int(b.row),b.type]
	if not pools.has(key):
		var group := {}
		for item in act.encounter_pool(b.type,int(b.row)):
			var supply: bool = b.act==1 and b.row<=2
			var scaled := act.scaled_encounter(item,int(b.row),b.type,supply)
			if supply:
				# Mirror ActMapGenerator's opening overrides only on disposable copies.
				scaled.hp_multiplier=0.12 if b.row==1 else 0.16
				scaled.attack_multiplier=0.16 if b.row==1 else 0.21
				for i in scaled.enemy_characters.size():
					var original:=scaled.enemy_characters[i]
					if original.definition_id!=&"guard": continue
					var guard:=original.duplicate() as CharacterDefinition
					guard.base_stats=original.base_stats.copy()
					guard.base_stats.max_hp=25000
					guard.base_stats.physical_defense=1000
					guard.base_stats.magic_defense=1000
					scaled.enemy_characters[i]=guard
			group[String(item.id)]=scaled
		pools[key]=group
	if not pools[key].has(b.enemy): return {}
	var e := pools[key][b.enemy] as EncounterDefinition
	e.battle_buffs.assign(b.buffs)
	e.order=b.order.duplicate()
	for field in ["slot","attack","cover"]:
		if e.order.has(field): e.order[field]=int(e.order[field])
	return e.create_party()

func _profile(team: Dictionary) -> Dictionary:
	var profile := {}
	for slot: int in team:
		var u: RunUnit = team[slot]
		var s := u.get_stats()
		var effects := []
		for link in u.get_bindings(): effects.append(String(link.effect.kind))
		var ultimate := u.get_ultimate_skill()
		profile[slot]={"name":u.display_name,"hp":s.max_hp,"atk":maxi(s.physical_attack,s.magic_attack),
			"magic":int(s.magic_attack>s.physical_attack),"def":s.physical_defense,"res":s.magic_defense,"speed":s.speed,
			"morale":u.get_resource_profile().initial_morale+u.entry_morale_bonus,"effects":effects,
			"power":ultimate.multiplier if ultimate.deals_damage else 0.0}
	return profile

func _play(team: Dictionary, foe: Dictionary, chapter: ActDefinition, roll: int) -> Array:
	var battle := BattleSimulation.new()
	battle.formation=chapter.formation.with_pattern(team.pattern)
	battle.rules=chapter.battle_rules
	if not battle.start(team.party,foe,roll,team.relics):
		failed=true
		push_error(battle.last_error)
		return [-1,-1]
	var outcome := battle.run_to_end()
	if outcome not in [&"ally",&"enemy",&"draw"]: failed=true
	return [int(outcome==&"ally"),battle.action_number]

func _rolls(team: Dictionary, foe: Dictionary, chapter: ActDefinition, key: String, n: int) -> Array:
	var trials := []
	for j in n:
		var fresh := ("four-v1-%s-%d"%[key,j]).hash()
		trials.append(_play(team,foe,chapter,fresh)[0])
	return trials

func _measure(b: Dictionary, estimate: bool) -> Dictionary:
	var chapter := acts[int(b.act)-1]
	var team := _player(b)
	var foe := _enemies(b,chapter)
	if failed or team.is_empty() or foe.is_empty(): return {}
	var data := {"key":b.key,"audit":_play(team,foe,chapter,int(b.check_seed))}
	if not estimate: return data
	data.ally=_profile(team.party)
	data.foe=_profile(foe)
	var boss: bool = b.type=="boss"
	data.trials=_rolls(team,foe,chapter,b.key,16 if boss else 3)
	if boss:
		data.reference=[]
		for ref in refs[str(int(b.act))]:
			data.reference.append(_rolls(ref,foe,chapter,b.key,2))
		data.without={}
		for mode in ["gear","relics","grades","marks"]:
			data.without[mode]=_rolls(_player(b,mode),foe,chapter,b.key,4)
		var game: String = b.key.get_slice("-",0)
		if previous.has(game):
			data.earlier=_rolls(previous[game],foe,chapter,b.key,4)
		previous[game]=team
	return data

