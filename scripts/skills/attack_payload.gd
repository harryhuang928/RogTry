class_name AttackPayload
extends RefCounted
## Prepared skill power, before hit/block/crit and defense resolution.

enum DamageType { PHYSICAL, MAGIC }
enum ExtraActionTarget { NONE, SELF, ADJACENT_FRONT }

var skill_id: StringName
var damage_type: DamageType
var scaling_stat: StringName
var scaling_value: int
var multiplier: float
var base_power: float
var deals_damage: bool = true
var extra_action_target: ExtraActionTarget = ExtraActionTarget.NONE
var target_keyword: TargetKeyword = TargetKeyword.new()
var secondary_multiplier: float = -1.0
