extends SceneTree
## Check the actual imported textures. A flag, tassel or staff crossing the cut is visible
## on the wrong card even if every file imported successfully.
const Art := preload("res://scripts/ui/journal_art.gd")
var failures := 0
var count := 0

func _initialize() -> void:
	for sheet: String in Art.CUTS:
		var source: Image = Art.image(sheet).get_image()
		var layout: Dictionary = Art.CUTS[sheet]
		var columns: int = layout.x[0].size() - 1
		var rows: int = layout.y.size() - 1
		_check(source.detect_alpha() != Image.ALPHA_NONE, sheet + " needs alpha")
		for index in columns * rows:
			var tile: AtlasTexture
			if sheet in Art.SHEETS and index < Art.SHEETS[sheet].size():
				tile = Art.portrait(Art.SHEETS[sheet][index])
			elif sheet == "treasures":
				tile = Art.treasure(index)
			else:
				tile = Art.scene(index, sheet)
			var region := Rect2i(tile.region)
			var name_tag := "%s[%d]" % [sheet, index]
			_check(tile.atlas == Art.image(sheet) and tile.filter_clip, name_tag + " source")
			_check(Rect2i(Vector2i.ZERO, source.get_size()).encloses(region), name_tag + " bounds")
			var max_alpha := 0.0
			for x in range(region.position.x, region.end.x):
				max_alpha = maxf(max_alpha, source.get_pixel(x, region.position.y).a)
				max_alpha = maxf(max_alpha, source.get_pixel(x, region.end.y - 1).a)
			for y in range(region.position.y, region.end.y):
				max_alpha = maxf(max_alpha, source.get_pixel(region.position.x, y).a)
				max_alpha = maxf(max_alpha, source.get_pixel(region.end.x - 1, y).a)
			_check(max_alpha < 0.10, name_tag + " cut intersects artwork, alpha %.3f" % max_alpha)
			var used := source.get_region(region).get_used_rect()
			_check(used.size.x > region.size.x * 0.35 and used.size.y > region.size.y * 0.35, name_tag + " empty")
			count += 1
	_check(count == 45, "Expected 18 portrait-sheet entries, 15 tokens and 12 scenes")
	print("JOURNAL_ART: %d regions, %d failures" % [count, failures])
	quit(1 if failures else 0)

func _check(ok: bool, reason: String) -> void:
	if ok: return
	failures += 1
	push_error(reason)
