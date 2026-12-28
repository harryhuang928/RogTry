extends Control

@export var roster: CharacterRoster

@onready var _list: ItemList = %CharacterList
@onready var _title: Label = %CharacterTitle
@onready var _base_values: Label = %BaseValues
@onready var _battle_values: Label = %BattleValues
@onready var _skills: Label = %SkillValues
@onready var _status: Label = %Status

var _party: Array[BattleUnit] = []
var _selected := 0
var _entry_number := 0


func _ready() -> void:
	if roster == null or not roster.validation_errors().is_empty():
		_status.text = "角色列表无效，请检查资源配置。"
		return
	for character: CharacterDefinition in roster.characters:
		_list.add_item("%s  ·  %s" % [character.display_name, character.profession_name()])
	_list.select(0)
	_rebuild_entry()


func _rebuild_entry() -> void:
	_entry_number += 1
	_party.clear()
	for index: int in range(roster.characters.size()):
		var character := roster.characters[index]
		var individual := RunUnit.create(character, StringName("run_%s" % character.definition_id))
		_party.append(BattleUnit.create_from_run(
			individual, StringName("entry_%d_%s" % [_entry_number, character.definition_id]),
			&"ally", StringName("slot_%d" % index)
		))
	if not BattleEntrySetup.apply(_party):
		_status.text = "入场配置失败。"
		return
	_refresh()
	_status.text = "角色库入场预览：勇者令同队全体生命上限 +10000；此视图不限制上阵人数，实战仍为五个格位。"


func _on_selected(index: int) -> void:
	_selected = index
	_refresh()


func _refresh() -> void:
	var character := roster.characters[_selected]
	var unit := _party[_selected]
	var recruit := RunUnit.create(character, &"library_preview")
	_title.text = "%s  /  %s" % [character.display_name, character.profession_name()]
	_base_values.text = _format_stats(character.base_stats)
	_battle_values.text = "当前生命  %d / %d\n%s" % [
		unit.current_hp, unit.get_stats().max_hp, _format_stats(unit.get_stats()),
	]
	var basic := unit.prepare_basic_attack()
	var ultimate := unit.prepare_ultimate_attack()
	var channel := "物理" if basic.damage_type == AttackPayload.DamageType.PHYSICAL else "魔法"
	_skills.text = "被动：%s\n普攻：%s，当前基数 %.1f（%s）\n大招：%s" % [
		character.entry_passives[0].description, recruit.get_basic_skill().summary(),
		basic.base_power, channel, recruit.get_ultimate_skill().summary(),
	]
	if ultimate.deals_damage:
		var ultimate_channel := "物理" if ultimate.damage_type == AttackPayload.DamageType.PHYSICAL else "魔法"
		_skills.text += " 当前基数 %.1f（%s）" % [ultimate.base_power, ultimate_channel]
	if character.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM:
		var soul_text := {&"action": "出手+1，额外再+1", &"targets": "攻击每目标+1，每次最多3", &"control": "有效眩晕含被保护抵消+2", &"immunity": "免疫消耗+2，每次最多6"}
		_skills.text += "\n通灵：己阵首次死亡+1魂，%s；每满%d魂消耗%d魂，净化、恢复满血并立刻出手，可重复。\n通灵普攻：%s 通灵大招：%s" % [
			soul_text[recruit.get_soul_mode()],
			character.spirit_threshold, character.spirit_threshold,
			recruit.get_spirit_basic_skill().summary(), recruit.get_spirit_ultimate_skill().summary()]
	_skills.tooltip_text = recruit.describe_build()
	if character.hero_skill != null:
		_skills.text += "\n英雄技：%s" % character.hero_skill.description
	else:
		_skills.text += "\n本角色无英雄技；当前受同队勇者的生命加成影响。"


func _format_stats(stats: UnitStats) -> String:
	return "生命上限  %d\n物攻 / 魔攻  %d / %d\n物防 / 魔防  %d / %d\n速度  %d\n命中  %.1f%%\n暴击 / 抗暴  %.1f%% / %.1f%%\n破击 / 格挡  %.1f%% / %.1f%%\n闪避  %.1f%%" % [
		stats.max_hp, stats.physical_attack, stats.magic_attack,
		stats.physical_defense, stats.magic_defense, stats.speed, stats.hit_rate * 100.0,
		stats.critical_rate * 100.0, stats.anti_critical_rate * 100.0,
		stats.break_rate * 100.0, stats.block_rate * 100.0, stats.evasion_rate * 100.0,
	]
