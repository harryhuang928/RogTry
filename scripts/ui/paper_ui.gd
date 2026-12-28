extends RefCounted
## Shared approved paper UI resources. Artwork is immutable; state remains in controllers.
const DIR := "res://art/ui/paper/"
const INK := Color("303936")
const JADE := Color("51786a")
const IVORY := Color("f1eadd")
const MUTED := Color("68776b")
const AMBER := Color("dda45c")
const ART := {
	"guard": "guard-v1", "sample_guard": "guard-v1", "swordsman": "swordsman-v2-portrait-trial",
	"mage": "mage-v1", "hero": "hero-v1", "standardbearer": "standardbearer-v2-portrait-trial",
	"ranger": "ranger-v1", "musician": "musician-v2", "amy": "amy-v2", "rain": "rain-v2",
	"zhuli": "zhuli-v1", "serin": "serin-v2-portrait-trial", "spearman": "spearman-v1",
	"warlock": "warlock-v2", "apothecary": "apothecary-v1", "warder": "warder-v2",
	"silencer": "silencer-v4", "escort": "escort-v1"
}
static var _textures: Dictionary = {}
static var _portraits: Dictionary = {}
static var _busts: Dictionary = {}

static func texture(key: String) -> Texture2D:
	var path := DIR + key + ".png"
	if not _textures.has(path): _textures[path] = load(path)
	return _textures[path]

static func character(id: StringName, portrait: bool = false) -> Texture2D:
	var key := String(id)
	if not ART.has(key): return null
	var path: String = "res://art/concepts/naiwa/naiwa-" + ART[key] + ".png"
	if not _textures.has(path): _textures[path] = load(path)
	if not portrait: return _textures[path]
	if not _portraits.has(key):
		# Reviewed collarbone crops include head accessories and preserve aspect ratio.
		var crops: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://art/concepts/naiwa/portrait-audit-20261223.json")).get("viewports", {})
		var r: Array = crops.get(key, [300, 0, 700, 530])
		# Latest identity revisions have slightly taller head adornments.
		if key in ["rain", "warder", "warlock"]: r = [220, 0, 850, 600]
		if key in ["amy", "silencer", "musician"]: r = [280, 0, 760, 540]
		var atlas := AtlasTexture.new()
		atlas.atlas = _textures[path]
		atlas.region = Rect2(r[0], r[1], r[2], r[3])
		atlas.filter_clip = true
		_portraits[key] = atlas
	return _portraits[key]

static func bust(id: StringName) -> Texture2D:
	var key := String(id)
	if not _busts.has(key):
		var source := character(id)
		if source == null: return null
		var atlas := AtlasTexture.new()
		atlas.atlas = source
		atlas.region = Rect2(160, 0, 980, 920)
		atlas.filter_clip = true
		_busts[key] = atlas
	return _busts[key]

static func style(key: String, margin: float = 12.0) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = texture(key)
	var horizontal := 18.0
	var vertical := 18.0
	if key.begins_with("button"):
		horizontal = 20.0
		vertical = 20.0
		box.texture_margin_left = horizontal
		box.texture_margin_right = horizontal
		box.texture_margin_top = vertical
		box.texture_margin_bottom = vertical
		# Fixed 2/3 texture scale makes capsule endcaps fit a 42px button.
		box.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	elif key == "equipment_slot":
		horizontal = 5.0
		vertical = 5.0
	elif key == "nameplate":
		horizontal = 10.0
		vertical = 6.0
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_texture_margin(side, horizontal if side in [SIDE_LEFT, SIDE_RIGHT] else vertical)
		box.set_content_margin(side, margin)
	return box

static func outline(color: Color = AMBER) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color.TRANSPARENT
	box.border_color = color
	box.set_border_width_all(2)
	box.set_corner_radius_all(12)
	return box

static func theme(base: Theme) -> Theme:
	var result := base.duplicate() as Theme
	result.default_font_size = 17
	for type: StringName in [&"Label", &"RichTextLabel", &"LineEdit"]:
		result.set_color(&"font_color" if type != &"RichTextLabel" else &"default_color", type, INK)
	result.set_color(&"font_placeholder_color", &"LineEdit", MUTED)
	result.set_stylebox(&"normal", &"LineEdit", style("panel_light", 8))
	result.set_stylebox(&"focus", &"LineEdit", outline())
	result.set_stylebox(&"panel", &"PopupPanel", style("panel_light", 20))
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var key := "button_hover" if state == "hover" else "button_pressed" if state in ["pressed", "hover_pressed"] else "button_normal"
		var box := style(key, 10)
		box.content_margin_left = 24
		box.content_margin_right = 24
		if state == "disabled": box.modulate_color = Color(1, 1, 1, 0.4)
		result.set_stylebox(state, &"Button", box)
	for color_name in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_hover_pressed_color"]:
		result.set_color(color_name, &"Button", IVORY)
	result.set_color(&"font_disabled_color", &"Button", Color("a7afa3"))
	result.set_stylebox(&"focus", &"Button", outline())
	return result

static func label(parent: Node, text: String = "", font_size: int = 16, color: Color = INK) -> Label:
	var node := Label.new()
	node.text = text
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_theme_font_size_override("font_size", font_size)
	node.add_theme_color_override("font_color", color)
	parent.add_child(node)
	return node

static func full(control: Control, parent: Node) -> void:
	parent.add_child(control)
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE

static func card_styles(button: Button, normal: String = "slot_normal") -> void:
	for state in ["normal", "disabled", "hover"]:
		button.add_theme_stylebox_override(state, style(normal, 4))
	for state in ["pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(state, style("slot_selected", 4))
	button.add_theme_stylebox_override("focus", outline())


static func extra_style(key: String, margin: float = 18.0) -> StyleBoxTexture:
	var box := load(DIR + "other-screens-v1/" + key + ".tres").duplicate() as StyleBoxTexture
	box.set_content_margin_all(margin)
	return box

static func page_theme(base: Theme) -> Theme:
	var result := theme(base if base != null else preload("res://data/ui/battle_theme.tres"))
	result.set_color("font_disabled_color", "Button", Color("68776b"))
	result.set_stylebox("panel", "PanelContainer", extra_style("offer_light", 18))
	result.set_stylebox("panel", "PopupPanel", extra_style("reward_panel", 24))
	result.set_stylebox("panel", "PopupMenu", extra_style("reward_panel", 16))
	result.set_stylebox("hover", "PopupMenu", style("button_hover", 8))
	result.set_color("font_color", "PopupMenu", INK)
	result.set_color("font_hover_color", "PopupMenu", IVORY)
	result.set_stylebox("panel", "TooltipPanel", extra_style("reward_panel", 14))
	result.set_color("font_color", "TooltipLabel", INK)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		result.set_stylebox(state, "OptionButton", result.get_stylebox(state, "Button"))
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_disabled_color"]:
		result.set_color(color_name, "OptionButton", result.get_color(color_name, "Button"))
	for type in ["CheckButton", "CheckBox"]:
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var empty := StyleBoxEmpty.new()
			empty.set_content_margin_all(8)
			result.set_stylebox(state, type, empty)
		for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
			result.set_color(color_name, type, INK)
		result.set_stylebox("focus", type, outline())
	for type in ["HScrollBar", "VScrollBar"]:
		var track := StyleBoxFlat.new()
		track.bg_color = Color("d7d8cc")
		track.set_corner_radius_all(4)
		track.set_content_margin_all(5)
		result.set_stylebox("scroll", type, track)
		for state in ["grabber", "grabber_highlight", "grabber_pressed"]:
			var handle := track.duplicate() as StyleBoxFlat
			handle.bg_color = JADE if state == "grabber" else JADE.lightened(0.15)
			result.set_stylebox(state, type, handle)
	return result

static func equipment_badge(definition: EquipmentDefinition, pixels: int = 64) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "EquipmentBadge"
	panel.custom_minimum_size = Vector2(pixels, pixels)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var quality := "common" if definition == null or definition.quality == "普通" else "rare" if definition.quality == "稀有" else "epic"
	panel.add_theme_stylebox_override("panel", extra_style("inventory_" + quality, 8))
	if definition != null:
		panel.tooltip_text = definition.display_name + "\n" + definition.describe()
		if String(definition.id) in ["C01", "C02", "C03", "C04", "C06"]:
			var icon := TextureRect.new()
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.texture = texture("item_" + String(definition.id))
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			panel.add_child(icon)
		else:
			var caption := label(panel, definition.display_name.left(2), 17, IVORY)
			caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return panel

static func portrait(parent: Node, id: StringName, height: float = 82.0) -> TextureRect:
	var image := TextureRect.new()
	image.name = "ProfessionPortrait"
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.texture = character(id, true)
	image.custom_minimum_size.y = height
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(image)
	return image


static func readable_bbcode(value: String) -> String:
	# Legacy public descriptions used pale headings on dark panels.
	return value.replace("[color=#e1bd78]", "[color=#805822]").replace("[color=#92b2bd]", "[color=#51786a]")
