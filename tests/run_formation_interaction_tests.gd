extends SceneTree
## Focused UI/state checks; mouse gestures are also checked in the native game window.
const SCENE := preload("res://scenes/battle/minimal_battle.tscn")
const OUT := "res://.godot/paper-ui-20261225/"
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
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT + name + ".png")

func payload(ui: Control, index: int) -> Dictionary:
	return {"kind": &"formation_character", "owner": ui.get_instance_id(), "index": index}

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
	var ui = SCENE.instantiate()
	root.add_child(ui)
	await settle()
	var view = ui.formation_ui
	view.open_editor()
	root.size = Vector2i(1280, 720)
	await settle()
	var from: Vector2 = ui._cells[&"ally"][2].get_global_rect().get_center()
	var to: Vector2 = ui._cells[&"ally"][4].get_global_rect().get_center()
	check(not view.bench.visible, "Bench appears only during drag")
	await gesture(from, to)
	check(ui.placements[4] == 0 and ui.placements[2] == 1, "Viewport drag swaps via forwarded Control callbacks")
	check(not view.inspect_popup.visible and view.dragging_character == -1, "Drag release does not open click inspector; drag state cleared")
	await gesture(to, Vector2(8, 8))
	check(ui.placements[4] == 0 and ui.placements[2] == 1, "Release outside preserves layout")
	view.roster_scroll.ensure_control_visible(ui._roster_buttons[5])
	await settle()
	from = ui._roster_buttons[5].get_global_rect().get_center()
	await gesture(from, to)
	check(ui.placements[4] == 5 and 0 not in ui.placements.values(), "Viewport roster drag deploys / replaces")
	await gesture(to, view.roster_scroll.get_global_rect().get_center())
	check(not ui.placements.has(4), "Viewport drag to bench removes")
	# Restore the default fixture before independent state / layout checks.
	ui.placements = {2: 0, 4: 1, 5: 3, 6: 4, 8: 2}
	ui._preview()
	await create_timer(0.18).timeout
	from = ui._cells[&"ally"][2].get_global_rect().get_center()
	await pointer(from, true)
	await pointer(from + Vector2(30, 15), true, false)
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	root.push_input(escape, true)
	await settle()
	check(not view.bench.visible and not root.gui_is_dragging() and ui.placements[2] == 0, "Escape cancels drag atomically")
	await pointer(to, false)
	await create_timer(0.18).timeout
	await pointer(from, false, false)
	await pointer(from, true)
	await pointer(from, false)
	await settle()
	check(view.inspect_popup.visible and ui.placements[2] == 0 and ui.placements[4] == 1, "Viewport click opens inspector without changing formation")
	view.inspect_popup.hide()
	var board_before: Rect2 = ui.get_node("%AllyGrid").get_global_rect()
	# Force overflow separately from the normal five-column layout.
	var grid: GridContainer = ui.get_node("%Roster")
	grid.columns = 3
	await settle()
	var wheel := InputEventMouseButton.new()
	wheel.position = view.roster_scroll.get_global_rect().get_center()
	wheel.global_position = wheel.position
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	root.push_input(wheel, true)
	await settle()
	check(view.roster_scroll.scroll_vertical > 0 and ui.get_node("%AllyGrid").get_global_rect() == board_before, "Wheel scrolls roster without moving formation")
	view.roster_scroll.scroll_vertical = 0
	grid.columns = 5
	for resolution: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = resolution
		await settle()
		var bounds: Rect2 = ui.get_global_rect()
		check(bounds.encloses(view.roster_panel.get_global_rect()), "Roster fits " + str(resolution))
		check(bounds.encloses(ui.get_node("%AllyGrid").get_global_rect()), "Board fits " + str(resolution))
		check(bounds.encloses(view.done_button.get_global_rect()), "Done button fits " + str(resolution))
		check(ui.get_node("%AllyGrid").get_global_rect().end.x < view.roster_panel.global_position.x, "Board left, roster right")
		check(view.roster_scroll.get_global_rect().encloses(ui._roster_buttons.back().get_global_rect()), "Full roster fits without scrolling")
		await capture("formation-%d" % resolution.x)
		var before: Dictionary = ui.placements.duplicate()
		ui._on_roster_pressed(7)
		await settle()
		check(view.inspect_popup.visible and ui.placements == before, "Roster click opens info without changing layout")
		var skill: AttackSkillDefinition = ui.selected_recruit().get_basic_skill()
		check(view.inspect_body.get_parsed_text().contains("普攻") and view.inspect_body.get_parsed_text().contains("%d%%" % roundi(skill.multiplier * 100)), "Inspector contains the current attack multiplier")
		check(view.inspect_body.text.contains("通灵"), "Spirit details included")
		check(Rect2(Vector2.ZERO, Vector2(view.inspect_popup.size)).encloses(view.close_button.get_global_rect()), "Close fits popup")
		await capture("inspector-%d" % resolution.x)
		view.inspect_popup.hide()
		view.show_enemy()
		await settle()
		check(view.enemy_popup.visible and not view.enemy_body.text.is_empty(), "Enemy preview available")
		check(ui.placements == before, "Enemy preview preserves layout")
		await capture("enemy-%d" % resolution.x)
		view.enemy_popup.hide()
	root.size = Vector2i(1280, 720)
	await settle()
	var original: Dictionary = ui.placements.duplicate()
	ui._on_slot_pressed(&"ally", 2)
	check(view.inspect_popup.visible and ui.placements == original and ui.selected_character == int(original[2]), "Occupied slot click inspects its occupant")
	view.inspect_popup.hide()
	view._slot_drop(Vector2.ZERO, payload(ui, 0), 4)
	check(ui.placements[4] == 0 and ui.placements[2] == 1, "Fielded drag swaps both occupants")
	view._slot_drop(Vector2.ZERO, payload(ui, 5), 4)
	check(ui.placements[4] == 5 and 0 not in ui.placements.values(), "Bench drag replaces occupant")
	view._bench_drop(Vector2.ZERO, payload(ui, 5))
	check(not ui.placements.has(4), "Drop to roster removes only that unit")
	view._slot_drop(Vector2.ZERO, payload(ui, 6), 4)
	check(ui.placements[4] == 6, "Drag into empty slot deploys")
	var stable: Dictionary = ui.placements.duplicate()
	view._slot_drop(Vector2.ZERO, payload(ui, 6), 1)
	check(ui.placements == stable, "Closed slot rejects without mutation")
	check(not view._can_slot_drop(Vector2.ZERO, {"kind": &"formation_character", "owner": -1, "index": 6}, 4), "Foreign drag rejected")
	check(ui.place_character(7, 5), "First spirit deploys")
	stable = ui.placements.duplicate()
	check(not ui.place_character(8, 6) and ui.placements == stable, "Second spirit rejected atomically")
	check(ui.place_character(8, 5), "Replacing same spirit slot allowed")
	ui.selected_character = 5
	view._begin_placement()
	view.click_slot(6)
	check(ui.placements[6] == 5 and view.pending_character == -1, "Explicit click-placement fallback")
	view.search.text = "不存在"
	view._filter_roster()
	check(view.empty_label.visible, "Search empty state")
	view.search.text = "守卫"
	view._filter_roster()
	check(ui._roster_buttons.filter(func(card: Button) -> bool: return card.visible).size() == 1, "Search filters locally")
	view.search.text = ""
	view._filter_roster()
	view.roster_scroll.scroll_vertical = 120
	await settle()
	var scroll_before: int = view.roster_scroll.scroll_vertical
	ui._refresh()
	await settle()
	check(view.roster_scroll.scroll_vertical == scroll_before, "Refresh preserves scroll offset")
	for index: int in ui.placements.values(): ui.remove_character(index)
	check(ui.placements.is_empty() and ui._start_button.disabled, "Empty draft allowed with start disabled")
	ui.start_battle()
	check(ui.mode == &"formation", "Empty draft does not enter error/result mode")
	view.show_enemy()
	check(view.enemy_popup.visible, "Enemy remains inspectable with empty draft")
	view.enemy_popup.hide()
	check(ui.place_character(0, 2), "Recover from empty draft")
	ui.start_battle()
	ui._timer.stop()
	stable = ui.placements.duplicate()
	check(not ui.place_character(1, 4) and not ui.remove_character(0), "Battle locks all mutations")
	check(not view._can_slot_drop(Vector2.ZERO, payload(ui, 0), 4), "Battle rejects drag")
	check(not view.roster_panel.visible and ui.get_node("Margin/Layout/Boards/Enemy").visible, "Battle restores both boards")
	check(not view.inspect_popup.visible and not view.enemy_popup.visible and ui.placements == stable, "Battle closes formation overlays")
	await settle()
	await capture("battle-1280")
	ui.queue_free()
	await settle()
	# Formal run: ownership + promotion + equipment must survive removing / replacing.
	ui = SCENE.instantiate()
	var context := RoomResult.new()
	context.available_roster.assign([0, 1])
	context.player_promotions = {0: {"grade": 1, "route": "A", "tier": 1}}
	var inventory := EquipmentInventory.new()
	var item_id := inventory.acquire(String(inventory.catalog.keys()[0]))
	inventory.move(item_id, 0, 0, {0: true, 1: true}, inventory.revision)
	context.equipment_snapshot = inventory.snapshot()
	var enemy: EncounterDefinition = load("res://data/run/regular_guard.tres").duplicate(true)
	enemy.battle_buffs.assign([&"rebirth"])
	ui.configure_run(enemy, {2: 0}, 20261216, context)
	root.add_child(ui)
	await settle()
	view = ui.formation_ui
	view.open_editor()
	check(ui._roster_buttons.filter(func(card: Button) -> bool: return card.visible).size() == 2, "Only purchased heroes shown")
	check(not ui.place_character(2, 4), "Unowned hero cannot deploy")
	ui._on_roster_pressed(0)
	check(view.inspect_body.text.contains("B 级") and view.inspect_body.text.contains("已装备（1 / 3）"), "Inspector reflects real grade and equipment")
	var stats_before: int = ui.selected_recruit().get_stats().max_hp
	view.inspect_popup.hide()
	check(ui.remove_character(0) and ui.place_character(0, 8), "Owned hero can leave and reenter")
	check(ui.selected_recruit().get_stats().max_hp == stats_before and context.equipment_snapshot == inventory.snapshot() and ui.promotions == context.player_promotions, "Redeploy preserves equipment and promotion")
	await settle()
	await capture("formal-run-1280")
	ui.remove_character(0)
	check(ui.find_child("EncounterBuffButton",true,false)==null and view.bench_marks.has_node("Buff_rebirth"),"Only the icon remains in an empty draft")
	check(ui.place_character(0,8),"Restore a character")
	check(ui.switch_formation("燕尾阵") and ui.placements.is_empty(),"New pattern starts empty")
	check(ui.place_character(1,3) and ui.switch_formation("十字阵") and ui.placements == {8:0},"Restore original pattern")
	check(ui.switch_formation("燕尾阵") and ui.placements == {3:1},"Second pattern is independent")
	check(ui.remove_character(1) and ui.switch_formation("十字阵") and ui.switch_formation("燕尾阵") and ui.placements.is_empty(),"Remember an intentionally empty pattern")
	ui.queue_free()
	await settle()
	print("FORMATION_INTERACTION_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
