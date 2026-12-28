extends SceneTree
## Product UI, privacy, one source of enemy panels, and native mouse rendering.
const INFO := preload("res://scripts/run/public_threat_info.gd")
const SCENE := preload("res://scenes/run/adventure.tscn")
const CANDIDATES := preload("res://scripts/run/first_act_enemy_candidates.gd")
const ACT := preload("res://data/run/first_act.tres")
const OUTPUT := "res://.godot/milestone-20261202/public-threat/"
var checks := 0
var failures := 0
var captures: Array[String] = []
var visual := false


func _initialize() -> void:
	call_deferred(&"run")


func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)


func run() -> void:
	await process_frame
	create_timer(120).timeout.connect(func() -> void: push_error("Public threat test timed out"); quit(1))
	visual = "--visual" in OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	for test in ["privacy", "panels", "shop_and_route", "layouts_and_mouse"]:
		if await call(test) != true: check(false, test + " completed")
	var report := {"checks": checks, "failures": failures, "visual": visual, "captures": captures, "engine": Engine.get_version_info()}
	var file := FileAccess.open(OUTPUT + ("native.json" if visual else "headless.json"), FileAccess.WRITE)
	check(file != null, "Report writable")
	if file != null: file.store_string(JSON.stringify(report, "\t"))
	print("PUBLIC_THREAT_TESTS: 4 cases, %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func snapshot(flow: RunFlowState) -> String:
	var nodes := {}
	for id in flow.map.nodes:
		var node: RunMapNode = flow.map.nodes[id]
		nodes[id] = [node.map_type, node.resolved_type, node.encounter.id if node.encounter != null else &"", node.resolved_encounter.id if node.resolved_encounter != null else &""]
	return var_to_str([flow.phase, flow.current_node_id, flow.visit_history, flow.completed_nodes,
		flow.unknown_odds, flow._unknown_rng.state, flow._events_rng.state,
		flow.shop._rng.state, flow.shop._equipment_rng.state, flow.shop.gold, flow.shop.revision,
		flow.shop.offers, flow.shop.equipment_offers, flow.shop.stock, flow.shop.transactions, nodes])


func privacy() -> bool:
	var flow := RunFlowState.new()
	check(flow.start_run(ACT, "public-threat-privacy"), "Real first-act opening")
	var before := snapshot(flow)
	for repeat in range(3):
		for id in flow.map.nodes: INFO.describe_node(flow, id)
		INFO.next_nodes(flow)
	check(snapshot(flow) == before, "Inspection preserves every RNG, offer, wallet, node and visit")
	var hidden: RunMapNode
	for node: RunMapNode in flow.map.nodes.values():
		if node.map_type == &"unknown": hidden = node; break
	check(hidden != null, "Unknown node in fixture")
	if hidden == null: return false
	# Even an accidentally populated internal field must not disclose an unrevealed room.
	hidden.encounter = CANDIDATES.new().template(&"ward_patrol")
	hidden.resolved_encounter = hidden.encounter
	var text := INFO.describe_node(flow, hidden.id)
	check(INFO.encounter_for(hidden) == null and "帷幕" not in text and "大招" not in text, "Unrevealed room never exposes internal encounter")
	hidden.resolved_type = &"monster"
	check(INFO.encounter_for(hidden) == hidden.resolved_encounter, "Revealed combat returns exact resolved instance")
	check("共享" in INFO.describe_node(flow, hidden.id), "Revealed combat shows actual skill")
	return true


func panels() -> bool:
	var ui = SCENE.instantiate()
	root.add_child(ui)
	await process_frame
	var factory = CANDIDATES.new()
	for id in factory.ids():
		var row := int(factory.specification(id).row_min)
		var encounter: EncounterDefinition = factory.for_row(ACT, id, row)
		var preview := encounter.create_party()
		var battle = ui.BATTLE_SCENE.instantiate()
		battle.configure_run(encounter, {}, 20, RoomResult.new())
		var actual: Dictionary = battle._create_party({}, &"enemy")
		var text := INFO.describe_encounter(encounter)
		for slot: int in preview:
			var a: UnitStats = preview[slot].get_stats()
			var b: UnitStats = actual[slot].get_stats()
			for field in UnitStats.NUMERIC_FIELDS: check(a.get(field) == b.get(field), "Preview equals battle panel %s:%s" % [id, field])
			check(str(a.max_hp) in text and str(a.physical_attack) in text, "Visible scaled panel")
		check("大招" in text and "入场被动" in text, "Preview separates timed skills and panel stage")
		if id == &"ward_patrol": check("至下一大回合结束" in text and "上限 3 次" in text and "群攻也只消耗 1 次" in text and "全未命中或全部穿透时不消耗" in text, "Shared ward duration, cap, scope and hit/pierce conditions are visible")
		var source := encounter.enemy_characters[0].base_stats.max_hp
		preview[encounter.enemy_slots[0]].add_upgrade(StatModifier.create(&"test", &"test", &"max_hp", 999))
		check(encounter.enemy_characters[0].base_stats.max_hp == source, "Preview cannot mutate authored template")
		battle.free()
	check("暂无额外晋升增幅" in INFO.growth_boundary(RunFlowState.STARTER_ROSTER.characters[1], 3), "S states current A boundary")
	ui.queue_free()
	await process_frame
	return true


func buy_opening(ui: Node) -> void:
	for slot in range(ui.flow.shop.offers.size()):
		var quote: Dictionary = ui.flow.shop.quote(slot)
		if quote.is_empty() or int(quote.price) > ui.flow.shop.gold: continue
		ui.shop_view.request_purchase(slot, ui.flow.shop.revision, ui.flow.run_id)
		if not ui.shop_view._pending.is_empty(): ui.shop_view.choose_route(&"A")
		if not ui.flow.shop.owned.is_empty(): return


func shop_and_route() -> bool:
	var ui = SCENE.instantiate()
	root.add_child(ui)
	await process_frame
	ui.start_new_run("public-threat-transaction")
	ui.relic_view._choose(ui.flow, &"soul_lantern", ui.flow.run_id, ui.flow.visit_id)
	var before := snapshot(ui.flow)
	ui.shop_view.threat_requested.emit()
	await process_frame
	check(ui.threat_view.visible and ui.flow.phase == &"shopping", "Shop preview stays in purchasing phase")
	check(not ui.shop_view.visible, "Covered shop cannot take hidden keyboard focus")
	var choices: Array[StringName] = INFO.next_nodes(ui.flow)
	check(not choices.is_empty(), "Future routes available while buying")
	var preferred: StringName = choices.back()
	ui.threat_view._select(choices.find(preferred))
	ui.threat_view.dismiss()
	check(ui.shop_view.visible, "Dismissing restores purchasing controls")
	check(snapshot(ui.flow) == before, "Open, switch and return do not consume state")
	buy_opening(ui)
	check(ui.flow.shop.gold < 50 and not ui.flow.shop.owned.is_empty(), "Real purchase works after returning from preview")
	ui.shop_view.leave_shop()
	check(ui.flow.phase == &"choosing" and ui.selected_id == preferred, "Preview preference retained without locking route")
	ui.confirm_enter()
	check(ui.flow.phase == &"preparing_battle" and ui.flow.current_node_id == preferred, "Player explicitly confirms actual route")
	var encounter: EncounterDefinition = ui.flow.current_encounter()
	check(encounter == ui.battle_view.encounter, "Battle keeps exact previously previewed encounter")
	ui.start_new_run("public-threat-reset")
	check(not ui.threat_view.visible and ui.flow.shop.gold == 50, "New run clears overlay and old route")
	ui.queue_free()
	await process_frame
	return true


func click(control: Control) -> void:
	var position := control.get_global_rect().get_center()
	var move := InputEventMouseMotion.new()
	move.position = position
	root.push_input(move, true)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = position
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)
		await process_frame


func capture(filename: String) -> void:
	if not visual: return
	await RenderingServer.frame_post_draw
	var path := OUTPUT + filename + ".png"
	check(root.get_texture().get_image().save_png(path) == OK, "Native framebuffer saved")
	captures.append(path)


func layouts_and_mouse() -> bool:
	var ui = SCENE.instantiate()
	root.add_child(ui)
	await process_frame
	ui.start_new_run("act-one-0")
	ui.relic_view._choose(ui.flow, &"soul_lantern", ui.flow.run_id, ui.flow.visit_id)
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = size
		await process_frame
		await process_frame
		var bounds := root.get_visible_rect()
		check(bounds.encloses(ui.shop_view._threat.get_global_rect()), "Threat entry fits viewport %s" % size)
		await capture("shop-%dx%d" % [size.x, size.y])
		await click(ui.shop_view._threat)
		check(ui.threat_view.visible, "Mouse opens public threat viewer %s" % size)
		await process_frame
		check(bounds.encloses(ui.threat_view._return.get_global_rect()), "Return is reachable")
		check(bounds.encloses(ui.threat_view._detail.get_global_rect()) and ui.threat_view._detail.size.y > 100, "Scrollable readable skills fit screen")
		await capture("threat-%dx%d" % [size.x, size.y])
		await click(ui.threat_view._return)
		check(not ui.threat_view.visible and ui.flow.phase == &"shopping", "Mouse returns to open shop")
	# Native comparison image for an actual candidate; isolated preview, no adventure victory claim.
	var node: RunMapNode = ui.flow.inspect_node(INFO.next_nodes(ui.flow)[0])
	node.encounter = CANDIDATES.new().for_row(ACT, &"ward_patrol", 10)
	ui._open_threats()
	await capture("ward-skill-detail")
	ui.start_new_run("after-threat-native")
	check(not ui.threat_view.visible, "Restart closes native overlay")
	ui.queue_free()
	await process_frame
	return true
