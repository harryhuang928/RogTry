class_name HealKeyword
extends EffectKeyword

func perform(runtime, owner: BattleUnit, target: BattleUnit, _binding, context: Dictionary) -> bool:
	var requested := ceili(float(parameters.get("amount", 1)) + float(parameters.get("magic", 0)) * owner.get_stats().magic_attack + float(parameters.get("hp", 0)) * target.get_stats().max_hp)
	context.effect_result = {"requested":requested,"actual":target.heal(requested)}
	return true
