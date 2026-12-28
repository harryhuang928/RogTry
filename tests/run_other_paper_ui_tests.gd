extends SceneTree
## Actual controls with fixed inventory/event fixtures; no natural-run balance claims.
const SCENE := preload("res://scenes/run/adventure.tscn")
const ACT := preload("res://data/run/first_act.tres")
const OUT := "res://.godot/other-paper-ui-20261225/"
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
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(OUT + label + ".png") == OK, "Screenshot " + label)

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
		if node.text == title: return node
	return null

func reveal(scroll: ScrollContainer, control: Control) -> void:
	scroll.ensure_control_visible(control)
	await settle()

func run() -> void:
	root.gui_embed_subwindows = true
	visual = "--visual" in OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	create_timer(90).timeout.connect(func() -> void: push_error("Paper screens timed out"); quit(1))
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
		var portrait: TextureRect = ui.shop_view.find_child("ProfessionPortrait", true, false)
		check(portrait != null and portrait.texture != null, "Actual character portrait loads")
		# Fixed stock only makes all existing quality shells observable.
		ui.flow.shop.equipment_offers.assign(["C01", "R07", "G03"])
		ui.shop_view.sync()
		await settle()
		var scroll: ScrollContainer = ui.shop_view._equipment_cards.get_parent().get_parent()
		scroll.scroll_vertical = 10000
		await capture("shop-equipment" + suffix)
		var buy := button_in(ui.shop_view._equipment_cards.get_child(0), "购买 · 12 金币")
		gold = ui.flow.shop.gold
		await click(buy)
		check(ui.flow.shop.gold == gold - 12 and ui.flow.shop.equipment.instances.size() == 1, "Equipment button buys once")
		var inv: EquipmentInventory = ui.flow.shop.equipment
		var purchased: int = inv.instances.keys()[0]
		inv.acquire("R07")
		inv.acquire("G03")
		var before_visit: int = ui.flow.visit_id
		ui._open_equipment()
		await settle()
		await click(button_in(ui.equipment_view._items.get_child(0), "装入槽 1"))
		check(inv.instances[purchased].owner == ui.equipment_view.selected_owner and inv.instances[purchased].slot == 0, "Slot button equips actual purchased item")
		check(ui.flow.visit_id == before_visit, "Inventory does not advance room")
		check(not ui._map_view.is_processing_input(), "Inventory blocks map input")
		await capture("inventory" + suffix)
		var inv_scroll: ScrollContainer = ui.equipment_view._items.get_parent()
		inv_scroll.scroll_vertical = 10000
		await capture("inventory-bottom" + suffix)
		await click(button_in(ui.equipment_view, "返回"))
		check(not ui.equipment_view.visible and ui.shop_view.visible, "Inventory returns to shop")
		await click(ui.shop_view._relics)
		await capture("relic-owned" + suffix)
		await click(ui.relic_view._close)
		check(ui.shop_view.visible and not ui.relic_view.visible, "Relic back returns to shop")
		await click(ui.shop_view._threat)
		await capture("threat" + suffix)
		await click(ui.threat_view._return)
		check(ui.shop_view.visible, "Threat returns to shop")
		await click(ui.shop_view._leave)
		check(ui.flow.phase == &"choosing", "Shop leaves to actual map")
		await capture("map" + suffix)
		ui.select_node(ui.flow.get_available_nodes()[0])
		ui.map_ui.show_details()
		await capture("map-details" + suffix)
		ui.map_ui.detail_popup.hide()
		# Exercise existing chest settlement and event choices through real buttons.
		var chest := RunMapNode.new()
		chest.id = &"paper_chest_fixture"
		chest.map_type = &"treasure"
		chest.row = 6
		ui.flow.map.nodes[chest.id] = chest
		check(ui.flow._open_node(chest), "Open reward fixture")
		ui._sync()
		await capture("reward" + suffix)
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
