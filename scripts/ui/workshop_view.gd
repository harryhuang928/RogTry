extends PanelContainer
## Shared shop page and compact preparation recipe sheet.
signal finished
signal updated

const Paper := preload("res://scripts/ui/paper_ui.gd")
const Guide := preload("res://scripts/ui/field_guide.gd")
const Recipes := preload("res://scripts/ui/recipe_guide.gd")
const Book := preload("res://scripts/ui/recipe_book.gd")
const Patterns := preload("res://scripts/skills/workshop_patterns.gd")
const RUST := Paper.Journal.RUST
var flow: RunFlowState
var body := VBoxContainer.new()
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

func _ready() -> void:
	add_theme_stylebox_override("panel",Paper.Journal.skin("leaf",24))
	size_flags_horizontal = SIZE_SHRINK_CENTER
	size_flags_vertical = SIZE_SHRINK_CENTER
	body.add_theme_constant_override("separation",12)
	add_child(body)
	hide()

func open(value: RunFlowState, action: String, source_uid := -1, compact := false, source_id := "") -> void:
	if action not in ["claim","combine"]: return
	flow = value
	_popup = compact
	_source_id = source_id
	_uid = source_uid
	body.custom_minimum_size.x = 925 if compact else clampf(get_viewport_rect().size.x-128,920,1260)
	_tab(action)
	show()
	_focus_back.call_deferred()
	Paper.Motion.enter(body,Vector2(0,8))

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
	if mode == "claim":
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
		book.read_only = not _source_id.is_empty() or flow.workshop == null
		book.setup(flow.shop.equipment,_uid,_popup,status,_result,_source_id)
	elif mode == "claim":
		_parts()
		_footer(commit)
	if is_visible_in_tree(): _focus_back.call_deferred()

func _focus_back() -> void:
	if not is_visible_in_tree(): return
	var back := body.find_child("WorkshopBack",true,false) as Button
	if back != null: back.grab_focus()

func _footer(commit: Callable) -> void:
	body.add_child(HSeparator.new())
	var bottom := _row(body,20)
	var prompt := "选择一件散件。"
	preview = _text(bottom,status if status else prompt,16,Paper.JADE)
	preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview.size_flags_horizontal = SIZE_EXPAND_FILL
	preview.custom_minimum_size.y = 50
	confirm = _button(bottom,"领取散件",func(): commit.call(pending),true)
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
	_text(body,"首幕前两站和每幕首次通过精英关会随机掉落散件，直接进入备战栏。",15,Paper.MUTED)

func _preview_parts(id: String) -> void:
	if not pending.is_empty() and pending[0] != id: return
	_clear(_parts_preview)
	var bag := flow.shop.equipment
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

func _pick_part(id: String) -> void:
	pending = [id]
	_preview_parts(id)
	confirm.disabled = flow.workshop.supplies < 1
	var def: EquipmentDefinition = flow.shop.equipment.catalog[id]
	preview.text = "已选%s  ·  消耗 1 个散件装备箱%s" % [def.display_name,"，装备入场气势合计上限 +50" if Recipes.morale(def) else ""]
	if confirm.disabled: preview.text = "暂无自选次数。"

func _unequip(uid: int, run: String, visit: int, revision: int) -> void:
	if not is_visible_in_tree() or flow.visit_id != visit or flow.phase not in [&"shopping",&"preparing_battle"]: return
	if flow.move_equipment(uid,-1,-1,revision,run):
		updated.emit()
		finished.emit()

func _commit(params: Array, action: String, run: String, visit: int, rev: int, bag_rev: int) -> void:
	if not is_visible_in_tree() or params.is_empty() or action != mode: return
	if flow.workshop_action(action,params,run,visit,rev,bag_rev):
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
