extends ColorRect
## Lightweight bridge for the market, the preparation tray and the workshop.
const Paper := preload("res://scripts/ui/paper_ui.gd")
const Guide := preload("res://scripts/ui/field_guide.gd")
const Patterns := preload("res://scripts/skills/workshop_patterns.gd")
const HOLD_TIME := 0.48
var _host: Control
var _run: String
var _flow: RunFlowState
var _visit: int
var _layer: CanvasLayer
var _phase: StringName
var _focus: WeakRef

static func components(id: String) -> Array:
	for i in Patterns.PARTS.size():
		for j in range(i,Patterns.PARTS.size()):
			var a: String = Patterns.PARTS[i]
			var b: String = Patterns.PARTS[j]
			if EquipmentInventory.recipe(a,b) == id: return [a,b]
	return []

static func pair(bag: EquipmentInventory, a: String, b: String, preferred := -1) -> Array:
	var result := []
	var ids := bag.loose_parts()
	if preferred in ids:
		ids.erase(preferred)
		ids.push_front(preferred)
	for part in [a,b]:
		for uid in ids:
			if uid not in result and bag.instances[uid].definition == part:
				result.append(uid)
				break
	return result

static func owner_name(index: int) -> String:
	var roster := RunFlowState.STARTER_ROSTER.characters
	return roster[index].display_name if index >= 0 and index < roster.size() else "队员"

## Display only. Only pair() can supply instance IDs to the combine action.
static func stock(bag: EquipmentInventory) -> Dictionary:
	var result := {}
	for part in Patterns.PARTS: result[part] = {"loose":0,"held":[]}
	for record: Dictionary in bag.instances.values():
		if not result.has(record.definition): continue
		if record.owner < 0: result[record.definition].loose += 1
		else: result[record.definition].held.append(owner_name(record.owner))
	return result

static func holders(item: Dictionary, limit := 2) -> String:
	var names: Array = item.held
	if names.is_empty(): return ""
	var caption := "、".join(names.slice(0,limit))
	return caption if names.size() <= limit else "%s等%d人" % [caption,names.size()]

static func stock_text(item: Dictionary) -> String:
	var caption := "闲置 ×%d" % item.loose
	if not item.held.is_empty(): caption += "  ·  %s已穿" % holders(item)
	return caption

## Allocate the two recipe positions independently, including identical parts.
## A worn item's own card always starts with the specific item being inspected.
static func locations(bag: EquipmentInventory, items: Dictionary, a: String, b: String, owner := -1) -> Dictionary:
	var out := {"slots":[],"missing":0,"held":0,"short":"","hint":"","direct":""}
	var parts := [a,b]
	var piles := {}
	for i in 2:
		var id: String = parts[i]
		if not piles.has(id): piles[id] = items[id].duplicate(true)
		var pile: Dictionary = piles[id]
		var wearer := ""
		if owner >= 0 and i == 0:
			wearer = owner_name(owner)
			pile.held.erase(wearer)
		elif pile.loose:
			pile.loose -= 1
			out.slots.append("备战栏")
			continue
		elif not pile.held.is_empty(): wearer = pile.held.pop_front()
		else:
			out.slots.append("缺少")
			out.missing += 1
			continue
		out.held += 1
		out.slots.append(wearer + "已穿")
		out.short = "拖给" + wearer
		out.direct = "把%s拖给%s" % [bag.catalog[parts[1-i]].display_name,wearer]
		out.hint = "%s，或先卸下%s再合成。" % [out.direct,bag.catalog[id].display_name]
	if out.missing:
		out.short = "缺 %d 件" % out.missing
		out.hint = ""
		out.direct = ""
	elif out.held == 2:
		out.short = "卸下两件"
		out.direct = "分别卸下两件即可合成"
		out.hint = "两件散件都在队员身上，分别拖回装备栏，再回图谱合成。"
	elif out.held == 0:
		out.short = "可合成"
		out.direct = "已有两件，图谱可直接合成"
	return out

static func _icon(id: String) -> String:
	return "[img=23x23]%s[/img]" % Paper.equipment_path(id)

static func morale(def: EquipmentDefinition) -> int:
	return def.entry_morale()

static func equipment_data(def: EquipmentDefinition, record: Dictionary = {}, bag: EquipmentInventory = null) -> Dictionary:
	var id := String(def.id)
	var data := Guide.equipment_data(def)
	var part := id in Patterns.PARTS
	var materials := components(id)
	if not part and materials.is_empty():
		data.body = def.describe(record).replace("[","[lb]")
		return data
	data.caption = def.quality + ("散件" if part else "成装")
	if record.has("owner"): data.caption += "  ·  %s已穿戴" % owner_name(record.owner) if record.owner >= 0 else "  ·  备战栏"
	var lines := PackedStringArray()
	var bonus := morale(def)
	if bonus > 0:
		lines.append("[color=#a84d16]入场气势 +%d[/color]   [font_size=13]装备合计上限 +50[/font_size]" % bonus)
	for line in def.describe(record).split("\n",false):
		if bonus > 0 and line.begins_with("入场气势"): continue
		# Keep the final stat and its value together in the 286 px inspection body.
		if line.length() > 26 and line.count(" · ") >= 2:
			var last := line.rfind(" · ")
			line = line.left(last) + "\n" + line.substr(last+3)
		lines.append(line.replace("[","[lb]"))
	if bag != null:
		var items := stock(bag)
		if part:
			lines.append("[font_size=14]%s[/font_size]" % stock_text(items[id]))
			lines.append("[color=#27644d]可合成方向[/color]")
			for partner: String in Patterns.PARTS:
				var result := EquipmentInventory.recipe(id,partner)
				var loc := locations(bag,items,id,partner,record.get("owner",-1))
				var tint := "#a84d16" if loc.held else "#27644d"
				var action: String = loc.short if not loc.missing else ""
				lines.append("+ %s  →  %s %s  [font_size=14][color=%s]%s[/color][/font_size]" % [
					_icon(partner),_icon(result),bag.catalog[result].display_name,tint,action])
				var names := holders(items[partner],items[partner].held.size())
				if names and partner != id:
					lines.append("[font_size=14]%s已穿%s[/font_size]" % [names,bag.catalog[partner].display_name])
			if record.get("owner",-1) >= 0:
				lines.append("[font_size=14]把另一件拖给持有人，或拖回装备栏。[/font_size]")
			elif items.values().any(func(stack): return not stack.held.is_empty()):
				lines.append("[font_size=14]可拖给持有人，或拖回装备栏再合成。[/font_size]")
		else:
			var a: String = materials[0]
			var b: String = materials[1]
			lines.append("[color=#27644d]合成材料[/color]")
			lines.append("%s %s + %s %s" % [_icon(a),bag.catalog[a].display_name,_icon(b),bag.catalog[b].display_name])
			for key in ([a] if a == b else [a,b]):
				if not items[key].held.is_empty():
					lines.append("[font_size=14]%s已穿%s[/font_size]" % [holders(items[key]),bag.catalog[key].display_name])
	data.body = "\n".join(lines)
	return data

## Track one captured pointer in viewport coordinates. Leaving a button by a few
## pixels, or the button itself animating, must not turn a hold into a click.
class HoldGesture extends Timer:
	enum { IDLE, WAITING, MOVING, CONSUMED }
	const SLOP := 8.0
	var phase := IDLE
	var target: Control
	var action: Callable
	var origin := Vector2.ZERO
	var sequence := 0
	var finger := -1
	var uid := -1
	var deadline := 0

	func _ready() -> void:
		target = get_parent()
		one_shot = true
		ignore_time_scale = true
		wait_time = HOLD_TIME
		set_process_input(false)
		timeout.connect(_hold)
		target.visibility_changed.connect(_cancel)
		target.gui_input.connect(_press)

	func _press(event: InputEvent) -> void:
		if not (event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT)): return
		if not event.pressed: return
		if event is InputEventScreenTouch and event.index != 0: return
		sequence += 1
		phase = WAITING
		finger = event.index if event is InputEventScreenTouch else -1
		origin = target.get_global_transform_with_canvas() * event.position
		uid = target.get_meta("gear_uid",-1)
		target.set_meta("gear_held",false)
		deadline = Time.get_ticks_msec() + int(HOLD_TIME*1000)
		set_process_input(true)
		start()

	func _input(event: InputEvent) -> void:
		if phase == IDLE: return
		if event.is_action_pressed("ui_cancel"):
			_cancel()
			return
		if finger < 0:
			if not event is InputEventMouse: return
			if event is InputEventMouseButton and (event.button_index != MOUSE_BUTTON_LEFT or event.pressed): return
		elif not (event is InputEventScreenDrag or event is InputEventScreenTouch) or event.index != finger:
			return
		if phase == WAITING and origin.distance_to(event.position) > SLOP:
			# Movement can cancel a click before native dragging starts. Check the
			# release position too, in case no intervening motion event was sent.
			stop()
			phase = MOVING
			target.set_meta("gear_held",true)
		if event is InputEventMouseMotion or event is InputEventScreenDrag: return
		if event.canceled: _cancel()
		if phase == WAITING and Time.get_ticks_msec() >= deadline: _hold()
		stop()
		set_process_input(false)
		# Button.pressed runs later in this same event. A second down may even
		# arrive in the same frame, so only clear the matching sequence.
		_finish.call_deferred(sequence)

	func _hold() -> void:
		if phase != WAITING: return
		_cancel()
		if not target.is_visible_in_tree() or get_viewport().gui_is_dragging(): return
		if target.get_meta("gear_uid",-1) != uid: return
		if action.is_valid(): action.call()
		elif target.has_meta(Guide.KEY): Guide.pin(target)

	func _cancel() -> void:
		if phase == IDLE: return
		stop()
		phase = CONSUMED
		target.set_meta("gear_held",true)

	func _finish(id: int) -> void:
		if sequence != id or not is_instance_valid(target): return
		phase = IDLE
		set_process_input(false)
		target.set_meta("gear_held",false)

	func _notification(what: int) -> void:
		if phase == IDLE: return
		if what == NOTIFICATION_DRAG_BEGIN or what == NOTIFICATION_APPLICATION_FOCUS_OUT: _cancel()
		if what == NOTIFICATION_DRAG_END: _finish.call_deferred(sequence)

static func cancel_hold(node: Control) -> void:
	if node.has_meta("recipe_hold"): node.get_meta("recipe_hold")._cancel()

static func can_drag(node: Control) -> bool:
	var hold: HoldGesture = node.get_meta("recipe_hold",null)
	if hold == null: return true
	return hold.phase in [HoldGesture.WAITING,HoldGesture.MOVING] and hold.uid == node.get_meta("gear_uid",-1)

static func bind_hold(node: Control, right_click := true, action := Callable()) -> void:
	if node.has_meta("recipe_hold"):
		node.get_meta("recipe_hold").action = action
		return
	var hold := HoldGesture.new()
	hold.action = action
	node.set_meta("recipe_hold",hold)
	node.add_child(hold)
	if right_click:
		# Reserve the right click for the matching recipes, even on a hover card.
		node.set_meta("recipe_icon",true)
		node.gui_input.connect(func(event: InputEvent):
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
				node.accept_event()
				if event.button_mask & MOUSE_BUTTON_MASK_LEFT or node.get_viewport().gui_is_dragging(): return
				if hold.action.is_valid(): hold.action.call_deferred()
				elif node.has_meta(Guide.KEY): Guide.pin(node))

## Non-inventory icons get a read-only book. It must not spend an encounter
## reward, the contents of an unopened chest or unrelated loose ingredients.
static func bind_icon(node: Control, flow: RunFlowState, id: String) -> void:
	if flow == null or flow.shop == null or not flow.shop.equipment.catalog.has(id): return
	var bag := flow.shop.equipment
	node.mouse_filter = Control.MOUSE_FILTER_STOP
	Guide.bind_to(node, equipment_data.bind(bag.catalog[id],{},bag))
	if id in Patterns.PARTS or id in Patterns.GEAR:
		bind_hold(node,true,_inspect_icon.bind(node,flow,id))
	else:
		bind_hold(node)

static func _inspect_icon(node: Control, flow: RunFlowState, id: String) -> void:
	if not is_instance_valid(node) or not node.is_visible_in_tree() or node.has_node("RecipeLayer"): return
	open(node,flow,-1,Callable(),"combine",id)

static func open(host: Control, flow: RunFlowState, source_uid := -1, refresh := Callable(), mode := "combine", source_id := "") -> Control:
	if flow == null or flow.shop == null or not host.is_inside_tree(): return null
	if mode == "claim" and (flow.workshop == null or flow.workshop.supplies < 1 or flow.phase not in [&"shopping",&"preparing_battle"]): return null
	var overlay = load("res://scripts/ui/recipe_guide.gd").new()
	overlay._show_book(host,flow,source_uid,refresh,mode,source_id)
	return overlay

func _show_book(host: Control, flow: RunFlowState, uid: int, refresh: Callable, mode: String, source_id: String) -> void:
	_host = host
	_run = flow.run_id
	_visit = flow.visit_id
	_flow = flow
	_phase = flow.phase
	var focused := host.get_viewport().gui_get_focus_owner()
	if is_instance_valid(focused): _focus = weakref(focused)
	_layer = CanvasLayer.new()
	_layer.name = "RecipeLayer"
	_layer.layer = 24 if source_id.is_empty() else 26
	host.add_child(_layer)
	_layer.add_child(self)
	name = "PartsBoxPopup" if mode == "claim" else "RecipePopup"
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color("162f35ad")
	theme = Paper.page_theme(null)
	for guide in get_tree().get_nodes_in_group("field_guides"):
		if guide.get_viewport() == get_viewport(): guide.dismiss()
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	center.mouse_filter = MOUSE_FILTER_PASS
	var page = load("res://scripts/ui/workshop_view.gd").new()
	center.add_child(page)
	page.custom_minimum_size = Vector2(1100,525) if mode == "claim" else Vector2(978,582)
	page.finished.connect(close)
	if refresh.is_valid(): page.updated.connect(refresh)
	page.open(flow,mode,uid,true,source_id)

func _process(_delta: float) -> void:
	if not is_instance_valid(_host) or not _host.is_visible_in_tree() or _flow.run_id != _run or _flow.visit_id != _visit or _flow.phase != _phase:
		close()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		close()

func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"): return
	for guide in get_tree().get_nodes_in_group("field_guides"):
		if guide.get_viewport() == get_viewport() and guide.pinned:
			guide.dismiss()
			get_viewport().set_input_as_handled()
			return
	get_viewport().set_input_as_handled()
	close()

func close() -> void:
	if is_instance_valid(_layer) and not _layer.is_queued_for_deletion():
		hide()
		_layer.queue_free()
		if _focus != null:
			var previous := _focus.get_ref() as Control
			if is_instance_valid(previous) and previous.is_visible_in_tree(): previous.grab_focus()
