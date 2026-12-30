extends PanelContainer
## Shared shop page and compact preparation recipe sheet.
signal finished
signal updated

const Paper := preload("res://scripts/ui/paper_ui.gd")
const Guide := preload("res://scripts/ui/field_guide.gd")
const Recipes := preload("res://scripts/ui/recipe_guide.gd")
const Book := preload("res://scripts/ui/recipe_book.gd")
const Patterns := preload("res://scripts/skills/workshop_patterns.gd")
const ROSTER := RunFlowState.STARTER_ROSTER
const RUST := Paper.Journal.RUST
const SHORT := {
	"裂甲":"主目标物防 −25%","蚀魔":"主目标魔防 −25%","接力":"队友回气，开大接力",
	"守望":"残血免疫，破盾回气","震荡":"眩晕，后排跟进","续战":"双人治疗，通灵回气",
	"传令":"正后格回气并再动","蓄势":"气势 150，倍率 +0.65","合击":"双重削弱，追击增幅"
}
var flow: RunFlowState
var body := VBoxContainer.new()
var member := -1
var skill := "basic"
var mode := "claim"
var status := ""
var preview: Label
var confirm: Button:
	get:
		# The book replaces its detail column on each preview.
		if mode == "combine": return body.find_child("WorkshopConfirm",true,false) as Button
		return confirm
var pending: Array = []
var selected: Button
var _popup := false
var _uid := -1
var _result := ""
var _source_id := ""
var _parts_preview: HBoxContainer
var _mark_info: Label
var _mark_hint: Label
var _member_strip: ScrollContainer
var _strip_position := 0

func _ready() -> void:
	add_theme_stylebox_override("panel",Paper.Journal.skin("leaf",24))
	size_flags_horizontal = SIZE_SHRINK_CENTER
	size_flags_vertical = SIZE_SHRINK_CENTER
	body.add_theme_constant_override("separation",12)
	add_child(body)
	hide()

func open(value: RunFlowState, action: String, source_uid := -1, compact := false, source_id := "") -> void:
	flow = value
	_popup = compact
	_source_id = source_id
	_uid = source_uid
	_strip_position = 0
	body.custom_minimum_size.x = 925 if compact else clampf(get_viewport_rect().size.x-128,920,1260)
	member = -1
	for index: int in flow.shop.owned:
		if member < 0: member = index
		if flow.shop.owned[index].get("imprints",{}).size() < 2:
			member = index
			break
	skill = _free_skill()
	_tab(action)
	show()
	_focus_back.call_deferred()
	Paper.Motion.enter(body,Vector2(0,8))

func _free_skill() -> String:
	var marks: Dictionary = flow.shop.owned.get(member,{}).get("imprints",{})
	return "ultimate" if marks.has("basic") and not marks.has("ultimate") else "basic"

func _tab(action: String) -> void:
	mode = action
	if action != "combine": _uid = -1
	status = ""
	_result = ""
	_render()

func _row(parent: Node, space := 10) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",space)
	parent.add_child(row)
	return row

func _button(parent: Node, caption: String, action: Callable, active := false) -> Button:
	var b := Button.new()
	b.text = caption
	b.custom_minimum_size = Vector2(110,42)
	parent.add_child(b)
	Paper.Journal.action(b,"jade" if active else "ticket",17)
	Paper.Motion.button(b)
	b.pressed.connect(func():
		if not b.get_meta("gear_held",false): action.call())
	return b

func _text(parent: Node, caption: String, pixels := 17, color := Paper.INK) -> Label:
	var line := Paper.label(parent,caption,pixels,color)
	line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return line

func _clear(parent: Control) -> void:
	for node in parent.get_children():
		parent.remove_child(node)
		node.queue_free()

func _render() -> void:
	if is_instance_valid(_member_strip): _strip_position = _member_strip.scroll_horizontal
	_clear(body)
	pending = []
	selected = null
	var top := _row(body)
	var title := _text(top,"散件装备箱" if mode == "claim" else "装备合成" if _popup else "行军工坊",26,Paper.JADE)
	title.custom_minimum_size = Vector2(220,45)
	Paper.Journal.title(title,24)
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	top.add_child(spacer)
	if not _popup:
		var rewards := flow.workshop
		for pair in [["combine","合成图谱"],["forge","技能锻造  ·  %d" % rewards.stamps]]:
			var b := _button(top,pair[1],_tab.bind(pair[0]),mode==pair[0])
			b.name = "Tab_" + pair[0]
	elif mode == "claim":
		_text(top,"余下 %d 箱" % flow.workshop.supplies,18,RUST)
	elif _uid >= 0 and flow.shop.equipment.instances.get(_uid,{}).get("owner",-1) >= 0:
		_button(top,"卸下装备",_unequip.bind(_uid,flow.run_id,flow.visit_id,flow.shop.equipment.revision)).name = "RecipeUnequip"
	var back := _button(top,"暂不选择" if mode == "claim" else "收起图谱" if _popup else "返回商店",finished.emit)
	back.name = "WorkshopBack"
	# Bind the displayed quote. A delayed signal must not spend a later run's inventory.
	var commit := _commit.bind(mode,flow.run_id,flow.visit_id,flow.shop.revision,flow.shop.equipment.revision)
	if mode == "combine":
		var book := Book.new()
		body.add_child(book)
		book.requested.connect(commit)
		book.team_flow = flow
		book.read_only = not _source_id.is_empty() or flow.workshop == null
		book.setup(flow.shop.equipment,_uid,_popup,status,_result,_source_id)
	elif mode == "claim":
		_parts()
		_footer(commit)
	elif member >= 0:
		_party()
		_marks()
		_footer(commit)
	else:
		_text(body,"招募队员后，可为普攻和大招分别刻印。",20).custom_minimum_size.y = 130
	if is_visible_in_tree(): _focus_back.call_deferred()

func _focus_back() -> void:
	if not is_visible_in_tree(): return
	var back := body.find_child("WorkshopBack",true,false) as Button
	if back != null: back.grab_focus()

func _footer(commit: Callable) -> void:
	body.add_child(HSeparator.new())
	var bottom := _row(body,20)
	var prompt := "选择散件，查看可合成的六件装备。" if mode=="claim" else "点击锻印查看效果。每招一枚，同一锻印最多给两名队员，刻下后无法更换。"
	preview = _text(bottom,status if status else prompt,16,Paper.JADE)
	preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview.size_flags_horizontal = SIZE_EXPAND_FILL
	preview.custom_minimum_size.y = 50
	confirm = _button(bottom,"领取散件" if mode=="claim" else "刻下锻印",func(): commit.call(pending),true)
	Paper.Journal.action(confirm,"ember",18)
	confirm.custom_minimum_size.x = 182
	confirm.name = "WorkshopConfirm"
	confirm.disabled = true

func _tile(parent: Control, key: String, callback: Callable, height: float) -> Button:
	var b := Button.new()
	b.name = "Pick_"+key
	b.custom_minimum_size.y = height
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	b.toggle_mode = true
	b.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	for state in ["normal","hover","pressed","hover_pressed"]:
		var style := Paper.Journal.skin("ticket",5)
		if state == "hover": style.modulate_color = Color("ffe1a9")
		if state in ["pressed","hover_pressed"]: style.modulate_color = Color("bfe7bb")
		b.add_theme_stylebox_override(state,style)
	parent.add_child(b)
	b.pressed.connect(func():
		if b.get_meta("gear_held",false): return
		if is_instance_valid(selected): selected.button_pressed = false
		selected = b
		selected.button_pressed = true
		callback.call())
	return b

func _badge(parent: Control, def: EquipmentDefinition, pixels: int, inspect: bool) -> void:
	var badge := Paper.equipment_badge(def,pixels)
	badge.tooltip_text = ""
	parent.add_child(badge)
	if inspect:
		Recipes.bind_icon(badge,flow,String(def.id))
	else: badge.mouse_filter = MOUSE_FILTER_IGNORE

func _parts() -> void:
	_text(body,"从下方六件散件中挑一件。关闭后箱子仍在备战席，可带到下一幕。右键或长按图标可查看配方。",16,Paper.MUTED)
	var row := _row(body)
	var bag := flow.shop.equipment
	var items := Recipes.stock(bag)
	for id: String in Patterns.PARTS:
		var def: EquipmentDefinition = bag.catalog[id]
		var stock := Recipes.stock_text(items[id])
		var b := _tile(row,id,_pick_part.bind(id),198)
		Recipes.bind_icon(b,flow,id)
		b.accessibility_name = def.display_name + "  " + stock + "  " + def.describe()
		var stack := VBoxContainer.new()
		Paper.full(stack,b)
		stack.alignment = BoxContainer.ALIGNMENT_CENTER
		_badge(stack,def,66,false)
		_text(stack,def.display_name,18,Paper.JADE).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var owned := _text(stack,stock,14,Paper.MUTED if items[id].held.is_empty() else RUST)
		owned.name = "Held_" + id
		owned.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		owned.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var stats := def.describe().get_slice("\n",0)
		if stats.count(" · ") >= 2: stats = stats.get_slice(" · ",0)+" · "+stats.get_slice(" · ",1)+"\n"+stats.get_slice(" · ",2)
		var attrs := _text(stack,stats,15)
		attrs.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		attrs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if Recipes.morale(def):
			_text(stack,"入场气势 +%d" % Recipes.morale(def),15,RUST).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.mouse_entered.connect(_preview_parts.bind(id))
		b.focus_entered.connect(_preview_parts.bind(id))
	_parts_preview = _row(body)
	_parts_preview.custom_minimum_size.y = 93
	_preview_parts(Patterns.PARTS[0])
	_text(body,"首幕前两站和每幕首次精英胜利会随机掉落散件，直接进入备战栏。",15,Paper.MUTED)

func _preview_parts(id: String) -> void:
	if not pending.is_empty() and pending[0] != id: return
	_clear(_parts_preview)
	var bag := flow.shop.equipment
	var items := Recipes.stock(bag)
	for other: String in Patterns.PARTS:
		var name_id := EquipmentInventory.recipe(id,other)
		var result := VBoxContainer.new()
		result.size_flags_horizontal = SIZE_EXPAND_FILL
		result.alignment = BoxContainer.ALIGNMENT_CENTER
		_parts_preview.add_child(result)
		var row := _row(result,7)
		_badge(row,bag.catalog[other],34,true)
		_text(row,"→",16,Paper.MUTED)
		_badge(row,bag.catalog[name_id],47,true)
		var words := _text(row,bag.catalog[name_id].display_name,15,Paper.JADE)
		words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		words.size_flags_horizontal = SIZE_EXPAND_FILL
		var pile: Dictionary = items[other]
		var loc := Recipes.locations(bag,items,id,other)
		var caption := "还需" + String(bag.catalog[other].display_name)
		if not loc.missing: caption = loc.direct
		elif pile.loose: caption = "另有闲置材料，领后可合成"
		elif not pile.held.is_empty(): caption = "领后拖给%s，或先卸下" % pile.held[0]
		var guide := _text(result,caption,14,RUST if loc.held else Paper.MUTED)
		guide.name = "ClaimAdvice_" + name_id
		guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _pick_part(id: String) -> void:
	pending = [id]
	_preview_parts(id)
	confirm.disabled = flow.workshop.supplies < 1
	var def: EquipmentDefinition = flow.shop.equipment.catalog[id]
	preview.text = "已选%s  ·  消耗 1 个散件装备箱%s" % [def.display_name,"，装备入场气势合计上限 +50" if Recipes.morale(def) else ""]
	if confirm.disabled: preview.text = "暂无自选次数。仍可在合成图谱查看全部搭配。"
	var names := Recipes.holders(Recipes.stock(flow.shop.equipment)[id],ROSTER.characters.size())
	if names: preview.text += "  %s已穿%s，可先拖回装备栏。" % [names,def.display_name]

func _unit(index: int) -> RunUnit:
	var unit := RecruitmentShop.make_recruit(ROSTER.characters[index],flow.shop.owned[index],&"forge")
	flow.shop.equipment.apply_to(unit,index)
	return unit

func _party() -> void:
	_member_strip = ScrollContainer.new()
	_member_strip.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_member_strip.custom_minimum_size.y = 76
	_member_strip.follow_focus = true
	body.add_child(_member_strip)
	var portraits := _row(_member_strip,5)
	for index: int in flow.shop.owned:
		var def: CharacterDefinition = ROSTER.characters[index]
		var unit := _unit(index)
		var b := Button.new()
		b.name = "Owner%d" % index
		b.accessibility_name = unit.display_name
		b.custom_minimum_size = Vector2(60,59)
		b.icon = Paper.bust(def.definition_id)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		for state in ["normal","hover","pressed","hover_pressed"]:
			b.add_theme_stylebox_override(state,Paper.Journal.skin("jade" if index == member else "ticket",5))
		portraits.add_child(b)
		b.pressed.connect(func():
			if not b.get_meta("gear_held",false): _pick_owner(index))
		Guide.bind_to(b,Guide.unit_data.bind(unit,"当前技能  ·  含装备",def.definition_id,{},flow.preview_morale(index,unit)))
		Recipes.bind_hold(b)
		if not unit.imprints.is_empty():
			var count := _text(b,"%d/2" % unit.imprints.size(),13,Paper.IVORY)
			count.add_theme_stylebox_override("normal",Paper.small_badge())
			count.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT)
			count.offset_left = -34
			count.offset_top = -20
	_member_strip.set_deferred("scroll_horizontal",_strip_position)
	var current := _unit(member)
	var row := _row(body)
	var info := VBoxContainer.new()
	row.add_child(info)
	info.custom_minimum_size.x = 205
	_text(info,current.display_name,21,Paper.JADE)
	_text(info,"入场气势 %d / %d" % [flow.preview_morale(member,current),Patterns.ultimate_threshold(current)],15,Paper.MUTED)
	for key: String in ["basic","ultimate"]:
		var attack := current.get_basic_skill() if key=="basic" else current.get_ultimate_skill()
		var title: String = ("普攻  ·  " if key=="basic" else "大招  ·  ") + attack.display_name
		if current.imprints.has(key): title += "  【%s】" % current.imprints[key]
		var button := _button(row,title,_pick_skill.bind(key),skill==key)
		button.name = "Skill_" + key
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		Guide.bind_to(button,Guide.unit_data.bind(current,"当前技能  ·  含装备",ROSTER.characters[member].definition_id,{},flow.preview_morale(member,current)))
		Recipes.bind_hold(button)

func _pick_owner(index: int) -> void:
	member = index
	_pick_skill(_free_skill())

func _pick_skill(key: String) -> void:
	skill = key
	status = ""
	_render()

func _marks() -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation",10)
	grid.add_theme_constant_override("v_separation",8)
	body.add_child(grid)
	var unit := _unit(member)
	for mark: String in Patterns.MARKS:
		var b := _tile(grid,mark,_pick_mark.bind(mark),64)
		var row := HBoxContainer.new()
		Paper.full(row,b)
		row.offset_left = 15
		row.offset_right = -15
		row.add_theme_constant_override("separation",10)
		var used := 0
		for record in flow.shop.owned.values():
			if mark in record.get("imprints",{}).values(): used += 1
		var reason := _reason(unit,mark)
		var tint := Paper.JADE if reason.is_empty() else Paper.MUTED
		_text(row,mark,21,tint)
		var summary: String = SHORT.get(mark,mark)
		if reason:
			if mark in ["传令","蓄势"] and skill=="basic": summary = "仅大招  ·  "+summary
			elif unit.imprints.has(skill):
				if unit.imprints[skill] == mark: summary = "已刻印  ·  " + summary
			elif mark in unit.imprints.values(): summary = "另一招已刻此印"
			elif used >= 2: summary = "已有两名队友刻印"
			else: summary = reason
			b.self_modulate = Color("dedbd2")
		var text := _text(row,summary,15,tint)
		text.size_flags_horizontal = SIZE_EXPAND_FILL
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_text(row,"%d/2" % used,14,Paper.MUTED)
		b.accessibility_name = mark+"  "+Patterns.mark_text(mark)
		b.mouse_entered.connect(_show_mark.bind(mark))
		b.focus_entered.connect(_show_mark.bind(mark))
	var details := VBoxContainer.new()
	details.custom_minimum_size.y = 66
	details.add_theme_constant_override("separation",2)
	body.add_child(details)
	_mark_info = _text(details,"",16,Paper.JADE)
	_mark_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mark_hint = _text(details,"",15,RUST)
	_mark_hint.name = "ImprintHint"
	_mark_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_show_mark(unit.imprints.get(skill,Patterns.MARKS.keys()[0]))

func _reason(unit: RunUnit, mark: String) -> String:
	var error := flow.workshop.mark_error(flow.shop.owned,member,skill,mark)
	if not error.is_empty(): return error
	if Patterns.compatible(unit,skill,mark): return ""
	return "只能刻在大招上。" if skill == "basic" and mark in ["传令","蓄势"] else "此招不造成伤害，无法触发。"

func _show_mark(mark: String) -> void:
	if not pending.is_empty() and mark != pending[2]: return
	_mark_info.text = "【%s】 %s" % [mark,Patterns.mark_text(mark)]
	var width := _mark_info.get_theme_font("font").get_string_size(_mark_info.text,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x
	_mark_info.add_theme_font_size_override("font_size",15 if width > body.custom_minimum_size.x else 16)
	_mark_hint.text = _team_hint(mark)

func _position(index: int) -> int:
	var slot: Variant = flow.player_layout.find_key(index)
	return 0 if slot == null else int(slot)

func _ally(index: int) -> String:
	var slot := _position(index)
	return ("%d 号位" % slot if slot else "备战席") + _unit(index).display_name

func _partners(mark: String) -> Array[int]:
	var deployed: Array[int] = []
	var bench: Array[int] = []
	for index: int in flow.shop.owned:
		if index == member or mark not in flow.shop.owned[index].get("imprints",{}).values(): continue
		if _position(index): deployed.append(index)
		else: bench.append(index)
	deployed.append_array(bench)
	return deployed

func _team_hint(mark: String) -> String:
	match mark:
		"传令","震荡": return _rear_hint(mark)
		"蓄势": return _charge_hint()
		"合击": return _combo_hint()
		"裂甲","蚀魔":
			var other := "蚀魔" if mark == "裂甲" else "裂甲"
			var allies := _partners(other)
			if not allies.is_empty():
				return "%s已刻【%s】  ·  让这位队友先命中同一目标，可触发回气并移除 1 层控制保护。" % [_ally(allies[0]),other]
	return preload("res://scripts/ui/team_link_advice.gd").mark(flow,member,mark)

func _rear_hint(mark: String) -> String:
	var slot := _position(member)
	if not slot: return "当前在备战席  ·  上阵后，把要再动的队友放在正后方相邻格。"
	if slot > 6 or not flow.active_formation().is_open(slot + 3):
		return "当前站位没有可用的正后格  ·  调整站位或阵型，给队友留出相邻格。"
	if not flow.player_layout.has(slot + 3):
		return "正后 %d 号位无人  ·  让队友站到这里才能再动，隔一格无效。" % (slot + 3)
	var ally: int = flow.player_layout[slot + 3]
	var receiver := _unit(ally)
	var who := "正后 %d 号位%s" % [slot + 3,receiver.display_name]
	if mark == "震荡": return "%s可跟进  ·  先破甲或蚀魔，再用这招眩晕同一目标。" % who
	var start := flow.preview_morale(ally,receiver)
	var cap := Patterns.ultimate_threshold(receiver)
	var capacity := cap if cap == Patterns.CHARGED_ULTIMATE else receiver.get_resource_profile().morale_capacity
	var gain := mini(50,capacity - start)
	var state := "可补 %d 气" % gain if gain else "气势已满，仍可再动"
	var scope := _scope_hint(receiver,who,start,capacity)
	if scope: return scope
	return "%s  ·  按当前站位估算 %d → %d / %d，%s  ·  含遗物" % [who,start,start + gain,cap,state]

func _scope_hint(unit: RunUnit, setup: String, start: int, cap: int) -> String:
	# Only B01 couples directly to a granted action. R08/R13 need separate battle events.
	if not unit.item_bindings.any(func(binding: SkillBinding):
		return binding.effect.parameters.get("morale_gear","") == "B01"): return ""
	var sent := mini(50,cap - start)
	var gain := mini(25,cap - start - sent)
	if gain <= 0: return ""
	return "%s  ·  入场 %d，差 %d 气  ·  传令 +%d，若首次执行队友授予的再动，判定大招前掠影战靴 +%d → %d / %d（含遗物，未计其他战中效果）" % [
		setup,start,cap-start,sent,gain,start+sent+gain,cap]

func _charge_hint() -> String:
	var unit := _unit(member)
	if not Patterns.compatible(unit,"ultimate","蓄势"): return "当前大招不造成伤害，无法刻下蓄势。"
	# The disposable recruit owns a copy of the marks. Do not change the live quote.
	unit.imprints["ultimate"] = "蓄势"
	var start := flow.preview_morale(member,unit)
	var threshold := Patterns.ultimate_threshold(unit)
	var gap := threshold - start
	var result := "按当前站位入场 %d → %d，差 %d 气（含遗物）" % [start,threshold,gap]
	var senders := _partners("传令")
	if senders.is_empty():
		var example := _scope_hint(unit,"若正前格有传令",start,threshold)
		return example if example else result + "  ·  可在正前格安排传令队友。"
	var front: int = flow.player_layout.get(_position(member) - 3,-1)
	var sender: int = front if front in senders else senders[0]
	var setup := "正前 " + _ally(sender) if sender == front else "站在 " + _ally(sender) + "正后格"
	if not _position(sender): setup = "让" + _ally(sender) + "上阵至正前格"
	var scope := _scope_hint(unit,setup,start,threshold)
	if scope: return scope
	var rest := "仍差 %d 气" % (gap - 50) if gap > 50 else "可补满"
	return "%s  ·  %s，传令后%s" % [result,setup,rest]

func _combo_hint() -> String:
	var armor := _partners("裂甲")
	var magic := _partners("蚀魔")
	var pair := []
	var active := -1
	for a: int in armor:
		for b: int in magic:
			if a == b: continue
			var count := int(_position(a) > 0) + int(_position(b) > 0)
			if count > active:
				active = count
				pair = [a,b]
	if not pair.is_empty():
		var setup := "两人先命中同一目标" if active == 2 else "先让两人上阵并命中同一目标"
		return "锻印分工  ·  %s裂甲，%s蚀魔  ·  %s，再用额外出手或通灵跟进。" % [_ally(pair[0]),_ally(pair[1]),setup]
	if armor.is_empty() and magic.is_empty():
		return "锻印分工  ·  可让两名其他队友分刻裂甲和蚀魔，先命中同一主目标。"
	if not armor.is_empty() and not magic.is_empty():
		return "锻印分工  ·  仅%s兼有裂甲与蚀魔，还需另一名队友分担一种才能触发双人加成。" % _ally(armor[0])
	var first := magic[0] if armor.is_empty() else armor[0]
	var known := "蚀魔" if armor.is_empty() else "裂甲"
	var missing := "裂甲" if armor.is_empty() else "蚀魔"
	return "锻印分工  ·  %s已刻%s，可让另一名队友刻%s，先命中同一主目标。" % [_ally(first),known,missing]

func _pick_mark(mark: String) -> void:
	if skill == "basic" and mark in ["传令","蓄势"] and Patterns.compatible(_unit(member),"ultimate",mark):
		_pick_skill("ultimate")
		selected = body.find_child("Pick_"+mark,true,false)
		selected.button_pressed = true
	var unit := _unit(member)
	var problem := _reason(unit,mark)
	if not problem and flow.workshop.stamps < 1: problem = "暂无锻印。每幕首战胜利或旅途事件可获得。"
	pending = [member,skill,mark]
	_show_mark(mark)
	confirm.disabled = not problem.is_empty()
	preview.text = problem if problem else "%s  ·  %s刻下【%s】，消耗 1 枚锻印。刻下后无法更换。" % [unit.display_name,"普攻" if skill=="basic" else "大招",mark]

func _unequip(uid: int, run: String, visit: int, revision: int) -> void:
	if not is_visible_in_tree() or flow.visit_id != visit or flow.phase not in [&"shopping",&"preparing_battle"]: return
	if flow.move_equipment(uid,-1,-1,revision,run):
		updated.emit()
		finished.emit()

func _commit(params: Array, action: String, run: String, visit: int, rev: int, bag_rev: int) -> void:
	if not is_visible_in_tree() or params.is_empty() or action != mode: return
	if flow.workshop_action(action,params,run,visit,rev,bag_rev):
		if action == "forge":
			status = "已为%s刻下【%s】。" % [ROSTER.characters[member].display_name,params[2]]
			skill = _free_skill()
		else:
			var bag := flow.shop.equipment
			var item: Dictionary = bag.instances[bag.instances.keys().back()]
			_result = item.definition
			_uid = -1
			status = "%s 已放入备战栏。" % bag.catalog[item.definition].display_name
		updated.emit()
		if action == "claim" and _popup:
			finished.emit()
			return
	else:
		status = "物品或队伍已经变化，请重新选择。"
		_uid = -1
	_render()
