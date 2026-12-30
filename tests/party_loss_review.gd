extends "res://tests/run_rotation_routes.gd"
## Replay only the final losses of measured selective campaigns. Never feed a tested move back into a campaign.
const FOLDER := "res://.godot/strength/"
var ending: Dictionary
var report: Dictionary
var number: int
var invalid := false

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or not args[0].is_valid_identifier():
		quit(1)
		return
	policy = "selective"
	for batch in range(int(args[1]), int(args[2])):
		var tag := "%s-%02d" % [args[0], batch]
		var file := FileAccess.open(FOLDER + tag + ".jsonl", FileAccess.READ)
		if not file:
			quit(1)
			return
		file.get_line()
		var cases := []
		var seeds := []
		while not file.eof_reached():
			var line := file.get_line()
			if line.is_empty(): continue
			var run: Dictionary = JSON.parse_string(line)
			number = int(run.seed)
			if run.policy != policy or run.max_hearts != 3:
				quit(1)
				return
			seeds.append(number)
			if run.hearts_left != 0: continue
			ending = run.fights[-1]
			report = {}
			if not _campaign("act-one-%d" % number) or invalid or report.is_empty() or flow.hearts != 0 or flow.phase != &"lost" or route.size() != run.fights.size():
				push_error("Campaign mismatch %d" % number)
				quit(1)
				return
			for i in route.size():
				for key in ["act","row","enemy","actions","outcome","pattern","rounds"]:
					if route[i][key] != run.fights[i][key]:
						push_error("Replay mismatch %d %d %s" % [number,i,key])
						quit(1)
						return
			cases.append(report)
		var output := FileAccess.open(FOLDER + tag + ".review", FileAccess.WRITE)
		output.store_line(JSON.stringify({"seeds":seeds, "losses":cases}))
		output.close()
		print("Reviewed ",tag," cases=",cases.size())
	quit(0)

func _formation() -> bool:
	if not super._formation(): return false
	if flow.act_index + 1 != ending.act or flow.inspect_node(flow.current_node_id).row != ending.row or flow.battle_attempt != ending.attempt:
		return true
	var now := flow.player_layout
	var slots := now.keys()
	slots.sort()
	if flow.hearts != 1 or now.size() != ending.party.size(): return false
	for slot in slots:
		if ending.party.get(str(slot),-1) != now[slot]: return false
	var pattern := flow.active_formation().display_name
	if _probe(now,pattern) != ending.outcome: return false
	report = {"seed":number,"base":_fresh(now),"slots":slots.size()}
	var reserves := flow.shop.owned.keys()
	reserves.sort()
	for mode in ["position","reserve"]:
		var tries := 0
		var wins := 0
		var first := {}
		for slot in slots:
			for other in (slots if mode == "position" else reserves):
				var candidate := now.duplicate()
				if mode == "position":
					if other <= slot: continue
					candidate[other] = now[slot]
					candidate[slot] = now[other]
				else:
					if other in now.values(): continue
					candidate[slot] = other
				if not flow.is_player_layout_valid(candidate,false,pattern): continue
				tries += 1
				var result := _probe(candidate,pattern)
				if result == "error": return false
				if result != "victory": continue
				wins += 1
				if first.is_empty():
					var action := "%d格%s换成%s" % [slot,ROSTER.characters[now[slot]].display_name,ROSTER.characters[candidate[slot]].display_name]
					if mode == "position":
						action = "%d格%s与%d格%s互换" % [slot,ROSTER.characters[now[slot]].display_name,other,ROSTER.characters[now[other]].display_name]
					first = {"action":action,"fresh":_fresh(candidate)}
		report[mode] = {"tries":tries,"wins":wins,"first":first}
	return not invalid

# The first winning edit is chosen only on the original battle. Evaluate it and
# the original team against the same five unused rolls. Never select by those rolls.
func _fresh(layout: Dictionary) -> Array:
	var party := {}
	for slot in layout: party[slot] = _recruit(layout[slot])
	var results := []
	var formation := flow.active_formation()
	for i in 5:
		var sim := BattleSimulation.new()
		sim.formation = formation
		sim.rules = flow.act.battle_rules
		var roll := ("loss-%d-start-%d"%[i,number]).hash()
		if not sim.start(party,flow.current_encounter().create_party(),roll,flow.relic_ids):
			invalid = true
			return []
		var winner := sim.run_to_end()
		if winner not in [&"ally",&"enemy",&"draw"]: invalid = true
		results.append(int(winner == &"ally"))
	return results

