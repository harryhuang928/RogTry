class_name EnemySkillCatalog
extends RefCounted
## Authored fixtures use the same character and skill resources as recruits.
const PATH := "res://data/enemies/validation_skills.json"
var data: Dictionary = {}
func _init() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if parsed is Dictionary: data = parsed

func character(id: String) -> CharacterDefinition:
	for row: Dictionary in data.get("characters", []):
		if row.id == id: return make_character(row)
	return null

func make_character(row: Dictionary) -> CharacterDefinition:
	var result := CharacterDefinition.new()
	result.definition_id = StringName(row.id)
	result.display_name = row.name
	result.profession = CharacterDefinition.Profession.DAMAGE
	var stats := UnitStats.new()
	stats.max_hp = int(row.stats.hp)
	stats.physical_attack = int(row.stats.physical)
	stats.magic_attack = int(row.stats.magic)
	stats.physical_defense = int(row.stats.defense)
	stats.magic_defense = int(row.stats.defense)
	stats.speed = int(row.stats.speed)
	stats.hit_rate = 1.0
	result.base_stats = stats
	var basic := AttackSkillDefinition.new()
	basic.skill_id = &"validation_basic"
	basic.display_name = "普通攻击"
	basic.multiplier = .5
	result.basic_skill = basic
	var ultimate := AttackSkillDefinition.new()
	ultimate.skill_id = StringName(row.id + "_ultimate")
	ultimate.display_name = row.ultimate.name
	ultimate.multiplier = float(row.ultimate.multiplier)
	ultimate.scaling = int(row.ultimate.scaling) as AttackSkillDefinition.Scaling
	ultimate.deals_damage = bool(row.ultimate.get("damage", true))
	ultimate.keyword_support = not ultimate.deals_damage
	ultimate.target_keyword = TargetKeyword.from_data(row.ultimate.get("target", {"mode":"enemy"}))
	for binding: Dictionary in row.bindings: ultimate.bindings.append(SkillBinding.from_data(binding.id, binding))
	result.ultimate_skill = ultimate
	if not row.passives.is_empty():
		var passive := PassiveSkillDefinition.new()
		passive.skill_id = StringName(row.id + "_passive")
		passive.display_name = "镇魂咒"
		for binding: Dictionary in row.passives: passive.bindings.append(SkillBinding.from_data(binding.id, binding))
		result.passive_skills.append(passive)
	return result

func encounter(index: int) -> EncounterDefinition:
	if index < 0 or index >= data.get("scenarios", []).size(): return null
	var row: Dictionary = data.scenarios[index]
	var result := EncounterDefinition.new()
	result.id = StringName("validation_" + row.id)
	result.display_name = row.name
	result.description = "独立技能验证：固定面板，未叠加章节倍率。"
	result.enemy_slots.assign([2,4,5,6,8])
	for id: String in ["neutral_guard", row.get("secondary", "neutral_archer"), row.primary, "neutral_archer", "neutral_guard"]:
		result.enemy_characters.append(character(id))
	return result

func party(index: int, team: StringName = &"enemy") -> Dictionary:
	var result := {}
	var value := encounter(index)
	if value == null: return result
	for i in range(value.enemy_slots.size()):
		var slot := value.enemy_slots[i]
		result[slot] = RunUnit.create(value.enemy_characters[i], StringName("%s:%d" % [team,slot]))
	return result
