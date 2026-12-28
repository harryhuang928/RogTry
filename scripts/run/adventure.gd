extends Control
## Scene coordinator: owns the run, presents public data, and adapts battle signals.

const PAPER := preload("res://scripts/ui/paper_ui.gd")
const BATTLE_SCENE := preload("res://scenes/battle/minimal_battle.tscn")
const TYPE_NAMES := RunMapView.NAMES
const THREAT_INFO := preload("res://scripts/run/public_threat_info.gd")
const THREAT_VIEW := preload("res://scripts/ui/encounter_threat_view.gd")
const RELIC_VIEW := preload("res://scripts/ui/relic_view.gd")
const EVENT_VIEW := preload("res://scripts/ui/event_choice_view.gd")
const SECOND_ACT := preload("res://scripts/run/second_act_content.gd")
const THIRD_ACT := preload("res://scripts/run/third_act_content.gd")
const ROOM_TEXT := {
	&"ancient": "幕首获得 50 金币，先进入角色商店招募队伍，再选择前进路线。",
	&"shop": "进入角色商店，购买角色或同名同阶牌晋升。未花费的金币与剩余牌库保留到后续商店。",
	&"treasure": "你发现了一只宝箱。\n\n当前仅验证宝箱节点的进入与离开；本轮没有掉落或奖励。",
	&"rest_site": "你抵达了休息处。\n\n当前仅验证休息节点的进入与离开；本轮没有治疗或升级。",
	&"event": "一段旅途见闻。\n\n当前为中性事件占位，仅推进本局流程。",
}

@export var act: ActDefinition
@export var campaign_enabled: bool = false
var _initial_act: ActDefinition

@onready var _map_layout: Control = %MapLayout
@onready var _map_view: RunMapView = %MapCanvas
@onready var _map_scroll: ScrollContainer = %MapScroll
@onready var _seed_input: LineEdit = %SeedInput
@onready var _enter: Button = %EnterButton
@onready var _room_panel: PanelContainer = %RoomPanel
@onready var _room_title: Label = %RoomTitle
@onready var _room_text: RichTextLabel = %RoomText
@onready var _continue: Button = %ContinueButton

var flow := RunFlowState.new()
var battle_view: Control
var selected_id: StringName
var _debug_view: bool = false
var shop_view: RecruitmentShopView
var _shown_shop_key: String = ""
var equipment_view: EquipmentView
var _equipment_button: Button
var threat_view: PanelContainer
var relic_view: PanelContainer
var _relic_button: Button
var _relic_notice_key := ""
var event_view: PanelContainer
var map_ui: Node


func _ready() -> void:
	theme = PAPER.page_theme(theme)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	$Background.color = PAPER.IVORY
	var forest := TextureRect.new()
	forest.texture = PAPER.texture("woodland")
	forest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	forest.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	forest.modulate.a = 0.24
	PAPER.full(forest, self)
	move_child(forest, 1)
	get_node("MapLayout/Layout/Body/RoutePanel").add_theme_stylebox_override("panel", PAPER.extra_style("reward_panel", 18))
	_room_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	for node in [%PhaseLabel, %RoomTitle]: node.add_theme_color_override("font_color", PAPER.JADE)
	for node in [%Diagnostics, get_node("MapLayout/Layout/Toolbar/SeedLabel"), get_node("MapLayout/Layout/Body/RoutePanel/Content/RouteHint")]:
		node.add_theme_color_override("font_color", PAPER.MUTED)
	_initial_act = act
	shop_view = RecruitmentShopView.new()
	shop_view.name = "RecruitmentShop"
	shop_view.hide()
	add_child(shop_view)
	shop_view.changed.connect(_sync)
	shop_view.finished.connect(_on_shop_finished)
	shop_view.restart_requested.connect(start_new_run)
	shop_view.equipment_requested.connect(_open_equipment)
	shop_view.threat_requested.connect(_open_threats)
	shop_view.relics_requested.connect(_open_relics)
	relic_view = RELIC_VIEW.new()
	relic_view.name = "Relics"
	add_child(relic_view)
	relic_view.chosen.connect(_sync)
	threat_view = THREAT_VIEW.new()
	threat_view.name = "PublicThreats"
	add_child(threat_view)
	threat_view.node_previewed.connect(func(id: StringName) -> void: selected_id = id)
	threat_view.closed.connect(func() -> void:
		_sync()
		if shop_view.visible: shop_view._threat.grab_focus())
	event_view = EVENT_VIEW.new()
	event_view.name = "EventChoice"
	add_child(event_view)
	event_view.changed.connect(_sync)
	event_view.finished.connect(continue_room)
	event_view.equipment_requested.connect(_open_equipment)
	event_view.relics_requested.connect(_open_relics)
	equipment_view = EquipmentView.new()
	equipment_view.name = "Equipment"
	add_child(equipment_view)
	equipment_view.hide()
	equipment_view.changed.connect(_equipment_changed)
	_equipment_button = Button.new()
	_equipment_button.text = "装备背包"
	%NewRunButton.get_parent().add_child(_equipment_button)
	_equipment_button.pressed.connect(_open_equipment)
	_relic_button = Button.new()
	_relic_button.name = "MapRelics"
	%PhaseLabel.get_parent().add_child(_relic_button)
	_relic_button.pressed.connect(_open_relics)
	map_ui = preload("res://scripts/ui/map_interaction.gd").new()
	add_child(map_ui)
	map_ui.setup(self)
	_map_view.node_selected.connect(_activate_map_node)
	_map_view.node_previewed.connect(select_node)
	_map_view.node_details_requested.connect(func(id: StringName) -> void:
		select_node(id)
		map_ui.show_details())
	%NewRunButton.pressed.connect(func() -> void: start_new_run())
	%RepeatSeedButton.pressed.connect(func() -> void: start_new_run(_seed_input.text))
	_seed_input.text_submitted.connect(start_new_run)
	%OverviewButton.toggled.connect(_set_overview)
	%DebugButton.pressed.connect(_open_debug)
	%DebugBackButton.pressed.connect(_close_debug)
	_enter.pressed.connect(confirm_enter)
	_continue.pressed.connect(continue_room)
	_map_scroll.resized.connect(_resize_map)
	start_new_run()


func start_new_run(seed_value: String = "") -> void:
	if map_ui != null: map_ui.close_all()
	if event_view != null: event_view.hide()
	if relic_view != null: relic_view.hide()
	_relic_notice_key = ""
	if threat_view != null: threat_view.hide()
	if equipment_view != null: equipment_view.hide()
	_dispose_battle()
	_shown_shop_key = ""
	if campaign_enabled and _initial_act != null and _initial_act.id == &"first_act":
		var chapters: Array[ActDefinition] = [_initial_act, SECOND_ACT.create_act(), THIRD_ACT.create_act()]
		flow.start_campaign(chapters, seed_value)
	else:
		flow.start_run(_initial_act, seed_value)
	_seed_input.text = flow.root_seed
	selected_id = flow.current_node_id
	_sync()
	if flow.phase not in [&"shopping", &"choosing_relic"]: _continue.grab_focus()


func select_node(id: StringName) -> void:
	if flow.inspect_node(id) == null:
		return
	selected_id = id
	_sync()


func _activate_map_node(id: StringName) -> void:
	select_node(id)
	if id in flow.get_available_nodes():
		confirm_enter()
	elif map_ui != null:
		map_ui.show_message("只能前往当前节点相连的金色节点" if flow.phase == &"choosing" else "先完成当前房间，再继续旅途")


func confirm_enter() -> void:
	if not flow.enter_node(selected_id):
		return
	if map_ui != null: map_ui.close_all()
	if flow.phase == &"preparing_battle":
		_open_battle()
	_sync()


func continue_room() -> void:
	if flow.phase == &"between_acts":
		if flow.advance_act(flow.run_id, flow.act.id):
			_shown_shop_key = ""
			selected_id = flow.current_node_id
		_sync()
		return
	if flow.phase != &"in_room":
		return
	if flow.complete_room(flow.make_result(&"completed")):
		_sync()
		var available := flow.get_available_nodes()
		if not available.is_empty():
			select_node(available[0])
			if not relic_view.visible: _enter.grab_focus()


func _on_shop_finished() -> void:
	threat_view.hide()
	_sync()
	var available := flow.get_available_nodes()
	if not available.is_empty():
		select_node(selected_id if selected_id in available else available[0])
		if not relic_view.visible: _enter.grab_focus()


func _open_threats() -> void:
	if flow.phase != &"shopping" or not shop_view._pending.is_empty(): return
	threat_view.present(flow, selected_id)
	shop_view.hide()
	move_child(threat_view, get_child_count() - 1)


func _open_equipment() -> void:
	if flow.shop == null or flow.phase not in [&"shopping", &"choosing", &"in_room", &"preparing_battle"]: return
	equipment_view.present(flow)
	move_child(equipment_view, get_child_count() - 1)


func _open_relics() -> void:
	relic_view.present(flow, flow.phase == &"choosing_relic")
	move_child(relic_view, get_child_count() - 1)


func _equipment_changed() -> void:
	if is_instance_valid(battle_view) and flow.phase == &"preparing_battle":
		battle_view.update_equipment(flow.shop.equipment.snapshot())
	_sync()


func _open_battle() -> void:
	battle_view = BATTLE_SCENE.instantiate() as Control
	battle_view.configure_run(flow.current_encounter(), flow.player_layout, flow.battle_seed(), flow.make_result(&"completed"))
	if act.formation != null:
		battle_view.formation = act.formation
	if act.battle_rules != null:
		battle_view.rules = act.battle_rules
	battle_view.battle_started.connect(_on_battle_started.bind(flow.run_id, flow.visit_id))
	battle_view.battle_finished.connect(_on_battle_finished)
	battle_view.result_confirmed.connect(_on_battle_confirmed)
	battle_view.equipment_requested.connect(_open_equipment)
	battle_view.relics_requested.connect(_open_relics)
	%BattleHost.add_child(battle_view)
	_map_layout.hide()
	%BattleHost.show()


func _on_battle_started(source_run_id: String, source_visit_id: int) -> void:
	if source_run_id == flow.run_id and source_visit_id == flow.visit_id:
		flow.begin_battle()


func _on_battle_finished(result: RoomResult) -> void:
	# An invalid input can fail before the simulator starts. It is still a diagnostic result.
	if result.run_id != flow.run_id or result.visit_id != flow.visit_id or result.node_id != flow.current_node_id:
		return
	if flow.phase == &"preparing_battle":
		flow.begin_battle()
	flow.await_result(result)


func _on_battle_confirmed(result: RoomResult) -> void:
	if not flow.complete_room(result):
		return
	_dispose_battle()
	_sync()
	var available := flow.get_available_nodes()
	if not available.is_empty():
		select_node(available[0])
		if not relic_view.visible: _enter.grab_focus()


func _dispose_battle() -> void:
	if is_instance_valid(battle_view):
		%BattleHost.remove_child(battle_view)
		battle_view.queue_free()
	battle_view = null
	_debug_view = false
	%DebugBackButton.hide()
	%BattleHost.hide()
	_map_layout.show()


func _open_debug() -> void:
	if is_instance_valid(battle_view):
		return
	_debug_view = true
	battle_view = BATTLE_SCENE.instantiate() as Control
	%BattleHost.add_child(battle_view)
	_map_layout.hide()
	shop_view.hide()
	%BattleHost.show()
	%DebugBackButton.show()


func _close_debug() -> void:
	if _debug_view:
		_dispose_battle()
		_sync()


func _set_overview(value: bool) -> void:
	_map_view.set_view(value, _map_scroll.size.y)
	if not value:
		call_deferred(&"_scroll_to_current")


func _resize_map() -> void:
	_map_view.set_view(%OverviewButton.button_pressed, _map_scroll.size.y)


func _scroll_to_current() -> void:
	# Bound one-shot callbacks disconnect automatically if a restart frees this scene.
	# Coalesce repeated layout requests instead of leaving await continuations alive.
	if not is_inside_tree(): return
	if not get_tree().process_frame.is_connected(_wait_for_map_layout):
		get_tree().process_frame.connect(_wait_for_map_layout, CONNECT_ONE_SHOT)


func _wait_for_map_layout() -> void:
	if not get_tree().process_frame.is_connected(_apply_map_focus):
		get_tree().process_frame.connect(_apply_map_focus, CONNECT_ONE_SHOT)


func _apply_map_focus() -> void:
	if not %OverviewButton.button_pressed:
		_map_view.focus_current()


func _sync() -> void:
	act = flow.act
	%ChapterLabel.text = act.display_name if act != null else "章节配置缺失"
	if _map_view.act_map != flow.map:
		_map_view.show_map(flow.map, act.rows if act != null else 15, act.columns if act != null else 7)
	_relic_button.visible = act != null and act.relics_enabled
	_relic_button.text = "本局遗物（%d）" % flow.relic_ids.size()
	_equipment_button.disabled = flow.phase not in [&"shopping", &"choosing", &"in_room", &"preparing_battle"]
	var shopping := flow.phase == &"shopping" and not is_instance_valid(battle_view)
	if not shopping: threat_view.hide()
	shop_view.visible = shopping and not threat_view.visible
	_map_layout.visible = not shopping and not is_instance_valid(battle_view)
	var room_event := flow.current_event()
	var choice_room := flow.phase == &"in_room" and room_event != null and room_event.choice_kind != &"" and not is_instance_valid(battle_view)
	if choice_room:
		event_view.present(flow)
		_map_layout.hide()
	else:
		event_view.hide()
	if shopping:
		var key := "%s:%d:%s" % [flow.run_id, flow.visit_id, flow.shop_reason]
		if key != _shown_shop_key:
			_shown_shop_key = key
			shop_view.present(flow)
		else: shop_view.sync()
	var titles := {&"in_room": "房间进行中", &"choosing": "选择下一站", &"preparing_battle": "准备战斗",
		&"battling": "自动战斗", &"awaiting_result": "确认结果", &"won": "冒险通关", &"lost": "本局结束", &"error": "流程诊断", &"shopping": "角色商店", &"choosing_relic": "选择幕首遗物", &"between_acts": "进入下一幕"}
	%PhaseLabel.text = titles.get(flow.phase, "生成路线")
	if flow.shop != null: %PhaseLabel.text += " · %d 金币" % flow.shop.gold
	var depth := 0
	var row_count := act.rows + 1 if act != null else 16
	var current := flow.inspect_node(flow.current_node_id)
	if current != null:
		depth = clampi(current.row, 0, row_count)
	%ProgressLabel.text = "第 %02d / %02d 层  ·  已完成 %d 个节点" % [depth, row_count, flow.completed_nodes.size()]
	_map_view.update_state(flow, selected_id)
	_show_detail()
	_room_panel.visible = flow.phase in [&"in_room", &"between_acts", &"won", &"lost", &"error"]
	var terminal := flow.phase in [&"between_acts", &"won", &"lost", &"error"]
	%DetailText.visible = not terminal
	_enter.visible = not terminal
	_room_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL if terminal else Control.SIZE_FILL
	_room_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_continue.visible = flow.phase in [&"in_room", &"between_acts"]
	_continue.disabled = not _continue.visible
	_continue.text = "领取 %d 金币 · 继续" % flow.room_gold_reward() if flow.room_gold_reward() > 0 else "继续"
	if flow.phase == &"in_room":
		var kind := flow.current_room_type()
		_room_title.text = "当前房间 · " + String(TYPE_NAMES.get(kind, "章首"))
		_room_text.text = ROOM_TEXT.get(kind, "点击继续推进流程。")
		var event := flow.current_event()
		if kind == &"event" and event != null:
			_room_title.text = event.display_name
			_room_text.text = event.description + "\n\n此事件仅推进流程。"
		if choice_room:
			_continue.visible = false
			_room_text.text = event.description + "\n\n" + flow.event_result_text
		elif act.recruitment_act:
			_room_text.text = (event.description if event != null else "打开旅途中的补给箱，领取金币用于下一次招募。") + "\n\n领取 %d 金币。确认后到账一次。" % flow.room_gold_reward()
			if act.relics_enabled and kind == &"treasure" and current.row == act.treasure_row:
				_room_text.text += "\n" + preload("res://scripts/relics/relic_catalog.gd").reward_description(&"treasure", act.recruitment_max_grade + 1)
	elif flow.phase == &"between_acts":
		_room_title.text = act.display_name + " · 已通过"
		_continue.text = "进入 · " + flow.campaign_acts[flow.act_index + 1].display_name
		_room_text.text = "首领已击败。队伍、金币、装备、遗物与剩余牌库带入下一幕。\n\n" + flow.summary_text()
	elif flow.phase == &"won":
		_room_title.text = "三幕冒险通关" if not flow.campaign_acts.is_empty() else "本幕通关"
		_room_text.text = "最终首领已击败，本次冒险结束。\n\n" + flow.summary_text()
	elif flow.phase == &"lost":
		_room_title.text = "本局结束"
		_room_text.text = "战败或平局结束本次旅途，可重新开局。\n\n" + flow.summary_text()
	elif flow.phase == &"error":
		_room_title.text = "流程诊断"
		_room_text.text = flow.last_error + "\n\n种子：" + flow.root_seed
	var stats := ""
	if flow.map != null:
		stats = "整图随机类型  "
		for kind: StringName in [&"elite", &"shop", &"rest_site", &"unknown"]:
			stats += "%s %s/%s  " % [TYPE_NAMES[kind], flow.map.actual_counts.get(kind, 0), flow.map.targets.get(kind, 0)]
		%Diagnostics.tooltip_text = "\n".join(flow.diagnostics)
		if act.recruitment_act: stats = "%s  |  每场满状态  |  数值为测试配置" % act.display_name
	%Diagnostics.text = stats
	if flow.phase == &"choosing_relic":
		if not relic_view.visible: _open_relics()
	elif flow.last_relic_reward != &"" and flow.current_room_type() in [&"elite", &"treasure"]:
		var notice_key := "%s:%d" % [flow.run_id, flow.visit_id]
		if notice_key != _relic_notice_key:
			_relic_notice_key = notice_key
			_open_relics()
	if map_ui != null: map_ui.refresh()


func _show_detail() -> void:
	var node := flow.inspect_node(selected_id)
	_enter.disabled = selected_id not in flow.get_available_nodes()
	_enter.text = "确认进入 · 路线锁定" if not _enter.disabled else "当前房间未完成" if flow.phase == &"in_room" else "选择可进入的后继节点"
	if node == null:
		%DetailTitle.text = "路线尚未就绪"
		%DetailText.text = "生成诊断显示在下方。"
		return
	var original: String = TYPE_NAMES.get(node.map_type, "未知")
	%DetailTitle.text = original if node.row == 0 else "%02d 层 · %s" % [node.row, original]
	var status := "已完成" if node.id in flow.completed_nodes else "可以进入" if node.id in flow.get_available_nodes() else "正在进行" if node.id == flow.current_node_id else "仅查看 · 当前不可进入"
	var text := "[color=#92b2bd]%s[/color]\n\n" % status
	var encounter := node.encounter
	if node.map_type == &"unknown":
		if node.resolved_type == &"":
			text += "进入时揭示房间。可能为战斗、商店、宝箱或事件。\n\n确认后锁定路线，结果只解析一次。"
			if act.recruitment_act: text = "[color=#92b2bd]%s[/color]\n\n进入时揭示战斗、金币宝箱或选择事件。确认后锁定路线，结果只解析一次。" % status
		else:
			text += "已揭示：[b]%s[/b]\n\n" % TYPE_NAMES.get(node.resolved_type, "事件")
			if node.resolved_event != null:
				text += node.resolved_event.display_name + "\n" + node.resolved_event.description + "\n"
			encounter = node.resolved_encounter
	elif node.map_type not in [&"monster", &"elite", &"boss"]:
		text += String(ROOM_TEXT.get(node.map_type, "流程占位房间。"))
		if act.recruitment_act:
			text = "[color=#92b2bd]%s[/color]\n\n" % status
			text += "幕首获得 %d 金币，通过招募补充队伍。" % (act.entry_gold if flow.act_index > 0 else 50) if node.map_type == &"ancient" else "金币宝箱：领取 %d 金币，在后续战后商店使用。" % act.treasure_gold
			if act.relics_enabled and node.map_type == &"ancient": text += "\n先从三件高品质遗物中选择一件，决定本局构筑方向。"
			if act.relics_enabled and node.map_type == &"treasure" and node.row == act.treasure_row: text += "\n" + preload("res://scripts/relics/relic_catalog.gd").reward_description(&"treasure", act.recruitment_max_grade + 1)
	if encounter != null:
		text += THREAT_INFO.describe_node(flow, selected_id)
		text += "\n进入后调整我方编成，确认布阵后自动战斗。"
		if act.recruitment_act:
			var gold_reward := act.battle_gold_base + act.battle_gold_per_row * node.row
			if node.map_type == &"elite": gold_reward += act.elite_gold_bonus
			if node.map_type == &"boss": gold_reward += act.boss_gold_bonus
			text += "\n\n胜利奖励：%d 金币，并开启一次商店。" % gold_reward
			if act.relics_enabled and node.map_type == &"elite": text += "\n" + preload("res://scripts/relics/relic_catalog.gd").reward_description(&"elite", act.recruitment_max_grade + 1)
	%DetailText.text = PAPER.readable_bbcode(text)
