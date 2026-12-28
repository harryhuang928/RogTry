class_name FollowupKeyword
extends EffectKeyword

func perform(runtime, owner: BattleUnit, target: BattleUnit, _binding, context: Dictionary) -> bool:
	context.followup_damage = float(context.get("followup_damage", 0)) + float(parameters.get("magic", 0)) * owner.get_stats().magic_attack
	return true
