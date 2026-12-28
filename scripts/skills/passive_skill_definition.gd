class_name PassiveSkillDefinition
extends SkillDefinition

func copy() -> PassiveSkillDefinition:
	var result := PassiveSkillDefinition.new()
	result.skill_id = skill_id
	result.display_name = display_name
	result.description = description
	result.bindings = copy_bindings()
	return result

func validation_errors() -> PackedStringArray:
	var errors := binding_errors()
	if skill_id == &"" or display_name.is_empty(): errors.append("Passive requires ID and name")
	return errors
