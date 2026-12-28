class_name EquipmentView
extends PanelContainer
const PAPER := preload("res://scripts/ui/paper_ui.gd")
## Shared free loadout editor, available in shops, on the map and before combat.

signal changed
signal closed
var flow: RunFlowState
var selected_owner: int = -1
var _characters: OptionButton
var _stats: Label
var _slots: HBoxContainer
var _items: VBoxContainer
var _notice: Label
var _catalog_toggle: CheckButton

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
	var title := _label("装备 · 每人三格", 26)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var back := _button("返回", header, func() -> void: hide(); closed.emit())
	back.size_flags_horizontal = Control.SIZE_SHRINK_END
	var selectors := HBoxContainer.new()
	body.add_child(selectors)
	_characters = OptionButton.new()
	_characters.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_characters.custom_minimum_size.y = 38
	selectors.add_child(_characters)
	_characters.item_selected.connect(func(index: int) -> void: selected_owner = _characters.get_item_id(index); sync())
	_catalog_toggle = CheckButton.new()
	_catalog_toggle.text = "查看全部装备图鉴"
	selectors.add_child(_catalog_toggle)
	_catalog_toggle.toggled.connect(func(_value: bool) -> void: sync())
	_stats = _label("", 16)
	body.add_child(_stats)
	_slots = HBoxContainer.new()
	_slots.add_theme_constant_override("separation", 12)
	body.add_child(_slots)
	_notice = _label("免费穿戴、替换、转移和卸下；被替换装备返回背包。成长在胜利确认后生效。", 15)
	body.add_child(_notice)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	body.add_child(scroll)
	_items = VBoxContainer.new()
	_items.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_items.add_theme_constant_override("separation", 12)
	scroll.add_child(_items)

func present(value: RunFlowState) -> void:
	flow = value
	if not flow.shop.owned.has(selected_owner): selected_owner = int(flow.shop.owned.keys()[0]) if not flow.shop.owned.is_empty() else -1
	show()
	sync()

func sync() -> void:
	if flow == null or flow.shop == null: return
	var inv := flow.shop.equipment
	_characters.clear()
	for owner: int in flow.shop.owned:
		_characters.add_item(RunFlowState.STARTER_ROSTER.characters[owner].display_name, owner)
		if owner == selected_owner: _characters.select(_characters.item_count - 1)
	if selected_owner != -1:
		var recruit := RecruitmentShop.make_recruit(RunFlowState.STARTER_ROSTER.characters[selected_owner], flow.shop.owned[selected_owner], &"equipment_preview")
		inv.apply_to(recruit, selected_owner)
		var stats := recruit.get_stats()
		_stats.text = "%s · 生命 %d · 双攻 %d / %d · 双防 %d / %d\n暴击 %d%% · 抗暴 %d%% · 命中 %d%% · 闪避 %d%% · 格挡 %d%% · 破击 %d%%（入场被动前）" % [recruit.display_name, stats.max_hp, stats.physical_attack, stats.magic_attack, stats.physical_defense, stats.magic_defense, roundi(stats.critical_rate*100), roundi(stats.anti_critical_rate*100), roundi(stats.hit_rate*100), roundi(stats.evasion_rate*100), roundi(stats.block_rate*100), roundi(stats.break_rate*100)]
	else: _stats.text = "先招募角色，再分配装备。"
	_clear(_slots)
	var version := inv.revision
	var run_id := flow.run_id
	for slot in range(3):
		var box := VBoxContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_slots.add_child(box)
		var uid := -1
		for candidate: int in inv.instances:
			if selected_owner != -1 and inv.instances[candidate].owner == selected_owner and inv.instances[candidate].slot == slot: uid = candidate
		var title := "槽 %d · 空" % (slot + 1)
		if uid >= 0: title = "槽 %d · %s" % [slot + 1, inv.catalog[inv.instances[uid].definition].display_name]
		box.add_child(PAPER.equipment_badge(inv.catalog[inv.instances[uid].definition] if uid >= 0 else null, 56))
		box.add_child(_label(title, 18))
		var remove := _button("卸下", box, _move.bind(uid, -1, -1, version, run_id))
		remove.disabled = uid < 0
	_clear(_items)
	if _catalog_toggle.button_pressed:
		for id: String in inv.catalog:
			var definition: EquipmentDefinition = inv.catalog[id]
			_add_description("%s · %s · %s · %d 金币%s" % [id, definition.quality, definition.display_name, definition.price, " · 限制投放" if not definition.shop_allowed else ""], definition.describe(), definition)
		return
	if inv.instances.is_empty(): _items.add_child(_label("背包为空。商店中的装备购买后会出现在这里。", 18))
	for uid: int in inv.instances:
		var record: Dictionary = inv.instances[uid]
		var definition: EquipmentDefinition = inv.catalog[record.definition]
		var owner := "背包中" if record.owner == -1 else RunFlowState.STARTER_ROSTER.characters[int(record.owner)].display_name + " · 槽 %d" % (int(record.slot) + 1)
		var box := _add_description("#%d  %s · %s  [%s]" % [uid, definition.quality, definition.display_name, owner], definition.describe(record), definition)
		var buttons := HBoxContainer.new()
		box.add_child(buttons)
		for slot in range(3):
			var button := _button("装入槽 %d" % (slot + 1), buttons, _move.bind(uid, selected_owner, slot, version, run_id))
			button.disabled = selected_owner == -1 or (record.owner == selected_owner and record.slot == slot)

func _move(uid: int, owner: int, slot: int, version: int, run_id: String) -> void:
	if flow.move_equipment(uid, owner, slot, version, run_id):
		_notice.text = "已卸下，装备和成长记录保留在背包。" if owner == -1 else "装备已分配。被替换的装备保留在背包；下一场战斗使用当前配置。"
		changed.emit()
	else: _notice.text = "当前不能修改装备，或列表已更新。"
	sync()

func _add_description(title: String, description: String, definition: EquipmentDefinition) -> VBoxContainer:
	var panel := PanelContainer.new()
	_items.add_child(panel)
	var box := VBoxContainer.new()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	panel.add_child(row)
	row.add_child(PAPER.equipment_badge(definition))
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
	result.pressed.connect(callback)
	return result
