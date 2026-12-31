extends Node
## One interaction model for inventory, shop and formation. Only RunFlowState commits moves.
signal moved
signal selecting
signal inspected(index: int)
signal hint(message: String)
signal claim_box
const Paper := preload("res://scripts/ui/paper_ui.gd")
const GUIDE := preload("res://scripts/ui/field_guide.gd")
const Recipes := preload("res://scripts/ui/recipe_guide.gd")
const Patterns := preload("res://scripts/skills/workshop_patterns.gd")
var flow: RunFlowState
var selected := -1
var last_owner := -1
var version := -1
var run := ""
var targets: Array[Button] = []
var visit := -1
var _preview := preload("res://scripts/ui/gear_preview.gd").new()
var _anchor: Control
var _point := Vector2.ZERO
var _highlight := Panel.new()
var _dragging := -1
var _guide: Control

func _ready() -> void:
	get_parent().visibility_changed.connect(func():
		if not get_parent().is_visible_in_tree(): cancel_selection())
	var layer := CanvasLayer.new()
	layer.layer = 25
	add_child(layer)
	layer.add_child(_highlight)
	_highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var outline := Paper.outline(Color("ffe88a"))
	outline.bg_color = Color("ffda651c")
	outline.set_border_width_all(2)
	outline.set_corner_radius_all(7)
	_highlight.add_theme_stylebox_override("panel",outline)
	_highlight.hide()
	layer.add_child(_preview)
	set_process(false)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		if _dragging >= 0 and get_viewport().gui_is_dragging(): get_viewport().gui_cancel_drag()
		cancel_selection()
	if what == NOTIFICATION_DRAG_END and _dragging >= 0:
		_dragging = -1
		_clear_preview()
		set_process(selected >= 0)

func _clear_preview() -> void:
	if is_instance_valid(_anchor): _anchor.remove_meta("gear_preview")
	_anchor = null
	_preview.hide()
	_highlight.hide()

func _process(_delta: float) -> void:
	var uid := _dragging if _dragging >= 0 else selected
	if uid < 0 or flow == null or not get_parent().is_visible_in_tree() or flow.shop == null or flow.phase not in [&"shopping",&"preparing_battle"]:
		cancel_selection()
		set_process(false)
		return
	var view := get_viewport()
	var control := view.gui_get_hovered_control()
	if _dragging >= 0:
		# Godot reports the source as hovered on some backends during drag.
		# The actual receiver is supplied by _can_drop on the hovered control.
		if is_instance_valid(_anchor) and _anchor.get_global_rect().has_point(_point):
			_preview.present(flow,_anchor.get_meta("gear_preview"),_point,false)
			return
		_clear_preview()
		return
	while control != null and not control.has_meta("gear_receiver"):
		control = control.get_parent_control()
	if control == null or control.get_meta("gear_receiver") != get_instance_id():
		_clear_preview()
		return
	var owner: int = control.get_meta("gear_owner")
	var slot: int = control.get_meta("gear_slot",-2)
	if slot == -2:
		slot = flow.shop.equipment.quick_slot(uid,owner,flow.workshop != null)
		if slot < 0:
			_clear_preview()
			return
	_show_plan(control,_plan(uid,owner,slot,control.get_meta("gear_uid",-1)),true)

func _show_plan(node: Control, plan: Dictionary, clicking: bool) -> void:
	if _anchor != node or plan.is_empty(): _clear_preview()
	if plan.is_empty() or node == null: return
	_anchor = node
	node.set_meta("gear_preview",plan)
	# Keep the cursor anchor for drag cancellation. Mark where the item will
	# actually land, even if the player aimed at a different slot or portrait.
	var destination := node.get_global_rect()
	if plan.partner >= 0 and plan.owner >= 0:
		var closest := INF
		for b: Button in targets:
			if not is_instance_valid(b) or not b.is_visible_in_tree() or b.get_meta("gear_uid") != plan.partner: continue
			var bounds := b.get_global_rect()
			var distance := bounds.get_center().distance_squared_to(node.get_global_rect().get_center())
			if distance < closest:
				destination = bounds
				closest = distance
	_highlight.position = destination.position
	_highlight.size = destination.size
	_highlight.show()
	_preview.present(flow,plan,_point,clicking)

func _plan(uid: int, index: int, slot: int, target := -1) -> Dictionary:
	if flow.run_id != run or flow.visit_id != visit: return {}
	var plan := flow.shop.equipment.move_plan(uid,index,slot,flow.shop.owned,version,flow.workshop != null,target)
	if plan.is_empty():
		var conflict := flow.shop.equipment.conflict_for_move(uid,index,slot,flow.workshop != null)
		if conflict != "": hint.emit(conflict)
	return plan

func open_recipes(uid := -1) -> void:
	if is_instance_valid(_guide) or flow == null or flow.shop == null: return
	cancel_selection()
	_guide = Recipes.open(get_parent(),flow,uid,func(): moved.emit())

func open_box() -> void:
	if is_instance_valid(_guide) or flow == null or flow.workshop == null: return
	cancel_selection()
	_guide = Recipes.open(get_parent(),flow,-1,func(): moved.emit(),"claim")

func cancel_selection() -> void:
	selected = -1
	_clear_preview()
	for b in targets:
		if is_instance_valid(b): b.get_meta("gear_frame").hide()
	set_process(_dragging >= 0)

func _input(event: InputEvent) -> void:
	if event is InputEventMouse: _point = event.position
	if not event.is_action_pressed("ui_cancel") or not get_parent().is_visible_in_tree(): return
	var viewport := get_viewport()
	var data: Variant = viewport.gui_get_drag_data()
	if data is Dictionary and data.get("gear_source") == get_instance_id():
		viewport.gui_cancel_drag()
	elif selected < 0 or viewport.gui_is_dragging():
		return
	cancel_selection()
	hint.emit("已取消装备操作")
	viewport.set_input_as_handled()

func reset(value: RunFlowState) -> void:
	flow = value
	if run != flow.run_id or visit != flow.visit_id or version != flow.shop.equipment.revision:
		cancel_selection()
		for b: Button in targets:
			if is_instance_valid(b): Recipes.cancel_hold(b)
	visit = flow.visit_id
	run = flow.run_id
	version = flow.shop.equipment.revision
	targets.clear()
	set_process(selected >= 0 or _dragging >= 0)

func at(index: int, slot: int) -> int:
	return flow.shop.equipment.at(index,slot)

func tile(parent: Node, uid: int, index: int, slot: int, pixels: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(pixels, pixels)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", pixels - 6)
	var grade := -1
	b.tooltip_text = "拖到这里卸下" if index < 0 else "装备槽 %d · 拖入或先选装备再点击" % (slot + 1)
	if uid >= 0:
		var item: Dictionary = flow.shop.equipment.instances[uid]
		var def: EquipmentDefinition = flow.shop.equipment.catalog[item.definition]
		grade = Paper.Quality.tier(def.quality)
		b.icon = Paper.equipment_icon(def.id)
		b.accessibility_name = def.display_name + " · " + def.quality
	for state in ["normal","hover","pressed","hover_pressed","disabled"]:
		b.add_theme_stylebox_override(state, Paper.Quality.plate(grade, 3, 4) if grade >= 0 else Paper.Journal.skin("well" if pixels > 28 else "hole", 2))
	Paper.Quality.apply(b, grade)
	parent.add_child(b)
	connect_slot(b, uid, index, slot)
	return b

func _gear_info(uid: int, owner: int) -> Dictionary:
	var item: Dictionary = flow.shop.equipment.instances.get(uid,{})
	if item.is_empty(): return {}
	var def: EquipmentDefinition = flow.shop.equipment.catalog[item.definition]
	var data := Recipes.equipment_data(def,item,flow.shop.equipment) if flow.workshop != null else GUIDE.equipment_data(def)
	if flow.workshop == null:
		data.body = def.describe(item).replace(" · ","\n").replace("[","[lb]")
		data.caption = def.quality + ("  ·  备战栏" if owner < 0 else "  ·  已穿戴")
	data.loadout = "拖动或点选  ·  右键或长按查配方" if _has_recipe(uid) else "拖动或点选  ·  右键或长按查看详情"
	if owner >= 0: data.loadout += "  ·  拖回卸下"
	return data

func _activate(b: Button) -> void:
	if b.get_meta("gear_held",false): return
	_click(b.get_meta("gear_uid"), b.get_meta("gear_owner"), b.get_meta("gear_slot"))

func _inspect_slot(b: Button) -> void:
	if selected >= 0: hint.emit("已取消装备操作")
	cancel_selection()
	var uid: int = b.get_meta("gear_uid",-1)
	if uid >= 0 and _has_recipe(uid): open_recipes(uid)
	elif b.has_meta(GUIDE.KEY): GUIDE.pin(b)

func _has_recipe(uid: int) -> bool:
	var id: String = flow.shop.equipment.instances.get(uid,{}).get("definition","")
	return id in Patterns.PARTS or id in Patterns.GEAR

func connect_slot(b: Button, uid: int, index: int, slot: int) -> void:
	if b.has_meta("gear_receiver") and (uid != b.get_meta("gear_uid",-1) or index != b.get_meta("gear_owner",-2) or slot != b.get_meta("gear_slot",-2)):
		Recipes.cancel_hold(b)
	b.set_meta("gear_owner",index)
	b.set_meta("gear_receiver",get_instance_id())
	Recipes.bind_hold(b,false,_inspect_slot.bind(b))
	b.set_meta("gear_slot",slot)
	b.set_meta("gear_uid", uid)
	if uid >= 0: GUIDE.bind_to(b, _gear_info.bind(uid,index))
	elif b.has_meta(GUIDE.KEY): b.remove_meta(GUIDE.KEY)
	b.set_drag_forwarding(_drag.bind(b), _can_drop.bind(index,slot,uid,b), _drop.bind(index,slot,uid,b))
	if not b.has_meta("gear_frame"):
		b.pressed.connect(_activate.bind(b))
		Paper.Motion.button(b)
		var frame := Panel.new()
		Paper.full(frame, b)
		var outline := Paper.outline(Color("fff9db"))
		outline.set_corner_radius_all(5 if b.custom_minimum_size.x < 36 else 9)
		outline.set_border_width_all(1)
		outline.bg_color = Color("ffeed02e")
		frame.add_theme_stylebox_override("panel", outline)
		b.set_meta("gear_frame", frame)
		b.mouse_entered.connect(func(): frame.show())
		b.mouse_exited.connect(func(): frame.visible = selected >= 0 and selected == b.get_meta("gear_uid"))
		b.gui_input.connect(_right_click.bind(b))
	b.get_meta("gear_frame").visible = selected >= 0 and uid == selected
	targets.append(b)

func _right_click(event: InputEvent, b: Button) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT or get_viewport().gui_is_dragging():
			Recipes.cancel_hold(b)
			b.accept_event()
			return
		var uid: int = b.get_meta("gear_uid")
		if uid < 0: return
		b.accept_event()
		if _has_recipe(uid): open_recipes.call_deferred(uid)
		elif b.has_meta(GUIDE.KEY): GUIDE.pin(b)

func _click(uid: int, index: int, slot: int) -> void:
	if selected >= 0 and selected != uid:
		if not _plan(selected,index,slot,uid).is_empty():
			_commit(selected,index,slot,version,run,uid,visit)
			return
		if flow.shop.equipment.conflict_for_move(selected,index,slot,flow.workshop != null) != "": return
	selected = -1 if selected == uid else uid
	if selected >= 0: selecting.emit()
	_clear_preview()
	set_process(selected >= 0)
	for b in targets:
		if is_instance_valid(b): b.get_meta("gear_frame").visible = selected >= 0 and b.get_meta("gear_uid") == selected
	var prompt := "点头像穿戴 · 点装备格替换 · 点备战空格卸下"
	if flow.workshop != null and flow.shop.equipment.is_part(selected): prompt = "点另一件散件合成 · 同一角色穿第二件自动合成 · Esc 取消"
	hint.emit(prompt if selected >= 0 else "拖到头像穿戴 · 拖回装备栏卸下")

func bind_portrait(node: Control, index: int) -> void:
	node.set_meta("gear_owner",index)
	node.set_meta("gear_receiver",get_instance_id())

func click_portrait(index: int) -> bool:
	if selected < 0 or index < 0: return false
	var slot := flow.shop.equipment.quick_slot(selected,index,flow.workshop != null)
	if slot < 0:
		hint.emit("该角色已穿戴这件装备" if flow.shop.equipment.instances.get(selected,{}).get("owner",-1) == index else "装备已满 · 请点选要替换的格子")
	else: _commit(selected,index,slot,version,run,-1,visit)
	return true

func can_portrait(pos: Vector2, data: Variant, index: int, node: Control) -> bool:
	if not _valid(data) or index < 0: return false
	var slot := flow.shop.equipment.quick_slot(data.uid,index,flow.workshop != null)
	if slot < 0:
		_clear_preview()
		if flow.shop.equipment.instances[data.uid].owner != index: hint.emit("装备已满 · 请拖到指定格替换")
		return false
	return _can_drop(pos,data,index,slot,-1,node)

func drop_portrait(pos: Vector2, data: Variant, index: int, node: Control) -> void:
	if not can_portrait(pos,data,index,node): return
	var slot := flow.shop.equipment.quick_slot(data.uid,index,flow.workshop != null)
	_drop(pos,data,index,slot,-1,node)

func _drag(_pos: Vector2, b: Button) -> Variant:
	var uid: int = b.get_meta("gear_uid")
	if uid < 0 or b.icon == null or not Recipes.can_drag(b): return null
	cancel_selection()
	_dragging = uid
	selecting.emit()
	set_process(true)
	var ghost := TextureRect.new()
	ghost.texture = b.icon
	ghost.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ghost.custom_minimum_size = Vector2(46,46)
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	Paper.drag_centered(b,ghost)
	return {"gear_source": get_instance_id(), "uid": uid, "version": version, "run": run, "visit":visit}

func _valid(data: Variant) -> bool:
	if not data is Dictionary or data.get("gear_source") != get_instance_id() or not data.get("uid") is int: return false
	if flow.shop == null or flow.phase not in [&"shopping",&"preparing_battle"]: return false
	if data.get("run") != flow.run_id or data.get("visit") != flow.visit_id or data.get("version") != flow.shop.equipment.revision: return false
	return flow.shop.equipment.instances.has(data.uid)

func _can_drop(_pos: Vector2, data: Variant, index: int, slot: int, uid := -1, node: Control = null) -> bool:
	if not _valid(data): return false
	var plan := _plan(data.uid,index,slot,uid)
	_show_plan(node,plan,false)
	return not plan.is_empty()

func _drop(pos: Vector2, data: Variant, index: int, slot: int, uid := -1, node: Control = null) -> void:
	if _can_drop(pos,data,index,slot,uid,node):
		_commit.call_deferred(data.uid,index,slot,data.version,data.run,uid,data.visit)

func _commit(uid: int, index: int, slot: int, revision: int, source_run: String, target := -1, source_visit := -1) -> void:
	if not get_parent().is_visible_in_tree() or flow.shop == null or flow.phase not in [&"shopping",&"preparing_battle"]: return
	if source_visit >= 0 and source_visit != flow.visit_id: return
	var plan := _plan(uid,index,slot,target)
	if plan.is_empty(): return
	var previous: int = flow.shop.equipment.instances.get(uid,{}).get("owner",-1)
	var origin := get_viewport().get_mouse_position()
	for b in targets:
		if is_instance_valid(b) and b.is_visible_in_tree() and b.get_meta("gear_uid") == uid:
			origin = b.get_global_rect().get_center()
			if b.is_hovered() or b.has_focus(): break
	if not flow.move_equipment(uid,index,slot,revision,source_run,target): return
	last_owner = previous if index == -1 else index
	cancel_selection()
	moved.emit()
	land.call_deferred(plan.result,origin,flow.shop.equipment.revision)
	var dest := "备战栏" if index < 0 else "%s · 第 %d 格" % [RunFlowState.STARTER_ROSTER.characters[index].display_name,plan.slot+1]
	if plan.partner >= 0: hint.emit("合成 %s  →  %s" % [flow.shop.equipment.catalog[plan.definition].display_name,dest])
	else: hint.emit("已卸下 · 装备回到备战栏" if index < 0 else "已装备到 " + dest)

func land(uid: int, origin: Vector2, revision: int) -> void:
	if not is_inside_tree(): return
	await get_tree().process_frame
	if version != revision or not is_inside_tree(): return
	var host := get_parent() as Control
	if host == null or not host.is_visible_in_tree(): return
	var destination: Button
	for b in targets:
		if not is_instance_valid(b) or not b.is_visible_in_tree() or b.get_meta("gear_uid") != uid: continue
		if destination == null or b.size.x > destination.size.x: destination = b
	if destination == null: return
	var ancestor := destination.get_parent()
	while ancestor != null and ancestor != host:
		if ancestor is ScrollContainer: ancestor.ensure_control_visible(destination)
		ancestor = ancestor.get_parent()
	Paper.Motion.transfer(host, destination.icon, origin, destination)

func bag(parent: Control, pixels: int, minimum: int) -> void:
	parent.set_drag_forwarding(Callable(), _can_drop.bind(-1,-1), _drop.bind(-1,-1))
	var count := 0
	for uid: int in flow.shop.equipment.instances:
		if flow.shop.equipment.instances[uid].owner != -1: continue
		tile(parent, uid, -1, -1, pixels)
		count += 1
	for i in maxi(1, minimum-count): tile(parent, -1, -1, -1, pixels)

func _box_input(event: InputEvent, button: Button) -> void:
	var double_tap: bool = (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.double_click and event.pressed) or (event is InputEventScreenTouch and event.double_tap and event.pressed)
	if double_tap or (event is InputEventKey and event.is_action_pressed("ui_accept")):
		button.accept_event()
		if claim_box.get_connections().is_empty(): open_box()
		else: claim_box.emit()

func box_tile(parent: Control, compact := true) -> void:
	var stack := parent.get_node_or_null("BenchSupply") as VBoxContainer
	var amount: int = flow.workshop.supplies if flow != null and flow.workshop != null else 0
	if amount <= 0:
		if stack != null: stack.hide()
		return
	var help := "散件装备箱 ×%d\n双击打开，自选一件散件。可稍后再选，跨幕保留。" % amount
	if stack != null:
		stack.show()
		var existing := stack.get_node("PartsBox") as Button
		existing.tooltip_text = help
		existing.accessibility_name = help
		(existing.get_node("BoxCount") as Label).text = "×%d" % amount
		return
	stack = VBoxContainer.new()
	stack.name = "BenchSupply"
	stack.add_theme_constant_override("separation",2)
	parent.add_child(stack)
	parent.move_child(stack,0)
	var box := Button.new()
	box.name = "PartsBox"
	stack.add_child(box)
	box.custom_minimum_size = Vector2(0,78) if compact else Vector2(103,94)
	box.expand_icon = true
	box.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.icon = preload("res://art/ui/paper/parts_box.svg")
	box.add_theme_constant_override("icon_max_width",75)
	for state in ["normal","hover","pressed","hover_pressed"]:
		box.add_theme_stylebox_override(state, Paper.Journal.skin("well",5))
	box.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	box.tooltip_text = help
	box.accessibility_name = box.tooltip_text
	box.gui_input.connect(_box_input.bind(box))
	Paper.Motion.button(box)
	var count := Paper.label(box,"×%d" % amount,17,Color("fff0b5"))
	count.name = "BoxCount"
	count.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	count.offset_left = -54
	count.offset_top = -27
	count.offset_right = -6
	count.add_theme_constant_override("outline_size",5)
	count.add_theme_color_override("font_outline_color",Color("452818"))
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_tag := Paper.label(stack,"双击开箱",15,Color("ffe097"))
	name_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func imprint_badge(parent: Control, index: int) -> void:
	var badge := parent.get_node_or_null("ImprintCount") as Label
	if flow == null or flow.workshop == null or index not in flow.shop.owned:
		if badge != null: badge.hide()
		return
	if badge == null:
		badge = Paper.label(parent,"",13,Color("fff0bc"))
		badge.name = "ImprintCount"
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		badge.offset_left = -39
		badge.offset_right = -4
		badge.offset_top = 3
		badge.offset_bottom = 22
		var plate := StyleBoxFlat.new()
		plate.set_corner_radius_all(5)
		badge.add_theme_stylebox_override("normal",plate)
	var quantity: int = flow.shop.owned[index].get("imprints",{}).size()
	badge.text = "印 %d" % quantity
	badge.accessibility_name = "已刻锻印 %d 枚，最多两枚" % quantity
	var background := badge.get_theme_stylebox("normal") as StyleBoxFlat
	background.bg_color = Color("9f4021") if quantity > 0 else Color("294c46db")
	badge.show()

func party(parent: Control, pixels: int = 34) -> void:
	box_tile(parent,false)
	var ordered: Array = flow.shop.owned.keys()
	ordered.sort_custom(func(a, b): return flow.player_layout.values().has(a) and not flow.player_layout.values().has(b))
	for index: int in ordered:
		var box := VBoxContainer.new()
		box.set_meta("party_owner", index)
		box.add_theme_constant_override("separation", 3)
		parent.add_child(box)
		var slots := HBoxContainer.new()
		box.add_child(slots)
		for i in 3: tile(slots, at(index, i), index, i, pixels)
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 58)
		b.clip_text = true
		for state in ["normal","hover","pressed","hover_pressed","disabled"]:
			b.add_theme_stylebox_override(state,Paper.Journal.gap())
		var grade: int = flow.shop.owned[index].grade
		Paper.Quality.apply(b, grade, Paper.Quality.Kind.PORTRAIT)
		Paper.Motion.button(b)
		box.add_child(b)
		var def := RunFlowState.STARTER_ROSTER.characters[index]
		var face := TextureRect.new()
		Paper.full(face,b)
		face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		face.texture = Paper.bust(def.definition_id)
		face.offset_top = 7
		face.offset_bottom = -3
		var unit := RecruitmentShop.make_recruit(def,flow.shop.owned[index],&"team_card")
		flow.shop.equipment.apply_to(unit, index)
		b.accessibility_name = "%s · %s 级" % [unit.display_name, RecruitmentShop.GRADES[grade]]
		GUIDE.bind_to(b, GUIDE.unit_data.bind(unit, "%s 级  ·  队伍  ·  含装备" % RecruitmentShop.GRADES[grade], def.definition_id,{},flow.preview_morale(index,unit)))
		bind_portrait(b,index)
		b.set_drag_forwarding(Callable(),can_portrait.bind(index,b),drop_portrait.bind(index,b))
		b.pressed.connect(func():
			if not click_portrait(index): inspected.emit(index))
		if flow.workshop != null:
			imprint_badge(b,index)
			var initial := flow.preview_morale(index,unit)
			var threshold := Patterns.ultimate_threshold(unit)
			var tag := Paper.label(b,"%d/%d" % [initial,threshold],13,Color("ffe097") if initial >= threshold else Paper.IVORY)
			tag.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
			tag.offset_left = -66
			tag.offset_right = -5
			tag.offset_top = -19
			tag.offset_bottom = -1
			tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tag.add_theme_constant_override("outline_size",5)
			tag.add_theme_color_override("font_outline_color",Color("183631"))
		var name_tag := Paper.label(box, unit.display_name, 15, Paper.IVORY)
		name_tag.clip_text = true
		name_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

