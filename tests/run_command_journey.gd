extends "res://tests/run_opening_interaction_tests.gd"
## Play the first four rooms of supply-4. No equipment, marks, roster entries,
## victory flags, positions or shop offers are injected.
var game
var store: RecruitmentShopView

func press(button_name: String) -> void:
	await settle()
	var b := game.find_child(button_name,true,false) as Button
	var usable := b != null and b.is_visible_in_tree() and not b.disabled
	check(usable,"Button available "+button_name)
	if usable: await click(b)

func _enter(id: StringName) -> void:
	check(id in game.flow.get_available_nodes(),"Accessible "+String(id))
	game._activate_map_node(id)
	await settle()

func _complete() -> void:
	var field = game.battle_view
	if game.flow.current_node_id == &"r01_c1":
		await click(field._start_button)
		await click(field.stage.skip_button)
	else:
		var point := center(field._start_button)
		await pointer(point,false,false)
		for pressed in [true,false]:
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_RIGHT
			event.position = point
			event.global_position = point
			event.pressed = pressed
			root.push_input(event,true)
			await process_frame
	for i in 400:
		if field.mode == &"result": break
		await process_frame
	check(field.mode == &"result" and field.simulation.result == &"ally","Real opening victory")
	check(field.stage.counts.ally + field.stage.counts.enemy == field.simulation.action_number and field.stage.history.size() > 1,"Skipped battle keeps turn history")
	await settle()
	await click(field.stage.exit_button)
	check(game.flow.phase == &"shopping","Post-battle market")

func run() -> void:
	create_timer(75.0).timeout.connect(func(): push_error("Command journey timeout"); quit(1))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(REPORT))
	root.size = Vector2i(1280,720)
	root.content_scale_size = root.size
	game = SCENE.instantiate()
	root.add_child(game)
	if "--rogtry-seed=supply-4" not in OS.get_cmdline_user_args(): game.start_new_run("supply-4")
	check(game.flow.root_seed == "supply-4","Seed reproducible")
	store = game.shop_view
	await press("Choose_counter_bastion")
	await shot("01-opening")
	for i in [0,3,2]: await press("Buy%d" % i)
	check(game.flow.player_layout == {2:9,4:15,5:2},"Recruit visible cards in order")
	for node in [&"r01_c1",&"r02_c2"]:
		await click(store._leave)
		await _enter(node)
		await _complete()
	check(game.flow.shop.gold == 60 and game.flow.workshop.supplies == 2,"Earn 55 gold and a second choice")
	await shot("02-supplies")
	await click(store._leave)
	await _enter(&"r03_c3")
	await shot("03-event")
	await press("ChooseEvent_stamp")
	await press("ContinueEvent")
	check(game.flow.phase == &"choosing" and game.flow.workshop.stamps == 2,"Second mark")
	await click(game.map_ui.shop_button)
	await press("Open_claim")
	for i in 2:
		await press("Pick_C07")
		await press("WorkshopConfirm")
	await press("WorkshopBack")
	var bag: EquipmentInventory = game.flow.shop.equipment
	var items := bag.loose_parts()
	check(items.size()==4,"Four ingredients")
	if items.size()!=4:
		quit(1)
		return
	var gear = store.gear
	for i in 4:
		var portrait := _portrait(store,9 if i<2 else 2)
		var result := "" if i%2==0 else "安魂坠" if i==1 else "幻影王冠"
		await _drag_item(gear,_find(gear,items[i]),portrait,"04-item"+str(i),result)
	check(bag.morale_bonus(9)==50 and bag.morale_bonus(2)==50,"Both openers ready")
	await press("Open_forge")
	for pair in [[9,"传令"],[2,"蓄势"]]:
		await press("Owner%d" % pair[0])
		await press("Skill_ultimate")
		await press("Pick_"+pair[1])
		await shot("05-"+str(pair[0]))
		await press("WorkshopConfirm")
	check(game.flow.workshop.stamps == 0,"Both marks consumed")
	await press("WorkshopBack")
	await click(store._leave)
	await _enter(&"r04_c2")
	var b = game.battle_view
	var formation = b.formation_ui
	if not formation.showing_forecast: await click(formation.forecast_button)
	var preview: Dictionary = b.first_round()
	var projected: Array = preview.actions
	check(projected.size() >= 2 and projected[0].actor == &"ally:2" and projected[1].actor == &"ally:5","Pair leads")
	check(projected[1].get("morale_spent",0)==150 and projected[1].extra_kind==&"imprint","Charged spell predicted")
	check("余 2018" in preview.text and "击倒" in preview.text,"Opening plan shows surviving HP and follow-up kill")
	await pointer(Vector2(630,620),false,false)
	await shot("06-command-plan")
	await click(b._start_button)
	var stage = b.stage
	var observed := 0
	for frame in 1800:
		await process_frame
		if stage.actor == &"" or stage.time < stage.impact+0.18: continue
		if b.simulation.action_number == observed+1:
			observed += 1
			stage.paused = true
			if observed==1: check(stage._handoffs.size()==1 and stage._handoffs[0].morale==50,"Direct 50 morale link")
			if observed==2: check(stage._chain==2 and "传令出手" in stage.title,"Two consecutive actions labelled")
			await shot("07-action"+str(observed))
			stage.paused = false
			if observed >= 2: break
	check(observed==2,"Watched two real turns")
	await click(stage.skip_button)
	for i in 400:
		if b.mode == &"result": break
		await process_frame
	check(b.simulation.result==&"ally","Fourth station win")
	var actions: Array = b.simulation.events.filter(func(e): return e.type in [&"attack",&"skill",&"action_skipped"] and e.round==1)
	check(actions.size()==projected.size(),"All first round actions")
	check("余 2018" in str(stage.history),"Hit snapshot remains readable in battle history")
	for i in mini(actions.size(),projected.size()):
		for key in ["actor","source","ultimate","targets","extra_kind","actor_morale_before","morale_spent","root_action"]:
			check(actions[i].get(key)==projected[i].get(key),"Natural route matches prediction "+key)
	print("SUPPLY_4: ",game.flow.player_layout," gold=",game.flow.shop.gold," actions=",actions.size()," opener=",stage.history.slice(0,3))
	game.queue_free()
	await settle()
	print("COMMAND_JOURNEY: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)
