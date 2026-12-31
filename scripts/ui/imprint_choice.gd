extends CenterContainer
## Mandatory single-offer intermission shared by battles and events.
signal finished
const P := preload("res://scripts/ui/paper_ui.gd")
const GUIDE := preload("res://scripts/ui/field_guide.gd")
const PATTERNS := preload("res://scripts/skills/workshop_patterns.gd")
var _flow: RunFlowState
var _key := ""
var _panel: PanelContainer
var _summary: Label
var _confirm: Button
var _selected: Array = []
var _group: ButtonGroup

func _ready() -> void:
	name = "ImprintChoice"
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	hide()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("112d2df5"))

func present(flow: RunFlowState) -> void:
	var key := str([flow.run_id,flow.visit_id,flow.shop.revision,flow.shop.equipment.revision,flow.workshop.pending_mark])
	if visible and _key == key: return
	_flow = flow
	_key = key
	_selected = []
	_group = ButtonGroup.new()
	if is_instance_valid(_panel):
		remove_child(_panel)
		_panel.queue_free()
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel",P.Journal.skin("leaf",26))
	add_child(_panel)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 760
	column.add_theme_constant_override("separation",14)
	_panel.add_child(column)
	var mark := flow.workshop.pending_mark
	var heading := P.label(column,"随机锻印   /   " + mark,26,P.JADE)
	P.Journal.title(heading,26)
	var text := P.label(column,PATTERNS.mark_text(mark),18,P.INK)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var instruction := "选择一招刻印后继续。本次锻印无法保留。"
	if flow.workshop.replacing: instruction = "已无可用空位。选择一招替换旧印，旧印将消失。"
	P.label(column,instruction,16,P.Journal.RUST)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = mini(304,flow.shop.owned.size()*74)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	column.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",8)
	scroll.add_child(list)
	var first: Button
	for index: int in flow.shop.owned:
		var def := RunFlowState.STARTER_ROSTER.characters[index]
		var unit := RecruitmentShop.make_recruit(def,flow.shop.owned[index],&"imprint_sheet")
		flow.shop.equipment.apply_to(unit,index)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation",14)
		list.add_child(row)
		var face := P.portrait(row,def.definition_id,64)
		face.custom_minimum_size.x = 76
		face.mouse_filter = MOUSE_FILTER_PASS
		GUIDE.bind_to(face,GUIDE.unit_data.bind(unit,"队员资料",def.definition_id))
		var label := P.label(row,unit.display_name,19,P.INK)
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		for skill: String in ["basic","ultimate"]:
			var b := Button.new()
			var old: String = unit.imprints.get(skill,"")
			b.name = "Imprint_%d_%s" % [index,skill]
			b.disabled = not flow.workshop.accepts(index,skill)
			b.toggle_mode = true
			b.button_group = _group
			var title := "普攻" if skill=="basic" else "大招"
			b.text = title + ("  ·  "+old if old else "  ·  不适用" if b.disabled else "")
			b.custom_minimum_size = Vector2(183,51)
			b.size_flags_vertical = SIZE_SHRINK_CENTER
			row.add_child(b)
			P.Journal.action(b,"jade",17)
			if not b.disabled and first == null: first = b
			b.pressed.connect(_pick.bind(index,skill,title,unit.display_name,old,mark))
	var bottom := HBoxContainer.new()
	column.add_child(bottom)
	_summary = P.label(bottom,"尚未选择技能",17,P.JADE)
	_summary.size_flags_horizontal = SIZE_EXPAND_FILL
	_confirm = Button.new()
	_confirm.name = "ConfirmImprint"
	_confirm.text = "确认刻印"
	_confirm.custom_minimum_size = Vector2(184,51)
	_confirm.disabled = true
	bottom.add_child(_confirm)
	P.Journal.action(_confirm,"ember",19)
	_confirm.pressed.connect(_commit.bind(key,flow.run_id,flow.visit_id,flow.shop.revision,flow.shop.equipment.revision))
	show()
	if first != null: first.grab_focus()
	P.Motion.enter(_panel,Vector2(0,10))

func _pick(index: int, skill: String, title: String, unit: String, old: String, mark: String) -> void:
	_selected = [index,skill,mark]
	_summary.text = unit + "  ·  " + title + "    " + ("【"+old+"】 → " if old else "") + "【"+mark+"】"
	_confirm.disabled = false

func _commit(key: String, run: String, visit: int, revision: int, bag: int) -> void:
	if not visible or key != _key or _selected.is_empty(): return
	if _flow.workshop_action("forge",_selected,run,visit,revision,bag):
		hide()
		finished.emit()
