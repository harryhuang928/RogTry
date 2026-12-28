class_name BattleRules
extends Resource
## Confirmed entry/overrun/damage rules; attack morale income remains editable tuning.

@export_group("气势")
@export var initial_morale: int = 50
@export var ultimate_threshold: int = 100
@export var ultimate_cost: int = 100
@export var basic_attack_morale: int = 25
@export var hit_received_morale: int = 25
@export_group("伤害")
@export var critical_multiplier: float = 2.0
@export var block_damage_reduction: float = 0.25
@export var minimum_damage: int = 100
@export_group("共享免疫（当前采用整次出手共享）")
@export_enum("action", "target") var shared_ward_scope: String = "action"
@export var shared_ward_capacity: int = 3
@export_group("超限阶段（达到任一阈值后的出手扣血）")
@export var max_rounds: int = 20
@export var max_actions: int = 200
@export var overtime_hp_loss_ratio: float = 0.2


func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if shared_ward_scope not in ["action", "target"] or shared_ward_capacity < 1:
		errors.append("Invalid shared immunity configuration")
	if ultimate_threshold <= 0 or ultimate_cost < 0 or ultimate_cost > ultimate_threshold:
		errors.append("Invalid ultimate threshold/cost")
	if initial_morale < 0 or basic_attack_morale < 0 or hit_received_morale < 0:
		errors.append("Initial morale and gains must be nonnegative")
	if max_rounds < 1 or max_actions < 1:
		errors.append("Overtime thresholds must be positive")
	if not is_finite(overtime_hp_loss_ratio) or overtime_hp_loss_ratio <= 0.0 or overtime_hp_loss_ratio > 1.0:
		errors.append("Overtime HP loss ratio must be within (0, 1]")
	if minimum_damage < 1:
		errors.append("Minimum hit damage must be >= 1")
	if not is_finite(critical_multiplier) or critical_multiplier < 1.0:
		errors.append("Critical multiplier must be finite and >= 1")
	if not is_finite(block_damage_reduction) or block_damage_reduction < 0.0 or block_damage_reduction > 1.0:
		errors.append("Block reduction must be within [0, 1]")
	return errors
