extends Button
## Paper room badges; map state remains a separate overlay.
const PAPER := preload("res://scripts/ui/paper_ui.gd")
var kind: StringName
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

func present(is_current: bool, is_available: bool, is_completed: bool, is_selected: bool) -> void:
	current = is_current
	available = is_available
	completed = is_completed
	selected = is_selected
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	var diameter := minf(size.x, size.y)
	var key := "rest" if kind == &"rest_site" else String(kind)
	if key not in ["monster", "elite", "boss", "treasure", "shop", "unknown", "ancient", "rest"]: key = "unknown"
	var tint := Color.WHITE if current or available or completed or mouse_filter == Control.MOUSE_FILTER_IGNORE else Color(0.78, 0.80, 0.75, 0.72)
	if is_hovered() or has_focus(): tint = Color.WHITE
	draw_texture_rect(PAPER.texture("other-screens-v1/map_" + key), Rect2(center - Vector2.ONE * diameter * 0.5, Vector2.ONE * diameter), false, tint)
	if current or available:
		draw_arc(center, diameter * 0.5 + 1, 0, TAU, 64, Color("af752d"), 2.0, true)
	if selected or has_focus() or is_hovered():
		draw_arc(center, diameter * 0.5 + 4, 0, TAU, 64, PAPER.JADE, 1.5, true)
	if completed and not current:
		var badge := center + Vector2(diameter * 0.35, -diameter * 0.35)
		draw_circle(badge, 7, PAPER.JADE)
		draw_polyline(PackedVector2Array([badge + Vector2(-4, 0), badge + Vector2(-1, 3), badge + Vector2(4, -3)]), PAPER.IVORY, 2, true)
