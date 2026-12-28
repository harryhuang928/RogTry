class_name BuffKeyword
extends EffectKeyword

func perform(runtime, owner: BattleUnit, target: BattleUnit, _binding, context: Dictionary) -> bool:
	var values: Dictionary = runtime.state(target)
	var previous: Dictionary = values.get(String(kind), {})
	values[String(kind)] = {"amount":maxf(float(parameters.get("amount", 1)), float(previous.get("amount", 0))),"expires":maxi(1, runtime.sim().round_number) + 1}
	return true
