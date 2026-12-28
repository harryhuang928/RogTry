extends Button
const Paper := preload("res://scripts/ui/paper_ui.gd")
var portrait: TextureRect
var title: Label
var state_label: Label

func _ready() -> void:
	custom_minimum_size = Vector2(0, 148)
	clip_contents = true
	Paper.card_styles(self, "equipment_slot")
	var body := VBoxContainer.new()
	Paper.full(body, self)
	body.offset_left = 6
	body.offset_right = -6
	body.offset_top = 5
	body.offset_bottom = -5
	body.add_theme_constant_override("separation", 1)
	state_label = Paper.label(body, "", 12, Paper.IVORY)
	portrait = TextureRect.new()
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.size_flags_vertical = Control.SIZE_EXPAND_FILL
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(portrait)
	var plate := PanelContainer.new()
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_theme_stylebox_override("panel", Paper.style("nameplate", 3))
	body.add_child(plate)
	title = Paper.label(plate, "", 15)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.clip_text = true

func present(definition: CharacterDefinition, display: String, grade: String, slot: int) -> void:
	portrait.texture = Paper.character(definition.definition_id, true)
	title.text = display
	state_label.text = ("✓ 已上阵 · %d" % slot if slot > 0 else "候补") + "   " + grade
	state_label.add_theme_color_override("font_color", Paper.IVORY if slot > 0 else Color("c5cec2"))
	text = ""
	set_meta("search_name", display)
