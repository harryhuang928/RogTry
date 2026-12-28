class_name RecruitmentShopView
extends MarginContainer

signal changed
signal finished
signal restart_requested
signal equipment_requested
signal threat_requested
signal relics_requested

const PAPER := preload("res://scripts/ui/paper_ui.gd")
const THREAT_INFO := preload("res://scripts/run/public_threat_info.gd")

var flow: RunFlowState
var _heading: Label
var _wallet: Label
var _rules_label: Label
var _cards: HBoxContainer
var _equipment_cards: HBoxContainer
var _owned: Label
var _notice: Label
var _refresh: Button
var _leave: Button
var _route_panel: VBoxContainer
var _route_text: RichTextLabel
var _route_a: Button
var _route_b: Button
var _pending: Dictionary = {}
var _pending_run: String = ""
var _buttons: Array[Button] = []
var _threat: Button
var _relics: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]: add_theme_constant_override("margin_" + side, 24)
	theme = PAPER.page_theme(theme)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var backdrop := Panel.new()
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_theme_stylebox_override("panel", PAPER.extra_style("reward_panel", 0))
	add_child(backdrop)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	_heading = _label("角色商店", 27)
	_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_heading)
	_wallet = _label("", 25)
	_wallet.add_theme_color_override("font_color", PAPER.JADE)
	header.add_child(_wallet)
	_relics = _button("本局遗物", header, func() -> void:
		if _pending.is_empty(): relics_requested.emit())
	_relics.name = "ShopRelics"
	_relics.size_flags_horizontal = Control.SIZE_SHRINK_END
	var restart := _button("重新开局", header, func() -> void: restart_requested.emit())
	restart.size_flags_horizontal = Control.SIZE_SHRINK_END
	restart.custom_minimum_size.x = 130
	_rules_label = _label("", 15)
	_rules_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_rules_label)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	body.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 14)
	scroll.add_child(content)
	_cards = HBoxContainer.new()
	_cards.add_theme_constant_override("separation", 12)
	content.add_child(_cards)
	_route_panel = VBoxContainer.new()
	_route_panel.visible = false
	content.add_child(_route_panel)
	_route_text = RichTextLabel.new()
	_route_text.custom_minimum_size.y = 140
	_route_panel.add_child(_route_text)
	var choices := HBoxContainer.new()
	_route_panel.add_child(choices)
	_route_a = _button("", choices, func() -> void: choose_route(&"A"))
	_route_b = _button("", choices, func() -> void: choose_route(&"B"))
	_button("取消购买", choices, cancel_purchase)
	_owned = _label("", 16)
	_owned.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_owned)
	content.add_child(_label("装备商店 · 普通 12 / 稀有 24 / 史诗 40 金币 · 购买后到背包穿戴", 17))
	_equipment_cards = HBoxContainer.new()
	_equipment_cards.add_theme_constant_override("separation", 12)
	content.add_child(_equipment_cards)
	_notice = _label("", 16)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.custom_minimum_size.y = 30
	body.add_child(_notice)
	var footer := HBoxContainer.new()
	body.add_child(footer)
	_refresh = _button("刷新", footer, refresh_offers)
	_threat = _button("前方威胁 · 消费前查看", footer, func() -> void:
		if _pending.is_empty(): threat_requested.emit())
	_threat.name = "ViewThreats"
	_button("装备背包 / 图鉴", footer, func() -> void:
		if _pending.is_empty(): equipment_requested.emit())
	_leave = _button("完成购买 · 继续旅途", footer, leave_shop)


func present(value: RunFlowState) -> void:
	flow = value
	_pending.clear()
	_pending_run = ""
	_notice.text = "幕首获得 %d 金币。补充队伍后即可出发。" % flow.last_gold_reward if flow.shop_reason == &"entry" else "战斗胜利，获得 %d 金币。" % flow.last_gold_reward if flow.shop_reason == &"battle" else "选择需要的角色，或保留金币继续旅途。"
	if flow.last_relic_reward != &"":
		_notice.text += "  遗物已获得：" + preload("res://scripts/relics/relic_catalog.gd").name_of(flow.last_relic_reward)
	sync()
	_refresh.grab_focus()


func sync() -> void:
	if flow == null or flow.shop == null: return
	var shop := flow.shop
	var supply: Array[String] = ["C 15 金币"]
	if shop.max_offer_grade >= 1: supply.append("B 30 金币")
	if shop.max_offer_grade >= 2: supply.append("A 60 金币")
	_rules_label.text = "本幕直售：%s\nB 第二幕开放 · A 第三幕开放 · 同名同阶合成不受直售门槛限制 · S 由两张 A 合成" % " / ".join(supply)
	_heading.text = "幕首 · 招募与装备" if flow.shop_reason == &"entry" else "战后 · 招募与装备" if flow.shop_reason == &"battle" else "旅途 · 招募与装备"
	var act_finished := flow.shop_reason == &"battle" and flow.current_room_type() == &"boss"
	if act_finished: _heading.text = "首领已击败 · 幕末商店"
	_leave.text = ("完成购买 · 进入下一幕" if flow.has_next_act() else "完成购买 · 查看结算") if act_finished else "完成购买 · 继续旅途"
	_wallet.text = "%d 金币" % shop.gold
	_relics.visible = flow.act.relics_enabled
	_relics.text = "本局遗物（%d）" % flow.relic_ids.size()
	_relics.disabled = not _pending.is_empty()
	for child in _cards.get_children():
		_cards.remove_child(child)
		child.queue_free()
	_buttons.clear()
	for slot in range(shop.offers.size()):
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel", PAPER.extra_style("offer_light", 16))
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_stretch_ratio = 1
		_cards.add_child(panel)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 8)
		panel.add_child(box)
		var proposal := shop.quote(slot)
		if proposal.is_empty():
			var empty := _label("暂无商品", 18)
			empty.custom_minimum_size.y = 250
			empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			box.add_child(empty)
			continue
		var index := int(proposal.index)
		var definition := RunFlowState.STARTER_ROSTER.characters[index]
		var grade: String = RecruitmentShop.GRADES[int(proposal.grade)]
		var title := _label("%s 级 · %s" % [grade, definition.display_name], 19)
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(title)
		PAPER.portrait(box, definition.definition_id)
		var record := {"grade": int(proposal.target_grade), "route": proposal.route,
			"tier": mini(int(proposal.target_grade), 2) if not String(proposal.route).is_empty() else 0}
		if proposal.needs_route: record = {"grade": 0, "route": "", "tier": 0}
		var recruit := RecruitmentShop.make_recruit(definition, record, &"shop_preview")
		var stats := recruit.get_stats()
		var description := RichTextLabel.new()
		description.custom_minimum_size.y = 190
		description.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		description.add_theme_font_size_override("normal_font_size", 14)
		description.text = "%s\n%s\n生命 %d · 速度 %d\n物攻 %d · 魔攻 %d\n双防 %d / %d\n\n%s" % [definition.profession_name(),
			"购买后选择路线" if proposal.needs_route else "路线 %s · %s" % [proposal.route, recruit.display_name] if not String(proposal.route).is_empty() else "基础角色",
			stats.max_hp, stats.speed, stats.physical_attack, stats.magic_attack, stats.physical_defense, stats.magic_defense,
			recruit.describe_build()]
		var boundary := THREAT_INFO.growth_boundary(definition, int(proposal.target_grade))
		if not boundary.is_empty(): description.text = boundary + "\n" + description.text
		description.tooltip_text = boundary + "\n" + recruit.describe_build() if not boundary.is_empty() else recruit.describe_build()
		box.add_child(description)
		var revision := shop.revision
		var run_id := flow.run_id
		var buy_button := _button("%s → %s 级 · %d 金币" % [proposal.kind, RecruitmentShop.GRADES[int(proposal.target_grade)], proposal.price], box,
			request_purchase.bind(slot, revision, run_id))
		buy_button.name = "Buy%d" % slot
		buy_button.disabled = shop.gold < int(proposal.price) or not _pending.is_empty()
		_buttons.append(buy_button)
		var lock_button := _button("已锁定 · 点击解锁" if slot in shop.locked else "锁定此商品", box,
			_toggle_lock.bind(slot, revision, run_id))
		lock_button.tooltip_text = "锁定后，刷新或下次进入商店都会保留此商品及其晋升路线。"
		lock_button.disabled = not _pending.is_empty()
	var entries := PackedStringArray()
	for index: int in shop.owned:
		var record: Dictionary = shop.owned[index]
		var recruit := RecruitmentShop.make_recruit(RunFlowState.STARTER_ROSTER.characters[index], record, &"bench_preview")
		var boundary := THREAT_INFO.growth_boundary(RunFlowState.STARTER_ROSTER.characters[index], int(record.grade))
		entries.append("%s [%s]%s" % [recruit.display_name, RecruitmentShop.GRADES[int(record.grade)], "（" + boundary + "）" if not boundary.is_empty() else ""])
	_owned.text = "已拥有 %d 名角色%s\n%s" % [entries.size(), " · 可在战前布阵中替换上阵角色" if not entries.is_empty() else "", "  /  ".join(entries) if not entries.is_empty() else "队伍为空，请先招募。"]
	_refresh.text = "刷新商品 · %d 金币" % shop.refresh_cost()
	_refresh.disabled = not _pending.is_empty() or shop.gold < shop.refresh_cost() or not shop.has_refresh_candidates() or (shop.owned.is_empty() and shop.gold - shop.refresh_cost() < 15)
	_threat.disabled = not _pending.is_empty() or THREAT_INFO.next_nodes(flow).is_empty()
	_leave.disabled = not _pending.is_empty() or shop.owned.is_empty()
	_route_panel.visible = not _pending.is_empty()
	_sync_equipment()


func _sync_equipment() -> void:
	for child in _equipment_cards.get_children():
		_equipment_cards.remove_child(child)
		child.queue_free()
	var shop := flow.shop
	for slot in range(shop.equipment_offers.size()):
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel", PAPER.extra_style("offer_light", 16))
		_equipment_cards.add_child(panel)
		var box := VBoxContainer.new()
		panel.add_child(box)
		var definition: EquipmentDefinition = shop.equipment.catalog.get(shop.equipment_offers[slot])
		if definition == null:
			box.add_child(_label("装备已售出", 18))
			continue
		box.add_child(PAPER.equipment_badge(definition))
		var title := _label("%s · %s" % [definition.quality, definition.display_name], 18)
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(title)
		var description := RichTextLabel.new()
		description.custom_minimum_size.y = 125
		description.text = definition.describe()
		description.tooltip_text = description.text
		description.add_theme_font_size_override("normal_font_size", 15)
		box.add_child(description)
		var revision := shop.revision
		var run_id := flow.run_id
		var buy := _button("购买 · %d 金币" % definition.price, box, _buy_equipment.bind(slot, revision, run_id))
		buy.disabled = not _pending.is_empty() or shop.gold < definition.price or (shop.owned.is_empty() and shop.gold - definition.price < 15)
		var lock_button := _button("已锁定 · 点击解锁" if slot in shop.equipment_locked else "锁定此装备", box, _lock_equipment.bind(slot, revision, run_id))
		lock_button.disabled = not _pending.is_empty()
		lock_button.tooltip_text = "刷新及下次商店保留此装备。"


func _buy_equipment(slot: int, revision: int, run_id: String) -> void:
	if not _pending.is_empty(): return
	if flow.buy_equipment(slot, revision, run_id):
		_notice.text = "装备已加入背包。打开装备背包，为角色穿戴。"
		changed.emit()
	else: _notice.text = flow.shop.last_error
	sync()


func _lock_equipment(slot: int, revision: int, run_id: String) -> void:
	if not _pending.is_empty(): return
	flow.lock_equipment_slot(slot, revision, run_id)
	sync()


func request_purchase(slot: int, revision: int, run_id: String) -> void:
	if flow == null or flow.run_id != run_id or flow.shop.revision != revision or not _pending.is_empty(): return
	var proposal := flow.shop.quote(slot)
	if proposal.is_empty(): return
	if proposal.needs_route:
		_pending = proposal
		_pending_run = run_id
		var definition := RunFlowState.STARTER_ROSTER.characters[int(proposal.index)]
		var lines := PackedStringArray(["选择晋升路线，确认后支付 %d 金币。取消不会扣款。" % proposal.price])
		for route: StringName in [&"A", &"B"]:
			var recruit := RecruitmentShop.make_recruit(definition, {"grade": 1, "tier": 1, "route": String(route)}, &"route_preview")
			lines.append("\n路线 %s：%s" % [route, recruit.describe_build()])
			var button := _route_a if route == &"A" else _route_b
			button.text = "选择 %s · %s" % [route, recruit.display_name]
			button.tooltip_text = recruit.describe_build()
		_route_text.text = "\n".join(lines)
		sync()
		_route_a.grab_focus()
		return
	_commit(slot, revision, run_id)


func choose_route(route: StringName) -> void:
	if _pending.is_empty(): return
	var proposal := _pending.duplicate()
	var run_id := _pending_run
	_pending.clear()
	_commit(int(proposal.slot), int(proposal.revision), run_id, route)


func cancel_purchase() -> void:
	_pending.clear()
	_notice.text = "已取消购买，金币与牌库保持原样。"
	sync()


func _commit(slot: int, revision: int, run_id: String, route: StringName = &"") -> void:
	var proposal := flow.shop.quote(slot)
	if flow.buy_character(slot, revision, run_id, route):
		_notice.text = "%s成功：%s → %s 级" % [proposal.kind, RunFlowState.STARTER_ROSTER.characters[int(proposal.index)].display_name, RecruitmentShop.GRADES[int(proposal.target_grade)]]
		if int(proposal.target_grade) == 3: _notice.text += "（当前战力沿用 A 级）"
		changed.emit()
	else: _notice.text = flow.shop.last_error
	sync()


func refresh_offers() -> void:
	if not _pending.is_empty(): return
	if flow.refresh_shop(flow.shop.revision, flow.run_id):
		_notice.text = "商品已刷新。未购买的角色牌仍在牌库中。"
		changed.emit()
	else: _notice.text = flow.shop.last_error
	sync()


func _toggle_lock(slot: int, revision: int, run_id: String) -> void:
	if not _pending.is_empty(): return
	flow.lock_shop_slot(slot, revision, run_id)
	sync()


func leave_shop() -> void:
	if not _pending.is_empty(): return
	if flow.close_shop(flow.shop.revision, flow.run_id): finished.emit()
	else:
		_notice.text = flow.shop.last_error
		sync()


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	return label


func _button(text: String, parent: Node, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 38
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 14)
	parent.add_child(button)
	button.pressed.connect(action)
	return button
