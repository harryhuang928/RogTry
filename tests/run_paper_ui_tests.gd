extends SceneTree
const SCENE := preload("res://scenes/battle/minimal_battle.tscn")
const Paper := preload("res://scripts/ui/paper_ui.gd")
const OUT := "res://.godot/compact-ui-20261226/"
var failures := 0
var checks := 0
func _initialize() -> void:
	call_deferred("run")
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func settle() -> void:
	for i in 4: await process_frame
func capture(title: String) -> void:
	if "--visual" not in OS.get_cmdline_user_args(): return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT + title + ".png")
func click(control: Control) -> void:
	await settle()
	var point := control.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion, true)
	await process_frame
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		event.pressed = pressed
		root.push_input(event, true)
		await process_frame

func run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var inventory := EquipmentInventory.new()
	for i in 3:
		var uid := inventory.acquire(["C03", "C04", "C06"][i])
		inventory.move(uid, 0, i, {0: true}, inventory.revision)
	var uid := inventory.acquire("C01")
	inventory.move(uid, 1, 0, {1: true}, inventory.revision)
	uid = inventory.acquire("C02")
	inventory.move(uid, 2, 0, {2: true}, inventory.revision)
	var context := RoomResult.new()
	context.available_roster.assign([0, 1, 2, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16])
	context.equipment_snapshot = inventory.snapshot()
	var enemy: EncounterDefinition = load("res://data/run/elite_guard.tres").duplicate(true)
	enemy.battle_buffs.assign([&"vitality"])
	var ui = SCENE.instantiate()
	ui.configure_run(enemy, {2: 0, 4: 1, 5: 7, 6: 4, 8: 2}, 20261225, context)
	root.add_child(ui)
	await settle()
	var view = ui.formation_ui
	check(not view.editing and not view.roster_panel.visible, "Room opens at primary preview")
	check(ui.get_node("Margin/Layout/Boards/Enemy").visible and ui._start_button.visible, "Preview shows enemies and start")
	var vitality: Button = view.marks.get_node("Buff_vitality")
	check(vitality.is_visible_in_tree() and vitality.accessibility_name == "生命强化" and vitality.get_node("Insignia").symbol == "vitality", "The correct encounter badge is visible before battle")
	var inspect_buff: Callable = vitality.get_meta(&"inspection_source")
	var buff: Dictionary = inspect_buff.call()
	check("50%" in buff.preview and "仅本场生效" in buff.caption and "应对" in buff.body,"Badge inspection explains the amount, scope and response")
	for key in Paper.ART:
		check(Paper.character(key) != null and Paper.character(key, true) != null, "Art resolves for " + key)
	for key in ["button_normal", "panel_light", "slot_normal", "equipment_slot"]:
		var image := Paper.texture(key).get_image()
		check(image.get_pixel(0, 0).a < 0.1 and image.get_pixel(image.get_width()/2, image.get_height()/2).a > 0.9, "Transparent corners / opaque center " + key)
	for resolution in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = resolution
		await settle()
		view.finish_editing()
		await settle()
		await capture("preview-%d" % resolution.x)
		check(view.summary.visible and view.effects.text.contains("生命强化") and "50%" in view.effects.text, "Preview shows actual encounter effect")
		check(view.summary.get_global_rect().encloses(vitality.get_global_rect()) and vitality.size.x >= 40 and vitality.size.y >= 40, "Badge has a readable, fully visible target")
		check(view.effects.scroll_active and view.effects.get_theme_font_size("normal_font_size") >= 16, "Full enemy effect is readable and scrollable")
		check(ui.get_node("%AllyGrid").size.x < ui.size.x * 0.30, "Compact preview grid")
		await click(view.enemy_button)
		await settle()
		check(view.enemy_popup.visible and view.enemy_body.size.x > 250, "Enemy detail beside compact formation")
		check(view.enemy_marks.get_node("Buff_vitality").is_visible_in_tree() and "生命强化" in view.enemy_body.text, "Enemy popup has the same readable badge")
		await capture("enemy-%d" % resolution.x)
		view.enemy_popup.hide()
		await settle()
		await click(view.edit_button)
		await settle()
		check(view.editing and view.roster_panel.visible and not ui._start_button.visible, "Editor has roster, no start")
		check(not ui.get_node("Margin/Layout/Boards/Enemy").visible, "Editor shows allied board only")
		check(ui.get_global_rect().encloses(view.done_button.get_global_rect()), "Done fits viewport")
		check(ui.get_global_rect().encloses(view.roster_panel.get_global_rect()), "Roster fits viewport")
		check(ui._cells[&"ally"][1].disabled and ui._cells[&"ally"][1]._empty.text != "+", "Closed corner not advertised as deployable")
		var cell: Button = ui._cells[&"ally"][2]
		check(cell._items.size() == 3 and cell._items[2].tooltip_text.contains("双层护符"), "All three equipped slots use real records")
		await capture("editor-%d" % resolution.x)
		var before: Dictionary = ui.placements.duplicate()
		await click(cell._items[0])
		await settle()
		check(view.equipment_popup.visible and not view.inspect_popup.visible and before == ui.placements, "Equipment click opens item only, no roster mutation")
		check(view.equipment_title.text == "厚皮腰带", "Equipment popup has actual item identity")
		await capture("equipment-%d" % resolution.x)
		view.equipment_popup.hide()
		ui._on_roster_pressed(7)
		await settle()
		await capture("character-%d" % resolution.x)
		view.inspect_popup.hide()
		await click(view.done_button)
		await settle()
		check(not view.editing and ui.placements == before and ui.mode == &"formation", "Done returns preview without combat or layout change")
		check(ui._start_button.visible and ui.get_node("Margin/Layout/Boards/Enemy").visible, "Preview restored")
	root.size = Vector2i(1280, 720)
	view.open_editor()
	view._set_filter(true)
	check(not ui._roster_buttons[0].visible and ui._roster_buttons[5].visible, "Bench filter distinguishes deployed units")
	view._set_filter(false)
	check(ui.place_character(0, 4), "Swap still succeeds")
	check(ui._cells[&"ally"][4]._items[2].tooltip_text.contains("双层护符") and ui._cells[&"ally"][2]._items[0].tooltip_text.contains("磨刃短剑"), "Equipment travels with owner after swap")
	view.finish_editing()
	await click(ui._start_button)
	ui._timer.stop()
	await settle()
	check(ui.mode == &"battle" and not view.editing and not view.edit_button.visible, "Primary start begins combat and locks editor")
	await capture("battle-1280")
	while ui.mode == &"battle": ui._advance_battle()
	check(ui.mode == &"result" and ui._return_button.visible, "Battle reaches existing result flow")
	await settle()
	await capture("result-1280")
	ui.queue_free()
	await settle()
	print("PAPER_UI_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
