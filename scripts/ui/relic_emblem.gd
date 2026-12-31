extends Control
## The opening cards and every compact strip reference the same illustrated tokens.
const Journal := preload("res://scripts/ui/journal_art.gd")
const Catalog := preload("res://scripts/relics/relic_catalog.gd")
var relic: StringName
var mini := false
var shadow := false
var accent := Color("9c8155")
var _elapsed := 0.0
var _intensity := 0.0
var _rise: Tween

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	if mini:
		set_process(false)
		return
	visibility_changed.connect(func(): set_process(is_visible_in_tree()))
	set_process(is_visible_in_tree())

func highlight(active: bool) -> void:
	if _rise != null: _rise.kill()
	_rise = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_rise.tween_property(self, "_intensity", 1.0 if active else 0.0, 0.2)

func _process(delta: float) -> void:
	_elapsed += delta
	queue_redraw()

func _star(at: Vector2, radius: float, color: Color) -> void:
	var path := PackedVector2Array()
	for i in 8:
		path.append(at + Vector2.UP.rotated(i * PI / 4) * radius * (0.3 if i % 2 else 1.0))
	draw_colored_polygon(path, color)

func _draw() -> void:
	var unit := minf(size.y/190.0, size.x/248.0)
	if unit <= 0.0: return
	var center := size * 0.5
	var index := (Catalog.OPENING + Catalog.RUN).find(relic)
	if index < 0: return
	var icon: Texture2D = Journal.treasure(index) if index < 14 else preload("res://scripts/ui/expedition_symbols.gd").icon(String(relic))
	if mini:
		if shadow:
			# Keep small silhouettes readable over the leaves on the cloth background.
			draw_texture_rect(icon, Rect2(Vector2(0, 1), size - Vector2(0, 2)), false, Color("152c25b3"))
		draw_texture_rect(icon,Rect2(Vector2.ONE*2,size-Vector2.ONE*4),false)
		return
	var time := _elapsed * 1.95 + float(relic.length())
	var trim := accent
	draw_set_transform(center, 0, Vector2.ONE * unit)
	draw_circle(Vector2.ZERO, 77, Color(trim, 0.11), true, -1.0, true)
	draw_circle(Vector2.ZERO, 69, Color(trim, 0.36), false, 1.0, true)
	for i in 4:
		var arc := i * PI / 2 + 0.08
		draw_arc(Vector2.ZERO, 81 + _intensity * 2, arc, arc + PI / 2 - 0.16, 32, Color(trim, 0.6), 1.15, true)
		_star(Vector2.RIGHT.rotated(i * PI / 2) * (81 + _intensity * 2), 4.8, trim)
	for i in 12:
		var axis := Vector2.UP.rotated((i + 0.5) * TAU / 12)
		draw_line(axis * 72, axis * 76, Color(trim, 0.55), 1.0, true)
	for side in [-1, 1]:
		var p := Vector2(side * 94, 0)
		draw_line(p, p + Vector2(side * 27, 0), Color(trim, 0.5), 1.0, true)
		_star(p + Vector2(side * 32, 0), 3, trim)
	draw_set_transform(center + Vector2(0, unit * (2.5 * sin(time) - 3 * _intensity)), 0, Vector2.ONE * unit * (1.0 + 0.055 * _intensity))
	draw_texture_rect(icon,Rect2(-68,-68,136,136),false)
