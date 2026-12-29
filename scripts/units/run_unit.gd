class_name RunUnit
extends RefCounted
## Layer 2: one recruited individual. Definition values are snapshotted.

var run_unit_id: StringName:
	get:
		return _run_unit_id
var definition_id: StringName:
	get:
		return _definition_id
var display_name: String:
	get:
		return _build.get("name", _display_name)
var profession: CharacterDefinition.Profession:
	get:
		return _profession
var spirit_threshold: int:
	get:
		return int(_build.get("spirit_threshold", _spirit_threshold))
var spirit_display_name: String:
	get:
		return _build.get("spirit_name", _spirit_display_name)

var _run_unit_id: StringName
var _definition_id: StringName
var _display_name: String
var _base_stats: UnitStats
var _resource_profile: UnitResourceProfile
var _profession: CharacterDefinition.Profession
var _basic_skill: AttackSkillDefinition
var _ultimate_skill: AttackSkillDefinition
var _entry_passives: Array[EntryEffectDefinition] = []
var _hero_skill: EntryEffectDefinition
var _passive_skills: Array[PassiveSkillDefinition] = []
var _spirit_threshold: int
var _spirit_display_name: String
var _spirit_basic_skill: AttackSkillDefinition
var _spirit_ultimate_skill: AttackSkillDefinition
var _upgrades := StatModifierCollection.new()
var _profile: UnitBuildProfile
var _build: Dictionary = {}
var imprints: Dictionary = {}
var item_bindings: Array[SkillBinding] = []
var entry_morale_bonus: int = 0
var promotion_route: StringName = &""
var promotion_tier: int = 0
## Set only on disposable encounter recruits, never player ownership.
var encounter_buffs: Array[StringName] = []
var field_order: Dictionary = {}

func promote(route: StringName) -> bool:
	if _profile == null or route not in [&"A", &"B"] or promotion_tier >= 2:
		return false
	if not _profile.data.has(String(route)) or (promotion_tier > 0 and promotion_route != route):
		return false
	promotion_route = route
	promotion_tier += 1
	_build = _profile.configuration(route, promotion_tier)
	return true

func get_bindings() -> Array[SkillBinding]:
	var result: Array[SkillBinding] = []
	for id: String in _build.get("bindings", {}):
		result.append(SkillBinding.from_data(id, _build.bindings[id]))
	# Flatten at the compatibility boundary only. Skill-local bindings retain filters.
	for pair in [[get_basic_skill(), "basic", "normal"], [get_ultimate_skill(), "ultimate", "normal"],
		[get_spirit_basic_skill(), "basic", "spirit"], [get_spirit_ultimate_skill(), "ultimate", "spirit"]]:
		if pair[0] == null: continue
		for binding in pair[0].bindings:
			var owned: SkillBinding = binding.copy()
			owned.skill_filter = StringName(pair[1])
			owned.form_filter = StringName(pair[2])
			result.append(owned)
	for passive in _passive_skills: result.append_array(passive.copy_bindings())
	for skill: String in imprints:
		result.append(preload("res://scripts/skills/workshop_patterns.gd").imprint(skill,imprints[skill]))
	for bonus in item_bindings: result.append(bonus.copy())
	return result

func get_soul_mode() -> StringName:
	return StringName(_build.get("soul", "action"))

func get_first_death_souls() -> int:
	return int(_build.get("first_death_souls", 1))

func get_soul_chain_cap() -> int:
	return int(_build.get("soul_chain_cap", 4))

func describe_souls() -> String:
	return soul_description(get_soul_mode(), get_soul_chain_cap(), get_first_death_souls(), spirit_threshold)

static func soul_description(mode: StringName, chain_cap: int, death_souls: int, threshold: int) -> String:
	var modes := {&"action": "出手+1，额外再+1", &"chain": "本链每名角色首次出手+1，之后逐次加1，每次最多%d魂" % chain_cap,
		&"targets": "攻击每目标+1，每次最多3", &"control": "有效控制（含被保护抵消）+2", &"immunity": "实际免疫消耗+2，每次最多6"}
	return "通灵积魂：%s；己阵每位角色首次死亡+%d。每%d魂解控/解禁疗、满血变身并立刻出手。" % [
		modes.get(mode, ""), death_souls, threshold]

func promotion_name(route: StringName) -> String:
	if _profile == null or not _profile.data.has(String(route)): return "无晋升"
	return _profile.configuration(route, mini(2, promotion_tier + 1)).get("name", String(route))

func describe_build() -> String:
	var lines: PackedStringArray = [display_name,
		"普攻：" + get_basic_skill().summary(), "大招：" + get_ultimate_skill().summary()]
	for passive in _entry_passives: lines.insert(1, passive.description)
	if profession == CharacterDefinition.Profession.SPIRIT_MEDIUM:
		lines.append("通灵普攻：" + get_spirit_basic_skill().summary())
		lines.append("通灵大招：" + get_spirit_ultimate_skill().summary())
		lines.append(describe_souls())
	if get_hero_skill() != null: lines.append("英雄技：[友方全体]生命上限+%d，满血开战" % int(get_hero_skill().amount))
	for binding: SkillBinding in get_bindings():
		var text := binding.describe()
		if not text.is_empty(): lines.append(text)
	return "\n".join(lines)


static func create(definition: CharacterDefinition, id: StringName) -> RunUnit:
	if definition == null or id == &"" or not definition.validation_errors().is_empty():
		return null
	var result := RunUnit.new()
	result._run_unit_id = id
	result._definition_id = definition.definition_id
	result._display_name = definition.display_name
	result._base_stats = definition.base_stats.copy()
	result._resource_profile = definition.resource_profile.copy()
	result._profession = definition.profession
	result._basic_skill = definition.basic_skill.copy() if definition.basic_skill != null else null
	result._ultimate_skill = definition.ultimate_skill.copy() if definition.ultimate_skill != null else null
	for passive: EntryEffectDefinition in definition.entry_passives:
		result._entry_passives.append(passive.copy())
	result._hero_skill = definition.hero_skill.copy() if definition.hero_skill != null else null
	for passive in definition.passive_skills: result._passive_skills.append(passive.copy())
	result._spirit_threshold = definition.spirit_threshold
	result._spirit_display_name = definition.spirit_display_name
	result._spirit_basic_skill = definition.spirit_basic_skill.copy() if definition.spirit_basic_skill != null else null
	result._spirit_ultimate_skill = definition.spirit_ultimate_skill.copy() if definition.spirit_ultimate_skill != null else null
	result._profile = UnitBuildProfile.load_path(definition.build_path)
	if result._profile != null: result._build = result._profile.configuration(&"", 0)
	return result


func add_upgrade(modifier: StatModifier) -> bool:
	return _upgrades.add(modifier)


func remove_upgrades_from_source(source_id: StringName) -> int:
	return _upgrades.remove_source(source_id)


func get_upgrades() -> Array[StatModifier]:
	return _upgrades.get_entries()


func get_stats() -> UnitStats:
	var base := _base_stats.copy()
	if _profile != null:
		var growth := _profile.growth(promotion_tier)
		for stat: String in growth: base.set(stat, int(base.get(stat)) + int(growth[stat]))
	return _upgrades.evaluate(base)


func get_resource_profile() -> UnitResourceProfile:
	return _resource_profile.copy()


func get_basic_skill() -> AttackSkillDefinition:
	return UnitBuildProfile.skill(_basic_skill, _build, "basic") if _basic_skill != null else null


func get_ultimate_skill() -> AttackSkillDefinition:
	return UnitBuildProfile.skill(_ultimate_skill, _build, "ultimate") if _ultimate_skill != null else null


func get_entry_passives() -> Array[EntryEffectDefinition]:
	var result: Array[EntryEffectDefinition] = []
	for passive: EntryEffectDefinition in _entry_passives:
		result.append(passive.copy())
	return result


func get_hero_skill() -> EntryEffectDefinition:
	var result := _hero_skill.copy() if _hero_skill != null else null
	if result != null: result.amount = float(_build.get("hero_hp", result.amount))
	return result


func get_spirit_basic_skill() -> AttackSkillDefinition:
	return UnitBuildProfile.skill(_spirit_basic_skill, _build, "spirit_basic") if _spirit_basic_skill != null else null


func get_spirit_ultimate_skill() -> AttackSkillDefinition:
	return UnitBuildProfile.skill(_spirit_ultimate_skill, _build, "spirit_ultimate") if _spirit_ultimate_skill != null else null
