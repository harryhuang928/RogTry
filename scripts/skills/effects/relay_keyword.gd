class_name RelayKeyword
extends EffectKeyword

func perform(runtime, owner: BattleUnit, target: BattleUnit, _binding, context: Dictionary) -> bool:
	runtime.relays.append({"owner":owner.entity_id,"team":owner.team_id,"exclude_self":parameters.get("exclude_self", true)})
	return true
