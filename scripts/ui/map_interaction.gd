extends Node
const PAPER := preload("res://scripts/ui/paper_ui.gd")
## Map chrome and reversible overlays. RunFlowState still owns route commitment.
var adventure
var formation_popup: PopupPanel
var preview := preload("res://scripts/ui/encounter_threat_view.gd").new()
var room_popup: PopupPanel
var menu_popup: PopupPanel
var map_title := Label.new()
var supply_key := HBoxContainer.new()
var preview_title: Label
var preview_text: Label
var reward_icon: TextureRect
var reward_amount: Label
var shop_button: Button
var current_button: Button
var recenter_button: Button
var menu_button: Button
var restart_button: Button
var lobby_button: Button
var wallet: Label
var wallet_icon: TextureRect
var _menu_home: Button
var hearts := preload("res://scripts/ui/run_hearts.gd").new()
var toast: Label
var _camera_key := ""
var _room_key := ""
var _toast_revision := 0
var shade: ColorRect
var _focus_return: Control

var vignette: TextureRect

func setup(controller: Control) -> void:
	adventure = controller
	name = "MapInteraction"
	var header: HBoxContainer = adventure.get_node("MapLayout/Layout/Header")
	header.add_theme_constant_override("separation", 14)
	header.get_node("Title").text = "旅途地图"
	header.get_node("Title").custom_minimum_size = Vector2(238,54)
	header.get_node("Title").size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	adventure.get_node("%PhaseLabel").size_flags_horizontal = Control.SIZE_EXPAND_FILL
	adventure.get_node("%PhaseLabel").horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	PAPER.Journal.title(header.get_node("Title"),24)
	var chapter: Label = adventure.get_node("%ChapterLabel")
	chapter.reparent(header)
	header.move_child(chapter, 1)
	chapter.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	PAPER.Journal.heading(adventure.get_node("%ChapterLabel"),21)
	PAPER.Journal.heading(adventure.get_node("%ProgressLabel"),17,PAPER.MUTED)
	wallet_icon = preload("res://scripts/ui/currency.gd").coin(header,26)
	wallet = PAPER.label(header,"",20,PAPER.JADE)
	header.add_child(hearts)
	menu_button = _button(header, "旅途菜单", show_menu)
	var toolbar: HBoxContainer = adventure.get_node("MapLayout/Layout/Toolbar")
	var map_header: HBoxContainer = adventure.get_node("%ProgressLabel").get_parent()
	adventure.get_node("%ProgressLabel").reparent(toolbar)
	adventure.get_node("%ProgressLabel").size_flags_horizontal = Control.SIZE_EXPAND | Control.SIZE_SHRINK_END
	var overview: CheckButton = adventure.get_node("%OverviewButton")
	for key in ["checked","unchecked","checked_disabled","unchecked_disabled"]:
		overview.add_theme_icon_override(key,PAPER.Journal.image("switch_on" if key.begins_with("checked") else "switch_off"))
	map_title.text = "沿金色路径，选择下一站"
	PAPER.Journal.heading(map_title,19)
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
	content.get_node("RouteHint").text = "拖动或滚轮浏览　·　点击金色节点前往　·　右键或长按可达节点预览"
	content.get_node("RouteHint").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.get_node("Legend").hide()
	var legend := HBoxContainer.new()
	legend.add_theme_constant_override("separation", 11)
	legend.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_child(legend)
	legend.add_child(supply_key)
	for kind: StringName in [&"supply", &"monster", &"elite", &"unknown", &"treasure", &"boss"]:
		var parent := supply_key if kind == &"supply" else legend
		var icon := preload("res://scripts/ui/map_node_button.gd").new()
		icon.kind = &"monster" if kind == &"supply" else kind
		icon.supply_battle = kind == &"supply"
		icon.custom_minimum_size = Vector2(35, 35)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.focus_mode = Control.FOCUS_NONE
		parent.add_child(icon)
		var label := Label.new()
		label.text = "补给战" if kind == &"supply" else RunMapView.NAMES[kind]
		label.add_theme_font_size_override("font_size", 14)
		label.add_theme_color_override("font_color", PAPER.MUTED)
		# The compact legend crosses the windmill on the lower edge of the map.
		label.add_theme_color_override("font_outline_color", PAPER.IVORY)
		label.add_theme_constant_override("outline_size", 5)
		parent.add_child(label)
	var strip := HBoxContainer.new()
	strip.name = "NodePreviewStrip"
	strip.add_theme_constant_override("separation", 18)
	adventure.get_node("MapLayout/Layout").add_child(strip)
	var strip_panel := PanelContainer.new()
	strip_panel.add_theme_stylebox_override("panel",PAPER.Journal.skin("ink",14))
	strip_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip.add_child(strip_panel)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip_panel.add_child(info)
	preview_title = Label.new()
	PAPER.Journal.heading(preview_title,18,PAPER.Journal.GOLD)
	info.add_child(preview_title)
	preview_text = Label.new()
	preview_text.add_theme_font_size_override("font_size", 14)
	preview_text.add_theme_color_override("font_color", PAPER.IVORY)
	preview_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var rewards := HBoxContainer.new()
	info.add_child(rewards)
	reward_icon = preload("res://scripts/ui/currency.gd").coin(rewards, 18)
	reward_amount = PAPER.label(rewards, "", 16, PAPER.Journal.GOLD)
	reward_amount.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	preview_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rewards.add_child(preview_text)
	shop_button = _button(strip, "商店", adventure.open_shop)
	shop_button.name = "MapShop"
	shop_button.custom_minimum_size = Vector2(140, 46)
	PAPER.Journal.action(shop_button, "jade", 19)
	adventure._enter.reparent(strip)
	adventure._enter.custom_minimum_size = Vector2(190, 46)
	for b in [adventure._enter, adventure._continue]:
		PAPER.Journal.action(b,"ember",19)
		PAPER.Motion.button(b)
	shade = ColorRect.new()
	shade.color = Color(0.01, 0.02, 0.04, 0.68)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	adventure.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.hide()
	formation_popup = _popup("RouteFormation")
	formation_popup.add_theme_stylebox_override("panel", PAPER.Journal.skin("folio", 24))
	formation_popup.add_child(preview)
	formation_popup.add_child(preload("res://scripts/ui/field_guide.gd").new())
	preview.setup(formation_popup.hide)
	room_popup = _popup("MapRoomResult")
	var room_body := VBoxContainer.new()
	room_popup.add_child(room_body)
	room_body.add_theme_constant_override("separation", 12)
	var spread := HBoxContainer.new()
	spread.add_theme_constant_override("separation",22)
	spread.size_flags_vertical = Control.SIZE_EXPAND_FILL
	room_body.add_child(spread)
	vignette = PAPER.Journal.miniature(spread,1,224)
	adventure._room_panel.reparent(spread)
	adventure._room_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	adventure._room_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	adventure._room_text.add_theme_font_size_override("normal_font_size", 18)
	PAPER.Journal.heading(adventure._room_title,25)
	# Before the first popup layout a wrapped heading can measure one glyph per line.
	adventure._room_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	adventure._room_title.clip_text = true
	adventure._room_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var actions_row := HBoxContainer.new()
	actions_row.add_theme_constant_override("separation", 14)
	room_body.add_child(actions_row)
	var route := _button(actions_row, "查看路线 · Esc", room_popup.hide)
	PAPER.Journal.action(route,"ticket",18)
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		route.add_theme_color_override(key, PAPER.JADE)
	adventure._continue.reparent(actions_row)
	adventure._continue.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	restart_button = _button(actions_row, "重新开局", func() -> void: adventure.start_new_run())
	restart_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	PAPER.Journal.action(restart_button,"ember",19)
	lobby_button = _button(actions_row, "选择难度", func(): adventure.request_lobby())
	lobby_button.name = "ReturnToLobby"
	lobby_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	PAPER.Journal.action(lobby_button,"jade",19)
	menu_popup = _popup("JourneyMenu")
	var menu := VBoxContainer.new()
	menu.add_theme_constant_override("separation", 14)
	menu_popup.add_child(menu)
	var menu_title := Label.new()
	menu_title.text = "旅途菜单"
	menu_title.custom_minimum_size = Vector2(280,56)
	menu_title.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	PAPER.Journal.title(menu_title,25)
	menu.add_child(menu_title)
	for node_name in ["SeedLabel", "SeedInput", "RepeatSeedButton", "NewRunButton", "DebugButton"]:
		toolbar.get_node(node_name).reparent(menu)
	adventure.get_node("%Diagnostics").reparent(menu)
	adventure.get_node("%Diagnostics").autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for node_name in ["RepeatSeedButton", "NewRunButton", "DebugButton"]:
		adventure.get_node("%" + node_name).pressed.connect(menu_popup.hide)
	_menu_home = _button(menu, "返回难度选择", func(): adventure.request_lobby())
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
	for overlay: Control in [adventure.shop_view, adventure.relic_view, adventure.event_view]:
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
	PAPER.Motion.button(button)
	button.pressed.connect(action)
	return button

func _show(popup: PopupPanel, wanted: Vector2i) -> void:
	_focus_return = adventure.get_viewport().gui_get_focus_owner()
	if popup == formation_popup:
		_focus_return = adventure._map_view._buttons.get(adventure.selected_id)
	var bounds: Vector2 = adventure.get_viewport_rect().size
	popup.popup_centered(Vector2i(mini(wanted.x, int(bounds.x) - 48), mini(wanted.y, int(bounds.y) - 48)))
	PAPER.Motion.enter(popup.get_child(0), Vector2(0, 12))

func show_formation(id: StringName) -> void:
	if not adventure._map_view.is_processing_input() or id not in adventure.flow.get_available_nodes(): return
	var node: RunMapNode = adventure.flow.inspect_node(id)
	if node == null: return
	toast.hide()
	adventure.select_node(id)
	_show(formation_popup, preview.present(node,adventure.flow.first_after_cache,adventure.flow.act.battle_rules))
	preview.close_button.grab_focus()


func show_menu() -> void:
	_menu_home.visible = adventure.progress != null
	_show(menu_popup, Vector2i(500, 524))
	menu_popup.get_child(0).get_child(-1).grab_focus()

func show_room() -> void:
	if not adventure._room_panel.visible: return
	var short_room: bool = adventure.flow.phase == &"in_room"
	adventure._room_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	adventure._room_text.custom_minimum_size.y = 114 if short_room else 150
	adventure._room_title.tooltip_text = adventure._room_title.text
	var picture := 1 if adventure.flow.room_gold_reward() > 0 else 0
	if not short_room: picture = 4 if adventure.flow.phase in [&"between_acts",&"won"] else 5
	vignette.texture = PAPER.Journal.scene(picture)
	_show(room_popup, Vector2i(790, 306) if short_room else Vector2i(940, 496))
	if adventure._continue.visible: adventure._continue.grab_focus()
	else: room_popup.get_child(0).get_child(-1).get_child(0).grab_focus()

func close_all() -> void:
	for popup in [formation_popup, room_popup, menu_popup]:
		if popup != null: popup.hide()
	if toast != null: toast.hide()
	_room_key = ""

func _update_input() -> void:
	if shade == null: return
	var modal := false
	for popup in [formation_popup, room_popup, menu_popup]:
		if popup != null and popup.visible: modal = true
	shade.visible = modal
	var blocked: bool = not adventure._map_layout.visible or modal
	for overlay: Control in [adventure.shop_view, adventure.relic_view, adventure.event_view]:
		blocked = blocked or overlay.visible
	if blocked: adventure._map_view.cancel_gesture()
	adventure._map_view.set_process_input(not blocked)

func recenter() -> void:
	adventure.get_node("%OverviewButton").set_pressed_no_signal(false)
	adventure._set_overview(false)

func refresh() -> void:
	var flow: RunFlowState = adventure.flow
	hearts.sync(flow.hearts, flow.difficulty)
	restart_button.visible = flow.phase in [&"won", &"lost"]
	restart_button.text = "再战当前难度" if adventure.progress != null else "重新开局"
	lobby_button.visible = restart_button.visible and adventure.progress != null
	lobby_button.text = "选择难度  ·  最高 %d 级" % adventure.progress.highest if lobby_button.visible else "选择难度"
	var node := flow.inspect_node(adventure.selected_id)
	var available := flow.get_available_nodes()
	var title: String = RunMapView.NAMES.get(node.map_type, "未知房间") if node != null else ""
	if node != null and node.opening_gold > 0: title = "补给战"
	preview_title.text = "选择下一站" if node == null else "幕首" if node.row == 0 else "第 %02d 层 · %s" % [node.row, title]
	preview_text.text = "点击金色节点前往。"
	var payout := 0
	if node != null:
		var status := "可前往" if node.id in available else "当前位置" if node.id == flow.current_node_id else "已走过" if node.id in flow.completed_nodes else "尚不可达"
		preview_text.text = status
		if node.opening_gold > 0 and node.id not in flow.completed_nodes:
			payout = node.opening_gold
			preview_text.text += "  /  " + node.opening_items_text()
		elif flow.workshop != null and node.id not in flow.completed_nodes:
			if node.map_type in RunFlowState.COMBAT_TYPES:
				payout = flow.battle_gold(node, node.map_type)
				if node.row == 1: preview_text.text += "  ·  锻印 ×1"
				if node.map_type == &"elite":
					if flow.workshop.first_elite: preview_text.text += "  ·  随机散件 ×1"
					if flow.workshop.bounty: preview_text.text += "  ·  悬赏装备箱 ×1"
			elif node.map_type == &"treasure":
				payout = flow.treasure_gold()
				preview_text.text += "  /  遗物或成装各三选一，只取一件"
		if node.id in available:
			if node.map_type in RunFlowState.COMBAT_TYPES: preview_text.text += "  /  右键或长按预览敌阵"
			elif node.map_type == &"unknown": preview_text.text += "  /  进入后揭示"
	if flow.phase in [&"won", &"lost", &"error"]: payout = 0
	reward_amount.text = "+%d" % payout
	reward_amount.accessibility_name = "奖励 %d 金币" % payout
	reward_icon.visible = payout > 0
	reward_amount.visible = payout > 0
	adventure._enter.text = "前往 · " + title if node != null and not adventure._enter.disabled else "仅可前往相邻节点"
	supply_key.visible = flow.workshop != null and flow.act.id == &"first_act"
	map_title.text = "沿金色路径，选择下一站"
	if flow.workshop != null:
		var rewards := flow.workshop
		map_title.text = "精英首胜 · 随机散件 ×1     第九站 · 遗物或成装" if rewards.first_elite else "本幕精英首胜奖励已领"
		if not available.is_empty() and flow.inspect_node(available[0]).opening_gold > 0:
			map_title.text = "补给战  ·  " + flow.inspect_node(available[0]).opening_items_text()
		if rewards.bounty:
			map_title.text = "悬赏中 · 本幕击败精英，额外获得 1 个散件装备箱" if rewards.can_reach_elite(flow) else "悬赏已错过 · 本条路线没有精英"
		if rewards.supplies + rewards.stamps > 0:
			map_title.text += "      备战席 · 装备箱 %d   锻印 %d" % [rewards.supplies,rewards.stamps]
	shop_button.visible = flow.can_reopen_shop()
	current_button.visible = adventure._room_panel.visible
	var camera_key := "%s:%s:%s" % [flow.run_id, flow.act.id if flow.act != null else &"", flow.current_node_id]
	if adventure._map_layout.visible and camera_key != _camera_key:
		_camera_key = camera_key
		PAPER.Motion.enter(preview_title.get_parent(), Vector2(-14, 0))
		adventure.call_deferred(&"_scroll_to_current")
	var room_key := "%s:%d:%s" % [flow.run_id, flow.visit_id, flow.phase]
	if adventure._map_layout.visible and adventure._room_panel.visible:
		if _room_key != room_key:
			_room_key = room_key
			show_room()
	else:
		room_popup.hide()
	if not adventure._map_layout.visible:
		formation_popup.hide()
		menu_popup.hide()
		toast.hide()
	_update_input()

func show_message(message: String) -> void:
	toast.text = message
	toast.show()
	PAPER.Motion.enter(toast, Vector2(0, -10))
	_toast_revision += 1
	var revision := _toast_revision
	get_tree().create_timer(2.5).timeout.connect(func() -> void:
		if revision == _toast_revision: toast.hide())
