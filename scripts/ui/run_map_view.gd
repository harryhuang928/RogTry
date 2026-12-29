class_name RunMapView
extends Control
## Public route camera. Browsing never resolves rooms or consumes RNG.
signal node_selected(id: StringName)
signal node_previewed(id: StringName)
signal formation_requested(id: StringName)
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
const HOLD_SECONDS := 0.48
var _held_id: StringName
var _held_time := 0.0
var _finger := -1
var _pressing := false
var _panning := false
var _press_position := Vector2.ZERO
var _start_scroll := 0
var _suppress_until := 0
var _route_phase := 0.0
var _redraw_elapsed := 0.0

func _process(delta: float) -> void:
	if _panning or not is_visible_in_tree() or not is_processing_input() or _available.is_empty(): return
	if _held_id != &"":
		_held_time += delta
		if _held_time >= HOLD_SECONDS:
			var target := _held_id
			cancel_gesture()
			if target in _available: formation_requested.emit(target)
			return
	_redraw_elapsed += delta
	if _redraw_elapsed < 1.0 / 30.0: return
	_route_phase = fmod(_route_phase + _redraw_elapsed / 1.65, 1.0)
	_redraw_elapsed = 0.0
	queue_redraw()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	resized.connect(_layout_nodes)

func show_map(value: ActMap, rows: int, columns: int) -> void:
	cancel_gesture()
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
			button.supply_battle = node.opening_gold > 0
			if button.supply_battle: button.accessibility_name = "补给战 · " + node.opening_reward_text()
			button.pressed.connect(_activate.bind(node.id))
			button.mouse_entered.connect(_preview.bind(node.id))
			button.focus_entered.connect(_preview.bind(node.id))
			button.gui_input.connect(func(event: InputEvent) -> void:
				if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
					button.accept_event()
					if node.id in _available and not _panning: formation_requested.emit(node.id))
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
		button.tooltip_text = "" if id in _available else "当前位置" if id == _current else "已走过" if id in _completed else "尚不可达"
	queue_redraw()

func _activate(id: StringName) -> void:
	if _panning or Time.get_ticks_msec() < _suppress_until: return
	node_selected.emit(id)

func _preview(id: StringName) -> void:
	if is_processing_input() and not _panning and Time.get_ticks_msec() >= _suppress_until: node_previewed.emit(id)

func _layout_nodes() -> void:
	if _buttons.is_empty(): return
	var width := maxf(size.x, custom_minimum_size.x)
	var height := maxf(size.y, custom_minimum_size.y)
	for id: StringName in _buttons:
		var node := act_map.get_node(id)
		var x := 74.0 + node.row * (width - 148.0) / (_rows + 1)
		var y := height * 0.5 if node.row == 0 or node.row == _rows + 1 else 30.0 + (height - 76.0) * node.column / maxi(1, _columns - 1)
		_points[id] = Vector2(x, y)
		var button: Button = _buttons[id]
		# Keep hit areas disjoint when page chrome leaves less vertical room.
		button.size = Vector2(minf(52, (width - 148.0) / (_rows + 1) - 2.0), minf(48, (height - 76.0) / maxi(1, _columns - 1) - 3.0))
		button.position = _points[id] - button.size * 0.5
	queue_redraw()

func focus_current() -> void:
	if not _points.has(_current): return
	var scroll := get_parent() as ScrollContainer
	if scroll != null: scroll.scroll_horizontal = maxi(0, int(_points[_current].x - scroll.size.x * 0.24))

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		cancel_gesture()
		return
	var scroll := get_parent() as ScrollContainer
	if scroll == null: return
	if event is InputEventScreenTouch:
		if event.pressed and _finger == -1 and scroll.get_global_rect().has_point(event.position):
			_begin_press(event.position, scroll, true)
			_finger = event.index
		elif not event.pressed and event.index == _finger:
			if event.canceled: cancel_gesture()
			else: _end_press(event.position)
		else: return
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index == _finger:
		_drag(event.position, scroll)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and _finger == -1:
		var inside := scroll.get_global_rect().has_point(event.position)
		if inside and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			cancel_gesture()
			scroll.scroll_horizontal += -110 if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_LEFT] else 110
			get_viewport().set_input_as_handled()
		elif event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE]:
			if event.pressed and inside:
				_begin_press(event.position, scroll, event.button_index == MOUSE_BUTTON_LEFT)
				# Own the entire click on a reachable node. BaseButton must never
				# receive a release that could commit a route after a long press.
				if _held_id != &"": get_viewport().set_input_as_handled()
			elif not event.pressed and _pressing:
				if _held_id != &"": get_viewport().set_input_as_handled()
				_end_press(event.position)
	elif event is InputEventMouseMotion and _pressing and _finger == -1:
		_drag(event.position, scroll)
		if _panning: get_viewport().set_input_as_handled()
	elif event is InputEventPanGesture and scroll.get_global_rect().has_point(event.position):
		cancel_gesture()
		scroll.scroll_horizontal += roundi((event.delta.x + event.delta.y) * 55)
		get_viewport().set_input_as_handled()


func _begin_press(point: Vector2, scroll: ScrollContainer, primary: bool) -> void:
	cancel_gesture()
	_pressing = true
	_press_position = point
	_start_scroll = scroll.scroll_horizontal
	if not primary: return
	for id in _available:
		if _buttons[id].get_global_rect().has_point(point):
			_held_id = id
			break


func _end_press(point: Vector2) -> void:
	var id := _held_id
	var moved := _panning or point.distance_to(_press_position) > 8
	if moved: _suppress_until = Time.get_ticks_msec() + 150
	cancel_gesture()
	if not moved and id in _available and _buttons[id].get_global_rect().has_point(point):
		_activate(id)


func _drag(point: Vector2, scroll: ScrollContainer) -> void:
	var offset := point - _press_position
	if not _panning and offset.length() > 8:
		_panning = true
		pan_started.emit()
	if _panning: scroll.scroll_horizontal = _start_scroll - roundi(offset.x)


func cancel_gesture() -> void:
	_pressing = false
	_panning = false
	_held_id = &""
	_held_time = 0.0
	_finger = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if _panning: _suppress_until = Time.get_ticks_msec() + 150
		cancel_gesture()

func _draw() -> void:
	if act_map == null or _points.is_empty(): return
	var font := get_theme_default_font()
	var height := maxf(size.y, custom_minimum_size.y)
	var width := maxf(size.x, custom_minimum_size.x)
	for row: int in range(1, _rows + 1):
		var x := 74.0 + row * (width - 148.0) / (_rows + 1)
		draw_string(font, Vector2(x - 9, height - 10), "%02d" % row, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("705943"))
	for id: StringName in _buttons:
		var node := act_map.get_node(id)
		for child_id: StringName in node.children:
			var traveled := id in _completed and (child_id in _completed or child_id == _current)
			var next := id == _current and child_id in _available
			var color := Color("51786a") if traveled else Color("c57021") if next else Color("ad926da8")
			var a: Vector2 = _points[id]
			var b: Vector2 = _points[child_id]
			var direction := (b - a).normalized()
			var inset := minf(25.0, minf(_buttons[id].size.x, _buttons[id].size.y) * 0.5 + 1.0)
			a += direction * inset
			b -= direction * inset
			if traveled: draw_line(a, b, color, 2.5, true)
			elif next and (child_id == _selected or _selected not in _available):
				draw_line(a, b, color, 2.6, true)
				var p := a.lerp(b, _route_phase)
				var r := 5.2 * sin(PI * _route_phase)
				draw_circle(p, r + 1, Color("875523"), true, -1, true)
				draw_circle(p, r, Color("ffda80"), true, -1, true)
			else: draw_dashed_line(a, b, color, 2.0 if next else 1.5, 8, true)
	if _points.has(_current):
		var point: Vector2 = _points[_current]
		var tip := point - Vector2(25.5 + 2.5 * sin(TAU * _route_phase), 0)
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-11, -8), tip + Vector2(-8, 0), tip + Vector2(-11, 8)]), Color("995521"))
		if act_map.get_node(_current).row == 0:
			draw_string(font, point + Vector2(-58, -44), "当前位置", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("8d5f29"))
