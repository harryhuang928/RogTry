extends "res://scripts/battle/minimal_battle.gd"
## F6 standalone lab. Normal adventure encounter pools are unchanged.
var catalog := EnemySkillCatalog.new()
var selected_scenario: int = 0
var scenario_picker: OptionButton

func _ready() -> void:
	placements = {2:0,4:5,5:7,6:1,8:6}
	super._ready()
	get_node("Margin/Layout/Header/Title").text = "敌人技能验证"
	scenario_picker = OptionButton.new()
	scenario_picker.custom_minimum_size.x = 260
	for row: Dictionary in catalog.data.scenarios: scenario_picker.add_item(row.name)
	get_node("Margin/Layout/Header").add_child(scenario_picker)
	get_node("Margin/Layout/Header").move_child(scenario_picker, 1)
	scenario_picker.item_selected.connect(select_scenario)
	_refresh()

func select_scenario(index: int) -> void:
	if mode != &"formation": return
	selected_scenario = index
	_preview()

func _create_party(layout: Dictionary, team: StringName) -> Dictionary:
	if team == &"enemy": return catalog.party(selected_scenario)
	return super._create_party(layout,team)

func _refresh() -> void:
	super._refresh()
	if scenario_picker != null: scenario_picker.disabled = mode != &"formation"
	var value := catalog.encounter(selected_scenario)
	for i in range(value.enemy_slots.size()):
		var slot := value.enemy_slots[i]
		var recruit := RunUnit.create(value.enemy_characters[i], &"tooltip")
		_cells[&"enemy"][slot].tooltip_text += "\n" + recruit.describe_build()
	if mode == &"formation": _status.text = value.display_name + " · 悬停敌人查看技能；选择我方角色及晋升后开战"
