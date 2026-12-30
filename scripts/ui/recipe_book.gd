extends HBoxContainer
## Reads inventory only. The owning page validates one frozen run / visit /
## shop / inventory revision before spending the exact two instance IDs.
signal requested(ids: Array)
const Paper := preload("res://scripts/ui/paper_ui.gd")
const Guide := preload("res://scripts/ui/field_guide.gd")
const Recipes := preload("res://scripts/ui/recipe_guide.gd")
const Patterns := preload("res://scripts/skills/workshop_patterns.gd")
const RUST := Paper.Journal.RUST
var team_flow: RunFlowState
var bag: EquipmentInventory
var source_uid := -1
var part := ""
var chosen := ""
var pinned := false
var _left := VBoxContainer.new()
var _right := VBoxContainer.new()
var _items := {}
var _ready_count := 0
var _tile := 57
var _cells := {}
var _axes := {}
var _header: Label
var _note := ""
var read_only := false

func setup(inventory: EquipmentInventory, uid := -1, compact := false, note := "", prior := "", source_id := "") -> void:
	name = "RecipeBook"
	bag = inventory
	_note = note
	size_flags_vertical = SIZE_EXPAND_FILL
	add_theme_constant_override("separation",18)
	var wanted: String = bag.instances[uid].definition if bag.instances.has(uid) else source_id
	if wanted in Patterns.PARTS:
		source_uid = uid
		part = wanted
	elif wanted in Patterns.GEAR:
		prior = wanted
	_tile = 49 if compact else clampi(roundi(get_viewport_rect().size.y * 0.075),49,74)
	_items = Recipes.stock(bag)
	for id: String in Patterns.GEAR:
		var pair := Recipes.components(id)
		if Recipes.pair(bag,pair[0],pair[1]).size() == 2: _ready_count += 1
	_left.custom_minimum_size.x = maxf(378,_tile*(Patterns.PARTS.size()+1)+Patterns.PARTS.size()*6)
	_left.add_theme_constant_override("separation",9)
	_right.add_theme_constant_override("separation",9)
	var index := _panel("ticket",13)
	index.add_child(_left)
	var info := _panel("ticket",18)
	info.size_flags_horizontal = SIZE_EXPAND_FILL
	info.add_child(_right)
	_draw_book(prior)
	if wanted in Patterns.GEAR: _choose(wanted)

func _panel(style: String, pad: int) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_vertical = SIZE_SHRINK_CENTER
	panel.add_theme_stylebox_override("panel",Paper.Journal.skin(style,pad))
	add_child(panel)
	return panel

func _line(parent: Node, text: String, pixels := 16, color := Paper.INK) -> Label:
	var label := Paper.label(parent,text,pixels,color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label

func _row(parent: Control, gap := 8) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",gap)
	parent.add_child(row)
	return row

func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func _button(parent: Control, text: String, callback: Callable, variant := "jade") -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 37
	parent.add_child(button)
	Paper.Journal.action(button,variant,16)
	button.pressed.connect(callback)
	return button

func _draw_book(prior := "") -> void:
	_clear(_left)
	_cells.clear()
	_axes.clear()
	chosen = ""
	pinned = false
	var top := _row(_left)
	_header = _line(top,"合成图谱" if part.is_empty() else bag.catalog[part].display_name,20,Paper.JADE)
	_header.size_flags_horizontal = SIZE_EXPAND_FILL
	if part.is_empty():
		_line(top,"%d / %d 种可合成" % [_ready_count,Patterns.GEAR.size()],15,Paper.JADE)
	else:
		_button(top,"全部图谱",_filter.bind(""),"ticket").name = "AllRecipes"
	if part.is_empty():
		_matrix()
	else:
		_filtered()
	var best := ""
	var best_count := -1
	for key: String in _cells:
		var pair := Recipes.components(key)
		var loc := Recipes.locations(bag,_items,pair[0],pair[1])
		var count: int = (2-loc.missing)*3 - loc.held
		if count > best_count:
			best = key
			best_count = count
	_show(prior if prior in _cells else best)

func _matrix() -> void:
	var grid := GridContainer.new()
	grid.name = "RecipeMatrix"
	grid.columns = Patterns.PARTS.size()+1
	for key in ["h_separation","v_separation"]: grid.add_theme_constant_override(key,6)
	grid.size_flags_horizontal = SIZE_SHRINK_CENTER
	_left.add_child(grid)
	var corner := _line(grid,"散件\n相配",14,Paper.MUTED)
	corner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	corner.custom_minimum_size = Vector2(_tile,_tile)
	for part_id: String in Patterns.PARTS: _axis(grid,part_id,"Col_")
	for a: String in Patterns.PARTS:
		_axis(grid,a,"Row_")
		for b: String in Patterns.PARTS:
			var id := EquipmentInventory.recipe(a,b)
			var button := _icon_button(grid,bag.catalog[id],_tile)
			var loc := Recipes.locations(bag,_items,a,b)
			button.name = ("Mirror_" if id in _cells else "Pick_")+id
			button.accessibility_name += "  " + loc.short
			if loc.missing: button.self_modulate = Color("c4bbaa")
			elif loc.held: _tag(button,"穿",RUST)
			else: _tag(button,"合",Paper.JADE)
			_track(button,id)
	_line(_left,"点散件查搭配   「合」可制作   「穿」材料已穿",14,Paper.MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _icon_button(parent: Control, def: EquipmentDefinition, px: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(px,px)
	b.set_meta("recipe_icon",true)
	b.icon = Paper.equipment_icon(def.id)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	b.accessibility_name = def.display_name + "   " + def.describe()
	var grade := Paper.Quality.tier(def.quality)
	for state in ["normal","hover","pressed","hover_pressed"]:
		var bg := Paper.Quality.plate(grade,5,8)
		if state != "normal": bg.bg_color = bg.bg_color.lightened(0.16)
		b.add_theme_stylebox_override(state,bg)
	parent.add_child(b)
	Paper.Quality.apply(b,grade)
	return b

func _tag(button: Button, text: String, color: Color, top := false) -> void:
	var label := _line(button,text,13,Color.WHITE)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(5)
	label.add_theme_stylebox_override("normal",style)
	if top:
		label.set_anchors_and_offsets_preset(PRESET_TOP_LEFT)
		label.offset_right = 30
		label.offset_bottom = 18
	else:
		label.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT)
		label.offset_left = -23
		label.offset_top = -20

func _axis(parent: Control, id: String, prefix: String) -> void:
	var def: EquipmentDefinition = bag.catalog[id]
	var b := _icon_button(parent,def,_tile)
	b.name = prefix + id
	b.pressed.connect(func():
		if not b.get_meta("gear_held",false): _filter(id))
	if not _axes.has(id): _axes[id] = []
	_axes[id].append(b)
	var pile: Dictionary = _items[id]
	_tag(b,str(pile.loose),Paper.JADE if pile.loose else Paper.MUTED)
	if not pile.held.is_empty(): _tag(b,"穿%d" % pile.held.size(),RUST,true)
	b.accessibility_name += "  " + Recipes.stock_text(pile)
	Guide.bind_to(b, Recipes.equipment_data.bind(def,{},bag))
	Recipes.bind_hold(b,true,_filter.bind(id))

func _filter(id: String) -> void:
	part = id
	_draw_book()

func _filtered() -> void:
	var def: EquipmentDefinition = bag.catalog[part]
	var source := _row(_left)
	_badge(source,def,44)
	var power := "   ·   气势 +%d" % Recipes.morale(def) if Recipes.morale(def) else ""
	var summary := _line(source,"%s%s\n%s" % [_stats(def),power,Recipes.stock_text(_items[part])],15,Paper.MUTED)
	summary.size_flags_horizontal = SIZE_EXPAND_FILL
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for partner: String in Patterns.PARTS:
		var id := EquipmentInventory.recipe(part,partner)
		var pair := Recipes.pair(bag,part,partner,source_uid)
		var row := _row(_left,7)
		_badge(row,bag.catalog[partner],37)
		_line(row,"→",19,Paper.MUTED)
		var result := _icon_button(row,bag.catalog[id],48)
		result.name = "Pick_" + id
		_track(result,id)
		var words := VBoxContainer.new()
		row.add_child(words)
		words.size_flags_horizontal = SIZE_EXPAND_FILL
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		_line(words,bag.catalog[id].display_name,16,Paper.JADE)
		var names := Recipes.holders(_items[partner])
		if names:
			var where := "%s已穿%s" % [names,bag.catalog[partner].display_name]
			_line(words,where,13,RUST).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if pair.size() == 2 and not read_only:
			var quick := _button(row,"合成",requested.emit.bind(pair))
			quick.name = "Craft_" + id
		else:
			var loc := Recipes.locations(bag,_items,part,partner)
			_line(row,loc.short,14,Paper.MUTED if loc.missing else RUST).name = "Availability_" + id
	_line(_left,"图谱只消耗闲置散件，已穿装备可拖回装备栏。",14,Paper.MUTED)

func _track(button: Button, id: String) -> void:
	if not _cells.has(id): _cells[id] = []
	_cells[id].append(button)
	var ring := Panel.new()
	Paper.full(ring,button)
	var border := Paper.outline(Color("fff2ab"))
	border.set_corner_radius_all(8)
	border.set_border_width_all(3)
	ring.add_theme_stylebox_override("panel",border)
	button.set_meta("ring",ring)
	button.mouse_entered.connect(_hover.bind(id))
	button.focus_entered.connect(_hover.bind(id))
	Recipes.bind_hold(button,false,_choose.bind(id))
	button.pressed.connect(func():
		if not button.get_meta("gear_held",false): _choose(id))
	button.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			pinned = not (pinned and chosen == id)
			_show(id)
			button.accept_event())

func _hover(id: String) -> void:
	if not pinned and chosen != id: _show(id)

func _choose(id: String) -> void:
	if chosen == id and pinned: return
	pinned = true
	_show(id)

func _badge(parent: Control, def: EquipmentDefinition, pixels: int) -> void:
	var badge := Paper.equipment_badge(def,pixels)
	parent.add_child(badge)
	Guide.bind_to(badge,Recipes.equipment_data.bind(def,{},bag))
	var key := String(def.id)
	Recipes.bind_hold(badge,true,_filter.bind(key) if key in Patterns.PARTS else _choose.bind(key))

func _stats(def: EquipmentDefinition) -> String:
	return def.describe().get_slice("\n",0)

func _show(id: String) -> void:
	chosen = id
	for key: String in _cells:
		for cell: Button in _cells[key]: cell.get_meta("ring").visible = key == chosen
	_clear(_right)
	var parts := Recipes.components(id)
	for key: String in _axes:
		for header: Button in _axes[key]:
			header.self_modulate = Color.WHITE if key in parts else Color("dbd2bd")
	var result: EquipmentDefinition = bag.catalog[id]
	var pair := Recipes.pair(bag,parts[0],parts[1],source_uid)
	var head := _row(_right,12)
	_badge(head,result,70)
	var title := VBoxContainer.new()
	head.add_child(title)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	_line(title,result.display_name,25,Paper.JADE).name = "RecipeName"
	_line(title,result.quality+"成装   ·   "+("已固定" if pinned else "右键或长按固定"),15,Paper.MUTED)
	var attrs := _line(_right,_stats(result),17,Paper.INK)
	attrs.size_flags_horizontal = SIZE_EXPAND_FILL
	attrs.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var energy := Recipes.morale(result)
	if energy > 0: _line(_right,"入场气势 +%d    装备合计上限 +50" % energy,16,RUST)
	var effect := _line(_right,result.description,16,Paper.JADE)
	effect.name = "RecipeEffect"
	effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	effect.custom_minimum_size.y = 46
	_right.add_child(HSeparator.new())
	var supply := _row(_right)
	_line(supply,"合成材料",18,Paper.JADE).size_flags_horizontal = SIZE_EXPAND_FILL
	var loc := Recipes.locations(bag,_items,parts[0],parts[1])
	var summary := "闲置材料齐备" if pair.size() == 2 else "材料齐备  ·  %d 件已穿" % loc.held
	if loc.missing: summary = "还缺 %d 件" % loc.missing
	_line(supply,summary,15,Paper.JADE if pair.size()==2 else RUST).name = "MaterialStatus"
	for i in parts.size():
		var def: EquipmentDefinition = bag.catalog[parts[i]]
		var row := _row(_right)
		_badge(row,def,43)
		var stack := VBoxContainer.new()
		stack.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(stack)
		var pile: Dictionary = _items[parts[i]]
		var label := def.display_name
		var listed: int = loc.held if parts[0] == parts[1] else int(loc.slots[i].ends_with("已穿"))
		if pile.held.size() > listed and (not i or parts[0] != parts[1]):
			label += "   ·   " + Recipes.stock_text(pile)
		var title_line := _line(stack,label,15)
		title_line.name = "MaterialName%d" % i
		title_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var text := _stats(def)
		if Recipes.morale(def) > 0: text += "  ·  气势 +%d" % Recipes.morale(def)
		var attributes := _line(stack,text,14,Paper.MUTED)
		attributes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_line(row,loc.slots[i],15,Paper.JADE if loc.slots[i]=="备战栏" else RUST).name = "Source%d" % i
	var help: String = loc.hint if loc.hint else "仅消耗备战栏散件，成装不可拆分。"
	if not loc.hint and not _note:
		var support := preload("res://scripts/ui/team_link_advice.gd").recipe(team_flow,id)
		if support: help = "不可拆分  ·  " + support
	if _note: help = _note + ("  " + loc.hint if loc.hint else "")
	var status := _line(_right,help,15,RUST if loc.hint else Paper.MUTED)
	status.name = "RecipeAdvice"
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if read_only:
		_line(_right,"配方预览    ·    不消耗背包中的装备",15,Paper.JADE)
		return
	var caption := "合成   ·   "+result.display_name
	if loc.missing: caption = "材料不足"
	elif loc.held: caption = "图谱合成需先卸下已穿材料"
	var confirm := _button(_right,caption,requested.emit.bind(pair),"ember")
	confirm.name = "WorkshopConfirm"
	confirm.disabled = pair.size()!=2
	confirm.custom_minimum_size.y = 43
