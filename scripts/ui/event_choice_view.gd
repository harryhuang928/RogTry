extends PanelContainer
const PAPER := preload("res://scripts/ui/paper_ui.gd")
## Presents the visit's fixed offers. All transactions stay in RunFlowState.

signal changed
signal finished
signal equipment_requested
signal relics_requested

var _flow: RunFlowState
var _source_run := ""
var _source_visit := -1
var _title: Label
var _gold: Label
var _story: Label
var _items: VBoxContainer
var _status: Label
var _continue_button: Button
var _scroll: ScrollContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = PAPER.page_theme(theme)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_theme_stylebox_override("panel", PAPER.extra_style("reward_panel", 28))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	add_child(body)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	body.add_child(header)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 28)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_gold = Label.new()
	_gold.add_theme_color_override("font_color", PAPER.JADE)
	header.add_child(_gold)
	var equipment := Button.new()
	equipment.text = "装备背包"
	equipment.custom_minimum_size = Vector2(110, 42)
	equipment.pressed.connect(func() -> void: equipment_requested.emit())
	header.add_child(equipment)
	var relics := Button.new()
	relics.text = "本局遗物"
	relics.custom_minimum_size = Vector2(110, 42)
	relics.pressed.connect(func() -> void: relics_requested.emit())
	header.add_child(relics)
	_story = Label.new()
	_story.custom_minimum_size.x = 300
	_story.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_story)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	body.add_child(_scroll)
	_items = VBoxContainer.new()
	_items.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_items.add_theme_constant_override("separation", 12)
	_scroll.add_child(_items)
	_status = Label.new()
	_status.custom_minimum_size.x = 300
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_status)
	_continue_button = Button.new()
	_continue_button.name = "ContinueEvent"
	_continue_button.text = "继续旅程"
	_continue_button.custom_minimum_size.y = 44
	_continue_button.pressed.connect(_finish)
	body.add_child(_continue_button)
	hide()


func present(flow: RunFlowState) -> void:
	var fresh := _source_run != flow.run_id or _source_visit != flow.visit_id
	_flow = flow
	_source_run = flow.run_id
	_source_visit = flow.visit_id
	refresh(fresh)
	show()
	if fresh:
		_scroll.scroll_vertical = 0
		_focus_first.call_deferred()


func refresh(focus_choice: bool = false) -> void:
	if not _matches_visit(): return
	var event := _flow.current_event()
	if event == null: return
	_title.text = event.display_name
	_gold.text = "%d 金币" % _flow.shop.gold
	_story.text = event.description
	for child in _items.get_children():
		_items.remove_child(child)
		child.queue_free()
	var selected := not _flow.event_result_text.is_empty()
	_continue_button.visible = selected
	_status.text = "选择已结算。可查看装备与遗物，再继续旅程。" if selected else "本次只能选择一项。候选已固定；查看背包不会刷新选项。"
	if selected:
		var result := _label(_flow.event_result_text)
		result.name = "EventResult"
		result.add_theme_font_size_override("font_size", 20)
		_items.add_child(result)
		if focus_choice: _continue_button.grab_focus()
		return
	for offer: Dictionary in _flow.event_choices():
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel", PAPER.extra_style("offer_light", 22))
		_items.add_child(panel)
		var content := VBoxContainer.new()
		content.add_theme_constant_override("separation", 8)
		panel.add_child(content)
		var heading := HBoxContainer.new()
		heading.add_theme_constant_override("separation", 16)
		content.add_child(heading)
		var title := _label(String(offer.title))
		title.add_theme_color_override("font_color", PAPER.INK)
		title.add_theme_font_size_override("font_size", 20)
		heading.add_child(title)
		var button := Button.new()
		button.name = "ChooseEvent_" + String(offer.id)
		button.text = "选择 · " + String(offer.title)
		button.disabled = not bool(offer.enabled)
		button.custom_minimum_size = Vector2(280, 81)
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var face := PAPER.extra_style("choice_strip", 22)
			if state == "hover": face.modulate_color = Color(1.08, 1.08, 1.08)
			elif state in ["pressed", "hover_pressed"]: face.modulate_color = Color(0.88, 0.88, 0.88)
			elif state == "disabled": face.modulate_color = Color(1, 1, 1, 0.4)
			button.add_theme_stylebox_override(state, face)
		button.size_flags_horizontal = Control.SIZE_SHRINK_END
		button.pressed.connect(_choose.bind(StringName(offer.id), _source_run, _source_visit))
		heading.add_child(button)
		var description := _label(String(offer.description))
		description.add_theme_color_override("font_color", PAPER.INK)
		content.add_child(description)
		if not bool(offer.enabled):
			var reason := _label(String(offer.reason))
			reason.add_theme_color_override("font_color", Color("875326"))
			content.add_child(reason)
	if focus_choice: _focus_first.call_deferred()


func _label(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.custom_minimum_size.x = 300
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _focus_first() -> void:
	if not is_visible_in_tree(): return
	if _continue_button.visible:
		_continue_button.grab_focus()
		return
	for button: Node in _items.find_children("ChooseEvent_*", "Button", true, false):
		if not button.disabled:
			button.grab_focus()
			return


func _choose(id: StringName, source_run: String, source_visit: int) -> void:
	if not _matches_visit() or source_run != _source_run or source_visit != _source_visit: return
	if _flow.choose_event(id, source_run, source_visit):
		changed.emit()
		refresh(true)
	else:
		refresh(true)
		_status.text = _flow.last_error


func _finish() -> void:
	if _matches_visit() and not _flow.event_result_text.is_empty(): finished.emit()


func _matches_visit() -> bool:
	return _flow != null and _flow.run_id == _source_run and _flow.visit_id == _source_visit and _flow.phase == &"in_room"
