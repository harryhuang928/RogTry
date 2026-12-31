extends SceneTree
## Integration and interaction checks. Fixtures below deliberately isolate rewards from combat.
const SCENE := preload("res://scenes/run/adventure.tscn")
const ACT := preload("res://data/run/first_act.tres")
const PATTERNS := preload("res://scripts/skills/workshop_patterns.gd")
const ROSTER := RunFlowState.STARTER_ROSTER
const OUT := "res://.godot/workshop/"
var failures := 0
var checks := 0
var ui
var flow: RunFlowState

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		push_error(message)
		failures += 1

func settle() -> void:
	for i in 5: await process_frame

func capture(key: String) -> void:
	await settle()
	if "--visual" not in OS.get_cmdline_user_args(): return
	await create_timer(0.42).timeout
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(OUT+key+".png")==OK,"capture "+key)

func press(key: String) -> void:
	await settle()
	var b := ui.find_child(key,true,false) as Button
	check(b != null and b.is_visible_in_tree() and not b.disabled,"usable "+key)
	if b == null: return
	for down in [true,false]:
		var ev := InputEventMouseButton.new()
		ev.position = b.get_global_rect().get_center()
		ev.global_position = ev.position
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.double_click = down and key == "PartsBox"
		ev.pressed = down
		root.push_input(ev,true)
		await process_frame

func action(key: String, args: Array) -> bool:
	return flow.workshop_action(key,args,flow.run_id,flow.visit_id,flow.shop.revision,flow.shop.equipment.revision)

func run() -> void:
	create_timer(100).timeout.connect(func(): push_error("Workshop timeout"); quit(1))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	root.size = Vector2i(1280,720)
	ui = SCENE.instantiate()
	root.add_child(ui)
	ui.start_new_run("workshop-30")
	flow = ui.flow
	await press("Choose_war_banner")
	check(flow.phase==&"shopping" and flow.shop.equipment_offers.is_empty(),"no equipment sales")
	check(not flow.buy_equipment(0,flow.shop.revision,flow.run_id),"direct purchase rejected")
	check(flow.buy_character(0,flow.shop.revision,flow.run_id),"purchase")
	var index: int = flow.shop.owned.keys()[0]
	var bag := flow.shop.equipment
	ui.shop_view.sync()
	await capture("market")
	await press("PartsBox")
	await press("Pick_C02")
	await capture("supply")
	await press("WorkshopConfirm")
	check(bag.instances.size()==1 and flow.workshop.supplies==0,"claim once")
	check(not action("claim",["C02"]),"exhausted supply")
	flow.workshop.grant_mark(flow)
	flow._pause_for_imprint()
	ui._sync()
	check(flow.phase == &"imprinting" and flow.workshop.supplies==0,"One mandatory reward")
	var offered := flow.workshop.pending_mark
	var target: Array = flow.workshop.pending_targets.front()
	await press("Imprint_%d_%s"%target)
	await capture("forge")
	await press("ConfirmImprint")
	check(flow.phase == &"shopping" and flow.shop.owned[index].imprints[target[1]] == offered,"Commit the offered mark")
	# Isolate the second station voucher. Real drops are covered by opening_rewards.
	flow.workshop.supplies += 1
	ui.shop_view.sync()
	await press("PartsBox")
	await press("Pick_C02")
	await press("WorkshopConfirm")
	await press("Open_combine")
	await press("Pick_E02")
	await capture("combine")
	if "--visual" in OS.get_cmdline_user_args():
		root.size = Vector2i(1920,1080)
		await capture("combine-1920")
		root.size = Vector2i(1280,720)
		await settle()
	check(bag.instances.size()==2,"preview only")
	await press("WorkshopConfirm")
	check(bag.instances.size()==1 and bag.instances.has(3) and bag.instances[3].definition=="E02","two parts one staff")
	check(ui.find_child("Tab_forge",true,false)==null,"No forge tab in shop")
	check(flow.shop.owned==flow.player_promotions,"battle snapshot")
	await press("WorkshopBack")
	var count := ui.shop_view._team.find_child("ImprintCount",true,false) as Label
	check(count != null and count.text=="印 1","Show committed imprint count on the bench")
	check(flow.move_equipment(3,index,0,bag.revision,flow.run_id),"equip synthesized staff")
	ui.shop_view.leave_shop()
	ui.get_node("%OverviewButton").button_pressed = true
	await capture("map")
	var first: StringName = flow.get_available_nodes()[0]
	ui.select_node(first)
	ui.confirm_enter()
	await settle()
	var recruit: RunUnit = ui.battle_view.preview_recruit(index)
	check(recruit.imprints.get(target[1])==offered and recruit.item_bindings.size()==1,"formation snapshot")
	var info := preload("res://scripts/ui/skill_sheet.gd").full(recruit)
	check("锻印·"+offered in info and "成装·天穹杖" in info,"source names visible")
	var sim: BattleSimulation = ui.battle_view.simulation
	check(sim.units[0].bindings.any(func(b): return "锻印" in String(b.binding_id)),"real combat unit receives imprint")
	ui.start_new_run("event-cache")
	flow = ui.flow
	await press("Choose_war_banner")
	check(flow.buy_character(0,flow.shop.revision,flow.run_id),"cache fixture")
	ui.shop_view.leave_shop()
	check(flow._open_node(flow.map.get_node(&"r09_c3")),"open cache")
	ui._sync()
	var offers := flow.event_choices()
	check(offers.size()==6 and offers == flow.event_choices(),"two stable sets of three treasure choices")
	await capture("relic")
	var gold := flow.shop.gold
	await press("ChooseEvent_"+String(offers[0].id))
	check(flow.relic_ids.size()==2 and flow.shop.gold==gold+30 and flow.workshop.supplies==1,"cache rewards once without extra equipment")
	check(not flow.choose_event(offers[1].id,flow.run_id,flow.visit_id),"cannot double claim")
	ui.continue_room()
	check(flow.shop.gold==gold+30 and flow.phase==&"choosing","no duplicate payout on exit")
	var hunt_event := ACT.events[0].duplicate() as NeutralEventDefinition
	for e in ACT.events:
		if e.choice_kind==&"crossroad_supplies": hunt_event = e.duplicate()
	# Isolate a single encounter without modifying the shared act definition.
	flow.act = ACT.duplicate()
	flow.act.events = [hunt_event]
	flow.unknown_odds = {&"monster":0.0,&"treasure":0.0,&"shop":0.0}
	check(flow._open_node(flow.map.get_node(&"r03_c3")),"open contract event")
	ui.selected_id = flow.current_node_id
	ui._sync()
	await capture("contract")
	await press("ChooseEvent_hunt")
	check(flow.workshop.bounty,"quest chosen via UI")
	ui.continue_room()
	await capture("bounty-map")
	check(await systems(),"systems checks completed")
	ui.queue_free()
	await settle()
	print("WORKSHOP_TESTS: %d checks, %d failures" % [checks,failures])
	quit(int(failures>0))

func systems() -> bool:
	var acts: Array[ActDefinition] = [ACT,preload("res://scripts/run/second_act_content.gd").create_act(),preload("res://scripts/run/third_act_content.gd").create_act()]
	for act in acts:
		for i in 20:
			var map := ActMapGenerator.generate(act,"fork-%d" % i)
			check(map.is_valid() and map.get_node(map.entry_id).children.size()==3,"three routes + connectivity "+str(map.errors))
			check(map.nodes.values().all(func(n): return n.row==0 or n.children.size()<=2),"binary decisions")
			check(map.fixed_counts[&"treasure"]==1 and map.actual_counts[&"elite"]>=3,"single cache and reachable challenges")
		await process_frame
	var bag := EquipmentInventory.new()
	for i in PATTERNS.PARTS.size():
		for j in range(i,PATTERNS.PARTS.size()):
			var a: String = PATTERNS.PARTS[i]
			var b: String = PATTERNS.PARTS[j]
			var result := EquipmentInventory.recipe(a,b)
			var x := bag.acquire(a)
			var y := bag.acquire(b)
			var rev := bag.revision
			check(bag.combine(x,x,rev)<0 and bag.revision==rev,"duplicate uid")
			check(bag.move(x,1,0,{1:{}},rev),"wear part")
			check(bag.combine(x,y,bag.revision)<0,"cannot consume worn part")
			check(bag.move(x,-1,-1,{1:{}},bag.revision),"return part")
			check(bag.combine(x,y,rev)<0,"reject stale transaction")
			var uid := bag.combine(y,x,bag.revision)
			check(bag.instances[uid].definition==result and not bag.instances.has(x) and not bag.instances.has(y),"symmetric recipe")
			check(PATTERNS.item(result,uid,result).validation_errors().is_empty(),"valid effect")
	for mark: String in PATTERNS.MARKS:
		for key in ["basic","ultimate"]:
			check(PATTERNS.imprint(key,mark).validation_errors().is_empty(),"valid mark")
	check(flow.reopen_shop(flow.run_id,flow.visit_id),"reopen")
	var member: int = flow.shop.owned.keys()[0]
	check(not action("forge",[member,"ultimate","续战"]),"No forging on demand")
	for count in 3:
		flow.workshop.grant_mark(flow)
		flow._pause_for_imprint()
		check(flow.workshop.replacing==(count==2),"Replacement only if no empty eligible slot remains")
		var pick: Array = flow.workshop.pending_targets.front().duplicate()
		pick.append(flow.workshop.pending_mark)
		check(action("forge",pick) and not action("forge",pick),"Engrave exactly once")
		check(flow.shop.owned[member].imprints.size()==mini(count+1,2),"No lost or extra slot")
	check(flow.workshop.mark_error({1:{"imprints":{"basic":"守望"}},2:{"imprints":{"ultimate":"守望"}},3:{}},3,"basic","守望")!="","two of each per party")
	var old := flow.run_id
	check(flow.restart_run("other") and flow.workshop.stamps==0 and flow.workshop.supplies==1,"fresh campaign")
	check(not flow.workshop_action("claim",["C01"],old,flow.visit_id,flow.shop.revision,flow.shop.equipment.revision),"reject prior run")
	return true
