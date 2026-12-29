extends Button
## Paper room badges; map state remains a separate overlay.
const PAPER := preload("res://scripts/ui/paper_ui.gd")
var kind: StringName
var supply_battle := false
var current := false
var available := false
var completed := false
var selected := false

func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]: add_theme_stylebox_override(state, StyleBoxEmpty.new())
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	if mouse_filter != MOUSE_FILTER_IGNORE: PAPER.Motion.button(self)

func present(is_current: bool, is_available: bool, is_completed: bool, is_selected: bool) -> void:
	current = is_current
	available = is_available
	completed = is_completed
	selected = is_selected
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	# Reserve space inside the hit box for the focus and route rings.
	var diameter := minf(size.x, size.y) - (0.0 if mouse_filter == MOUSE_FILTER_IGNORE else 7.0)
	var key := "rest" if kind == &"rest_site" else String(kind)
	if key not in ["monster", "elite", "boss", "treasure", "shop", "unknown", "ancient", "rest"]: key = "unknown"
	if current or available:
		draw_circle(center,diameter*0.5+2,Color("f8bd51"),true,-1,true)
	var tint := Color.WHITE if current or available or completed or mouse_filter == Control.MOUSE_FILTER_IGNORE else Color(0.90, 0.87, 0.76, 0.77)
	if is_hovered() or has_focus(): tint = Color.WHITE
	draw_texture_rect(PAPER.Journal.image("route_" + key), Rect2(center - Vector2.ONE * diameter * 0.5, Vector2.ONE * diameter), false, tint)
	if current or available:
		draw_arc(center, diameter * 0.5 + 1, 0, TAU, 64, Color("b75917"), 2.3, true)
		draw_arc(center,diameter*0.5-1,0,TAU,64,Color("ffca5a"),1.8,true)
	if current:
		draw_circle(center,diameter*0.5,Color("ffe8b5"),true,-1,true)
		draw_texture_rect(PAPER.Journal.image("flag"),Rect2(center-Vector2.ONE*diameter*0.4,Vector2.ONE*diameter*0.8),false)
	if selected or has_focus() or is_hovered():
		draw_arc(center, diameter * 0.5 + 3, 0, TAU, 64, PAPER.JADE, 1.5, true)
	if supply_battle and not completed:
		var coin := center + Vector2(diameter * 0.33, diameter * 0.29)
		var radius := clampf(diameter * 0.20, 8, 16)
		draw_circle(coin, radius, Color("673815"), true, -1, true)
		draw_arc(coin, radius, 0, TAU, 32, Color("ffe093"), 1.6, true)
		draw_texture_rect(PAPER.Journal.treasure(14), Rect2(coin - Vector2.ONE * radius, Vector2.ONE * radius * 2), false)
	if completed and not current:
		var badge := center + Vector2(diameter * 0.35, -diameter * 0.29)
		draw_circle(badge, 7, PAPER.JADE)
		draw_polyline(PackedVector2Array([badge + Vector2(-4, 0), badge + Vector2(-1, 3), badge + Vector2(4, -3)]), PAPER.IVORY, 2, true)
