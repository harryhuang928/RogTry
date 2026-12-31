extends SceneTree
## Route gestures and purchases up to the actual start of combat.
const INFO := preload("res://scripts/run/public_threat_info.gd")
const SCENE := preload("res://scenes/run/adventure.tscn")
const CANDIDATES := preload("res://scripts/run/first_act_enemy_candidates.gd")
const ACT := preload("res://data/run/first_act.tres")
const OUTPUT := "res://.godot/route-shop-1229/"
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
	for test in ["privacy", "panels", "shop_and_route", "layouts_and_mouse", "between_rooms"]:
		if await call(test) != true: check(false, test + " completed")
	var report := {"checks": checks, "failures": failures, "visual": visual, "captures": captures, "engine": Engine.get_version_info()}
	var file := FileAccess.open(OUTPUT + ("native.json" if visual else "headless.json"), FileAccess.WRITE)
	check(file != null, "Report writable")
	if file != null: file.store_string(JSON.stringify(report, "\t"))
	print("PUBLIC_THREAT_TESTS: 5 cases, %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func snapshot(flow: RunFlowState) -> String:
	var nodes := {}
	for id in flow.map.nodes:
		var node: RunMapNode = flow.map.nodes[id]
		nodes[id] = [node.map_type, node.resolved_type, node.encounter.id if node.encounter != null else &"", node.resolved_encounter.id if node.resolved_encounter != null else &""]
	return var_to_str([flow.phase, flow.current_node_id, flow.visit_history, flow.completed_nodes,
		flow.unknown_odds, flow._unknown_rng.state, flow._events_rng.state,
		flow.shop.revision, shelves(flow), nodes])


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
	check("共御" in INFO.describe_node(flow, hidden.id), "Revealed combat shows actual skill")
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
	var growth := INFO.growth_boundary(RunFlowState.STARTER_ROSTER.characters[1], 3)
	check("+15%" in growth and "+12%" in growth and "×1.10" in growth, "S shows actual health, attack and skill scaling")
	ui.queue_free()
	await process_frame
	return true


func settle() -> void:
	for _frame in 5: await process_frame


func pointer(point: Vector2, pressed: bool, button: int = MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = button
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed and button == MOUSE_BUTTON_LEFT else 0
	event.pressed = pressed
	root.push_input(event, true)


func tap(point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.position = point
	event.index = 0
	event.pressed = pressed
	root.push_input(event, true)
	await process_frame


func click(control: Control, button: int = MOUSE_BUTTON_LEFT) -> void:
	await settle()
	check(control.is_visible_in_tree(), "Visible input target " + String(control.name))
	var point := control.get_global_rect().get_center()
	if control.get_viewport() != root: point += Vector2((control.get_viewport() as Window).position)
	var move := InputEventMouseMotion.new()
	move.position = point
	move.global_position = point
	root.push_input(move, true)
	pointer(point, true, button)
	pointer(point, false, button)
	await settle()


func capture(filename: String) -> void:
	if not visual: return
	await create_timer(0.35).timeout
	RenderingServer.force_draw(false)
	var path := OUTPUT + filename + ".png"
	check(root.get_texture().get_image().save_png(path) == OK, "Native framebuffer saved")
	captures.append(path)


func opening():
	var ui = SCENE.instantiate()
	root.add_child(ui)
	ui.start_new_run("map-ui-20261216")
	ui.relic_view._choose(ui.flow, &"war_banner", ui.flow.run_id, ui.flow.visit_id)
	await settle()
	check(ui.flow.phase == &"shopping" and not ui.shop_view.has_signal("threat_requested") and ui.find_child("ViewThreats", true, false) == null, "Opening shop has no threat entry")
	await click(ui.shop_view.find_child("Buy0", true, false))
	check(ui.flow.shop.owned.size() == 1, "Opening purchase registers")
	return ui


func shelves(flow: RunFlowState) -> String:
	var shop := flow.shop
	var workshop := flow.workshop
	var supplies := [] if workshop == null else [workshop.supplies, workshop.stamps, workshop.bounty, workshop.first_elite]
	return var_to_str([shop.offers, shop.equipment_offers, shop.locked, shop.equipment_locked, shop.gold,
		shop.stock, shop.refresh_count, shop.refresh_cost(), shop.transactions, shop.owned,
		shop._rng.state, shop._equipment_rng.state if shop._equipment_rng != null else null,
		supplies, shop.equipment.revision, shop.equipment.snapshot()])


func shop_and_route() -> bool:
	var ui = await opening()
	var flow: RunFlowState = ui.flow
	var shop := flow.shop
	var first: int = shop.owned.keys()[0]
	check(flow.workshop != null and shop._equipment_rng == null and shop.equipment_offers.is_empty(), "Campaign uses workshop supplies without an equipment shelf")
	check(not flow.buy_equipment(0, shop.revision, flow.run_id) and not flow.lock_equipment_slot(0, shop.revision, flow.run_id), "Direct equipment sales and locks are unavailable")
	var kept := shop.offers[1].duplicate(true)
	var after_refresh := shop.gold - shop.refresh_cost()
	await click(ui.shop_view.find_child("Lock1", true, false))
	await click(ui.shop_view._refresh)
	check(not kept.is_empty() and shop.locked == [1] and shop.offers[1] == kept, "Refresh preserves the exact locked card")
	check(shop.refresh_count == 1 and shop.gold == after_refresh and flow.workshop.supplies == 1, "One paid refresh spends only the quoted gold")
	var stored := shelves(flow)
	var stale := shop.revision
	await click(ui.shop_view._leave)
	var preferred: StringName = flow.get_available_nodes().back()
	ui.select_node(preferred)
	var entry_id := flow.visit_id
	await click(ui.map_ui.shop_button)
	check(ui.shop_view.visible and flow.phase == &"shopping" and not ui._map_view.is_processing_input(), "Mouse reopens the shop from the map")
	check(not flow.refresh_shop(stale, flow.run_id) and shelves(flow) == stored, "Map revisit preserves RNG, supplies, locks, vacancies, gold, price and rejects stale callbacks")
	check(ui.shop_view._leave.text == "返回地图", "Map return destination explicit")
	var prior_gold := shop.gold
	await click(ui.shop_view.find_child("Buy1", true, false))
	if not ui.shop_view._pending.is_empty(): ui.shop_view.choose_route(&"A")
	ui.shop_view._close_panel()
	check(shop.gold == prior_gold - 15 and shop.offers[1].is_empty(), "Player spends in map shop once")
	stored = shelves(flow)
	await click(ui.shop_view._leave)
	check(flow.phase == &"choosing" and ui.selected_id == preferred and flow.visit_id == entry_id, "Shop returns to the same map selection")
	await click(ui._map_view._buttons[preferred])
	if ui.battle_view == null:
		check(false, "Reachable node opens preparation")
		ui.queue_free()
		return false
	var battle = ui.battle_view
	var original := flow.current_encounter()
	var seed_value := flow.battle_seed()
	var visit := flow.visit_id
	var history := flow.visit_history.duplicate(true)
	check(battle.switch_formation("阶梯阵") and battle.place_character(first, 9), "Player edits formation before buying")
	await click(battle.formation_ui.shop_button)
	check(flow.phase == &"shopping" and ui.shop_view.visible and not battle.is_visible_in_tree(), "Preparation shop hides battle inputs")
	check(ui.shop_view._leave.text == "返回出战准备" and shelves(flow) == stored, "Preparation continues same shelves and price")
	battle.start_battle()
	check(battle.mode == &"formation" and not flow.begin_battle(), "Cannot start a hidden preparation")
	# Fixed stock for a promotion and a new recruit. Use the real opening supply for gear.
	shop.gold = 100
	var newcomer := -1
	for card in shop.stock:
		if int(card.grade) != 0: continue
		if int(card.index) == first: shop.offers[0] = card.duplicate()
		elif not shop.owned.has(int(card.index)) and newcomer == -1 and shop._roster.characters[int(card.index)].profession != CharacterDefinition.Profession.SPIRIT_MEDIUM:
			newcomer = int(card.index)
			shop.offers[1] = card.duplicate()
	ui.shop_view.sync()
	await click(ui.shop_view.find_child("Buy0", true, false))
	if not ui.shop_view._pending.is_empty(): ui.shop_view.choose_route(&"A")
	ui.shop_view._close_panel()
	await click(ui.shop_view.find_child("Buy1", true, false))
	var gold_before_claim := shop.gold
	ui.shop_view.gear.open_box()
	await settle()
	var page = ui.shop_view.gear._guide
	await click(page.find_child("Pick_C01", true, false))
	await click(page.find_child("WorkshopConfirm", true, false))
	check(flow.workshop.supplies == 0 and shop.gold == gold_before_claim, "Workshop spends the opening supply without charging gold")
	check(shop.owned[first].grade == 1 and shop.owned.has(newcomer) and shop.equipment.instances.size() == 1, "Promotion, recruitment and equipment are available before combat")
	if shop.equipment.instances.is_empty(): return false
	var uid: int = shop.equipment.instances.keys()[0]
	check(shop.equipment.instances[uid].definition == "C01", "Workshop delivers the selected part")
	check(flow.move_equipment(uid, first, 0, shop.equipment.revision, flow.run_id), "Equip before leaving shop")
	stored = shelves(flow)
	await click(ui.shop_view._leave)
	check(ui.battle_view == battle and flow.phase == &"preparing_battle" and battle.is_visible_in_tree() and not ui.shop_view.visible, "Return to same preparation instance")
	check(flow.visit_id == visit and flow.visit_history == history and flow.current_encounter() == original and flow.battle_seed() == seed_value, "Reopening neither resolves nor rerolls the room")
	check(battle.formation.display_name == "阶梯阵" and battle.placements.get(9) == first and battle.placements.size() == 2 and newcomer in battle.placements.values(), "Manual slots preserved, only new recruit fills a vacancy")
	check(battle.promotions == shop.owned and battle.available_roster == shop.owned.keys() and battle._room_context.equipment_snapshot == shop.equipment.snapshot(), "Preview uses new ownership, promotion and equipment")
	await capture("preparation-after-shopping")
	await click(battle.formation_ui.shop_button)
	check(ui.shop_view.visible and flow.phase == &"shopping" and shelves(flow) == stored, "Second visit cannot refill a sold item, recover spent supplies or reroll")
	var purchase_version := shop.revision
	check(not shop.quote(2).is_empty(), "Keep a live character offer for the stale purchase check")
	await click(ui.shop_view._leave)
	check(flow.phase == &"preparing_battle" and not battle._start_button.disabled, "Second return allows starting")
	await click(battle._start_button)
	check(flow.phase == &"battling" and battle.mode == &"battle" and not battle.formation_ui.shop_button.is_visible_in_tree(), "Combat starts and locks the market")
	ui.open_shop()
	check(not ui.shop_view.visible and not flow.reopen_shop(flow.run_id, visit) and not flow.refresh_shop(shop.revision, flow.run_id), "Combat refuses reopen and paid refresh")
	check(not flow.buy_character(2, purchase_version, flow.run_id), "Combat rejects a purchase from the previous shop view")
	check(not flow.workshop_action("claim", ["C01"], flow.run_id, visit, shop.revision, shop.equipment.revision) and shelves(flow) == stored, "Combat refuses workshop actions and preserves all inventory")
	battle._timer.stop()
	for step in 2500:
		if battle.mode != &"battle": break
		battle._advance_battle()
	check(flow.phase == &"awaiting_result" and not flow.can_reopen_shop(), "New snapshots accepted by combat result validation")
	if battle._frozen_result == null:
		ui.queue_free()
		await settle()
		return false
	check(battle._frozen_result.available_roster == shop.owned.keys() and battle._frozen_result.equipment_snapshot == shop.equipment.snapshot(), "Result includes pre-combat purchases")
	battle.return_to_formation()
	await settle()
	if flow.phase == &"imprinting":
		check(ui.imprint_view.visible and not ui.shop_view.visible and not flow.can_reopen_shop(),"Mark pauses the shop")
		var target: Array = flow.workshop.pending_targets.front()
		await click(ui.imprint_view.find_child("Imprint_%d_%s"%target,true,false))
		await click(ui.imprint_view._confirm)
	check(flow.phase == &"shopping" and flow.shop_reason == &"battle" and ui.shop_view.visible and shop.refresh_count == 0, "Victory automatically opens a new shop")
	stored = shelves(flow)
	await click(ui.shop_view._leave)
	await click(ui.map_ui.shop_button)
	check(ui.shop_view.visible and shelves(flow) == stored, "Post-victory shop reopens without another reward or draw")
	ui.start_new_run("new-route")
	check(not ui.shop_view.visible and ui.battle_view == null and not flow.can_reopen_shop(), "Restart discards the suspended visit")
	ui.queue_free()
	await settle()
	return true


func layouts_and_mouse() -> bool:
	var ui = await opening()
	await click(ui.shop_view._leave)
	var flow: RunFlowState = ui.flow
	var map_ui = ui.map_ui
	var preview = map_ui.preview
	var target := flow.inspect_node(flow.get_available_nodes().front())
	var button: Button = ui._map_view._buttons[target.id]
	check(ui._map_scroll.scroll_horizontal == 0, "First map entry keeps current flag fully visible")
	var before := snapshot(flow)
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = size
		root.content_scale_size = size
		await settle()
		await click(button, MOUSE_BUTTON_RIGHT)
		check(map_ui.formation_popup.visible and preview.grid.visible and preview.grid.get_child_count() == 9, "Right click shows 3x3 formation")
		check(snapshot(flow) == before, "Right click is read-only")
		var party := target.encounter.create_party()
		for i in 9:
			var slot: int = [1,4,7,2,5,8,3,6,9][i]
			var cell: Control = preview.grid.get_child(i)
			check(cell.name == "Slot%d" % slot and (cell.get_child_count() > 0) == party.has(slot), "Preview uses exact enemy orientation and occupancy")
			if party.has(slot):
				check(cell.get_child(0).texture != null and party[slot].display_name in cell.get_child(1).text and cell.has_meta(&"inspection_source"), "Enemy portrait opens public attributes")
		check(preview.details.is_visible_in_tree() and not preview.details.text.is_empty() and "首轮推演" not in preview.details.text, "Only public modifiers and rules beside the formation")
		check(root.get_visible_rect().encloses(Rect2(Vector2(map_ui.formation_popup.position), Vector2(map_ui.formation_popup.size))), "Popup fits the viewport")
		await capture("lineup-%d" % size.x)
		await click(preview.close_button)
		await settle()
		check(not map_ui.formation_popup.visible and ui.selected_id == target.id and ui._map_view.is_processing_input(), "Return keeps selection and restores map gestures")
		await capture("map-%d" % size.x)
	var point := button.get_global_rect().get_center()
	pointer(point, true)
	check(ui._map_view._held_id == target.id, "Map owns the press before hold")
	await create_timer(0.65).timeout
	check(map_ui.formation_popup.visible, "Left hold previews before release")
	pointer(point, false)
	await settle()
	check(map_ui.formation_popup.visible and snapshot(flow) == before, "Hold release leaves preview open and does not enter")
	map_ui.formation_popup.hide()
	await settle()
	await tap(point, true)
	await create_timer(0.65).timeout
	await tap(point, false)
	check(map_ui.formation_popup.visible and snapshot(flow) == before, "Touch long press previews without selecting a route")
	map_ui.formation_popup.hide()
	await settle()
	await tap(point, true)
	var drag := InputEventScreenDrag.new()
	drag.position = point - Vector2(125, 0)
	root.push_input(drag, true)
	await create_timer(0.65).timeout
	await tap(drag.position, false)
	check(not map_ui.formation_popup.visible and snapshot(flow) == before and ui._map_scroll.scroll_horizontal > 0, "Touch pan cancels hold")
	map_ui.recenter()
	await settle()
	var unreachable: RunMapNode
	for node: RunMapNode in flow.map.nodes.values():
		if node.row == 2:
			unreachable = node
			break
	var far: Button = ui._map_view._buttons[unreachable.id]
	await click(far, MOUSE_BUTTON_RIGHT)
	var far_point := far.get_global_rect().get_center()
	pointer(far_point, true)
	await create_timer(0.65).timeout
	pointer(far_point, false)
	check(not map_ui.formation_popup.visible and snapshot(flow) == before, "Right click and hold on unreachable nodes reveal nothing")
	# Keep an actual encounter in the private field so accidental disclosure is detectable.
	var original_type := target.map_type
	for kind: StringName in [&"unknown", &"event", &"treasure"]:
		target.map_type = kind
		button.kind = kind
		ui._sync()
		before = snapshot(flow)
		await click(button, MOUSE_BUTTON_RIGHT)
		check(map_ui.formation_popup.visible and preview.title.text == "不可知" and preview.unknown.visible and not preview.grid.visible and preview.grid.get_child_count() == 0, "Only unknown marker for " + String(kind))
		check(preview.details.text.is_empty() and preview.marks.get_child_count()==0, "No stale information about the previous enemy")
		check(target.resolved_type == &"" and snapshot(flow) == before, "Hidden preview does not resolve a room")
		check(not map_ui.toast.visible, "No stale route toast behind preview")
		if kind == &"treasure": await capture("unknown")
		map_ui.formation_popup.hide()
		await settle()
	target.map_type = original_type
	button.kind = original_type
	ui._sync()
	await settle()
	point = button.get_global_rect().get_center()
	await tap(point, true)
	await tap(point, false)
	await settle()
	check(flow.phase == &"preparing_battle" and flow.current_node_id == target.id, "Short touch enters the selected node")
	if ui.battle_view != null:
		await capture("preparation-1920")
		await click(ui.battle_view.formation_ui.shop_button)
		check(ui.shop_view.visible and not ui.battle_view.is_visible_in_tree(), "Native shop button at 1920")
		await capture("reopened-1920")
		ui.start_new_run("after-shop")
		check(ui.battle_view == null and not ui.shop_view.visible, "Restart from reopened shop resets battle")
	ui.queue_free()
	await settle()
	return true


func between_rooms() -> bool:
	# Place a chest and a recruit event on real adjacent nodes, without mutating the shared act.
	var flow := RunFlowState.new()
	var act := ACT.duplicate() as ActDefinition
	if not flow.start_run(act, "revisit-after-chest"): return false
	flow.choose_opening_relic(&"war_banner", flow.run_id)
	var shop := flow.shop
	check(flow.buy_character(0, shop.revision, flow.run_id), "Initial recruitment before reward rooms")
	check(flow.close_shop(shop.revision, flow.run_id), "Leave for chest")
	var chest := flow.inspect_node(flow.get_available_nodes()[0])
	chest.map_type = &"treasure"
	check(flow.enter_node(chest.id) and flow.phase == &"in_room", "Chest opens normally")
	var reward := flow.room_gold_reward()
	var before := shop.gold
	check(reward > 0 and flow.reopen_shop(flow.run_id, flow.visit_id), "Returning to map while chest pending permits shopping")
	check(flow.close_shop(shop.revision, flow.run_id) and flow.phase == &"in_room" and shop.gold == before, "Shopping never claims a pending chest")
	check(flow.complete_room(flow.make_result(&"completed")) and shop.gold == before + reward, "Chest reward granted once")
	check(flow.reopen_shop(flow.run_id, flow.visit_id) and flow.refresh_shop(shop.revision, flow.run_id), "Can spend immediately after a chest")
	check(shop.gold == before + reward - int(shop.rules.refresh_base_cost), "Only the paid refresh changes chest balance")
	flow.close_shop(shop.revision, flow.run_id)
	var event := flow.inspect_node(flow.get_available_nodes()[0])
	event.map_type = &"unknown"
	act.events.assign([preload("res://data/run/choice_events/stranded_recruit.tres")])
	flow.unknown_odds = {&"monster": 0.0, &"treasure": 0.0, &"shop": 0.0}
	if not flow.enter_node(event.id) or flow._event_choices == null: return false
	check(not flow.can_reopen_shop(), "Cannot shop over an unresolved event choice")
	var physical: Dictionary = flow._event_choices.proposals[0].card
	shop.offers[0] = physical.duplicate()
	check(flow.choose_event(&"recruit", flow.run_id, flow.visit_id), "Event can recruit from suspended supply")
	check(flow.complete_room(flow.make_result(&"completed")), "Event receipt settles once")
	check(flow.reopen_shop(flow.run_id, flow.visit_id), "Shop immediately accessible after event")
	check(shop.refresh_count == 1 and shop.offers[0].is_empty() and shop.quote(0).is_empty(), "Sold physical card removed without free refresh")
	return true
