extends SceneTree
## Six isolated, explicitly supplied UI fixtures; the actual run lives in the adventure check.
const ACT := preload("res://data/run/first_act.tres")
const SCENE := preload("res://scenes/run/adventure.tscn")
const CHAPTER_EVENTS := preload("res://scripts/run/chapter_choice_events.gd")
var OUT := "res://.godot/content-expansion-20261211/event-ui/"
var checks := 0
var failures := 0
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
	root.size = Vector2i(1280, 720)
	visual = "--visual" in OS.get_cmdline_user_args()
	if "--supply-events" in OS.get_cmdline_user_args(): OUT = "res://.godot/supply-choices-20261218/ui/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	create_timer(60).timeout.connect(func() -> void: push_error("Event UI timed out"); quit(1))
	var cases: Array[NeutralEventDefinition] = ACT.events.duplicate()
	if "--chapter-events" in OS.get_cmdline_user_args() or "--supply-events" in OS.get_cmdline_user_args():
		cases = CHAPTER_EVENTS.second_events()
		cases.append_array(CHAPTER_EVENTS.third_events())
	if "--supply-events" in OS.get_cmdline_user_args():
		cases = cases.filter(func(event: NeutralEventDefinition): return event.choice_kind in [&"frontline_loadout", &"final_logistics"])
	for event: NeutralEventDefinition in cases:
		if "--supply-events" in OS.get_cmdline_user_args():
			for option: StringName in [&"focus", &"spread"]:
				if await fixture(event, option) != true: check(false, "Supply UI completes: " + String(event.id))
		elif await fixture(event) != true: check(false, "UI fixture completed: " + String(event.id))
	print("CHOICE_EVENT_UI_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func fixture(event: NeutralEventDefinition, option: StringName = &"") -> bool:
	var ui = SCENE.instantiate()
	ui.campaign_enabled = false
	ui.act = ACT.duplicate()
	if String(event.id).begins_with("second_"): ui.act = load("res://scripts/run/second_act_content.gd").create_act()
	if String(event.id).begins_with("third_"): ui.act = load("res://scripts/run/third_act_content.gd").create_act()
	root.add_child(ui)
	ui.start_new_run("event-ui-" + String(event.id))
	ui.flow.choose_opening_relic(&"war_banner", ui.flow.run_id)
	var bought := false
	for slot in range(ui.flow.shop.offers.size()):
		var quote: Dictionary = ui.flow.shop.quote(slot)
		if not quote.is_empty() and int(quote.price) <= ui.flow.shop.gold:
			bought = ui.flow.buy_character(slot, ui.flow.shop.revision, ui.flow.run_id, &"A" if quote.needs_route else &"")
			if bought: break
	check(bought, "Fixture recruits from its actual opening stock")
	check(ui.flow.close_shop(ui.flow.shop.revision, ui.flow.run_id), "Fixture closes opening shop")
	# Fixed resources make conditional screens available, not evidence of natural acquisition.
	ui.flow.shop.gold = 50
	var catalog: Dictionary = ui.flow.shop.equipment.catalog
	for id: String in catalog:
		var definition: EquipmentDefinition = catalog[id]
		if definition.kind == "static" and definition.shop_allowed and definition.quality == "普通":
			ui.flow.shop.equipment.acquire(id)
			ui.flow.shop.equipment.acquire(id)
			break
	ui.flow.relic_ids.append(&"march_drum")
	if "--chapter-events" in OS.get_cmdline_user_args(): ui.flow.shop.equipment.acquire("R03")
	var single_event: Array[NeutralEventDefinition] = [event]
	ui.act.events = single_event
	ui.flow.unknown_odds = {&"monster": 0.0, &"treasure": 0.0, &"shop": 0.0}
	var node := RunMapNode.new()
	node.id = StringName("event_ui_fixture_" + String(event.id))
	node.map_type = &"unknown"
	node.row = 6
	ui.flow.map.nodes[node.id] = node
	check(ui.flow._open_node(node), "Open fixture " + String(event.id))
	ui._sync()
	await process_frame
	await process_frame
	check(ui.event_view.visible and not ui._map_layout.visible, "Choice screen covers the map")
	check(ui.flow.current_event().id == event.id, "Fixture resolves the requested event")
	var before: Array[Dictionary] = ui.flow.event_choices()
	for offer: Dictionary in before:
		if offer.id != &"leave": continue
		var leave: Button = ui.event_view.find_child("ChooseEvent_leave", true, false)
		check(leave != null and leave.is_visible_in_tree() and leave.get_parent() == ui.event_view._footer
			and root.get_visible_rect().encloses(leave.get_global_rect()), "Leaving stays in the visible footer for " + String(event.id))
	if event.choice_kind in [&"field_reforge", &"last_forge", &"relic_exchange", &"relic_repurposing", &"frontline_loadout", &"final_logistics"]:
		var scroll: ScrollContainer = ui.event_view._scroll
		for child: Control in ui.event_view._items.get_children():
			check(scroll.get_global_rect().grow(1).encloses(child.get_global_rect()), "Compare offers without scrolling in " + String(event.id))
	ui.continue_room()
	check(ui.flow.phase == &"in_room" and ui.flow.event_result_text.is_empty(), "Continue cannot bypass a selection")
	check(not ui.has_node("Equipment"), "Event does not instantiate secondary inventory")
	ui.event_view._relics.get_child(0).pressed.emit()
	await process_frame
	check(ui.get_node("FieldGuide").pinned and not ui.relic_view.visible, "Read a relic in place during event")
	ui.get_node("FieldGuide").dismiss()
	check(ui.flow.event_choices() == before, "Reading relics preserves the offers")
	if event.choice_kind == &"stranded_recruit" and before[0].has("recruit_id"):
		await process_frame
		var portrait: Control = ui.event_view.find_child("ProfessionPortrait",true,false)
		var motion := InputEventMouseMotion.new()
		motion.position = portrait.get_global_rect().get_center()
		motion.global_position = motion.position
		root.push_input(motion,true)
		await create_timer(0.35).timeout
		var guide = ui.get_node("FieldGuide")
		check(guide.card.visible and "普攻" in guide.body.get_parsed_text(), "Inspect fixed event recruit")
		check(ui.flow.event_choices() == before, "Hover cannot change an offer")
	await capture(ui, String(event.id) + "-" + String(option))
	var chosen: Button
	for offer: Dictionary in before:
		if bool(offer.enabled) and (option == &"" or offer.id == option):
			chosen = ui.event_view.find_child("ChooseEvent_" + String(offer.id), true, false)
			break
	check(chosen != null, "An enabled choice is rendered")
	if chosen == null:
		ui.queue_free()
		await process_frame
		return false
	var count_before: int = ui.flow.shop.equipment.instances.size()
	chosen.pressed.emit()
	await process_frame
	await process_frame
	check(not ui.flow.event_result_text.is_empty(), "Button commits a real event choice")
	if option != &"": check(ui.flow.shop.equipment.instances.size() == count_before + (2 if option == &"spread" else 1), "Actual supply button grants correct count")
	check(ui.event_view.find_child("EventResult", true, false) != null, "Actual result is displayed")
	var next: Button = ui.event_view.find_child("ContinueEvent", true, false)
	check(next.visible and next.get_global_rect().end.y <= root.size.y, "Continue fits the viewport")
	await capture(ui, String(event.id) + "-" + String(option) + "-result")
	next.pressed.emit()
	check(ui.flow.phase == &"choosing" and not ui.event_view.visible, "Continue completes the node and hides event screen")
	ui.queue_free()
	await process_frame
	return true


func capture(ui: Control, label: String) -> void:
	if not visual: return
	await create_timer(0.45).timeout
	await RenderingServer.frame_post_draw
	check(ui.get_viewport().get_texture().get_image().save_png(OUT + label + ".png") == OK, "Save " + label)
