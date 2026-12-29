extends RefCounted
## Shared ink, cut-paper tags and chapter illustrations. No gameplay state here.
const DIR := "res://art/ui/journal/"
const INK := Color("3c3023")
const GREEN := Color("214d42")
const GOLD := Color("ffd489")
const CREAM := Color("fff0cd")
const RUST := Color("a13f1d")
const SHEETS := {
	"company":["guard","swordsman","mage","standardbearer","ranger"],
	"companions":["hero","musician","amy","rain","zhuli","serin"],
	"specialists":["spearman","warder","warlock","apothecary","silencer","escort"]
}
# Cuts pass through transparent gutters, including the flag tip and the mage's tassel.
# Each row can have a different horizontal gutter. All coordinates are in source pixels.
const CUTS := {
	"company": {"x": [[0, 512, 1024, 1536]], "y": [0, 512, 1024]},
	"companions": {"x": [[0, 522, 1013, 1536]], "y": [0, 505, 1024]},
	"specialists": {"x": [[0, 512, 1017, 1536], [0, 518, 984, 1536]], "y": [0, 512, 1024]},
	"treasures": {"x": [[0, 335, 637, 959, 1274, 1619]], "y": [0, 329, 652, 972]},
	"vignettes": {"x": [[0, 510, 1014, 1536], [0, 500, 1017, 1536]], "y": [0, 484, 1024]},
	"encounters": {"x": [[0, 502, 1009, 1536], [0, 493, 1010, 1536]], "y": [0, 500, 1024]}
}
static var _art := {}
static var _fonts := {}

static func image(key: String) -> Texture2D:
	if not _art.has(key):
		var suffix := ".png" if key in ["trail","journal","canvas","glade","vignettes","encounters","treasures"] or key in SHEETS else ".svg"
		_art[key] = load(DIR + key + suffix)
	return _art[key]

static func _tile(sheet: String, index: int) -> AtlasTexture:
	var key := sheet + "_" + str(index)
	if not _art.has(key):
		var layout: Dictionary = CUTS[sheet]
		var columns: int = layout.x[0].size() - 1
		var col := index % columns
		var row := floori(float(index) / columns)
		var x: Array = layout.x[0 if layout.x.size() == 1 else row]
		var y: Array = layout.y
		var part := AtlasTexture.new()
		part.atlas = image(sheet)
		part.region = Rect2(x[col], y[row], x[col + 1] - x[col], y[row + 1] - y[row])
		part.filter_clip = true
		_art[key] = part
	return _art[key]

static func portrait(id: StringName) -> Texture2D:
	var role := "guard" if id == &"sample_guard" else String(id)
	for sheet: String in SHEETS:
		var index: int = SHEETS[sheet].find(role)
		if index >= 0: return _tile(sheet, index)
	return null

static func treasure(index: int) -> AtlasTexture:
	return _tile("treasures", index)

static func scene(index: int, sheet := "vignettes") -> AtlasTexture:
	return _tile(sheet, index)

static func miniature(parent: Control, index: int, width: float) -> TextureRect:
	var art := TextureRect.new()
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.texture = scene(index)
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.custom_minimum_size.x = width
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(art)
	return art

static func font(display := false) -> Font:
	if not _fonts.has(display):
		var typeface := SystemFont.new()
		typeface.font_names = PackedStringArray(["STXinwei", "华文新魏", "STKaiti","KaiTi","Microsoft YaHei"]) if display else PackedStringArray(["STKaiti","KaiTi","楷体","Kaiti SC","Microsoft YaHei"])
		typeface.font_weight = 700
		var cut := FontVariation.new()
		cut.base_font = typeface
		cut.variation_embolden = 0.6 if display else 0.46
		_fonts[display] = cut
	return _fonts[display]

static func skin(key: String, pad := 10.0) -> StyleBoxTexture:
	var s := StyleBoxTexture.new()
	s.texture = image(key)
	var cut := Vector2(17,12)
	match key:
		"leaf","folio","ink","cloth": cut = Vector2(25,25)
		"strap": cut = Vector2(24,54)
		"well","hole": cut = Vector2(7,7)
		"tab","label": cut = Vector2(7,6)
		"brush": cut = Vector2(20,8)
		"title": cut = Vector2.ZERO
	for side in 4:
		s.set_texture_margin(side, cut.x if side % 2 == 0 else cut.y)
	s.set_content_margin_all(pad)
	return s

static func gap(pad := 0.0) -> StyleBoxEmpty:
	var s := StyleBoxEmpty.new()
	s.set_content_margin_all(pad)
	return s

static func action(button: Button, key := "ember", pixels := 18) -> void:
	for state in ["normal","hover","pressed","hover_pressed","disabled"]:
		var variant := key
		if state == "disabled": variant = "quiet"
		elif key != "ticket":
			if state == "hover": variant += "_lit"
			if state in ["pressed","hover_pressed"]: variant += "_down"
		var s := skin(variant, 5)
		s.content_margin_left = 17
		s.content_margin_right = 17
		if key == "ticket" and state == "hover": s.modulate_color = Color("ffdc97")
		button.add_theme_stylebox_override(state,s)
		button.add_theme_color_override("font_color" if state == "normal" else "font_"+state+"_color", INK if key == "ticket" and state != "disabled" else CREAM)
	button.add_theme_color_override("font_focus_color",INK if key == "ticket" else CREAM)
	button.add_theme_font_size_override("font_size",pixels)
	button.add_theme_font_override("font",font())
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

static func brush(button: Button) -> void:
	for state in ["normal","hover","pressed","hover_pressed","disabled"]:
		var s := skin("brush",2)
		var chosen: bool = state in ["pressed","hover_pressed"]
		if not chosen: s.modulate_color.a = 0.14 if state == "hover" else 0.0
		button.add_theme_stylebox_override(state,s)
		button.add_theme_color_override("font_color" if state == "normal" else "font_"+state+"_color", CREAM if chosen else INK)
	button.add_theme_font_override("font",font())
	button.add_theme_font_size_override("font_size",18)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

static func title(label: Label, pixels := 27) -> void:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font",font(true))
	label.add_theme_font_size_override("font_size",pixels)
	label.add_theme_color_override("font_color",CREAM)
	var s := skin("title",0)
	s.content_margin_bottom = 6
	label.add_theme_stylebox_override("normal",s)

static func heading(label: Label, pixels := 22, color := GREEN) -> void:
	label.add_theme_color_override("font_color",color)
	label.add_theme_font_override("font",font())
	label.add_theme_font_size_override("font_size",pixels)

static func divider(label: Label) -> void:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.resized.connect(label.queue_redraw)
	label.draw.connect(func():
		var mid := label.size * 0.5
		var offset := maxf(78.0, label.get_theme_font_size("font_size")*1.5+36)
		for signum in [-1,1]:
			var start := Vector2(mid.x+(offset+33)*signum,mid.y)
			var end := Vector2(mid.x+(mid.x-5)*signum,mid.y)
			if mid.x > 124:
				label.draw_line(start,end,Color("9f7844"),1,true)
				label.draw_circle(end,2.5,Color("9f7844"),true,-1,true)
			var branch := Rect2(mid.x+signum*offset-24,mid.y-12,48,24)
			if signum < 0: branch.size.x *= -1
			label.draw_texture_rect(image("sprig"),branch,false))
