class_name EquipmentView
extends PanelContainer
const PAPER := preload("res://scripts/ui/paper_ui.gd")
## Legacy editor kept for reference. Live scenes use GearControls directly.

signal changed
signal closed
var flow: RunFlowState
var selected_owner: int = -1
var _characters: OptionButton
var _stats: Label
var _slots: HBoxContainer
var _items: GridContainer
var _team: HBoxContainer
var gear := preload("res://scripts/ui/gear_controls.gd").new()
var _notice: Label
var _catalog_toggle: CheckButton
var _portrait: TextureRect
var _preview: PanelContainer
var _item_icon: TextureRect
var _item_title: Label
var _description: RichTextLabel

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = PAPER.page_theme(theme)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_theme_stylebox_override("panel", PAPER.extra_style("reward_panel", 28))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	var title := _label("装备整备", 26)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var back := _button("返回", header, func() -> void: hide(); closed.emit())
	back.size_flags_horizontal = Control.SIZE_SHRINK_END
	var selectors := HBoxContainer.new()
	header.add_child(selectors)
	header.move_child(back,-1)
	_characters = OptionButton.new()
	_characters.custom_minimum_size.x = 220
	_characters.custom_minimum_size.y = 38
	selectors.add_child(_characters)
	_characters.item_selected.connect(func(index: int) -> void: selected_owner = _characters.get_item_id(index); sync())
	_catalog_toggle = CheckButton.new()
	_catalog_toggle.text = "查看全部装备图鉴"
	selectors.add_child(_catalog_toggle)
	_catalog_toggle.toggled.connect(func(_value: bool) -> void: sync())
	var overview := PanelContainer.new()
	overview.add_theme_stylebox_override("panel", PAPER.extra_style("offer_light", 14))
	body.add_child(overview)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	overview.add_child(row)
	_portrait = PAPER.portrait(row, &"guard", 114)
	_portrait.custom_minimum_size.x = 152
	_portrait.size_flags_horizontal = SIZE_SHRINK_CENTER
	var build := VBoxContainer.new()
	build.add_theme_constant_override("separation", 10)
	build.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(build)
	_stats = _label("", 16)
	build.add_child(_stats)
	_slots = HBoxContainer.new()
	_slots.add_theme_constant_override("separation", 12)
	build.add_child(_slots)
	_notice = _label("备战栏   ·   拖到队伍装备格，或点击装备再选目标格。右键或长按查配方，拖回装备栏卸下，替换时旧装备返回备战栏。", 15)
	body.add_child(_notice)
	var inventory := HBoxContainer.new()
	inventory.size_flags_vertical = SIZE_EXPAND_FILL
	inventory.add_theme_constant_override("separation", 18)
	body.add_child(inventory)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	inventory.add_child(scroll)
	_items = GridContainer.new()
	_items.add_theme_constant_override("h_separation",10)
	_items.add_theme_constant_override("v_separation",10)
	_items.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_items.add_theme_constant_override("separation", 12)
	scroll.add_child(_items)
	_preview = PanelContainer.new()
	_preview.custom_minimum_size.x = 284
	_preview.add_theme_stylebox_override("panel", PAPER.style("panel_dark", 20))
	inventory.add_child(_preview)
	var detail := VBoxContainer.new()
	detail.add_theme_constant_override("separation", 12)
	_preview.add_child(detail)
	var item := HBoxContainer.new()
	item.add_theme_constant_override("separation", 12)
	detail.add_child(item)
	_item_icon = TextureRect.new()
	_item_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_item_icon.custom_minimum_size = Vector2(56,56)
	_item_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	item.add_child(_item_icon)
	_item_title = PAPER.label(item,"",18,Color("ffda91"))
	_item_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_item_title.size_flags_horizontal = SIZE_EXPAND_FILL
	_description = RichTextLabel.new()
	_description.size_flags_vertical = SIZE_EXPAND_FILL
	_description.add_theme_color_override("default_color",PAPER.IVORY)
	_description.add_theme_font_size_override("normal_font_size",16)
	_description.add_theme_constant_override("line_separation",4)
	detail.add_child(_description)
	scroll.resized.connect(_fit_grid)
	var tray := PanelContainer.new()
	tray.add_theme_stylebox_override("panel", PAPER.style("panel_dark",14))
	body.add_child(tray)
	var team_scroll := ScrollContainer.new()
	team_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	team_scroll.custom_minimum_size.y = 146
	team_scroll.follow_focus = true
	tray.add_child(team_scroll)
	_team = HBoxContainer.new()
	_team.add_theme_constant_override("separation", 14)
	team_scroll.add_child(_team)
	add_child(gear)
	gear.inspected.connect(func(index): selected_owner = index; sync())
	gear.moved.connect(func():
		if gear.last_owner >= 0: selected_owner = gear.last_owner
		changed.emit()
		sync())
	gear.hint.connect(func(msg): _notice.text = msg)

func present(value: RunFlowState) -> void:
	flow = value
	gear.selected = -1
	_catalog_toggle.set_pressed_no_signal(false)
	if not flow.shop.owned.has(selected_owner): selected_owner = int(flow.shop.owned.keys()[0]) if not flow.shop.owned.is_empty() else -1
	show()
	sync()
	PAPER.Motion.enter(_items.get_parent(), Vector2(-16,0))
	PAPER.Motion.enter(_preview, Vector2(18,0))
	PAPER.Motion.enter(_team.get_parent().get_parent(), Vector2(0,18), 0.06)

func _fit_grid() -> void:
	var width := _items.get_parent_control().size.x - 14.0
	if width < 100.0: return
	_items.columns = clampi(int(width / 355), 1, 4) if _catalog_toggle.button_pressed else clampi(int((width + 10) / 76), 1, 12)

func _inspect_item(uid: int) -> void:
	var inv := flow.shop.equipment
	var item: Dictionary = inv.instances.get(uid, {})
	if item.is_empty():
		PAPER.Quality.apply(_preview, -1, PAPER.Quality.Kind.ROW)
		_preview.tooltip_text = ""
		_item_title.text = "装备详情"
		_item_icon.hide()
		_description.text = "将指针移到装备上，查看属性与效果。"
		return
	var def: EquipmentDefinition = inv.catalog[item.definition]
	var title := def.display_name
	if _item_title.text != title: PAPER.Motion.enter(_item_icon, Vector2(0, 6))
	_item_title.text = title
	_preview.tooltip_text = title + " · " + def.quality
	PAPER.Quality.apply(_preview, PAPER.Quality.tier(def.quality), PAPER.Quality.Kind.ROW)
	_item_icon.show()
	_item_icon.texture = PAPER.equipment_icon(def.id)
	preload("res://scripts/ui/recipe_guide.gd").bind_icon(_item_icon,flow,String(def.id))
	_description.text = def.describe(item).replace(" · ", "\n")
	_description.scroll_to_line(0)

func sync() -> void:
	if flow == null or flow.shop == null: return
	var inv := flow.shop.equipment
	_characters.clear()
	for owner: int in flow.shop.owned:
		_characters.add_item(RunFlowState.STARTER_ROSTER.characters[owner].display_name, owner)
		if owner == selected_owner: _characters.select(_characters.item_count - 1)
	if selected_owner != -1:
		PAPER.Quality.apply(_portrait, int(flow.shop.owned[selected_owner].grade), PAPER.Quality.Kind.PORTRAIT)
		var bust := PAPER.bust(RunFlowState.STARTER_ROSTER.characters[selected_owner].definition_id)
		if _portrait.texture != bust: PAPER.Motion.enter(_portrait, Vector2(-12,0))
		_portrait.texture = bust
		var recruit := RecruitmentShop.make_recruit(RunFlowState.STARTER_ROSTER.characters[selected_owner], flow.shop.owned[selected_owner], &"equipment_preview")
		inv.apply_to(recruit, selected_owner)
		var stats := recruit.get_stats()
		_stats.text = "%s · 生命 %d · 双攻 %d / %d · 双防 %d / %d\n暴击 %d%% · 抗暴 %d%% · 命中 %d%% · 闪避 %d%% · 格挡 %d%% · 破击 %d%%（入场被动前）" % [recruit.display_name, stats.max_hp, stats.physical_attack, stats.magic_attack, stats.physical_defense, stats.magic_defense, roundi(stats.critical_rate*100), roundi(stats.anti_critical_rate*100), roundi(stats.hit_rate*100), roundi(stats.evasion_rate*100), roundi(stats.block_rate*100), roundi(stats.break_rate*100)]
	else:
		_stats.text = "先招募角色，再分配装备。"
	_portrait.visible = selected_owner >= 0
	_clear(_slots)
	gear.reset(flow)
	_clear(_team)
	gear.party(_team,40)
	if selected_owner >= 0:
		for i in 3:
			var uid := gear.at(selected_owner,i)
			gear.tile(_slots,uid,selected_owner,i,52)
			var title := "空位" if uid < 0 else String(inv.catalog[inv.instances[uid].definition].display_name)
			_slots.add_child(_label("%d  %s" % [i+1,title],15))
			_slots.get_child(-1).custom_minimum_size.x = 144
	_clear(_items)
	_preview.visible = not _catalog_toggle.button_pressed
	if _catalog_toggle.button_pressed:
		_items.columns = 3
		for id: String in inv.catalog:
			var definition: EquipmentDefinition = inv.catalog[id]
			_add_description("%s · %d 金币%s" % [definition.display_name, definition.price, " · 限制投放" if not definition.shop_allowed else ""], definition.describe(), definition)
	else:
		_items.columns = 12
		gear.bag(_items,66,12)
		var first_uid := -1
		for b in gear.targets:
			var uid: int = b.get_meta("gear_uid")
			if uid < 0: continue
			if first_uid < 0 or b.get_parent() == _slots and inv.instances[first_uid].owner != selected_owner: first_uid = uid
			b.mouse_entered.connect(_inspect_item.bind(uid))
			b.focus_entered.connect(_inspect_item.bind(uid))
		_inspect_item(first_uid)
	_fit_grid()
	_notice.text = "装备图鉴   ·   显示基础属性及获取限制" if _catalog_toggle.button_pressed else "备战栏   ·   拖到队伍装备格，或点击装备再选目标格。右键或长按查配方，拖回装备栏卸下，替换时旧装备返回备战栏。"

func _move(uid: int, owner: int, slot: int, version: int, run_id: String) -> void:
	if flow.move_equipment(uid, owner, slot, version, run_id):
		_notice.text = "已卸下，装备和成长记录保留在背包。" if owner == -1 else "装备已分配。被替换的装备保留在背包；下一场战斗使用当前配置。"
		changed.emit()
	else: _notice.text = "当前不能修改装备，或列表已更新。"
	sync()

func _add_description(title: String, description: String, definition: EquipmentDefinition) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.tooltip_text = "%s · %s · %s" % [definition.id, definition.quality, definition.display_name]
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	_items.add_child(panel)
	var box := VBoxContainer.new()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	panel.add_child(row)
	var badge := PAPER.equipment_badge(definition)
	row.add_child(badge)
	preload("res://scripts/ui/recipe_guide.gd").bind_icon(badge,flow,String(definition.id))
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(box)
	box.add_child(_label(title, 18))
	box.add_child(_label(description, 15))
	return box

func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func _label(text: String, font_size: int) -> Label:
	var result := Label.new()
	result.text = text
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result.add_theme_font_size_override("font_size", font_size)
	return result

func _button(text: String, parent: Node, callback: Callable) -> Button:
	var result := Button.new()
	result.text = text
	result.custom_minimum_size = Vector2(110, 38)
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(result)
	PAPER.Motion.button(result)
	result.pressed.connect(callback)
	return result


