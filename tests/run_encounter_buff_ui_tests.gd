extends SceneTree
## UI-only fixtures and one fixed genuine adventure are reported separately.
const SCENE := preload("res://scenes/run/adventure.tscn")
const STRATEGY := preload("res://scripts/analysis/first_act_strategy_report.gd")
const CATALOG := preload("res://scripts/run/encounter_buff_catalog.gd")
const INFO := preload("res://scripts/run/public_threat_info.gd")
const OUTPUT := "res://.godot/milestone-20261204/buff-ui/"
var checks := 0
var failures := 0
var visual := false
var captures: Array[String] = []
var playback: Array[Dictionary] = []
var route_report: Dictionary = {}
var output: String = OUTPUT

func _initialize() -> void:
	call_deferred(&"run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func run() -> void:
	await process_frame
	visual = "--visual" in OS.get_cmdline_user_args()
	var layouts_only := "--layouts-only" in OS.get_cmdline_user_args()
	if layouts_only: output += "layout-final/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	create_timer(1350).timeout.connect(func() -> void:
		check(false, "Normal-playback UI run exceeded the playback time limit")
		write_report()
		quit(1))
	if await layouts() != true: check(false, "BUFF layouts completed")
	if visual and not layouts_only and await normal_adventure() != true: check(false, "Normal playback adventure completed")
	write_report()
	print("ENCOUNTER_BUFF_UI_TESTS: %d checks, %d normal-playback battles, %d failures" % [checks, playback.size(), failures])
	quit(1 if failures else 0)

func write_report() -> void:
	var report := {"checks": checks, "failures": failures, "visual": visual,
		"captures": captures, "battles": playback, "adventure": route_report,
		"scope": "UI layouts use explicitly isolated boss-preview fixtures. Native route uses one predetermined act-one-0 seed, legal existing public_threat purchases and elite-priority/left-column routing. All native combat advances through BattleStage at the player-facing 4x setting without skip. Automated operation time is not human thinking time."}
	var file := FileAccess.open(output + ("native.json" if visual else "headless.json"), FileAccess.WRITE)
	if file != null: file.store_string(JSON.stringify(report, "\t"))
	else: push_error("Cannot write BUFF UI report")

func click(control: Control) -> void:
	var position := control.get_global_rect().get_center()
	var viewport := root
	if control.get_viewport() != root:
		position += Vector2((control.get_viewport() as Window).position)
	var move := InputEventMouseMotion.new()
	move.position = position
	move.global_position = position
	viewport.push_input(move, true)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = position
		event.global_position = position
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		viewport.push_input(event, true)
		await process_frame

func capture(label: String) -> void:
	if not visual: return
	await create_timer(0.4).timeout
	await RenderingServer.frame_post_draw
	var filename := output + label + ".png"
	check(root.get_texture().get_image().save_png(filename) == OK, "Screenshot saved " + label)
	captures.append(filename)

func shop_snapshot(flow: RunFlowState) -> String:
	return var_to_str([flow.phase, flow.current_node_id, flow.visit_history, flow.shop.gold,
		flow.shop._rng.state, flow.shop._equipment_rng.state if flow.shop._equipment_rng != null else null,
		flow.shop.equipment.snapshot(), flow.shop.equipment.revision, flow.shop.offers,
		flow.shop.equipment_offers, flow.shop.transactions, flow.shop.revision])

func layouts() -> bool:
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	var ui = SCENE.instantiate()
	root.add_child(ui)
	await process_frame
	ui.start_new_run("act-one-0")
	# The shop no longer reveals upcoming BUFFs.
	if ui.flow.phase == &"choosing_relic":
		await process_frame
		await process_frame
		await click(ui.relic_view.find_child("Choose_war_banner", true, false))
	check(ui.flow.phase == &"shopping", "Opening relic enters the real shop")
	var boss: EncounterDefinition = ui.flow.map.get_node(ui.flow.map.boss_id).encounter
	check(boss.battle_buffs.size() == 3, "Authored boss carries three rolled BUFFs")
	# Deliberately isolated public-preview fixture; no claim that boss is opening-route content.
	var choices := INFO.next_nodes(ui.flow)
	if choices.is_empty():
		ui.queue_free()
		return false
	var next: RunMapNode = ui.flow.inspect_node(choices[0])
	next.encounter = boss
	next.map_type = &"boss"
	check(ui.flow.buy_character(0, ui.flow.shop.revision, ui.flow.run_id), "Buy first recruit")
	ui.shop_view.leave_shop()
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = size
		root.content_scale_size = size
		await process_frame
		await process_frame
		var before := shop_snapshot(ui.flow)
		ui.map_ui.show_formation(next.id)
		await process_frame
		check(ui.map_ui.formation_popup.visible and ui.map_ui.preview.grid.get_child_count() == 9, "Map shows enemy formation")
		for label in ui.map_ui.preview.find_children("*", "Label", true, false):
			for id in boss.battle_buffs: check(CATALOG.DATA[id][0] not in label.text, "Map hides BUFF " + String(id))
		await capture("fixture-boss-formation-%dx%d" % [size.x, size.y])
		ui.map_ui.formation_popup.hide()
		check(shop_snapshot(ui.flow) == before, "Opening/closing BUFF preview does not alter shop state or RNG")
	ui.queue_free()
	await process_frame
	var battle = preload("res://scenes/battle/minimal_battle.tscn").instantiate()
	var context := RoomResult.new()
	context.available_roster = [0, 1, 2, 3, 4]
	battle.configure_run(boss, {2: 0, 4: 1, 5: 3, 6: 4, 8: 2}, 42, context)
	root.add_child(battle)
	await process_frame
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = size
		root.content_scale_size = size
		await process_frame
		await process_frame
		check(battle._buff_button != null and battle._buff_button.name == &"EncounterBuffButton", "Prebattle exposes BUFF button")
		check(root.get_visible_rect().encloses(battle._buff_button.get_global_rect()), "BUFF button fits viewport")
		var before_events: Array = battle.simulation.events.duplicate(true)
		await click(battle._buff_button)
		await process_frame
		check(battle._buff_dialog.visible and battle.mode == &"formation", "Mouse opens prebattle BUFF dialog without starting battle")
		check(not battle._buff_detail.bbcode_enabled and battle._buff_detail.scroll_active, "BUFF text is literal and scrollable")
		for id in boss.battle_buffs: check(CATALOG.DATA[id][0] in battle._buff_detail.text, "Dialog includes BUFF " + String(id))
		check(battle._buff_detail.size.x >= 500 and battle._buff_detail.size.y >= 250, "Dialog provides readable detail area")
		await capture("fixture-boss-buff-dialog-%dx%d" % [size.x, size.y])
		await click(battle._buff_close)
		await process_frame
		await process_frame
		check(not battle._buff_dialog.visible, "Mouse closes dialog")
		check(battle.simulation.events == before_events and battle.simulation.action_number == 0, "BUFF inspection does not simulate actions")
	battle.queue_free()
	await process_frame
	return true

func choose_route(flow: RunFlowState) -> StringName:
	var options := flow.get_available_nodes()
	options.sort_custom(func(a: StringName, b: StringName) -> bool:
		var x := flow.inspect_node(a)
		var y := flow.inspect_node(b)
		if (x.map_type == &"elite") != (y.map_type == &"elite"): return x.map_type == &"elite"
		if x.column != y.column: return x.column < y.column
		return String(a) < String(b))
	return options[0] if not options.is_empty() else &""

func normal_adventure() -> bool:
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	root.gui_embed_subwindows = true
	var ui = SCENE.instantiate()
	root.add_child(ui)
	await process_frame
	ui.start_new_run("act-one-0")
	var policy = STRATEGY.new()
	var purchases := {"seed": "act-one-0", "policy": "public_threat", "spending": {"recruitment": 0, "promotion": 0, "replacement": 0, "equipment": 0, "refresh": 0},
		"milestones": {"full_team": null, "first_promotion": null, "first_above_c": null, "first_equipment": null, "first_s": null}, "shops": []}
	var started := Time.get_ticks_msec()
	var playback_seconds := 0.0
	var iterations := 0
	var seen := {}
	while ui.flow.phase not in [&"won", &"lost", &"error"] and iterations < 190:
		iterations += 1
		await process_frame
		await process_frame
		match ui.flow.phase:
			&"choosing_relic":
				await click(ui.relic_view.find_child("Choose_war_banner",true,false))
				check(ui.flow.phase == &"shopping","Actual route takes one opening relic")
			&"between_acts":
				await click(ui._continue)
			&"shopping":
				policy.consume_shop(ui.flow, "public_threat", 0, purchases)
				ui.shop_view.sync()
				await process_frame
				await click(ui.shop_view._leave)
			&"choosing":
				var chosen := choose_route(ui.flow)
				ui.map_ui.show_formation(chosen)
				check(ui.map_ui.formation_popup.visible, "Actual adventure shows reachable node preview")
				ui.map_ui.formation_popup.hide()
				ui.select_node(chosen)
				await click(ui.get_node("%EnterButton"))
			&"in_room":
				if ui.event_view.visible:
					await capture("actual-event-%d" % ui.flow.visit_id)
					if ui.flow.event_result_text.is_empty():
						for offer in ui.flow.event_choices():
							if offer.enabled:
								var choice: Button = ui.event_view.find_child("ChooseEvent_" + String(offer.id),true,false)
								if ui.event_view._scroll.is_ancestor_of(choice):
									ui.event_view._scroll.ensure_control_visible(choice)
								await process_frame
								await click(choice)
								check(not ui.flow.event_result_text.is_empty(), "Reachable event action commits exactly once")
								break
					await process_frame
					await process_frame
					await click(ui.event_view._continue_button)
				else: await click(ui._continue)
			&"preparing_battle":
				var battle = ui.battle_view
				var kind: StringName = ui.flow.current_room_type()
				var node_id: StringName = ui.flow.current_node_id
				if battle._buff_button != null:
					await click(battle._buff_button)
					check(battle._buff_dialog.visible, "Actual encounter BUFF dialog opens")
					await capture("actual-prebattle-%s" % node_id)
					await click(battle._buff_close)
				var fight_start := Time.get_ticks_msec()
				await click(battle._start_button)
				check(battle.mode == &"battle" and battle.stage.visible, "Mouse starts visible battle playback")
				if battle.mode != &"battle": return false
				for step in 3:
					if battle.stage.speed == 2: break
					await click(battle.stage.rate_button)
				check(battle.stage.speed == 2,"Player speed control selects 4x")
				while battle.mode == &"battle" and Time.get_ticks_msec() - fight_start < 60000:
					await create_timer(0.05).timeout
				var elapsed := (Time.get_ticks_msec() - fight_start) / 1000.0
				playback_seconds += elapsed
				check(not battle.stage.fast_forward and battle.stage.exit_button.is_visible_in_tree(),"Normal playback reaches a visible exit without skipping")
				check(battle.mode == &"result" and ui.flow.get_pending_result() != null, "Timer-driven battle reaches genuine pending result")
				playback.append({"node": node_id, "kind": kind, "encounter": battle.encounter.id,
					"buffs": battle.encounter.battle_buffs, "playback_seconds": elapsed,
					"actions": battle.simulation.action_number, "rounds": battle.simulation.round_number,
					"result": battle.simulation.result, "playback_rate": battle.stage.SPEEDS[battle.stage.speed]})
				if not seen.has(kind): await capture("actual-%s-normal-playback-result" % kind)
				seen[kind] = true
				await create_timer(0.48).timeout
				await click(battle.stage.exit_button)
				check(ui.flow.phase != &"awaiting_result","Visible battle result commits on one click")
			_: check(false, "Unexpected actual adventure phase " + String(ui.flow.phase)); break
		await process_frame
	var elapsed := (Time.get_ticks_msec() - started) / 1000.0
	check(ui.flow.phase in [&"won", &"lost"], "Fixed real adventure reaches win or loss without synthetic outcome")
	check(policy.errors.is_empty(), "Every strategy purchase and equip operation is legal")
	await capture("actual-adventure-terminal")
	var missing: Array[StringName] = []
	for kind: StringName in [&"monster", &"elite", &"boss"]:
		if not seen.has(kind): missing.append(kind)
	route_report = {"seed": "act-one-0", "route_policy": "Prefer currently available elite, then leftmost column; fixed before execution",
		"purchase_policy": "existing public_threat heuristic, seed_index=0", "phase": ui.flow.phase,
		"visits": ui.flow.visit_history, "spending": purchases.spending,
		"elapsed_seconds": elapsed, "normal_playback_seconds": playback_seconds,
		"script_operation_seconds": elapsed - playback_seconds,
		"missing_normal_playback_categories": missing, "purchases": purchases.shops}
	ui.queue_free()
	await process_frame
	return true
