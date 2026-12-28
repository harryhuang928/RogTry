class_name CharacterDefinition
extends Resource
## Layer 1: authored shared definition. Runtime objects never mutate this.

enum Profession { TANK, DAMAGE, HERO, SPIRIT_MEDIUM }

@export var definition_id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var profession: Profession = Profession.TANK
@export var tags: Array[StringName] = []
@export var portrait: Texture2D
@export var base_stats: UnitStats = UnitStats.new()
@export var resource_profile: UnitResourceProfile = UnitResourceProfile.new()
@export_file("*.json") var build_path: String = ""

@export_group("技能与入场效果")
@export var basic_skill: AttackSkillDefinition
@export var ultimate_skill: AttackSkillDefinition
@export var entry_passives: Array[EntryEffectDefinition] = []
@export var hero_skill: EntryEffectDefinition
@export var passive_skills: Array[PassiveSkillDefinition] = []

@export_group("通灵")
@export var spirit_threshold: int = 10
@export var spirit_display_name: String = ""
@export var spirit_basic_skill: AttackSkillDefinition
@export var spirit_ultimate_skill: AttackSkillDefinition


func profession_name() -> String:
	match profession:
		Profession.TANK:
			return "坦克"
		Profession.DAMAGE:
			return "输出"
		Profession.HERO:
			return "英雄"
		Profession.SPIRIT_MEDIUM:
			return "通灵师"
	return "未知"


func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if not build_path.is_empty():
		var profile := UnitBuildProfile.load_path(build_path)
		if profile == null: errors.append("Invalid build profile: %s" % build_path)
		else: errors.append_array(profile.validation_errors())
	if definition_id == &"":
		errors.append("definition_id is required")
	if display_name.strip_edges().is_empty():
		errors.append("display_name is required")
	if profession not in [Profession.TANK, Profession.DAMAGE, Profession.HERO, Profession.SPIRIT_MEDIUM]:
		errors.append("Unsupported profession")
	if base_stats == null:
		errors.append("base_stats is required")
	else:
		errors.append_array(base_stats.validation_errors())
	if resource_profile == null:
		errors.append("resource_profile is required")
	else:
		errors.append_array(resource_profile.validation_errors())
	for skill: AttackSkillDefinition in [basic_skill, ultimate_skill]:
		if skill != null:
			errors.append_array(skill.validation_errors())
	for passive in passive_skills:
		if passive == null: errors.append("Null passive skill")
		else: errors.append_array(passive.validation_errors())
	for passive: EntryEffectDefinition in entry_passives:
		if passive == null:
			errors.append("Entry passive cannot be null")
		else:
			errors.append_array(passive.validation_errors())
			if passive.kind != EntryEffectDefinition.Kind.HIGHER_ATTACK_PERCENT:
				errors.append("Unsupported personal entry passive")
	if hero_skill != null:
		errors.append_array(hero_skill.validation_errors())
		if profession != Profession.HERO:
			errors.append("Only HERO profession can equip a hero skill")
		if hero_skill.kind != EntryEffectDefinition.Kind.ALLY_MAX_HP_FLAT:
			errors.append("Unsupported hero skill")
	if profession == Profession.SPIRIT_MEDIUM:
		if spirit_threshold <= 0 or spirit_display_name.strip_edges().is_empty():
			errors.append("Spirit medium requires a positive threshold and transformed name")
		for skill: AttackSkillDefinition in [spirit_basic_skill, spirit_ultimate_skill]:
			if skill == null:
				errors.append("Spirit medium requires both transformed skills")
			else:
				errors.append_array(skill.validation_errors())
	elif spirit_basic_skill != null or spirit_ultimate_skill != null or not spirit_display_name.is_empty():
		errors.append("Only SPIRIT_MEDIUM profession can equip a spirit form")
	return errors
