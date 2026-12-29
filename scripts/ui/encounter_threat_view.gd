extends VBoxContainer
## A map preview reads only the public node. Never resolve an unknown room here.
const Paper := preload("res://scripts/ui/paper_ui.gd")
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
	directions = HBoxContainer.new()
	add_child(directions)
	for rank in ["前排", "中排", "后排"]:
		var label := Paper.label(directions, rank, 16, Paper.MUTED)
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	grid = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 7)
	grid.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(grid)
	unknown = TextureRect.new()
	unknown.texture = J.image("route_unknown")
	unknown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	unknown.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	unknown.size_flags_vertical = SIZE_EXPAND_FILL
	unknown.custom_minimum_size.y = 90
	add_child(unknown)
	close_button = Button.new()
	close_button.text = "返回地图"
	close_button.custom_minimum_size = Vector2(164, 42)
	close_button.size_flags_horizontal = SIZE_SHRINK_CENTER
	add_child(close_button)
	J.action(close_button, "jade", 18)
	Paper.Motion.button(close_button)
	close_button.pressed.connect(dismiss)


func present(node: RunMapNode) -> Vector2i:
	for cell in grid.get_children():
		grid.remove_child(cell)
		cell.queue_free()
	var known := node.map_type in RunFlowState.COMBAT_TYPES and node.encounter != null
	grid.visible = known
	directions.visible = known
	unknown.visible = not known
	if not known:
		title.text = "不可知"
		return Vector2i(320, 250)
	title.text = "%s  ·  敌方阵型" % RunMapView.NAMES[node.map_type]
	var party := node.encounter.create_party()
	for slot: int in ORDER:
		var cell := PanelContainer.new()
		cell.name = "Slot%d" % slot
		cell.size_flags_horizontal = SIZE_EXPAND_FILL
		cell.size_flags_vertical = SIZE_EXPAND_FILL
		cell.add_theme_stylebox_override("panel", J.skin("well", 4) if party.has(slot) else _vacancy())
		grid.add_child(cell)
		if not party.has(slot): continue
		var unit: RunUnit = party[slot]
		var fighter := BattleUnit.create_from_run(unit, StringName("preview:%d" % slot), &"enemy", StringName(str(slot)), -1, 0.0)
		var bust := TextureRect.new()
		bust.texture = Paper.bust(Paper.battle_role(fighter))
		bust.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bust.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		cell.add_child(bust)
		var caption := Paper.label(cell, unit.display_name, 15, Paper.INK)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.size_flags_vertical = SIZE_SHRINK_END
		caption.clip_text = true
		caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		caption.add_theme_stylebox_override("normal", J.skin("label", 2))
	return Vector2i(476, 524)


func _vacancy() -> StyleBoxFlat:
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("edd9b5")
	frame.border_color = Color("b89560")
	frame.set_border_width_all(1)
	frame.set_corner_radius_all(7)
	return frame
