extends RefCounted
const ICON := preload("res://art/ui/journal/coin.svg")

static func price(button: Button, amount: int, prefix := "", pixels := 21) -> void:
	button.text = ("%s  " % prefix if not prefix.is_empty() else "") + str(amount)
	button.icon = ICON
	button.add_theme_constant_override("icon_max_width", pixels)
	button.add_theme_constant_override("h_separation", 5)
	button.accessibility_name = "%s %d 金币" % [prefix, amount]

static func coin(parent: Control, pixels := 25) -> TextureRect:
	var view := TextureRect.new()
	view.texture = ICON
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	view.custom_minimum_size = Vector2(pixels, pixels)
	view.tooltip_text = "金币"
	view.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(view)
	return view

static func rich(value: String) -> String:
	return value.replace(" 金币", "金币").replace("金币", " [img=21x21]res://art/ui/journal/coin.svg[/img]")
