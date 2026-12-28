extends Button
## Artwork and equipment belong to this cell; combat and inventory mutation stay in controllers.
signal equipment_inspected(title: String, description: String)
const Paper := preload("res://scripts/ui/paper_ui.gd")
var _slot_label: Label
var _name_label: Label
var _hp_label: Label
var _health: ProgressBar
var _morale: ProgressBar
var _art: TextureRect
var _empty: Label
var _rack: HBoxContainer
var _items: Array[Button] = []
var _details: Array[Dictionary] = [{}, {}, {}]
var _plate: PanelContainer
var _fighter_present := false
var _open := false
var _stage: Control
var _footer: VBoxContainer

func _ready() -> void:
	$Margin.hide()
	custom_minimum_size = Vector2(112, 126)
	clip_contents = true
	Paper.card_styles(self)
	_stage = Control.new()
	Paper.full(_stage, self)
	_stage.offset_top = 14
	_stage.offset_left = 10
	_stage.offset_right = -10
	_stage.offset_bottom = -22
	_art = TextureRect.new()
	Paper.full(_art, _stage)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_slot_label = Paper.label(self, "", 11, Paper.MUTED)
	_slot_label.position = Vector2(8, 5)
	_empty = Paper.label(self, "", 22, Paper.MUTED)
	_empty.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_footer = VBoxContainer.new()
	add_child(_footer)
	_footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_footer.offset_left = 10
	_footer.offset_right = -10
	_footer.offset_top = -53
	_footer.offset_bottom = -5
	_footer.add_theme_constant_override("separation", 1)
	_plate = PanelContainer.new()
	_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plate.add_theme_stylebox_override("panel", Paper.style("nameplate", 2))
	_footer.add_child(_plate)
	_name_label = Paper.label(_plate, "", 14)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.clip_text = true
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_rack = HBoxContainer.new()
	_rack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rack.alignment = BoxContainer.ALIGNMENT_CENTER
	_rack.add_theme_constant_override("separation", 4)
	_footer.add_child(_rack)
	for i in 3:
		var item := Button.new()
		item.name = "Equipment%d" % i
		item.custom_minimum_size = Vector2(27, 27)
		item.expand_icon = true
		item.add_theme_constant_override("icon_max_width", 23)
		item.add_theme_font_size_override("font_size", 10)
		for state in ["normal", "hover", "pressed", "disabled"]:
			item.add_theme_stylebox_override(state, Paper.style("equipment_slot", 2))
		item.add_theme_stylebox_override("focus", Paper.outline())
		item.pressed.connect(_inspect_item.bind(i))
		_rack.add_child(item)
		_items.append(item)
	_hp_label = Paper.label(_footer, "", 10, Paper.INK)
	_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_health = ProgressBar.new()
	_health.show_percentage = false
	_health.custom_minimum_size.y = 5
	_health.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_footer.add_child(_health)
	_morale = ProgressBar.new()
	_morale.show_percentage = false
	_morale.custom_minimum_size.y = 3
	_morale.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_footer.add_child(_morale)
	var morale_fill := StyleBoxFlat.new()
	morale_fill.bg_color = Color("799eae")
	_morale.add_theme_stylebox_override("fill", morale_fill)

func present(slot: int, order: int, fighter: BattleUnit, editable: bool, selected: bool, highlighted: bool) -> void:
	_open = order > 0
	_fighter_present = fighter != null
	disabled = not editable or not _open
	button_pressed = selected and _open
	_slot_label.text = "%d · 出手 %d" % [slot, order] if _open else "%d · 封闭" % slot
	_art.visible = fighter != null
	_empty.visible = fighter == null
	_plate.visible = fighter != null
	_rack.visible = fighter != null
	_health.visible = fighter != null
	_hp_label.visible = fighter != null
	_morale.visible = fighter != null
	_empty.text = "+" if _open else "—"
	self_modulate = Color.WHITE if _open else Color(1, 1, 1, 0.40)
	modulate = Color("ffe7bc") if highlighted else Color.WHITE
	if fighter == null:
		tooltip_text = "格挡阵不可用位置" if not _open else "拖入角色上阵；或在角色资料中选择格位"
		return
	_art.texture = Paper.bust(fighter.definition_id)
	# Approved profession drawings face left; allied stage faces its opponent on the right.
	_art.flip_h = fighter.team_id == &"ally"
	_name_label.text = fighter.display_name + (" · 阵亡" if not fighter.is_alive() else "")
	_hp_label.text = "%d / %d" % [fighter.current_hp, fighter.get_stats().max_hp]
	_health.max_value = fighter.get_stats().max_hp
	_health.value = fighter.current_hp
	_morale.max_value = maxi(1, fighter.morale_capacity)
	_morale.value = fighter.current_morale
	if fighter.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM:
		_slot_label.text += " · 魂 %d/%d" % [fighter.spirit_souls, fighter.spirit_threshold]
	tooltip_text = "%s\n生命 %d / %d\n气势 %d / %d\n物攻 %d · 魔攻 %d · 速度 %d" % [fighter.display_name, fighter.current_hp, fighter.get_stats().max_hp, fighter.current_morale, fighter.morale_capacity, fighter.get_stats().physical_attack, fighter.get_stats().magic_attack, fighter.get_stats().speed]
	if fighter.is_controlled: tooltip_text += "\n状态：控制（无法出手）"
	if fighter.is_healing_blocked: tooltip_text += "\n状态：无法回血"
	if fighter.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM: tooltip_text += "\n本场已通灵 %d 次" % fighter.spirit_transform_count
	if not fighter.is_alive(): modulate = Color(0.6, 0.6, 0.65)

func set_preparing(value: bool) -> void:
	_health.visible = _fighter_present and not value
	_hp_label.visible = false # Exact health remains available in the cell tooltip.
	_morale.visible = _fighter_present and not value
	_footer.offset_top = -53 if value else -64
	_stage.offset_bottom = -22 if value else -34

func set_equipment(records: Array, definitions: Dictionary) -> void:
	for i in 3:
		var item := _items[i]
		var record: Dictionary = records[i] if i < records.size() else {}
		_details[i] = {}
		item.icon = null
		item.text = ""
		item.tooltip_text = "空装备槽 · %d/3" % (i + 1)
		item.disabled = record.is_empty()
		if record.is_empty(): continue
		var definition: EquipmentDefinition = definitions.get(String(record.get("definition", "")))
		if definition == null: continue
		var key := String(definition.id)
		if key in ["C01", "C02", "C03", "C04", "C06"]:
			item.icon = Paper.texture("item_" + key)
		else:
			# Until its illustration is authored, show the actual item name rather than a false icon.
			item.text = definition.display_name.substr(0, 2)
		var description := definition.quality + "\n" + definition.describe(record)
		item.tooltip_text = definition.display_name + "\n" + description
		_details[i] = {"title": definition.display_name, "description": description}

func _inspect_item(index: int) -> void:
	if not _details[index].is_empty():
		equipment_inspected.emit(_details[index].title, _details[index].description)
