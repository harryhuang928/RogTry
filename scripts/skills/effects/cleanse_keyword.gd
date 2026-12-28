class_name CleanseKeyword
extends EffectKeyword

func perform(runtime, owner: BattleUnit, target: BattleUnit, _binding, context: Dictionary) -> bool:
	var values: Dictionary = runtime.state(target)
	if parameters.get("control", false):
		target.clear_status(BattleUnit.StatusEffect.CONTROL)
		values.erase("stun")
	if parameters.get("healing", false):
		target.clear_status(BattleUnit.StatusEffect.HEALING_BLOCKED)
		values.erase("healing_block")
	return true
