class_name RunMapView
extends Control
## Public route camera. Browsing never resolves rooms or consumes RNG.
signal node_selected(id: StringName)
signal node_previewed(id: StringName)
signal node_details_requested(id: StringName)
signal pan_started
const LABELS := {&"ancient": "幕首", &"monster": "战", &"elite": "精", &"unknown": "?", &"shop": "商", &"treasure": "箱", &"rest_site": "憩", &"boss": "首领"}
const NAMES := {&"ancient": "幕首", &"monster": "普通战斗", &"elite": "精英战斗", &"unknown": "未知房间", &"shop": "商店", &"treasure": "宝箱", &"rest_site": "休息", &"boss": "首领", &"event": "事件"}
const NODE := preload("res://scripts/ui/map_node_button.gd")
var act_map: ActMap
var compact := false
var _buttons: Dictionary = {}
var _points: Dictionary = {}
var _available: Array[StringName] = []
var _completed: Array[StringName] = []
var _current: StringName
var _selected: StringName
var _rows := 15
var _columns := 7
var _view_height := 480.0
var _pressing := false
var _panning := false
var _press_position := Vector2.ZERO
var _start_scroll := 0
var _suppress_until := 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	resized.connect(_layout_nodes)

func show_map(value: ActMap, rows: int, columns: int) -> void:
	_cancel_pan()
	for button: Button in _buttons.values():
		remove_child(button)
		button.queue_free()
	_buttons.clear()
	_points.clear()
	act_map = value
	_rows = rows
	_columns = columns
	if act_map != null and act_map.is_valid():
		for node: RunMapNode in ActMapGenerator.sorted_nodes(act_map):
			var button := NODE.new()
			button.name = "Node_" + String(node.id).replace(":", "_")
			button.kind = node.map_type
			button.pressed.connect(_activate.bind(node.id))
			button.mouse_entered.connect(_preview.bind(node.id))
			button.focus_entered.connect(_preview.bind(node.id))
			button.gui_input.connect(func(event: InputEvent) -> void:
				if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
					node_details_requested.emit(node.id)
					button.accept_event())
			add_child(button)
			_buttons[node.id] = button
	set_view(compact, _view_height)

func set_view(fit_all: bool, view_height: float) -> void:
	compact = fit_all
	_view_height = view_height
	var view_width := get_parent_control().size.x if get_parent_control() != null else 1100.0
	# A fixed vertical minimum avoids feeding the horizontal scrollbar height back
	# into its parent container on every resize. Actual height expands to the viewport.
	custom_minimum_size = Vector2(maxf(620, view_width - 2) if compact else maxf(view_width - 2, (_rows + 1) * 150.0 + 148), 320)
	_layout_nodes()

func update_state(flow: RunFlowState, selected: StringName) -> void:
	_available = flow.get_available_nodes()
	_completed = flow.completed_nodes.duplicate()
	_current = flow.current_node_id
	_selected = selected
	for id: StringName in _buttons:
		var node := act_map.get_node(id)
		var button: Button = _buttons[id]
		button.present(id == _current, id in _available, id in _completed, id == selected)
		var information: String = NAMES.get(node.map_type, "未知")
		if node.map_type != &"unknown" and node.encounter != null: information += " · " + node.encounter.display_name
		button.tooltip_text = "%s\n%s\n右键查看详情" % [information, "当前位置" if id == _current else "点击前往" if id in _available else "已走过" if id in _completed else "尚不可达 · 可查看资料"]
	queue_redraw()

func _activate(id: StringName) -> void:
	if _panning or Time.get_ticks_msec() < _suppress_until: return
	node_selected.emit(id)

func _preview(id: StringName) -> void:
	if not _panning and Time.get_ticks_msec() >= _suppress_until: node_previewed.emit(id)

func _layout_nodes() -> void:
	if _buttons.is_empty(): return
	var width := maxf(size.x, custom_minimum_size.x)
	var height := maxf(size.y, custom_minimum_size.y)
	for id: StringName in _buttons:
		var node := act_map.get_node(id)
		var x := 74.0 + node.row * (width - 148.0) / (_rows + 1)
		var y := height * 0.5 if node.row == 0 or node.row == _rows + 1 else 50.0 + (height - 100.0) * node.column / maxi(1, _columns - 1)
		_points[id] = Vector2(x, y)
		var button: Button = _buttons[id]
		# Keep hit areas disjoint when page chrome leaves less vertical room.
		button.size = Vector2(52, minf(44, (height - 100.0) / maxi(1, _columns - 1) - 2.0))
		button.position = _points[id] - button.size * 0.5
	queue_redraw()

func focus_current() -> void:
	if not _points.has(_current): return
	var scroll := get_parent() as ScrollContainer
	if scroll != null: scroll.scroll_horizontal = maxi(0, int(_points[_current].x - scroll.size.x * 0.24))

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		_cancel_pan()
		return
	var scroll := get_parent() as ScrollContainer
	if scroll == null: return
	if event is InputEventMouseButton:
		var inside := scroll.get_global_rect().has_point(event.position)
		if inside and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			scroll.scroll_horizontal += -110 if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_LEFT] else 110
			get_viewport().set_input_as_handled()
		elif event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE]:
			if event.pressed and inside:
				_pressing = true
				_press_position = event.position
				_start_scroll = scroll.scroll_horizontal
			elif not event.pressed:
				if _panning: _suppress_until = Time.get_ticks_msec() + 150
				_cancel_pan()
	elif event is InputEventMouseMotion and _pressing:
		var delta: Vector2 = event.position - _press_position
		if not _panning and delta.length() > 8:
			_panning = true
			pan_started.emit()
		if _panning:
			scroll.scroll_horizontal = _start_scroll - roundi(delta.x)
			get_viewport().set_input_as_handled()
	elif event is InputEventPanGesture and scroll.get_global_rect().has_point(event.position):
		scroll.scroll_horizontal += roundi((event.delta.x + event.delta.y) * 55)
		get_viewport().set_input_as_handled()

func _cancel_pan() -> void:
	_pressing = false
	_panning = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if _panning: _suppress_until = Time.get_ticks_msec() + 150
		_cancel_pan()

func _draw() -> void:
	if act_map == null or _points.is_empty(): return
	var font := get_theme_default_font()
	var height := maxf(size.y, custom_minimum_size.y)
	var width := maxf(size.x, custom_minimum_size.x)
	for row: int in range(1, _rows + 1):
		var x := 74.0 + row * (width - 148.0) / (_rows + 1)
		draw_string(font, Vector2(x - 16, height - 10), "%02d" % row, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("68776b"))
	for id: StringName in _buttons:
		var node := act_map.get_node(id)
		for child_id: StringName in node.children:
			var traveled := id in _completed and (child_id in _completed or child_id == _current)
			var next := id == _current and child_id in _available
			var color := Color("51786a") if traveled else Color("af752d") if next else Color("b6bcae")
			var a: Vector2 = _points[id]
			var b: Vector2 = _points[child_id]
			var direction := (b - a).normalized()
			a += direction * 28
			b -= direction * 28
			if traveled: draw_line(a, b, color, 2.5, true)
			else: draw_dashed_line(a, b, color, 3.0 if next else 1.5, 9, true)
	if _points.has(_current):
		var point: Vector2 = _points[_current]
		draw_colored_polygon(PackedVector2Array([point + Vector2(0, -37), point + Vector2(-5, -45), point + Vector2(5, -45)]), Color("8d5f29"))
		draw_string(font, point + Vector2(-28, -50), "当前位置", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("8d5f29"))
