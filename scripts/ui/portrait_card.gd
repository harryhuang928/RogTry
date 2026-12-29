extends Button
const Paper := preload("res://scripts/ui/paper_ui.gd")
var portrait: TextureRect
var title: Label
var state_label: Label
var rack: HBoxContainer

func _ready() -> void:
	custom_minimum_size = Vector2(0, 102)
	clip_contents = true
	for state in ["normal","hover","pressed","hover_pressed","disabled"]:
		add_theme_stylebox_override(state, Paper.Journal.gap())
	add_theme_stylebox_override("focus",Paper.outline())
	var body := VBoxContainer.new()
	Paper.full(body, self)
	body.offset_left = 4
	body.offset_right = -4
	body.offset_top = 14
	body.offset_bottom = -8
	body.add_theme_constant_override("separation", 1)
	state_label = Paper.label(self, "", 12, Paper.IVORY)
	portrait = TextureRect.new()
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.size_flags_vertical = Control.SIZE_EXPAND_FILL
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(portrait)
	var plate := PanelContainer.new()
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_theme_stylebox_override("panel", Paper.style("nameplate", 2))
	body.add_child(plate)
	title = Paper.label(plate, "", 16)
	rack = HBoxContainer.new()
	rack.alignment = BoxContainer.ALIGNMENT_CENTER
	rack.add_theme_constant_override("separation",2)
	rack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(rack)
	rack.hide()
	move_child(state_label, -1)
	state_label.position = Vector2(0, 2)
	state_label.custom_minimum_size = Vector2(24,25)
	state_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	state_label.add_theme_stylebox_override("normal", Paper.Journal.skin("tab",1))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.clip_text = true

func present(definition: CharacterDefinition, display: String, grade: String, slot: int) -> void:
	portrait.texture = Paper.character(definition.definition_id, true)
	title.text = display
	Paper.Quality.apply(self, Paper.Quality.tier(grade), Paper.Quality.Kind.ROLL)
	state_label.text = "✓" if slot > 0 else ""
	state_label.visible = slot > 0
	state_label.add_theme_color_override("font_color", Color("ffda83") if slot > 0 else Color("c5cec2"))
	text = ""
	set_meta("search_name", display)

func show_equipment(index: int, gear, snapshot: Dictionary, definitions: Dictionary) -> void:
	custom_minimum_size.y = 144
	rack.show()
	for child in rack.get_children():
		rack.remove_child(child)
		child.queue_free()
	for i in 3:
		if gear != null:
			gear.tile(rack, gear.at(index,i), index, i, 22)
			continue
		var tile := TextureRect.new()
		tile.custom_minimum_size = Vector2(24,24)
		tile.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.texture = Paper.Journal.image("hole")
		for item in snapshot.values():
			if item.owner == index and item.slot == i and definitions.has(item.definition):
				tile.texture = Paper.equipment_icon(item.definition)
				Paper.Quality.apply(tile, Paper.Quality.tier(definitions[item.definition].quality))
				break
		rack.add_child(tile)
