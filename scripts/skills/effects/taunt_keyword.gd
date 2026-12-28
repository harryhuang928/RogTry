class_name TauntKeyword
extends EffectKeyword

func perform(runtime, owner: BattleUnit, target: BattleUnit, _binding, context: Dictionary) -> bool:
	for ally: BattleUnit in runtime.sim().units:
		if ally.team_id == target.team_id: runtime.state(ally).erase("taunt")
	runtime.state(target).taunt = {"amount":int(parameters.get("amount", 1)),"expires":maxi(1, runtime.sim().round_number) + 1}
	return true
