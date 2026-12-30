extends SceneTree
## Actual controls with fixed inventory/event fixtures; no natural-run balance claims.
const SCENE := preload("res://scenes/run/adventure.tscn")
const ACT := preload("res://data/run/first_act.tres")
const MOTION := preload("res://scripts/ui/paper_motion.gd")
const OUT := "res://.godot/market-20261226/"
var failures := 0
var checks := 0
var visual := false

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func settle() -> void:
	for i in 5: await process_frame

func capture(label: String) -> void:
	await settle()
	if not visual: return
	await create_timer(0.48).timeout
	# A hidden test window can stop swapping frames while the UI remains active.
	RenderingServer.force_draw(false)
	check(root.get_texture().get_image().save_png(OUT + label + ".png") == OK, "Screenshot " + label)

func hover(control: Control) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = control.get_global_rect().get_center()
	motion.global_position = motion.position
	root.push_input(motion, true)
	await create_timer(0.32).timeout
	await settle()

func click(control: Control) -> void:
	check(control != null and control.is_visible_in_tree(), "Click target visible")
	if control == null: return
	var point := control.get_global_rect().get_center()
	if control.get_viewport() != root:
		point += Vector2((control.get_viewport() as Window).position)
	check(Rect2(Vector2.ZERO, Vector2(root.size)).has_point(point), "Click target on screen: " + control.name)
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		root.push_input(event, true)
	await settle()

func button_in(parent: Node, title: String) -> Button:
	for node in parent.find_children("*", "Button", true, false):
		if node.text == title or node.accessibility_name == title: return node
	return null

func reveal(scroll: ScrollContainer, control: Control) -> void:
	scroll.ensure_control_visible(control)
	await settle()

func check_motion() -> void:
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	var row := HBoxContainer.new()
	root.add_child(row)
	var button := Button.new()
	button.custom_minimum_size = Vector2(140, 44)
	row.add_child(button)
	MOTION.button(button)
	await settle()
	var bounds := button.get_global_rect()
	MOTION.enter(button, Vector2(0, 20), 0.5)
	MOTION.enter(button, Vector2(8, 0))
	check(button.offset_transform_position == Vector2(8, 0) and button.modulate.a < 1.0, "Fresh entrance interrupts delayed animation")
	check(button.offset_transform_visual_only and button.get_global_rect() == bounds, "Entrance preserves real hit box")
	var calls := [0]
	button.pressed.connect(func(): calls[0] += 1)
	await click(button)
	check(calls[0] == 1, "A moving button accepts exactly one click")
	MOTION.accent(button)
	MOTION.accent(button)
	var target := Button.new()
	row.add_child(target)
	MOTION.transfer(row, preload("res://art/ui/paper/equipment_slot.png"), Vector2.ZERO, target)
	var token := row.get_node_or_null("TransferToken") as Control
	check(token != null and token.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Moving art cannot steal a drop")
	target.queue_free()
	await create_timer(0.56).timeout
	check(not is_instance_valid(token), "Rebuilt slot does not leave orphan art")
	check(button.modulate.a == 1.0 and button.offset_transform_position.is_zero_approx() and button.offset_transform_scale.is_equal_approx(Vector2.ONE), "Effects settle at neutral values")
	check(button.get_global_rect() == bounds, "Transient token does not change layout")
	row.queue_free()
	await settle()

func run() -> void:
	root.gui_embed_subwindows = true
	visual = "--visual" in OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	create_timer(90).timeout.connect(func() -> void: push_error("Paper screens timed out"); quit(1))
	await check_motion()
	for dimensions in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = dimensions
		root.content_scale_size = dimensions
		var suffix := "-%d" % dimensions.x
		var ui = SCENE.instantiate()
		ui.campaign_enabled = false
		ui.act = ACT.duplicate()
		root.add_child(ui)
		ui.start_new_run("paper-pages-20261225")
		await capture("relic-choice" + suffix)
		var cards: GridContainer = ui.relic_view._items
		check(cards.columns == 3 and cards.get_child_count() == 3, "All opening relics shown side by side")
		check(cards.get_parent().get_v_scroll_bar().max_value <= cards.get_parent().size.y + 1, "Opening choices fit without scrolling")
		var opening: Button = ui.relic_view.find_child("Choose_*", true, false)
		await click(opening)
		check(ui.flow.phase == &"shopping" and ui.shop_view.visible, "Opening choice reaches shop")
		if ui.flow.phase != &"shopping":
			quit(1)
			return
		await capture("shop" + suffix)
		var quote: Dictionary = ui.flow.shop.quote(0)
		var gold: int = ui.flow.shop.gold
		await click(ui.shop_view._buttons[0])
		check(ui.flow.shop.gold == gold - int(quote.price), "Real shop button charges exactly once")
		check(ui.flow.shop.owned.has(int(quote.index)), "Actual purchase recruits offered character")
		var guide = ui.get_node("FieldGuide")
		var party_card: Node
		for card in ui.shop_view._team.get_children():
			if card.has_meta("party_owner"):
				party_card = card
				break
		await hover(party_card.get_child(1))
		check(guide.card.visible and guide.icon.texture != null and "普攻" in guide.body.get_parsed_text(), "Owned portrait shows skills on hover")
		# Fixed stock only makes all existing quality shells observable.
		ui.flow.shop.equipment_offers.assign(["C01", "R07", "G03"])
		ui.shop_view.sync()
		await settle()
		# Equipment and recruitment now share the same viewport.
		await capture("shop-equipment" + suffix)
		var buy := button_in(ui.shop_view._equipment_cards.get_child(0), "购买 12 金币")
		check(buy != null and buy.icon != null,"Equipment price uses the shared coin icon")
		buy.grab_focus()
		var item: EquipmentDefinition = ui.flow.shop.equipment.catalog["C01"]
		await hover(buy)
		check(guide.card.visible and item.display_name in guide.heading.text and item.describe().replace(" · ","\n") in guide.body.get_parsed_text(), "Equipment can be read in full before purchase")
		gold = ui.flow.shop.gold
		await click(buy)
		check(ui.flow.shop.gold == gold - 12 and ui.flow.shop.equipment.instances.size() == 1, "Equipment button buys once")
		var inv: EquipmentInventory = ui.flow.shop.equipment
		var purchased: int = inv.instances.keys()[0]
		inv.acquire("R07")
		inv.acquire("G03")
		var before_visit: int = ui.flow.visit_id
		ui.shop_view.sync()
		await settle()
		await click(ui.shop_view._bag.get_child(0))
		var owner: Node
		for card in ui.shop_view._team.get_children():
			if card.has_meta("party_owner"):
				owner = card
				break
		await click(owner.get_child(0).get_child(0))
		check(inv.instances[purchased].owner == int(quote.index) and inv.instances[purchased].slot == 0, "Direct purchase to equipment slot")
		check(ui.flow.visit_id == before_visit and not ui.has_node("Equipment"), "Inline equipment never leaves the room")
		for card in ui.shop_view._team.get_children():
			if card.get_meta("party_owner",-1) == int(quote.index):
				await hover(card.get_child(0).get_child(0))
				break
		check(guide.heading.text == item.display_name and guide.card.visible, "Equipped item has hover detail")
		await capture("inline-gear" + suffix)
		await click(ui.shop_view._relics.get_child(0))
		await capture("relic-owned" + suffix)
		check(guide.pinned and ui.shop_view.visible and not ui.relic_view.visible, "Owned relic stays on shop")
		guide.dismiss()
		check(not ui.shop_view.has_signal("threat_requested"), "Shop no longer opens the threat report")
		await click(ui.shop_view._leave)
		check(ui.flow.phase == &"choosing", "Shop leaves to actual map")
		await capture("map" + suffix)
		ui.select_node(ui.flow.get_available_nodes()[0])
		ui.map_ui.show_formation(ui.selected_id)
		await capture("map-details" + suffix)
		ui.map_ui.formation_popup.hide()
		# Exercise existing chest settlement and event choices through real buttons.
		var chest := RunMapNode.new()
		chest.id = &"paper_chest_fixture"
		chest.map_type = &"treasure"
		chest.row = 6
		ui.flow.map.nodes[chest.id] = chest
		check(ui.flow._open_node(chest), "Open reward fixture")
		ui._sync()
		await capture("reward" + suffix)
		check(ui._continue.get_viewport().size.y <= 320, "Short reward popup fits content")
		gold = ui.flow.shop.gold
		var reward: int = ui.flow.room_gold_reward()
		var presses := [0]
		ui._continue.pressed.connect(func() -> void: presses[0] += 1, CONNECT_ONE_SHOT)
		await click(ui._continue)
		check(presses[0] == 1, "Embedded reward button receives one click")
		check(ui.flow.shop.gold == gold + reward, "Reward confirm pays exactly once")
		var chosen_event: NeutralEventDefinition
		for event: NeutralEventDefinition in ui.act.events:
			if event.choice_kind != &"":
				chosen_event = event
				break
		check(chosen_event != null, "Existing choice event available")
		ui.act.events.assign([chosen_event])
		ui.flow.unknown_odds = {&"monster": 0.0, &"treasure": 0.0, &"shop": 0.0}
		var node := RunMapNode.new()
		node.id = &"paper_event_fixture"
		node.map_type = &"unknown"
		node.row = 6
		ui.flow.map.nodes[node.id] = node
		check(ui.flow._open_node(node), "Open event fixture")
		ui._sync()
		await capture("event" + suffix)
		var event_row: Control = ui.event_view._relics
		check(event_row.global_position.y >= ui.event_view._title.get_global_rect().end.y and event_row.get_global_rect().end.y <= ui.event_view._scroll.global_position.y, "Event relics between title and offers")
		var option: Button
		for candidate in ui.event_view.find_children("ChooseEvent_*", "Button", true, false):
			if not candidate.disabled:
				option = candidate
				break
		await reveal(ui.event_view._scroll, option)
		await click(option)
		check(not ui.flow.event_result_text.is_empty(), "Choice commits actual event")
		await capture("event-result" + suffix)
		await click(ui.event_view._continue_button)
		check(ui.flow.phase == &"choosing" and not ui.event_view.visible, "Event returns to map")
		ui.queue_free()
		await settle()
	print("OTHER_PAPER_UI: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
