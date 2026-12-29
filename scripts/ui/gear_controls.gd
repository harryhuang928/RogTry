extends Node
## One interaction model for inventory, shop and formation. Only RunFlowState commits moves.
signal moved
signal inspected(index: int)
signal hint(message: String)
const Paper := preload("res://scripts/ui/paper_ui.gd")
const GUIDE := preload("res://scripts/ui/field_guide.gd")
var flow: RunFlowState
var selected := -1
var last_owner := -1
var version := -1
var run := ""
var targets: Array[Button] = []

func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel") or not get_parent().is_visible_in_tree(): return
	var viewport := get_viewport()
	var data: Variant = viewport.gui_get_drag_data()
	if data is Dictionary and data.get("gear_source") == get_instance_id():
		viewport.gui_cancel_drag()
	elif selected < 0 or viewport.gui_is_dragging():
		return
	selected = -1
	for b in targets:
		if is_instance_valid(b): b.get_meta("gear_frame").hide()
	hint.emit("已取消装备操作")
	viewport.set_input_as_handled()

func reset(value: RunFlowState) -> void:
	flow = value
	if run != flow.run_id or version != flow.shop.equipment.revision:
		selected = -1
	run = flow.run_id
	version = flow.shop.equipment.revision
	targets.clear()

func at(index: int, slot: int) -> int:
	for uid: int in flow.shop.equipment.instances:
		var item: Dictionary = flow.shop.equipment.instances[uid]
		if item.owner == index and item.slot == slot: return uid
	return -1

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
	return {"title":def.display_name, "caption":def.quality + ("  ·  备战栏" if owner < 0 else "  ·  已穿戴"),
		"body":def.describe(item).replace(" · ","\n").replace("[","[lb]"), "icon":Paper.equipment_icon(def.id),
		"loadout":"拖动转移  ·  点击选择" + ("  ·  右键卸下" if owner >= 0 else "")}

func _activate(b: Button) -> void:
	_click(b.get_meta("gear_uid"), b.get_meta("gear_owner"), b.get_meta("gear_slot"))

func connect_slot(b: Button, uid: int, index: int, slot: int) -> void:
	b.set_meta("gear_owner",index)
	b.set_meta("gear_slot",slot)
	b.set_meta("gear_uid", uid)
	if uid >= 0: GUIDE.bind_to(b, _gear_info.bind(uid,index))
	elif b.has_meta(GUIDE.KEY): b.remove_meta(GUIDE.KEY)
	b.set_drag_forwarding(_drag.bind(b), _can_drop.bind(index, slot), _drop.bind(index, slot))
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
		var uid: int = b.get_meta("gear_uid")
		if uid >= 0: _commit.call_deferred(uid, -1, -1, version, run)

func _click(uid: int, index: int, slot: int) -> void:
	if selected >= 0 and selected != uid and (index >= 0 or uid < 0):
		_commit(selected, index, slot, version, run)
		return
	selected = -1 if selected == uid else uid
	for b in targets:
		if is_instance_valid(b): b.get_meta("gear_frame").visible = selected >= 0 and b.get_meta("gear_uid") == selected
	hint.emit("点击目标格穿戴或替换 · 点击备战空格卸下 · 再点原装备取消" if selected >= 0 else "拖动装备到目标格 · 右键卸下")

func _drag(_pos: Vector2, b: Button) -> Variant:
	var uid: int = b.get_meta("gear_uid")
	if uid < 0 or b.icon == null: return null
	var ghost := TextureRect.new()
	ghost.texture = b.icon
	ghost.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ghost.custom_minimum_size = Vector2(46,46)
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.set_drag_preview(ghost)
	return {"gear_source": get_instance_id(), "uid": uid, "version": version, "run": run}

func _can_drop(_pos: Vector2, data: Variant, index: int, slot: int) -> bool:
	if not data is Dictionary or data.get("gear_source") != get_instance_id() or not data.get("uid") is int: return false
	if data.get("run") != flow.run_id or data.get("version") != flow.shop.equipment.revision: return false
	var item: Dictionary = flow.shop.equipment.instances.get(data.uid, {})
	return not item.is_empty() and (item.owner != index or item.slot != slot)

func _drop(pos: Vector2, data: Variant, index: int, slot: int) -> void:
	if _can_drop(pos, data, index, slot):
		_commit.call_deferred(data.uid, index, slot, data.version, data.run)

func _commit(uid: int, index: int, slot: int, revision: int, source_run: String) -> void:
	if not get_parent().is_visible_in_tree() or flow.shop == null: return
	var previous: int = flow.shop.equipment.instances.get(uid,{}).get("owner",-1)
	var origin := get_viewport().get_mouse_position()
	for b in targets:
		if is_instance_valid(b) and b.is_visible_in_tree() and b.get_meta("gear_uid") == uid:
			origin = b.get_global_rect().get_center()
			if b.is_hovered() or b.has_focus(): break
	if not flow.move_equipment(uid, index, slot, revision, source_run): return
	last_owner = previous if index == -1 else index
	selected = -1
	moved.emit()
	land.call_deferred(uid, origin, flow.shop.equipment.revision)
	hint.emit("已卸下 · 装备回到备战栏" if index < 0 else "已装备到 %s · 第 %d 格" % [RunFlowState.STARTER_ROSTER.characters[index].display_name, slot + 1])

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

func party(parent: Control, pixels: int = 34) -> void:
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
		GUIDE.bind_to(b, GUIDE.unit_data.bind(unit, "%s 级  ·  队伍  ·  含装备" % RecruitmentShop.GRADES[grade], def.definition_id))
		b.pressed.connect(func(): inspected.emit(index))
		var name_tag := Paper.label(box, unit.display_name, 15, Paper.IVORY)
		name_tag.clip_text = true
		name_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

