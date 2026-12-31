extends PanelContainer
const PAPER := preload("res://scripts/ui/paper_ui.gd")
const RELICS := preload("res://scripts/relics/relic_catalog.gd")
const GUIDE := preload("res://scripts/ui/field_guide.gd")
## Presents the visit's fixed offers. All transactions stay in RunFlowState.

signal changed
signal finished

var _flow: RunFlowState
var _source_run := ""
var _source_visit := -1
var _relics := preload("res://scripts/ui/relic_strip.gd").new()
var _hearts := preload("res://scripts/ui/run_hearts.gd").new()
const CASH := preload("res://scripts/ui/currency.gd")
var _gear_tab := false
var _cache_tabs := HBoxContainer.new()
var _relic_tab := Button.new()
var _item_tab := Button.new()
var _chest_gold := Label.new()
const ILLUSTRATIONS := {
	&"merchant_cache": 0, &"breach_supply": 0,
	&"stranded_recruit": 1,
	&"equipment_recovery": 2, &"quartermaster_conversion": 2,
	&"field_reforge": 3, &"last_forge": 3,
	&"relic_exchange": 4, &"relic_repurposing": 4,
	&"frontline_loadout": 5, &"final_logistics": 5,
}
var _illustration: TextureRect
var _title: Label
var _gold: Label
var _story: Label
var _items: VBoxContainer
var _status: Label
var _footer: HBoxContainer
var _leave: Button
var _continue_button: Button
var _scroll: ScrollContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = PAPER.page_theme(theme)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var bg := TextureRect.new()
	bg.texture = PAPER.Journal.image("canvas")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(bg)
	var center := CenterContainer.new()
	add_child(center)
	var sheet := PanelContainer.new()
	sheet.add_theme_stylebox_override("panel", PAPER.extra_style("reward_panel", 32))
	center.add_child(sheet)
	var fit := func():
		sheet.custom_minimum_size = Vector2(clampf(size.x - 110, 680, 1330),clampf(size.y - 100, 440, 720))
	resized.connect(fit)
	fit.call()
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	sheet.add_child(body)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	body.add_child(header)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 28)
	header.add_child(_title)
	body.add_child(_relics)
	_gold = Label.new()
	var wallet_gap := Control.new()
	wallet_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(wallet_gap)
	CASH.coin(header)
	_gold.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_gold.add_theme_color_override("font_color", PAPER.JADE)
	header.add_child(_gold)
	header.add_child(_hearts)
	PAPER.Journal.heading(_title,30)
	PAPER.Journal.heading(_gold,21,PAPER.Journal.RUST)
	_story = Label.new()
	_story.custom_minimum_size.x = 300
	_story.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var spread := HBoxContainer.new()
	spread.add_theme_constant_override("separation",24)
	spread.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_child(spread)
	var page := VBoxContainer.new()
	page.custom_minimum_size.x = 300
	spread.add_child(page)
	_illustration = PAPER.Journal.miniature(page, 3, 300)
	_story.add_theme_constant_override("line_spacing",5)
	_story.add_theme_font_size_override("font_size",19)
	page.add_child(_story)
	_cache_tabs.name = "RewardGroups"
	_cache_tabs.add_theme_constant_override("separation", 8)
	page.add_child(_cache_tabs)
	for tab in [_relic_tab, _item_tab]:
		var items: bool = tab == _item_tab
		tab.name = "TreasureGear" if items else "TreasureRelics"
		tab.text = "成装" if items else "遗物"
		tab.custom_minimum_size = Vector2(140, 46)
		tab.size_flags_horizontal = SIZE_EXPAND_FILL
		_cache_tabs.add_child(tab)
		tab.pressed.connect(_switch_reward.bind(items))
		PAPER.Motion.button(tab)
	var payout := HBoxContainer.new()
	payout.name = "Payout"
	page.add_child(payout)
	CASH.coin(payout, 24)
	payout.add_child(_chest_gold)
	PAPER.Journal.heading(_chest_gold, 19, PAPER.Journal.RUST)
	var choices := VBoxContainer.new()
	choices.size_flags_horizontal = SIZE_EXPAND_FILL
	choices.add_theme_constant_override("separation",14)
	spread.add_child(choices)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	choices.add_child(_scroll)
	_items = VBoxContainer.new()
	_items.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_items.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_items.alignment = BoxContainer.ALIGNMENT_CENTER
	_items.add_theme_constant_override("separation", 12)
	_scroll.add_child(_items)
	_status = Label.new()
	_status.custom_minimum_size.x = 300
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_footer = HBoxContainer.new()
	_footer.add_theme_constant_override("separation",12)
	choices.add_child(_footer)
	_status.size_flags_horizontal = SIZE_EXPAND_FILL
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_footer.add_child(_status)
	_continue_button = Button.new()
	_continue_button.name = "ContinueEvent"
	_continue_button.text = "继续旅程"
	_continue_button.custom_minimum_size.y = 44
	_continue_button.pressed.connect(_finish)
	_footer.add_child(_continue_button)
	PAPER.Journal.action(_continue_button,"ember",20)
	_continue_button.custom_minimum_size.x = 210
	_continue_button.size_flags_horizontal = SIZE_SHRINK_END
	PAPER.Motion.button(_continue_button)
	hide()


func _switch_reward(items: bool) -> void:
	if not _matches_visit() or not _flow.event_result_text.is_empty() or items == _gear_tab: return
	_gear_tab = items
	refresh(true)
	_scroll.scroll_vertical = 0
	PAPER.Motion.cascade(_items)


func present(flow: RunFlowState) -> void:
	var fresh := _source_run != flow.run_id or _source_visit != flow.visit_id
	if fresh: _gear_tab = false
	_flow = flow
	_source_run = flow.run_id
	_source_visit = flow.visit_id
	refresh(fresh)
	show()
	if fresh:
		PAPER.Motion.enter(_title, Vector2(-12,0))
		PAPER.Motion.cascade(_items)
		_scroll.scroll_vertical = 0
		_focus_first.call_deferred()


func refresh(focus_choice: bool = false) -> void:
	if not _matches_visit(): return
	var event := _flow.current_event()
	if event == null: return
	_title.text = event.display_name
	var tile: int = ILLUSTRATIONS.get(event.choice_kind, -1)
	if event.choice_kind == &"journey":
		const ART := [2, 1, 4, 0, 5, 4, 0, 3, 5, 0, 1, 0, 2, 5, 1, 4, 5, 2, 4, 4, 1, 3, 0, 5]
		tile = ART[preload("res://scripts/run/route_events.gd").DATA.keys().find(event.id)]
	_illustration.texture = PAPER.Journal.scene(tile, "encounters") if tile >= 0 else PAPER.Journal.scene(3)
	_relics.sync(_flow.relic_ids,true,_flow)
	_gold.text = str(_flow.shop.gold)
	_gold.accessibility_name = "余额 %d 金币" % _flow.shop.gold
	_hearts.sync(_flow.hearts,_flow.difficulty)
	_story.text = event.description
	for child in _items.get_children():
		_items.remove_child(child)
		child.queue_free()
	if is_instance_valid(_leave):
		_footer.remove_child(_leave)
		_leave.queue_free()
		_leave = null
	var selected := not _flow.event_result_text.is_empty()
	var cache := event.choice_kind == &"expedition_cache"
	_items.add_theme_constant_override("separation", 8 if cache else 12)
	_cache_tabs.visible = cache and not selected
	_chest_gold.get_parent().visible = cache and not selected
	if cache:
		_story.text = "宝物已收下。" if selected else "任选一组，取走其中一件。\n可来回查看，选定即结算。"
		_chest_gold.text = "+%d  ·  随宝物一起领取" % _flow.treasure_gold()
		if not selected and not _flow.event_choices().any(func(v): return v.has("relic_id")):
			_gear_tab = true
			_relic_tab.disabled = true
			_relic_tab.tooltip_text = "本局已收齐所有可获得的遗物"
		else:
			_relic_tab.disabled = false
			_relic_tab.tooltip_text = "查看三件遗物"
		PAPER.Journal.action(_relic_tab, "jade" if _gear_tab else "ember", 19)
		PAPER.Journal.action(_item_tab, "ember" if _gear_tab else "jade", 19)
	_continue_button.visible = selected
	_status.text = "选择已生效，继续旅程。" if selected else "选择一项，悬停图标查看详情。"
	_status.add_theme_color_override("font_color", PAPER.MUTED)
	if selected:
		var result := _receipt(_flow.event_result_text.replace("背包","备战栏"), 21, PAPER.IVORY)
		result.name = "EventResult"
		var receipt := PanelContainer.new()
		receipt.add_theme_stylebox_override("panel", PAPER.extra_style("offer_jade", 30))
		_items.add_child(receipt)
		receipt.add_child(result)
		receipt.custom_minimum_size.y = 150
		result.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		result.add_theme_constant_override("line_spacing",6)
		if focus_choice:
			PAPER.Motion.enter(receipt)
			PAPER.Motion.accent(_gold)
		if focus_choice: _continue_button.grab_focus()
		return
	var offers := _flow.event_choices()
	for offer: Dictionary in offers:
		if cache and _gear_tab != offer.has("equipment_ids"): continue
		if offer.id == &"leave":
			_leave = Button.new()
			_leave.name = "ChooseEvent_leave"
			_leave.text = offer.title
			_leave.tooltip_text = String(offer.description).replace("背包", "备战栏")
			_leave.disabled = not offer.enabled
			_leave.custom_minimum_size = Vector2(190,46)
			PAPER.Journal.action(_leave,"ticket",19)
			PAPER.Motion.button(_leave)
			_leave.pressed.connect(_choose.bind(offer.id,_source_run,_source_visit))
			_footer.add_child(_leave)
			continue
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel", PAPER.Journal.skin("leaf", 12 if cache else 16))
		_items.add_child(panel)
		var heading := HBoxContainer.new()
		panel.custom_minimum_size.y = 118 if cache else 148 if offers.size() < 3 else 132
		heading.add_theme_constant_override("separation", 12)
		panel.add_child(heading)
		PAPER.label(heading, "%02d" % _items.get_child_count(), 26, PAPER.JADE).vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var summary := String(offer.description).replace("失去此背包实例", "交出这件装备").replace("背包", "备战栏")
		var names := PackedStringArray()
		var old: EquipmentDefinition = _flow.shop.equipment.catalog.get(offer.get("old_equipment", ""))
		if old != null:
			_add_gear(heading, old)
			_arrow(heading)
		for id in offer.get("equipment_ids", []):
			var definition: EquipmentDefinition = _flow.shop.equipment.catalog.get(id)
			if definition == null: continue
			names.append(definition.display_name)
			_add_gear(heading, definition)
			summary = summary.replace(definition.display_name + " · " + definition.quality, definition.display_name)
		if old != null and not names.is_empty():
			summary = "支付 %d 金币，交出 %s #%d\n获得 %s，放入备战栏" % [offer.cost, old.display_name, offer.old_uid, names[0]]
		elif names.size() > 1:
			summary = summary.get_slice("\n",0) + "\n" + "  ·  ".join(names)
		if offer.has("recruit_id"):
			var portrait := PAPER.portrait(heading, offer.recruit_id, 74)
			portrait.custom_minimum_size.x = 88
			portrait.size_flags_vertical = SIZE_SHRINK_CENTER
			PAPER.Quality.apply(portrait, offer.grade, PAPER.Quality.Kind.PORTRAIT)
			for definition in RunFlowState.STARTER_ROSTER.characters:
				if definition.definition_id != offer.recruit_id: continue
				var recruit := RunUnit.create(definition, &"event_preview")
				GUIDE.bind_to(panel, GUIDE.unit_data.bind(recruit, "事件招募  ·  %s 级" % RecruitmentShop.GRADES[offer.grade],offer.recruit_id))
				break
			summary = summary.replace(RecruitmentShop.GRADES[offer.grade] + "阶 ", "")
		if offer.get("relic_id", &"") != &"" and offer.get("old_relic", &"") != &"":
			_add_relic(heading, offer.old_relic, "交出")
			_arrow(heading)
			_add_relic(heading, offer.relic_id, "获得")
			summary = "支付 %d 金币，交出 %s\n获得 %s，下场战斗生效" % [offer.cost,
				RELICS.name_of(offer.old_relic), RELICS.name_of(offer.relic_id)]
		elif offer.get("relic_id", &"") != &"":
			_add_relic(heading, offer.relic_id, "获得")
		var content := VBoxContainer.new()
		content.size_flags_horizontal = SIZE_EXPAND_FILL
		content.alignment = BoxContainer.ALIGNMENT_CENTER
		content.add_theme_constant_override("separation", 5)
		heading.add_child(content)
		var title := _label(String(offer.title))
		title.add_theme_color_override("font_color", PAPER.INK)
		PAPER.Journal.heading(title,21)
		content.add_child(title)
		var button := Button.new()
		button.name = "ChooseEvent_" + String(offer.id)
		button.text = "选择" if bool(offer.enabled) else "条件不足"
		if not cache and offer.cost > 0:
			CASH.price(button, offer.cost, "支付", 19)
			summary = summary.trim_prefix("支付 %d 金币，" % offer.cost).trim_prefix("支付%d金币，" % offer.cost).trim_prefix("支付%d金币。\n" % offer.cost)
		elif not cache and offer.gain > 0:
			CASH.price(button, offer.gain, "+", 19)
			summary = summary.replace("，获得%d金币。" % offer.gain, "。").replace("获得%d金币。" % offer.gain, "").replace("，换取%d 金币。" % offer.gain, "。")
		button.tooltip_text = String(offer.title) if bool(offer.enabled) else String(offer.reason)
		button.disabled = not bool(offer.enabled)
		button.custom_minimum_size = Vector2(130, 46)
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		PAPER.Motion.button(button)
		button.size_flags_horizontal = Control.SIZE_SHRINK_END
		button.pressed.connect(_choose.bind(StringName(offer.id), _source_run, _source_visit))
		heading.add_child(button)
		if not summary.is_empty():
			content.add_child(_receipt(summary, 17, PAPER.INK))
		if not bool(offer.enabled):
			content.add_child(_receipt(String(offer.reason), 16, Color("875326")))
	if focus_choice: _focus_first.call_deferred()


func _arrow(row: HBoxContainer) -> void:
	PAPER.label(row, "→", 22, PAPER.JADE).vertical_alignment = VERTICAL_ALIGNMENT_CENTER


func _add_gear(row: HBoxContainer, definition: EquipmentDefinition) -> void:
	var badge := PAPER.equipment_badge(definition, 52)
	row.add_child(badge)
	if _flow.workshop != null:
		preload("res://scripts/ui/recipe_guide.gd").bind_icon(badge, _flow, String(definition.id))
		GUIDE.bind_to(badge,func():
			var data := GUIDE.equipment_data(definition)
			data.caption = "散件  ·  可在工坊合成" if String(definition.id) in preload("res://scripts/skills/workshop_patterns.gd").PARTS else "成装  ·  可直接穿戴"
			return data)
	else:
		GUIDE.bind_to(badge, GUIDE.equipment_data.bind(definition))


func _add_relic(row: HBoxContainer, id: StringName, action: String) -> void:
	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(52, 52)
	badge.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(badge)
	var tier := PAPER.Quality.tier(RELICS.quality_of(id))
	badge.add_theme_stylebox_override("panel", PAPER.Quality.plate(tier, 3))
	PAPER.Quality.apply(badge, tier, PAPER.Quality.Kind.ITEM)
	var icon := preload("res://scripts/ui/relic_emblem.gd").new()
	icon.mini = true
	icon.relic = id
	badge.add_child(icon)
	GUIDE.bind_to(badge, _relic_details.bind(id, action))


func _relic_details(id: StringName, action: String) -> Dictionary:
	return {"title": RELICS.name_of(id), "caption": action + "   ·   " + RELICS.quality_name(id),
		"body": RELICS.description_of(id), "relic": id, "compact": true}


func _receipt(value: String, pixels: int, color: Color) -> RichTextLabel:
	var result := RichTextLabel.new()
	result.bbcode_enabled = true
	result.fit_content = true
	result.scroll_active = false
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result.custom_minimum_size.x = 300
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result.add_theme_font_size_override("normal_font_size", pixels)
	result.add_theme_color_override("default_color", color)
	result.text = CASH.rich(value.replace("[", "[lb]"))
	result.accessibility_name = value
	return result

func _label(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.custom_minimum_size.x = 300
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _focus_first() -> void:
	if not is_visible_in_tree(): return
	if _continue_button.visible:
		_continue_button.grab_focus()
		return
	for button: Node in _items.find_children("ChooseEvent_*", "Button", true, false):
		if not button.disabled:
			button.grab_focus()
			return
	if is_instance_valid(_leave): _leave.grab_focus()


func _choose(id: StringName, source_run: String, source_visit: int) -> void:
	if not _matches_visit() or source_run != _source_run or source_visit != _source_visit: return
	if _flow.choose_event(id, source_run, source_visit):
		changed.emit()
		refresh(true)
	else:
		refresh(true)
		_status.text = _flow.last_error


func _finish() -> void:
	if _matches_visit() and not _flow.event_result_text.is_empty(): finished.emit()


func _matches_visit() -> bool:
	return _flow != null and _flow.run_id == _source_run and _flow.visit_id == _source_visit and _flow.phase == &"in_room"
