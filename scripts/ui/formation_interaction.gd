extends Node
## Presentation and pointer gestures. The battle controller owns all roster mutations.

const Paper := preload("res://scripts/ui/paper_ui.gd")
const ACCENT := Color("dda45c")
const MUTED := Color("68776b")
var battle
var roster_panel: PanelContainer
var roster_scroll: ScrollContainer
var search: LineEdit
var count_label: Label
var empty_label: Label
var bench: PanelContainer
var bench_label: Label
var inspect_popup: PopupPanel
var inspect_title: Label
var inspect_body: RichTextLabel
var deploy_button: Button
var remove_button: Button
var close_button: Button
var enemy_popup: PopupPanel
var enemy_button: Button
var enemy_body: RichTextLabel
var enemy_grid: GridContainer
var pending_character := -1
var dragging_character := -1
var focus_return: Control
var markers: Dictionary = {}
var last_drag_end := -1000
var drag_committed := false
var shade: ColorRect
var drag_source: Control
var board_hint: Label
var editing := false
var edit_button: Button
var done_button: Button
var back_button: Button
var only_bench := false
var equipment_popup: PopupPanel
var equipment_title: Label
var equipment_body: RichTextLabel
var equipment_focus: Control
var filter_all: Button
var filter_bench: Button


func setup(controller: Control) -> void:
	battle = controller
	name = "FormationInteraction"
	set_process(false)
	battle.theme = Paper.theme(battle.theme)
	battle.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var background := TextureRect.new()
	background.texture = Paper.texture("woodland")
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	Paper.full(background, battle)
	battle.move_child(background, 1)
	battle.get_node("Margin/Layout/Header/Title").add_theme_color_override("font_color", Paper.IVORY)
	battle.get_node("Margin/Layout/Header/Title").add_theme_font_size_override("font_size", 26)
	battle.get_node("%PhaseLabel").add_theme_color_override("font_color", Paper.IVORY)
	battle.get_node("%SpeedLabel").add_theme_color_override("font_color", Paper.INK)
	battle.get_node("%Status").add_theme_color_override("font_color", Paper.INK)
	battle.get_node("%Status").add_theme_font_size_override("font_size", 14)
	battle._log.add_theme_stylebox_override("normal", Paper.style("panel_light", 12))
	battle._log.size_flags_vertical = Control.SIZE_FILL
	battle._log.custom_minimum_size.y = 76
	for side in ["Ally", "Enemy"]:
		var panel: PanelContainer = battle.get_node("Margin/Layout/Boards/" + side)
		panel.add_theme_stylebox_override("panel", Paper.style("panel_light", 16))
		panel.get_node("Content/Heading/Direction").add_theme_color_override("font_color", Paper.MUTED)
	var header: HBoxContainer = battle.get_node("Margin/Layout/Header")
	back_button = _button(header, "‹", finish_editing)
	back_button.custom_minimum_size = Vector2(48, 42)
	back_button.text = "‹"
	Paper.card_styles(back_button)
	header.move_child(back_button, 0)
	var footer: HBoxContainer = battle._start_button.get_parent()
	edit_button = _button(footer, "调整布阵", open_editor)
	done_button = _button(footer, "✓  完成布阵", finish_editing)
	done_button.custom_minimum_size.x = 210
	battle._start_button.text = "开始战斗"
	battle._start_button.custom_minimum_size = Vector2(180, 44)
	var boards: HBoxContainer = battle.get_node("Margin/Layout/Boards")
	boards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var ally: Control = boards.get_node("Ally")
	ally.size_flags_stretch_ratio = 2.3
	var grid: GridContainer = battle.get_node("%AllyGrid")
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	battle.get_node("%EnemyGrid").size_flags_vertical = Control.SIZE_EXPAND_FILL
	for cell: Button in battle.get_node("%EnemyGrid").get_children(): cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for slot: int in battle._cells[&"ally"]:
		var cell: Button = battle._cells[&"ally"][slot]
		cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
		cell.set_drag_forwarding(_slot_drag.bind(slot), _can_slot_drop.bind(slot), _slot_drop.bind(slot))
		var marker := Panel.new()
		marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
		marker.add_theme_stylebox_override("panel", _style(Color.TRANSPARENT, ACCENT, 3))
		cell.add_child(marker)
		marker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		marker.hide()
		markers[slot] = marker
	var heading: HBoxContainer = ally.get_node("Content/Heading")
	heading.add_theme_constant_override("separation", 12)
	enemy_button = _button(heading, "侦察敌阵", show_enemy)
	board_hint = Label.new()
	board_hint.text = "点击查看资料　·　拖动调整站位"
	board_hint.add_theme_color_override("font_color", MUTED)
	ally.get_node("Content").add_child(board_hint)
	roster_panel = PanelContainer.new()
	roster_panel.name = "FormationRoster"
	roster_panel.custom_minimum_size.x = 300
	roster_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_panel.add_theme_stylebox_override("panel", _style(Color("101b29"), Color("263c4d")))
	boards.add_child(roster_panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	roster_panel.add_child(body)
	count_label = Label.new()
	count_label.add_theme_font_size_override("font_size", 21)
	body.add_child(count_label)
	search = LineEdit.new()
	search.name = "RosterSearch"
	search.placeholder_text = "搜索角色名 / 职业"
	search.clear_button_enabled = true
	search.custom_minimum_size.y = 38
	body.add_child(search)
	var filters := HBoxContainer.new()
	body.add_child(filters)
	filter_all = _button(filters, "全部", _set_filter.bind(false))
	filter_bench = _button(filters, "未上阵", _set_filter.bind(true))
	for tab in [filter_all, filter_bench]:
		tab.custom_minimum_size.y = 32
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.toggle_mode = true
		Paper.card_styles(tab)
		tab.add_theme_color_override("font_color", Paper.INK)
		tab.add_theme_color_override("font_pressed_color", Paper.INK)
		tab.add_theme_color_override("font_hover_color", Paper.INK)
	filter_all.button_pressed = true
	search.text_changed.connect(func(_value: String) -> void: _filter_roster())
	roster_scroll = ScrollContainer.new()
	roster_scroll.name = "RosterScroll"
	roster_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	roster_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	roster_scroll.follow_focus = true
	body.add_child(roster_scroll)
	var roster: GridContainer = battle.get_node("%Roster")
	roster.reparent(roster_scroll)
	roster.columns = 2
	roster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	roster.add_theme_constant_override("h_separation", 8)
	roster.add_theme_constant_override("v_separation", 8)
	for index: int in range(battle._roster_buttons.size()):
		var card: Button = battle._roster_buttons[index]
		card.custom_minimum_size = Vector2(0, 148)
		card.clip_text = true
		card.add_theme_font_size_override("font_size", 17)
		card.set_drag_forwarding(_roster_drag.bind(index), _can_bench_drop, _bench_drop)
		card.focus_entered.connect(func() -> void: roster_scroll.ensure_control_visible(card))
	empty_label = Label.new()
	empty_label.text = "没有匹配的角色"
	empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(empty_label)
	bench = PanelContainer.new()
	bench.name = "BenchDropZone"
	bench.custom_minimum_size.y = 36
	bench.add_theme_stylebox_override("panel", _style(Color("142d36"), ACCENT))
	body.add_child(bench)
	bench_label = Label.new()
	bench_label.text = "拖回此处下阵 · 保留角色与装备"
	bench_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bench_label.add_theme_font_size_override("font_size", 12)
	bench_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bench.add_child(bench_label)
	for target: Control in [roster_panel, body, roster_scroll, roster, bench]:
		target.set_drag_forwarding(Callable(), _can_bench_drop, _bench_drop)
	battle.get_node("%SelectionDetail").hide()
	battle.get_node("Margin/Layout/Footer/Hint").text = "点击查看 · 拖动布阵"
	battle._start_button.get_parent().move_child(battle._start_button, -1)
	battle.get_node("%Status").autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	shade = ColorRect.new()
	shade.color = Color(0.01, 0.02, 0.04, 0.65)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	battle.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.hide()
	_make_inspector()
	_make_enemy_popup()
	_make_equipment_popup()
	for team in battle._cells:
		for cell: Button in battle._cells[team].values():
			cell.equipment_inspected.connect(_show_equipment)


func _style(background: Color, border: Color, _width: int = 1) -> StyleBox:
	return Paper.outline(border) if background.a == 0.0 else Paper.style("panel_light", 14)


func _button(parent: Node, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 40
	parent.add_child(button)
	button.pressed.connect(action)
	return button


func _popup(popup_name: String) -> PopupPanel:
	var popup := PopupPanel.new()
	popup.name = popup_name
	popup.theme = battle.theme
	popup.add_theme_stylebox_override("panel", _style(Color("111f2e"), ACCENT))
	battle.add_child(popup)
	popup.visibility_changed.connect(func() -> void:
		shade.visible = (inspect_popup != null and inspect_popup.visible) or (enemy_popup != null and enemy_popup.visible) or (equipment_popup != null and equipment_popup.visible))
	return popup


func _make_inspector() -> void:
	inspect_popup = _popup("CharacterInspector")
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	inspect_popup.add_child(body)
	inspect_title = Label.new()
	inspect_title.add_theme_font_size_override("font_size", 24)
	body.add_child(inspect_title)
	inspect_body = RichTextLabel.new()
	inspect_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inspect_body.add_theme_font_size_override("normal_font_size", 18)
	inspect_body.selection_enabled = true
	body.add_child(inspect_body)
	# Standalone promotion tools stay available, but no longer occupy the formation board.
	battle.get_node("%PromoteA").get_parent().reparent(body)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	body.add_child(actions)
	deploy_button = _button(actions, "选择格位", _begin_placement)
	deploy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	remove_button = _button(actions, "下阵", _remove_selected)
	close_button = _button(actions, "关闭 · Esc", inspect_popup.hide)
	inspect_popup.popup_hide.connect(_restore_focus)


func _make_enemy_popup() -> void:
	enemy_popup = _popup("FormationEnemyPreview")
	var body := VBoxContainer.new()
	enemy_popup.add_child(body)
	var title := Label.new()
	title.text = "敌阵侦察 · 前排 ← → 后排"
	title.add_theme_font_size_override("font_size", 22)
	body.add_child(title)
	enemy_grid = GridContainer.new()
	enemy_grid.columns = 3
	enemy_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(enemy_grid)
	for source: Button in battle.get_node("%EnemyGrid").get_children():
		var cell: Button = preload("res://scenes/battle/battle_slot.tscn").instantiate()
		cell.name = source.name
		cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
		enemy_grid.add_child(cell)
	enemy_body = RichTextLabel.new()
	enemy_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	enemy_body.add_theme_font_size_override("normal_font_size", 17)
	body.add_child(enemy_body)
	_button(body, "返回布阵 · Esc", enemy_popup.hide)
	enemy_popup.popup_hide.connect(func() -> void: enemy_button.grab_focus())


func _show_popup(popup: PopupPanel, wanted: Vector2i) -> void:
	var bounds: Vector2 = battle.get_viewport_rect().size
	popup.popup_centered(Vector2i(mini(wanted.x, int(bounds.x) - 48), mini(wanted.y, int(bounds.y) - 48)))


func refresh() -> void:
	var preparing: bool = battle.mode == &"formation"
	if not preparing: editing = false
	var editable: bool = preparing and editing
	roster_panel.visible = editable
	for side in ["Ally", "Enemy"]:
		battle.get_node("Margin/Layout/Boards/" + side + "/Content/Heading").custom_minimum_size.y = 40 if preparing and not editing else 26
	battle.get_node("Margin/Layout/Boards/Ally").size_flags_stretch_ratio = 2.3 if editable else 1.0
	enemy_button.visible = preparing and not editing
	enemy_button.text = "敌阵详情"
	board_hint.hide()
	battle._return_button.visible = battle.mode == &"result"
	battle._start_button.visible = preparing and not editing
	edit_button.visible = preparing and not editing
	done_button.visible = editable
	back_button.visible = editable
	battle.get_node("Margin/Layout/Footer/Hint").text = ""
	battle.get_node("Margin/Layout/Boards/Enemy").visible = not editable
	battle.get_node("%BattleLog").visible = not preparing
	battle.get_node("%SpeedLabel").visible = not editable
	battle.get_node("Margin/Layout/Header/Title").text = "调整布阵" if editable else "出战准备" if preparing else "战斗"
	if preparing:
		battle._phase_label.text = "出战准备" if editable else (battle.encounter.display_name if battle.encounter != null else "格挡阵 · 双方预览")
		if battle.encounter != null and not battle.encounter.battle_buffs.is_empty() and not editable:
			battle._phase_label.text += " · " + EncounterBuffCatalog.names(battle.encounter.battle_buffs)
	var title: Label = battle.get_node("Margin/Layout/Boards/Ally/Content/Heading/Title")
	title.text = "已上阵 %d / 5" % battle.placements.size() if editable else "我方阵容 · %d / 5" % battle.placements.size()
	if not editable:
		pending_character = -1
		if not preparing: inspect_popup.hide()
		enemy_popup.hide()
		if not preparing: equipment_popup.hide()
		_clear_markers()
	for team in battle._cells:
		for slot: int in battle._cells[team]:
			var cell: Button = battle._cells[team][slot]
			cell.set_preparing(preparing)
			var records: Array = [{}, {}, {}]
			if team == &"ally" and battle.flow_mode and battle.placements.has(slot):
				for record: Dictionary in battle._room_context.equipment_snapshot.values():
					if int(record.owner) == int(battle.placements[slot]) and int(record.slot) >= 0 and int(record.slot) < 3:
						records[int(record.slot)] = record
			cell.set_equipment(records, battle._equipment_definitions)
	count_label.text = "角色"

	for index: int in range(battle._roster_buttons.size()):
		var card: Button = battle._roster_buttons[index]
		var definition: CharacterDefinition = battle.roster.characters[index]
		var slot := _slot_of(index)
		var grade: String = RecruitmentShop.GRADES[int(battle.promotions.get(index, {}).get("grade", 0))] if battle.flow_mode else "试用"
		var display_name := definition.display_name
		if preparing and battle.promotions.has(index):
			var recruit := RunUnit.create(definition, &"roster_card")
			battle._apply_promotion(recruit, index)
			display_name = recruit.display_name
		card.present(definition, display_name, grade, slot)
		card.tooltip_text = "%s · %s\n点击查看当前属性与完整技能；拖动上阵或换位" % [display_name, definition.display_name]
	_filter_roster()
	if inspect_popup.visible: _update_inspector()


func _filter_roster() -> void:
	var query := search.text.strip_edges().to_lower()
	var visible_count := 0
	for index: int in range(battle._roster_buttons.size()):
		var definition: CharacterDefinition = battle.roster.characters[index]
		var owned: bool = not battle.flow_mode or index in battle.available_roster
		var matches: bool = query.is_empty() or query in (definition.display_name + definition.profession_name() + String(battle._roster_buttons[index].get_meta("search_name", ""))).to_lower()
		battle._roster_buttons[index].visible = owned and matches and (not only_bench or _slot_of(index) < 0)
		if owned and matches and (not only_bench or _slot_of(index) < 0): visible_count += 1
	empty_label.visible = visible_count == 0


func _slot_of(index: int) -> int:
	for slot: int in battle.placements:
		if int(battle.placements[slot]) == index: return slot
	return -1


func inspect_character(index: int) -> void:
	if battle.mode != &"formation" or battle.get_viewport().gui_is_dragging() or Time.get_ticks_msec() - last_drag_end < 150: return
	pending_character = -1
	battle.selected_character = index
	focus_return = battle.get_viewport().gui_get_focus_owner()
	_update_inspector()
	inspect_body.scroll_to_line(0)
	_show_popup(inspect_popup, Vector2i(650, 570))
	close_button.grab_focus()


func _update_inspector() -> void:
	var recruit: RunUnit = battle.selected_recruit()
	var stats := recruit.get_stats()
	var index: int = battle.selected_character
	var slot := _slot_of(index)
	inspect_title.text = "%s · %s" % [recruit.display_name, "上阵 %d 号位" % slot if slot > 0 else "候补"]
	inspect_body.text = "%s\n%s\n\n生命 %d　速度 %d\n物攻 %d　魔攻 %d\n物防 %d　魔防 %d\n暴击 %.0f%%　抗暴 %.0f%%\n破击 %.0f%%　格挡 %.0f%%\n命中 %.0f%%　闪避 %.0f%%\n\n当前技能与效果\n%s" % [
		battle.roster.characters[index].profession_name(), "基础" if recruit.promotion_tier == 0 else "%s 路线 · 晋升 %d 阶" % [recruit.promotion_route, recruit.promotion_tier],
		stats.max_hp, stats.speed, stats.physical_attack, stats.magic_attack, stats.physical_defense, stats.magic_defense,
		stats.critical_rate * 100, stats.anti_critical_rate * 100, stats.break_rate * 100, stats.block_rate * 100, stats.hit_rate * 100, stats.evasion_rate * 100, recruit.describe_build()]
	if battle.flow_mode:
		inspect_body.text = "%s 级 · " % RecruitmentShop.GRADES[int(battle.promotions.get(index, {}).get("grade", 0))] + inspect_body.text
		var equipment: PackedStringArray = []
		for record: Dictionary in battle._room_context.equipment_snapshot.values():
			if int(record.owner) == index:
				var item: EquipmentDefinition = battle._equipment_definitions.get(String(record.definition))
				if item != null: equipment.append(item.display_name)
		inspect_body.text += "\n\n已装备（%d / 3）\n%s" % [equipment.size(), "\n".join(equipment) if not equipment.is_empty() else "暂无装备"]
		var boundary: String = preload("res://scripts/run/public_threat_info.gd").growth_boundary(battle.roster.characters[index], int(battle.promotions.get(index, {}).get("grade", 0)))
		if not boundary.is_empty(): inspect_body.text += "\n\n" + boundary
	deploy_button.visible = editing
	remove_button.visible = editing
	deploy_button.text = "调整站位 · 选择格位" if slot > 0 else "上阵 · 选择格位"
	remove_button.disabled = slot < 0


func _restore_focus() -> void:
	if is_instance_valid(focus_return) and focus_return.is_visible_in_tree(): focus_return.grab_focus()


func _begin_placement() -> void:
	editing = true
	battle._refresh()
	pending_character = battle.selected_character
	inspect_popup.hide()
	battle._status.text = "选择目标格位 · 已占用位置会换位 / 替换 · Esc 取消"
	for slot: int in markers:
		markers[slot].visible = battle.placement_error(pending_character, slot).is_empty()
	battle._cells[&"ally"][battle.formation.ordered_slots[0]].grab_focus()


func _remove_selected() -> void:
	inspect_popup.hide()
	if battle.remove_character(battle.selected_character): battle._status.text = "已下阵 · 角色与装备保留在本局"


func click_slot(slot: int) -> void:
	if Time.get_ticks_msec() - last_drag_end < 150: return
	if not editing:
		if battle.placements.has(slot): inspect_character(int(battle.placements[slot]))
		return
	if pending_character >= 0:
		if battle.place_character(pending_character, slot):
			pending_character = -1
			_clear_markers()
	elif battle.placements.has(slot):
		battle._on_roster_pressed(int(battle.placements[slot]))
	else:
		battle._status.text = "从右侧拖入角色；或点击角色资料中的「上阵」后选择格位"


func show_enemy() -> void:
	if battle.mode != &"formation": return
	var party: Dictionary = battle._create_party(battle.enemy_placements, &"enemy")
	enemy_body.text = "敌方技能\n"
	if battle.encounter != null:
		enemy_body.text = battle.encounter.display_name + "\n" + battle.encounter.description + "\n\n"
		if not battle.encounter.battle_buffs.is_empty(): enemy_body.text += "本场 BUFF\n" + EncounterBuffCatalog.describe(battle.encounter.battle_buffs) + "\n\n"
	for cell: Button in enemy_grid.get_children():
		var slot := int(String(cell.name).trim_prefix("Slot"))
		var fighter: BattleUnit = battle.simulation.get_unit(&"enemy", slot)
		if fighter == null and party.has(slot): fighter = BattleUnit.create_from_run(party[slot], StringName("enemy:%d" % slot), &"enemy", StringName(str(slot)), -1, battle.rules.initial_morale)
		cell.present(slot, battle.formation.action_order(slot), fighter, false, false, false)
		cell.set_preparing(true)
		if party.has(slot): enemy_body.text += "%d 号位 · %s\n\n" % [slot, party[slot].describe_build()]
	enemy_body.scroll_to_line(0)
	_show_popup(enemy_popup, Vector2i(760, 610))
	enemy_popup.get_child(0).get_child(-1).grab_focus()


func _slot_drag(_position: Vector2, slot: int) -> Variant:
	return _drag(int(battle.placements.get(slot, -1)), battle._cells[&"ally"][slot])


func _roster_drag(_position: Vector2, index: int) -> Variant:
	return _drag(index, battle._roster_buttons[index])


func _drag(index: int, source: Control) -> Variant:
	if not editing or battle.mode != &"formation" or index < 0 or (battle.flow_mode and index not in battle.available_roster): return null
	pending_character = -1
	dragging_character = index
	drag_committed = false
	drag_source = source
	drag_source.self_modulate.a = 0.45
	var ghost := PanelContainer.new()
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.add_theme_stylebox_override("panel", _style(Color("183c48"), ACCENT, 2))
	var label := Label.new()
	label.text = battle.roster.characters[index].display_name + "\n松开以放置 · Esc 取消"
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.add_child(label)
	source.set_drag_preview(ghost)
	bench_label.text = "松开下阵 · 保留角色与装备" if _slot_of(index) > 0 else "拖到左侧亮起的格位上阵"
	set_process(true)
	return {"kind": &"formation_character", "owner": battle.get_instance_id(), "index": index}


func _valid_payload(data: Variant) -> bool:
	return editing and battle.mode == &"formation" and data is Dictionary and data.get("kind") == &"formation_character" and data.get("owner") == battle.get_instance_id() and data.get("index") is int and int(data.index) >= 0 and int(data.index) < battle.roster.characters.size() and (not battle.flow_mode or int(data.index) in battle.available_roster)


func _can_slot_drop(_position: Vector2, data: Variant, slot: int) -> bool:
	return _valid_payload(data) and battle.placement_error(int(data.index), slot).is_empty()


func _slot_drop(position: Vector2, data: Variant, slot: int) -> void:
	if not _can_slot_drop(position, data, slot): return
	var old_slot := _slot_of(int(data.index))
	var occupied: bool = battle.placements.has(slot)
	if battle.place_character(int(data.index), slot):
		drag_committed = true
		battle._status.text = "站位未变" if old_slot == slot else "已交换站位" if old_slot > 0 and occupied else "已替换 · 原角色返回候补" if occupied else "已上阵到 %d 号位" % slot
		var target: Control = battle._cells[&"ally"][slot]
		target.self_modulate = Color("b0ffeb")
		create_tween().tween_property(target, "self_modulate", Color.WHITE, 0.22)


func _can_bench_drop(_position: Vector2, data: Variant) -> bool:
	return _valid_payload(data) and _slot_of(int(data.index)) > 0


func _bench_drop(position: Vector2, data: Variant) -> void:
	if _can_bench_drop(position, data) and battle.remove_character(int(data.index)):
		drag_committed = true
		battle._status.text = "已下阵 · 角色与装备保留在本局"


func _process(_delta: float) -> void:
	# Only pointer feedback is sampled while dragging. Roster / stats update on mutations.
	if dragging_character < 0: return
	var point: Vector2 = battle.get_global_mouse_position()
	var message := "松开到阵型外取消 · 阵容尚未改变"
	for slot: int in markers:
		var error: String = battle.placement_error(dragging_character, slot)
		var hovered: bool = battle._cells[&"ally"][slot].get_global_rect().has_point(point)
		markers[slot].visible = error.is_empty() or hovered
		markers[slot].modulate = Color("ff9d78") if not error.is_empty() else Color.WHITE if hovered else Color(1, 1, 1, 0.25)
		if hovered:
			message = error if not error.is_empty() else "松开交换站位" if battle.placements.has(slot) and _slot_of(dragging_character) > 0 else "松开替换 · 原角色返回候补" if battle.placements.has(slot) else "松开上阵到 %d 号位" % slot
	if roster_panel.get_global_rect().has_point(point) and _slot_of(dragging_character) > 0: message = "松开返回候补 · 角色与装备保留"
	battle._status.text = message


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and dragging_character >= 0:
		get_viewport().gui_cancel_drag()
	if what == NOTIFICATION_DRAG_END and dragging_character >= 0:
		last_drag_end = Time.get_ticks_msec()
		dragging_character = -1
		set_process(false)
		if is_instance_valid(drag_source): drag_source.self_modulate = Color.WHITE
		drag_source = null
		_clear_markers()
		bench_label.text = "拖回此处下阵 · 保留角色与装备"
		if not drag_committed: battle._status.text = "已取消拖动 · 阵容未改变"


func _clear_markers() -> void:
	for marker: Panel in markers.values():
		marker.hide()
		marker.modulate = Color.WHITE


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and pending_character >= 0:
		pending_character = -1
		_clear_markers()
		battle._status.text = "已取消放置 · 阵容未改变"
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_cancel") and editing and not inspect_popup.visible and not enemy_popup.visible and not equipment_popup.visible:
		finish_editing()
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if dragging_character >= 0 and event.is_action_pressed(&"ui_cancel"):
		get_viewport().gui_cancel_drag()
		get_viewport().set_input_as_handled()


func open_editor() -> void:
	if battle.mode != &"formation": return
	editing = true
	battle._status.text = "拖动角色调整站位 · 点击头像查看详情 · 封闭位置不可放置"
	battle._refresh()
	done_button.grab_focus()

func finish_editing() -> void:
	if battle.mode != &"formation": return
	if battle.get_viewport().gui_is_dragging(): battle.get_viewport().gui_cancel_drag()
	editing = false
	pending_character = -1
	inspect_popup.hide()
	enemy_popup.hide()
	equipment_popup.hide()
	battle._status.text = "查看双方阵容与本场威胁，准备好后开始战斗"
	battle._refresh()
	edit_button.grab_focus()

func _set_filter(bench_only: bool) -> void:
	only_bench = bench_only
	filter_all.button_pressed = not bench_only
	filter_bench.button_pressed = bench_only
	_filter_roster()

func _make_equipment_popup() -> void:
	equipment_popup = _popup("FormationEquipmentDetail")
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	equipment_popup.add_child(body)
	equipment_title = Paper.label(body, "", 24)
	equipment_body = RichTextLabel.new()
	equipment_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	equipment_body.add_theme_font_size_override("normal_font_size", 18)
	body.add_child(equipment_body)
	_button(body, "关闭", equipment_popup.hide)
	equipment_popup.popup_hide.connect(func() -> void:
		if is_instance_valid(equipment_focus) and equipment_focus.is_visible_in_tree(): equipment_focus.grab_focus())

func _show_equipment(title: String, description: String) -> void:
	equipment_focus = battle.get_viewport().gui_get_focus_owner()
	equipment_title.text = title
	equipment_body.text = description
	equipment_body.scroll_to_line(0)
	_show_popup(equipment_popup, Vector2i(520, 360))
	equipment_popup.get_child(0).get_child(-1).grab_focus()
