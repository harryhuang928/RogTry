extends SceneTree
## Real UI input, with inventory and mark fixtures to isolate the interactions.
## Add -- --visual to render 1280x720 and 1920x1080 in a native viewport.
const Scene := preload("res://scenes/run/adventure.tscn")
const Recipes := preload("res://scripts/ui/recipe_guide.gd")
const OUT := "res://.godot/recipe-ui/"
var visual := "--visual" in OS.get_cmdline_user_args()
var errors := 0
var checks := 0
var host: Control
var changes := 0
var focus_losses := 0

func _initialize() -> void:
	_run.call_deferred()

func _settle() -> void:
	for i in 6: await process_frame

func _check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		push_error(detail)

func _capture(key: String) -> void:
	await _settle()
	if not visual: return
	await create_timer(0.25).timeout
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	_check(frame.get_size() == root.size,"Native pixels %s" % key)
	_check(frame.save_png(OUT+key+"-"+str(root.size.x)+".png") == OK,"Write "+key)

func _mouse(pos: Vector2, pressed: bool, button: MouseButton, double_tap := false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.button_mask = (MOUSE_BUTTON_MASK_LEFT if button == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT) if pressed else 0
	event.pressed = pressed
	event.double_click = double_tap and pressed
	event.position = pos
	event.global_position = pos
	root.push_input(event,true)

func _press(key: String, button := MOUSE_BUTTON_LEFT, hold := false) -> void:
	await _settle()
	var b := host.find_child(key,true,false) as Button
	_check(b != null and b.is_visible_in_tree() and not b.disabled,"Interactive "+key)
	if not is_instance_valid(b): return
	await _press_node(b,button,hold)

func _press_node(b: Button, button: MouseButton, hold := false) -> void:
	var rect := b.get_global_rect()
	_check(root.get_visible_rect().encloses(rect),"Bounds %s at %s" % [b.name,rect])
	var move := InputEventMouseMotion.new()
	move.position = rect.get_center()
	move.global_position = move.position
	root.push_input(move,true)
	await process_frame
	# Native windows can receive incidental motion during a frame or after a resize.
	# Aim the synthetic pointer at the final layout before sending the press.
	move.position = b.get_global_rect().get_center()
	move.global_position = move.position
	root.push_input(move,true)
	_mouse(move.position,true,button,b.name=="PartsBox")
	if hold: await create_timer(Recipes.HOLD_TIME + 0.15).timeout
	else: await process_frame
	_mouse(move.position,false,button)
	await _settle()

func _hint(parts: Array, image := "") -> void:
	var text := host.find_child("ImprintHint",true,false) as Label
	_check(text.get_line_count()==1 and root.get_visible_rect().encloses(text.get_global_rect()),"Single visible line " + text.text)
	_check(root.get_visible_rect().encloses(host.get_global_rect()),"Panel remains inside the viewport")
	for part: String in parts: _check(part in text.text,part + " in " + text.text)
	if image: await _capture(image)

func _forge_hints(flow: RunFlowState, item: int) -> void:
	var roster := flow.shop.owned.keys()
	var receiver: int = roster[0]
	var sender: int = roster[1]
	var other: int = roster[2]
	var layout := flow.player_layout.duplicate()
	var pattern := flow.player_pattern
	flow.player_pattern = "十字阵"
	flow.player_layout = {2:sender,5:receiver,8:other}
	_check(flow.is_player_layout_valid(flow.player_layout),"Legal front, centre and rear")
	var bag := flow.shop.equipment
	_check(flow.move_equipment(item,receiver,0,bag.revision,flow.run_id),"Equip +25 morale")
	flow.workshop.stamps = 6
	await _press("Owner%d" % other)
	await _press("Pick_传令")
	await _hint(["没有可用的正后格"])
	await _press("Owner%d" % sender)
	flow.player_layout.erase(5)
	await _press("Pick_传令")
	await _hint(["正后 5 号位无人","隔一格无效"],"forge-gap")
	await _press("Owner%d" % receiver)
	await _press("Pick_传令")
	await _hint(["备战席"])
	flow.player_layout[5] = receiver
	await _press("Owner%d" % sender)
	await _press("Pick_传令")
	await _hint(["正后 5 号位","75 → 100 / 100","补 25","含遗物"],"forge-command")
	var bonus := bag.acquire("B01")
	_check(flow.move_equipment(bonus,receiver,1,bag.revision,flow.run_id),"Equip another +25 morale")
	await _press("Owner%d" % sender)
	await _press("Pick_传令")
	await _hint(["100 → 100 / 100","已满","仍可再动"])
	_check(flow.move_equipment(bonus,-1,-1,bag.revision,flow.run_id),"Unequip the extra +25")
	await _press("Owner%d" % sender)
	await _press("Pick_传令")
	await _press("WorkshopConfirm")
	await _press("Owner%d" % receiver)
	await _press("Pick_蓄势")
	await _hint(["75 → 150","差 75","正前 2 号位","仍差 25"],"forge-charge")
	flow.player_layout.erase(2)
	await _press("Pick_蓄势")
	await _hint(["备战席","上阵至正前格"])
	flow.player_layout[2] = sender
	_check(flow.shop.owned[receiver].imprints == {"basic":"守望"},"A preview never changes existing marks")
	await _press("Pick_合击")
	await _hint(["分刻裂甲和蚀魔"])
	await _press("Owner%d" % sender)
	await _press("Pick_裂甲")
	await _press("WorkshopConfirm")
	await _press("Owner%d" % receiver)
	await _press("Pick_合击")
	await _hint(["已刻裂甲","另一名队友刻蚀魔"])
	# A single source of both debuffs never gives the two-ally bonus.
	flow.shop.owned[receiver].imprints = {"basic":"裂甲","ultimate":"蚀魔"}
	flow.shop.owned[sender].imprints.erase("basic")
	await _press("Owner%d" % other)
	await _press("Pick_合击")
	await _hint(["兼有裂甲与蚀魔","另一名队友"])
	flow.shop.owned[receiver].imprints = {"basic":"守望"}
	flow.shop.owned[sender].imprints.basic = "裂甲"
	await _press("Owner%d" % other)
	await _press("Pick_蚀魔")
	await _press("WorkshopConfirm")
	await _press("Owner%d" % receiver)
	await _press("Pick_合击")
	await _hint(["2 号位","裂甲","8 号位","蚀魔","两人先命中同一目标"],"forge-combo")
	flow.player_layout.erase(8)
	await _press("Pick_合击")
	await _hint(["备战席","先让两人上阵"])
	await _press("Pick_蓄势")
	await _press("WorkshopConfirm")
	await _press("Owner%d" % sender)
	await _press("Skill_ultimate")
	await _hint(["75 → 125 / 150","补 50"])
	var shield := bag.acquire("R13")
	_check(flow.move_equipment(shield,receiver,0,bag.revision,flow.run_id),"Try R13")
	await _press("Owner%d" % receiver)
	await _press("Skill_ultimate")
	await _hint(["75 → 150","差 75","仍差 25"])
	_check(flow.move_equipment(bonus,receiver,0,bag.revision,flow.run_id),"Try B01")
	await _press("Owner%d" % receiver)
	await _press("Skill_ultimate")
	var estimate := ["入场 75，差 75","传令 +50","若首次执行队友授予的再动","判定大招前掠影战靴 +25 → 150 / 150","含遗物，未计其他战中效果"]
	await _hint(estimate + ["正前 2 号位"],"scope-charge")
	flow.player_layout.erase(2)
	await _press("Skill_ultimate")
	await _hint(estimate + ["备战席"])
	flow.player_layout[2] = sender
	await _press("Owner%d" % sender)
	await _press("Skill_ultimate")
	await _hint(estimate + ["正后 5 号位"],"scope-command")
	_check(flow.move_equipment(bonus,-1,-1,bag.revision,flow.run_id),"Return B01 for inspection")
	flow.player_layout = layout
	flow.player_pattern = pattern

func _long_cards(ui, bag: EquipmentInventory) -> void:
	ui.shop_view.sync()
	await _settle()
	for id: String in ["B01","R08","R13"]:
		var target: Button
		for button in ui.shop_view.gear.targets:
			if not is_instance_valid(button) or not button.is_visible_in_tree(): continue
			var item: Dictionary = bag.instances.get(button.get_meta("gear_uid"),{})
			if item.get("definition","") == id:
				target = button
				break
		_check(target != null,"Actual tray slot for " + id)
		if target == null: continue
		await _press_node(target,MOUSE_BUTTON_LEFT,true)
		var modal = ui.shop_view.gear._guide
		_check(is_instance_valid(modal),"Finished item opens a book " + id)
		if not is_instance_valid(modal): continue
		var book = modal.find_child("RecipeBook",true,false)
		var effect := modal.find_child("RecipeEffect",true,false) as Label
		_check(book.pinned and book.chosen == id and effect.text == bag.catalog[id].description,"Show the exact recipe and effect " + id)
		_check(root.get_visible_rect().encloses(effect.get_global_rect()),"Book inside screen " + id)
		await _capture("card-"+id)
		modal.close()
		await _settle()

func _text_check(key: String, expected: String) -> void:
	var label := host.find_child(key,true,false) as Label
	_check(label != null and expected in label.text,"Expect "+expected+" on "+key)
	if label:
		_check(label.get_visible_line_count() >= label.get_line_count() and root.get_visible_rect().encloses(label.get_global_rect()),"Visible "+key)

func _worn_pairs(ui, flow: RunFlowState, belt: int, shield: int, glove: int) -> void:
	var bag := flow.shop.equipment
	var roster := flow.shop.owned.keys()
	var first := Recipes.owner_name(roster[0])
	var second := Recipes.owner_name(roster[1])
	var third := Recipes.owner_name(roster[2])
	var belt2 := bag.acquire("C03")
	_check(flow.move_equipment(belt2,roster[1],0,bag.revision,flow.run_id),"Second equipped belt")
	_check(flow.move_equipment(shield,roster[2],0,bag.revision,flow.run_id),"An equipped shield")
	var before := bag.snapshot()
	_check(not flow.workshop_action("combine",[belt,glove],flow.run_id,flow.visit_id,flow.shop.revision,bag.revision),"Reject an equipped component")
	flow.workshop.supplies = 1
	ui.shop_view.sync()
	host = ui
	await _press("PartsBox")
	host = ui.shop_view.gear._guide
	await _press("Pick_C07")
	_text_check("Held_C03",first+"、"+second+"已穿")
	_text_check("ClaimAdvice_R12","把猎手手套拖给"+first)
	_text_check("ClaimAdvice_E05","已有两件")
	await _capture("worn-claim")
	await _press("Pick_C03")
	_text_check("ClaimAdvice_R12","把猎手手套拖给"+first)
	_text_check("ClaimAdvice_R03","分别卸下两件")
	await _press("Pick_C01")
	_text_check("ClaimAdvice_R15","领后拖给"+first)
	await _press("WorkshopBack")
	_check(flow.workshop.supplies == 1 and bag.instances == before,"Closing the choice leaves the box intact")
	host = ui
	await _press("Open_combine")
	host = ui.shop_view.workshop_page
	await _press("Pick_R03")
	_text_check("MaterialStatus","2 件已穿")
	_text_check("Source0",first+"已穿")
	_text_check("Source1",second+"已穿")
	_text_check("RecipeAdvice","分别拖回")
	_check(host.confirm.disabled,"Two equipped belts cannot be spent")
	await _capture("worn-diagonal")
	await _press("Pick_R06")
	_text_check("Source0",first+"已穿")
	_text_check("Source1",third+"已穿")
	_check(host.confirm.disabled,"Two different equipped parts cannot be spent")
	await _capture("worn-dual")
	await _press("Pick_R12")
	_text_check("MaterialName0",first+"、"+second+"已穿")
	_text_check("RecipeAdvice","拖给"+first)
	_check(bag.instances==before,"Inspection never removes worn materials")
	_check(flow.move_equipment(belt,-1,-1,bag.revision,flow.run_id),"Return one belt")
	await _press("Tab_combine")
	await _press("Pick_R03")
	_text_check("Source0","备战栏")
	_text_check("Source1",second+"已穿")
	_text_check("RecipeAdvice","把厚皮腰带拖给"+second)
	_check(host.confirm.disabled,"One loose and one equipped copy should direct a drag")
	await _press("Pick_R12")
	_check(not host.confirm.disabled,"Prefer the loose pair if another copy is worn")
	_check(Recipes.pair(bag,"C03","C07",glove)==[belt,glove],"Match loose copies only")
	await _press("WorkshopBack")
	_check(flow.move_equipment(shield,-1,-1,bag.revision,flow.run_id),"Return shield")
	ui.shop_view.sync()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	root.focus_exited.connect(func(): focus_losses += 1)
	create_timer(145).timeout.connect(func(): push_error("Recipe UI timeout"); quit(1))
	for dims in [Vector2i(1280,720),Vector2i(1920,1080)]:
		root.size = dims
		await _settle()
		await _check_view()
	print("RECIPE_UI ",checks," checks, ",errors," failures")
	quit(int(errors > 0))

func _check_view() -> void:
	var ui = Scene.instantiate()
	root.add_child(ui)
	host = ui
	ui.start_new_run("workshop-30")
	await _press("Choose_counter_bastion")
	var flow: RunFlowState = ui.flow
	var bag := flow.shop.equipment
	for i in 3:
		var q := flow.shop.quote(i)
		if q.is_empty() or q.price > flow.shop.gold: continue
		_check(flow.buy_character(i,flow.shop.revision,flow.run_id,&"A" if q.needs_route else &""),"Roster")
	var first: int = flow.shop.owned.keys()[0]
	ui.shop_view.sync()
	await _press("PartsBox")
	var page: Control = ui.shop_view.workshop_page
	host = ui.shop_view.gear._guide
	await _press("Pick_C07")
	await _capture("supply")
	await _press("WorkshopConfirm")
	_check(bag.loose_parts().size() == 1 and flow.workshop.supplies == 0,"One material")
	var first_glove: int = bag.loose_parts()[0]
	var uid := bag.acquire("C07")
	var other := bag.acquire("C02")
	var belt := bag.acquire("C03")
	var shield := bag.acquire("C14")
	var spare := bag.acquire("C07")
	host = ui
	await _press("Open_combine")
	host = page
	var book = page.find_child("RecipeBook",true,false)
	_check(book._cells.size() == 21 and book.find_child("RecipeMatrix",true,false).get_child_count()==49,"6 by 6 plus axes")
	await _press("Pick_E05",MOUSE_BUTTON_RIGHT)
	_check(book.pinned and book.chosen == "E05","Right-click pin")
	await _capture("matrix")
	await _press("Pick_R12",MOUSE_BUTTON_LEFT,true)
	_check(book.pinned and book.chosen == "R12","Hold pin at %d (pinned=%s, selected=%s)" % [root.size.x,book.pinned,book.chosen])
	_check(bag.instances.size() == 6,"Inspection never spends")
	await _press("Col_C07",MOUSE_BUTTON_LEFT,true)
	_check(book.part=="C07" and book._cells.size()==6,"Axis hold shows all six glove recipes")
	await _capture("filtered")
	await _press("AllRecipes")
	await _press("Col_C12",MOUSE_BUTTON_RIGHT)
	_check(book.part=="C12" and book._cells.size()==6,"Right click shows all six boot recipes")
	await _press("AllRecipes")
	for id: String in ["B01","R08","R13"]:
		await _press("Pick_" + id)
		var effect := book.find_child("RecipeEffect",true,false) as Label
		_check(effect.text == bag.catalog[id].description and effect.get_visible_line_count()>=effect.get_line_count(),"Complete effect " + id)
		_check(root.get_visible_rect().encloses(page.get_global_rect()) and root.get_visible_rect().encloses(effect.get_global_rect()),"Full diagram " + id)
		await _capture("book-"+id)
	await _press("Pick_E02")
	_check(page.confirm.disabled,"One copy cannot fill diagonal")
	await _press("Pick_R08")
	await _press("WorkshopConfirm")
	_check(not bag.instances.has(other) and not bag.instances.has(first_glove) and bag.instances.size()==5,"Consume a pair")
	flow.workshop.stamps = 3
	await _press("Tab_forge")
	await _press("Pick_蓄势")
	_check(page.skill == "ultimate" or page.confirm.disabled,"Ultimate-only mark")
	await _capture("forge")
	await _press("Skill_basic")
	await _press("Pick_守望")
	await _press("WorkshopConfirm")
	_check(flow.shop.owned[first].get("imprints",{}).get("basic")=="守望" and page.skill=="ultimate","Forge and advance")
	await _forge_hints(flow,bag.instances.keys().back())
	await _press("WorkshopBack")
	await _long_cards(ui,bag)
	_check(flow.move_equipment(belt,first,0,bag.revision,flow.run_id),"Equip the only belt")
	ui.shop_view.sync()
	await _settle()
	var wearer := Recipes.owner_name(first)
	var source: Button
	for button in ui.shop_view.gear.targets:
		if is_instance_valid(button) and button.get_meta("gear_uid") == spare:
			source = button
			break
	_check(source != null,"Tray material")
	if source != null:
		await _press_node(source,MOUSE_BUTTON_LEFT,true)
		host = ui.shop_view.gear._guide
		_check(is_instance_valid(host) and ui.shop_view.gear.selected == -1,"Long press on tray only inspects")
		_check(not source.get_meta("gear_held",false),"Release disarms the hold latch")
		_check(host.find_child("RecipeBook",true,false).part=="C07","Held glove opens its filtered recipe book")
		_text_check("Availability_R12","拖给"+wearer)
		await _capture("tray-info")
		await _press("WorkshopBack")
		await _press_node(source,MOUSE_BUTTON_LEFT)
		_check(ui.shop_view.gear.selected == spare,"The next click selects the same slot")
		ui.shop_view.gear.cancel_selection()
		await _press_node(source,MOUSE_BUTTON_RIGHT)
		host = ui.shop_view.gear._guide
		_check(is_instance_valid(host),"Right click opens the ingredient's book")
		if is_instance_valid(host):
			_check(host.find_child("RecipeBook",true,false).source_uid == spare,"Popup carries the clicked UID")
			await _press("Pick_R12")
			_text_check("Availability_R12","拖给"+wearer)
			_text_check("Source0",wearer+"已穿")
			_text_check("MaterialStatus","1 件已穿")
			_text_check("RecipeAdvice","把猎手手套拖给"+wearer)
			_check(host.find_child("Craft_R12",true,false)==null and host.find_child("WorkshopConfirm",true,false).disabled,"Worn gear is never quick-crafted")
			await _capture("worn-filter")
			await _press("AllRecipes")
			await _press("Pick_R03")
			_text_check("MaterialStatus","还缺 1 件")
			_text_check("Source0",wearer+"已穿")
			_text_check("Source1","缺少")
			await _press("WorkshopBack")
	await _worn_pairs(ui,flow,belt,shield,spare)
	ui.shop_view.leave_shop()
	ui.select_node(flow.get_available_nodes()[0])
	ui.confirm_enter()
	await _settle()
	_check(flow.phase == &"preparing_battle","Preparation")
	var editor = ui.battle_view.formation_ui
	editor.open_editor()
	await _settle()
	host = ui.battle_view
	await _press("PartsBox")
	host = editor.gear._guide
	_check(is_instance_valid(host) and flow.workshop.supplies==1,"Deferred box opens on the preparation bench")
	var total := bag.instances.size()
	await _press("Pick_C12",MOUSE_BUTTON_RIGHT)
	var preview = host.find_child("RecipePopup",true,false)
	_check(is_instance_valid(preview) and preview.find_child("RecipeBook",true,false).part=="C12","A reward icon previews boot recipes")
	if is_instance_valid(preview):
		_check(preview.find_child("WorkshopConfirm",true,false)==null,"A read-only recipe cannot spend ingredients")
		preview.close()
		await _settle()
	_check(flow.workshop.supplies==1 and total==bag.instances.size(),"Inspection neither claims nor consumes")
	await _press("Pick_C12")
	await _press("WorkshopConfirm")
	_check(flow.workshop.supplies==0 and bag.instances.size()==total+1,"Claim one boot from the bench")
	_check(ui.battle_view._room_context.equipment_snapshot==bag.snapshot(),"Preparation received the equipment change")
	editor.finish_editing()
	await _settle()
	var now := changes
	host = Recipes.open(ui.battle_view,flow,spare,func(): changes += 1)
	await _capture("popup")
	await _press("Craft_R13")
	_check(changes == now+1 and not bag.instances.has(spare) and bag.instances.has(uid),"Preferred instance, even with duplicates")
	await _press("WorkshopBack")
	_check(not is_instance_valid(host),"Dismiss popup")
	host = Recipes.open(ui.battle_view,flow,uid)
	await _settle()
	bag.acquire("C02")
	now = bag.instances.size()
	await _press("Craft_R12")
	_check(bag.instances.size()==now and bag.instances.has(uid),"Reject stale quote")
	await _press("WorkshopBack")
	ui.queue_free()
	await _settle()
