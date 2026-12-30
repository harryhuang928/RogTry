extends "res://tests/run_recipe_interface.gd"
## Each press uses the normal Window input path. No desktop pointer, cursor
## configuration, direct GUI callbacks, or retries on failed input.
var _gear
var _guide
var _bag: EquipmentInventory
var _from := Vector2.ZERO
var _attempts := {}
var _misses := {}
var _glove: int
var _owner: int
var _stamp := 0
var _events := 0

func _run() -> void:
	var loops := 1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--loops="): loops = clampi(int(arg.get_slice("=",1)),1,10)
	root.focus_exited.connect(func(): focus_losses += 1)
	create_timer(35.0 + 55.0 * loops).timeout.connect(func(): push_error("Gear gesture timeout"); quit(1))
	for dims in [Vector2i(1280,720),Vector2i(1920,1080)]:
		root.size = dims
		await _settle()
		var ui = Scene.instantiate()
		root.add_child(ui)
		host = ui
		ui.start_new_run("workshop-30")
		await _press("Choose_counter_bastion")
		var flow: RunFlowState = ui.flow
		_check(flow.buy_character(0,flow.shop.revision,flow.run_id),"Initial purchase")
		_owner = flow.shop.owned.keys()[0]
		_bag = flow.shop.equipment
		_glove = _bag.acquire("C07")
		_bag.acquire("R13")
		_gear = ui.shop_view.gear
		_guide = get_first_node_in_group("field_guides")
		ui.shop_view.sync()
		await _settle()
		for trial in loops:
			_stamp = trial
			await _check_equipment(ui)
			await _check_book(ui)
		await _check_preparation(ui)
		ui.queue_free()
		await _settle()
	print("GEAR_TURNS ",_attempts," failed=",_misses," motion=",_events," focus_losses=",focus_losses)
	print("GEAR_GESTURES ",checks," checks, ",errors," failures")
	quit(int(errors>0))

func _expect(ok: bool, test: String) -> void:
	_attempts[test] = _attempts.get(test,0)+1
	if not ok: _misses[test] = _misses.get(test,0)+1
	_check(ok,"%s, %d px run %d, focus losses %d" % [test,root.size.x,_stamp,focus_losses])

func _slot(owner: int) -> Button:
	for b: Button in _gear.targets:
		if not is_instance_valid(b) or not b.is_visible_in_tree(): continue
		if owner == -1 and b.get_meta("gear_uid")==_glove: return b
		if owner >= 0 and b.get_meta("gear_owner")==owner and b.get_meta("gear_slot")==0: return b
	return null

func _motion(pos: Vector2, down := true) -> void:
	var ev := InputEventMouseMotion.new()
	ev.relative = pos - _from
	ev.position = pos
	ev.global_position = pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	_from = pos
	root.push_input(ev,true)
	_events += 1
	await process_frame

func _down(button: Button, edge := false) -> Vector2:
	var bounds := button.get_global_rect()
	var point := bounds.get_center()
	if edge: point.x = bounds.end.x - 1.5
	await _motion(point,false)
	_mouse(point,true,MOUSE_BUTTON_LEFT)
	await process_frame
	return point

func _up() -> void:
	_mouse(_from,false,MOUSE_BUTTON_LEFT)
	await _settle()

func _hold_edge(button: Button, distance := 4.0) -> void:
	var point := await _down(button,true)
	await _motion(point+Vector2(distance,1))
	await _motion(point+Vector2(distance,0))
	await _motion(point-Vector2(1,0))
	await create_timer(Recipes.HOLD_TIME + 0.08).timeout

func _showing(id: String) -> bool:
	if not is_instance_valid(_gear._guide): return false
	var book = _gear._guide.find_child("RecipeBook",true,false)
	return book != null and book.part == id

func _close_book() -> void:
	if is_instance_valid(_gear._guide): _gear._guide.close()
	await _settle()

func _check_equipment(ui) -> void:
	_gear.cancel_selection()
	_guide.dismiss()
	var before := _bag.snapshot()
	var source := _slot(-1)
	var target := _slot(_owner)
	_check(source != null and target != null,"Real inventory slots")
	if not source or not target: return
	await _hold_edge(source)
	_expect(_showing("C07"),"tray_edge_hold")
	await _up()
	await _close_book()
	_expect(_gear.selected == -1 and _bag.instances==before,"edge_release_no_click")
	_gear.cancel_selection()
	_guide.dismiss()
	await _down(source)
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc,true)
	await create_timer(Recipes.HOLD_TIME + 0.08).timeout
	await _up()
	_expect(not is_instance_valid(_gear._guide) and _gear.selected<0,"cancel_waiting_hold")
	_gear.cancel_selection()
	_guide.dismiss()
	var point := await _down(source)
	await _motion(point+Vector2(3,-1))
	await _motion(point+Vector2(-1,2))
	await create_timer(Recipes.HOLD_TIME + 0.08).timeout
	_expect(_showing("C07"),"centre_hold")
	var end := target.get_global_rect().get_center()
	await _motion(point+Vector2(20,0))
	await _motion(end)
	await _motion(end+Vector2.ONE)
	_expect(not root.gui_is_dragging() and _gear._dragging<0,"hold_blocks_drag")
	await _up()
	await _close_book()
	_expect(_bag.instances == before and _gear.selected<0,"hold_blocks_drop")
	if _bag.instances != before:
		_return_item(ui)
		await _settle()
		source = _slot(-1)
		target = _slot(_owner)
	_guide.dismiss()
	await _down(source)
	await _up()
	_expect(_gear.selected==_glove,"next_click_selects")
	await _down(target)
	await create_timer(Recipes.HOLD_TIME + 0.08).timeout
	await _up()
	_expect(_bag.instances==before,"hold_empty_no_equip")
	if _bag.instances!=before:
		_return_item(ui)
		await _settle()
		source = _slot(-1)
		target = _slot(_owner)
	_gear.cancel_selection()
	point = await _down(source)
	await _motion(point+Vector2(9,0))
	if root.gui_is_dragging(): root.gui_cancel_drag()
	await _up()
	_expect(_gear.selected<0 and _bag.instances==before,"threshold_no_click")
	_gear.cancel_selection()
	await _down(source)
	_from += Vector2(9,0)
	await _up()
	_expect(_gear.selected<0 and _bag.instances==before,"release_without_motion")
	_gear.cancel_selection()
	point = await _down(source)
	await _motion(point+Vector2(25,0))
	_expect(root.gui_is_dragging(),"ordinary_drag_starts")
	var gap := Vector2(source.get_global_rect().end.x+3,point.y)
	await _motion(gap)
	await _up()
	_expect(_gear.selected<0 and _bag.instances==before and not _gear._preview.visible,"gap_no_drop")
	point = await _down(source)
	var revision := _bag.revision
	await _motion(point+Vector2(24,1))
	await _motion(end)
	await _motion(end+Vector2.ONE)
	await _up()
	_expect(_bag.at(_owner,0)==_glove and _bag.revision==revision+1,"ordinary_drag_equips_once")
	if _bag.at(_owner,0)==_glove:
		var worn := _slot(_owner)
		await _hold_edge(worn)
		_expect(_showing("C07"),"worn_edge_hold")
		await _up()
		await _close_book()
		_expect(_bag.at(_owner,0)==_glove and _gear.selected<0,"worn_no_activation")
		await _down(worn)
		var right := InputEventMouseButton.new()
		right.button_index = MOUSE_BUTTON_RIGHT
		right.position = _from
		right.global_position = _from
		right.pressed = true
		right.button_mask = MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT
		root.push_input(right,true)
		right.pressed = false
		right.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(right,true)
		await _up()
		_expect(_bag.at(_owner,0)==_glove and _gear.selected<0,"both_buttons_no_operation")
	_return_item(ui)
	await _settle()

func _return_item(ui) -> void:
	_guide.dismiss()
	_gear.cancel_selection()
	if _bag.instances[_glove].owner>=0:
		_check(ui.flow.move_equipment(_glove,-1,-1,_bag.revision,ui.flow.run_id),"Return test material")
	ui.shop_view.sync()

func _check_book(ui) -> void:
	_gear.open_recipes()
	await _settle()
	var page = _gear._guide
	var book = page.find_child("RecipeBook",true,false)
	var result := book.find_child("Pick_R12",true,false) as Button
	await _hold_edge(result)
	_expect(book.pinned and book.chosen=="R12","recipe_edge_hold")
	await _up()
	var header := book.find_child("Col_C07",true,false) as Button
	await _hold_edge(header)
	_expect(book.part=="C07" and book._cells.size()==6,"header_edge_hold")
	await _up()
	_expect(book.part=="C07","header_stays_filtered")
	_guide.dismiss()
	page.close()
	await _settle()

func _check_preparation(ui) -> void:
	var belt := _bag.acquire("C03")
	ui.shop_view.sync()
	await _settle()
	var partner: Button
	for b in _gear.targets:
		if is_instance_valid(b) and b.is_visible_in_tree() and b.get_meta("gear_uid") == belt:
			partner = b
			break
	var snapshot := _bag.snapshot()
	await _down(_slot(-1))
	await _up()
	await _hold_edge(partner)
	_expect(_gear.selected<0 and not _gear._preview.visible and _showing("C03"),"inspect_without_fusion_preview")
	await _up()
	await _close_book()
	_expect(_bag.instances==snapshot,"inspect_without_fusing")
	_guide.dismiss()
	if _bag.instances!=snapshot: return
	ui.shop_view.leave_shop()
	ui.select_node(ui.flow.get_available_nodes()[0])
	ui.confirm_enter()
	await _settle()
	var battle = ui.battle_view
	var formation = battle.formation_ui
	_gear = formation.gear
	var layout: Dictionary = battle.placements.duplicate()
	var source := _slot(-1)
	var end := _slot(_owner).get_global_rect().get_center()
	var start := await _down(source)
	await _motion(start + Vector2(23,5))
	await _motion(end)
	await _motion(end + Vector2.ONE)
	await _up()
	_expect(_bag.at(_owner,0)==_glove,"field_drag_equips")
	if _bag.at(_owner,0)!=_glove: return
	var worn := _slot(_owner)
	await _hold_edge(worn)
	_expect(_showing("C07"),"field_edge_hold")
	await _motion(start)
	await _motion(start + Vector2.ONE)
	_expect(not root.gui_is_dragging() and formation.dragging_character<0,"field_hold_blocks_parent_drag")
	await _up()
	await _close_book()
	_expect(_bag.at(_owner,0)==_glove and battle.placements==layout,"field_hold_unchanged")
	await _motion(worn.get_global_rect().get_center(),false)
	_mouse(_from,true,MOUSE_BUTTON_RIGHT)
	_mouse(_from,false,MOUSE_BUTTON_RIGHT)
	await _settle()
	_expect(_bag.instances[_glove].owner==_owner and _showing("C07"),"field_right_click_shows_recipe")
	if _showing("C07"):
		var remove := _gear._guide.find_child("RecipeUnequip",true,false) as Button
		await _press_node(remove,MOUSE_BUTTON_LEFT)
		_expect(_bag.instances[_glove].owner<0,"field_book_can_unequip")
