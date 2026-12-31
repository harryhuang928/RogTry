extends CanvasLayer
## One inspection surface per viewport. It never owns a transaction or drag operation.
const PAPER := preload("res://scripts/ui/paper_ui.gd")
const SHEET := preload("res://scripts/ui/skill_sheet.gd")
const KEY := &"inspection_source"
const WAIT := 0.20
const PAD := 12.0
var card := PanelContainer.new()
var heading: Label
var caption: Label
var icon: TextureRect
var emblem := preload("res://scripts/ui/relic_emblem.gd").new()
var insignia := preload("res://scripts/ui/threat_insignia.gd").new()
var body := RichTextLabel.new()
var note: Label
var hint: Label
var source: Control
var pinned := false
var _waiting: Control
var _elapsed := 0.0
var _terms := {}
var _keyboard := false
var _data := {}
var _key := ""
var _active_key := ""
var _anchor := Rect2()
var _suppress: Control
var _suppressed_key := ""
var sale_button := Button.new()

static func bind_to(node: Control, provider: Callable) -> void:
	node.set_meta(KEY, provider)
	node.tooltip_text = ""

static func pin(node: Control) -> void:
	for guide in node.get_tree().get_nodes_in_group("field_guides"):
		if guide.get_viewport() == node.get_viewport():
			guide._open(node)
			if guide.card.visible: guide._set_pinned(true)
			return

static func unit_data(unit, context: String, role: StringName, live := {}, estimate := -1) -> Dictionary:
	var sheet := SHEET.build(unit, live.get("spirit", false))
	var stats: UnitStats = unit.get_stats()
	var health := str(stats.max_hp) if live.is_empty() else "%d / %d" % [live.hp, live.max_hp]
	var line := "生命 %s    速度 %d    物攻 %d    魔攻 %d" % [health, stats.speed, stats.physical_attack, stats.magic_attack]
	var extra := "物防 %d    魔防 %d" % [stats.physical_defense,stats.magic_defense]
	if not live.is_empty():
		line = "生命 %s    气势 %d / %d" % [health,live.energy, live.cap]
		if live.threshold > 0: line += "    积魂 %d / %d" % [live.souls, live.threshold]
		if live.status != "": line += "\n" + live.status.replace("[","[lb]")
		extra = "速度 %d    物攻 %d    魔攻 %d\n" % [stats.speed, stats.physical_attack, stats.magic_attack] + extra
	if live.is_empty() and unit is BattleUnit:
		line += "\n入场气势 %d/%d" % [unit.current_morale,unit.ultimate_threshold]
	if live.is_empty() and unit is RunUnit:
		const Patterns := preload("res://scripts/skills/workshop_patterns.gd")
		var cap := Patterns.ultimate_threshold(unit)
		var initial := Patterns.initial_morale(unit) if estimate < 0 else estimate
		var condition := "满气可开大" if initial >= cap else "还差 %d 气" % (cap-initial)
		line += "\n气势 %d/%d  ·  装备 +%d  ·  %s（%s）" % [initial,cap,unit.entry_morale_bonus,condition,"含遗物" if estimate >= 0 else "未计入场效果"]
	sheet.preview = line + "\n\n" + sheet.preview
	sheet.body = line + "\n" + extra + "\n\n" + sheet.body
	sheet.title = live.get("name", unit.display_name)
	sheet.caption = context
	sheet.icon = PAPER.bust(role)
	return sheet

static func equipment_data(def: EquipmentDefinition) -> Dictionary:
	return {"title":def.display_name, "caption":"%s    ·    %d 金币" % [def.quality,def.price],
		"icon":PAPER.equipment_icon(def.id), "body":def.describe().replace(" · ","\n").replace("[","[lb]")}

func _ready() -> void:
	name = "FieldGuide"
	add_to_group("field_guides")
	var popup := get_viewport() as PopupPanel
	if popup != null: popup.popup_hide.connect(dismiss)
	layer = 32
	add_child(card)
	card.name = "InspectionCard"
	card.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	card.theme = PAPER.page_theme(null)
	card.add_theme_stylebox_override("panel", PAPER.extra_style("reward_panel", 25))
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 8)
	card.add_child(stack)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	stack.add_child(header)
	icon = TextureRect.new()
	icon.name = "ProfessionPortrait"
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.custom_minimum_size = Vector2(66, 56)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	header.add_child(icon)
	emblem.mini = true
	emblem.custom_minimum_size = Vector2(54,54)
	header.add_child(emblem)
	insignia.custom_minimum_size = Vector2(54,54)
	header.add_child(insignia)
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(names)
	heading = PAPER.label(names,"",22,PAPER.INK)
	caption = PAPER.label(names,"",14,PAPER.JADE)
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sale_button.name = "SellCharacter"
	sale_button.hide()
	sale_button.custom_minimum_size = Vector2(108,40)
	sale_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	PAPER.Journal.action(sale_button,"ember",16)
	header.add_child(sale_button)
	sale_button.pressed.connect(func():
		var action: Callable = source.get_meta("sale_action",Callable()) if is_instance_valid(source) else Callable()
		dismiss()
		if action.is_valid(): action.call())
	var line := ColorRect.new()
	line.color = Color("b7b9a8")
	line.custom_minimum_size.y = 1
	stack.add_child(line)
	body.bbcode_enabled = true
	body.add_theme_font_size_override("normal_font_size",16)
	body.add_theme_color_override("default_color",PAPER.INK)
	body.add_theme_constant_override("line_separation", 3)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.meta_hover_started.connect(_explain)
	body.meta_clicked.connect(_explain)
	stack.add_child(body)
	note = PAPER.label(stack,"",14,Color("295c58"))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var box := StyleBoxFlat.new()
	box.bg_color = Color("dee6d8")
	box.set_content_margin_all(8)
	box.set_corner_radius_all(6)
	note.add_theme_stylebox_override("normal",box)
	hint = PAPER.label(stack,"",13,PAPER.MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for c in card.find_children("*","Control",true,false):
		if c != body.get_v_scroll_bar(): c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.hide()

func _explain(term: Variant) -> void:
	if not _terms.has(term): return
	note.text = SHEET.TERMS[term][0] + "    " + _terms[term]
	note.show()
	_fit()

func dismiss() -> void:
	card.hide()
	sale_button.hide()
	source = null
	_waiting = null
	_elapsed = 0
	pinned = false
	_active_key = ""
	_data = {}

func _set_pinned(value: bool) -> void:
	pinned = value
	sale_button.visible = value and is_instance_valid(source) and source.has_meta("sale_action")
	if sale_button.visible:
		var quote: Dictionary = source.get_meta("sale_quote")
		sale_button.disabled = not quote.allowed
		sale_button.text = "出售  +%d" % quote.refund
		sale_button.tooltip_text = "返还实付的 70%" if quote.allowed else "队伍至少保留一名角色"
	var filter := Control.MOUSE_FILTER_STOP if value else Control.MOUSE_FILTER_IGNORE
	card.mouse_filter = filter
	body.mouse_filter = filter
	body.get_v_scroll_bar().mouse_filter = filter
	if value:
		if _data.has("preview"): body.text = _data.body
		hint.text = "悬停蓝色词条查看解释    ·    Esc 收起" if not _terms.is_empty() else "已固定    ·    Esc 收起"
	elif _data.has("relic"):
		hint.text = "单击、长按或右键固定"
	elif _data.has("loadout"):
		hint.text = _data.loadout
	elif _data.get("medium",false):
		hint.text = "右键固定  ·  查看双形态与积魂规则"
	elif _data.has("preview"):
		hint.text = "右键固定  ·  查看完整属性与词条" if not _terms.is_empty() else "右键固定  ·  查看完整属性"
	else: hint.text = "右键固定"
	if value and not _terms.is_empty(): _explain(_terms.keys()[0])
	if value: _fit.call_deferred()

func _open(node: Control, animate := true) -> void:
	var provider: Callable = node.get_meta(KEY)
	if not provider.is_valid(): return
	var data: Dictionary = provider.call()
	if data.is_empty():
		dismiss()
		return
	source = node
	_active_key = _key
	_data = data
	_anchor = data.get("anchor",node.get_global_rect())
	heading.text = data.title
	caption.text = data.get("caption","")
	icon.texture = data.get("icon")
	icon.visible = icon.texture != null
	emblem.visible = data.has("relic")
	insignia.visible = data.has("insignia")
	if insignia.visible: insignia.set_mark(data.insignia,data.command)
	if emblem.visible:
		emblem.relic = data.relic
		emblem.queue_redraw()
	body.text = data.get("preview", data.body)
	body.scroll_to_line(0)
	note.hide()
	_terms = data.get("terms",{})
	_set_pinned(false)
	card.show()
	if _terms.size() == 1 and "[url=" + _terms.keys()[0] + "]" in body.text: _explain(_terms.keys()[0])
	_fit()
	_fit.call_deferred()
	if animate: PAPER.Motion.enter(card, Vector2(0, 5))

func _fit() -> void:
	if not card.visible: return
	var bounds := get_viewport().get_visible_rect().size
	var w := minf(bounds.x - 2*PAD, 448.0 if _data.has("terms") else 336.0)
	card.custom_minimum_size.x = w
	body.size.x = w - 50
	caption.size.x = w - (128 if icon.visible or emblem.visible or insignia.visible else 50)
	note.size.x = w - 50
	var h := 50 + 4 * 8 + 1 + maxf(56,heading.get_minimum_size().y + caption.get_minimum_size().y + 4) + hint.get_minimum_size().y
	if note.visible: h += maxf(note.get_minimum_size().y,82 if _terms.size() > 1 else 0)
	h += maxf(body.get_content_height() + 9, 34)
	card.size = Vector2(w, minf(h,bounds.y - 2*PAD))
	var right := _anchor.end.x + 10
	var left := _anchor.position.x - card.size.x - 10
	var x := right if right + card.size.x <= bounds.x - PAD else left
	var y := _anchor.get_center().y - card.size.y * 0.45
	if _data.get("below",false) or x < PAD:
		x = _anchor.position.x
		y = _anchor.end.y + 9 if _anchor.get_center().y < bounds.y * 0.5 else _anchor.position.y - card.size.y - 9
	card.position = Vector2(x,y).clamp(Vector2.ONE * PAD, (bounds - card.size - Vector2.ONE*PAD).max(Vector2.ONE*PAD)).round()

func _candidate() -> Control:
	var view := get_viewport()
	var node := view.gui_get_focus_owner() if _keyboard else view.gui_get_hovered_control()
	while is_instance_valid(node):
		if not node.is_visible_in_tree(): return null
		if node.has_meta("gear_preview"): return null
		if node.has_meta(KEY): return node
		if node is BaseButton or node is ScrollBar: break
		node = node.get_parent_control()
	return null

func _process(delta: float) -> void:
	var view := get_viewport()
	if view.gui_is_dragging() or view.gui_get_focus_owner() is LineEdit and _keyboard:
		dismiss()
		return
	if card.visible and (not is_instance_valid(source) or not source.is_visible_in_tree() or not source.has_meta(KEY)):
		dismiss()
	if pinned: return
	var node := _candidate()
	_key = ""
	if node != null and node.has_method("inspection_key"):
		_key = node.inspection_key()
		if _key == "": node = null
	if node != _suppress or _key != _suppressed_key: _suppress = null
	if node == null or _suppress != null:
		if card.visible or _elapsed > 0: dismiss()
		return
	if node == source and _active_key == _key:
		if _data.has("frame") and not is_same(_data.frame, node.inspection_frame(_key)):
			_open(node, false)
		return
	if _waiting != node or _key != _active_key:
		dismiss()
		_active_key = _key
		_waiting = node
	_elapsed += delta
	if _elapsed >= WAIT: _open(node)

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion: _keyboard = false
	if event is InputEventKey and event.pressed:
		if event.is_action_pressed("ui_cancel") and card.visible:
			var locked := pinned
			_suppress = source
			_suppressed_key = _active_key
			dismiss()
			if locked: get_viewport().set_input_as_handled()
			return
		if event.keycode in [KEY_TAB,KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT]:
			_keyboard = true
			if pinned: dismiss()
	if not event is InputEventMouseButton or not event.pressed: return
	_keyboard = false
	if pinned and card.get_global_rect().has_point(event.position): return
	if event.button_index == MOUSE_BUTTON_RIGHT:
		var node := _candidate()
		if node != null and node.has_method("inspection_key"):
			_key = node.inspection_key()
			if _key == "": node = null
		if node != null and (node.has_meta("gear_uid") or node.has_meta("recipe_icon")): return
		if node != null and not get_viewport().gui_is_dragging():
			if node == source and pinned and _key == _active_key:
				_suppress = source
				_suppressed_key = _active_key
				dismiss()
			else:
				_open(node)
				if card.visible: _set_pinned(true)
			get_viewport().set_input_as_handled()
			return
	if event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT,MOUSE_BUTTON_MIDDLE]:
		_suppress = source
		_suppressed_key = _active_key
		dismiss()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready(): dismiss()
