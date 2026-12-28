class_name MoraleKeyword
extends EffectKeyword

func perform(runtime, owner: BattleUnit, target: BattleUnit, _binding, context: Dictionary) -> bool:
	target.gain_morale(int(parameters.get("amount", 1)))
	return true
