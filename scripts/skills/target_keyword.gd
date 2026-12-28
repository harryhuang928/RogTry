class_name TargetKeyword
extends Resource
## Selection is a composable keyword; damage multipliers remain skill fields.

@export var include_dead: bool = false
@export var mode: StringName = &"enemy"
@export var count: int = 1
@export var exclude_self: bool = false
@export var uncontrolled_first: bool = false
@export var fallback_default: bool = false

static func from_data(data: Dictionary) -> TargetKeyword:
	var value: TargetKeyword = load("res://scripts/skills/targets/spirit_target_keyword.gd").new() if data.get("mode") == "enemy_spirit" else TargetKeyword.new()
	value.include_dead = bool(data.get("include_dead", false))
	value.mode = StringName(data.get("mode", "enemy"))
	value.count = int(data.get("count", 1))
	value.exclude_self = bool(data.get("exclude_self", false))
	value.uncontrolled_first = bool(data.get("uncontrolled_first", false))
	value.fallback_default = bool(data.get("fallback_default", false))
	return value

func copy() -> TargetKeyword:
	return duplicate() as TargetKeyword

func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if mode not in [&"enemy", &"enemy_morale", &"self", &"front", &"ally", &"ally_hp", &"ally_max_hp", &"ally_morale", &"ally_attack", &"recipient", &"primary", &"attacker"]:
		errors.append("Unknown target keyword: %s" % mode)
	if count < 0:
		errors.append("Target count must be nonnegative (0 means all)")
	return errors

func select(actor: BattleUnit, sim, context: Dictionary = {}) -> Array[BattleUnit]:
	var found: Array[BattleUnit] = []
	if mode in [&"recipient", &"primary", &"attacker"]:
		var key: String = "target" if mode == &"recipient" else String(mode)
		var subject: BattleUnit = context.get(key)
		if subject != null and subject.is_alive():
			found.append(subject)
		return found
	if mode == &"self":
		if actor.is_alive(): found.append(actor)
		return found
	if mode == &"front":
		var front: BattleUnit = sim.select_adjacent_front(actor)
		if front != null: found.append(front)
		return found
	var hostile := mode in [&"enemy", &"enemy_morale"]
	for candidate: BattleUnit in sim.units:
		if not candidate.is_alive() or (exclude_self and candidate == actor): continue
		if (candidate.team_id != actor.team_id) == hostile:
			found.append(candidate)
	var has_uncontrolled := false
	for unit: BattleUnit in found:
		if not unit.is_controlled and sim.effects.control_round.get(unit.entity_id, -1) != sim.round_number:
			has_uncontrolled = true
	var use_default := fallback_default and uncontrolled_first and not has_uncontrolled
	found.sort_custom(func(a: BattleUnit, b: BattleUnit) -> bool:
		if uncontrolled_first:
			var ac: bool = a.is_controlled or sim.effects.control_round.get(a.entity_id, -1) == sim.round_number
			var bc: bool = b.is_controlled or sim.effects.control_round.get(b.entity_id, -1) == sim.round_number
			if ac != bc: return not ac
		var av := 0.0
		var bv := 0.0
		if not use_default:
			match mode:
				&"ally_hp":
					av = float(a.current_hp) / a.get_stats().max_hp
					bv = float(b.current_hp) / b.get_stats().max_hp
				&"ally_max_hp":
					av = a.get_stats().max_hp
					bv = b.get_stats().max_hp
				&"ally_morale":
					av = a.current_morale
					bv = b.current_morale
				&"enemy_morale":
					av = -a.current_morale
					bv = -b.current_morale
				&"ally_attack":
					av = -maxi(a.get_stats().physical_attack, a.get_stats().magic_attack)
					bv = -maxi(b.get_stats().physical_attack, b.get_stats().magic_attack)
		if av != bv: return av < bv
		var sa := int(String(a.slot_id))
		var sb := int(String(b.slot_id))
		if mode == &"enemy" or use_default:
			var row := FormationDefinition.row_of(int(String(actor.slot_id)))
			var ar := FormationDefinition.row_of(sa) == row
			var br := FormationDefinition.row_of(sb) == row
			if ar != br: return ar
		return sa < sb
	)
	if count > 0 and found.size() > count: found.resize(count)
	return found

func label() -> String:
	var names := {&"enemy": "敌方", &"enemy_morale": "敌方高气", &"self": "自身", &"front": "友方前格", &"ally": "友方", &"ally_hp": "友方低血", &"ally_max_hp": "友方低上限", &"ally_morale": "友方低气", &"ally_attack": "友方高攻", &"recipient": "接收者", &"primary": "主目标", &"attacker": "攻击者"}
	var suffix := ""
	if mode in [&"enemy", &"ally"]:
		suffix = "全体" if count == 0 else "单体" if count == 1 else "多体(%d)" % count
	elif mode not in [&"self", &"front", &"recipient", &"primary", &"attacker"]: suffix = "(%d)" % count
	return "[%s%s%s%s]" % [names.get(mode, mode), suffix, "·未控优先" if uncontrolled_first else "", "·排除自身" if exclude_self else ""]
