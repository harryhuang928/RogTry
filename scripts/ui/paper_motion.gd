extends RefCounted
## Presentation only. Offsets leave Container layout, focus and drag targets in place.
## Each property has one owner so rapid inputs always interrupt from the current frame.
const ARRIVAL := &"_paper_arrival"
const SCALE := &"_paper_scale"

static func _replace(node: Control, channel: StringName) -> Tween:
	var prior: Tween = node.get_meta(channel) if node.has_meta(channel) else null
	if prior != null and prior.is_valid(): prior.kill()
	var tween := node.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	node.set_meta(channel, tween)
	node.offset_transform_enabled = true
	node.offset_transform_visual_only = true
	node.offset_transform_pivot_ratio = Vector2(0.5, 0.5)
	return tween

static func enter(node: Control, shift := Vector2(0, 14), delay := 0.0) -> void:
	if not node.is_inside_tree(): return
	var tween := _replace(node, ARRIVAL).set_parallel()
	node.offset_transform_position = shift
	node.modulate.a = 0.18
	tween.tween_property(node, "offset_transform_position", Vector2.ZERO, 0.26).set_delay(delay)
	tween.tween_property(node, "modulate:a", 1.0, 0.18).set_delay(delay)

static func cascade(row: Control, skip: Array = []) -> void:
	var i := 0
	for child in row.get_children():
		if child is Control and child.get_index() not in skip:
			enter(child, Vector2(0, 18), minf(i * 0.04, 0.16))
			i += 1

static func accent(node: Control, peak := 1.06) -> void:
	if not node.is_inside_tree(): return
	var tween := _replace(node, SCALE)
	tween.tween_property(node, "offset_transform_scale", Vector2.ONE * peak, 0.09)
	tween.tween_property(node, "offset_transform_scale", Vector2.ONE, 0.19)

static func button(node: BaseButton) -> void:
	if node.has_meta(&"_paper_button"): return
	node.set_meta(&"_paper_button", true)
	node.mouse_entered.connect(_emphasize.bind(node, 1.026))
	node.mouse_exited.connect(_emphasize.bind(node, 1.0))
	node.button_down.connect(_emphasize.bind(node, 0.955))
	node.button_up.connect(_release.bind(node))
	node.visibility_changed.connect(_reset_button.bind(node))

static func _release(node: BaseButton) -> void:
	_emphasize(node, 1.026 if node.is_hovered() else 1.0)

static func _reset_button(node: BaseButton) -> void:
	if node.is_visible_in_tree(): return
	var prior: Tween = node.get_meta(SCALE) if node.has_meta(SCALE) else null
	if prior != null and prior.is_valid(): prior.kill()
	node.offset_transform_scale = Vector2.ONE

static func _emphasize(node: BaseButton, amount: float) -> void:
	if not node.is_visible_in_tree(): return
	if node.disabled: amount = 1.0
	_replace(node, SCALE).tween_property(node, "offset_transform_scale", Vector2.ONE * amount, 0.085 if amount < 1.0 else 0.14)

## Resolve the landing point after the destination's container has been laid out.
## The token belongs to the current screen and can never take input or commit a move.
static func transfer(host: Control, art: Texture2D, origin: Vector2, target: Control) -> void:
	if art == null or not host.is_visible_in_tree() or not is_instance_valid(target): return
	var end := target.get_global_rect().get_center()
	if not host.get_viewport_rect().has_point(end) or not target.is_visible_in_tree(): return
	var token := TextureRect.new()
	token.name = "TransferToken"
	token.texture = art
	token.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	token.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	token.mouse_filter = Control.MOUSE_FILTER_IGNORE
	token.top_level = true
	# Stay in this page's draw order, beneath any inventory or dialog opened next.
	token.z_index = 0
	token.size = Vector2(52, 52)
	token.pivot_offset_ratio = Vector2(0.5, 0.5)
	host.add_child(token, true)
	token.global_position = origin - token.size * 0.5
	# Offers and equipment targets are rebuilt after each purchase or move.
	var landing := weakref(target) as WeakRef
	var travel := token.create_tween()
	travel.tween_method(func(t: float):
		token.global_position = origin.lerp(end, t) - token.size * 0.5 - Vector2(0, 42 * sin(t * PI))
		token.scale = Vector2.ONE * (1.0 + sin(t * PI) * 0.22 - t * 0.24)
		token.modulate.a = minf(1.0, (1.0 - t) * 4.0)
	, 0.0, 1.0, 0.32).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	travel.tween_callback(func():
		var current := landing.get_ref() as Control
		if current != null and current.is_visible_in_tree(): accent(current, 1.12)
		token.queue_free())
