extends Button
## Artwork and equipment belong to this cell; combat and inventory mutation stay in controllers.
signal equipment_inspected(title: String, description: String)
const Paper := preload("res://scripts/ui/paper_ui.gd")
const GUIDE := preload("res://scripts/ui/field_guide.gd")
var _badge: Label
var _slot_label: Label
var _position_id: Label
var _position_style := Paper.small_badge()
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
var _order := 0
var _paper_mode := false
var _enemy := false
var _slot := 0
var _stage: Control
var _portrait: Texture2D
var _footer: VBoxContainer

func _ready() -> void:
	$Margin.hide()
	resized.connect(fit_card)
	custom_minimum_size = Vector2(112, 126)
	clip_contents = true
	for state in ["normal","disabled","pressed","hover_pressed","hover"]:
		add_theme_stylebox_override(state, Paper.Journal.gap())
	add_theme_stylebox_override("focus",Paper.outline())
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
	_slot_label.position = Vector2(8, 10)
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
	# Keep the 我2 / 敌4 notation separate from the corners
	# used by entry morale, initiative order and the field command.
	var name_row := HBoxContainer.new()
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.add_theme_constant_override("separation", 2)
	_plate.add_child(name_row)
	_position_id = Paper.label(name_row, "", 14, Paper.IVORY)
	_position_style.content_margin_left = 3
	_position_style.content_margin_right = 3
	_position_id.add_theme_stylebox_override("normal", _position_style)
	_position_id.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_position_id.hide()
	_name_label = Paper.label(name_row, "", 14)
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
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
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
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

var _opening: Label
var _show_energy := false

func present(slot: int, order: int, fighter: BattleUnit, editable: bool, selected: bool, highlighted: bool) -> void:
	if _opening == null:
		_opening = Paper.label(self,"",13,Paper.IVORY)
		_opening.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_opening.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_opening.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_opening.add_theme_constant_override("outline_size",5)
		_opening.add_theme_color_override("font_outline_color",Color("143631"))
		_opening.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		_opening.offset_right = 60
		_opening.offset_top = 3
		_opening.offset_bottom = 23
	_opening.hide()
	_show_energy = fighter != null and (fighter.team_id == &"ally" or fighter.current_morale >= fighter.ultimate_threshold)
	if _show_energy:
		_opening.text = "%d/%d" % [fighter.current_morale,fighter.ultimate_threshold]
		_opening.add_theme_color_override("font_color",Color("ffe386") if fighter.current_morale >= fighter.ultimate_threshold else Paper.IVORY)
	_slot = slot
	_open = order > 0
	queue_redraw()
	_order = order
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
	self_modulate = Color.WHITE
	modulate = Color("ffe7bc") if highlighted else Color.WHITE
	if fighter == null:
		if has_meta(GUIDE.KEY): remove_meta(GUIDE.KEY)
		tooltip_text = "当前阵型不可用位置" if not _open else "拖入角色上阵；或在角色资料中选择格位"
		return
	var role := Paper.battle_role(fighter)
	_portrait = Paper.character(role, true)
	_art.texture = Paper.bust(role)
	# Approved profession drawings face left; allied stage faces its opponent on the right.
	_art.flip_h = fighter.team_id == &"ally"
	_position_id.text = ("我" if fighter.team_id == &"ally" else "敌") + str(slot)
	_position_style.bg_color = Paper.JADE if fighter.team_id == &"ally" else Paper.Journal.RUST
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

func set_preparing(value: bool, editing: bool = false) -> void:
	_paper_mode = value
	_position_id.visible = value and _fighter_present
	if _opening != null: _opening.visible = value and _show_energy and not editing
	queue_redraw()
	custom_minimum_size = Vector2(112, 126) if not value else Vector2(100, 110)
	_slot_label.visible = not value or (_open and editing)
	if value and not _fighter_present and not editing:
		_empty.text = ""
		tooltip_text = "空位" if _open else "封闭位置"
	if value and _fighter_present:
		tooltip_text = ""
		_art.texture = _portrait
	if value:
		_empty.visible = not _fighter_present and editing and _open
		_empty.text = "我%d\n拖入角色" % _slot
		_empty.add_theme_font_size_override("font_size",16)
		_empty.add_theme_color_override("font_color",Paper.JADE)
	if value and editing and _open:
		_slot_label.text = "序%d" % _order
		_slot_label.position = Vector2(1,2)
		_slot_label.custom_minimum_size = Vector2(36,28)
		_slot_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_slot_label.add_theme_font_size_override("font_size",15)
		_slot_label.add_theme_stylebox_override("normal", Paper.Journal.skin("tab",1))
		_slot_label.reset_size()
		_slot_label.add_theme_color_override("font_color",Paper.IVORY)
	else:
		_slot_label.remove_theme_stylebox_override("normal")
		_slot_label.add_theme_font_size_override("font_size", 11)
		_slot_label.position = Vector2(8, 5)
		_slot_label.add_theme_color_override("font_color", Paper.MUTED)
	_stage.offset_top = 16 if value else 14
	_stage.offset_left = 4 if value else 10
	_stage.offset_right = -_stage.offset_left
	_footer.offset_left = 4 if value else 10
	_footer.offset_right = -_footer.offset_left
	_name_label.add_theme_font_size_override("font_size", 13 if value else 14)
	for item in _items:
		item.custom_minimum_size = Vector2(23, 23) if value else Vector2(27, 27)
		item.add_theme_constant_override("icon_max_width", 20 if value else 23)
	_health.visible = _fighter_present and not value
	_hp_label.visible = false # Exact health remains available in the cell tooltip.
	_morale.visible = _fighter_present and not value
	_footer.offset_top = -54 if value else -64
	_footer.offset_bottom = -7
	_stage.offset_bottom = -49 if value else -34
	fit_card()

func mark_order(text: String) -> void:
	if _badge == null and text.is_empty(): return
	if _badge == null:
		_badge = Paper.label(self,"",13,Paper.IVORY)
		_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		_badge.offset_left = -39
		_badge.offset_right = -1
		_badge.offset_top = 1
		_badge.offset_bottom = 25
	_badge.visible = not text.is_empty()
	_badge.text = text
	if _badge.visible:
		_badge.add_theme_stylebox_override("normal",Paper.Journal.skin("ember" if _enemy else "jade",1))


func mark_enemy(tags: String) -> void:
	if tags.is_empty():
		mark_order("")
		return
	var condensed := tags.replace("将领","将").replace("首领","首").replace("护卫","护").replace("复生 ×","复×").replace(" · "," ")
	mark_order(condensed if " · " in tags else tags)
	var pixels := _badge.get_theme_font("font").get_string_size(_badge.text,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x
	_badge.offset_left = -maxf(39,pixels+9)
	# Tall units can also display full opening morale. Keep that number on
	# the inspection card when multiple status ribbons share the top edge.
	if _opening != null and pixels > 32: _opening.hide()


func show_opponent() -> void:
	_enemy = true
	_rack.hide()
	fit_card()

func fit_card() -> void:
	if not _paper_mode: return
	var s := clampf(minf(size.x / 126.0, size.y / 148.0),1.0,1.5)
	# Share the nameplate with the slot number, including the real paper margins.
	var font := _name_label.get_theme_font("font")
	var space := size.x - 8 - _plate.get_theme_stylebox("panel").get_minimum_size().x - 2
	var number_size := roundi(14*s)
	var pixels := roundi(15*s)
	var number_font := _position_id.get_theme_font("font")
	while true:
		var number_width := number_font.get_string_size(_position_id.text,HORIZONTAL_ALIGNMENT_LEFT,-1,number_size).x + 6
		if font.get_string_size(_name_label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x + number_width + 2 <= space: break
		if pixels > 12: pixels -= 1
		elif number_size > 11: number_size -= 1
		elif pixels > 11: pixels -= 1
		else: break
	_position_id.add_theme_font_size_override("font_size",number_size)
	_name_label.add_theme_font_size_override("font_size",pixels)
	_stage.offset_top = 15*s
	_stage.offset_bottom = -52*s
	_footer.offset_top = -55*s
	if _enemy:
		_stage.offset_bottom = -34*s
		_footer.offset_top = -33*s
	_footer.offset_bottom = -6*s
	for tile in _items:
		tile.custom_minimum_size = Vector2.ONE*roundi(23*s)
		tile.add_theme_constant_override("icon_max_width",roundi(20*s))

func set_equipment(records: Array, definitions: Dictionary) -> void:
	for i in 3:
		var item := _items[i]
		var record: Dictionary = records[i] if i < records.size() else {}
		_details[i] = {}
		item.icon = null
		item.text = ""
		item.tooltip_text = "空装备槽 · %d/3" % (i + 1)
		item.disabled = record.is_empty()
		var definition: EquipmentDefinition = definitions.get(String(record.get("definition", "")))
		Paper.Quality.apply(item, Paper.Quality.tier(definition.quality) if definition != null else -1)
		for state in ["normal","hover","pressed","hover_pressed","disabled"]:
			item.add_theme_stylebox_override(state,Paper.Journal.skin("hole" if definition == null else "well",1))
		if definition == null: continue
		item.icon = Paper.equipment_icon(definition.id)
		if item.icon == null:
			item.text = definition.display_name.substr(0, 2)
		var description := definition.quality + "\n" + definition.describe(record)
		item.tooltip_text = definition.display_name + "\n" + description
		_details[i] = {"title": definition.display_name, "description": description}

func _inspect_item(index: int) -> void:
	if not _items[index].has_meta("gear_uid") and not _details[index].is_empty():
		equipment_inspected.emit(_details[index].title, _details[index].description)

func _draw() -> void:
	if not _paper_mode or _fighter_present: return
	if not _open or disabled:
		var d := minf(size.x,size.y)*0.75
		draw_texture_rect(Paper.Journal.image("stamp"+str((_slot/2)%4)),Rect2((size-Vector2.ONE*d)/2,Vector2.ONE*d),false,Color(1,1,1,0.43))
		return
	var rect := Rect2(Vector2(6,6), size-Vector2(12,12))
	var box := StyleBoxFlat.new()
	box.bg_color = Color("86a07039")
	box.set_corner_radius_all(9)
	box.corner_radius_top_left = int(rect.size.x*0.48)
	box.corner_radius_top_right = box.corner_radius_top_left
	draw_style_box(box,rect)
	var r := rect.size.x/2
	for i in 19:
		draw_arc(rect.position+Vector2(r,r),r,PI+i*PI/19,PI+(i+0.6)*PI/19,6,Paper.JADE,1.6,true)
	for x in [rect.position.x,rect.end.x]:
		draw_dashed_line(Vector2(x,rect.position.y+r),Vector2(x,rect.end.y-3),Paper.JADE,1.6,5)
	draw_dashed_line(Vector2(rect.position.x,rect.end.y),rect.end,Paper.JADE,1.6,5)
