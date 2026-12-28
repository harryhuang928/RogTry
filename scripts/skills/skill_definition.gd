class_name SkillDefinition
extends Resource
## Shared authored skill data; execution counters belong to the battle.
@export var skill_id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var bindings: Array[SkillBinding] = []

func copy_bindings() -> Array[SkillBinding]:
	var result: Array[SkillBinding] = []
	for binding in bindings: result.append(binding.copy())
	return result

func binding_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	for binding in bindings:
		if binding == null: errors.append("Null skill binding")
		else: errors.append_array(binding.validation_errors())
	return errors
