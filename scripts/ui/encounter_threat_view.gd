extends VBoxContainer
## A map preview reads only the public node. Never resolve an unknown room here.
const Paper := preload("res://scripts/ui/paper_ui.gd")
const ORDERS := preload("res://scripts/run/field_order.gd")
const INFO := preload("res://scripts/run/threat_breakdown.gd")
const STRIP := preload("res://scripts/ui/threat_strip.gd")
const GUIDE := preload("res://scripts/ui/field_guide.gd")
var order_line: Label
var roster: VBoxContainer
var scouting: HBoxContainer
var marks := STRIP.new()
var details: RichTextLabel
const J := Paper.Journal
# Same orientation as EnemyGrid on the preparation screen.
const ORDER := [1, 4, 7, 2, 5, 8, 3, 6, 9]
var grid: GridContainer
var title: Label
var unknown: TextureRect
var directions: HBoxContainer
var close_button: Button


func setup(dismiss: Callable) -> void:
	add_theme_constant_override("separation", 9)
	title = Paper.label(self, "", 24, Paper.JADE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	scouting = HBoxContainer.new()
	scouting.add_theme_constant_override("separation", 20)
	scouting.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(scouting)
	roster = VBoxContainer.new()
	roster.size_flags_horizontal = SIZE_EXPAND_FILL
	scouting.add_child(roster)
	directions = HBoxContainer.new()
	roster.add_child(directions)
	for rank in ["前排", "中排", "后排"]:
		var label := Paper.label(directions, rank, 16, Paper.MUTED)
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	grid = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 7)
	grid.size_flags_vertical = SIZE_EXPAND_FILL
	roster.add_child(grid)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 326
	column.add_theme_constant_override("separation", 9)
	scouting.add_child(column)
	column.add_child(marks)
	var instruction := Paper.label(column, "悬停查看  ·  右键固定详情", 15, Paper.JADE)
	instruction.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	details = RichTextLabel.new()
	details.name = "KnownEffects"
	details.add_theme_color_override("default_color",Paper.INK)
	details.add_theme_font_size_override("normal_font_size",16)
	details.add_theme_constant_override("line_separation",4)
	details.size_flags_vertical = SIZE_EXPAND_FILL
	column.add_child(details)
	unknown = TextureRect.new()
	unknown.texture = J.image("route_unknown")
	unknown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	unknown.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	unknown.size_flags_vertical = SIZE_EXPAND_FILL
	unknown.custom_minimum_size.y = 90
	add_child(unknown)
	order_line = Paper.label(roster,"",16,J.RUST)
	order_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	order_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	order_line.hide()
	close_button = Button.new()
	close_button.text = "返回地图"
	close_button.custom_minimum_size = Vector2(164, 42)
	close_button.size_flags_horizontal = SIZE_SHRINK_CENTER
	add_child(close_button)
	J.action(close_button, "jade", 18)
	Paper.Motion.button(close_button)
	close_button.pressed.connect(dismiss)


func present(node: RunMapNode, after_cache := false, rules: BattleRules = null) -> Vector2i:
	for cell in grid.get_children():
		grid.remove_child(cell)
		cell.queue_free()
	var known := node.map_type in RunFlowState.COMBAT_TYPES and node.encounter != null
	marks.present(node.encounter if known else null)
	details.text = ""
	scouting.visible = known
	order_line.visible = known and not node.encounter.order.is_empty()
	order_line.text = ORDERS.heading(node.encounter.order) if order_line.visible else ""
	grid.visible = known
	directions.visible = known
	unknown.visible = not known
	if not known:
		title.text = "不可知"
		return Vector2i(320, 250)
	title.text = "%s  ·  %s" % [RunMapView.NAMES[node.map_type],node.encounter.display_name]
	var party := node.encounter.create_party()
	var units := INFO.entry_units(party,rules.initial_morale if rules != null else 50)
	var guard := INFO.guard_for(node.encounter,units)
	details.text = INFO.details(node.encounter,guard,after_cache) + "\n\n" + node.encounter.description
	details.scroll_to_line(0)
	for slot: int in ORDER:
		var cell := PanelContainer.new()
		cell.name = "Slot%d" % slot
		cell.size_flags_horizontal = SIZE_EXPAND_FILL
		cell.size_flags_vertical = SIZE_EXPAND_FILL
		cell.add_theme_stylebox_override("panel", J.skin("well", 4) if party.has(slot) else _vacancy())
		grid.add_child(cell)
		if not party.has(slot): continue
		var unit: RunUnit = party[slot]
		var fighter: BattleUnit = units[node.encounter.enemy_slots.find(slot)]
		GUIDE.bind_to(cell, STRIP.enemy_card.bind(fighter,node.encounter,guard,true))
		var bust := TextureRect.new()
		bust.texture = Paper.bust(Paper.battle_role(fighter))
		bust.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bust.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		bust.mouse_filter = MOUSE_FILTER_IGNORE
		cell.add_child(bust)
		var caption := Paper.label(cell, unit.display_name, 15, Paper.INK)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.size_flags_vertical = SIZE_SHRINK_END
		caption.clip_text = true
		caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		caption.add_theme_stylebox_override("normal", J.skin("label", 2))
		caption.mouse_filter = MOUSE_FILTER_IGNORE
		Paper.Quality.apply(cell,int(node.encounter.enemy_grades.get(slot,0)), Paper.Quality.Kind.PORTRAIT)
		var tags := INFO.ranks(node.encounter,slot,guard)
		caption.text = "敌%d · %s" % [slot,unit.display_name]
		if not tags.is_empty():
			var badge := Paper.label(cell,tags,13,Paper.IVORY)
			badge.add_theme_stylebox_override("normal", J.skin("ember", 3))
			badge.size_flags_vertical = SIZE_SHRINK_BEGIN
			badge.mouse_filter = MOUSE_FILTER_IGNORE
			badge.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return Vector2i(892, 574)


func _vacancy() -> StyleBoxFlat:
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("edd9b5")
	frame.border_color = Color("b89560")
	frame.set_border_width_all(1)
	frame.set_corner_radius_all(7)
	return frame
