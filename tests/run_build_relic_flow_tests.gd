extends SceneTree
## Explicit asset / victory fixtures for acquisition and UI, never a natural playthrough.
const FIRST := preload("res://data/run/first_act.tres")
const SECOND := preload("res://scripts/run/second_act_content.gd")
const SCENE := preload("res://scenes/run/adventure.tscn")
const CATALOG := preload("res://scripts/relics/relic_catalog.gd")
const NEW: Array[StringName] = [&"crit_sigil", &"guard_clasp", &"cleave_mark", &"binding_seal", &"followthrough_badge", &"ward_pact"]
const OUT := "res://.godot/build-relics-20261214/flow/"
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
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	create_timer(90).timeout.connect(func() -> void: push_error("Relic flow timed out"); quit(1))
	for id in NEW:
		if await fixture(id) != true: check(false, "Fixture finished: " + String(id))
	print("BUILD_RELIC_FLOW_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func capture(ui: Control, label: String) -> void:
	if not visual: return
	await process_frame
	await RenderingServer.frame_post_draw
	check(ui.get_viewport().get_texture().get_image().save_png(OUT + label + ".png") == OK, "Capture " + label)

func fixture(id: StringName) -> bool:
	var ui = SCENE.instantiate()
	ui.campaign_enabled = false
	var common := CATALOG.quality_of(id) == &"common"
	ui.act = FIRST.duplicate(true) if common else SECOND.create_act()
	root.add_child(ui)
	ui.start_new_run("build-relic-fixture-" + String(id))
	var flow: RunFlowState = ui.flow
	check(flow.choose_opening_relic(&"war_banner", flow.run_id), "Choose opening")
	var bought := false
	for slot in range(flow.shop.offers.size()):
		var quote := flow.shop.quote(slot)
		if not quote.is_empty() and int(quote.grade) == 0:
			bought = flow.buy_character(slot, flow.shop.revision, flow.run_id)
			if bought: break
	check(bought and flow.close_shop(flow.shop.revision, flow.run_id), "Recruit and close shop")
	ui.relic_view.hide()
	# Own every other run relic to isolate the one remaining eligible reward.
	flow.relic_ids.assign([&"war_banner"])
	flow.relic_ids.append_array(CATALOG.run_ids())
	flow.relic_ids.erase(id)
	var node := RunMapNode.new()
	node.id = &"isolated_relic_reward"
	node.row = flow.act.treasure_row if common else 5
	node.map_type = &"treasure" if common else &"elite"
	if not common: node.encounter = flow.act.elite_encounters[0]
	flow.map.nodes[node.id] = node
	check(flow._open_node(node), "Open eligible reward source")
	if not common: check(flow.begin_battle(), "Begin isolated elite result fixture")
	var result := flow.make_result(&"completed" if common else &"victory")
	if not common: check(flow.await_result(result), "Freeze injected victory for transaction only")
	check(flow.complete_room(result), "Commit reward")
	check(flow.last_relic_reward == id and flow.relic_ids.count(id) == 1, "Acquire new relic through room reward")
	var gold_after := flow.shop.gold
	check(not flow.complete_room(result) and flow.relic_ids.count(id) == 1 and flow.shop.gold == gold_after, "Cannot repeat reward")
	var order := flow.relic_ids.duplicate()
	ui._sync()
	await process_frame
	await process_frame
	check(not ui.relic_view.visible, "A reward does not force the inventory open")
	var strip: Control = ui.shop_view._relics if ui.shop_view.visible else ui._relic_button
	var icon: Button = strip.get_node(String(id))
	check(icon.is_visible_in_tree(), "New reward visible in strip")
	icon.pressed.emit()
	await process_frame
	await process_frame
	var guide = ui.get_node("FieldGuide")
	check(not ui.relic_view.visible and guide.pinned and guide.source == icon, "Icon pins a note in place")
	check(guide.heading.text == CATALOG.name_of(id) and guide.body.get_parsed_text() == CATALOG.description_of(id).replace("；","。"), "Exact reward effect in note")
	check(icon.get_meta("quality_tier") == CATALOG.QUALITIES.find(CATALOG.quality_of(id)) and CATALOG.quality_name(id) in guide.caption.text, "Frame and caption show quality")
	check(guide.card.get_global_rect().end.y <= root.size.y, "Description fits screen")
	check(flow.relic_ids == order, "Viewing never reorders owned state")
	await capture(ui, String(id) + "-reward")
	guide.dismiss()
	if flow.shop.is_open: check(flow.close_shop(flow.shop.revision, flow.run_id), "Close elite shop")
	# Same explicit ownership fixture isolates the new relic as the only exchange target.
	flow.relic_ids.erase(id)
	flow.shop.gold = 50
	var exchange: NeutralEventDefinition
	for event: NeutralEventDefinition in FIRST.events:
		if event.choice_kind == &"relic_exchange": exchange = event
	flow.act.events.assign([exchange])
	flow.unknown_odds = {&"monster": 0.0, &"treasure": 0.0, &"shop": 0.0}
	var event_node := RunMapNode.new()
	event_node.id = &"isolated_relic_exchange"
	event_node.row = 6
	event_node.map_type = &"unknown"
	flow.map.nodes[event_node.id] = event_node
	check(flow._open_node(event_node), "Open relic exchange")
	ui._sync()
	await process_frame
	await process_frame
	var proposal: Dictionary = flow._event_choices.proposals[0].duplicate(true)
	check(proposal.kind == &"relic" and proposal.new_relic == id, "Exchange exposes new relic")
	check(CATALOG.QUALITIES.find(CATALOG.quality_of(proposal.old_relic)) >= CATALOG.QUALITIES.find(CATALOG.quality_of(id)), "Exchange respects quality")
	check(proposal.description.contains(CATALOG.description_of(id)) and proposal.description.contains(CATALOG.display_name_of(id)), "Exchange describes exact reward")
	await capture(ui, String(id) + "-exchange")
	var button: Button = ui.event_view.find_child("ChooseEvent_exchange", true, false)
	check(button != null and not button.disabled, "Actual exchange button enabled")
	if button == null: return false
	button.pressed.emit()
	check(id in flow.relic_ids and proposal.old_relic not in flow.relic_ids and flow.shop.gold == 50 - int(proposal.cost), "Button commits exact exchange")
	check(flow.event_result_text.contains(CATALOG.display_name_of(id)), "Result includes quality")
	check(not flow.choose_event(&"exchange", flow.run_id, flow.visit_id), "Exchange commits once")
	var context := flow.make_result(&"completed")
	check(context.relic_ids == flow.relic_ids and id in context.relic_ids, "Next room receives current relics")
	ui.start_new_run("reset-build-relic")
	check(flow.relic_ids.is_empty(), "New run clears all new relics")
	ui.queue_free()
	await process_frame
	return true
