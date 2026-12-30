extends HBoxContainer
## Shared inspection targets. The backing values are frozen public rules, not projected results.
const GUIDE := preload("res://scripts/ui/field_guide.gd")
const SIGN := preload("res://scripts/ui/threat_insignia.gd")
const INFO := preload("res://scripts/run/threat_breakdown.gd")
const ORDER := preload("res://scripts/run/field_order.gd")
const SHEET := preload("res://scripts/ui/skill_sheet.gd")
const PAPER := preload("res://scripts/ui/paper_ui.gd")
const TERMS := [
	"control_guard","ward","stun","ultimate_seal","healing_block","armor_down","magic_down","max_life","final_damage",
	"extra","followup","revive","resolve_morale","damage_bonus","reduction","overtime","command_lane"
]
var _layout_key := ""
var _order: Dictionary = {}
var _status := ""
var _compact := false

func _init() -> void:
	name = "EnemyEffects"
	alignment = BoxContainer.ALIGNMENT_CENTER
	size_flags_horizontal = SIZE_SHRINK_CENTER
	size_flags_vertical = SIZE_SHRINK_CENTER
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()

func present(fight: EncounterDefinition, compact := false) -> void:
	if fight == null: configure({},[],compact)
	else: configure(fight.order,fight.battle_buffs,compact)

func configure(order: Dictionary, buffs: Array, compact := false) -> void:
	var signature := str([order,buffs,compact])
	if signature == _layout_key: return
	_order = order.duplicate()
	_layout_key = signature
	_compact = compact
	_status = ""
	add_theme_constant_override("separation", 1 if compact else 9)
	for item in get_children():
		remove_child(item)
		item.queue_free()
	if not order.is_empty():
		_add(order.kind,true)
		if not compact and not buffs.is_empty():
			var divider := ColorRect.new()
			divider.color = Color("c99e66")
			divider.custom_minimum_size = Vector2(2,25)
			divider.size_flags_vertical = SIZE_SHRINK_CENTER
			divider.mouse_filter = MOUSE_FILTER_IGNORE
			add_child(divider)
	for id in buffs: _add(String(id),false)
	visible = get_child_count() > 0

func _add(key: String, command: bool) -> void:
	var item := Button.new()
	item.name = ("Order_" if command else "Buff_") + key
	item.accessibility_name = ORDER.NAMES[key] + "令" if command else EncounterBuffCatalog.DATA[StringName(key)][0]
	item.accessibility_description = "悬停查看，右键或确认键固定详情"
	item.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	item.flat = true
	item.custom_minimum_size = Vector2.ONE * (30 if _compact else 46)
	for state in ["normal","pressed","hover","hover_pressed","disabled"]:
		item.add_theme_stylebox_override(state,StyleBoxEmpty.new())
	item.add_theme_stylebox_override("focus",PAPER.outline())
	add_child(item)
	var icon := SIGN.new()
	icon.name = "Insignia"
	item.add_child(icon)
	icon.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	icon.set_mark(key,command)
	item.mouse_entered.connect(func() -> void: icon.modulate = Color(1.22,1.22,1.22))
	item.mouse_exited.connect(func() -> void: icon.modulate = Color.WHITE)
	GUIDE.bind_to(item, _inspect.bind(key,command))
	item.pressed.connect(GUIDE.pin.bind(item))

func update_status(detail: String) -> void:
	if _order.is_empty(): return
	var value := "已解除" if detail.begins_with("号令已解除") else "已暂停" if "号令已暂停" in detail else "生效中"
	if _status == value: return
	_status = value
	get_child(0).modulate = Color.WHITE if value == "生效中" else Color(0.72,0.72,0.72,0.74)
	get_child(0).accessibility_description = value + " · 右键查看详情"

static func _linked(copy: String, terms: Dictionary) -> String:
	for id: String in TERMS:
		var word: String = SHEET.TERMS[id][0]
		if word in copy:
			terms[id] = SHEET.TERMS[id][1]
			copy = copy.replace(word,"[url="+id+"][color=#176681]"+word+"[/color][/url]")
	return copy

func _inspect(key: String, command: bool) -> Dictionary:
	var preview: String
	var full: String
	var title: String
	var caption: String
	if command:
		if _order.is_empty(): return {}
		var lines := INFO.order_lines(_order)
		title = ORDER.NAMES[key] + "令"
		caption = "号令  ·  %s将领  ·  敌%d" % [ORDER.lane_name(_order.slot),_order.slot]
		if not _status.is_empty(): caption += "  ·  " + _status
		preview = "\n".join(lines.slice(0,3))
		full = preview + "\n\n" + "\n".join(lines.slice(3))
	else:
		var data: Array = EncounterBuffCatalog.DATA[StringName(key)]
		title = data[0]
		caption = "敌方词条  ·  仅本场生效"
		preview = String(data[1]).replace("；下方属性已计入","，已计入面板")
		full = preview + "\n\n" + SHEET.title("应对") + "    " + data[2]
	var terms := {}
	var body := _linked(full,terms)
	return {"title":title,"caption":caption,"preview":_linked(preview,terms),"body":body,"terms":terms,
		"insignia":key, "command":command, "loadout":"右键或单击固定  ·  查看完整规则与相关词条"}

static func enemy_card(unit: BattleUnit, fight: EncounterDefinition, guard: int, map_only := false) -> Dictionary:
	var slot := int(String(unit.slot_id))
	var card := SHEET.build(unit)
	card.title = unit.display_name
	card.caption = INFO.fighter_caption(fight,slot,guard)
	card.icon = PAPER.bust(PAPER.battle_role(unit))
	var numbers := INFO.fighter_numbers(unit)
	if not map_only: numbers += "\n入场气势 %d / %d" % [unit.current_morale,unit.ultimate_threshold]
	card.preview = numbers + "\n\n" + card.preview
	card.body = numbers + "\n\n" + card.body
	var modifiers := INFO.modifiers(fight)
	if fight.order.get("slot",0) == slot and not is_equal_approx(float(fight.order.get("health",1.0)),1.0):
		modifiers.append("将领生命 " + INFO.percent(fight.order.health - 1.0))
	if not modifiers.is_empty():
		card.body += "\n\n" + SHEET.title("属性来源") + "\n" + "\n".join(modifiers)
	card.body += "\n面板已计入生命、双攻倍率及固定入场加成。最终增减伤在命中时计算。"
	return card
