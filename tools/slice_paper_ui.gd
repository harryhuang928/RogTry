extends SceneTree
## Deterministic slicing and alpha normalization of generated production components.
const OUT := "res://art/ui/paper/"
func _initialize() -> void:
	var sheet := Image.load_from_file(ProjectSettings.globalize_path(OUT + "source-sheet.png"))
	var slices := {
		"button_normal": [Rect2i(54, 75, 458, 122), 60.0, 0.34],
		"button_hover": [Rect2i(538, 75, 460, 122), 60.0, 0.34],
		"button_pressed": [Rect2i(1024, 75, 460, 122), 60.0, 0.34],
		"panel_light": [Rect2i(52, 269, 695, 353), 24.0, 0.5],
		"panel_dark": [Rect2i(788, 269, 698, 353), 24.0, 0.5],
		"slot_normal": [Rect2i(132, 693, 252, 253), 35.0, 0.5],
		"slot_selected": [Rect2i(472, 693, 252, 253), 35.0, 0.5],
		"equipment_slot": [Rect2i(812, 693, 252, 253), 35.0, 0.125],
		"nameplate": [Rect2i(1151, 693, 256, 253), 35.0, 0.125],
	}
	var manifest := {"source": "source-sheet.png", "background": "woodland.png", "tool": "built-in image_gen + Godot Image slicing", "slices": {}}
	for key: String in slices:
		var spec: Array = slices[key]
		var piece := sheet.get_region(spec[0])
		piece.convert(Image.FORMAT_RGBA8)
		var radius: float = spec[1]
		var half := Vector2(piece.get_size()) / 2.0
		# Generated sheet retained a backdrop: clip only outside the measured rounded silhouette.
		for y in piece.get_height():
			for x in piece.get_width():
				var q := (Vector2(x + 0.5, y + 0.5) - half).abs() - (half - Vector2.ONE * radius)
				var distance := q.max(Vector2.ZERO).length() + minf(maxf(q.x, q.y), 0.0) - radius
				var color := piece.get_pixel(x, y)
				color.a = clampf(0.5 - distance, 0.0, 1.0)
				piece.set_pixel(x, y, color)
		piece.resize(roundi(piece.get_width() * spec[2]), roundi(piece.get_height() * spec[2]), Image.INTERPOLATE_LANCZOS)
		assert(piece.save_png(OUT + key + ".png") == OK)
		manifest.slices[key] = {"source_rect": [spec[0].position.x, spec[0].position.y, spec[0].size.x, spec[0].size.y], "radius": radius, "scale": spec[2], "size": [piece.get_width(), piece.get_height()]}
	# Existing five equipment illustrations in the approved mockup; no invented equipment designs.
	var mockup := Image.load_from_file(ProjectSettings.globalize_path("res://art/ui/approved-paper-ui/formation-v1.png"))
	var icons := {"C03": Rect2i(542,318,40,38), "C04": Rect2i(599,318,40,38), "C06": Rect2i(653,318,40,38), "C01": Rect2i(862,546,40,38), "C02": Rect2i(545,775,38,38)}
	for key: String in icons:
		assert(mockup.get_region(icons[key]).save_png(OUT + "item_" + key + ".png") == OK)
	var file := FileAccess.open(OUT + "slices.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(manifest, "  "))
	print("PAPER_UI_SLICED: 9 RGBA components and 5 existing item icons")
	quit()
