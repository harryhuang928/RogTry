extends SceneTree
## Exercises the real adventure and battle scenes; no automatic-win product hook.

const SCENE_PATH := "res://scenes/run/adventure.tscn"
const INITIAL_LAYOUT := {2: 0, 4: 1, 5: 3, 6: 4, 8: 2}
const COMBAT_TYPES: Array[StringName] = [&"monster", &"elite", &"boss"]

var _checks := 0
var _failures := 0
var _battle_count := 0


func _initialize() -> void:
	call_deferred(&"_run")


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(message)


func _run() -> void:
	await process_frame
	create_timer(120.0).timeout.connect(func() -> void:
		push_error("Adventure integration tests timed out")
		quit(1)
	)
	var cases: Array[StringName] = [
		&"test_full_chapter", &"test_terminal_results", &"test_debug_and_unknown_privacy",
		&"test_diagnostics_and_scene_release", &"test_viewport_layouts",
	]
	for case: StringName in cases:
		if await call(case) != true:
			_failures += 1
			push_error("%s did not complete" % case)
	print("ADVENTURE_TESTS: %d cases, %d checks, %d actual battles, %d failures" % [
		cases.size(), _checks, _battle_count, _failures,
	])
	quit(1 if _failures > 0 else 0)


func _create_ui(seed: String) -> Node:
	var scene := load(SCENE_PATH) as PackedScene
	if scene == null:
		check(false, "Adventure scene loads")
		return null
	var ui: Node = scene.instantiate()
	ui.act = load("res://data/run/prototype_act.tres")
	root.add_child(ui)
	await process_frame
	ui.start_new_run(seed)
	# Legacy full-chapter combat regression uses a purchased five-unit fixture.
	# The new recruitment suite covers the actual 50-gold, three-recruit opening.
	check(ui.flow.shop.gold == 50 and ui.flow.shop.owned.is_empty(), "Production opening is empty with 50 gold")
	ui.flow.shop.gold = 75
	for index: int in INITIAL_LAYOUT.values():
		for card: Dictionary in ui.flow.shop.stock:
			if int(card.index) == index and int(card.grade) == 0:
				ui.flow.shop.offers.assign([card.duplicate(true), {}, {}, {}, {}])
				ui.flow.shop.revision += 1
				check(ui.flow.buy_character(0, ui.flow.shop.revision, ui.flow.run_id), "Fixture recruits via real transactions")
				break
	ui._sync()
	await process_frame
	await process_frame
	return ui


func _continue_ui(ui: Node) -> void:
	if ui.flow.phase == &"shopping": ui.shop_view.leave_shop()
	else: ui.continue_room()


func _known_signature(flow: Variant) -> Array[String]:
	var result: Array[String] = []
	var ids: Array = flow.map.nodes.keys()
	ids.sort()
	for id: StringName in ids:
		var node: Variant = flow.map.get_node(id)
		var content_id: StringName = node.encounter.id if node.encounter != null else &""
		result.append("%s|%s|%s|%s" % [node.id, node.map_type, content_id, str(node.children)])
	return result


func _preferred_child(flow: Variant) -> StringName:
	var choices: Array = flow.get_available_nodes()
	if choices.is_empty():
		return &""
	var selected: StringName = choices[0]
	var best_score := -1
	for id: StringName in choices:
		var score := _route_score(flow, id, {})
		if score > best_score:
			selected = id
			best_score = score
	return selected


func _route_score(flow: Variant, id: StringName, cache: Dictionary) -> int:
	if cache.has(id):
		return int(cache[id])
	var node: Variant = flow.map.get_node(id)
	var scores := {&"elite": 5, &"unknown": 4, &"shop": 3, &"rest_site": 1}
	var following := 0
	for child: StringName in node.children:
		following = maxi(following, _route_score(flow, child, cache))
	var score := int(scores.get(node.map_type, 0)) + following
	cache[id] = score
	return score


func _check_fresh_battle(ui: Variant, expected_layout: Dictionary) -> void:
	var battle: Variant = ui.battle_view
	check(battle != null and battle.flow_mode, "Adventure creates a battle in flow mode")
	if battle == null:
		return
	check(battle.placements == expected_layout, "Next battle preserves chosen formation")
	check(battle.simulation.phase == &"running", "Battle preview is valid")
	for fighter: BattleUnit in battle.simulation.units:
		check(fighter.current_hp == fighter.get_stats().max_hp, "New battle has full entry HP")
		check(fighter.current_morale == battle.rules.initial_morale, "New battle reads initial morale from rules")
	var encounter: Variant = ui.flow.current_encounter()
	var enemy_ids: Array[StringName] = []
	for index: int in range(encounter.enemy_slots.size()):
		var slot: int = encounter.enemy_slots[index]
		var fighter: BattleUnit = battle.simulation.get_unit(&"enemy", slot)
		check(fighter != null, "All disclosed enemy slots are present")
		if fighter != null:
			check(fighter.definition_id == encounter.enemy_characters[index].definition_id,
				"Actual enemy definition matches the disclosed encounter")
			check(fighter.source_run_unit_id not in enemy_ids, "Repeated enemy characters have unique instance IDs")
			enemy_ids.append(fighter.source_run_unit_id)
	var actual_enemy_count := 0
	for fighter: BattleUnit in battle.simulation.units:
		if fighter.team_id == &"enemy":
			actual_enemy_count += 1
	check(actual_enemy_count == encounter.enemy_slots.size(), "No undisclosed enemy is added")


func _finish_actual_battle(ui: Variant) -> bool:
	var battle: Variant = ui.battle_view
	battle.start_battle()
	battle.get_node("ActionTimer").stop()
	check(ui.flow.phase == &"battling", "Battle start signal advances the flow")
	var steps := 0
	while battle.mode == &"battle" and steps < 5000:
		battle._advance_battle()
		steps += 1
	check(steps < 5000 and battle.mode == &"result", "Actual automatic battle terminates")
	check(ui.flow.phase == &"awaiting_result", "Battle result remains frozen until confirmation")
	check(ui.flow.get_available_nodes().is_empty(), "Frozen battle result cannot advance early")
	_battle_count += 1
	return battle.simulation.result == &"ally"


func test_full_chapter() -> bool:
	var ui: Variant = await _create_ui("0")
	if ui == null:
		return false
	check(ui.flow.phase == &"shopping", "New run opens the chapter shop")
	check(ui.flow.visit_history.size() == 1 and ui.flow.completed_nodes.is_empty(),
		"Entering chapter entry does not complete it")
	check(ui.flow.player_layout == INITIAL_LAYOUT, "New run uses initial player formation")
	var known_before := _known_signature(ui.flow)
	var odds_before: Dictionary = ui.flow.unknown_odds.duplicate()
	var visited_before: int = ui.flow.visit_history.size()
	for id: StringName in ui.flow.map.nodes:
		ui.select_node(id)
		ui.flow.inspect_node(id)
		ui.confirm_enter()
	check(ui.flow.phase == &"shopping" and ui.flow.visit_history.size() == visited_before,
		"Inspecting and confirming while entry is active cannot change the route")
	check(_known_signature(ui.flow) == known_before and ui.flow.unknown_odds == odds_before,
		"Inspecting the entire map preserves known contents and unknown odds")
	_continue_ui(ui)
	check(ui.flow.phase == &"choosing" and ui.flow.completed_nodes.size() == 1,
		"Chapter entry Continue opens the first-layer choice")
	var layout := INITIAL_LAYOUT.duplicate()
	var changed_layout := false
	var combat_count := 0
	var previous_result: Variant = null
	var seen: Dictionary = {&"event": true}
	var original_types: Dictionary = {&"ancient": true}
	var terminal_guard := 0
	while ui.flow.phase == &"choosing" and terminal_guard < 17:
		terminal_guard += 1
		var next_id := _preferred_child(ui.flow)
		check(next_id != &"", "Each unfinished route has a valid successor")
		if next_id == &"":
			break
		var disclosed: Variant = ui.flow.map.get_node(next_id).encounter
		ui.select_node(next_id)
		ui.confirm_enter()
		var active_id: StringName = ui.flow.current_node_id
		var history_count: int = ui.flow.visit_history.size()
		ui.confirm_enter()
		check(ui.flow.current_node_id == active_id and ui.flow.visit_history.size() == history_count,
			"Repeated confirmation does not enter or resolve a node twice")
		var kind: StringName = ui.flow.current_room_type()
		seen[kind] = true
		original_types[ui.flow.inspect_node(active_id).map_type] = true
		if kind in COMBAT_TYPES:
			combat_count += 1
			if previous_result != null:
				ui._on_battle_started(previous_result.run_id, previous_result.visit_id)
				ui._on_battle_finished(previous_result)
				check(ui.flow.phase == &"preparing_battle", "Previous visit callbacks cannot start or freeze this battle")
			if disclosed != null:
				check(ui.flow.current_encounter() == disclosed, "Entering keeps the disclosed encounter resource")
			_check_fresh_battle(ui, layout)
			if not changed_layout:
				check(ui.battle_view.place_character(4, 2), "Formation can put the existing standardbearer in the front slot")
				layout = ui.battle_view.placements.duplicate()
				changed_layout = true
			var won := _finish_actual_battle(ui)
			check(won, "Prototype route encounter is winnable with the existing player formation: %s / %s" % [
				active_id, ui.flow.current_encounter().id,
			])
			if not won:
				ui.battle_view.return_to_formation()
				break
			var frozen: Variant = ui.flow.get_pending_result()
			previous_result = frozen.copy()
			check(frozen.outcome == &"victory" and frozen.player_layout == layout,
				"Frozen victory carries final player formation")
			var forged: Variant = frozen.copy()
			forged.outcome = &"defeat"
			check(not ui.flow.complete_room(forged) and ui.flow.phase == &"awaiting_result",
				"Flow refuses to replace a frozen result")
			ui.battle_view.return_to_formation()
			check(not ui.flow.complete_room(frozen), "Result confirmation can only complete the visit once")
			check(ui.flow.phase == &"shopping", "Confirmed victory opens shop before next route")
			_continue_ui(ui)
		else:
			check(ui.flow.phase == (&"shopping" if kind == &"shop" else &"in_room"), "Noncombat room uses appropriate flow")
			if kind != &"shop":
				var room_text: String = ui.get_node("%RoomText").text
				check("占位" in room_text or "仅验证" in room_text or "仅推进" in room_text,
					"Placeholder text discloses its scope: %s" % room_text)
			var layout_before: Dictionary = ui.flow.player_layout.duplicate()
			_continue_ui(ui)
			check(ui.flow.player_layout == layout_before, "Placeholder Continue does not modify player capabilities")
		check(_known_signature(ui.flow) == known_before, "Traversal does not mutate the published enemies or map")
		await process_frame
	check(ui.flow.phase == &"won", "Real battle route reaches chapter victory")
	check(ui.flow.visit_history.size() == 17 and ui.flow.completed_nodes.size() == 17,
		"Full chapter completes entry, fifteen layers and boss exactly once")
	check(combat_count >= 2, "Full chapter exercises fresh states across multiple real battles")
	for kind: StringName in [&"monster", &"treasure", &"rest_site", &"boss"]:
		check(seen.has(kind), "Full chapter covers the fixed room type: %s" % kind)
	for kind: StringName in [&"elite", &"shop", &"unknown"]:
		check(original_types.has(kind), "Actual UI route covers the random map type: %s" % kind)
	var previous_id: String = ui.flow.run_id
	var old_result: Variant = ui.flow.make_result(&"victory")
	ui.start_new_run("0")
	await process_frame
	check(ui.flow.run_id != previous_id and ui.flow.phase == &"shopping", "Restart creates a fresh run identity")
	check(ui.flow.visit_history.size() == 1 and ui.flow.completed_nodes.is_empty(), "Restart clears previous history")
	check(ui.flow.player_layout.is_empty() and ui.flow.unknown_odds == odds_before,
		"Restart clears formation changes and unknown history")
	check(_known_signature(ui.flow) == known_before, "Explicit same-seed restart reproduces map and enemies")
	check(not ui.flow.complete_room(old_result), "Previous run callback is rejected after restart")
	ui.free()
	return true


func test_terminal_results() -> bool:
	for outcome: StringName in [&"enemy", &"draw", &"error"]:
		var ui: Variant = await _create_ui("terminal_%s" % outcome)
		if ui == null:
			return false
		_continue_ui(ui)
		var available: Array = ui.flow.get_available_nodes()
		check(not available.is_empty(), "Terminal fixture has a first-row encounter")
		if available.is_empty():
			ui.free()
			return false
		ui.select_node(available[0])
		ui.confirm_enter()
		var battle: Variant = ui.battle_view
		battle.start_battle()
		battle.get_node("ActionTimer").stop()
		# Explicit test-only terminal fixtures; production still uses BattleSimulation.
		if outcome == &"error":
			battle.simulation.last_error = "Integration fixture diagnostic"
			battle.simulation._finish(&"error")
		else:
			for fighter: BattleUnit in battle.simulation.units:
				if outcome == &"draw" or fighter.team_id == &"ally":
					fighter.apply_damage(fighter.current_hp)
		battle._advance_battle()
		check(battle.mode == &"result" and ui.flow.phase == &"awaiting_result",
			"Terminal fixture freezes before confirmation: %s" % outcome)
		check(ui.flow.completed_nodes.size() == 1, "Terminal battle does not complete its map node")
		var result: Variant = ui.flow.get_pending_result()
		var expected_outcome: StringName = &"defeat" if outcome == &"enemy" else outcome
		check(result != null and result.outcome == expected_outcome,
			"Battle outcome maps to the proper room result: %s" % outcome)
		if outcome == &"error":
			check(result.diagnostic == "Integration fixture diagnostic", "Internal error keeps its diagnostic")
		var encounter: EncounterDefinition = ui.flow.current_encounter()
		var gold: int = ui.flow.shop.gold
		var offers: Array = ui.flow.shop.offers.duplicate(true)
		check(ui.flow.hearts == 3 and battle.stage.hearts == (3 if outcome == &"error" else 2), "Card previews the pending cost without spending it")
		battle.stage.exit_button.pressed.emit()
		check(ui.flow.phase == (&"error" if outcome == &"error" else &"preparing_battle"), "First failure permits retry, diagnostic does not")
		check(ui.flow.get_available_nodes().is_empty() and not ui.flow.complete_room(result), "Cannot skip or confirm twice")
		if outcome != &"error":
			check(ui.flow.hearts == 2 and ui.battle_view != battle and ui.flow.current_encounter() == encounter, "Return to same encounter with two hearts")
			ui._on_battle_started(result.run_id, result.visit_id)
			ui._on_battle_finished(result)
			ui._on_battle_confirmed(result)
			check(ui.flow.phase == &"preparing_battle" and ui.flow.hearts == 2, "Ignore callbacks from previous attempt")
			ui.open_shop()
			check(ui.flow.phase == &"shopping" and ui.shop_view._hearts.count == 2 and ui.flow.shop.offers == offers, "Retry can resume the same shop")
			ui.shop_view.leave_shop()
			for remaining in [1, 0]:
				battle = ui.battle_view
				check(battle.mode == &"formation" and battle.placements == ui.flow.player_layout, "Retry retains formation")
				battle.start_battle()
				for unit: BattleUnit in battle.simulation.units:
					check(unit.current_hp == unit.get_stats().max_hp, "Fresh combat entities start at full HP")
					if unit.team_id == &"ally": unit.apply_damage(unit.current_hp)
				battle._advance_battle()
				check(battle.stage.exit_button.text == ("重整再战" if remaining > 0 else "结束本局"), "Button describes the confirmed result")
				battle.stage.exit_button.pressed.emit()
				check(ui.flow.hearts == remaining and ui.flow.shop.gold == gold, "One heart spent, no income")
			check(ui.flow.phase == &"lost" and ui.battle_view == null and ui.map_ui.hearts.count == 0, "Third failure shows run summary")
			check(ui.map_ui.restart_button.visible and "三颗心已耗尽" in ui._room_text.text, "Terminal page explains loss and offers restart")
			ui.map_ui.restart_button.pressed.emit()
			check(ui.flow.hearts == 3 and ui.flow.phase == &"shopping", "New run from terminal button replenishes hearts")
		else:
			check(ui.flow.hearts == 3, "Diagnostic costs nothing")
		ui.start_new_run("terminal_%s" % outcome)
		await process_frame
		check(ui.flow.phase == &"shopping" and ui.flow.visit_history.size() == 1,
			"Restart works after terminal state: %s" % outcome)
		ui.free()
	return true


func test_debug_and_unknown_privacy() -> bool:
	var ui: Variant = await _create_ui("0")
	if ui == null:
		return false
	var signature := _known_signature(ui.flow)
	var history: Array = ui.flow.visit_history.duplicate(true)
	var odds: Dictionary = ui.flow.unknown_odds.duplicate()
	var inspected_unknowns := 0
	for id: StringName in ui.flow.map.nodes:
		var node: Variant = ui.flow.map.get_node(id)
		if node.map_type == &"unknown":
			ui.select_node(id)
			ui.map_ui.show_formation(id)
			check(not ui.map_ui.formation_popup.visible, "Future unknown cannot open an enemy preview")
			check(node.resolved_type == &"" and node.resolved_encounter == null and node.resolved_event == null,
				"Unknown content is not generated by inspection")
			check(ui.get_node("%EnterButton").disabled, "Future unknown can be viewed but not entered")
			inspected_unknowns += 1
	check(inspected_unknowns > 0, "Default fixture contains unknown nodes")
	ui._open_debug()
	await process_frame
	check(ui.battle_view != null and not ui.battle_view.flow_mode, "Adventure exposes an independent battle debug scene")
	check(ui.flow.visit_history == history and ui.flow.unknown_odds == odds,
		"Opening independent debug preserves the active adventure")
	ui.battle_view.start_battle()
	ui.battle_view.get_node("ActionTimer").stop()
	ui._close_debug()
	await process_frame
	check(ui.battle_view == null and ui.flow.phase == &"shopping", "Closing debug returns to the same active chapter entry")
	check(ui.flow.visit_history == history and _known_signature(ui.flow) == signature and ui.flow.unknown_odds == odds,
		"Closing independent debug does not progress or regenerate the run")
	ui.free()
	return true


func test_diagnostics_and_scene_release() -> bool:
	var ui: Variant = await _create_ui("release")
	if ui == null:
		return false
	_continue_ui(ui)
	ui.select_node(ui.flow.get_available_nodes()[0])
	ui.confirm_enter()
	var obsolete_battle: Variant = ui.battle_view
	obsolete_battle.start_battle()
	check(ui.flow.phase == &"battling", "Scene release fixture starts a real battle")
	ui.start_new_run("release")
	var new_run_id: String = ui.flow.run_id
	# queue_free is deferred. A final callback from the removed scene must be harmless.
	check(obsolete_battle.is_queued_for_deletion() and obsolete_battle.get_parent() == null,
		"Restart removes the obsolete battle scene immediately and queues its release")
	obsolete_battle._report_error("Obsolete scene callback")
	obsolete_battle.return_to_formation()
	check(ui.flow.run_id == new_run_id and ui.flow.phase == &"shopping" and ui.flow.visit_history.size() == 1,
		"Callbacks from a scene pending deletion cannot alter the replacement run")
	await process_frame
	check(not is_instance_valid(obsolete_battle), "Obsolete battle scene is released on the next frame")
	ui.start_new_run("invalid\nseed")
	check(ui.flow.phase == &"error" and ui.get_node("%RoomPanel").visible,
		"Invalid seed opens a visible diagnostic state")
	check(ui.get_node("%RoomTitle").text == "流程诊断" and "换行" in ui.get_node("%RoomText").text,
		"Invalid seed diagnostic explains the rejected input")
	check(ui.get_node("%MapCanvas").get_child_count() == 0 and ui.get_node("%EnterButton").disabled,
		"Invalid seed does not expose stale map nodes or an enter action")
	var valid_act: Variant = ui.act
	ui._initial_act = null
	ui.start_new_run("missing_act")
	check(ui.flow.phase == &"error" and ui.get_node("%RoomTitle").text == "流程诊断",
		"Missing chapter resource reaches the diagnostic screen without a UI script error")
	check("章节配置为空" in ui.get_node("%RoomText").text,
		"Missing chapter resource preserves its specific diagnostic")
	var invalid_act: Variant = valid_act.duplicate(true)
	invalid_act.weak_encounters.clear()
	ui._initial_act = invalid_act
	ui.start_new_run("missing_pool")
	check(ui.flow.phase == &"error" and ui.get_node("%MapCanvas").get_child_count() == 0,
		"Invalid content pool shows diagnostics without publishing a partial map")
	ui._initial_act = valid_act
	ui.start_new_run("recovered")
	check(ui.flow.phase == &"shopping" and ui.shop_view.is_visible_in_tree(),
		"A valid restart recovers from configuration diagnostics")
	check(ui.get_node("%MapCanvas").get_child_count() > 0 and ui.flow.visit_history.size() == 1,
		"Diagnostic recovery publishes a fresh map and resets visit history")
	ui.free()
	return true


func _check_inside(ui: Node, path: NodePath, viewport: Rect2) -> void:
	var control := ui.get_node(path) as Control
	check(control != null and control.is_visible_in_tree(), "Key control is visible: %s" % path)
	if control == null or not control.is_visible_in_tree():
		return
	var rect := control.get_global_rect()
	check(rect.size.x > 0 and rect.size.y > 0, "Key control has a usable area: %s" % path)
	check(viewport.grow(1.0).encloses(rect), "Key control stays within viewport: %s (%s)" % [path, rect])


func test_viewport_layouts() -> bool:
	for dimensions: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = dimensions
		root.content_scale_size = dimensions
		var ui: Variant = await _create_ui("layout")
		if ui == null:
			return false
		_continue_ui(ui)
		await process_frame
		await process_frame
		var viewport: Rect2 = ui.get_viewport_rect()
		check(Vector2i(viewport.size) == dimensions, "Layout test uses requested viewport: %s" % dimensions)
		# The map toolbar moved into the existing journey menu; inspect its actual surface.
		ui.map_ui.show_menu()
		await process_frame
		for path: NodePath in [^"%SeedInput", ^"%NewRunButton", ^"%RepeatSeedButton", ^"%DebugButton"]:
			_check_inside(ui, path, Rect2(Vector2.ZERO, Vector2(ui.map_ui.menu_popup.size)))
		ui.map_ui.menu_popup.hide()
		for path: NodePath in [^"%PhaseLabel", ^"%ProgressLabel", ^"%MapScroll", ^"%EnterButton"]:
			_check_inside(ui, path, viewport)
		(ui.get_node("%OverviewButton") as CheckButton).button_pressed = true
		(ui.get_node("%OverviewButton") as CheckButton).button_pressed = false
		for _frame: int in range(5): await process_frame
		var scroll := ui.get_node("%MapScroll") as ScrollContainer
		var current_button := ui.get_node("%MapCanvas/Node_" + String(ui.flow.current_node_id)) as Button
		check(scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_AUTO, "Map uses current horizontal navigation")
		check(scroll.get_global_rect().encloses(current_button.get_global_rect()), "Current node is visible after enlarged layout settles")
		(ui.get_node("%OverviewButton") as CheckButton).button_pressed = true
		await process_frame
		_continue_ui(ui)
		var available: Array = ui.flow.get_available_nodes()
		if not available.is_empty():
			ui.select_node(available[0])
			ui.map_ui.show_formation(available[0])
			await process_frame
			var popup_bounds := Rect2(Vector2.ZERO, Vector2(ui.map_ui.formation_popup.size))
			check(ui.map_ui.formation_popup.visible and popup_bounds.encloses(ui.map_ui.preview.grid.get_global_rect()), "Lineup fits preview")
			check(popup_bounds.encloses(ui.map_ui.preview.close_button.get_global_rect()), "Return control fits preview")
			ui.map_ui.formation_popup.hide()
			_check_inside(ui, ^"%EnterButton", viewport)
			ui.confirm_enter()
			await process_frame
			await process_frame
			if ui.battle_view != null:
				for path: NodePath in [^"%PhaseLabel", ^"%AllyGrid", ^"%EnemyGrid", ^"%StartButton"]:
					_check_inside(ui.battle_view, path, viewport)
				check(not ui.battle_view.get_node("%Roster").is_visible_in_tree(), "Primary preview keeps editing roster collapsed")
				ui.battle_view.formation_ui.open_editor()
				await process_frame
				await process_frame
				check(viewport.encloses(ui.battle_view.formation_ui.roster_scroll.get_global_rect()), "Roster scroll viewport fits adventure host")
				check(not ui.battle_view._start_button.is_visible_in_tree(), "Editing does not expose start battle")
				ui.battle_view.formation_ui.finish_editing()
		ui.free()
	return true
