extends "res://tests/decision_replay.gd"
## -- 5000 4. Use the archived outcomes for progression, including retries.
## The baseline receives clear rewards up to the same last station. No combat
## rolls are consumed here. All lineup decisions still use the ordinary APIs.
const SNAP_DIR := "res://.godot/independent/"
var frames: Array[Dictionary] = []
var archive: Dictionary
var fight_index := 0
var case_index := 0
var station_index := 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or not args[0].is_valid_int() or not args[1].is_valid_int() or int(args[1]) <= 0:
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SNAP_DIR))
	output = FileAccess.open(SNAP_DIR+"snap"+args[0]+".jsonl",FileAccess.WRITE)
	if not output:
		quit(2)
		return
	policy = "selective"
	var records := {}
	for i in range(int(args[0]),int(args[0])+int(args[1])):
		if not records.has(i):
			# decision_replay archives are sharded into batches of four seeds.
			var file := FileAccess.open(FOLDER+str(i-i%4)+".jsonl",FileAccess.READ)
			if not file:
				quit(2)
				return
			while not file.eof_reached():
				var line := file.get_line()
				if line.is_empty(): continue
				var record: Dictionary = JSON.parse_string(line)
				records[int(record.seed)] = record
			file.close()
		if not records.has(i):
			quit(2)
			return
		archive = records[i]
		run_number = i
		frames.clear()
		var label := "act-one-%d" % i
		if not _collect(label,false) or not _collect(label,true):
			push_error("Snapshot failed: %s phase=%s node=%s station=%d fight=%d %s" % [label,flow.phase,flow.current_node_id,station_index,fight_index,flow.last_error])
			quit(3)
			return
		output.store_line(JSON.stringify({"seed":i,"frames":frames}))
		output.flush()
		print("SNAPSHOT ",i," stations=",frames.size()," fights=",case_index)
	output.close()
	quit(0)

func _collect(label: String, baseline: bool) -> bool:
	flow = RunFlowState.new()
	build = FIXED.new()
	fight_index = 0
	case_index = 0
	station_index = 0
	rng.seed = (("default-v1:" if baseline else "policy:")+label).hash()
	if not flow.start_campaign(acts,label): return false
	for visit in 250:
		if baseline and station_index == frames.size(): return case_index == archive.cases.size()
		match flow.phase:
			&"won", &"lost":
				return not baseline and fight_index == archive.audit.size() and case_index == archive.cases.size() and not frames.is_empty()
			&"choosing_relic":
				var relic := &"war_banner" if flow.act_index == 0 else &"counter_bastion"
				if baseline:
					var choices := flow.opening_relic_choices
					relic = choices[rng.randi_range(0,choices.size()-1)]
				if not flow.choose_opening_relic(relic,flow.run_id,flow.visit_id): return false
			&"between_acts":
				if not flow.advance_act(flow.run_id,flow.act.id): return false
			&"shopping":
				var node_shop := flow.shop_reason == &"node"
				if baseline:
					if not buyer.shop(flow,rng): return false
				else:
					var core := flow.shop.owned.keys().slice(0,5)
					build.shop(flow,core if core.size()==5 else [])
					if not _buy_reserves() or not build.errors.is_empty(): return false
				if not flow.close_shop(flow.shop.revision,flow.run_id): return false
				if node_shop and not _capture(baseline): return false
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
				var before := {}
				if event and event.choice_kind == &"expedition_cache": before = _teams(baseline)
				if event and event.choice_kind != &"" and flow.event_result_text.is_empty():
					if not _take_event(baseline): return false
				if not flow.complete_room(flow.make_result(&"completed")) or not _capture(baseline,before): return false
			&"preparing_battle":
				if not _advance_fight(baseline): return false
			_: return false
	return false

func _advance_fight(baseline: bool) -> bool:
	var outcome := &"victory"
	if baseline:
		if not flow.begin_battle("十字阵",_automatic()): return false
	else:
		if fight_index >= archive.audit.size() or not _formation(): return false
		var audit_row: Array = archive.audit[fight_index]
		var e := flow.current_encounter()
		var grades := {}
		for member in flow.player_layout.values(): grades[member] = flow.shop.owned[member].grade
		var current := [flow.act_index+1,flow.inspect_node(flow.current_node_id).row,e.id,flow.player_layout,flow.active_formation().display_name,e.order,e.battle_buffs,grades,flow.shop.gold]
		if JSON.parse_string(JSON.stringify(current)) != audit_row.slice(0,5)+audit_row.slice(7):
			push_error("Archived fight differs: %s vs %s" % [current,audit_row])
			return false
		outcome = StringName(audit_row[5])
		fight_index += 1
	if flow.battle_attempt == 1:
		if case_index >= archive.cases.size(): return false
		var item: Dictionary = archive.cases[case_index]
		if item.id != JSON.parse_string(JSON.stringify(_identity())) or not _capture(baseline): return false
		var key := "base" if baseline else "built"
		var team: Dictionary = frames[station_index-1][key]
		if not _same_build(team,item[key]): return false
		case_index += 1
		if baseline and station_index == frames.size(): return true
	var result := flow.make_result(outcome)
	return flow.await_result(result) and flow.complete_room(result)

func _same_build(team: Dictionary, reference: Dictionary) -> bool:
	var summary := [team.party,team.relic_ids,flow.shop.gold,0,0,0]
	for member in team.grades:
		summary[3] += int(team.grades[member])
		summary[4] += team.builds[member].marks.size()
		summary[5] += team.builds[member].items.size()
	return JSON.parse_string(JSON.stringify(summary)) == [reference.party,reference.relics,reference.gold,reference.tiers,reference.marks,reference.gear]

func _capture(baseline: bool, before := {}) -> bool:
	var row := flow.inspect_node(flow.current_node_id).row
	# A question mark can also reveal a treasure away from the fixed cache row.
	if station_index != flow.act_index*16+row-1 or (flow.current_room_type() == &"treasure") != (not before.is_empty()): return false
	if not baseline: frames.append({"act":flow.act_index+1,"row":row})
	var frame := frames[station_index]
	if frame.act != flow.act_index+1 or frame.row != row: return false
	var after := _teams(baseline)
	for key: String in after:
		var team: Dictionary = after[key]
		if team.party.is_empty() or not flow.is_player_layout_valid(team.party,false,team.pattern): return false
		frame[key] = team
		if before.is_empty(): continue
		var prior: Dictionary = before[key]
		var reward: Dictionary = flow.visit_history[-1].get(&"finished_reward", {})
		var expected: Dictionary = prior.duplicate(true)
		if not reward.is_empty():
			var item: Dictionary = flow.shop.equipment.instances.get(reward.instance, {})
			if item.is_empty() or item.definition != reward.definition: return false
			if expected.builds.has(item.owner): expected.builds[item.owner].items.append(item.definition)
		else:
			var relic: StringName = flow.visit_history[-1].get(&"relic_reward", &"")
			if relic == &"" or relic in prior.relic_ids: return false
			expected.relic_ids.append(relic)
		if team != expected: return false
		frame["pre_"+key] = prior
	station_index += 1
	return true

func _teams(baseline: bool) -> Dictionary:
	var cross := _snapshot(_automatic(),"十字阵")
	if baseline: return {"base":cross}
	return {"built":cross,"actual":_snapshot(flow.player_layout,flow.active_formation().display_name)}

func _snapshot(layout: Dictionary, pattern: String) -> Dictionary:
	var grades := {}
	var builds := {}
	for member: int in layout.values():
		var record: Dictionary = flow.shop.owned[member]
		grades[member] = record.grade
		var items := []
		for equipment in flow.shop.equipment.instances.values():
			if equipment.owner == member: items.append(equipment.definition)
		builds[member] = {"name":ROSTER.characters[member].display_name,"route":record.get("route",""),
			"marks":record.get("imprints",{}).duplicate(),"items":items}
	return {"party":layout.duplicate(),"pattern":pattern,"grades":grades,"builds":builds,"relic_ids":flow.relic_ids.duplicate()}
