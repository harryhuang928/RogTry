class_name BonusKeyword
extends EffectKeyword

func perform(runtime, owner: BattleUnit, target: BattleUnit, _binding, context: Dictionary) -> bool:
	context[String(kind)] = float(context.get(String(kind), 0)) + float(parameters.get("amount", 1))
	return true
