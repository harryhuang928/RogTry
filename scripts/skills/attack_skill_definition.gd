class_name AttackSkillDefinition
extends SkillDefinition
## Active skill data: selectable attack scaling and/or an after-action opportunity.

enum Scaling { HIGHER_ATTACK, PHYSICAL_ATTACK, MAGIC_ATTACK }

@export var multiplier: float = 1.0
@export var scaling: Scaling = Scaling.HIGHER_ATTACK
@export var deals_damage: bool = true
@export var extra_action_target: AttackPayload.ExtraActionTarget = AttackPayload.ExtraActionTarget.NONE
@export var target_keyword: TargetKeyword = TargetKeyword.new()
@export var secondary_multiplier: float = -1.0
@export var keyword_support: bool = false


func copy() -> AttackSkillDefinition:
	var result := AttackSkillDefinition.new()
	result.skill_id = skill_id
	result.display_name = display_name
	result.description = description
	result.bindings = copy_bindings()
	result.multiplier = multiplier
	result.scaling = scaling
	result.deals_damage = deals_damage
	result.extra_action_target = extra_action_target
	result.target_keyword = target_keyword.copy()
	result.secondary_multiplier = secondary_multiplier
	result.keyword_support = keyword_support
	return result


func validation_errors() -> PackedStringArray:
	var errors := binding_errors()
	if skill_id == &"" or display_name.strip_edges().is_empty():
		errors.append("Attack skill requires an ID and name")
	if not is_finite(multiplier) or multiplier < 0.0:
		errors.append("Attack skill multiplier must be finite and >= 0")
	if scaling not in [Scaling.HIGHER_ATTACK, Scaling.PHYSICAL_ATTACK, Scaling.MAGIC_ATTACK]:
		errors.append("Unsupported attack scaling")
	if extra_action_target not in [AttackPayload.ExtraActionTarget.NONE,
		AttackPayload.ExtraActionTarget.SELF, AttackPayload.ExtraActionTarget.ADJACENT_FRONT]:
		errors.append("Unsupported extra-action target")
	errors.append_array(target_keyword.validation_errors())
	if not deals_damage and extra_action_target == AttackPayload.ExtraActionTarget.NONE and not keyword_support:
		errors.append("A non-damaging skill needs an effect")
	return errors


func prepare(stats: UnitStats) -> AttackPayload:
	if stats == null or not validation_errors().is_empty():
		return null
	var result := AttackPayload.new()
	result.skill_id = skill_id
	result.scaling_stat = stats.higher_attack_stat()
	if scaling == Scaling.PHYSICAL_ATTACK:
		result.scaling_stat = &"physical_attack"
	elif scaling == Scaling.MAGIC_ATTACK:
		result.scaling_stat = &"magic_attack"
	result.scaling_value = int(stats.get(result.scaling_stat))
	result.damage_type = AttackPayload.DamageType.PHYSICAL if (
		result.scaling_stat == &"physical_attack"
	) else AttackPayload.DamageType.MAGIC
	result.multiplier = multiplier
	result.deals_damage = deals_damage
	result.extra_action_target = extra_action_target
	result.target_keyword = target_keyword.copy()
	result.secondary_multiplier = secondary_multiplier
	# Preserve fractional power; final damage rounding belongs to the resolver.
	result.base_power = result.scaling_value * multiplier if deals_damage else 0.0
	return result

func summary() -> String:
	if not deals_damage:
		if extra_action_target == AttackPayload.ExtraActionTarget.SELF: return "[自身] → [额外出手(1)]"
		if extra_action_target == AttackPayload.ExtraActionTarget.ADJACENT_FRONT: return "[友方前格] → [额外出手(1)]"
		return target_keyword.label() + " · 效果技能"
	var text := "%s，%s倍率%d%%" % [target_keyword.label(), "物攻" if scaling == Scaling.PHYSICAL_ATTACK else "魔攻" if scaling == Scaling.MAGIC_ATTACK else "较高双攻", roundi(multiplier*100)]
	if secondary_multiplier >= 0: text += "（其余目标%d%%）" % roundi(secondary_multiplier*100)
	if extra_action_target == AttackPayload.ExtraActionTarget.SELF: text += "；[自身] → [额外出手(1)]"
	return text
