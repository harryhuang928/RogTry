extends "res://tests/run_command_journey.gd"
## Supply-71 earns both items and meets a real drum order on the sixth stop.
## The escort's entry protection must resolve before the first combat action.
const ESCORT := 16
const TEAM := {2:0,4:7,5:ESCORT,6:1,8:6}
const SEED_KEY := "supply-71"

func run() -> void:
	create_timer(90.0).timeout.connect(func(): push_error("Escort journey timeout"); quit(1))
	root.size = Vector2i(1280,720)
	root.content_scale_size = root.size
	game = SCENE.instantiate()
	root.add_child(game)
	if game.flow.root_seed != SEED_KEY: game.start_new_run(SEED_KEY)
	var flow: RunFlowState = game.flow
	check(flow.root_seed == SEED_KEY,"Start the escort route")
	store = game.shop_view
	await press("Choose_war_banner")
	for slot in [0,3,1]: await press("Buy%d" % slot)
	check(flow.player_layout == {2:ESCORT,4:1,5:6},"Buy escort, swordsman and musician")
	for node in [&"r01_c1",&"r02_c2"]:
		await click(store._leave)
		await _enter(node)
		await _complete()
	var bag := flow.shop.equipment
	var parts := bag.loose_parts()
	check(parts.map(func(uid): return bag.instances[uid].definition) == ["C14","C07"],"Earn shield and gloves")
	check(flow.shop.gold == 60 and flow.workshop.supplies == 2,"Two choices and 60 gold")
	await click(store._refresh)
	check(flow.shop.gold == 59 and flow.shop.refresh_count == 1,"Pay for one refresh")
	for slot in [1,3]: await press("Buy%d" % slot)
	check(flow.shop.owned.has(0) and flow.shop.owned.has(7) and flow.shop.gold == 29,"Buy guard and Amy")
	await press("Open_claim")
	for i in 2:
		await press("Pick_C03")
		await press("WorkshopConfirm")
	await press("WorkshopBack")
	parts = bag.loose_parts()
	check(parts.map(func(uid): return bag.instances[uid].definition) == ["C14","C07","C03","C03"],"Claim two belts")
	if parts.size() != 4:
		quit(1)
		return
	for pair in [[1,""],[2,"安魂坠"],[0,""],[3,"守护者徽章"]]:
		await _drag_item(store.gear,_find(store.gear,parts[pair[0]]),_portrait(store,ESCORT),"escort-item-"+str(pair[0]),pair[1])
	check(bag.instances[bag.at(ESCORT,0)].definition == "R12" and bag.instances[bag.at(ESCORT,1)].definition == "R06","Equip both items on one escort")
	await click(store._leave)
	await _enter(&"r03_c1")
	var field = game.battle_view
	await click(field.formation_ui.edit_button)
	var cells: Dictionary = field._cells[&"ally"]
	for slot: int in TEAM:
		var current: int = field.placements.find_key(TEAM[slot])
		if current != slot: await gesture(center(cells[current]),center(cells[slot]))
	await click(field.formation_ui.done_button)
	check(field.placements == TEAM,"Put the escort directly behind the guard")
	await _complete()
	await click(store._leave)
	await _enter(&"r04_c2")
	await _complete()
	await click(store._leave)
	await _enter(&"r05_c2")
	check(flow.current_event() != null and flow.current_event().id == &"crossroad_supplies","Reach the crossroads")
	await press("ChooseEvent_stamp")
	await press("ContinueEvent")
	check(flow.phase == &"choosing" and flow.workshop.stamps == 2 and flow.shop.gold == 60,"Keep both marks and all remaining gold")
	await _enter(&"r06_c1")
	check(flow.current_encounter().id == &"content_suppression_elite" and flow.current_encounter().order.get("kind") == "drum","Elite drum encounter")
	await _verify_entry(game.battle_view)
	game.queue_free()
	await settle()
	print("ESCORT_JOURNEY_TESTS: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)

func _verify_entry(field) -> void:
	check(field.placements == TEAM,"Keep the deployed squad")
	var panel = field.formation_ui
	if not panel.showing_forecast: await click(panel.forecast_button)
	var text: String = panel.effects.get_parsed_text()
	var entry := "替队友挡住控制，补 1 层攻击免疫"
	check(panel.effects.is_visible_in_tree() and text.count(entry) == 1,"Show the actual entry protection once")
	check("入场时已受制" in text,"Drum suppression is summarized before first action")
	var first_line := text.get_slice("\n",0)
	for label in ["入场","我5 护航员","我2 守卫","安魂坠",entry]:
		check(label in first_line,"Entry link precedes turn one: " + label)
	check("守护者徽章" in text and "破甲 20%" in text,"Preview the follow-up when the ward is spent")
	var preview: Array = field.first_round().actions
	check(field.simulation.action_number == 0 and preview[1].resolution.outcome == &"IMMUNE","The preview predicts the second action without advancing combat")
	var cells: Dictionary = field._cells[&"ally"]
	await click(panel.edit_button)
	await gesture(center(cells[5]),center(cells[8]))
	await click(panel.done_button)
	if not panel.showing_forecast: await click(panel.forecast_button)
	check(field.placements[8] == ESCORT and entry not in panel.effects.get_parsed_text(),"The escort cannot cover a guard two slots ahead")
	check(field.simulation.get_unit(&"ally",2).is_controlled,"The same drum now stuns the guard")
	await click(panel.edit_button)
	await gesture(center(cells[8]),center(cells[5]))
	await click(panel.done_button)
	if not panel.showing_forecast: await click(panel.forecast_button)
	check(field.placements == TEAM and panel.effects.get_parsed_text() == text,"Restoring the adjacent escort restores the exact forecast")
	await click(field._start_button)
	var stage = field.stage
	var sim: BattleSimulation = field.simulation
	var opening: String = stage.history[0]
	check("入场" in opening and "安魂坠" in opening and opening.count(entry) == 1,"The intro records the shield before combat")
	check(sim.events.any(func(e): return e.type == &"control_blocked" and e.action == 0 and e.target == &"ally:2" and e.status_id == &"stun"),"Block the opening stun")
	await click(stage.skip_button)
	for i in 400:
		if field.mode == &"result": break
		await process_frame
	check(field.mode == &"result" and sim.result == &"ally","Defeat the elite with earned resources")
	var links := sim.events.filter(func(e): return e.type == &"team_link" and e.source == &"ally:5")
	check(links.map(func(e): return [e.action,e.link,e.target]) == [[0,&"protect",&"ally:2"],[2,&"cover",&"enemy:2"]],"The same escort supplies protection and retaliation")
	check(sim.events.any(func(e): return e.type == &"immunity_consumed" and e.action == 2 and e.owner == &"ally:5" and e.protected == [&"ally:2"]),"Consume the escort's shield")
	check(sim.events.any(func(e): return e.type == &"attack" and e.action == 2 and e.targets == preview[1].targets and e.hp_lost == 0),"The projected hit is negated")
	check(sim.events.any(func(e): return e.type == &"keyword_effect" and e.action == 2 and e.target == &"ally:4" and e.applied and e.amount == 20 and "守护者徽章" in String(e.binding)),"The badge feeds Amy")
	check("\n".join(stage.history).count(entry) == 1 and "反施破甲 20%" in str(stage.history),"No replay of the intro during combat")
	print("SUPPLY_71: ",field.placements," rounds=",sim.round_number," actions=",sim.action_number," links=",links)
