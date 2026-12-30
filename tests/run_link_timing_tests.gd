extends "res://tests/run_rotation_routes.gd"
## Inspect the same turn with a single conditional item effect removed. Keep
## the base heal, morale effects, normal cooldowns and equipment stats intact.
var seen := 0
var tests := 0
var bad := 0
var seed_label := ""
var focus_row := 0
var focus_act := 0
var expected_link: StringName
var reserve_tested := false

func check(ok: bool, label: String) -> void:
	tests += 1
	if not ok:
		bad += 1
		push_error("%s %s: %s" % [link_kit,seed_label,label])

func _initialize() -> void:
	policy = "selective"
	# Character prices and enemy mediums changed which chapters these runs reach.
	# Select actual acquired checkpoints and compare every attempt, including losses.
	for spec in [["guard",52,1,4,&"cover"],["guard",52,1,16,&"cover"],
		["care",19,2,14,&"rescue"],["pursuit",19,1,16,&"pursuit"]]:
		link_kit = spec[0]
		seed_label = "act-one-%d" % spec[1]
		focus_act = spec[2]
		focus_row = spec[3]
		expected_link = spec[4]
		var previous := seen
		check(_campaign(seed_label),"Campaign complete")
		check(seen>previous,"Reached the selected encounter through the real shop and map")
	check(seen >= 7 and reserve_tested, "Both first attempts and repeat attempts include real alternatives")
	print("LINK_TIMING_TESTS: %d checks, %d failures" % [tests,bad])
	quit(1 if bad else 0)

func _replay(layout: Dictionary, omit := "", relics: Array = []) -> BattleSimulation:
	var sim := BattleSimulation.new()
	sim.formation = flow.active_formation()
	sim.rules = flow.act.battle_rules
	var members := {}
	check(flow.is_player_layout_valid(layout,false,sim.formation.display_name),"Legal positions")
	for slot: int in layout: members[slot] = _recruit(layout[slot])
	var ids: Array[StringName] = []
	ids.assign(flow.relic_ids if relics.is_empty() else relics)
	check(sim.start(members,flow.current_encounter().create_party(),flow.battle_seed(),ids),"Same encounter")
	if omit:
		for u: BattleUnit in sim.units:
			if u.team_id==&"ally": u.team_gear.erase(omit)
	sim.run_to_end()
	return sim

func _medium_record(sim: BattleSimulation, encounter: EncounterDefinition) -> Dictionary:
	if flow.act_index + 1 != focus_act or flow.inspect_node(flow.current_node_id).row != focus_row:
		return super._medium_record(sim,encounter)
	seen += 1
	var layout := flow.player_layout.duplicate()
	var repeat := _replay(layout)
	var omitted: String = {"guard":"R06","care":"R03","pursuit":"R15"}[link_kit]
	var variant := _replay(layout,omitted)
	var matches := func(e): return e.type==&"team_link" and e.link==expected_link
	var links := sim.events.filter(matches)
	check(repeat.events.filter(matches)==links,"Repeatable link, actor, target and timing")
	check(repeat.result==sim.result and repeat.action_number==sim.action_number,"Same actors and random rolls")
	check(variant.events.filter(matches).is_empty(), "Removing that one conditional effect removes the trigger")
	check(variant.result in [&"ally",&"enemy",&"draw"], "Control battle resolved")
	if expected_link==&"rescue" and flow.battle_attempt==2:
		check(links.is_empty() and variant.result==sim.result and variant.action_number==sim.action_number,
			"Without a control to remove, the second attempt gets no rescue benefit")
		return super._medium_record(sim,encounter)
	check(not links.is_empty(), "Expected an active conditional link in this attempt")
	if links.is_empty(): return super._medium_record(sim,encounter)
	print("LINK_CASE ",seed_label," ",encounter.id," ",sim.result," ",sim.action_number," vs ",variant.result," ",variant.action_number,
		" ",links.map(func(e):return [e.action,e.link,e.source,e.target]))
	match expected_link:
		&"cover":
			if focus_row==4:
				check(links[0].action==2 and sim.action_number < variant.action_number, "Counter-breach changes cleanup timing")
			else:
				check(links[0].action==18 and links[0].target==&"enemy:8", "Badge reaches the actual boss escort")
				if not reserve_tested: _test_reserve(layout)
		&"rescue":
			check(links[0].action==15 and "解除" in links[0].detail, "Healing clears a real control effect")
			if flow.battle_attempt==1:
				check(sim.result==&"enemy" and sim.action_number>variant.action_number,"Rescue sustains the team through more actions")
			else:
				check(sim.result==&"ally" and variant.result==&"enemy","Only the rescue turns this retry into a win")
		&"pursuit":
			check(links[0].action==26 and links[0].target==&"enemy:5" and sim.result==&"ally" and variant.result==&"enemy",
				"Passing the earned breach changes the outcome against the healing boss")
	return super._medium_record(sim,encounter)

func _test_reserve(layout: Dictionary) -> void:
	for member in flow.shop.owned:
		if member in layout.values(): continue
		for slot in layout:
			var rotated := layout.duplicate()
			rotated[slot] = member
			if not flow.is_player_layout_valid(rotated,false,flow.active_formation().display_name): continue
			var swap := _replay(rotated)
			check(swap.result in [&"ally",&"enemy",&"draw"] and layout==flow.player_layout,"Legal substitute, unchanged purchased assets")
			reserve_tested = true
			return
