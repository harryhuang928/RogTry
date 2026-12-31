extends RefCounted
## Visual tiers only. Characters use the run's grade, never their equipped items.
const Journal := preload("res://scripts/ui/journal_art.gd")
enum Kind { ITEM, PORTRAIT, OFFER, RELIC, ROW, FIELD, ROLL }
const HUES := [Color("92b398"), Color("8f81cb"), Color("d66489"), Color("e0a344")]
const EDGES := [Color("416c58"), Color("65569f"), Color("a23a61"), Color("965012")]
const LIGHTS := [Color("d4e4c9"), Color("d9d6ff"), Color("ffd1de"), Color("fff4ac")]
const BACKS := [Color("364740"), Color("333552"), Color("512d42"), Color("4e3926")]
const CORNER := preload("res://art/ui/paper/quality/gold_corner.svg")
const KEY := &"quality_tier"
static var _styles: Dictionary = {}

static func tier(quality: String) -> int:
	match quality:
		"散件", "普通", "common", "C": return 0
		"成装", "稀有", "rare", "B": return 1
		"史诗", "epic", "A": return 2
		"S": return 3
	return -1

## Drawing on the existing control leaves focus, child indexes and drag routing intact.
static func apply(node: Control, grade: int, kind: Kind = Kind.ITEM) -> void:
	if grade < 0 or grade >= HUES.size(): grade = -1
	if node.get_meta(KEY, -1) == grade and node.get_meta(&"frame_kind", -1) == kind: return
	if not node.has_meta(KEY):
		node.draw.connect(_paint.bind(node))
	node.set_meta(KEY, grade)
	node.set_meta(&"frame_kind", kind)
	node.queue_redraw()

static func plate(grade: int, margin: int, radius: int = 12) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = BACKS[grade] if grade >= 0 else Color("303c39")
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(margin)
	if grade < 0:
		box.border_color = Color("708077")
		box.set_border_width_all(1)
	return box

static func _line(node: Control, rect: Rect2, radius: int, thickness: int, color: Color) -> void:
	var key := Vector3i(radius, thickness, color.to_rgba32() >> 8)
	if not _styles.has(key):
		var box := StyleBoxFlat.new()
		box.draw_center = false
		box.set_corner_radius_all(radius)
		box.set_border_width_all(thickness)
		box.border_color = color
		box.anti_aliasing_size = 0.7
		_styles[key] = box
	node.draw_style_box(_styles[key], rect)

static func _paint(node: Control) -> void:
	var grade: int = node.get_meta(KEY)
	var small := minf(node.size.x, node.size.y)
	if small < 12: return
	var kind: Kind = node.get_meta(&"frame_kind")
	if ((kind == Kind.OFFER and node is PanelContainer) or (kind == Kind.PORTRAIT and node is Button)) and grade >= 0:
		node.draw_texture_rect(Journal.image("roll"+str(grade)),Rect2(Vector2.ZERO,node.size),false)
		_stars(node,grade,kind)
		return
	if kind in [Kind.FIELD,Kind.ROLL]:
		if kind == Kind.FIELD and not node._fighter_present: return
		var texture := Journal.image(("field" if kind == Kind.FIELD else "roll") + str(grade if grade >= 0 else 4))
		var width := minf(node.size.x,node.size.y*0.92)
		var paper := Rect2((node.size.x-width)*0.5,1,width,node.size.y-3)
		node.draw_texture_rect(texture,Rect2(paper.position+Vector2(1,2),paper.size),false,Color("38241855"))
		node.draw_texture_rect(texture,paper,false)
		if grade >= 0: _stars(node,grade,kind)
		return
	if grade < 0: return
	var item := kind == Kind.ITEM
	var bounds := Rect2(Vector2.ZERO, node.size)
	var radius := clampi(roundi(small * 0.19), 4, 12) if item else 12
	var width := 4 if small < 80 else 5
	if small < 36:
		_line(node, bounds, radius, 2, HUES[grade])
		return
	_line(node, bounds, radius, width + 1, EDGES[grade])
	_line(node, bounds.grow(-1), radius - 1, width - 1, HUES[grade])
	_line(node, bounds.grow(-1), radius - 1, 1, HUES[grade].lerp(LIGHTS[grade], 0.65))
	if grade == 3:
		_gild(node, small)
	if not item and kind != Kind.ROW:
		_stars(node, grade, kind)
	elif item and small >= 42:
		for i in grade + 1:
			var center := Vector2(node.size.x / 2.0 + (i - grade * 0.5) * 6.5, 3.5)
			_diamond(node, center, 3.4, EDGES[grade], LIGHTS[grade])

static func _diamond(node: Control, at: Vector2, r: float, edge: Color, fill: Color) -> void:
	for i in 2:
		var span := r if i == 0 else r * 0.66
		node.draw_colored_polygon(PackedVector2Array([at + Vector2(0,-span), at + Vector2(span,0), at + Vector2(0,span), at - Vector2(span,0)]), edge if i == 0 else fill)

static func _stars(node: Control, grade: int, kind: Kind) -> void:
	var radius := 7.5 if kind == Kind.RELIC else 5.5 if kind == Kind.OFFER else 4.7 if kind in [Kind.ROLL,Kind.FIELD] else 4.0
	var count := grade + 1
	var spacing := radius * 2.35
	var mid := Vector2(node.size.x * 0.5, radius + (5 if kind in [Kind.ROLL,Kind.FIELD] else 2))
	var half := (count * spacing + 2 * radius) * 0.5
	var bottom := mid.y + radius + 2
	var label := PackedVector2Array([Vector2(-half - 4,1), Vector2(half + 4,1),Vector2(half - 2,bottom - 2),Vector2(0,bottom),Vector2(-half + 2,bottom - 2)])
	for i in label.size(): label[i].x += mid.x
	node.draw_colored_polygon(label, EDGES[grade])
	for i in count:
		var center := mid + Vector2((i - (count - 1) * 0.5) * spacing, 0)
		var star := PackedVector2Array()
		for j in 10:
			star.append(center + Vector2.UP.rotated(j * PI / 5) * radius * (1.0 if j % 2 == 0 else 0.48))
		node.draw_colored_polygon(star, LIGHTS[grade])
		star.append(star[0])
		node.draw_polyline(star, LIGHTS[grade], 0.7, true)

static func _gild(node: Control, small: float) -> void:
	var side := clampf(small * 0.27, 16.0, 38.0)
	for x in [0, 1]:
		for y in [0, 1]:
			node.draw_set_transform(node.size * Vector2(x, y), 0.0, Vector2(1 - 2 * x, 1 - 2 * y))
			var factor := 0.7 if y == 1 and node.size.y > 95 and node.size.x < 160 else 1.0
			node.draw_texture_rect(CORNER, Rect2(0,0,side * factor,side * factor), false)
	node.draw_set_transform(Vector2.ZERO)
	if small >= 50:
		for x in [3.5, node.size.x - 3.5]:
			var pos := Vector2(x, node.size.y * 0.5)
			_diamond(node,pos,4.5,EDGES[3], Color("ff9955"))
			node.draw_circle(pos - Vector2(0,1), 1.35, LIGHTS[3], true, -1, true)
