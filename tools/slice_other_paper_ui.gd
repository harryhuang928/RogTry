extends SceneTree
## Offline normalization of the two generated sheets. Does not modify runtime UI.
const OUT := "res://art/ui/paper/other-screens-v1/"
var manifest := {"date": "2026-12-25", "status": "sliced; current integration status in README.md", "assets": {}}
var failures := 0

func _initialize() -> void:
	var map_sheet := Image.load_from_file(ProjectSettings.globalize_path(OUT + "source-map.png"))
	var panel_sheet := Image.load_from_file(ProjectSettings.globalize_path(OUT + "source-panels.png"))
	var names := ["monster", "elite", "boss", "treasure", "shop", "unknown", "ancient", "rest"]
	var columns := [54, 416, 778, 1141]
	for i in names.size():
		var region := Rect2i(columns[i % 4], 130 if i < 4 else 548, 338, 346)
		_slice(map_sheet, "map_" + names[i], region, 0.0, Vector2i(128, 128), true, 0, "source-map.png")
	var specs := {
		"offer_light": [Rect2i(41, 103, 324, 484), 25.0, Vector2i(162, 242), 18],
		"offer_jade": [Rect2i(412, 103, 324, 484), 25.0, Vector2i(162, 242), 18],
		"reward_panel": [Rect2i(785, 104, 710, 482), 26.0, Vector2i(355, 241), 18],
		"inventory_common": [Rect2i(41, 697, 259, 261), 35.0, Vector2i(96, 96), 16],
		"inventory_rare": [Rect2i(350, 697, 259, 261), 35.0, Vector2i(96, 96), 16],
		"inventory_epic": [Rect2i(659, 697, 259, 261), 35.0, Vector2i(96, 96), 16],
		"choice_strip": [Rect2i(976, 748, 516, 161), 34.0, Vector2i(258, 81), 20],
	}
	for key: String in specs:
		var spec: Array = specs[key]
		_slice(panel_sheet, key, spec[0], spec[1], spec[2], false, spec[3], "source-panels.png")
	var file := FileAccess.open(OUT + "slices.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(manifest, "  "))
	print("OTHER_UI_SLICED: %d assets, %d failures" % [manifest.assets.size(), failures])
	quit(1 if failures else 0)

func _slice(sheet: Image, key: String, region: Rect2i, radius: float, target: Vector2i, ellipse: bool, margin: int, source: String) -> void:
	var piece := sheet.get_region(region)
	piece.convert(Image.FORMAT_RGBA8)
	var half := Vector2(piece.get_size()) / 2.0
	for y in piece.get_height():
		for x in piece.get_width():
			var p := Vector2(x + 0.5, y + 0.5) - half
			var distance: float
			if ellipse:
				distance = ((p / half).length() - 1.0) * minf(half.x, half.y)
			else:
				var q := p.abs() - (half - Vector2.ONE * radius)
				distance = q.max(Vector2.ZERO).length() + minf(maxf(q.x, q.y), 0.0) - radius
			var color := piece.get_pixel(x, y)
			color.a = minf(color.a, clampf(0.5 - distance, 0.0, 1.0))
			piece.set_pixel(x, y, color)
	piece.resize(target.x, target.y, Image.INTERPOLATE_LANCZOS)
	var saved := piece.save_png(OUT + key + ".png")
	var transparent := 0
	var opaque := 0
	for y in piece.get_height():
		for x in piece.get_width():
			var alpha := piece.get_pixel(x, y).a
			if alpha < 0.01: transparent += 1
			if alpha > 0.99: opaque += 1
	var valid := saved == OK and transparent > 0 and opaque > target.x * target.y / 2 and piece.get_pixel(0, 0).a < 0.01
	if not valid:
		failures += 1
		push_error("Invalid slice: " + key)
	manifest.assets[key] = {"source": source, "region": [region.position.x, region.position.y, region.size.x, region.size.y], "mask": "ellipse" if ellipse else "rounded_rect", "radius": radius, "size": [target.x, target.y], "transparent_pixels": transparent, "opaque_pixels": opaque, "valid": valid, "nine_patch_margin": margin, "display_size": [64, 64] if ellipse else [target.x, target.y], "filter": "linear", "mipmaps": false}
	if margin > 0:
		var resource_text := '[gd_resource type="StyleBoxTexture" load_steps=2 format=3]\n\n[ext_resource type="Texture2D" path="%s%s.png" id="1"]\n\n[resource]\ntexture = ExtResource("1")\n' % [OUT, key]
		for side in ["left", "top", "right", "bottom"]:
			resource_text += "texture_margin_%s = %d.0\ncontent_margin_%s = %d.0\n" % [side, margin, side, margin]
		var resource_file := FileAccess.open(OUT + key + ".tres", FileAccess.WRITE)
		resource_file.store_string(resource_text)
