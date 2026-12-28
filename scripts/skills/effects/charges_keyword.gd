class_name ChargesKeyword
extends EffectKeyword

func perform(runtime, owner: BattleUnit, target: BattleUnit, _binding, context: Dictionary) -> bool:
	var values: Dictionary = runtime.state(target)
	if not values.has(String(kind)): values[String(kind)] = []
	return runtime.add_charges(values[String(kind)], int(parameters.get("amount", 1)), 2, owner, maxi(1, runtime.sim().round_number) + 1)
