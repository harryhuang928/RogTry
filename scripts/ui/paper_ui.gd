extends RefCounted
## Shared approved paper UI resources. Artwork is immutable; state remains in controllers.
const Journal := preload("res://scripts/ui/journal_art.gd")
const DIR := "res://art/ui/paper/"
const Motion := preload("res://scripts/ui/paper_motion.gd")
const Quality := preload("res://scripts/ui/quality_frame.gd")
const INK := Journal.INK
const JADE := Journal.GREEN
const IVORY := Journal.CREAM
const MUTED := Color("705c41")
const AMBER := Color("e47529")
const ART := {
	"guard": "guard-v1", "sample_guard": "guard-v1", "swordsman": "swordsman-v2-portrait-trial",
	"mage": "mage-v1", "hero": "hero-v1", "standardbearer": "standardbearer-v2-portrait-trial",
	"ranger": "ranger-v1", "musician": "musician-v2", "amy": "amy-v2", "rain": "rain-v2",
	"zhuli": "zhuli-v1", "serin": "serin-v2-portrait-trial", "spearman": "spearman-v1",
	"warlock": "warlock-v2", "apothecary": "apothecary-v1", "warder": "warder-v2",
	"silencer": "silencer-v4", "escort": "escort-v1"
}
static var _textures: Dictionary = {}

static func texture(key: String) -> Texture2D:
	var path := DIR + key + ".png"
	if not _textures.has(path): _textures[path] = load(path)
	return _textures[path]

static func equipment_path(id: StringName) -> String:
	var base := DIR + "item_" + String(id)
	return base + ".svg" if ResourceLoader.exists(base + ".svg") else base + ".png"

static func equipment_icon(id: StringName) -> Texture2D:
	var path := equipment_path(id)
	if not ResourceLoader.exists(path): return null
	if not _textures.has(path): _textures[path] = load(path)
	return _textures[path]

static func character(id: StringName, portrait: bool = false) -> Texture2D:
	var key := String(id)
	if not ART.has(key): return null
	if portrait: return Journal.portrait(id)
	var path: String = "res://art/concepts/naiwa/naiwa-" + ART[key] + ".png"
	if not _textures.has(path): _textures[path] = load(path)
	return _textures[path]

static func battle_role(unit: BattleUnit) -> StringName:
	var role := unit.definition_id
	if ART.has(String(role)): return role
	if "射手" in unit.display_name or "弓手" in unit.display_name or "弩卫" in unit.display_name or String(role).ends_with("_archer"): return &"ranger"
	if "祭司" in unit.display_name or "药师" in unit.display_name: return &"apothecary"
	if unit.profession == CharacterDefinition.Profession.TANK: return &"guard"
	var stats := unit.get_stats()
	return &"mage" if stats.magic_attack > stats.physical_attack else &"swordsman"

static func bust(id: StringName) -> Texture2D:
	return Journal.portrait(id)

static func style(key: String, margin: float = 12.0) -> StyleBoxTexture:
	var names := {"panel_light":"leaf", "panel_dark":"cloth", "button_normal":"jade", "button_pressed":"jade_down", "button_hover":"jade_lit", "nameplate":"label", "slot_normal":"leaf", "slot_selected":"leaf", "equipment_slot":"well"}
	return Journal.skin(names.get(key, "leaf"),margin)

static func outline(color: Color = AMBER) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color.TRANSPARENT
	box.border_color = color
	box.set_border_width_all(2)
	box.set_corner_radius_all(6)
	return box

static func theme(base: Theme) -> Theme:
	var result := base.duplicate() as Theme
	result.default_font_size = 17
	result.default_font = Journal.font()
	result.set_font("normal_font","RichTextLabel",Journal.font())
	result.set_font("bold_font","RichTextLabel",Journal.font())
	result.set_font("font","Button",Journal.font())
	result.set_font_size("font_size","Button",18)
	for type: StringName in [&"Label", &"RichTextLabel", &"LineEdit"]:
		result.set_color(&"font_color" if type != &"RichTextLabel" else &"default_color", type, INK)
	result.set_color(&"font_placeholder_color", &"LineEdit", MUTED)
	result.set_stylebox(&"normal", &"LineEdit", Journal.skin("label", 8))
	result.set_stylebox(&"focus", &"LineEdit", outline())
	result.set_stylebox(&"panel", &"PopupPanel", style("panel_light", 20))
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var key := "button_hover" if state == "hover" else "button_pressed" if state in ["pressed", "hover_pressed"] else "button_normal"
		var box := style(key, 6)
		box.content_margin_left = 17
		box.content_margin_right = 17
		if state == "disabled": box.texture = Journal.image("quiet")
		result.set_stylebox(state, &"Button", box)
	for color_name in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_hover_pressed_color"]:
		result.set_color(color_name, &"Button", IVORY)
	result.set_color(&"font_disabled_color", &"Button", Color("f7ebce"))
	result.set_stylebox(&"focus", &"Button", outline())
	return result

static func label(parent: Node, text: String = "", font_size: int = 16, color: Color = INK) -> Label:
	var node := Label.new()
	node.text = text
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_theme_font_size_override("font_size", font_size)
	node.add_theme_color_override("font_color", color)
	if font_size >= 20: Journal.heading(node,font_size,color)
	parent.add_child(node)
	return node

static func full(control: Control, parent: Node) -> void:
	parent.add_child(control)
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE

static func small_badge() -> StyleBoxFlat:
	var badge := StyleBoxFlat.new()
	badge.bg_color = Journal.GREEN
	badge.set_corner_radius_all(3)
	badge.content_margin_left = 6
	badge.content_margin_right = 6
	return badge

static func card_styles(button: Button, normal: String = "slot_normal") -> void:
	for state in ["normal", "disabled", "hover"]:
		button.add_theme_stylebox_override(state, style(normal, 4))
	for state in ["pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(state, style("slot_selected", 4))
	button.add_theme_stylebox_override("focus", outline())


static func extra_style(key: String, margin: float = 18.0) -> StyleBoxTexture:
	return Journal.skin("cloth" if key == "offer_jade" else "folio" if key == "reward_panel" else "leaf",margin)

static func page_theme(base: Theme) -> Theme:
	var result := theme(base if base != null else preload("res://data/ui/battle_theme.tres"))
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
		track.bg_color = Color("c4a47783")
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
	var grade := Quality.tier(definition.quality) if definition != null else -1
	panel.add_theme_stylebox_override("panel", Quality.plate(grade, 5, mini(12, pixels / 5)))
	if definition != null:
		Quality.apply(panel, grade)
		panel.tooltip_text = definition.display_name + " · " + definition.quality + "\n" + definition.describe()
		var artwork := equipment_icon(definition.id)
		if artwork != null:
			var icon := TextureRect.new()
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.texture = artwork
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			panel.add_child(icon)
		else:
			var caption := label(panel, definition.display_name.left(2), 17, IVORY)
			caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return panel

static func drag_centered(source: Control, art: Control) -> void:
	var anchor := Control.new()
	anchor.name = "DragCenter"
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor.add_child(art)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.reset_size()
	art.position = -art.size * 0.5
	source.set_drag_preview(anchor)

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
