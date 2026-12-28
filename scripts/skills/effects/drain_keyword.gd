class_name DrainKeyword
extends EffectKeyword

func perform(runtime, owner: BattleUnit, target: BattleUnit, _binding, context: Dictionary) -> bool:
	var requested := maxi(0, int(parameters.get("amount", 1)))
	var actual := mini(requested, target.current_morale)
	target.try_spend_morale(actual)
	context.effect_result = {"requested":requested,"actual":actual}
	return true
