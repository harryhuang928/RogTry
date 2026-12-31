class_name RecruitmentShopView
extends MarginContainer

signal changed
signal finished
signal restart_requested

const PAPER := preload("res://scripts/ui/paper_ui.gd")
const GUIDE := preload("res://scripts/ui/field_guide.gd")

var flow: RunFlowState
var _heading: Label
var _wallet: Label
const CURRENCY := preload("res://scripts/ui/currency.gd")
var _sale_dialog: ConfirmationDialog
var _sale := {}
var _sale_zone := PanelContainer.new()
var _sale_caption: Label
var _store_area: Control
var _rules_label: Label
var _cards: HBoxContainer
var _equipment_cards: HBoxContainer
var _shop_subtitle: Label
var workshop_page := preload("res://scripts/ui/workshop_view.gd").new()
var _owned: Label
var _notice: Label
var _refresh: Button
var _leave: Button
var _pending: Dictionary = {}
var _pending_run: String = ""
var _buttons: Array[Button] = []
var _relics := preload("res://scripts/ui/relic_strip.gd").new()
var _hearts := preload("res://scripts/ui/run_hearts.gd").new()


var gear := preload("res://scripts/ui/gear_controls.gd").new()
var _bag: VBoxContainer
var _team: HBoxContainer
var _market: VBoxContainer
var _overlay: PanelContainer
const GOLD := Color("ffdb90")
const OPEN_LOCK := preload("res://art/ui/paper/quality/lock_open.svg")
const CLOSED_LOCK := preload("res://art/ui/paper/quality/lock_closed.svg")

func _box(parent: Node, dark: bool, margin: int = 12) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", PAPER.style("panel_dark" if dark else "panel_light", margin))
	parent.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	panel.add_child(box)
	return box

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left","right","top","bottom"]: add_theme_constant_override("margin_" + side, 0)
	theme = PAPER.page_theme(theme)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var bg := TextureRect.new()
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.texture = PAPER.Journal.image("canvas")
	add_child(bg)
	_market = VBoxContainer.new()
	_market.add_theme_constant_override("separation", 6)
	var inset := MarginContainer.new()
	for side in ["left","right","top","bottom"]: inset.add_theme_constant_override("margin_" + side, 18)
	add_child(inset)
	inset.add_child(_market)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	_market.add_child(header)
	_heading = PAPER.label(header,"",23,PAPER.IVORY)
	_heading.custom_minimum_size = Vector2(214,48)
	PAPER.Journal.title(_heading,24)
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(spacer)
	header.add_child(_hearts)
	_heading.clip_text = true
	_heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_wallet = PAPER.label(header,"",21,GOLD)
	var purse := TextureRect.new()
	purse.texture = CURRENCY.ICON
	purse.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	purse.custom_minimum_size.x = 27
	purse.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	purse.mouse_filter = MOUSE_FILTER_IGNORE
	header.add_child(purse)
	header.move_child(purse,_wallet.get_index())
	_wallet.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_refresh = _button("刷新",header,refresh_offers)
	_refresh.icon = preload("res://art/ui/paper/quality/refresh.svg")
	_refresh.add_theme_constant_override("icon_max_width", 19)
	_refresh.add_theme_constant_override("h_separation", 7)
	_refresh.tooltip_text = "刷新未锁定的商品"
	_market.add_child(_relics)
	_button("重新开局",header,func(): restart_requested.emit())
	_leave = _button("继续旅途",header,leave_shop)
	PAPER.Journal.action(_leave,"ember",19)
	for b in header.get_children():
		if b is Button: b.size_flags_horizontal = SIZE_SHRINK_CENTER
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	row.size_flags_vertical = SIZE_EXPAND_FILL
	_market.add_child(row)
	var rail := _box(row,true,9)
	rail.get_parent().add_theme_stylebox_override("panel",PAPER.Journal.skin("ink",10))
	PAPER.label(rail,"装备",18,GOLD).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var bag_scroll := ScrollContainer.new()
	bag_scroll.custom_minimum_size.x = 60
	bag_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bag_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	bag_scroll.follow_focus = true
	rail.add_child(bag_scroll)
	_bag = VBoxContainer.new()
	bag_scroll.add_child(_bag)
	var store := _box(row,false,13)
	store.get_parent().size_flags_horizontal = SIZE_EXPAND_FILL
	_store_area = store.get_parent()
	var drop_layer := Control.new()
	drop_layer.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(drop_layer)
	drop_layer.add_child(_sale_zone)
	_sale_zone.name = "SaleDropZone"
	_sale_zone.hide()
	var background := StyleBoxFlat.new()
	background.bg_color = Color("102f29e0")
	background.border_color = GOLD
	background.set_border_width_all(2)
	background.set_corner_radius_all(14)
	background.set_content_margin(SIDE_TOP,32)
	_sale_zone.add_theme_stylebox_override("panel",background)
	_sale_zone.set_drag_forwarding(Callable(),_can_sell_drop,_sell_drop)
	_sale_caption = PAPER.label(_sale_zone,"",25,GOLD)
	_sale_caption.mouse_filter = MOUSE_FILTER_IGNORE
	_sale_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sale_caption.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	var top := HBoxContainer.new()
	store.add_child(top)
	PAPER.label(top,"职业招募",21,PAPER.JADE).size_flags_horizontal = SIZE_EXPAND_FILL
	_rules_label = PAPER.label(top,"",13,PAPER.MUTED)
	_cards = HBoxContainer.new()
	_cards.size_flags_vertical = SIZE_EXPAND_FILL
	_cards.add_theme_constant_override("separation",7)
	store.add_child(_cards)
	_shop_subtitle = PAPER.label(store,"装备铺",20,PAPER.JADE)
	_equipment_cards = HBoxContainer.new()
	_equipment_cards.add_theme_constant_override("separation",8)
	store.add_child(_equipment_cards)
	var bottom := _box(_market,true,14)
	var bar := HBoxContainer.new()
	bottom.add_child(bar)
	_owned = PAPER.label(bar,"",16,GOLD)
	_notice = PAPER.label(bar,"",14,PAPER.IVORY)
	_notice.size_flags_horizontal = SIZE_EXPAND_FILL
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_notice.clip_text = true
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 136
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	bottom.add_child(scroll)
	_team = HBoxContainer.new()
	_team.size_flags_vertical = SIZE_EXPAND_FILL
	_team.add_theme_constant_override("separation",12)
	scroll.add_child(_team)
	add_child(gear)
	gear.inspected.connect(_inspect_owned)
	gear.claim_box.connect(_workshop.bind("claim"))
	_sale_dialog = ConfirmationDialog.new()
	_sale_dialog.name = "SaleConfirmation"
	_sale_dialog.title = "出售角色"
	_sale_dialog.cancel_button_text = "取消"
	_sale_dialog.dialog_autowrap = true
	_sale_dialog.add_theme_stylebox_override("panel", PAPER.Journal.skin("leaf", 22))
	var description := _sale_dialog.get_label()
	description.add_theme_color_override("font_color", PAPER.INK)
	description.add_theme_font_size_override("font_size", 18)
	description.add_theme_constant_override("line_spacing", 5)
	description.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_sale_dialog.confirmed.connect(_confirm_sale)
	_sale_dialog.canceled.connect(func(): _sale.clear())
	_sale_dialog.get_ok_button().name = "ConfirmSale"
	PAPER.Journal.action(_sale_dialog.get_ok_button(), "ember", 18)
	PAPER.Journal.action(_sale_dialog.get_cancel_button(), "jade", 18)
	add_child(_sale_dialog)
	gear.moved.connect(func():
		changed.emit()
		if gear.version != flow.shop.equipment.revision: sync())
	gear.hint.connect(func(msg): _notice.text = msg)
	_overlay = PanelContainer.new()
	_overlay.add_theme_stylebox_override("panel", PAPER.style("panel_dark", 42))
	_overlay.size_flags_horizontal = SIZE_SHRINK_CENTER
	_overlay.size_flags_vertical = SIZE_SHRINK_CENTER
	add_child(_overlay)
	_overlay.hide()
	add_child(workshop_page)
	workshop_page.finished.connect(_return_market)
	workshop_page.updated.connect(func(): changed.emit())

func _workshop(mode: String) -> void:
	if not _pending.is_empty() or flow.phase != &"shopping": return
	gear.cancel_selection()
	if mode == "claim":
		gear.open_box()
		return
	_market.hide()
	workshop_page.open(flow,mode)

func _return_market() -> void:
	workshop_page.hide()
	_market.show()
	sync()
	_leave.grab_focus()

func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func _hero_drag(_pos: Vector2, index: int, button: Button) -> Variant:
	if flow.phase != &"shopping" or not _market.visible or _overlay.visible or _sale_dialog.visible: return null
	var quote := flow.shop.sale_quote(index)
	if quote.is_empty() or not quote.allowed: return null
	gear.cancel_selection()
	var art := TextureRect.new()
	art.texture = PAPER.bust(RunFlowState.STARTER_ROSTER.characters[index].definition_id)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.custom_minimum_size = Vector2(84,84)
	PAPER.drag_centered(button,art)
	_sale_zone.global_position = _store_area.global_position
	_sale_zone.size = _store_area.size
	_sale_caption.text = "松开后确认出售  ·  %s    +%d 金币" % [RunFlowState.STARTER_ROSTER.characters[index].display_name,quote.refund]
	_sale_zone.show()
	return {"seller":get_instance_id(),"index":index,"run":flow.run_id,"visit":flow.visit_id,
		"revision":quote.shop_revision,"bag":quote.bag_revision}

func _can_sell_drop(_pos: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.get("seller") == get_instance_id() and _sale_zone.visible \
		and flow.phase == &"shopping" and data.run == flow.run_id and data.visit == flow.visit_id \
		and data.revision == flow.shop.revision and data.bag == flow.shop.equipment.revision

func _sell_drop(pos: Vector2, data: Variant) -> void:
	if not _can_sell_drop(pos,data): return
	_sale_zone.hide()
	_offer_sale(data.index,data.run,data.visit,data.revision)

func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END: _sale_zone.hide()


func _offer_sale(index: int, run_id: String, visit: int, revision: int) -> void:
	if flow.run_id != run_id or flow.visit_id != visit or flow.phase != &"shopping" or flow.shop.revision != revision: return
	if not _pending.is_empty() or _overlay.visible or _sale_dialog.visible: return
	var offer := flow.shop.sale_quote(index)
	if offer.is_empty() or not offer.allowed: return
	gear.cancel_selection()
	var unit := RecruitmentShop.make_recruit(RunFlowState.STARTER_ROSTER.characters[index], flow.shop.owned[index], &"sale")
	_sale = offer
	_sale.run_id = run_id
	_sale.visit = visit
	_sale_dialog.title = "出售 · %s" % unit.display_name
	var position := "正在上阵，出售后将离开阵容。" if index in flow.player_layout.values() else "出售后将离开备战席。"
	_sale_dialog.dialog_text = "%s%s\n\n实付 %d，按 70%% 返还 %d（向下取整）\n余额  %d  →  %d" % [
		unit.display_name, position, offer.paid, offer.refund, flow.shop.gold, flow.shop.gold + offer.refund]
	if offer.gear > 0: _sale_dialog.dialog_text += "\n%d 件装备将退回背包。" % offer.gear
	if offer.marks > 0: _sale_dialog.dialog_text += "\n%d 枚锻印将随角色移除。" % offer.marks
	CURRENCY.price(_sale_dialog.get_ok_button(), offer.refund, "确认出售  +")
	_sale_dialog.popup_centered(Vector2i(460, 292))
	_sale_dialog.get_cancel_button().grab_focus()


func _confirm_sale() -> void:
	if _sale.is_empty(): return
	var offer := _sale
	_sale = {}
	if flow.sell_character(offer.index, offer.shop_revision, offer.bag_revision, offer.run_id, offer.visit):
		_notice.text = "已出售  ·  返还 %d  ·  退回装备 %d 件" % [offer.refund, offer.gear]
		changed.emit()
		PAPER.Motion.accent(_wallet)
	else:
		_notice.text = "队伍发生变化，请重新确认出售。"
	sync()


func _inspect_owned(index: int) -> void:
	for box in _team.get_children():
		if box.get_meta("party_owner", -1) == index:
			GUIDE.pin(box.get_child(1))
			return

func _recruit_info(index: int, record: Dictionary, source: String) -> Dictionary:
	var def := RunFlowState.STARTER_ROSTER.characters[index]
	if flow.shop.owned.has(index): record.imprints = flow.shop.owned[index].get("imprints",{}).duplicate()
	var unit := RecruitmentShop.make_recruit(def, record, &"inspect")
	var caption := "%s  ·  %s 级  ·  %s" % [source, RecruitmentShop.GRADES[int(record.grade)], def.profession_name()]
	var data := GUIDE.unit_data(unit, caption, def.definition_id)
	if source == "路线待选": data.caption = "基础技能    ·    选定路线后再获得晋升效果"
	var boundary := preload("res://scripts/run/public_threat_info.gd").growth_boundary(def, int(record.grade))
	if boundary != "": data.body += "\n\n" + boundary
	return data

func _lock(parent: Control, locked: bool, action: Callable) -> Button:
	var b := _button("",parent,action)
	b.toggle_mode = true
	b.set_pressed_no_signal(locked)
	b.icon = CLOSED_LOCK if locked else OPEN_LOCK
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", 19)
	b.custom_minimum_size = Vector2(34,34)
	b.size_flags_horizontal = SIZE_SHRINK_END
	b.size_flags_vertical = SIZE_SHRINK_CENTER
	b.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	b.accessibility_name = "解锁商品" if locked else "锁定商品"
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var face := StyleBoxFlat.new()
		var over: bool = state in ["hover","hover_pressed"]
		face.bg_color = (Color("ffe4a2") if over else Color("ffc563")) if locked else (Color("4a6559") if over else Color("192e29e6"))
		face.set_border_width_all(1)
		face.border_color = Color("fff3c6") if locked or over else Color("cad8c4aa")
		face.set_corner_radius_all(17)
		face.set_content_margin_all(4)
		b.add_theme_stylebox_override(state, face)
		var color_name := "icon_" + String(state) + "_color"
		b.add_theme_color_override(color_name, Color("443421") if locked else PAPER.IVORY)
	b.add_theme_color_override("icon_focus_color", Color("443421") if locked else PAPER.IVORY)
	b.add_theme_stylebox_override("focus", PAPER.outline(Color("fff7d6")))
	b.tooltip_text = "已锁定，点击解锁" if locked else "锁定商品，刷新或下次进店时保留"
	return b

func present(value: RunFlowState) -> void:
	flow = value
	_sale_dialog.hide()
	_sale.clear()
	workshop_page.hide()
	_close_panel()
	_pending.clear()
	_pending_run = ""
	_notice.text = "幕首补给  +%d" % flow.last_gold_reward if flow.shop_reason == &"entry" else "过关奖励  +%d" % flow.last_gold_reward if flow.shop_reason == &"battle" else "选择角色，或保留资金继续旅途。"
	if flow.shop_reason in [&"map", &"preparation"]:
		_notice.text = "返回后保留当前商品和刷新费用。"
	elif flow.last_relic_reward != &"":
		_notice.text += "  遗物已获得：" + preload("res://scripts/relics/relic_catalog.gd").name_of(flow.last_relic_reward)
	if flow.workshop != null and flow.shop_reason in [&"entry",&"battle"] and not flow.workshop.receipt.is_empty():
		_notice.text += "   " + flow.workshop.receipt
	sync()
	PAPER.Motion.enter(_market.get_child(0), Vector2(0, -14))
	PAPER.Motion.cascade(_cards)
	PAPER.Motion.enter(_equipment_cards, Vector2(0, 14), 0.09)
	PAPER.Motion.enter(_market.get_child(-1), Vector2(0, 18), 0.12)
	_refresh.grab_focus()


func _would_bench(index: int) -> bool:
	var active := flow.player_layout.values()
	if flow.shop.owned.has(index): return index not in active
	if active.size() >= 5: return true
	var roster := RunFlowState.STARTER_ROSTER.characters
	if roster[index].profession != CharacterDefinition.Profession.SPIRIT_MEDIUM: return false
	for fighter: int in active:
		if roster[fighter].profession == CharacterDefinition.Profession.SPIRIT_MEDIUM: return true
	return false


func _buy_label(q: Dictionary) -> String:
	var bench := _would_bench(int(q.index))
	var target: String = RecruitmentShop.GRADES[int(q.target_grade)]
	var verb := "招募" if q.kind == "招募" else "晋升" if q.kind == "晋升" else "替换"
	return ("备战" if bench else "") + verb + (" · S" if target == "S" else "")


func _team_status() -> void:
	var active := flow.player_layout.values()
	_owned.text = "上阵 %d/5    备战 %d" % [active.size(), flow.shop.owned.size() - active.size()]
	for box in _team.get_children():
		var index: int = box.get_meta("party_owner", -1)
		if index < 0: continue
		var face := box.get_child(1) as Button
		var quote := flow.shop.sale_quote(index)
		if not quote.is_empty():
			face.set_meta("sale_action",_offer_sale.bind(index,flow.run_id,flow.visit_id,flow.shop.revision))
			face.set_meta("sale_quote",quote)
		face.set_drag_forwarding(_hero_drag.bind(index,face),gear.can_portrait.bind(index,face),gear.drop_portrait.bind(index,face))
		if index in active: continue
		var tag := box.get_child(-1) as Label
		tag.text = "备战 · " + tag.text
		tag.add_theme_color_override("font_color", GOLD)


func sync() -> void:
	if flow == null or flow.shop == null: return
	var shop := flow.shop
	var supply := PackedStringArray()
	for i in range(shop.max_offer_grade + 1):
		var key: String = RecruitmentShop.GRADES[i]
		supply.append("%s  %d" % [key,shop.rules.prices[key]])
	_rules_label.tooltip_text = "本幕直售    %s\n灰绿 C  ·  蓝紫 B  ·  玫红 A  ·  金色 S\n第二幕开放 B，第三幕开放 A，第三幕第九站后少量直售 S。\n同名同阶可晋升。点击队员查看资料并出售，或拖到商店出售。" % " / ".join(supply)
	_rules_label.mouse_filter = MOUSE_FILTER_PASS
	_rules_label.text = "悬停查看技能    ·    右键固定    ⓘ"
	if flow.workshop != null:
		_rules_label.tooltip_text += "\n最多上阵 5 人，其中通灵师至多 1 人。其余角色可在出战准备时换上。"
		_rules_label.tooltip_text += "\n持有 5 人后，发牌优先不同角色。开放 B 后，未持有角色的 C 牌抽取权重翻倍。"
		_rules_label.tooltip_text += "\n持有 6 人起，上一战未出场角色的同阶 C、B 牌抽取权重翻倍。临时下阵不改变权重。"
		if shop.expanded_supply():
			var benefit := "上一战未出场的角色更易晋升" if shop.owned.size() > 5 else "招募第 6 人后，替补更易晋升"
			_rules_label.text = "优先不同角色    ·    %s    ｜    " % benefit + _rules_label.text
	_heading.text = "幕首商店" if flow.shop_reason == &"entry" else "战后商店" if flow.shop_reason == &"battle" else "旅途商店"
	var act_finished := flow.shop_reason == &"battle" and flow.current_room_type() == &"boss"
	if act_finished: _heading.text = "幕末商店"
	_leave.text = ("进入下一幕" if flow.has_next_act() else "查看结算") if act_finished else "继续旅途"
	if flow.shop_reason == &"map": _leave.text = "返回地图"
	if flow.shop_reason == &"preparation": _leave.text = "返回出战准备"
	_wallet.text = str(shop.gold)
	_wallet.accessibility_name = "剩余 %d 金币" % shop.gold
	_hearts.sync(flow.hearts,flow.difficulty)
	_relics.sync(flow.relic_ids, flow.act.relics_enabled,flow)
	gear.reset(flow)
	_clear(_team)
	_clear(_bag)
	gear.bag(_bag,44,7)
	gear.party(_team)
	_team_status()
	if shop.owned.is_empty():
		_team.size_flags_horizontal = SIZE_EXPAND_FILL
		var welcome := HBoxContainer.new()
		welcome.alignment = BoxContainer.ALIGNMENT_CENTER
		welcome.size_flags_horizontal = SIZE_EXPAND_FILL
		welcome.add_theme_constant_override("separation",16)
		_team.add_child(welcome)
		PAPER.Journal.miniature(welcome,0,132)
		var empty_team := PAPER.label(welcome,"招募第一名角色后，即可分配装备",18,Color("f5e5be"))
		empty_team.size_flags_horizontal = SIZE_SHRINK_CENTER
		empty_team.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_team.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	else:
		_team.size_flags_horizontal = SIZE_FILL
	_clear(_cards)
	_buttons.clear()
	for slot in shop.offers.size():
		var q := shop.quote(slot)
		var box := _box(_cards,true,8)
		var panel: PanelContainer = box.get_parent()
		panel.size_flags_horizontal = SIZE_EXPAND_FILL
		if q.is_empty():
			var empty := PAPER.label(box,"已售出",16,PAPER.IVORY)
			empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			empty.size_flags_vertical = SIZE_EXPAND_FILL
			continue
		var index := int(q.index)
		var grade := int(q.grade)
		var plate := PAPER.Journal.gap(12)
		plate.content_margin_top = 16
		panel.add_theme_stylebox_override("panel", plate)
		PAPER.Quality.apply(panel, grade, PAPER.Quality.Kind.OFFER)
		var def := RunFlowState.STARTER_ROSTER.characters[index]
		var record := {"grade": int(q.target_grade), "route": q.route, "tier": mini(int(q.target_grade),2) if not String(q.route).is_empty() else 0}
		if q.needs_route: record = {"grade":0,"tier":0,"route":""}
		var source := "路线待选" if q.needs_route else "晋升后" if q.kind == "晋升" else "商品"
		var show_info := _recruit_info.bind(index, record, source)
		GUIDE.bind_to(panel, show_info)
		box.add_theme_constant_override("separation",4)
		var face := preload("res://scripts/ui/recruit_banner.gd").new()
		face.tint = PAPER.Quality.HUES[grade].lerp(Color("809188"), 0.38).darkened(0.06)
		face.promotion = q.kind == "晋升"
		face.size_flags_vertical = SIZE_EXPAND_FILL
		face.accessibility_name = "%s · %s 级\n查看属性与技能" % [def.display_name, RecruitmentShop.GRADES[grade]]
		box.add_child(face)
		var art := TextureRect.new()
		PAPER.full(art,face)
		art.offset_top = 0
		art.offset_bottom = 0
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.texture = PAPER.bust(def.definition_id)
		var line := HBoxContainer.new()
		face.add_child(line)
		line.mouse_filter = MOUSE_FILTER_IGNORE
		line.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		line.offset_left = 8
		line.offset_right = -5
		line.offset_top = 4
		line.alignment = BoxContainer.ALIGNMENT_END
		_lock(line,slot in shop.locked,_toggle_lock.bind(slot,shop.revision,flow.run_id)).name = "Lock%d" % slot
		GUIDE.bind_to(face, show_info)
		face.pressed.connect(GUIDE.pin.bind(face))
		PAPER.Motion.button(face)
		var tags := HBoxContainer.new()
		tags.alignment = BoxContainer.ALIGNMENT_CENTER
		box.add_child(tags)
		PAPER.label(tags,def.display_name,19,PAPER.INK)
		PAPER.label(tags,def.profession_name(),15,PAPER.Quality.EDGES[grade]).vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var action := _buy_label(q)
		var buy := _button("", box,request_purchase.bind(slot,shop.revision,flow.run_id))
		CURRENCY.price(buy, q.price, action, 18)
		buy.name = "Buy%d" % slot
		if q.kind == "晋升": PAPER.Journal.action(buy,"ember",17)
		GUIDE.bind_to(buy, show_info)
		buy.accessibility_name = "%s · %s · %s 级 · %d 金币" % [def.display_name, action, RecruitmentShop.GRADES[int(q.target_grade)], q.price]
		buy.disabled = shop.gold < int(q.price)
		_buttons.append(buy)
	_refresh.text = str(shop.refresh_cost())
	_refresh.accessibility_name = "刷新商品，花费 %d 金币" % shop.refresh_cost()
	_refresh.tooltip_text = "刷新未锁定的商品。同次到店每成功刷新一次，下次费用翻倍。"
	_refresh.disabled = shop.gold < shop.refresh_cost() or not shop.has_refresh_candidates() or (shop.owned.is_empty() and shop.gold - shop.refresh_cost() < 15)
	_leave.disabled = not _pending.is_empty() or shop.owned.is_empty()
	_sync_equipment()

func _sync_equipment() -> void:
	_clear(_equipment_cards)
	var shop := flow.shop
	if flow.workshop != null:
		_shop_subtitle.text = "行军工坊   ·   右键或长按查配方   ·   拖回装备栏卸下   ·   双击箱子选散件"
		_shop_subtitle.tooltip_text = "同一人穿两件散件可合成，成装不可拆。每人同款成装限一件。\n点击角色资料右上角或拖到商店出售，返还实付的 70%。"
		_shop_subtitle.mouse_filter = MOUSE_FILTER_PASS
		_shop_subtitle.add_theme_font_size_override("font_size",17)
		var book := _button("合成图谱  ·  %d 件闲置" % shop.equipment.loose_parts().size(),_equipment_cards,_workshop.bind("combine"))
		book.name = "Open_combine"
		PAPER.Journal.action(book,"jade",18)
		book.custom_minimum_size.y = 52
		return
	_shop_subtitle.text = "装备铺"
	for slot in shop.equipment_offers.size():
		var box := _box(_equipment_cards,true,8)
		box.get_parent().size_flags_horizontal = SIZE_EXPAND_FILL
		var def: EquipmentDefinition = shop.equipment.catalog.get(shop.equipment_offers[slot])
		if def == null:
			var sold := PAPER.label(box,"已售出",16,PAPER.IVORY)
			sold.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			sold.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			sold.size_flags_vertical = SIZE_EXPAND_FILL
			continue
		var row := HBoxContainer.new()
		row.size_flags_vertical = SIZE_EXPAND_FILL
		box.add_child(row)
		var badge := PAPER.equipment_badge(def,50)
		badge.tooltip_text = ""
		row.add_child(badge)
		preload("res://scripts/ui/recipe_guide.gd").bind_icon(badge,flow,String(def.id))
		var text := VBoxContainer.new()
		text.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(text)
		PAPER.label(text,def.display_name,17,GOLD).clip_text = true
		var parts := def.describe().get_slice("\n",0).split(" · ")
		var stats := " · ".join(parts.slice(0, 2))
		if parts.size() > 2: stats += "\n" + " · ".join(parts.slice(2))
		var desc := PAPER.label(text,stats,15,PAPER.IVORY)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.max_lines_visible = 2
		desc.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var show_info := GUIDE.equipment_data.bind(def)
		GUIDE.bind_to(box.get_parent(), show_info)
		var actions := HBoxContainer.new()
		box.add_child(actions)
		var buy := _button("",actions,_buy_equipment.bind(slot, shop.revision, flow.run_id))
		CURRENCY.price(buy,def.price,"购买")
		GUIDE.bind_to(buy, show_info)
		buy.disabled = shop.gold < def.price or (shop.owned.is_empty() and shop.gold - def.price < 15)
		_lock(actions,slot in shop.equipment_locked,_lock_equipment.bind(slot,shop.revision,flow.run_id)).name = "EquipmentLock%d" % slot

func _buy_equipment(slot: int, revision: int, run_id: String) -> void:
	if not _pending.is_empty(): return
	var source := _equipment_cards.get_child(slot) as Control if slot >= 0 and slot < _equipment_cards.get_child_count() else null
	var origin := source.get_global_rect().get_center() if source != null else Vector2.ZERO
	if flow.buy_equipment(slot, revision, run_id):
		_notice.text = "装备已放入备战栏"
		var uid: int = flow.shop.equipment.instances.keys().back()
		changed.emit()
		gear.land.call_deferred(uid, origin, flow.shop.equipment.revision)
		PAPER.Motion.accent(_wallet)
	else: _notice.text = flow.shop.last_error
	sync()


func _lock_equipment(slot: int, revision: int, run_id: String) -> void:
	if not _pending.is_empty(): return
	flow.lock_equipment_slot(slot, revision, run_id)
	sync()


func _unhandled_key_input(event: InputEvent) -> void:
	if is_visible_in_tree() and workshop_page.visible and event.is_action_pressed("ui_cancel"):
		_return_market()
		get_viewport().set_input_as_handled()
		return
	if is_visible_in_tree() and _overlay.visible and event.is_action_pressed("ui_cancel"):
		if _pending.is_empty(): _close_panel()
		else: cancel_purchase()
		get_viewport().set_input_as_handled()

func _close_panel() -> void:
	_overlay.hide()
	_market.show()
	_clear(_overlay)
	if is_visible_in_tree(): _leave.grab_focus()

func _promotion(index: int, previous: Dictionary, choosing: bool) -> void:
	_clear(_overlay)
	_leave.disabled = true
	_market.hide()
	_overlay.custom_minimum_size = Vector2(1120,574) if choosing else Vector2(870,534)
	_overlay.show()
	var def := RunFlowState.STARTER_ROSTER.characters[index]
	var old := RecruitmentShop.make_recruit(def,previous,&"before")
	flow.shop.equipment.apply_to(old,index)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",24)
	_overlay.add_child(row)
	var hero := VBoxContainer.new()
	hero.custom_minimum_size.x = 260
	row.add_child(hero)
	var heading := PAPER.label(hero,"晋升路线" if choosing else "晋升完成",28,GOLD)
	heading.custom_minimum_size.y = 58
	PAPER.Journal.title(heading,26)
	var art := PAPER.portrait(hero,def.definition_id,160)
	PAPER.Quality.apply(art, int(previous.grade) + 1, PAPER.Quality.Kind.OFFER)
	art.texture = PAPER.bust(def.definition_id)
	art.size_flags_vertical = SIZE_EXPAND_FILL
	var grade: String = RecruitmentShop.GRADES[int(previous.grade)]
	var next_grade: String = RecruitmentShop.GRADES[int(previous.grade)+1]
	PAPER.label(hero,"%s   →   %s" % [grade, next_grade],32,GOLD)
	PAPER.label(hero,"晋升前  ·  " + old.display_name,17,PAPER.IVORY)
	PAPER.label(hero,"确认后支付 %d 金币" % _pending.price if choosing else "装备与成长记录已保留",16,GOLD)
	var back := _button("取消购买" if choosing else "返回商店",hero,cancel_purchase if choosing else _close_panel)
	back.name = "PromotionBack"
	back.grab_focus()
	for route in (["A","B"] if choosing else [""]):
		var record: Dictionary = {"grade":1,"tier":1,"route":route} if choosing else flow.shop.owned[index]
		if choosing: record.imprints = previous.get("imprints",{}).duplicate()
		var unit := RecruitmentShop.make_recruit(def,record,&"after")
		flow.shop.equipment.apply_to(unit,index)
		var box := _box(row,false,22)
		box.get_parent().size_flags_horizontal = SIZE_EXPAND_FILL
		PAPER.label(box,("路线 %s   ·   " % route if choosing else "晋升后   ·   ") + unit.display_name,22)
		var stats := _delta(old,unit)
		if int(record.grade) == 3: stats = "S 阶强化  ·  技能倍率提升\n" + stats
		PAPER.label(box,stats,16,PAPER.JADE)
		box.add_child(HSeparator.new())
		var detail := RichTextLabel.new()
		detail.size_flags_vertical = SIZE_EXPAND_FILL
		detail.add_theme_color_override("default_color",PAPER.INK)
		detail.add_theme_font_size_override("normal_font_size",16)
		detail.bbcode_enabled = true
		detail.text = GUIDE.SHEET.full(unit)
		box.add_child(detail)
		if choosing:
			var choose := _button("选择 %s · %s" % [route,unit.display_name],box,choose_route.bind(StringName(route)))
			choose.name = "Route" + route
			PAPER.Journal.action(choose,"ember",18)
	PAPER.Motion.enter(_overlay, Vector2(0, 24))

func _delta(before: RunUnit, after: RunUnit) -> String:
	var a := before.get_stats()
	var b := after.get_stats()
	var lines := PackedStringArray()
	var keys := {"max_hp":"生命","speed":"速度","physical_attack":"物攻","magic_attack":"魔攻","physical_defense":"物防","magic_defense":"魔防","critical_rate":"暴击","anti_critical_rate":"抗暴","hit_rate":"命中","evasion_rate":"闪避","block_rate":"格挡","break_rate":"破击"}
	for key in keys:
		if a.get(key) == b.get(key): continue
		var suffix := "%" if String(key).ends_with("_rate") else ""
		var scale_factor := 100 if suffix == "%" else 1
		var previous := roundi(a.get(key) * scale_factor)
		var current := roundi(b.get(key) * scale_factor)
		lines.append("%s    %s%s → %s%s   (%+d%s)" % [keys[key], previous,suffix,current,suffix,current-previous,suffix])
	return "\n".join(lines) if not lines.is_empty() else "基础属性不变"

func request_purchase(slot: int, revision: int, run_id: String) -> void:
	if flow == null or flow.run_id != run_id or flow.shop.revision != revision or not _pending.is_empty(): return
	var proposal := flow.shop.quote(slot)
	if proposal.is_empty(): return
	if proposal.needs_route:
		_pending = proposal
		_pending_run = run_id
		_promotion(proposal.index,flow.shop.owned[proposal.index],true)
		return
	_commit(slot,revision,run_id)

func choose_route(route: StringName) -> void:
	if _pending.is_empty(): return
	var proposal := _pending.duplicate()
	var run_id := _pending_run
	_pending.clear()
	_close_panel()
	_commit(int(proposal.slot), int(proposal.revision), run_id, route)


func cancel_purchase() -> void:
	_pending.clear()
	_close_panel()
	_notice.text = "已取消购买，金币与牌库保持原样。"
	sync()


func _commit(slot: int, revision: int, run_id: String, route: StringName = &"") -> void:
	var proposal := flow.shop.quote(slot)
	var origin := (_cards.get_child(slot) as Control).get_global_rect().get_center() if not proposal.is_empty() else Vector2.ZERO
	var previous: Dictionary = flow.shop.owned.get(proposal.get("index",-1),{}).duplicate(true)
	if flow.buy_character(slot, revision, run_id, route):
		_notice.text = "%s成功  ·  %s" % [proposal.kind, RunFlowState.STARTER_ROSTER.characters[int(proposal.index)].display_name]
		if int(proposal.index) not in flow.player_layout.values():
			_notice.text += "  ·  已在备战，可在出战准备时换上"
			if RunFlowState.STARTER_ROSTER.characters[int(proposal.index)].profession == CharacterDefinition.Profession.SPIRIT_MEDIUM:
				_notice.text += "（通灵师限上阵 1 人）"
		if proposal.kind == "晋升": _promotion(proposal.index,previous,false)
		if int(proposal.target_grade) == 3: _notice.text += "  ·  S 阶属性和技能已强化"
		changed.emit()
		PAPER.Motion.accent(_wallet)
		if proposal.kind != "晋升": _receive_character.call_deferred(int(proposal.index), origin)
	else: _notice.text = flow.shop.last_error
	sync()

func _receive_character(index: int, origin: Vector2) -> void:
	if not is_inside_tree(): return
	await get_tree().process_frame
	if not is_visible_in_tree(): return
	for box in _team.get_children():
		if box.get_meta("party_owner", -1) == index:
			var portrait := box.get_child(1) as Button
			(_team.get_parent() as ScrollContainer).ensure_control_visible(portrait)
			PAPER.Motion.transfer(self, PAPER.bust(RunFlowState.STARTER_ROSTER.characters[index].definition_id), origin, portrait)
			return


func refresh_offers() -> void:
	if not _pending.is_empty(): return
	var refreshed := flow.refresh_shop(flow.shop.revision, flow.run_id)
	if refreshed:
		_notice.text = "商品已刷新。未购买的角色牌仍在牌库中。"
		changed.emit()
	else: _notice.text = flow.shop.last_error
	sync()
	if refreshed:
		PAPER.Motion.accent(_wallet)
		PAPER.Motion.cascade(_cards, flow.shop.locked)
		PAPER.Motion.cascade(_equipment_cards, flow.shop.equipment_locked)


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


func _button(text: String, parent: Node, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 38
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 16)
	parent.add_child(button)
	PAPER.Motion.button(button)
	button.pressed.connect(action)
	return button


