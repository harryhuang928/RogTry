extends Control
## Hand-cut command pennants and encounter seals. All coordinates use a 48 px square.
const PAPER := Color("fff4cf")
const GOLD := Color("ffce73")
const INK := Color("492d29")
const JADE := Color("17615f")
const COLOURS := {
	"rebirth":"ae493e", "impatience":"af4731", "vitality":"8c3757",
	"damage":"a13d35", "initiative":"8f461d", "bastion":"545086",
	"fervor":"ad4021", "triage":"865036", "last_stand":"733363"
}

var symbol := ""
var command := false

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE

func set_mark(key: String, is_command: bool) -> void:
	symbol = key
	command = is_command
	queue_redraw()

func _points(coords: Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for i in range(0, coords.size(), 2):
		result.append(Vector2(coords[i], coords[i + 1]))
	return result

func _fill(coords: Array, ink := PAPER) -> void:
	draw_colored_polygon(_points(coords), ink)

func _stroke(coords: Array, weight := 2.1, ink := PAPER) -> void:
	draw_polyline(_points(coords), ink, weight, true)

func _draw() -> void:
	if symbol.is_empty(): return
	var side := minf(size.x, size.y) / 48.0
	draw_set_transform(size * 0.5, 0.0, Vector2.ONE * side)
	if command:
		# Bound crosspiece, paired tails and a cool green face.
		_fill([-19,-19,19,-19,19,22,0,15,-19,22], INK)
		_fill([-18,-18,18,-18,18,20,0,13,-18,20], GOLD)
		_fill([-16,-17,16,-17,16,17,0,11,-16,17], JADE)
		_fill([-16,-16,16,-16,16,-13,-16,5], Color("257774"))
		_stroke([-23,-19,23,-19], 6.0, INK)
		_stroke([-23,-19,23,-19], 3.4, GOLD)
		for x in [-13,13]: _stroke([x,-22,x,-16], 3.0)
		draw_set_transform(size * 0.5 + Vector2.UP * 2 * side, 0.0, Vector2.ONE * side)
		_flag()
	else:
		var palette := ["874738", "74416a", "345d76", "246457", "943e34"]
		var face := Color(COLOURS.get(symbol, palette[symbol.hash() % palette.size()]))
		draw_circle(Vector2.ZERO, 22, INK, true, -1.0, true)
		draw_circle(Vector2.ZERO, 20.6, GOLD, true, -1.0, true)
		draw_circle(Vector2.ZERO, 18.4, face, true, -1.0, true)
		draw_arc(Vector2.ZERO, 16.6, 3.5, 5.8, 20, Color(PAPER,0.52), 1.3, true)
		draw_arc(Vector2.ZERO, 16.6, 0.32, 2.82, 20, face.darkened(0.32), 1.6, true)
		for x in [-19,19]:
			draw_circle(Vector2(x,0), 2.8, INK)
			draw_circle(Vector2(x,0), 1.7, GOLD)
		_seal(face)

func _flag() -> void:
	match symbol:
		"iron": # Laced cuirass.
			_fill([-12,-8,-6,-11,0,-6,6,-11,12,-8,9,-2,9,7,0,11,-9,7,-9,-2])
			_stroke([-9,-3,0,1,9,-3], 2.5, JADE)
			_stroke([-9,3,0,7,9,3], 2.5, JADE)
		"mirror":
			_fill([0,-13,10,0,0,13,-10,0])
			_fill([0,-9,6,0,0,9,-6,0], JADE)
			_fill([0,-7,5,0,0,7], GOLD)
			_stroke([-13,-6,-13,6], 1.7, GOLD)
			_stroke([13,-6,13,6], 1.7, GOLD)
		"drum":
			_fill([-11,-2,11,-2,10,9,-10,9])
			_stroke([-10,1,-5,7,0,1,5,7,10,1], 2.1, JADE)
			for sign_x in [-1,1]:
				draw_circle(Vector2(10*sign_x,-10), 2.6, GOLD)
				draw_line(Vector2(10*sign_x,-10), Vector2(sign_x,-4), PAPER, 2.5, true)
		"triage": # Sprouting branch.
			_fill([-12,-5,-4,-4,0,1,0,6,-8,4,-12,0], GOLD)
			_fill([1,1,2,-7,7,-11,12,-11,11,-4,7,0])
			_stroke([0,11,0,3,6,-4], 2.7)
		"ward":
			_fill([-11,-8,0,-12,11,-8,10,1,7,7,0,12,-7,7,-10,1])
			_fill([-8,-6,0,-9,8,-6,7,1,5,5,0,9,-5,5,-7,1], JADE)
			_fill([0,-7,2,-2,6,0,2,2,0,7,-2,2,-6,0,-2,-2], GOLD)

func _seal(face: Color) -> void:
	if not COLOURS.has(symbol):
		var seal := preload("res://scripts/ui/expedition_symbols.gd").icon(symbol)
		draw_texture_rect(seal, Rect2(-14, -14, 28, 28), false)
		return
	match symbol:
		"rebirth":
			draw_arc(Vector2.ZERO, 10, -1.22, 3.6, 36, PAPER, 3.3, true)
			_fill([-14,-4,-5,-12,-5,-2])
			_fill([0,-7,2,-2,6,0,2,2,0,7,-2,2,-6,0,-2,-2],GOLD)
		"impatience":
			_fill([-7,-9,-3,-12,3,-12,7,-9,3,3,-3,3])
			draw_circle(Vector2(0,9), 3.2, GOLD)
			for x in [-11,11]: _stroke([x,-6,x,4],2.2,GOLD)
		"vitality":
			_fill([0,-6,4,-10,9,-10,13,-6,13,-1,10,4,0,12,-10,4,-13,-1,-13,-6,-9,-10,-4,-10])
			_stroke([-9,0,-4,0,-2,-3,1,4,4,0,9,0], 2.1, face)
		"damage":
			_fill([-6,3,5,-10,12,-12,10,-5,-3,6])
			_stroke([-10,0,0,10], 3.0, GOLD)
			_stroke([-6,6,-11,11], 4.0)
		"initiative":
			_fill([2,-13,11,-13,3,-2,10,-2,-6,14,-2,3,-10,3], GOLD)
			_stroke([-12,-4,-6,-4])
			_stroke([-9,-9,-3,-9])
		"bastion":
			_fill([-11,-10,-7,-10,-7,-5,-2,-5,-2,-10,2,-10,2,-5,7,-5,7,-10,11,-10,11,-1,9,1,11,10,-11,10,-9,1,-11,-1])
			_stroke([-10,0,10,0],2.2,face)
			_fill([-3,11,-3,6,0,3,3,6,3,11],face)
		"fervor":
			_fill([0,-14,7,-7,9,-1,12,-4,11,4,8,9,2,13,-4,12,-10,8,-12,1,-7,-8,-5,-2,-1,-6],GOLD)
			_fill([0,-4,5,4,4,9,0,11,-4,8,-5,4],PAPER)
		"triage":
			_fill([-4,-12,4,-12,4,-4,12,-4,12,4,4,4,4,12,-4,12,-4,4,-12,4,-12,-4,-4,-4])
			_stroke([-6,0,6,0],1.9,face)
			_stroke([0,-6,0,6],1.9,face)
		"last_stand":
			_fill([0,-13,5,-7,4,3,0,10,-4,3,-5,-7])
			_stroke([-11,-6,-10,4,-5,10], 2.8, GOLD)
			_stroke([11,-6,10,4,5,10], 2.8, GOLD)
			_stroke([-7,3,7,3], 2.7, GOLD)
