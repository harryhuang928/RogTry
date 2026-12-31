extends Control
## Scene coordinator: owns the run, presents public data, and adapts battle signals.

const PAPER := preload("res://scripts/ui/paper_ui.gd")
const BATTLE_SCENE := preload("res://scenes/battle/minimal_battle.tscn")
const TYPE_NAMES := RunMapView.NAMES
const RELIC_VIEW := preload("res://scripts/ui/relic_view.gd")
const EVENT_VIEW := preload("res://scripts/ui/event_choice_view.gd")
const SECOND_ACT := preload("res://scripts/run/second_act_content.gd")
const THIRD_ACT := preload("res://scripts/run/third_act_content.gd")
const CHALLENGE := preload("res://scripts/run/challenge.gd")
const PROGRESS := preload("res://scripts/run/adventure_progress.gd")
const LOBBY := preload("res://scripts/ui/expedition_lobby.gd")
const CASH := preload("res://scripts/ui/currency.gd")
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
var lobby: LOBBY
var progress: PROGRESS
var selected_difficulty := 0
var settlement := {}
var _abandon: ConfirmationDialog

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
var relic_view: PanelContainer
var _relic_button: HBoxContainer
var _relic_notice_key := ""
var event_view: PanelContainer
var imprint_view := preload("res://scripts/ui/imprint_choice.gd").new()
var map_ui: Node


func _ready() -> void:
	add_child(preload("res://scripts/ui/field_guide.gd").new())
	theme = PAPER.page_theme(theme)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	$Background.color = PAPER.IVORY
	var forest := TextureRect.new()
	forest.texture = PAPER.Journal.image("trail")
	forest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	forest.stretch_mode = TextureRect.STRETCH_SCALE
	PAPER.full(forest, self)
	move_child(forest, 1)
	get_node("MapLayout/Layout/Body/RoutePanel").add_theme_stylebox_override("panel", PAPER.Journal.gap(14))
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
	relic_view = RELIC_VIEW.new()
	relic_view.name = "Relics"
	add_child(relic_view)
	relic_view.chosen.connect(_sync)
	event_view = EVENT_VIEW.new()
	event_view.name = "EventChoice"
	add_child(event_view)
	event_view.changed.connect(_sync)
	event_view.finished.connect(continue_room)
	_relic_button = preload("res://scripts/ui/relic_strip.gd").new()
	get_node("MapLayout/Layout/Toolbar").add_child(_relic_button)
	map_ui = preload("res://scripts/ui/map_interaction.gd").new()
	add_child(map_ui)
	map_ui.setup(self)
	add_child(imprint_view)
	imprint_view.finished.connect(_sync)
	_map_view.node_selected.connect(_activate_map_node)
	_map_view.node_previewed.connect(select_node)
	_map_view.formation_requested.connect(map_ui.show_formation)
	%NewRunButton.pressed.connect(func() -> void: start_new_run())
	%RepeatSeedButton.pressed.connect(func() -> void: start_new_run(_seed_input.text))
	_seed_input.text_submitted.connect(start_new_run)
	%OverviewButton.toggled.connect(_set_overview)
	%DebugButton.pressed.connect(_open_debug)
	%DebugBackButton.pressed.connect(_close_debug)
	_enter.pressed.connect(confirm_enter)
	_continue.pressed.connect(continue_room)
	_map_scroll.resized.connect(_resize_map)
	var opening_seed := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--rogtry-seed="):
			opening_seed = arg.trim_prefix("--rogtry-seed=").strip_edges().left(64)
	# The main scene owns persistent progress. Isolated fixtures never touch the player's save.
	if get_tree().current_scene == self and campaign_enabled:
		enable_lobby()
		if opening_seed.is_empty():
			show_lobby()
			return
	start_new_run(opening_seed)


func enable_lobby(path: String = "") -> void:
	if lobby != null: return
	progress = PROGRESS.new()
	if not path.is_empty(): progress.path = path
	progress.read()
	lobby = LOBBY.new()
	add_child(lobby)
	lobby.departed.connect(func(level: int):
		selected_difficulty = level
		start_new_run())
	_abandon = ConfirmationDialog.new()
	_abandon.title = "返回出发地"
	_abandon.dialog_text = "当前冒险尚未结束。返回难度选择会放弃这支队伍和本局进度，已解锁难度不受影响。"
	_abandon.dialog_autowrap = true
	_abandon.ok_button_text = "放弃本局"
	_abandon.cancel_button_text = "继续冒险"
	_abandon.add_theme_stylebox_override("panel", PAPER.Journal.skin("leaf", 22))
	_abandon.get_label().add_theme_color_override("font_color", PAPER.INK)
	PAPER.Journal.action(_abandon.get_ok_button(), "ember", 18)
	PAPER.Journal.action(_abandon.get_cancel_button(), "jade", 18)
	_abandon.confirmed.connect(show_lobby)
	add_child(_abandon)


func request_lobby() -> void:
	if progress == null: enable_lobby()
	map_ui.close_all()
	if flow.phase in [&"won", &"lost", &"error"]:
		show_lobby()
	else:
		_abandon.popup_centered(Vector2i(430, 210))
		_abandon.get_cancel_button().grab_focus()


func show_lobby() -> void:
	map_ui.close_all()
	_dispose_battle()
	shop_view.hide()
	relic_view.hide()
	event_view.hide()
	_map_layout.hide()
	move_child(lobby, -1)
	lobby.present(progress)


func start_new_run(seed_value: String = "") -> void:
	if lobby != null: lobby.hide()
	settlement = {}
	if map_ui != null: map_ui.close_all()
	if event_view != null: event_view.hide()
	if relic_view != null: relic_view.hide()
	_relic_notice_key = ""
	_dispose_battle()
	_shown_shop_key = ""
	if campaign_enabled and _initial_act != null and _initial_act.id == &"first_act":
		var chapters: Array[ActDefinition] = [_initial_act, SECOND_ACT.create_act(), THIRD_ACT.create_act()]
		flow.start_campaign(chapters, seed_value, selected_difficulty)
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


func open_shop() -> void:
	if _debug_view: return
	var preparing := flow.phase == &"preparing_battle"
	if preparing and (not is_instance_valid(battle_view) or battle_view.formation_ui.editing): return
	var pattern: String = battle_view.formation.display_name if preparing else ""
	var layout: Dictionary = battle_view.placements if preparing else {}
	if not flow.reopen_shop(flow.run_id, flow.visit_id, pattern, layout): return
	_shown_shop_key = ""
	_sync()


func _on_shop_finished() -> void:
	_shown_shop_key = ""
	if flow.phase == &"preparing_battle" and is_instance_valid(battle_view):
		battle_view.resume_preparation(flow.make_result(&"completed"))
		_sync()
		battle_view.formation_ui.shop_button.grab_focus()
		return
	_sync()
	if flow.shop_reason == &"map":
		map_ui.shop_button.grab_focus()
		return
	var available := flow.get_available_nodes()
	if not available.is_empty():
		select_node(selected_id if selected_id in available else available[0])
		if not relic_view.visible: _enter.grab_focus()


func _open_relics() -> void:
	if flow.phase != &"choosing_relic": return
	relic_view.present(flow)
	move_child(relic_view, get_child_count() - 1)


func _equipment_changed() -> void:
	if is_instance_valid(battle_view) and flow.phase == &"preparing_battle":
		battle_view.update_equipment(flow.shop.equipment.snapshot())
	_sync()


func _open_battle() -> void:
	battle_view = BATTLE_SCENE.instantiate() as Control
	battle_view.configure_run(flow.current_encounter(), flow.player_layout, flow.battle_seed(), flow.make_result(&"completed"), flow.hearts)
	battle_view.formation_memory = flow.formation_memory
	if act.formation != null:
		battle_view.formation = flow.active_formation()
	if act.battle_rules != null:
		battle_view.rules = act.battle_rules
	battle_view.battle_started.connect(_on_battle_started.bind(flow.run_id, flow.visit_id))
	battle_view.battle_finished.connect(_on_battle_finished)
	battle_view.result_confirmed.connect(_on_battle_confirmed)
	%BattleHost.add_child(battle_view)
	battle_view.formation_ui.enable_loadout(flow, _equipment_changed)
	battle_view.formation_ui.shop_requested.connect(open_shop)
	_map_layout.hide()
	%BattleHost.show()


func _on_battle_started(source_run_id: String, source_visit_id: int) -> void:
	if source_run_id == flow.run_id and source_visit_id == flow.visit_id and is_instance_valid(battle_view):
		flow.begin_battle(battle_view.formation.display_name,battle_view.placements)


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
	if _map_layout.visible and not %OverviewButton.button_pressed:
		_map_view.focus_current()


func _sync() -> void:
	act = flow.act
	if flow.phase == &"imprinting":
		shop_view.hide()
		event_view.hide()
		_map_layout.hide()
		%BattleHost.hide()
		move_child(imprint_view, get_child_count()-1)
		imprint_view.present(flow)
		return
	imprint_view.hide()
	%ChapterLabel.text = act.display_name if act != null else "章节配置缺失"
	if not flow.campaign_acts.is_empty():
		%ChapterLabel.text += "   ·   " + CHALLENGE.label(flow.difficulty)
	if _map_view.act_map != flow.map:
		_map_view.show_map(flow.map, act.rows if act != null else 15, act.columns if act != null else 7)
	_relic_button.sync(flow.relic_ids, act != null and act.relics_enabled,flow)
	var shopping := flow.phase == &"shopping" and not _debug_view
	%BattleHost.visible = is_instance_valid(battle_view) and not shopping
	shop_view.visible = shopping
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
	map_ui.wallet.visible = flow.shop != null
	map_ui.wallet_icon.visible = flow.shop != null
	if flow.shop != null: map_ui.wallet.text = str(flow.shop.gold)
	var depth := 0
	var row_count := act.rows + 1 if act != null else 16
	var current := flow.inspect_node(flow.current_node_id)
	if current != null:
		depth = clampi(current.row, 0, row_count)
	%ProgressLabel.text = "第 %02d / %02d 关" % [depth, row_count] if depth > 0 else "幕首  ·  共 %d 关" % row_count
	_map_view.update_state(flow, selected_id)
	_enter.disabled = selected_id not in flow.get_available_nodes()
	_room_panel.visible = flow.phase in [&"in_room", &"between_acts", &"won", &"lost", &"error"]
	var terminal := flow.phase in [&"between_acts", &"won", &"lost", &"error"]
	_enter.visible = not terminal
	_room_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL if terminal else Control.SIZE_FILL
	_room_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_continue.visible = flow.phase in [&"in_room", &"between_acts"]
	_continue.disabled = not _continue.visible
	_continue.icon = null
	_continue.text = "继续"
	if flow.room_gold_reward() > 0: CASH.price(_continue,flow.room_gold_reward(),"领取并继续")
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
			var balance := flow.shop.gold if flow.shop != null else 0
			_room_text.text = (event.description if event != null else "补给箱中藏着一袋金币，可以在地图或出战准备时使用。") + "\n\n金币   %d  →  %d" % [balance, balance + flow.room_gold_reward()]
			if act.relics_enabled and kind == &"treasure" and current.row == act.treasure_row:
				_room_text.text += "\n" + preload("res://scripts/relics/relic_catalog.gd").reward_description(&"treasure", act.recruitment_max_grade + 1)
	elif flow.phase == &"between_acts":
		_room_title.text = act.display_name + " · 已通过"
		_continue.text = "进入 · " + flow.campaign_acts[flow.act_index + 1].display_name
		_room_text.text = "首领关已通过。剩余爱心、队伍、金币、装备、遗物与牌库带入下一幕。\n\n" + flow.summary_text()
	elif flow.phase in [&"won", &"lost"]:
		if settlement.is_empty() and progress != null:
			settlement = progress.settle(flow)
		var won := flow.phase == &"won"
		_room_title.text = ("三幕冒险通关" if not flow.campaign_acts.is_empty() else "本幕通关") if won else "本局结束"
		var conclusion := "最终首领关已通过。" if won else "本关奖励已结算。三颗心已耗尽，本次冒险失败。"
		if not settlement.is_empty():
			var cap := int(settlement.highest)
			if won:
				conclusion += "  难度 %d  ＋  余心 %d" % [flow.difficulty, flow.hearts]
				conclusion += "\n开放上限  %d  →  %d 级" % [settlement.previous,cap]
				if cap == 100: conclusion += "  ·  已达上限"
				elif settlement.previous == cap: conclusion += "  ·  保留已解锁进度"
			else:
				conclusion += "\n已开放至 %d 级，挑战进度保留。" % cap
			if settlement.save_error: conclusion += "\n进度写入未成功，请检查存储空间。"
		_room_text.text = conclusion + "\n\n" + flow.summary_text()
	elif flow.phase == &"error":
		_room_title.text = "流程诊断"
		_room_text.text = flow.last_error + "\n\n种子：" + flow.root_seed
	if _room_panel.visible:
		_room_text.bbcode_enabled = true
		_room_text.text = CASH.rich(_room_text.text.replace("[","[lb]"))
		_room_text.scroll_to_line(0)
	var stats := ""
	if flow.map != null:
		stats = "整图随机类型  "
		for kind: StringName in [&"elite", &"shop", &"rest_site", &"unknown"]:
			stats += "%s %s/%s  " % [TYPE_NAMES[kind], flow.map.actual_counts.get(kind, 0), flow.map.targets.get(kind, 0)]
		%Diagnostics.tooltip_text = "\n".join(flow.diagnostics)
		if act.recruitment_act: stats = "%s  |  每场满状态  |  数值为测试配置" % act.display_name
	if flow.workshop != null:
		stats = flow.workshop.contract_summary(flow)
		if stats.is_empty(): stats = "首次通过精英关得随机散件  ·  宝藏可选遗物或成装"
		if flow.workshop.supplies > 0:
			stats += "    备战席  ·  装备箱 %d" % flow.workshop.supplies
	%Diagnostics.text = stats
	if flow.phase == &"choosing_relic":
		if not relic_view.visible: _open_relics()
	elif relic_view.visible:
		relic_view.hide()
	if flow.phase != &"choosing_relic" and flow.last_relic_reward != &"" and flow.current_room_type() in [&"elite", &"treasure"]:
		var notice_key := "%s:%d" % [flow.run_id, flow.visit_id]
		if notice_key != _relic_notice_key:
			_relic_notice_key = notice_key
			if _map_layout.visible and map_ui != null:
				map_ui.show_message("获得遗物  ·  " + preload("res://scripts/relics/relic_catalog.gd").name_of(flow.last_relic_reward))
	if map_ui != null: map_ui.refresh()
