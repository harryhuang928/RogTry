extends "res://tests/decision_replay.gd"
## --headless --path ... --script res://tests/run_challenge_comparison.gd -- --start=1200 --seeds=3
## Two isolated budget replays assume previous checkpoints paid their normal
## rewards. Results below come only from real fights, never the itinerary.
const LEVELS := [0, 10, 25, 50, 80, 100]
const REPORT_PATH := "res://.godot/challenge-comparison.json"
var points := {}
var seen := {}
var summary := {}
var panels: Array[Dictionary] = []
var simulations := 0


func _initialize() -> void:
	var first := 1200
	var count := 3
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--start="): first = int(arg.get_slice("=", 1))
		if arg.begins_with("--seeds="): count = int(arg.get_slice("=", 1))
	if count <= 0 or first < 0:
		quit(1)
		return
	policy = "selective"
	for i in range(first, first + count):
		var label := "act-one-%d" % i
		run_number = i
		cases.clear()
		points.clear()
		seen.clear()
		if not _campaign(label) or points.is_empty() or not _defaults(label):
			push_error("Challenge itinerary failed: %s %s %s %s %s" % [label, flow.phase, flow.current_node_id, flow.last_error, build.errors])
			quit(2)
			return
		for point: Dictionary in points.values():
			if not point.teams.has("default") or not _compare(point):
				push_error("Incomplete challenge comparison at " + point.id.key)
				quit(3)
				return
	for group: Dictionary in summary.values():
		for name in ["adjusted", "fixed", "default", "built"]:
			if not group.has(name): continue
			var item: Dictionary = group[name]
			item.mean_rounds = snappedf(float(item.rounds) / group.n, 0.01)
			item.win_rate = snappedf(float(item.wins) / group.n, 0.0001)
	var file := FileAccess.open(REPORT_PATH, FileAccess.WRITE)
	if not file:
		quit(4)
		return
	file.store_string(JSON.stringify({
		"scope":"Paired first attempts at fixed checkpoints with standard rewards assumed for prior rooms. Fixed level-0 economy, route and opening relic rules. No campaign win-rate estimate.",
		"teams":"default = decision_default purchases. built = selective buyer, automatic cross. fixed = adjusted members in purchase-order cross. adjusted = selective positioning. Flips compare fixed vs adjusted.",
		"modes":"stats = level-0 roster and buffs with scaling only. full = level's enemy ranks, buffs and combat mechanics. Boundary comparisons use adjusted only. off removes just that rule. previous uses level minus one.",
		"metrics":"First round and pre-ultimate casualties count distinct allies. before_team_ult counts fights losing anyone before the first allied ultimate. A draw is a non-win.",
		"start":first, "seeds":count, "simulations":simulations, "summary":summary, "panels":panels}, "\t", true))
	file.close()
	for level in LEVELS:
		for mode in ["stats", "full"]:
			var key := "%d/%s/all" % [level, mode]
			var group: Dictionary = summary[key]
			var tuned: Dictionary = group.adjusted
			print("CHALLENGE %s n=%d wins(default/built/fixed/adjusted)=%d/%d/%d/%d flips=+%d/-%d adjusted(r1_loss_fights=%d pre_own_ult_deaths=%d pre_team_ult_loss_fights=%d mean_rounds=%.2f)" % [
				key, group.n, group["default"].wins, group.built.wins, group.fixed.wins, tuned.wins, group.flips, group.reversals,
				tuned.first_round_losses, tuned.before_own_ult, tuned.before_team_ult, float(tuned.rounds) / group.n])
	print("CHALLENGE_COMPARISON: %d panels, %d simulations, %s" % [panels.size(), simulations, REPORT_PATH])
	quit(0)


func _battle() -> bool:
	var identity := _identity()
	cases.append({"id": identity})
	if not _formation(): return false
	var chapter := flow.act_index + 1
	var row := flow.inspect_node(flow.current_node_id).row
	var kind := flow.current_room_type()
	var cache := row > flow.act.treasure_row
	var post := cache and not seen.has(chapter)
	if post: seen[chapter] = true
	var early := chapter == 1 and row in [6, 7, 8]
	var bonus_elite := kind == &"elite" and (chapter > 1 or cache) and not seen.has(-chapter)
	if bonus_elite: seen[-chapter] = true
	if early or post or bonus_elite or kind == &"boss":
		var fixed := {}
		var slots: Array = FormationDefinition.PATTERNS["十字阵"]
		for member in flow.shop.owned:
			if member in flow.player_layout.values(): fixed[slots[fixed.size()]] = member
		if not flow.is_player_layout_valid(fixed, false, "十字阵"): return false
		var groups := ["all", String(kind), "act%d_%s" % [chapter, kind]]
		if early: groups.append("early")
		if post: groups.append("act%d_post_cache" % chapter)
		if kind == &"boss" and &"damage" in identity.buffs: groups.append("act%d_boss_damage" % chapter)
		points[identity.key] = {"id":identity, "act":chapter, "row":row, "post":post, "groups":groups,
			"node":flow.current_node_id, "seed":flow.map.seed, "encounter":flow.current_encounter(),
			"teams":{"fixed":_team(fixed), "built":_team(_automatic()), "adjusted":_team(flow.player_layout, flow.player_pattern)}}
	# Same isolated budget convention as decision_replay._defaults(). This
	# callback is only for building the next panel. It is never a trial result.
	var progress := flow.make_result(&"victory")
	return flow.await_result(progress) and flow.complete_room(progress)


func _measure_default(identity: Dictionary) -> Dictionary:
	var layout := _automatic()
	if points.has(identity.key): points[identity.key].teams["default"] = _team(layout)
	return {"party":layout}


func _team(layout: Dictionary, pattern := "十字阵") -> Dictionary:
	var party := {}
	var roster := {}
	for slot: int in layout:
		var member: int = layout[slot]
		party[slot] = _recruit(member)
		roster[member] = {"grade":flow.shop.owned[member].grade, "gear":_worn(member)}
	return {"party":party, "layout":layout.duplicate(), "pattern":pattern, "roster":roster,
		"relics":flow.relic_ids.duplicate(), "gold":flow.shop.gold}


func _compare(point: Dictionary) -> bool:
	var record: Dictionary = point.id.duplicate(true)
	record.merge({"act":point.act, "row":point.row, "post":point.post, "node":point.node, "teams":{}, "trials":{}})
	for name in point.teams:
		record.teams[name] = point.teams[name].duplicate()
		record.teams[name].erase("party")
	for level in LEVELS:
		for mode in ["stats", "full"]:
			if not _trial(point, record, level, mode): return false
		if level == 0 and record.trials["0/stats"] != record.trials["0/full"]: return false
	var edges := []
	if point.post: edges.append(10)
	if point.id.type == &"elite" and (point.act > 1 or point.row > acts[0].treasure_row): edges.append(30)
	if point.id.type == &"boss":
		if point.act > 1: edges.append(60)
		edges.append(80)
	if point.act > 1: edges.append(70)
	for level in edges:
		for mode in ["previous", "off", "on"]:
			if not _trial(point, record, level, mode): return false
	panels.append(record)
	return true


func _trial(point: Dictionary, record: Dictionary, level: int, mode: String) -> bool:
	var key := "%d/%s" % [level, mode]
	var baseline: EncounterDefinition = point.encounter
	var trial := baseline.duplicate() as EncounterDefinition
	trial.battle_buffs = baseline.battle_buffs.duplicate()
	var rank := level - 1 if mode == "previous" else level
	var omit := level if mode == "off" else 0
	if mode == "stats":
		trial.difficulty = rank
		trial.boss_slot = 0
	else:
		if rank >= 30 and omit != 30 and point.id.type == &"elite" and (point.act > 1 or point.row > acts[0].treasure_row):
			RunFlowState.CHALLENGE.add_elite_buff(trial)
		trial.configure_challenge(rank, point.act, point.row, point.id.type, point.seed, point.node)
		trial.after_cache = rank >= 10 and point.post and omit != 10
		if omit == 60: trial.boss_slot = 0
		if omit == 70: trial.rebirth_slot = 0
	var enemies := trial.create_party()
	if enemies.is_empty(): return false
	var results := {}
	for name in point.teams:
		if mode not in ["stats", "full"] and name != "adjusted": continue
		var team: Dictionary = point.teams[name]
		var sim := BattleSimulation.new()
		var act: ActDefinition = acts[point.act - 1]
		sim.rules = act.battle_rules
		sim.formation = act.formation.with_pattern(team.pattern)
		if not sim.start(team.party, enemies, int(point.id.roll), team.relics):
			push_error(sim.last_error)
			return false
		# Guardian selection must still happen on the 80-off comparison.
		if omit == 80: sim.challenge.boss_slot = 0
		if sim.run_to_end() not in [&"ally", &"enemy", &"draw"]: return false
		simulations += 1
		results[name] = _metrics(sim)
	for group in point.groups: _aggregate(key + "/" + group, results)
	record.trials[key] = {"level":rank, "buffs":trial.battle_buffs, "grades":trial.enemy_grades,
		"rebirth":trial.rebirth_slot, "results":results}
	return true


func _metrics(sim: BattleSimulation) -> Dictionary:
	var data := {"wins":int(sim.result == &"ally"), "draws":int(sim.result == &"draw"), "rounds":sim.round_number,
		"first_round_losses":0, "first_round_deaths":0, "before_own_ult":0, "before_team_ult":0, "no_ultimate":1}
	var ultimates := {}
	var lost := {}
	for event: Dictionary in sim.events:
		if event.get("team") != &"ally": continue
		if event.type in [&"attack", &"skill"] and event.ultimate:
			ultimates[event.actor] = true
			data.no_ultimate = 0
		if event.type != &"unit_died" or lost.has(event.entity): continue
		lost[event.entity] = true
		if event.round == 1:
			data.first_round_losses = 1
			data.first_round_deaths += 1
		if ultimates.is_empty(): data.before_team_ult = 1
		if not ultimates.has(event.entity): data.before_own_ult += 1
	return data


func _aggregate(key: String, results: Dictionary) -> void:
	if not summary.has(key): summary[key] = {"n":0}
	var group: Dictionary = summary[key]
	group.n += 1
	for name in results:
		if not group.has(name): group[name] = {}
		for metric in results[name]:
			group[name][metric] = int(group[name].get(metric, 0)) + int(results[name][metric])
	if results.has("fixed"):
		var change := int(results.adjusted.wins) - int(results.fixed.wins)
		group.flips = int(group.get("flips", 0)) + int(change == 1)
		group.reversals = int(group.get("reversals", 0)) + int(change == -1)
