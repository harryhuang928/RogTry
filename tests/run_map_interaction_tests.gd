extends SceneTree
const SCENE := preload("res://scenes/run/adventure.tscn")
const OUT := "res://.godot/map-ui-20261216/"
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
	for i in range(5): await process_frame

func capture(name: String) -> void:
	if "--visual" not in OS.get_cmdline_user_args(): return
	await create_timer(0.3).timeout
	RenderingServer.force_draw(false)
	root.get_texture().get_image().save_png(OUT + name + ".png")

func pointer(point: Vector2, pressed: bool, button: int = MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = button
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed and button == MOUSE_BUTTON_LEFT else 0
	event.pressed = pressed
	root.push_input(event, true)
	await process_frame

func motion(point: Vector2, held: bool = false) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	event.relative = Vector2(-40, 0)
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	root.push_input(event, true)
	await process_frame

func snapshot(flow: RunFlowState) -> Dictionary:
	return {"run": flow.run_id, "visit": flow.visit_id, "current": flow.current_node_id,
		"phase": flow.phase, "unknown": flow._unknown_rng.state, "events": flow._events_rng.state,
		"gold": flow.shop.gold, "history": flow.visit_history.duplicate(true)}

func run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	create_timer(60).timeout.connect(func() -> void: push_error("Map UI test timed out"); quit(1))
	var ui = SCENE.instantiate()
	root.add_child(ui)
	ui.start_new_run("map-ui-20261216")
	check(ui.flow.choose_opening_relic(ui.flow.opening_relic_choices[0], ui.flow.run_id), "Choose normal opening relic")
	ui.relic_view.hide()
	ui._sync()
	for slot in range(ui.flow.shop.offers.size()):
		var quote: Dictionary = ui.flow.shop.quote(slot)
		if not quote.is_empty() and int(quote.price) <= ui.flow.shop.gold:
			ui.flow.buy_character(slot, ui.flow.shop.revision, ui.flow.run_id, &"A" if quote.needs_route else &"")
	check(not ui.flow.shop.owned.is_empty(), "Fixture recruits through actual opening offers")
	ui.shop_view.leave_shop()
	await settle()
	check(ui.flow.phase == &"choosing" and ui._map_layout.visible, "Map opens after real shopping")
	var view: RunMapView = ui._map_view
	var map_ui = ui.map_ui
	for dimensions: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(1280, 800)]:
		root.size = dimensions
		root.content_scale_size = dimensions
		await settle()
		var bounds: Rect2 = ui.get_viewport_rect()
		var header: HBoxContainer = ui.get_node("MapLayout/Layout/Header")
		check(header.get_child(0).name == "Title" and ui._relic_button.global_position.y >= header.get_global_rect().end.y, "Map title precedes a separate relic row")
		check(ui._relic_button.get_child_count() == 1 and ui._relic_button.get_child(0).size.x == 36, "Single relic uses normal size")
		for control: Control in [ui._map_scroll, ui._enter, map_ui.preview_title, map_ui.shop_button, map_ui.menu_button, map_ui.recenter_button]:
			check(bounds.encloses(control.get_global_rect()), "Visible map control fits " + str(dimensions))
		check(ui._map_scroll.size.x > bounds.size.x * 0.85, "Map occupies full content width")
		check(view.size.x > ui._map_scroll.size.x and not view.compact, "Readable horizontal map is default")
		map_ui.recenter()
		await settle()
		check(ui._map_scroll.get_global_rect().encloses(view._buttons[ui.flow.current_node_id].get_global_rect()), "Current node is visible")
		await capture("route-%dx%d" % [dimensions.x, dimensions.y])
		ui.get_node("%OverviewButton").button_pressed = true
		await settle()
		check(view.size.x <= ui._map_scroll.size.x + 1, "Overview fits entire route width")
		check(view._points[ui.flow.map.entry_id].x < view._points[ui.flow.map.boss_id].x, "Progress runs left to right")
		var no_overlap := true
		for a: StringName in view._buttons:
			for b: StringName in view._buttons:
				if String(a) < String(b):
					no_overlap = no_overlap and not view._buttons[a].get_rect().intersects(view._buttons[b].get_rect())
		check(no_overlap, "Map node hit areas do not overlap")
		await capture("overview-%dx%d" % [dimensions.x, dimensions.y])
		map_ui.show_menu()
		await settle()
		check(map_ui.menu_popup.visible and not view.is_processing_input(), "Menu blocks map pan input")
		await capture("menu-%d" % dimensions.x)
		map_ui.menu_popup.hide()
		map_ui.recenter()
		await settle()
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	await settle()
	var stable := snapshot(ui.flow)
	var available: Array[StringName] = ui.flow.get_available_nodes()
	var point: Vector2 = view._buttons[available[0]].get_global_rect().get_center()
	await motion(point)
	check(snapshot(ui.flow) == stable and ui.selected_id == available[0], "Hover previews without committing or consuming RNG")
	await pointer(point, true)
	await motion(point - Vector2(170, 0), true)
	await pointer(point - Vector2(170, 0), false)
	await settle()
	check(ui._map_scroll.scroll_horizontal > 0 and snapshot(ui.flow) == stable, "Dragging a node pans without entering on release")
	var before_scroll: int = ui._map_scroll.scroll_horizontal
	await pointer(ui._map_scroll.get_global_rect().get_center(), true, MOUSE_BUTTON_WHEEL_DOWN)
	check(ui._map_scroll.scroll_horizontal > before_scroll and snapshot(ui.flow) == stable, "Wheel browses horizontally without changing run")
	map_ui.recenter()
	await settle()
	check(ui._map_scroll.scroll_horizontal == 0, "Recenter returns to entry")
	await create_timer(0.2).timeout
	point = view._buttons[available[0]].get_global_rect().get_center()
	await pointer(point, true, MOUSE_BUTTON_RIGHT)
	await pointer(point, false, MOUSE_BUTTON_RIGHT)
	await settle()
	check(map_ui.formation_popup.visible and snapshot(ui.flow) == stable, "Right-click opens a reversible lineup")
	check(map_ui.preview.grid.visible and map_ui.preview.grid.get_child_count() == 9, "Enemy positions appear as a 3x3 board")
	await capture("node-details")
	map_ui.formation_popup.hide()
	var unknown: RunMapNode
	for node: RunMapNode in ui.flow.map.nodes.values():
		if node.map_type == &"unknown":
			unknown = node
			break
	check(unknown != null, "Fixture contains unknown node")
	if unknown != null:
		ui.select_node(unknown.id)
		map_ui.show_formation(unknown.id)
		check(unknown.resolved_type == &"" and not map_ui.formation_popup.visible, "No preview for a future unknown node")
		check(snapshot(ui.flow) == stable, "Unknown inspection consumes no RNG")
		map_ui.formation_popup.hide()
		ui._activate_map_node(unknown.id)
		check(snapshot(ui.flow) == stable and map_ui.toast.visible, "Unreachable click gives feedback without commitment")
		await capture("unreachable")
	ui.select_node(available[0])
	map_ui.recenter()
	await settle()
	point = view._buttons[available[0]].get_global_rect().get_center()
	await motion(point)
	await pointer(point, true)
	await pointer(point, false)
	await settle()
	check(ui.flow.visit_id == int(stable.visit) + 1 and ui.flow.current_node_id == available[0], "One pointer click enters adjacent node exactly once")
	check(ui.battle_view != null and ui.flow.phase == &"preparing_battle", "Click enters existing formation flow")
	check(not view.is_processing_input() and not map_ui.formation_popup.visible, "Map input and popups close during battle")
	var battle = ui.battle_view
	battle.start_battle()
	battle._timer.stop()
	var steps := 0
	while battle.mode == &"battle" and steps < 5000:
		battle._advance_battle()
		steps += 1
	check(battle.mode == &"result", "Actual fixture battle finishes")
	battle.return_to_formation()
	await settle()
	if ui.flow.phase == &"imprinting":
		var target: Array = ui.flow.workshop.pending_targets.front()
		ui.imprint_view.find_child("Imprint_%d_%s"%target,true,false).pressed.emit()
		ui.imprint_view._confirm.pressed.emit()
	if ui.flow.phase == &"shopping": ui.shop_view.leave_shop()
	await settle()
	check(ui._map_layout.visible and ui.battle_view == null, "Result returns through original flow to map")
	check(ui._map_scroll.get_global_rect().encloses(view._buttons[ui.flow.current_node_id].get_global_rect()), "Return keeps current location visible")
	await capture("returned-route")
	var next_nodes: Array[StringName] = ui.flow.get_available_nodes()
	check(not next_nodes.is_empty(), "Battle settlement exposes the next branch")
	if not next_nodes.is_empty():
		view._buttons[ui.flow.current_node_id].grab_focus()
		ui.select_node(next_nodes[0])
		map_ui.show_formation(next_nodes[0])
		await settle()
		check(map_ui.formation_popup.visible and ui.flow.phase == &"choosing", "Preview never commits a route")
		map_ui.formation_popup.hide()
		await settle()
		ui._activate_map_node(next_nodes[0])
		check(ui.flow.current_node_id == next_nodes[0], "Explicit activation enters the requested node")
	# Chapter transitions have a new map object; isolated state fixture covers recenter.
	ui._dispose_battle()
	ui.map_ui.close_all()
	root.size = Vector2i(1280,720)
	root.content_scale_size = root.size
	await settle()
	for outcome: StringName in [&"won",&"lost"]:
		ui.flow.phase = outcome
		ui._sync()
		await settle()
		check(map_ui.room_popup.visible and not ui._continue.visible, "Terminal page shows outcome with no extra payment")
		if "--visual" in OS.get_cmdline_user_args(): await create_timer(0.4).timeout
		await capture("ending-" + String(outcome))
		ui.map_ui.close_all()
		await settle()
	ui.flow.phase = &"between_acts"
	ui._sync()
	check(map_ui.room_popup.visible, "Chapter conclusion has a visible continue action")
	await settle()
	if "--visual" in OS.get_cmdline_user_args(): await create_timer(0.4).timeout
	await capture("chapter-complete")
	ui.continue_room()
	await settle()
	check(ui.flow.act_index == 1 and view.act_map == ui.flow.map, "Chapter continuation replaces route")
	check(ui._map_scroll.scroll_horizontal == 0, "New chapter resets camera to entry")
	check(ui.relic_view.visible and ui.flow.phase == &"choosing_relic","Next chapter asks whether to keep or switch")
	if "--visual" in OS.get_cmdline_user_args(): await create_timer(0.5).timeout
	await capture("chapter-relic")
	ui.queue_free()
	await settle()
	print("MAP_INTERACTION_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
