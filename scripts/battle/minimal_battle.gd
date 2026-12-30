extends Control
## Input is accepted only during formation. Timer changes pacing, never rules.

signal battle_started
signal battle_finished(result: RoomResult)
signal result_confirmed(result: RoomResult)

@export var roster: CharacterRoster
@export var formation: FormationDefinition
@export var rules: BattleRules
@export var battle_seed: int = 20261030

@onready var _phase_label: Label = %PhaseLabel
@onready var _status: Label = %Status
@onready var _detail: Label = %SelectionDetail
@onready var _speed_label: Label = %SpeedLabel
@onready var _start_button: Button = %StartButton
@onready var _return_button: Button = %ReturnButton
@onready var _log: RichTextLabel = %BattleLog
@onready var _timer: Timer = $ActionTimer

const Opening := preload("res://scripts/ui/opening_forecast.gd")
var simulation: BattleSimulation
const THREAT_INFO := preload("res://scripts/run/threat_breakdown.gd")
var mode: StringName = &"formation"
var placements: Dictionary = {2: 0, 4: 1, 5: 3, 6: 4, 8: 2}
var enemy_placements: Dictionary = {2: 0, 4: 0, 5: 0, 6: 0, 8: 0}
var selected_character: int = 0
var promotions: Dictionary = {}
var available_roster: Array[int] = []
var _cells: Dictionary = {}
var _roster_buttons: Array[Button] = []
var _last_actor: StringName = &""
var _last_target: StringName = &""
var _overtime_announced: bool = false
var flow_mode: bool = false
var run_hearts := -1
var defeat_cost := 1
var encounter: EncounterDefinition
var _room_context: RoomResult
var _frozen_result: RoomResult
var _confirmed: bool = false
var _equipment_definitions := EquipmentDefinition.load_catalog()
var _buff_button: Button
var _buff_dialog: ColorRect
var _buff_close: Button
var _buff_detail: RichTextLabel
var formation_ui: Node
const PAPER := preload("res://scripts/ui/paper_ui.gd")
# Off-tree encounter previews never attach a stage. Allocate it only at scene startup.
@onready var stage := preload("res://scripts/ui/battle_stage.gd").new()


## Called before entering the tree. Enemy definitions never use player roster indices.
func configure_run(value: EncounterDefinition, layout: Dictionary, seed_value: int, context: RoomResult, hearts_left: int = -1) -> void:
	flow_mode = true
	run_hearts = hearts_left
	encounter = value
	placements = layout.duplicate()
	battle_seed = seed_value
	_room_context = context
	promotions = context.player_promotions.duplicate(true)
	available_roster = context.available_roster.duplicate()
	if not available_roster.is_empty(): selected_character = available_roster[0]


func _ready() -> void:
	if get_tree().get_first_node_in_group("field_guides") == null:
		add_child(preload("res://scripts/ui/field_guide.gd").new())
	for team: StringName in [BattleSimulation.ALLY, BattleSimulation.ENEMY]:
		_cells[team] = {}
		var grid: GridContainer = %AllyGrid if team == BattleSimulation.ALLY else %EnemyGrid
		for cell: Button in grid.get_children():
			var slot := int(String(cell.name).trim_prefix("Slot"))
			_cells[team][slot] = cell
			cell.pressed.connect(_on_slot_pressed.bind(team, slot))
	for index: int in range(roster.characters.size()):
		var button: Button = preload("res://scripts/ui/portrait_card.gd").new()
		button.name = "Roster%d" % index
		button.custom_minimum_size = Vector2(0, 32)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.toggle_mode = true
		%Roster.add_child(button)
		_roster_buttons.append(button)
		button.visible = not flow_mode or index in available_roster
		button.text = roster.characters[index].display_name
		button.pressed.connect(_on_roster_pressed.bind(index))
	_start_button.pressed.connect(start_battle)
	_start_button.tooltip_text = "左键观看战斗 · 右键直接结算，保留逐手记录"
	_start_button.gui_input.connect(_quick_battle)
	_return_button.pressed.connect(return_to_formation)
	if flow_mode:
		var strip := preload("res://scripts/ui/relic_strip.gd").new()
		var layout_box := get_node("Margin/Layout")
		layout_box.add_child(strip)
		layout_box.move_child(strip, layout_box.get_node("Header").get_index() + 1)
		strip.sync(_room_context.relic_ids)
	_timer.one_shot = true
	_timer.timeout.connect(_next_visual_action)
	if encounter != null and (not encounter.battle_buffs.is_empty() or not encounter.order.is_empty()):
		_buff_button = Button.new()
		_buff_button.name = "EncounterBuffButton"
		_buff_button.text = "强化详情"
		_start_button.get_parent().add_child(_buff_button)
		PAPER.Motion.button(_buff_button)
		_buff_dialog = ColorRect.new()
		_buff_dialog.color = Color("142924ac")
		add_child(_buff_dialog)
		_buff_dialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel", PAPER.extra_style("reward_panel", 28))
		_buff_dialog.add_child(panel)
		panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		panel.offset_left = -330
		panel.offset_right = 330
		panel.offset_top = -230
		panel.offset_bottom = 230
		var body := VBoxContainer.new()
		body.add_theme_constant_override("separation", 12)
		panel.add_child(body)
		var title := Label.new()
		title.text = "本场威胁 · 敌阵与强化效果"
		PAPER.Journal.heading(title,24)
		title.add_theme_color_override("font_color", PAPER.JADE)
		body.add_child(title)
		_buff_detail = RichTextLabel.new()
		_buff_detail.custom_minimum_size = Vector2(560, 300)
		_buff_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_buff_detail.add_theme_font_size_override("normal_font_size", 18)
		body.add_child(_buff_detail)
		_buff_close = Button.new()
		_buff_close.text = "关闭 · 返回战场"
		_buff_close.custom_minimum_size.y = 42
		_buff_close.size_flags_horizontal = Control.SIZE_SHRINK_END
		body.add_child(_buff_close)
		PAPER.Motion.button(_buff_close)
		_buff_close.pressed.connect(func() -> void:
			_buff_dialog.hide()
			_buff_button.grab_focus())
		_buff_dialog.hide()
		_buff_button.pressed.connect(func() -> void:
			_buff_detail.text = _encounter_threat_text()
			_buff_detail.scroll_to_line(0)
			_buff_dialog.show()
			PAPER.Motion.enter(panel)
			_buff_close.grab_focus())
	%PromoteA.pressed.connect(promote_selected.bind(&"A"))
	%PromoteB.pressed.connect(promote_selected.bind(&"B"))
	%PromoteA.get_parent().visible = not flow_mode
	formation_ui = preload("res://scripts/ui/formation_interaction.gd").new()
	add_child(formation_ui)
	formation_ui.setup(self)
	add_child(stage)
	if flow_mode:
		stage.relic_strip.sync(_room_context.relic_ids)
		stage.hearts = run_hearts
	stage.completed.connect(_on_playback_complete)
	stage.confirmed.connect(return_to_formation)
	_preview()
	if flow_mode:
		_return_button.text = "继续冒险"
		if simulation.phase != &"running":
			call_deferred(&"_report_error", simulation.last_error)
	_start_button.grab_focus()


func _unhandled_key_input(event: InputEvent) -> void:
	if _buff_dialog != null and _buff_dialog.visible and event.is_action_pressed(&"ui_cancel"):
		_buff_dialog.hide()
		_buff_button.grab_focus()
		get_viewport().set_input_as_handled()


func _create_party(layout: Dictionary, team: StringName) -> Dictionary:
	var party: Dictionary = {}
	if flow_mode and team == &"enemy":
		return encounter.create_party() if encounter != null else party
	for slot: int in formation.slots_for(team):
		if layout.has(slot):
			var index := int(layout[slot])
			if index < 0 or index >= roster.characters.size():
				return {}
			if flow_mode and team == &"ally" and index not in available_roster: return {}
			var definition := roster.characters[index]
			party[slot] = RunUnit.create(definition, StringName("%s:%s" % [team, definition.definition_id]) if flow_mode and team == &"ally" else StringName("%s:%d:%s" % [team, slot, definition.definition_id]))
			if team == &"ally":
				_apply_promotion(party[slot], index)
				if flow_mode: EquipmentInventory.apply_snapshot(party[slot], index, _room_context.equipment_snapshot, _equipment_definitions)
	return party


func _apply_promotion(recruit: RunUnit, index: int) -> void:
	if not promotions.has(index): return
	recruit.imprints = promotions[index].get("imprints",{}).duplicate()
	for tier in range(int(promotions[index].tier)):
		recruit.promote(StringName(promotions[index].route))
	if int(promotions[index].get("grade", 0)) == 3: recruit.apply_s_grade()


func selected_recruit() -> RunUnit:
	return preview_recruit(selected_character)

func preview_recruit(index: int) -> RunUnit:
	var recruit := RunUnit.create(roster.characters[index], &"preview")
	_apply_promotion(recruit, index)
	if flow_mode: EquipmentInventory.apply_snapshot(recruit, index, _room_context.equipment_snapshot, _equipment_definitions)
	return recruit


func resume_preparation(context: RoomResult) -> void:
	if not flow_mode or mode != &"formation" or context.run_id != _room_context.run_id or context.visit_id != _room_context.visit_id: return
	_room_context = context
	placements = context.player_layout.duplicate()
	promotions = context.player_promotions.duplicate(true)
	available_roster = context.available_roster.duplicate()
	_preview()


func update_equipment(snapshot_value: Dictionary) -> void:
	if not flow_mode or mode != &"formation": return
	_room_context.equipment_snapshot = snapshot_value.duplicate(true)
	_preview()


func promote_selected(route: StringName) -> bool:
	if flow_mode or mode != &"formation": return false
	var recruit := selected_recruit()
	if not recruit.promote(route): return false
	promotions[selected_character] = {"route": String(route), "tier": recruit.promotion_tier}
	_preview()
	return true


func _new_simulation() -> BattleSimulation:
	var battle := BattleSimulation.new()
	battle.formation = formation.duplicate(true) as FormationDefinition
	battle.rules = rules.duplicate(true) as BattleRules
	var active_relics: Array[StringName] = []
	if flow_mode: active_relics.assign(_room_context.relic_ids)
	if not battle.start(_create_party(placements, &"ally"), _create_party(enemy_placements, &"enemy"), battle_seed, active_relics):
		_status.text = "无法开始：" + battle.last_error
	return battle


func _preview() -> void:
	simulation = _new_simulation()
	_phase_label.text = "01  布阵"
	_log.clear()
	_log.append_text("点击角色查看资料；从右侧拖入阵型上阵，阵内拖动换位。\n开战后自动结算，鼠标停留在角色上可查看生命和气势。")
	if encounter != null and not encounter.battle_buffs.is_empty():
		_log.append_text("\n\n本场 BUFF：" + preload("res://scripts/run/encounter_buff_catalog.gd").describe(encounter.battle_buffs))
	_status.text = "左键开始观看 · 右键点「开始战斗」直接结算并保留记录" if formation_ui == null or not formation_ui.editing else "点击查看 · 拖动上阵 / 换位 · 拖回右侧下阵"
	if placements.is_empty(): _status.text = "阵型为空 · 从右侧拖入至少一名角色后开战"
	_refresh()


func _on_roster_pressed(index: int) -> void:
	if mode != &"formation" or index < 0 or index >= roster.characters.size() or (flow_mode and index not in available_roster):
		return
	if formation_ui != null and formation_ui.gear != null and formation_ui.gear.click_portrait(index): return
	selected_character = index
	_refresh()
	if formation_ui != null: formation_ui.inspect_character(index)


func _on_slot_pressed(team: StringName, slot: int) -> void:
	if mode != &"formation" or team != BattleSimulation.ALLY or not formation.is_open(slot):
		return
	if formation_ui != null: formation_ui.click_slot(slot)


func placement_error(index: int, slot: int) -> String:
	if mode != &"formation" or not formation.is_open(slot) or index < 0 or index >= roster.characters.size():
		return "此处不能放置角色"
	if flow_mode and index not in available_roster: return "只能上阵已招募角色"
	if roster.characters[index].profession == CharacterDefinition.Profession.SPIRIT_MEDIUM:
		for occupied: int in placements:
			if occupied != slot and int(placements[occupied]) != index and roster.characters[int(placements[occupied])].profession == CharacterDefinition.Profession.SPIRIT_MEDIUM:
				return "同一阵营最多上阵一名通灵师"
	return ""


func switch_formation(pattern: String) -> bool:
	if mode != &"formation" or not FormationDefinition.PATTERNS.has(pattern): return false
	if pattern == formation.display_name or get_viewport().gui_is_dragging(): return false
	formation = formation.with_pattern(pattern)
	placements.clear()
	_last_actor = &""
	_last_target = &""
	formation_ui.reset_selection()
	_preview()
	_status.text = "已切换至%s · 全员下阵，穿戴装备保留" % pattern
	return true


func remove_character(index: int) -> bool:
	if mode != &"formation": return false
	for slot: int in placements:
		if int(placements[slot]) == index:
			placements.erase(slot)
			_preview()
			return true
	return false


func place_character(index: int, slot: int) -> bool:
	var error := placement_error(index, slot)
	if not error.is_empty():
		if mode == &"formation": _status.text = error
		return false
	var old_slot := -1
	for occupied: int in placements:
		if int(placements[occupied]) == index:
			old_slot = occupied
			break
	if old_slot == slot:
		return true
	if old_slot >= 0:
		if placements.has(slot):
			placements[old_slot] = placements[slot]
		else:
			placements.erase(old_slot)
	placements[slot] = index
	selected_character = index
	_last_actor = &""
	_last_target = &""
	_preview()
	return true


func _quick_battle(event: InputEvent) -> void:
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_RIGHT or not event.pressed: return
	if mode != &"formation" or _start_button.disabled or get_viewport().gui_is_dragging(): return
	_start_button.accept_event()
	start_battle()
	if mode == &"battle": stage.skip()

func start_battle() -> void:
	if flow_mode and is_inside_tree() and not is_visible_in_tree(): return
	if mode != &"formation":
		return
	if placements.is_empty():
		_status.text = "请先上阵至少一名角色"
		return
	simulation = _new_simulation()
	if simulation.phase != &"running":
		if flow_mode:
			_report_error(simulation.last_error)
		return
	mode = &"battle"
	battle_started.emit()
	_overtime_announced = false
	_log.clear()
	_log.append_text("战斗开始 · 种子 %d · %s先手\n" % [battle_seed,
		"我方" if simulation.first_team == &"ally" else "敌方"])
	_status.text = "自动战斗中 · 布阵已锁定"
	if encounter != null and not encounter.battle_buffs.is_empty():
		_log.append_text("本场 BUFF：" + preload("res://scripts/run/encounter_buff_catalog.gd").names(encounter.battle_buffs) + "\n")
	if flow_mode and not _room_context.relic_ids.is_empty():
		_log.append_text("本局遗物：\n" + preload("res://scripts/relics/relic_catalog.gd").describe(_room_context.relic_ids) + "\n")
	_refresh()
	$Margin.hide()
	simulation.effects.trace_enabled = true
	var intro := "绿色与红色为双方生命，金色为气势"
	if encounter != null and not encounter.battle_buffs.is_empty():
		intro = "敌方强化  " + EncounterBuffCatalog.names(encounter.battle_buffs)
	if encounter != null and not encounter.order.is_empty():
		intro = preload("res://scripts/run/field_order.gd").brief(encounter.order)
		_log.append_text(intro+"\n")
	for entry: Dictionary in simulation.events:
		if entry.type == &"difficulty_triggered": _log.append_text("  %s\n" % entry.message)
	stage.begin(simulation,intro,encounter)


func _on_playback_complete() -> void:
	if mode != &"battle": return
	if simulation.phase == &"finished":
		_finish_battle()
		_refresh()
	else:
		_timer.start(0.01)


func _next_visual_action() -> void:
	if mode != &"battle": return
	if stage.paused:
		_timer.start(0.05)
		return
	if stage.fast_forward:
		for i in 12:
			if mode != &"battle": return
			_advance_battle()
		if mode == &"battle": _timer.start(0.01)
	else:
		_advance_battle(true)


func _advance_battle(animate: bool = false) -> void:
	if mode != &"battle":
		return
	simulation.effects.presentation.clear()
	var event_cursor := simulation.events.size()
	var event := simulation.step()
	if simulation.overtime_active and not _overtime_announced:
		_overtime_announced = true
		_log.append_text("\n已进入超限阶段：每次出手结束，行动者直接扣除 %d%% 最大生命。\n" % roundi(rules.overtime_hp_loss_ratio * 100.0))
	if event.get("type") in [&"attack", &"skill"]:
		_last_actor = event.actor
		_last_target = event.target
		var resolution: Dictionary = event.resolution
		var outcomes := {&"MISS": "未命中", &"BLOCK": "格挡", &"CRITICAL": "暴击", &"NORMAL": "命中", &"IMMUNE": "免疫"}
		var skill_name := "气势技" if bool(event.ultimate) else "普攻"
		var extra_label := Opening.extra(event)
		if not extra_label.is_empty(): extra_label += "·"
		if event.type == &"skill":
			_log.append_text("[%d-%d] %s%s %s → %s · %s\n" % [
				event.round, event.action, extra_label, event.actor_name, skill_name, event.target_name,
				"额外出手 +%d" % int(event.extra_count) if event.extra_granted else "效果已结算",
			])
		else:
			_log.append_text("[%d-%d] %s%s %s → %s · %s %d%s%s\n" % [
				event.round, event.action, extra_label, event.actor_name, skill_name, event.target_name,
				outcomes[resolution.outcome], event.hp_lost, " · 阵亡" if int(event.hp_after) == 0 else "",
				" · 额外出手 +%d" % int(event.extra_count) if event.extra_granted else "",
			])
		for hit: Dictionary in event.get("targets", []).slice(1):
			_log.append_text("  → %s · %s %d\n" % [hit.target_name, outcomes[hit.resolution.outcome], hit.hp_lost])
		if int(event.get("direct_hp_lost", 0)) > 0:
			_log.append_text("  超限扣血：%s -%d 生命%s\n" % [event.actor_name,
				event.direct_hp_lost, " · 阵亡" if int(event.actor_hp_after_cost) == 0 else ""])
	for index: int in range(event_cursor, simulation.events.size()):
		var update: Dictionary = simulation.events[index]
		if update.type == &"relic_triggered":
			_log.append_text("  %s · %s\n" % [update.actor_name,Opening.relic_text(update)])
		elif update.type == &"relic_support":
			_log.append_text("  %s · %s\n" % [Opening.caption(simulation,update.entity),update.label])
		elif update.type == &"team_link":
			_log.append_text("  " + preload("res://scripts/ui/opening_forecast.gd").link_text(simulation,update) + "\n")
		elif update.type == &"equipment_morale":
			_log.append_text("  %s · %s\n" % [Opening.caption(simulation,update.entity),Opening.gear_text(update)])
		elif update.type == &"imprint_triggered":
			_log.append_text("  " + Opening.imprint_text(simulation,update) + "\n")
		elif update.type == &"difficulty_triggered":
			_log.append_text("  第 %d 回合 · %s\n" % [update.round,update.message])
		elif update.type == &"field_order":
			_log.append_text("  %s · %s\n" % [simulation._find_entity(update.entity).display_name,update.label])
		elif update.type == &"encounter_buff_triggered":
			var outcome: String = update.get("blocked_reason","")
			if outcome.is_empty():
				var stat := "生命" if update.buff_id in [&"rebirth",&"triage"] else "额外出手" if update.buff_id == &"impatience" else "气势"
				outcome = "%s +%d" % [stat,update.amount]
			_log.append_text("  【%s】%s · %s\n" % [EncounterBuffCatalog.DATA[update.buff_id][0],update.actor_name,outcome])
		elif update.type == &"spirit_transformed":
			_log.append_text("  通灵：%s · 第%d次 · 消耗%d魂，剩余%d魂 · %s恢复满血%s%s\n" % [
				update.actor_name, update.transform_count, update.souls_spent, update.souls_after,
				"复生并" if update.revived else "",
				" · 解除控制/禁疗" if update.cleared_control or update.cleared_healing_block else "",
				" · 立刻出手 +1" if update.immediate_granted else ""])
		elif update.type == &"spirit_state_reset":
			_log.append_text("  战斗结束：通灵状态与魂数已重置。\n")
		elif update.type in [&"control_applied", &"control_blocked"]:
			_log.append_text("  %s：%s\n" % [KeywordRuntime.control_name(update) if update.type == &"control_applied" else "控制保护抵消"+KeywordRuntime.control_name(update)+"（仍按额度积魂）", simulation._find_entity(update.target).display_name])
		elif update.type == &"immunity_consumed":
			_log.append_text("  %s消耗 1 次，保护 %d 人\n" % ["共御" if update.shared else "攻击免疫", update.protected.size()])
	if animate or stage.fast_forward:
		stage.play(simulation,event,simulation.events.slice(event_cursor))
		if animate: return
		stage.playing = false
	if simulation.phase == &"finished":
		_finish_battle()
	if mode != &"battle" or not stage.fast_forward: _refresh()


func _finish_battle() -> void:
	_timer.stop()
	stage.playing = false
	mode = &"result"
	_status.text = "%s · %d 大回合 / %d 次出手" % [
		_result_text(), simulation.round_number, simulation.action_number,
	]
	if not flow_mode: _status.text += " · 可以重新布阵"
	_log.append_text("\n" + _status.text + "\n")
	print("BATTLE_RESULT: %s rounds=%d actions=%d seed=%d" % [
		simulation.result, simulation.round_number, simulation.action_number, battle_seed,
	])
	if flow_mode and _frozen_result == null:
		var outcomes := {&"ally": &"victory", &"enemy": &"defeat", &"draw": &"draw"}
		_freeze_result(outcomes.get(simulation.result, &"error"), simulation.last_error)
	stage.finish(simulation,_result_text(),_return_button.text if flow_mode else "重新布阵",_log.text)


func _report_error(message: String) -> void:
	_timer.stop()
	stage.hide()
	$Margin.show()
	mode = &"result"
	_status.text = "战斗诊断：" + message
	_log.append_text("\n" + _status.text + "\n")
	_freeze_result(&"error", message)
	_refresh()


func _freeze_result(outcome: StringName, diagnostic: String) -> void:
	if _frozen_result != null:
		return
	_frozen_result = RoomResult.new()
	_frozen_result.run_id = _room_context.run_id
	_frozen_result.visit_id = _room_context.visit_id
	_frozen_result.node_id = _room_context.node_id
	_frozen_result.outcome = outcome
	_frozen_result.diagnostic = diagnostic
	_frozen_result.player_layout = placements.duplicate()
	_frozen_result.player_promotions = promotions.duplicate(true)
	_frozen_result.available_roster = available_roster.duplicate()
	_frozen_result.equipment_snapshot = _room_context.equipment_snapshot.duplicate(true)
	_frozen_result.relic_ids = _room_context.relic_ids.duplicate()
	if simulation != null: _frozen_result.equipment_metrics = EquipmentInventory.battle_metrics(simulation, roster)
	if _frozen_result.costs_heart() and run_hearts > 0:
		# Preview only. The run commits the loss once the player confirms this exact result.
		stage.heart_lost = true
		stage.hearts_spent = mini(run_hearts, defeat_cost if outcome == &"defeat" else 1)
		stage.hearts = run_hearts - stage.hearts_spent
		_return_button.text = "重整再战" if stage.hearts > 0 else "结束本局"
		_log.append_text("失去 %d 颗心，剩余 %d 颗。\n" % [stage.hearts_spent, stage.hearts])
	else:
		_return_button.text = "继续冒险" if outcome == &"victory" else "查看诊断" if outcome == &"error" else "结束本局"
	battle_finished.emit(_frozen_result)


func return_to_formation() -> void:
	if mode == &"battle":
		return
	if flow_mode:
		if mode == &"result" and not _confirmed and _frozen_result != null:
			_confirmed = true
			stage.exit_button.disabled = true
			_return_button.disabled = true
			result_confirmed.emit(_frozen_result)
		return
	_timer.stop()
	stage.hide()
	$Margin.show()
	mode = &"formation"
	_last_actor = &""
	_last_target = &""
	_preview()


func _encounter_threat_text() -> String:
	var guard := THREAT_INFO.guard_for(encounter,simulation.units)
	var text := encounter.display_name + "\n" + encounter.description + "\n\n"
	text += THREAT_INFO.details(encounter,guard)
	if not encounter.battle_buffs.is_empty():
		text += "\n\n本场特殊 BUFF · 仅当前战斗有效\n" + EncounterBuffCatalog.describe(encounter.battle_buffs)
	return text


func _encounter_buff_text() -> String:
	if mode != &"formation" and simulation.effects != null: return simulation.encounter_buff_runtime.describe()
	return (preload("res://scripts/run/field_order.gd").describe(encounter.order)+"\n"+EncounterBuffCatalog.describe(encounter.battle_buffs)).strip_edges()


func _refresh() -> void:
	var editable := mode == &"formation"
	if _buff_button != null:
		_buff_button.tooltip_text = _encounter_buff_text()
		if _buff_dialog.visible: _buff_detail.text = _encounter_threat_text()
	_start_button.disabled = not editable or placements.is_empty()
	_return_button.disabled = mode != &"result"
	if flow_mode and _confirmed:
		_return_button.disabled = true
	if mode == &"battle":
		_phase_label.text = "02  %s · 第 %d 回合 / %d 次出手" % [
			"超限扣血" if simulation.overtime_active else "自动战斗",
			simulation.round_number, simulation.action_number]
		if simulation.overtime_active:
			_status.text = "超限阶段 · 敌我每次出手后直接扣除自身 %d%% 最大生命" % roundi(rules.overtime_hp_loss_ratio * 100.0)
	elif mode == &"result":
		_phase_label.text = "03  " + _result_text()
	_speed_label.text = "先手速度  我方 %d  /  敌方 %d  ·  %s先手" % [
		simulation.team_speeds.get(&"ally", 0), simulation.team_speeds.get(&"enemy", 0),
		"我方" if simulation.first_team == &"ally" else "敌方",
	]
	if editable and placements.is_empty(): _speed_label.text = "阵型为空 · 上阵后计算先手速度"
	for team: StringName in [BattleSimulation.ALLY, BattleSimulation.ENEMY]:
		var preview_party := _create_party(enemy_placements, &"enemy") if editable and placements.is_empty() and team == &"enemy" else {}
		for slot: int in range(1, 10):
			var fighter := simulation.get_unit(team, slot)
			if preview_party.has(slot): fighter = BattleUnit.create_from_run(preview_party[slot], StringName("enemy:%d" % slot), team, StringName(str(slot)), -1, rules.initial_morale)
			var chosen := editable and team == &"ally" and int(placements.get(slot, -1)) == selected_character
			var active := fighter != null and fighter.entity_id in [_last_actor, _last_target]
			_cells[team][slot].present(slot, formation.action_order(slot,team), fighter,
				editable and team == &"ally", chosen, active)
			if fighter != null and simulation.effects != null: _cells[team][slot].tooltip_text += "\n" + simulation.effects.describe(fighter)
			if editable and fighter != null:
				var detail := "%s  ·  %d 号位" % ["我方" if team == &"ally" else "敌方", slot]
				if team == &"ally": detail += "  ·  出手 %d" % formation.action_order(slot,team)
				var guide := preload("res://scripts/ui/field_guide.gd")
				guide.bind_to(_cells[team][slot], guide.unit_data.bind(fighter, detail, PAPER.battle_role(fighter)))
	for index: int in range(_roster_buttons.size()):
		_roster_buttons[index].disabled = not editable
		_roster_buttons[index].button_pressed = editable and index == selected_character
	var character := roster.characters[selected_character]
	var recruit := selected_recruit()
	var stats := recruit.get_stats()
	_detail.text = "%s · %s · %s\n生命 %d  物攻 %d  魔攻 %d  双防 %d/%d  速度 %d\n普攻：%s　大招：%s" % [
		recruit.display_name, character.profession_name(), "基础" if recruit.promotion_tier == 0 else "%s 路线 · %d 阶" % [recruit.promotion_route, recruit.promotion_tier],
		stats.max_hp, stats.physical_attack, stats.magic_attack, stats.physical_defense, stats.magic_defense, stats.speed,
		recruit.get_basic_skill().summary(), recruit.get_ultimate_skill().summary()]
	_detail.tooltip_text = recruit.describe_build()
	if flow_mode:
		_detail.text = "%s 级 · " % RecruitmentShop.GRADES[int(promotions.get(selected_character, {}).get("grade", 0))] + _detail.text
		var boundary: String = preload("res://scripts/run/public_threat_info.gd").growth_boundary(character, int(promotions.get(selected_character, {}).get("grade", 0)))
		if not boundary.is_empty():
			_detail.text += "\n" + boundary
			_detail.tooltip_text += "\n" + boundary
	for route: StringName in [&"A", &"B"]:
		var button: Button = %PromoteA if route == &"A" else %PromoteB
		button.text = "%s → %s" % [route, recruit.promotion_name(route)]
		button.disabled = not editable or character.build_path.is_empty() or recruit.promotion_tier >= 2 or (recruit.promotion_tier > 0 and recruit.promotion_route != route)
		var candidate := selected_recruit()
		candidate.promote(route)
		button.tooltip_text = candidate.describe_build()
	if formation_ui != null: formation_ui.refresh()


func _result_text() -> String:
	match simulation.result:
		&"ally": return "胜利"
		&"enemy": return "战败"
		&"draw": return "平局"
	return "结算异常"
