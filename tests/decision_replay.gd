extends "res://tests/run_rotation_routes.gd"
## Reconstruct the recorded campaign including retries. Keep the enemy, map and
## four rolls fixed. Only the isolated comparison advances past a failed test.
const DEFAULTS := preload("res://tests/decision_default.gd")
const FOLDER := "res://.godot/decisions/"
var output: FileAccess
var run_number: int
var cases: Array[Dictionary] = []
var buyer := DEFAULTS.new()

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or not args[0].is_valid_int() or not args[1].is_valid_int() or int(args[1]) <= 0:
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
	output = FileAccess.open(FOLDER + args[0] + ".jsonl",FileAccess.WRITE)
	if not output:
		quit(2)
		return
	policy = "selective"
	for i in range(int(args[0]),int(args[0])+int(args[1])):
		run_number = i
		cases.clear()
		var label := "act-one-%d" % i
		if not _campaign(label) or cases.is_empty() or not _defaults(label):
			push_error("Replay failed: %s, %s, %s, %s" % [label,flow.phase,flow.current_node_id,flow.last_error])
			quit(3)
			return
		output.store_line(JSON.stringify({"seed":i,"cases":cases,"audit":route.map(_audit)}))
		output.flush()
	output.close()
	quit(0)

func _audit(b: Dictionary) -> Array:
	return [b.act,b.row,b.enemy,b.party,b.pattern,b.outcome,b.actions,b.order,b.buffs,b.grades,b.gold]

func _identity() -> Dictionary:
	var encounter := flow.current_encounter()
	var row := flow.inspect_node(flow.current_node_id).row
	return {"key":"%d-%d-%02d" % [run_number,flow.act_index+1,row],"type":flow.current_room_type(),
		"enemy":encounter.id,"order":encounter.order.duplicate(),"buffs":encounter.battle_buffs.duplicate(),
		"roll":str(flow.battle_seed())}

# Use the game's recruitment order and default formation. Never inspect the
# enemy or combat results to decide who to field. Skip a second spirit medium.
func _automatic() -> Dictionary:
	var layout := {}
	var slots: Array = FormationDefinition.PATTERNS["十字阵"]
	for idx: int in flow.shop.owned:
		if layout.size() == slots.size(): break
		var slot: int = slots[layout.size()]
		layout[slot] = idx
		if not flow.is_player_layout_valid(layout,false,"十字阵"): layout.erase(slot)
	return layout

func _measure_default(identity: Dictionary) -> Dictionary:
	var layout := _automatic()
	if layout.is_empty() or not flow.is_player_layout_valid(layout,false,"十字阵"): return {}
	var party := {}
	var pieces := 0
	var marks := 0
	var tiers := 0
	for pos: int in layout:
		var member: int = layout[pos]
		party[pos] = _recruit(member)
		pieces += _worn(member)
		marks += flow.shop.owned[member].get("imprints",{}).size()
		tiers += mini(2,flow.shop.owned[member].grade)
	var foe := flow.current_encounter().create_party()
	var form := flow.act.formation.with_pattern("十字阵")
	var trials := []
	for j in range(-1,3):
		var roll := int(identity.roll) if j < 0 else ("four-v1-%s-%d" % [identity.key,j]).hash()
		var sim := BattleSimulation.new()
		sim.formation = form
		sim.rules = flow.act.battle_rules
		if not sim.start(party,foe,roll,flow.relic_ids): return {}
		var won := sim.run_to_end()
		if won not in [&"ally",&"enemy",&"draw"]: return {}
		trials.append(int(won == &"ally"))
	return {"party":layout,"trials":trials,"relics":flow.relic_ids.duplicate(),
		"tiers":tiers,"gear":pieces,"marks":marks,"gold":flow.shop.gold}

# Run the original policy unmodified, including retries and actual rewards.
func _battle() -> bool:
	if flow.battle_attempt == 1:
		var identity := _identity()
		var built := _measure_default(identity)
		if built.is_empty(): return false
		cases.append({"id":identity,"built":built})
	return super._battle()

func _defaults(label: String) -> bool:
	flow = RunFlowState.new()
	rng.seed = ("default-v1:" + label).hash()
	if not flow.start_campaign(acts,label): return false
	var cursor := 0
	for visit in 250:
		match flow.phase:
			&"choosing_relic":
				var choices := flow.opening_relic_choices
				var relic := choices[rng.randi_range(0,choices.size()-1)]
				if not flow.choose_opening_relic(relic,flow.run_id,flow.visit_id): return false
			&"between_acts":
				if not flow.advance_act(flow.run_id,flow.act.id): return false
			&"shopping":
				if not buyer.shop(flow,rng) or not flow.close_shop(flow.shop.revision,flow.run_id): return false
			&"choosing":
				var available := flow.get_available_nodes()
				var dest := available[0]
				for node in available:
					if flow.inspect_node(node).map_type == &"unknown":
						dest = node
						break
				if not flow.enter_node(dest): return false
			&"in_room":
				var event := flow.current_event()
				if event and event.choice_kind != &"" and flow.event_result_text.is_empty():
					var enabled := flow.event_choices().filter(func(x): return x.enabled)
					if enabled.is_empty(): return false
					var pick: Dictionary = enabled[rng.randi_range(0,enabled.size()-1)]
					if not flow.choose_event(pick.id,flow.run_id,flow.visit_id): return false
				if not flow.complete_room(flow.make_result(&"completed")): return false
			&"preparing_battle":
				var record := cases[cursor]
				if record.id != _identity():
					push_error("Mismatch %s vs %s" % [record.id,_identity()])
					return false
				record.base = _measure_default(record.id)
				if record.base.is_empty(): return false
				cursor += 1
				if cursor == cases.size(): return true
				# Condition the next checkpoint on receiving the usual clear
				# reward. The recorded test losses above are never overwritten.
				if not flow.begin_battle("十字阵",record.base.party): return false
				var progress := flow.make_result(&"victory")
				if not flow.await_result(progress) or not flow.complete_room(progress): return false
			_: return false
	return false
