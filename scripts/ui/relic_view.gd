extends PanelContainer
const PAPER := preload("res://scripts/ui/paper_ui.gd")
## Opening choice and a read-only inventory share one small, scrollable screen.

signal chosen
signal closed
const CATALOG := preload("res://scripts/relics/relic_catalog.gd")
var _title: Label
var _hint: Label
var _items: VBoxContainer
var _close: Button
var _choosing := false
var _previous_focus: Control

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = PAPER.page_theme(theme)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_theme_stylebox_override("panel", PAPER.extra_style("reward_panel", 28))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 28)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_close = Button.new()
	_close.name = "CloseRelics"
	_close.text = "返回"
	_close.custom_minimum_size = Vector2(110, 40)
	header.add_child(_close)
	_close.pressed.connect(dismiss)
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size.x = 300
	body.add_child(_hint)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	body.add_child(scroll)
	_items = VBoxContainer.new()
	_items.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_items.add_theme_constant_override("separation", 12)
	scroll.add_child(_items)
	hide()

func present(flow: RunFlowState, choosing: bool = false) -> void:
	_previous_focus = get_viewport().gui_get_focus_owner()
	_choosing = choosing
	var replacing := choosing and flow.act_index > 0
	_title.text = "幕首遗物 · 保留或更换" if replacing else "幕首馈赠 · 选择一件高品质遗物" if choosing else "本局遗物（%d）" % flow.relic_ids.size()
	_hint.text = "保留当前幕首遗物，或更换为另一件；局内遗物保留。选择后进入商店，当前持有%d金币。" % flow.shop.gold if replacing else "选择后带着%d金币进入商店。遗物在本局持续生效，不占角色装备位；每场重新结算效果。" % flow.shop.gold if choosing else "本局持有，重新开局清空。战斗中的触发次数与效果每场重置。"
	if not choosing and flow.last_relic_reward != &"":
		_hint.text = "新获得：【%s】\n%s" % [CATALOG.display_name_of(flow.last_relic_reward), _hint.text]
	_close.visible = not choosing
	for child in _items.get_children():
		_items.remove_child(child)
		child.queue_free()
	var ids: Array[StringName] = (flow.opening_relic_choices if choosing else flow.relic_ids).duplicate()
	# Keep the newly awarded effect visible even when the run owns many relics.
	if not choosing and flow.last_relic_reward in ids:
		ids.erase(flow.last_relic_reward)
		ids.push_front(flow.last_relic_reward)
	_items.get_parent().scroll_vertical = 0
	var first_button: Button
	for id in ids:
		var panel := PanelContainer.new()
		var held := id in flow.relic_ids
		panel.add_theme_stylebox_override("panel", PAPER.extra_style("offer_jade" if held else "offer_light", 20))
		_items.add_child(panel)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 16)
		panel.add_child(row)
		var text := Label.new()
		text.add_theme_color_override("font_color", PAPER.IVORY if held else PAPER.INK)
		text.text = CATALOG.display_name_of(id) + "\n" + CATALOG.description_of(id)
		text.custom_minimum_size = Vector2(300, 80)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(text)
		if choosing:
			var button := Button.new()
			button.name = "Choose_" + String(id)
			button.text = ("保留这件" if id in flow.relic_ids else "换为这件") if replacing else "选择这件"
			button.custom_minimum_size = Vector2(140, 44)
			button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(button)
			button.pressed.connect(_choose.bind(flow, id, flow.run_id, flow.visit_id))
			if first_button == null: first_button = button
	if ids.is_empty():
		var empty := Label.new()
		empty.text = "当前没有遗物。"
		_items.add_child(empty)
	show()
	if first_button != null: first_button.grab_focus()
	else: _close.grab_focus()

func _choose(flow: RunFlowState, id: StringName, source_run_id: String, source_visit_id: int) -> void:
	if not flow.choose_opening_relic(id, source_run_id, source_visit_id): return
	_choosing = false
	hide()
	chosen.emit()

func dismiss() -> void:
	if _choosing: return
	hide()
	closed.emit()
	if is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree():
		_previous_focus.grab_focus()

func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		dismiss()
		get_viewport().set_input_as_handled()
