extends HBoxContainer
## The strip and the field guide are the entire owned-relic UI.
const PAPER := preload("res://scripts/ui/paper_ui.gd")
const GUIDE := preload("res://scripts/ui/field_guide.gd")
const CATALOG := preload("res://scripts/relics/relic_catalog.gd")
const EMBLEM := preload("res://scripts/ui/relic_emblem.gd")
var ids: Array[StringName] = []
var _held: Button
var _duration := 0.0
var compact := false

func _ready() -> void:
	name = "RelicStrip"
	size_flags_horizontal = SIZE_SHRINK_BEGIN
	size_flags_vertical = SIZE_SHRINK_CENTER
	add_theme_constant_override("separation", 4)
	mouse_filter = MOUSE_FILTER_IGNORE
	set_process(false)
	visible = not ids.is_empty()

var team_flow: RunFlowState

func sync(values: Array, enabled := true, flow: RunFlowState = null) -> void:
	team_flow = flow
	visible = enabled and not values.is_empty()
	if values == ids: return
	ids.assign(values)
	_held = null
	set_process(false)
	for child in get_children():
		remove_child(child)
		child.queue_free()
	# One opening relic and eleven run relics fit without shrinking any hit targets.
	var pixels := 28 if compact else 36
	for id in ids:
		var b := Button.new()
		b.name = String(id)
		b.custom_minimum_size = Vector2.ONE * pixels
		b.accessibility_name = CATALOG.display_name_of(id)
		b.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		var tier := PAPER.Quality.tier(CATALOG.quality_of(id))
		b.set_meta("quality_tier", tier)
		for state in ["normal","pressed","hover","hover_pressed","disabled"]:
			var style := StyleBoxFlat.new()
			var active: bool = state in ["hover","pressed","hover_pressed"]
			style.set_corner_radius_all(8)
			style.bg_color = Color("fff4cd") if active else Color.TRANSPARENT
			style.border_color = PAPER.Quality.HUES[tier]
			style.set_border_width_all(2 if active else 0)
			b.add_theme_stylebox_override(state,style)
		b.add_theme_stylebox_override("focus",PAPER.outline())
		b.draw.connect(_quality_mark.bind(b, PAPER.Quality.HUES[tier]))
		add_child(b)
		var emblem := EMBLEM.new()
		emblem.mini = true
		emblem.shadow = true
		emblem.relic = id
		PAPER.full(emblem,b)
		GUIDE.bind_to(b, _read.bind(id))
		PAPER.Motion.button(b)
		b.button_down.connect(_begin.bind(b))
		b.button_up.connect(_end)
		b.pressed.connect(_activate.bind(b))

func _quality_mark(button: Button, tint: Color) -> void:
	if button.is_hovered() or button.has_focus() or button.is_pressed(): return
	var mid := Vector2(button.size.x * 0.5, button.size.y - 1.5)
	button.draw_line(mid - Vector2(8, 0), mid + Vector2(8, 0), tint, 2, true)

func _read(id: StringName) -> Dictionary:
	var where := "幕首遗物" if id in CATALOG.OPENING else "局内遗物"
	return {"title":CATALOG.name_of(id), "caption":CATALOG.quality_name(id) + "   ·   " + where,
		"body":preload("res://scripts/ui/team_link_advice.gd").relic(team_flow,id,CATALOG.description_of(id)).replace("；","。"), "below":true, "relic":id, "compact":compact}

func _begin(b: Button) -> void:
	_duration = 0.0
	_held = b
	b.set_meta("held_open",false)
	set_process(true)

func _end() -> void:
	set_process(false)
	_held = null

func _process(delta: float) -> void:
	if not is_instance_valid(_held) or not is_visible_in_tree() or not _held.is_hovered():
		_end()
		return
	_duration += delta
	if _duration < 0.45: return
	_held.set_meta("held_open",true)
	GUIDE.pin(_held)
	_end()

func _activate(b: Button) -> void:
	if b.get_meta("held_open",false): return
	GUIDE.pin(b)
