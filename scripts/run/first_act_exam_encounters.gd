extends RefCounted
## Unscaled exam templates. ActDefinition owns chapter scaling; node generation
## owns random battle buffs. Every call returns fresh character/skill resources.
const TEACHING = preload("res://scripts/run/first_act_enemy_candidates.gd")
const GUARD = preload("res://data/characters/guard.tres")

static func elite_pool() -> Array[EncounterDefinition]:
	var factory = TEACHING.new()
	var heavy: EncounterDefinition = factory.template(&"heavy_patrol")
	_configure(heavy, &"exam_heavy_elite", "重斩压阵", &"heavy",
		"重斩核心位于5号位，大招造成150%物攻单体伤害。调整承伤位置，或在其大招前集中击倒／控制核心。")
	var ward: EncounterDefinition = factory.template(&"ward_patrol")
	_configure(ward, &"exam_ward_elite", "帷幕接阵", &"ward",
		"帷幕核心位于5号位，大招增加全阵共享1次攻击免疫，最多3次，至下一大回合结束。用独立出手拆盾后接主输出，或抢杀／控制核心；追伤不另耗盾。")
	return [heavy, ward]

static func boss_pool() -> Array[EncounterDefinition]:
	var factory = TEACHING.new()
	var boss: EncounterDefinition = factory.template(&"healing_patrol")
	var healer := boss.enemy_characters[1]
	# Adopt the already calibrated I-grade teaching core's HP as the starting
	# panel; do not use ActDefinition's teaching modifier a second time.
	healer.base_stats.max_hp = 48000
	var first_archer := boss.enemy_characters[2]
	var second_archer := first_archer.duplicate(true) as CharacterDefinition
	boss.enemy_slots.assign([2, 4, 5, 6, 8])
	boss.enemy_characters.assign([
		_guard(),
		_guard(),
		healer, first_archer, second_archer])
	_configure(boss, &"exam_healing_boss", "回生卫阵", &"healing_guard",
		"两名守卫掩护5号位回生核心。核心大招治疗生命比例最低的两名友方，各100%魔攻，不能复活。集中击倒目标减少双目标治疗收益，或调整攻击路线／控制核心；禁疗为可选对策。")
	return [boss]

static func _guard() -> CharacterDefinition:
	var result := GUARD.duplicate(true) as CharacterDefinition
	# Resource.duplicate(true) keeps external resource references. Localize these
	# before handing the template to the chapter's ordinary deep-copy wrapper.
	result.basic_skill = GUARD.basic_skill.duplicate(true) as AttackSkillDefinition
	result.ultimate_skill = GUARD.ultimate_skill.duplicate(true) as AttackSkillDefinition
	result.resource_profile = GUARD.resource_profile.copy()
	result.entry_passives.clear()
	for passive in GUARD.entry_passives:
		result.entry_passives.append(passive.duplicate(true) as EntryEffectDefinition)
	return result

static func _configure(encounter: EncounterDefinition, id: StringName,
		label: String, role: StringName, threat: String) -> void:
	encounter.id = id
	encounter.display_name = label
	encounter.description = threat
	encounter.tags.assign([&"first_act_exam", role])
	for key in [&"candidate_id", &"candidate_grade", &"candidate_version"]:
		if encounter.has_meta(key): encounter.remove_meta(key)
	encounter.set_meta(&"exam_role", role)
	encounter.set_meta(&"exam_threat", threat)
	encounter.set_meta(&"exam_version", "exam-20261204-v1")
	for index in range(encounter.enemy_characters.size()):
		encounter.enemy_characters[index].definition_id = StringName("%s_slot_%d" % [id, encounter.enemy_slots[index]])
