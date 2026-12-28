extends Node
const PAPER := preload("res://scripts/ui/paper_ui.gd")
## Map chrome and reversible overlays. RunFlowState still owns route commitment.
var adventure
var detail_popup: PopupPanel
var room_popup: PopupPanel
var menu_popup: PopupPanel
var preview_title: Label
var preview_text: Label
var detail_enter: Button
var detail_button: Button
var current_button: Button
var recenter_button: Button
var menu_button: Button
var toast: Label
var _camera_key := ""
var _room_key := ""
var _toast_revision := 0
var shade: ColorRect
var _focus_return: Control

func setup(controller: Control) -> void:
	adventure = controller
	name = "MapInteraction"
	var header: HBoxContainer = adventure.get_node("MapLayout/Layout/Header")
	header.add_theme_constant_override("separation", 14)
	header.get_node("Title").text = "ROG TRY  /  旅途"
	header.get_node("Title").add_theme_font_size_override("font_size", 23)
	adventure._equipment_button.reparent(header)
	menu_button = _button(header, "旅途菜单", show_menu)
	var toolbar: HBoxContainer = adventure.get_node("MapLayout/Layout/Toolbar")
	var map_header: HBoxContainer = adventure.get_node("%ProgressLabel").get_parent()
	adventure.get_node("%ProgressLabel").reparent(toolbar)
	adventure.get_node("%ProgressLabel").size_flags_horizontal = Control.SIZE_SHRINK_END
	var map_title := Label.new()
	map_title.text = "前路   /   金色路径通向下一站"
	map_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_title.add_theme_color_override("font_color", PAPER.JADE)
	map_header.add_child(map_title)
	map_header.move_child(map_title, 0)
	current_button = _button(map_header, "当前房间", show_room)
	recenter_button = _button(map_header, "回到当前位置", recenter)
	adventure.get_node("%OverviewButton").text = "全图总览"
	adventure.get_node("%OverviewButton").tooltip_text = "查看本幕完整路线；关闭后回到当前旅途位置"
	adventure.get_node("%OverviewButton").set_pressed_no_signal(false)
	adventure._map_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	adventure._map_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	adventure._map_scroll.follow_focus = true
	adventure._map_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var content: VBoxContainer = adventure._map_scroll.get_parent()
	content.get_node("RouteHint").text = "向右前进 · 拖动地图 / 滚轮浏览 · 点击金色节点前往 · 右键查看详情"
	content.get_node("Legend").hide()
	var legend := HBoxContainer.new()
	legend.add_theme_constant_override("separation", 12)
	content.add_child(legend)
	for kind: StringName in [&"monster", &"elite", &"unknown", &"treasure", &"boss"]:
		var icon := preload("res://scripts/ui/map_node_button.gd").new()
		icon.kind = kind
		icon.custom_minimum_size = Vector2(48, 48)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.focus_mode = Control.FOCUS_NONE
		legend.add_child(icon)
		var label := Label.new()
		label.text = RunMapView.NAMES[kind]
		label.add_theme_font_size_override("font_size", 14)
		label.add_theme_color_override("font_color", PAPER.MUTED)
		legend.add_child(label)
	var strip := HBoxContainer.new()
	strip.name = "NodePreviewStrip"
	strip.add_theme_constant_override("separation", 18)
	adventure.get_node("MapLayout/Layout").add_child(strip)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip.add_child(info)
	preview_title = Label.new()
	preview_title.add_theme_font_size_override("font_size", 18)
	info.add_child(preview_title)
	preview_text = Label.new()
	preview_text.add_theme_font_size_override("font_size", 14)
	preview_text.add_theme_color_override("font_color", PAPER.MUTED)
	preview_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(preview_text)
	detail_button = _button(strip, "关卡详情", show_details)
	adventure._enter.reparent(strip)
	adventure._enter.custom_minimum_size = Vector2(190, 46)
	shade = ColorRect.new()
	shade.color = Color(0.01, 0.02, 0.04, 0.68)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	adventure.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.hide()
	detail_popup = _popup("MapNodeDetails")
	var sidebar: VBoxContainer = adventure.get_node("MapLayout/Layout/Body/Sidebar")
	sidebar.custom_minimum_size.x = 0
	sidebar.reparent(detail_popup)
	adventure.get_node("%DetailText").add_theme_font_size_override("normal_font_size", 18)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	sidebar.add_child(actions)
	detail_enter = _button(actions, "前往此处", _enter_from_details)
	detail_enter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(actions, "返回地图 · Esc", detail_popup.hide)
	room_popup = _popup("MapRoomResult")
	var room_body := VBoxContainer.new()
	room_popup.add_child(room_body)
	adventure._room_panel.reparent(room_body)
	adventure._room_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	adventure._room_text.add_theme_font_size_override("normal_font_size", 18)
	_button(room_body, "查看路线 · Esc", room_popup.hide)
	menu_popup = _popup("JourneyMenu")
	var menu := VBoxContainer.new()
	menu.add_theme_constant_override("separation", 14)
	menu_popup.add_child(menu)
	var menu_title := Label.new()
	menu_title.text = "旅途菜单"
	menu_title.add_theme_font_size_override("font_size", 24)
	menu.add_child(menu_title)
	for node_name in ["SeedLabel", "SeedInput", "RepeatSeedButton", "NewRunButton", "DebugButton"]:
		toolbar.get_node(node_name).reparent(menu)
	adventure.get_node("%Diagnostics").reparent(menu)
	adventure.get_node("%Diagnostics").autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for node_name in ["RepeatSeedButton", "NewRunButton", "DebugButton"]:
		adventure.get_node("%" + node_name).pressed.connect(menu_popup.hide)
	_button(menu, "返回地图 · Esc", menu_popup.hide)
	toast = Label.new()
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.add_theme_color_override("font_color", PAPER.INK)
	toast.add_theme_stylebox_override("normal", _style())
	adventure.add_child(toast)
	toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	toast.offset_left = -260
	toast.offset_right = 260
	toast.offset_top = 115
	toast.offset_bottom = 153
	toast.hide()
	adventure._map_layout.visibility_changed.connect(_update_input)
	for overlay: Control in [adventure.shop_view, adventure.equipment_view, adventure.relic_view, adventure.threat_view, adventure.event_view]:
		overlay.visibility_changed.connect(_update_input)

func _style() -> StyleBoxTexture:
	return PAPER.extra_style("reward_panel", 22)


func _popup(popup_name: String) -> PopupPanel:
	var popup := PopupPanel.new()
	popup.name = popup_name
	popup.theme = adventure.theme
	popup.add_theme_stylebox_override("panel", _style())
	adventure.add_child(popup)
	popup.visibility_changed.connect(_update_input)
	popup.popup_hide.connect(func() -> void:
		if is_instance_valid(_focus_return) and _focus_return.is_visible_in_tree(): _focus_return.grab_focus())
	return popup

func _button(parent: Node, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size = Vector2(110, 40)
	parent.add_child(button)
	button.pressed.connect(action)
	return button

func _show(popup: PopupPanel, wanted: Vector2i) -> void:
	_focus_return = adventure.get_viewport().gui_get_focus_owner()
	var bounds: Vector2 = adventure.get_viewport_rect().size
	popup.popup_centered(Vector2i(mini(wanted.x, int(bounds.x) - 48), mini(wanted.y, int(bounds.y) - 48)))

func show_details() -> void:
	if adventure.flow.inspect_node(adventure.selected_id) == null: return
	adventure._show_detail()
	adventure.get_node("%DetailText").show()
	adventure.get_node("%DetailText").scroll_to_line(0)
	detail_enter.disabled = adventure._enter.disabled
	_show(detail_popup, Vector2i(740, 570))
	detail_popup.get_child(0).get_child(-1).get_child(-1).grab_focus()

func _enter_from_details() -> void:
	var target: StringName = adventure.selected_id
	detail_popup.hide()
	adventure.select_node(target)
	adventure.confirm_enter()

func show_menu() -> void:
	_show(menu_popup, Vector2i(500, 470))
	menu_popup.get_child(0).get_child(-1).grab_focus()

func show_room() -> void:
	if not adventure._room_panel.visible: return
	_show(room_popup, Vector2i(680, 460))
	if adventure._continue.visible: adventure._continue.grab_focus()
	else: room_popup.get_child(0).get_child(-1).grab_focus()

func close_all() -> void:
	for popup in [detail_popup, room_popup, menu_popup]:
		if popup != null: popup.hide()
	if toast != null: toast.hide()
	_room_key = ""

func _update_input() -> void:
	if shade == null: return
	var modal := false
	for popup in [detail_popup, room_popup, menu_popup]:
		if popup != null and popup.visible: modal = true
	shade.visible = modal
	var blocked: bool = not adventure._map_layout.visible or modal
	for overlay: Control in [adventure.shop_view, adventure.equipment_view, adventure.relic_view, adventure.threat_view, adventure.event_view]:
		blocked = blocked or overlay.visible
	adventure._map_view.set_process_input(not blocked)

func recenter() -> void:
	adventure.get_node("%OverviewButton").set_pressed_no_signal(false)
	adventure._set_overview(false)

func refresh() -> void:
	var flow: RunFlowState = adventure.flow
	var node := flow.inspect_node(adventure.selected_id)
	var available := flow.get_available_nodes()
	preview_title.text = "选择下一站" if node == null else "幕首" if node.row == 0 else "第 %02d 层 · %s" % [node.row, RunMapView.NAMES.get(node.map_type, "未知房间")]
	preview_text.text = "悬停节点查看概要；点击金色节点前往。"
	if node != null:
		var status := "可前往" if node.id in available else "当前位置" if node.id == flow.current_node_id else "已走过" if node.id in flow.completed_nodes else "尚不可达"
		var description := "进入后揭示内容" if node.map_type == &"unknown" and node.resolved_type == &"" else node.encounter.display_name if node.encounter != null else "查看关卡详情了解奖励"
		preview_text.text = status + "  /  " + description
	adventure._enter.text = "前往 · " + String(RunMapView.NAMES.get(node.map_type, "下一站")) if node != null and not adventure._enter.disabled else "仅可前往相邻节点"
	detail_enter.disabled = adventure._enter.disabled
	detail_button.disabled = node == null
	current_button.visible = adventure._room_panel.visible
	var camera_key := "%s:%s:%s" % [flow.run_id, flow.act.id if flow.act != null else &"", flow.current_node_id]
	if camera_key != _camera_key:
		_camera_key = camera_key
		adventure.call_deferred(&"_scroll_to_current")
	var room_key := "%s:%d:%s" % [flow.run_id, flow.visit_id, flow.phase]
	if adventure._map_layout.visible and adventure._room_panel.visible:
		if _room_key != room_key:
			_room_key = room_key
			show_room()
	else:
		room_popup.hide()
	if not adventure._map_layout.visible:
		detail_popup.hide()
		menu_popup.hide()
		toast.hide()
	_update_input()

func show_message(message: String) -> void:
	toast.text = message
	toast.show()
	_toast_revision += 1
	var revision := _toast_revision
	get_tree().create_timer(2.5).timeout.connect(func() -> void:
		if revision == _toast_revision: toast.hide())
