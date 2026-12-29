extends SceneTree
## Focused UI/state checks; mouse gestures are also checked in the native game window.
const SCENE := preload("res://scenes/run/adventure.tscn")
const OUT := "res://.godot/market-20261226/"
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(label)

func settle() -> void:
	await process_frame
	await process_frame
	await process_frame

func capture(name: String) -> void:
	if "--visual" not in OS.get_cmdline_user_args(): return
	await create_timer(0.45).timeout
	RenderingServer.force_draw(false)
	root.get_texture().get_image().save_png(OUT + name + ".png")

func pointer(point: Vector2, pressed: bool, button_event: bool = true) -> void:
	if button_event:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		event.pressed = pressed
		root.push_input(event, true)
	else:
		var event := InputEventMouseMotion.new()
		event.position = point
		event.global_position = point
		event.relative = Vector2(30, 15)
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		root.push_input(event, true)
	await process_frame

func gesture(from: Vector2, to: Vector2) -> void:
	await pointer(from, false, false)
	await pointer(from, true)
	await pointer(from + Vector2(30, 15), true, false)
	check(root.gui_is_dragging(), "Pointer movement begins native Control drag")
	await pointer(to, true, false)
	await pointer(to, false)
	await settle()

func run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for width in [1280,1920]:
		root.size = Vector2i(width,width*9/16)
		root.content_scale_size = root.size
		var ui = SCENE.instantiate()
		ui.campaign_enabled = false
		ui.act = load("res://data/run/prototype_act.tres")
		root.add_child(ui)
		await settle()
		var view: RecruitmentShopView = ui.shop_view
		var shop: RecruitmentShop = ui.flow.shop
		var inv := shop.equipment
		shop.gold = 120
		for i in [2,0,1,4,7]:
			shop.owned[i] = {"grade":0,"tier":0,"route":""}
		shop.offers.clear()
		for i in [2,5,6,9,12]:
			for card in shop.stock:
				if card.index == i and card.grade == 0:
					shop.offers.append(card.duplicate(true))
					break
		ui.flow.player_promotions = shop.owned.duplicate(true)
		ui.flow.player_layout = {2:2,4:0,5:1,6:4,8:7}
		var sword := inv.acquire("C01")
		var ring := inv.acquire("C08")
		for id in ["R13","E02","G02","T03"]:
			inv.acquire(id)
		inv.move(ring,0,0,shop.owned,inv.revision)
		view.sync()
		await settle()
		await gesture(center(view._bag.get_child(0)),center(slot(view,2,1)))
		check(inv.instances[sword].owner == 2, "Equip directly from shop")
		await capture("market-%d"%width)
		var source := center(slot(view,2,1))
		var revision := inv.revision
		await pointer(source,false,false)
		await pointer(source,true)
		await pointer(source + Vector2(30,15),true,false)
		var stale: Variant = root.gui_get_drag_data()
		var escape := InputEventKey.new()
		escape.keycode = KEY_ESCAPE
		escape.pressed = true
		root.push_input(escape,true)
		await pointer(source,false)
		check(stale is Dictionary and not root.gui_is_dragging() and inv.revision == revision,"Cancel preserves inventory")
		await gesture(center(slot(view,2,1)),center(slot(view,0,0)))
		check(inv.instances[sword].owner == 0 and inv.instances[ring].owner == -1,"Replace and return displaced item")
		check(not view.gear._can_drop(Vector2.ZERO,stale,2,0), "Stale equipment drag is rejected")
		await gesture(center(slot(view,0,0)),center(view._bag.get_child(0)))
		check(inv.instances[sword].owner == -1, "Unequip to reserve")
		await settle()
		await gesture(center(view._bag.get_child(0)),center(slot(view,0,2)))
		check(inv.instances[sword].owner == 0 and inv.instances[sword].slot == 2, "Reserve drag equips")
		var right := InputEventMouseButton.new()
		right.position = center(slot(view,0,2))
		right.global_position = right.position
		right.button_index = MOUSE_BUTTON_RIGHT
		right.pressed = true
		await pointer(right.position,false,false)
		root.push_input(right,true)
		right.pressed = false
		root.push_input(right,true)
		await settle()
		check(inv.instances[sword].owner == -1, "Right click unequips")
		await settle()
		check(view._bag.get_child(0).get_meta("gear_uid") == sword,"Shop reserve reflects the unequip")
		await click(view._buttons[0])
		await settle()
		await create_timer(0.25).timeout
		await capture("routes-%d"%width)
		check(view._overlay.visible and shop.gold == 120, "Choice precedes payment")
		await click(view._overlay.find_child("RouteA",true,false))
		await settle()
		await create_timer(0.25).timeout
		await capture("promotion-%d"%width)
		check(shop.gold == 105 and shop.owned[2].grade == 1, "Route charged once")
		await click(view._overlay.find_child("PromotionBack",true,false))
		view.leave_shop()
		ui.select_node(ui.flow.get_available_nodes()[0])
		ui.confirm_enter()
		await settle()
		var battle = ui.battle_view
		var gear = battle.formation_ui
		var owner_id: int = battle.placements[2]
		await gesture(center(gear.reserve.get_child(0)),center(battle._cells[&"ally"][2]._items[0]))
		check(inv.instances[sword].owner == owner_id and battle._room_context.equipment_snapshot == inv.snapshot(),"Field slot updates preview")
		gear.open_editor()
		await settle()
		await capture("formation-%d"%width)
		await gesture(center(battle._cells[&"ally"][2]._items[0]),center(gear.reserve.get_child(0)))
		check(inv.instances[sword].owner == -1 and not gear.equipment_popup.visible,"Field equipment drag does not open popup")
		ui.queue_free()
		await settle()
	print("MARKET_TESTS: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)

func click(b: Button) -> void:
	var pos := center(b)
	await pointer(pos,false,false)
	await pointer(pos,true)
	await pointer(pos,false)
	await settle()

func center(c: Control) -> Vector2:
	return c.get_global_rect().get_center()

func slot(view: RecruitmentShopView, index: int, pos: int) -> Button:
	return slot_in(view.gear,index,pos)

func slot_in(gear, index: int, pos: int) -> Button:
	for b: Button in gear.targets:
		if b.get_meta("gear_owner") == index and b.get_meta("gear_slot") == pos: return b
	return null
