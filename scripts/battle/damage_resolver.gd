class_name DamageResolver
extends RefCounted
## Resolves probabilities and damage; HP/morale mutations belong to BattleSimulation.

static func resolve(
	attacker: BattleUnit, target: BattleUnit, payload: AttackPayload,
	rules: BattleRules, rng: RandomNumberGenerator, options: Dictionary = {}
) -> Dictionary:
	# Utility skills never enter damage or probability resolution, including min damage.
	if not payload.deals_damage:
		return {"outcome": &"SUPPORT", "damage": 0, "base_power": 0.0,
			"hit": &"not_checked", "block": &"not_checked", "critical": &"not_checked"}
	var attack_stats := attacker.get_stats()
	var defense_stats := target.get_stats()
	var trace := {
		"outcome": &"MISS", "damage": 0, "base_power": payload.base_power,
		"damage_type": payload.damage_type,
		"hit": &"not_checked", "block": &"not_checked", "critical": &"not_checked",
		"hit_probability": clampf(attack_stats.hit_rate - defense_stats.evasion_rate, 0.0, 1.0),
		"block_probability": null,
		"critical_probability": null,
	}
	var hit: bool
	if options.has("hit_passed"):
		hit = bool(options.hit_passed)
		trace.hit = &"passed" if hit else &"failed"
		trace.hit_roll = options.get("hit_roll", -1.0)
	else:
		hit = _roll(float(trace.hit_probability), rng, trace, "hit")
	if not hit:
		return trace
	if options.get("immune", false):
		trace.outcome = &"IMMUNE"
		return trace
	var factor := 1.0
	trace.block_probability = clampf(defense_stats.block_rate - attack_stats.break_rate - float(options.get("break_bonus", 0)), 0.0, 1.0)
	if _roll(float(trace.block_probability), rng, trace, "block"):
		trace.outcome = &"BLOCK"
		factor = 1.0 - rules.block_damage_reduction
	else:
		trace.critical_probability = clampf(
			attack_stats.critical_rate - defense_stats.anti_critical_rate, 0.0, 1.0
		)
		if _roll(float(trace.critical_probability), rng, trace, "critical"):
			trace.outcome = &"CRITICAL"
			factor = rules.critical_multiplier
		else:
			trace.outcome = &"NORMAL"
	var defense: float = defense_stats.physical_defense if (
		payload.damage_type == AttackPayload.DamageType.PHYSICAL
	) else defense_stats.magic_defense
	defense *= 1.0 - clampf(float(options.get("armor_down" if payload.damage_type == AttackPayload.DamageType.PHYSICAL else "magic_down", 0)), 0.0, 0.3)
	var power := payload.base_power + payload.scaling_value * float(options.get("power_bonus", 0))
	var raw := maxf(0.0, power - defense)
	var adjustment := (1.0 + clampf(float(options.get("damage_bonus", 0)), 0.0, 0.3)) * (1.0 - clampf(float(options.get("reduction", 0)), 0.0, 0.3))
	factor *= adjustment
	# Follow-up belongs to this hit: shares MISS/IMMUNE and one HP/morale settlement,
	# but does not repeat defense or receive critical/block outcome multipliers.
	var followup := maxf(0.0, float(options.get("followup_damage", 0))) * adjustment
	trace.base_power = power
	trace["defense"] = defense
	trace["damage_after_defense"] = raw
	trace["result_multiplier"] = factor
	trace["damage_before_rounding"] = raw * factor + followup
	if followup > 0: trace["followup_damage"] = followup
	# Apply the minimum only after the outcome factor and the final upward rounding.
	# MISS returned above and remains zero, regardless of the minimum hit damage.
	trace.damage = maxi(rules.minimum_damage, ceili(raw * factor + followup))
	var encounter_multiplier := float(options.get("encounter_multiplier", 1.0))
	if encounter_multiplier != 1.0:
		trace["damage_before_encounter_buffs"] = trace.damage
		trace["encounter_multiplier"] = encounter_multiplier
		trace.damage = maxi(rules.minimum_damage, ceili(trace.damage * encounter_multiplier))
	return trace


static func _roll(
	probability: float, rng: RandomNumberGenerator, trace: Dictionary, stage: String
) -> bool:
	var sample := -1.0
	var success := probability >= 1.0
	if probability > 0.0 and probability < 1.0:
		sample = rng.randf()
		success = sample < probability
	trace[stage] = &"passed" if success else &"failed"
	trace[stage + "_roll"] = sample
	return success
