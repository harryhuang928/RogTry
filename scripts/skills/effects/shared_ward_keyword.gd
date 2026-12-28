class_name SharedWardKeyword
extends EffectKeyword

func perform(runtime, owner: BattleUnit, target: BattleUnit, _binding, context: Dictionary) -> bool:
	if not runtime.shared.has(target.team_id): runtime.shared[target.team_id] = []
	return runtime.add_charges(runtime.shared[target.team_id], int(parameters.get("amount", 1)), runtime.shared_capacity, owner, maxi(1, runtime.sim().round_number) + 1)
