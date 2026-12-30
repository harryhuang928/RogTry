extends Control
## A shared paper heart row. The battle stage also paints it in its scaled canvas.
const CAP := RunFlowState.MAX_HEARTS
const OUTLINE := Color("61362a")
const RIM := Color("ffe5af")
const FACE := Color("eb5543")
const SHADE := Color("b4312a")
const EMPTY := Color("71645b")
const SHAPE := [
	Vector2(0, -6), Vector2(2, -8), Vector2(5, -9), Vector2(8, -8),
	Vector2(10, -6), Vector2(11, -3), Vector2(10.5, 0), Vector2(9, 2.5),
	Vector2(6, 5.5), Vector2(0, 10), Vector2(-6, 5.5), Vector2(-9, 2.5),
	Vector2(-10.5, 0), Vector2(-11, -3), Vector2(-10, -6), Vector2(-8, -8),
	Vector2(-5, -9), Vector2(-2, -8), Vector2(0, -6)
]
var count := -1


func _init() -> void:
	name = "RunHearts"
	custom_minimum_size = Vector2(102, 34)
	size_flags_vertical = SIZE_SHRINK_CENTER
	mouse_filter = MOUSE_FILTER_PASS


func sync(remaining: int, difficulty := 0) -> void:
	count = remaining
	accessibility_name = "本局剩余 %d 颗心，共 %d 颗" % [count, CAP]
	var detail := "首领战败失去 2 颗，其他战败或平局失去 1 颗。" if difficulty >= 90 else "战败或平局失去 1 颗。"
	tooltip_text = accessibility_name + "\n" + detail + "\n有余心可重整再战，跨幕不恢复。失去全部爱心后本局结束。"
	queue_redraw()


func _draw() -> void:
	paint(self, size / 2, count, 1.09)


static func paint(canvas: CanvasItem, center: Vector2, remaining: int, unit: float, loss_progress := 1.0, spent := 1) -> void:
	for i in CAP:
		var at := center + Vector2((i - (CAP - 1) * 0.5) * 30.0 * unit, 0)
		_heart(canvas, at, unit, i < remaining)
		# The spent heart falls away from its empty socket on the result card.
		if remaining <= i and i < remaining + spent and loss_progress < 1.0:
			var t := clampf((loss_progress - 0.18) / 0.82, 0.0, 1.0)
			_heart(canvas, at + Vector2.DOWN * 12.0 * t * t, unit * (1.0 - t * 0.6), true, 1.0 - t)


static func _heart(canvas: CanvasItem, at: Vector2, unit: float, filled: bool, opacity := 1.0) -> void:
	var path := PackedVector2Array()
	for point: Vector2 in SHAPE:
		path.append(at + point * unit)
	canvas.draw_polyline(path, Color(RIM, opacity), unit * 4.4, true)
	canvas.draw_colored_polygon(path, Color(FACE if filled else EMPTY, opacity))
	if filled:
		var fold := PackedVector2Array([path[7], path[8], path[9], path[10], path[11], path[12],
			at + Vector2(-3, 4) * unit, at + Vector2(1, 6) * unit])
		canvas.draw_colored_polygon(fold, Color(SHADE, opacity))
		canvas.draw_line(at + Vector2(-7, -3) * unit, at + Vector2(-5, -5) * unit, Color(RIM, opacity), 2.3 * unit, true)
	canvas.draw_polyline(path, Color(OUTLINE, opacity), 1.85 * unit, true)
