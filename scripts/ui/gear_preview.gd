extends PanelContainer
## This floating card is a projection of the same plan consumed by EquipmentInventory.move.
const Paper := preload("res://scripts/ui/paper_ui.gd")
const Patterns := preload("res://scripts/skills/workshop_patterns.gd")
var title: Label
var stats: Label
var outcome: Label
var ingredients: HBoxContainer
var icons: Array[TextureRect] = []
var _key := ""

func _ready() -> void:
	name = "EquipmentMovePreview"
	theme = Paper.page_theme(null)
	add_theme_stylebox_override("panel",Paper.extra_style("reward_panel",19))
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 311
	box.add_theme_constant_override("separation",5)
	add_child(box)
	title = Paper.label(box,"",19,Paper.JADE)
	ingredients = HBoxContainer.new()
	ingredients.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(ingredients)
	for i in 3:
		if i != 0: Paper.label(ingredients,"  +  " if i == 1 else "   →   ",20,Paper.MUTED).vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2.ONE * (48 if i == 2 else 38)
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ingredients.add_child(icon)
		icons.append(icon)
	stats = Paper.label(box,"",15,Paper.INK)
	outcome = Paper.label(box,"",15,Color("9e411c"))
	for line: Label in [title,stats,outcome]:
		line.size.x = box.custom_minimum_size.x
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for node: Control in find_children("*","Control",true,false): node.mouse_filter = MOUSE_FILTER_IGNORE
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()

func _delta(flow: RunFlowState, owner: int, plan: Dictionary) -> String:
	var bag := flow.shop.equipment
	var definition := RunFlowState.STARTER_ROSTER.characters[owner]
	var unit := RecruitmentShop.make_recruit(definition,flow.shop.owned[owner],&"item_preview")
	var cap := Patterns.ultimate_threshold(unit)
	unit.entry_morale_bonus = bag.morale_bonus(owner)
	var before := flow.preview_morale(owner,unit)
	var total := bag.morale_bonus(owner,plan)
	unit.entry_morale_bonus = total
	var after := flow.preview_morale(owner,unit)
	var label := "%s  %d → %d/%d" % [unit.display_name,before,after,cap]
	label += "  满气" if after >= cap else "  差 %d" % (cap-after)
	if total > EquipmentDefinition.MAX_ENTRY_BONUS: label += "  溢出 %d" % (total-EquipmentDefinition.MAX_ENTRY_BONUS)
	return label

func present(flow: RunFlowState, plan: Dictionary, point: Vector2, clicking: bool) -> void:
	var key := "%s:%s:%s:%s:%s" % [flow.run_id,flow.shop.revision,flow.shop.equipment.revision,[plan,flow.player_layout,flow.relic_ids],clicking]
	if key != _key:
		_key = key
		_render(flow,plan,clicking)
	show()
	reset_size()
	var screen := get_viewport_rect().size
	var x := point.x + 45.0 if point.x + 55.0 + size.x <= screen.x else point.x - size.x - 26.0
	position = Vector2(x,point.y - size.y * 0.57).clamp(Vector2.ONE*10,screen-size-Vector2.ONE*10).round()

func _render(flow: RunFlowState, plan: Dictionary, clicking: bool) -> void:
	var bag := flow.shop.equipment
	var def: EquipmentDefinition = bag.catalog[plan.definition]
	var action := "点击" if clicking else "松开"
	var fusing: bool = plan.partner >= 0
	var owner: int = plan.owner
	var destination := "备战栏" if owner < 0 else "%s 第 %d 格" % [RunFlowState.STARTER_ROSTER.characters[owner].display_name,plan.slot+1]
	ingredients.visible = fusing
	if fusing:
		icons[0].texture = Paper.equipment_icon(bag.instances[plan.uid].definition)
		icons[1].texture = Paper.equipment_icon(bag.instances[plan.partner].definition)
		icons[2].texture = Paper.equipment_icon(def.id)
		title.text = action + "合成  ·  " + def.display_name
	else:
		title.text = action + ("替换" if plan.replaced >= 0 else "卸下" if owner < 0 else "穿戴") + "  ·  " + def.display_name
	stats.text = def.describe({} if fusing else bag.instances[plan.uid])
	if fusing:
		destination += "　自动合成，成装不可拆" if owner >= 0 else "　成装不可拆"
	var lines := PackedStringArray([destination])
	if plan.replaced >= 0:
		lines.append(bag.catalog[bag.instances[plan.replaced].definition].display_name + " 将回到备战栏")
	var previous: int = bag.instances[plan.uid].owner
	if previous >= 0 and previous != owner: lines.append(_delta(flow,previous,plan))
	if owner >= 0: lines.append(_delta(flow,owner,plan))
	if owner >= 0 or previous >= 0:
		lines.append("含遗物 · 上阵时计入队友开局效果")
	var support := preload("res://scripts/ui/team_link_advice.gd").wear(flow,def.id,owner)
	if support: lines.append(support)
	outcome.text = "\n".join(lines)
