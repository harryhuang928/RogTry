class_name UnitBuildProfile
extends Resource
## Authored JSON becomes an owned Resource snapshot; no combat state lives here.

@export var data: Dictionary = {}

static func load_path(path: String) -> UnitBuildProfile:
	if path.is_empty(): return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary: return null
	var profile := UnitBuildProfile.new()
	profile.data = parsed.duplicate(true)
	return profile

func configuration(route: StringName, tier: int) -> Dictionary:
	var result: Dictionary = data.get("base", {}).duplicate(true)
	if tier == 0: return result
	var stages: Array = data.get(String(route), [])
	for index: int in range(mini(tier, stages.size())):
		merge(result, stages[index])
	return result

static func merge(destination: Dictionary, patch: Dictionary) -> void:
	for key: String in patch:
		if key == "remove_bindings":
			for id: String in patch[key]: destination.get("bindings", {}).erase(id)
		elif patch[key] is Dictionary and destination.get(key) is Dictionary:
			merge(destination[key], patch[key])
		else:
			destination[key] = patch[key].duplicate(true) if patch[key] is Dictionary or patch[key] is Array else patch[key]

func growth(tier: int) -> Dictionary:
	var stages: Array = data.get("growth", [])
	return stages[tier - 1].duplicate(true) if tier > 0 and tier <= stages.size() else {}

static func skill(template: AttackSkillDefinition, config: Dictionary, key: String) -> AttackSkillDefinition:
	var result := template.copy() if template != null else AttackSkillDefinition.new()
	var patch: Dictionary = config.get("skills", {}).get(key, {})
	if patch.is_empty(): return result
	result.skill_id = StringName(patch.get("id", result.skill_id))
	result.display_name = patch.get("name", result.display_name)
	result.multiplier = float(patch.get("multiplier", result.multiplier))
	result.secondary_multiplier = float(patch.get("secondary_multiplier", -1.0))
	result.scaling = int(patch.get("scaling", result.scaling)) as AttackSkillDefinition.Scaling
	result.deals_damage = bool(patch.get("damage", result.deals_damage))
	result.extra_action_target = int(patch.get("extra", result.extra_action_target)) as AttackPayload.ExtraActionTarget
	result.keyword_support = bool(patch.get("keyword_support", not result.deals_damage))
	if patch.has("target"): result.target_keyword = TargetKeyword.from_data(patch.target)
	result.description = patch.get("description", "%s · %s%s" % [result.target_keyword.label(),
		"物攻" if result.scaling == 1 else "魔攻" if result.scaling == 2 else "较高双攻",
		"倍率 %d%%" % roundi(result.multiplier * 100) if result.deals_damage else " · 效果技能"])
	return result

func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	for route: StringName in [&"A", &"B"]:
		if data.has(String(route)) and data[String(route)].size() != 2:
			errors.append("Promotion route must have two stages")
		for tier: int in range(3):
			var config := configuration(route, tier)
			if config.has("spirit_threshold") and (int(config.spirit_threshold) <= 0 or int(config.spirit_threshold) != config.spirit_threshold):
				errors.append("Spirit threshold must be a positive integer")
			for id: String in config.get("bindings", {}):
				errors.append_array(SkillBinding.from_data(id, config.bindings[id]).validation_errors())
			for key: String in config.get("skills", {}):
				var template := AttackSkillDefinition.new()
				template.skill_id = &"validation"
				template.display_name = "validation"
				errors.append_array(skill(template, config, key).validation_errors())
	return errors

