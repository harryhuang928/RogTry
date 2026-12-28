class_name HealingBlockKeyword
extends EffectKeyword

func perform(runtime, owner: BattleUnit, target: BattleUnit, _binding, context: Dictionary) -> bool:
	target.add_status(BattleUnit.StatusEffect.HEALING_BLOCKED, &"keyword_healing_block")
	runtime.state(target).healing_block = {"expires": maxi(1, runtime.sim().round_number) + 1}
	return true
