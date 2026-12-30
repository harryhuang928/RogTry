extends Node
## Presentation and pointer gestures. The battle controller owns all roster mutations.

const Paper := preload("res://scripts/ui/paper_ui.gd")
const ACCENT := Color("dda45c")
const MUTED := Color("68776b")
var battle
const GUIDE := preload("res://scripts/ui/field_guide.gd")
const J := Paper.Journal
var background: TextureRect
var banner: Label
var pattern_panel: PanelContainer
var portrait_detail: TextureRect
var camp: TextureRect
var pattern_buttons := {}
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
var summary: PanelContainer
var initiative: Label
var speeds: Label
const ORDERS := preload("res://scripts/run/field_order.gd")
var order_hint: Label
var effect_title: Label
var effects: RichTextLabel
var editing := false
var edit_button: Button
var shop_button: Button
signal shop_requested
var done_button: Button
var back_button: Button
var only_bench := false
var equipment_popup: PopupPanel
var equipment_title: Label
var equipment_body: RichTextLabel
var equipment_focus: Control
var filter_all: Button
var filter_bench: Button


var forecast_button: Button
var showing_forecast := false
var _forecast_chosen := false

func _toggle_forecast() -> void:
	showing_forecast = not showing_forecast
	_forecast_chosen = true
	refresh()

func setup(controller: Control) -> void:
	battle = controller
	name = "FormationInteraction"
	set_process(false)
	battle.theme = Paper.page_theme(battle.theme)
	battle.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	background = TextureRect.new()
	background.texture = J.image("canvas")
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_SCALE
	Paper.full(background, battle)
	battle.move_child(background, 1)
	battle.get_node("Margin/Layout/Header/Title").add_theme_color_override("font_color", Paper.IVORY)
	battle.get_node("Margin/Layout/Header/Title").add_theme_font_size_override("font_size", 26)
	battle.get_node("%PhaseLabel").add_theme_color_override("font_color", Paper.IVORY)
	battle.get_node("%Status").add_theme_color_override("font_color", Paper.INK)
	battle.get_node("%Status").add_theme_font_size_override("font_size", 16)
	battle._log.add_theme_stylebox_override("normal", Paper.style("panel_light", 12))
	battle._log.size_flags_vertical = Control.SIZE_FILL
	battle._log.custom_minimum_size.y = 76
	for side in ["Ally", "Enemy"]:
		var panel: PanelContainer = battle.get_node("Margin/Layout/Boards/" + side)
		panel.add_theme_stylebox_override("panel", Paper.style("panel_light", 16))
		panel.get_node("Content/Heading/Direction").add_theme_color_override("font_color", Paper.MUTED)
	var header: HBoxContainer = battle.get_node("Margin/Layout/Header")
	banner = Paper.label(battle,"调整布阵",30,Paper.IVORY)
	banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	banner.offset_left = -173
	banner.offset_right = 173
	banner.offset_top = -4
	banner.offset_bottom = 72
	J.title(banner,33)
	header.get_node("Title").text = ""
	battle.resized.connect(_fit_pages)
	battle.get_node("%SpeedLabel").add_theme_color_override("font_color", Paper.IVORY)
	back_button = _button(header, "‹", finish_editing)
	back_button.custom_minimum_size = Vector2(48, 42)
	back_button.text = "←  出战准备"
	J.action(back_button,"ticket",18)
	header.move_child(back_button, 0)
	var footer: HBoxContainer = battle._start_button.get_parent()
	edit_button = _button(footer, "调整布阵", open_editor)
	done_button = _button(footer, "✓  完成布阵", finish_editing)
	done_button.custom_minimum_size = Vector2(199,50)
	J.action(done_button,"ember",23)
	J.action(battle._start_button,"ember",22)
	battle._status.reparent(footer)
	footer.move_child(battle._status,0)
	battle._status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	battle._status.add_theme_color_override("font_color",Paper.IVORY)
	for caption in [battle._status,battle._phase_label]:
		caption.add_theme_color_override("font_outline_color",Color("113c30"))
		caption.add_theme_constant_override("outline_size",5)
	battle._status.add_theme_stylebox_override("normal",J.gap(10))
	battle.get_node("Margin/Layout/Footer/Hint").hide()
	battle._start_button.text = "开始战斗"
	Paper.Motion.button(battle._start_button)
	battle._start_button.custom_minimum_size = Vector2(180, 44)
	var boards: HBoxContainer = battle.get_node("Margin/Layout/Boards")
	summary = PanelContainer.new()
	summary.custom_minimum_size.x = 340
	summary.add_theme_stylebox_override("panel", Paper.style("panel_dark", 22))
	boards.add_child(summary)
	boards.move_child(summary, 1)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	summary.add_child(column)
	initiative = Paper.label(column, "", 24, Color("ffda91"))
	initiative.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	speeds = Paper.label(column, "", 16, Paper.IVORY)
	speeds.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	forecast_button = _button(column,"查看首轮推演",_toggle_forecast)
	forecast_button.name = "FirstRound"
	forecast_button.custom_minimum_size.y = 34
	forecast_button.tooltip_text = "按当前站位、装备与本场种子试演首轮，调整阵容后会重新计算"
	J.action(forecast_button,"jade",16)
	var effect_bar := HBoxContainer.new()
	column.add_child(effect_bar)
	effect_title = Paper.label(effect_bar,"敌方强化",17,Color("ffda91"))
	effect_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll_tip := Paper.label(effect_bar, "滚动查看  ↓", 13, Color("c5d7ce"))
	scroll_tip.hide()
	effects = RichTextLabel.new()
	effects.bbcode_enabled = true
	effects.size_flags_vertical = Control.SIZE_EXPAND_FILL
	effects.add_theme_color_override("default_color", Paper.IVORY)
	effects.add_theme_font_size_override("normal_font_size", 16)
	effects.add_theme_constant_override("line_separation", 3)
	column.add_child(effects)
	camp = J.miniature(column,0,120)
	camp.custom_minimum_size.y = 148
	camp.size_flags_vertical = Control.SIZE_FILL
	var bar := effects.get_v_scroll_bar()
	bar.changed.connect(func(): scroll_tip.visible = bar.max_value > bar.page + 1.0)
	var actions := HBoxContainer.new()
	column.add_child(actions)
	edit_button.reparent(actions)
	edit_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	battle._start_button.reparent(column)
	battle._start_button.add_theme_font_size_override("font_size", 21)
	battle._start_button.custom_minimum_size.y = 52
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
	enemy_button = _button(actions, "敌阵详情", show_enemy)
	enemy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_panel = PanelContainer.new()
	roster_panel.name = "FormationRoster"
	roster_panel.custom_minimum_size.x = 534
	roster_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_panel.add_theme_stylebox_override("panel", J.gap(7))
	boards.add_child(roster_panel)
	_make_patterns(boards)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 7)
	var toolbar := HBoxContainer.new()
	body.add_child(toolbar)
	roster_panel.add_child(body)
	count_label = Label.new()
	count_label.add_theme_font_size_override("font_size", 21)
	body.add_child(count_label)
	body.move_child(count_label,0)
	J.heading(count_label,27)
	if battle.encounter == null or battle.encounter.order.is_empty(): J.divider(count_label)
	else:
		count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	count_label.custom_minimum_size.y = 40
	order_hint = Paper.label(count_label, "", 15, J.RUST)
	order_hint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	order_hint.offset_left = 94
	order_hint.offset_right = -4
	order_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	order_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	order_hint.clip_text = true
	order_hint.mouse_filter = Control.MOUSE_FILTER_PASS
	order_hint.hide()
	search = LineEdit.new()
	search.name = "RosterSearch"
	search.placeholder_text = "搜索角色名 / 职业"
	search.clear_button_enabled = true
	search.right_icon = J.image("search")
	var rule := StyleBoxFlat.new()
	rule.bg_color = Color.TRANSPARENT
	rule.border_color = Color("97683e")
	rule.border_width_bottom = 1
	rule.set_content_margin_all(6)
	search.add_theme_stylebox_override("normal",rule)
	search.custom_minimum_size.y = 38
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(search)
	var filters := HBoxContainer.new()
	toolbar.add_child(filters)
	filter_all = _button(filters, "全部", _set_filter.bind(false))
	filter_bench = _button(filters, "未上阵", _set_filter.bind(true))
	for tab in [filter_all, filter_bench]:
		tab.custom_minimum_size = Vector2(78, 34)
		tab.add_theme_font_size_override("font_size", 15)
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.toggle_mode = true
		J.brush(tab)
		tab.custom_minimum_size.x = 98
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
	roster.columns = 5
	roster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	roster.add_theme_constant_override("h_separation", 8)
	roster.add_theme_constant_override("v_separation", 8)
	for index: int in range(battle._roster_buttons.size()):
		var card: Button = battle._roster_buttons[index]
		card.custom_minimum_size = Vector2(0, 102)
		Paper.Motion.button(card)
		card.clip_text = true
		card.add_theme_font_size_override("font_size", 17)
		card.set_drag_forwarding(_roster_drag.bind(index), _can_bench_drop.bind(index), _bench_drop.bind(index))
		card.focus_entered.connect(func() -> void: roster_scroll.ensure_control_visible(card))
	empty_label = Label.new()
	empty_label.text = "没有匹配的角色"
	empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(empty_label)
	bench = PanelContainer.new()
	bench.name = "BenchDropZone"
	bench.custom_minimum_size.y = 36
	roster_panel.add_child(bench)
	var dim := StyleBoxFlat.new()
	dim.bg_color = Color("203c35da")
	dim.set_corner_radius_all(10)
	bench.add_theme_stylebox_override("panel", dim)
	bench.hide()
	bench_label = Label.new()
	bench_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bench_label.add_theme_font_size_override("font_size", 22)
	bench_label.add_theme_color_override("font_color", Paper.IVORY)
	bench_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bench_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bench.add_child(bench_label)
	for target: Control in [roster_panel, body, roster_scroll, roster, bench]:
		target.set_drag_forwarding(Callable(), _can_bench_drop, _bench_drop)
	battle.get_node("%SelectionDetail").hide()
	battle.get_node("Margin/Layout/Footer/Hint").text = "点击查看 · 拖动布阵"
	footer.move_child(done_button, -1)
	battle._status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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


func _make_patterns(boards: HBoxContainer) -> void:
	pattern_panel = PanelContainer.new()
	pattern_panel.name = "FormationPatterns"
	pattern_panel.add_theme_stylebox_override("panel",J.gap(2))
	boards.add_child(pattern_panel)
	boards.move_child(pattern_panel,0)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation",4)
	pattern_panel.add_child(list)
	var label := Paper.label(list,"切换阵型",21,Paper.JADE)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.custom_minimum_size.y = 39
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	for pattern: String in FormationDefinition.PATTERNS:
		var b := Button.new()
		b.custom_minimum_size = Vector2(112,39)
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		b.tooltip_text = pattern+" · 无属性加成\n切换后全员下阵，装备保留"
		J.brush(b)
		b.toggle_mode = true
		Paper.Motion.button(b)
		list.add_child(b)
		b.draw.connect(_draw_pattern.bind(b,pattern))
		b.pressed.connect(_choose_pattern.bind(pattern))
		pattern_buttons[pattern] = b
	Paper.label(list,"切阵全员下阵",13,Paper.MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _draw_pattern(b: Button, pattern: String) -> void:
	var s := clampf(b.size.x / 124.0,1.0,1.4)
	var p := Vector2(roundf(10*s),roundf((b.size.y-25*s)/2))
	if not b.button_pressed: b.draw_dashed_line(Vector2(10,b.size.y-1),Vector2(b.size.x-10,b.size.y-1),Color("94683966"),1,4)
	var tint := J.GOLD if b.button_pressed else Paper.JADE
	for slot in range(1,10):
		var cell := Vector2(2-FormationDefinition.depth_of(slot),FormationDefinition.row_of(slot))
		var active: bool = slot in FormationDefinition.PATTERNS[pattern]
		b.draw_rect(Rect2(p+cell*roundf(9*s),Vector2.ONE*roundf(7*s)),tint if active else Color(tint,0.14))
	b.draw_string(J.font(),Vector2(40*s,p.y+19*s),pattern,HORIZONTAL_ALIGNMENT_CENTER,b.size.x-54*s,roundi(18*s),Paper.IVORY if b.button_pressed else Paper.INK)


func _choose_pattern(pattern: String) -> void:
	var previous: String = battle.formation.display_name
	if editing: battle.switch_formation(pattern)
	if previous != battle.formation.display_name:
		Paper.Motion.cascade(battle.get_node("%AllyGrid"))
	for key in pattern_buttons: pattern_buttons[key].set_pressed_no_signal(key == battle.formation.display_name)


func reset_selection() -> void:
	pending_character = -1
	_clear_markers()
	inspect_popup.hide()
	equipment_popup.hide()
	if gear != null: gear.cancel_selection()
	search.clear()
	roster_scroll.scroll_vertical = 0


func _style(background: Color, border: Color, _width: int = 1) -> StyleBox:
	return Paper.outline(border) if background.a == 0.0 else Paper.style("panel_light", 14)


func _button(parent: Node, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 40
	parent.add_child(button)
	Paper.Motion.button(button)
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
	J.heading(inspect_title,26)
	body.add_child(inspect_title)
	inspect_body = RichTextLabel.new()
	inspect_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inspect_body.add_theme_font_size_override("normal_font_size", 18)
	inspect_body.bbcode_enabled = true
	inspect_body.selection_enabled = true
	var spread := HBoxContainer.new()
	spread.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spread.add_theme_constant_override("separation",18)
	body.add_child(spread)
	portrait_detail = Paper.portrait(spread,&"guard",150)
	portrait_detail.custom_minimum_size.x = 160
	portrait_detail.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	inspect_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spread.add_child(inspect_body)
	# Standalone promotion tools stay available, but no longer occupy the formation board.
	battle.get_node("%PromoteA").get_parent().reparent(body)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	body.add_child(actions)
	deploy_button = _button(actions, "选择格位", _begin_placement)
	deploy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	J.action(deploy_button,"ember",19)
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
	var content := HBoxContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 18)
	body.add_child(content)
	enemy_grid = GridContainer.new()
	enemy_grid.columns = 3
	enemy_grid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	content.add_child(enemy_grid)
	for source: Button in battle.get_node("%EnemyGrid").get_children():
		var cell: Button = preload("res://scenes/battle/battle_slot.tscn").instantiate()
		cell.name = source.name
		cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
		enemy_grid.add_child(cell)
	enemy_body = RichTextLabel.new()
	enemy_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	enemy_body.add_theme_font_size_override("normal_font_size", 17)
	enemy_body.custom_minimum_size = Vector2(340, 340)
	enemy_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(enemy_body)
	_button(body, "返回预览 · Esc", enemy_popup.hide)
	enemy_popup.add_child(GUIDE.new())
	enemy_popup.popup_hide.connect(func() -> void: enemy_button.grab_focus())


func _show_popup(popup: PopupPanel, wanted: Vector2i) -> void:
	var bounds: Vector2 = battle.get_viewport_rect().size
	popup.popup_centered(Vector2i(mini(wanted.x, int(bounds.x) - 48), mini(wanted.y, int(bounds.y) - 48)))
	Paper.Motion.enter(popup.get_child(0), Vector2(0, 12))


var gear
var gear_rail: PanelContainer
var reserve: VBoxContainer
var _last_view := ""
var _shown_slots := {}

func enable_loadout(flow: RunFlowState, changed: Callable) -> void:
	var header: HBoxContainer = battle.get_node("Margin/Layout/Header")
	shop_button = _button(header, "商店", func(): shop_requested.emit())
	shop_button.name = "PreparationShop"
	header.move_child(shop_button, 0)
	var hearts := preload("res://scripts/ui/run_hearts.gd").new()
	header.add_child(hearts)
	header.move_child(hearts, back_button.get_index() + 1)
	hearts.sync(flow.hearts)
	J.action(shop_button, "jade", 19)
	gear = preload("res://scripts/ui/gear_controls.gd").new()
	battle.add_child(gear)
	gear.reset(flow)
	gear.moved.connect(changed)
	gear.selecting.connect(func():
		pending_character = -1
		_clear_markers())
	gear.hint.connect(func(message): battle._status.text = message)
	var boards: HBoxContainer = battle.get_node("Margin/Layout/Boards")
	gear_rail = PanelContainer.new()
	var strap := J.skin("strap",9)
	strap.content_margin_top = 55
	strap.content_margin_bottom = 32
	gear_rail.add_theme_stylebox_override("panel",strap)
	boards.add_child(gear_rail)
	boards.move_child(gear_rail,0)
	var body := VBoxContainer.new()
	gear_rail.add_child(body)
	if flow.workshop != null:
		var recipes := _button(body,"图谱",gear.open_recipes)
		recipes.name = "PreparationRecipes"
		recipes.custom_minimum_size = Vector2(48,31)
		J.action(recipes,"jade",15)
		recipes.tooltip_text = "查看合成表 · 拖两件散件到一起即可合成"
	else:
		Paper.label(body,"装备",15,Paper.IVORY).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.x = 54
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	reserve = VBoxContainer.new()
	scroll.add_child(reserve)
	reserve.add_theme_constant_override("separation",8)
	refresh()

func refresh() -> void:
	var preparing: bool = battle.mode == &"formation"
	if not preparing: editing = false
	var editable: bool = preparing and editing
	if gear != null:
		shop_button.visible = preparing and not editing
		shop_button.text = "商店  ·  %d 金币" % gear.flow.shop.gold
		gear_rail.visible = preparing
		if preparing:
			gear.reset(gear.flow)
			for child in reserve.get_children():
				reserve.remove_child(child)
				child.queue_free()
			gear.bag(reserve,42,7)
	pattern_panel.visible = editable
	if editable:
		for pattern in pattern_buttons: pattern_buttons[pattern].set_pressed_no_signal(pattern == battle.formation.display_name)
	roster_panel.visible = editable
	for side in ["Ally", "Enemy"]:
		battle.get_node("Margin/Layout/Boards/" + side + "/Content/Heading").custom_minimum_size.y = 40 if preparing and not editing else 26
	var boards: HBoxContainer = battle.get_node("Margin/Layout/Boards")
	boards.add_theme_constant_override("separation",8 if editable else 20)
	boards.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if preparing else Control.SIZE_FILL
	boards.size_flags_vertical = (Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER) if preparing else Control.SIZE_EXPAND_FILL
	for side in ["Ally", "Enemy"]:
		var panel: PanelContainer = boards.get_node(side)
		if not preparing: panel.custom_minimum_size = Vector2.ZERO
	var order: Dictionary = battle.encounter.order if preparing and battle.encounter != null else {}
	order_hint.visible = editable and not order.is_empty()
	var aligned := PackedStringArray()
	var entry := ""
	if not order.is_empty():
		for slot in range(FormationDefinition.row_of(order.slot)+1,10,3):
			if battle.placements.has(slot):
				aligned.append(battle.preview_recruit(battle.placements[slot]).display_name)
		if order.kind == "drum" and not battle.placements.is_empty():
			for event in battle.simulation.events:
				if event.type != &"field_order": continue
				if event.label == "震鼓 · 眩晕":
					entry = battle.simulation._find_entity(event.entity).display_name+"将被眩晕"
				elif event.label == "震鼓未生效": entry = "震鼓未生效"
				elif event.label == "震鼓被挡 · 号令暂停": entry = "已挡住震鼓，压制两回合"
		order_hint.text = ORDERS.brief(order) if entry.is_empty() else ORDERS.heading(order)+"　"+entry
		order_hint.tooltip_text = ORDERS.describe(order)
	summary.visible = preparing and not editing
	if summary.visible:
		var sim: BattleSimulation = battle.simulation
		initiative.text = "等待上阵" if battle.placements.is_empty() else "我方先手" if sim.first_team == &"ally" else "敌方先手"
		speeds.text = "上阵后计算先手速度" if battle.placements.is_empty() else "我方  %d    ·    速度    ·    %d  敌方" % [sim.team_speeds.get(&"ally", 0), sim.team_speeds.get(&"enemy", 0)]
		effect_title.text = "敌方强化"
		effects.text = "本场无额外强化"
		camp.visible = battle.encounter == null or battle.encounter.battle_buffs.is_empty()
		if battle.encounter != null and not battle.encounter.battle_buffs.is_empty():
			effects.text = EncounterBuffCatalog.describe(battle.encounter.battle_buffs).replace("；下方属性已计入", "")
		if not order.is_empty():
			camp.hide()
			var other := "\n\n"+effects.text if not battle.encounter.battle_buffs.is_empty() else ""
			var lane := "无人，可换位集火" if aligned.is_empty() else "、".join(aligned)
			effect_title.text = ORDERS.describe(order).get_slice("\n",0)
			var lines := PackedStringArray([ORDERS.COUNTERS[order.kind], "我方同路 · " + lane])
			if not entry.is_empty():
				var tint := "90efd6" if "已挡住" in entry else "ffae87"
				lines.append("[color=#%s]开局 · %s[/color]" % [tint,entry])
			var counter := preload("res://scripts/ui/team_link_advice.gd").counter(battle,order,entry)
			if counter: lines.append("[color=#ffda91]"+counter+"[/color]")
			else: lines.append("")
			lines.append(ORDERS.overview(order))
			lines.append(ORDERS.suppression(order))
			lines.append("[color=#ffda91]压制时同路打将领伤害翻倍[/color]")
			lines.append("击倒将领解除号令")
			effects.text = "\n".join(lines) + other
		var warning: bool = not order.is_empty() or (battle.encounter != null and not battle.encounter.battle_buffs.is_empty())
		forecast_button.visible = warning
		if not _forecast_chosen or not warning: showing_forecast = not warning and not battle.placements.is_empty()
		forecast_button.disabled = battle.placements.is_empty()
		forecast_button.text = "查看敌方号令与强化" if showing_forecast else "查看首轮推演"
		if showing_forecast:
			camp.hide()
			effect_title.text = "首轮推演  ·  出手前气势"
			effects.text = battle.first_round().get("text","请先上阵角色")
		effects.scroll_to_line(0)
	enemy_button.visible = preparing and not editing
	enemy_button.text = "敌阵详情"
	battle._return_button.visible = battle.mode == &"result"
	battle._start_button.visible = preparing and not editing
	edit_button.visible = preparing and not editing
	done_button.visible = editable
	back_button.visible = editable
	battle.get_node("Margin/Layout/Footer/Hint").text = ""
	battle.get_node("Margin/Layout/Boards/Enemy").visible = not editable
	battle.get_node("%BattleLog").visible = not preparing
	battle.get_node("%SpeedLabel").visible = not preparing
	banner.text = "调整布阵" if editable else "出战准备" if preparing else "战斗"
	if preparing and not editable and gear != null and gear.flow.battle_attempt > 1:
		banner.text = "再战准备"
	banner.visible = preparing
	if preparing:
		battle._phase_label.text = "" if editable else (battle.encounter.display_name if battle.encounter != null else battle.formation.display_name+" · 双方预览")
		if battle.encounter != null and not battle.encounter.battle_buffs.is_empty() and not editable:
			battle._phase_label.text += " · " + EncounterBuffCatalog.names(battle.encounter.battle_buffs)
	_fit_pages()
	var title: Label = battle.get_node("Margin/Layout/Boards/Ally/Content/Heading/Title")
	var enemy_count: int = battle.encounter.enemy_slots.size() if battle.encounter != null else battle.enemy_placements.size()
	battle.get_node("Margin/Layout/Boards/Enemy/Content/Heading/Title").text = "敌方阵容 · %d 人" % enemy_count
	title.text = "%s · %d / 5" % [battle.formation.display_name,battle.placements.size()]
	if battle._buff_button != null: battle._buff_button.visible = preparing and not editable
	if not editable:
		pending_character = -1
		if not preparing: inspect_popup.hide()
		enemy_popup.hide()
		if not preparing: equipment_popup.hide()
		_clear_markers()
	for team in battle._cells:
		for slot: int in battle._cells[team]:
			var cell: Button = battle._cells[team][slot]
			cell.set_preparing(preparing, editable and team == &"ally")
			var frame_grade := -1
			if team == &"ally" and battle.flow_mode and battle.placements.has(slot):
				var owner: int = battle.placements[slot]
				frame_grade = int(battle.promotions.get(owner, {}).get("grade", 0))
				cell.tooltip_text += "\n%s 级" % RecruitmentShop.GRADES[frame_grade]
			Paper.Quality.apply(cell, frame_grade, Paper.Quality.Kind.FIELD)
			var records: Array = [{}, {}, {}]
			if team == &"ally" and battle.flow_mode and battle.placements.has(slot):
				for record: Dictionary in battle._room_context.equipment_snapshot.values():
					if int(record.owner) == int(battle.placements[slot]) and int(record.slot) >= 0 and int(record.slot) < 3:
						records[int(record.slot)] = record
			cell.set_equipment(records, battle._equipment_definitions)
			if preparing and team == &"enemy": cell.show_opponent()
			var badge := ""
			if preparing and not order.is_empty():
				if team == &"enemy" and slot == order.slot: badge = "将领"
				if team == &"ally" and battle.formation.is_open(slot) and FormationDefinition.row_of(slot)==FormationDefinition.row_of(order.slot): badge = "同路"
			cell.mark_order(badge)
			if gear != null and team == &"ally":
				gear.bind_portrait(cell,battle.placements.get(slot,-1))
				for i in 3:
					var item: Button = cell._items[i]
					if preparing and battle.placements.has(slot):
						var index: int = battle.placements[slot]
						item.disabled = false
						gear.connect_slot(item,gear.at(index,i),index,i)
					else:
						item.set_drag_forwarding(Callable(),Callable(),Callable())
						item.set_meta("gear_uid",-1)
	count_label.text = "备战席"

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
		if battle.flow_mode and editable and index in battle.available_roster:
			if gear != null: gear.bind_portrait(card,index)
			card.show_equipment(index,gear,battle._room_context.equipment_snapshot,battle._equipment_definitions)
		var context := "%s  ·  %s" % [grade + " 级" if battle.flow_mode else grade, "%d 号位" % slot if slot > 0 else "备战席"]
		GUIDE.bind_to(card, _roster_info.bind(index,context))
	_filter_roster()
	var view := "edit" if editable else "preview" if preparing else ""
	if view != _last_view and preparing:
		Paper.Motion.enter(boards.get_node("Ally"), Vector2(-18, 0))
		if editable:
			Paper.Motion.enter(pattern_panel, Vector2(-28, 0))
			Paper.Motion.enter(roster_panel, Vector2(28, 0), 0.04)
		else:
			Paper.Motion.enter(boards.get_node("Enemy"), Vector2(18, 0))
			Paper.Motion.enter(summary, Vector2(0, 18), 0.06)
	elif editable:
		for slot in battle._cells[&"ally"]:
			var old: int = _shown_slots.get(slot, -1)
			var placed: int = battle.placements.get(slot, -1)
			if old == placed: continue
			if placed >= 0: Paper.Motion.accent(battle._cells[&"ally"][slot], 1.075)
			if old >= 0 and old not in battle.placements.values():
				Paper.Motion.accent(battle._roster_buttons[old])
	_last_view = view
	_shown_slots = battle.placements.duplicate()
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
	var grid: GridContainer = battle.get_node("%Roster")
	grid.columns = 6 if visible_count > 15 else 5
	grid.add_theme_constant_override("h_separation",4 if grid.columns == 6 else 8)
	var wash := StyleBoxFlat.new()
	wash.bg_color = Color("ffedccca") if visible_count > 5 else Color.TRANSPARENT
	wash.set_corner_radius_all(9)
	roster_scroll.add_theme_stylebox_override("panel",wash)
	_fit_cards()


func _roster_info(index: int, context: String) -> Dictionary:
	var unit: RunUnit = battle.preview_recruit(index)
	var energy := -1
	if gear != null and gear.flow != null:
		var slot := _slot_of(index)
		var fighter: BattleUnit = battle.simulation.get_unit(&"ally",slot) if slot > 0 else null
		energy = fighter.current_morale if fighter != null else gear.flow.preview_morale(index,unit)
	return GUIDE.unit_data(unit,context,unit.definition_id,{},energy)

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
	_show_popup(inspect_popup, Vector2i(824, 570))
	close_button.grab_focus()


func _update_inspector() -> void:
	var recruit: RunUnit = battle.selected_recruit()
	portrait_detail.texture = Paper.bust(recruit.definition_id)
	var stats := recruit.get_stats()
	var index: int = battle.selected_character
	var slot := _slot_of(index)
	inspect_title.text = "%s · %s" % [recruit.display_name, "上阵 %d 号位" % slot if slot > 0 else "候补"]
	inspect_body.text = "%s\n%s\n\n生命 %d　速度 %d\n物攻 %d　魔攻 %d\n物防 %d　魔防 %d\n暴击 %.0f%%　抗暴 %.0f%%\n破击 %.0f%%　格挡 %.0f%%\n命中 %.0f%%　闪避 %.0f%%\n\n当前技能与效果\n%s" % [
		battle.roster.characters[index].profession_name(), "基础" if recruit.promotion_tier == 0 else "%s 路线 · 晋升 %d 阶" % [recruit.promotion_route, recruit.promotion_tier],
		stats.max_hp, stats.speed, stats.physical_attack, stats.magic_attack, stats.physical_defense, stats.magic_defense,
		stats.critical_rate * 100, stats.anti_critical_rate * 100, stats.break_rate * 100, stats.block_rate * 100, stats.hit_rate * 100, stats.evasion_rate * 100, GUIDE.SHEET.full(recruit)]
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
	if gear != null: gear.cancel_selection()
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
	if gear != null and gear.click_portrait(battle.placements.get(slot,-1)): return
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
		if not battle.encounter.order.is_empty(): enemy_body.text = ORDERS.describe(battle.encounter.order) + "\n\n" + enemy_body.text
		if not battle.encounter.battle_buffs.is_empty(): enemy_body.text += "本场强化\n" + EncounterBuffCatalog.describe(battle.encounter.battle_buffs) + "\n\n"
	for cell: Button in enemy_grid.get_children():
		var slot := int(String(cell.name).trim_prefix("Slot"))
		var fighter: BattleUnit = battle.simulation.get_unit(&"enemy", slot)
		if fighter == null and party.has(slot): fighter = BattleUnit.create_from_run(party[slot], StringName("enemy:%d" % slot), &"enemy", StringName(str(slot)), -1, battle.rules.initial_morale)
		cell.present(slot, battle.formation.action_order(slot,&"enemy"), fighter, false, false, false)
		cell.set_preparing(true)
		cell.show_opponent()
		if battle.encounter != null and slot == battle.encounter.order.get("slot",-1): cell.mark_order("将领")
		Paper.Quality.apply(cell,-1,Paper.Quality.Kind.FIELD)
		if party.has(slot):
			GUIDE.bind_to(cell, GUIDE.unit_data.bind(party[slot], "敌方  ·  %d 号位" % slot, Paper.battle_role(fighter)))
	enemy_body.text += "悬停敌人查看技能，右键固定详情。"
	enemy_body.scroll_to_line(0)
	_show_popup(enemy_popup, Vector2i(760, 610))
	enemy_popup.get_child(0).get_child(-1).grab_focus()


func _slot_drag(_position: Vector2, slot: int) -> Variant:
	return _drag(int(battle.placements.get(slot, -1)), battle._cells[&"ally"][slot])


func _roster_drag(_position: Vector2, index: int) -> Variant:
	return _drag(index, battle._roster_buttons[index])


func _drag(index: int, source: Control) -> Variant:
	if not editing or battle.mode != &"formation" or index < 0 or (battle.flow_mode and index not in battle.available_roster): return null
	if gear != null: gear.cancel_selection()
	pending_character = -1
	dragging_character = index
	drag_committed = false
	drag_source = source
	drag_source.self_modulate.a = 0.45
	var ghost := PanelContainer.new()
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.add_theme_stylebox_override("panel", J.gap())
	Paper.portrait(ghost, battle.roster.characters[index].definition_id, 94).custom_minimum_size.x = 94
	bench.visible = _slot_of(index) > 0
	source.set_drag_preview(ghost)
	bench_label.text = "松开下阵\n保留角色与装备"
	set_process(true)
	return {"kind": &"formation_character", "owner": battle.get_instance_id(), "index": index}


func _valid_payload(data: Variant) -> bool:
	return editing and battle.mode == &"formation" and data is Dictionary and data.get("kind") == &"formation_character" and data.get("owner") == battle.get_instance_id() and data.get("index") is int and int(data.index) >= 0 and int(data.index) < battle.roster.characters.size() and (not battle.flow_mode or int(data.index) in battle.available_roster)


func _can_slot_drop(_position: Vector2, data: Variant, slot: int) -> bool:
	if gear != null and gear._valid(data):
		return gear.can_portrait(_position,data,battle.placements.get(slot,-1),battle._cells[&"ally"][slot])
	return _valid_payload(data) and battle.placement_error(int(data.index), slot).is_empty()


func _slot_drop(position: Vector2, data: Variant, slot: int) -> void:
	if gear != null and gear._valid(data):
		gear.drop_portrait(position,data,battle.placements.get(slot,-1),battle._cells[&"ally"][slot])
		return
	if not _can_slot_drop(position, data, slot): return
	var old_slot := _slot_of(int(data.index))
	var occupied: bool = battle.placements.has(slot)
	if battle.place_character(int(data.index), slot):
		drag_committed = true
		battle._status.text = "站位未变" if old_slot == slot else "已交换站位" if old_slot > 0 and occupied else "已替换 · 原角色返回候补" if occupied else "已上阵到 %d 号位" % slot


func _can_bench_drop(_position: Vector2, data: Variant, index := -1) -> bool:
	if gear != null and index >= 0 and gear._valid(data):
		return gear.can_portrait(_position,data,index,battle._roster_buttons[index])
	return _valid_payload(data) and _slot_of(int(data.index)) > 0


func _bench_drop(position: Vector2, data: Variant, index := -1) -> void:
	if gear != null and index >= 0 and gear._valid(data):
		gear.drop_portrait(position,data,index,battle._roster_buttons[index])
		return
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
		bench.hide()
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
	if gear != null: gear.cancel_selection()
	if battle.mode != &"formation": return
	editing = true
	battle._status.text = "拖动头像上阵或换位　·　悬停查看技能　·　我2 表示我方 2 号位，序1 表示阵内出手顺序第 1"
	battle._refresh()
	done_button.grab_focus()

func finish_editing() -> void:
	if gear != null: gear.cancel_selection()
	if battle.mode != &"formation": return
	if battle.get_viewport().gui_is_dragging(): battle.get_viewport().gui_cancel_drag()
	editing = false
	pending_character = -1
	inspect_popup.hide()
	enemy_popup.hide()
	equipment_popup.hide()
	battle._status.text = "左键开始观看 · 右键点「开始战斗」直接结算并保留记录"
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

func _fit_pages() -> void:
	if not is_instance_valid(roster_panel): return
	var editable: bool = editing and battle.mode == &"formation"
	var boards: HBoxContainer = battle.get_node("Margin/Layout/Boards")
	var margin: MarginContainer = battle.get_node("Margin")
	var header: HBoxContainer = battle.get_node("Margin/Layout/Header")
	var dims: Vector2 = battle.size
	var scale := clampf(minf(dims.x/1280.0,dims.y/720.0),1,1.55)
	background.texture = J.image("journal" if editable else "canvas")
	margin.add_theme_constant_override("margin_top",roundi(4*scale) if editable else 23)
	banner.offset_left = -173*scale
	banner.offset_right = 173*scale
	banner.offset_bottom = 72*scale
	banner.add_theme_font_size_override("font_size",roundi(33*scale))
	done_button.custom_minimum_size = Vector2(199,50)*scale
	done_button.add_theme_font_size_override("font_size",roundi(23*scale))
	back_button.add_theme_font_size_override("font_size",roundi(18*scale))
	battle._status.add_theme_font_size_override("font_size",roundi(16*scale))
	count_label.add_theme_font_size_override("font_size",roundi(27*scale))
	order_hint.add_theme_font_size_override("font_size",roundi(15*scale))
	order_hint.offset_left = 94*scale
	if gear_rail != null:
		gear_rail.custom_minimum_size.x = roundi(72*scale)
		for b: Button in reserve.get_children():
			b.custom_minimum_size = Vector2.ONE*roundi(42*scale)
			b.add_theme_constant_override("icon_max_width",roundi(36*scale))
	_fit_cards()
	margin.add_theme_constant_override("margin_left",(9 if gear_rail != null else 47) if editable else 26)
	margin.add_theme_constant_override("margin_right",roundi(dims.x*0.037) if editable else 26)
	margin.add_theme_constant_override("margin_bottom",10 if editable else 20)
	header.custom_minimum_size.y = roundi(46*scale) if editable else 46
	battle._phase_label.clip_text = true
	battle._phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	battle._phase_label.custom_minimum_size.x = maxf(0,dims.x*0.35-48) if not editable else 0.0
	battle._phase_label.tooltip_text = battle._phase_label.text
	var height := clampf(dims.y*0.746,488,810)
	var span := dims.x*0.445
	boards.size_flags_horizontal = Control.SIZE_FILL if editable else Control.SIZE_SHRINK_CENTER
	pattern_panel.custom_minimum_size.x = roundi(128*scale)
	roster_panel.custom_minimum_size = Vector2(roundi(span+18),height)
	roster_panel.size_flags_horizontal = Control.SIZE_FILL
	var right := J.gap(8)
	right.content_margin_left = 32*scale
	roster_panel.add_theme_stylebox_override("panel",right)
	var ally: PanelContainer = boards.get_node("Ally")
	var enemy: PanelContainer = boards.get_node("Enemy")
	ally.custom_minimum_size = Vector2(391,height) if editable else Vector2(355*scale,484*scale)
	enemy.custom_minimum_size = Vector2(355*scale,484*scale)
	ally.add_theme_stylebox_override("panel",J.gap(6) if editable else Paper.style("panel_light",16))
	for side in [ally,enemy]:
		var heading: HBoxContainer = side.get_node("Content/Heading")
		heading.custom_minimum_size.y = roundi(43*scale)
		J.heading(heading.get_node("Title"),roundi((22 if editable else 19)*scale))
		J.heading(heading.get_node("Direction"),16,Paper.MUTED)
		if not heading.has_node("Flag"):
			var flag := TextureRect.new()
			flag.name = "Flag"
			flag.texture = J.image("flag")
			flag.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			flag.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			flag.mouse_filter = Control.MOUSE_FILTER_IGNORE
			flag.custom_minimum_size.x = 30
			heading.add_child(flag)
			heading.move_child(flag,0)
		heading.get_node("Flag").visible = editable
		var title: Label = heading.get_node("Title")
		title.clip_text = true
		heading.add_theme_constant_override("separation",6)
		if not heading.has_meta("lined"):
			heading.set_meta("lined",true)
			heading.draw.connect(func():
				heading.draw_texture_rect(J.image("rule"),Rect2(0,heading.size.y-2,heading.size.x,2),false))
			heading.resized.connect(heading.queue_redraw)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _fit_cards() -> void:
	if roster_scroll == null: return
	var scale := clampf(minf(battle.size.x/1280.0,battle.size.y/720.0),1.0,1.5)
	var grid: GridContainer = battle.get_node("%Roster")
	var count := 0
	for card in battle._roster_buttons:
		if card.visible: count += 1
	var tall := (133 if count > 10 else 144) if battle.flow_mode else 101
	for card in battle._roster_buttons:
		card.custom_minimum_size.y = roundi(tall*scale)
		card.title.add_theme_font_size_override("font_size",roundi((13 if grid.columns == 6 else 16)*scale))
		for item in card.rack.get_children():
			item.custom_minimum_size = Vector2.ONE*roundi(22*scale)
			item.add_theme_constant_override("icon_max_width",roundi(19*scale))
