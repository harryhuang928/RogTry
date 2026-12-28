class_name SealKeyword
extends EffectKeyword

func perform(runtime, owner: BattleUnit, target: BattleUnit, _binding, context: Dictionary) -> bool:
	var definition: BattleStatusDefinition = load("res://scripts/skills/statuses/" + String(kind) + "_definition.gd").new()
	return runtime.apply_control_status(owner, target, definition, parameters, context)
