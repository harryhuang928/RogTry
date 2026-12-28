extends PanelContainer
const PAPER := preload("res://scripts/ui/paper_ui.gd")
## A reversible public preview; closing it returns to the still-open shop.

const INFO := preload("res://scripts/run/public_threat_info.gd")
signal closed
signal node_previewed(id: StringName)

var flow: RunFlowState
var selected_id: StringName = &""
var _nodes: OptionButton
var _detail: RichTextLabel
var _return: Button
var _node_ids: Array[StringName] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = PAPER.page_theme(theme)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_theme_stylebox_override("panel", PAPER.extra_style("reward_panel", 28))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	var title := Label.new()
	title.text = "前方威胁 · 消费前查看"
	title.add_theme_font_size_override("font_size", 26)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_return = Button.new()
	_return.name = "ReturnToShop"
	_return.text = "返回商店 · 继续购买"
	_return.custom_minimum_size = Vector2(220, 40)
	header.add_child(_return)
	_return.pressed.connect(dismiss)
	var hint := Label.new()
	hint.text = "查看下一站的公开信息，不会进入房间或锁定路线。关闭后仍可购买、刷新和换装。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(hint)
	_nodes = OptionButton.new()
	_nodes.name = "ThreatNodeSelector"
	_nodes.custom_minimum_size.y = 40
	_nodes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_nodes)
	_nodes.item_selected.connect(_select)
	_detail = RichTextLabel.new()
	_detail.name = "ThreatDetail"
	_detail.bbcode_enabled = true
	_detail.selection_enabled = true
	_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.add_theme_font_size_override("normal_font_size", 18)
	body.add_child(_detail)
	hide()


func present(value: RunFlowState, preferred: StringName = &"") -> void:
	flow = value
	_node_ids = INFO.next_nodes(flow)
	_nodes.clear()
	for id in _node_ids:
		var node := flow.inspect_node(id)
		_nodes.add_item("第 %02d 层 · %s · 路线 %d" % [node.row, RunMapView.NAMES.get(node.map_type, "旅途节点"), node.column + 1])
	selected_id = preferred if preferred in _node_ids else _node_ids[0] if not _node_ids.is_empty() else &""
	_nodes.disabled = _node_ids.is_empty()
	if selected_id == &"":
		_detail.text = "首领已击败，本幕没有后续敌阵。完成购买后查看第一幕结算。"
	else:
		_select(_node_ids.find(selected_id))
	show()
	_return.grab_focus()


func _select(index: int) -> void:
	if index < 0 or index >= _node_ids.size(): return
	selected_id = _node_ids[index]
	_nodes.select(index)
	_detail.text = PAPER.readable_bbcode(INFO.describe_node(flow, selected_id))
	_detail.scroll_to_line(0)
	node_previewed.emit(selected_id)


func dismiss() -> void:
	hide()
	closed.emit()


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		dismiss()
		get_viewport().set_input_as_handled()
