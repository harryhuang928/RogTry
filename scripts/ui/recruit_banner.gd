extends Button
## A cut-paper pennant, with the profession illustration kept on a separate layer.
var tint := Color("608577")
var promotion := false

func _ready() -> void:
	for state in ["normal","hover","pressed","hover_pressed","focus"]:
		add_theme_stylebox_override(state,StyleBoxEmpty.new())
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)

func _draw() -> void:
	var w := size.x
	var h := size.y
	var lit := is_hovered() or has_focus()
	var center := Vector2(w/2,h*0.5)
	var radius := minf(w,h)*0.49
	draw_circle(center,radius,Color(1,0.96,0.76,0.66 if lit else 0.32),true,-1,true)
	draw_arc(center,radius,0,TAU,64,Color(tint,0.9 if lit else 0.42),2,true)
	for side in [-1,1]:
		for i in 3:
			var ray: Vector2 = Vector2.from_angle((i-1)*0.36)*side
			draw_line(center+ray*(radius+3),center+ray*(radius+10 if i==1 else radius+7),Color(tint,0.84),2.4,true)
	if promotion:
		for y in [10, 17]:
			var mark := PackedVector2Array([Vector2(9,y+5),Vector2(16,y),Vector2(23,y+5)])
			draw_polyline(mark,Color("513729"),5.0,true)
			draw_polyline(mark,Color("ffdb90"),2.7,true)
