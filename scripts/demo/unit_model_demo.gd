extends Control
## A small model workbench, not a combat simulation.

@export var character: CharacterDefinition

@onready var _definition_label: Label = %DefinitionValues
@onready var _run_label: Label = %RunValues
@onready var _battle_label: Label = %BattleValues
@onready var _status: Label = %Status

var _run_a: RunUnit
var _run_b: RunUnit
var _battle_a: BattleUnit
var _battle_b: BattleUnit
var _hp_rewards := 0
var _attack_rewards := 0
var _battle_number := 0


func _ready() -> void:
	if character == null or not character.validation_errors().is_empty():
		_status.text = "角色资源无效，请检查 Inspector 中的角色定义。"
		return
	_reset()


func _reset() -> void:
	_hp_rewards = 0
	_attack_rewards = 0
	_battle_number = 0
	_run_a = RunUnit.create(character, &"run_guard_a")
	_run_b = RunUnit.create(character, &"run_guard_b")
	_rebuild_battles()
	_refresh("已从同一角色定义创建两个独立个体，以及各自的战斗快照。")


func _rebuild_battles() -> void:
	_battle_number += 1
	_battle_a = BattleUnit.create_from_run(
		_run_a, StringName("battle_%d_a" % _battle_number), &"ally", &"front_a"
	)
	_battle_b = BattleUnit.create_from_run(
		_run_b, StringName("battle_%d_b" % _battle_number), &"ally", &"front_b"
	)
	_refresh("已重建战斗：读取当前冒险强化，生命与气势使用显式样例初始值。")


func _upgrade_hp() -> void:
	_hp_rewards += 1
	_run_a.add_upgrade(StatModifier.create(&"reward_hp", &"run_reward", &"max_hp", _hp_rewards * 20000))
	_refresh("A 获得生命上限 +20000。当前战斗快照保持原值；点击“重建战斗”后生效。")


func _upgrade_attack() -> void:
	_attack_rewards += 1
	_run_a.add_upgrade(StatModifier.create(
		&"reward_attack", &"run_reward", &"physical_attack", _attack_rewards * 2000
	))
	_refresh("A 获得物攻 +2000，角色定义和 B 个体保持原值。")


func _damage() -> void:
	var lost := _battle_a.apply_damage(10000)
	_refresh("A 本场实际损失 %d 生命。此按钮直接施加已结算伤害，不进行攻防判定。" % lost)


func _heal() -> void:
	var restored := _battle_a.heal(10000)
	_refresh("A 本场恢复 %d 生命。普通治疗不会复活死亡单位。" % restored)


func _gain_morale() -> void:
	var gained := _battle_a.gain_morale(25)
	_refresh("A 本场获得 %d 气势，受本角色配置的容量限制。" % gained)


func _add_buff() -> void:
	_battle_a.add_temporary_modifier(StatModifier.create(
		&"demo_attack_buff", &"demo_buff", &"physical_attack", 0.2, StatModifier.Operation.PERCENT
	))
	_refresh("A 本场物攻提高 20%；重复点击替换同一效果，不额外叠加。")


func _remove_buff() -> void:
	_battle_a.remove_temporary_from_source(&"demo_buff")
	_refresh("已移除 A 的本场临时效果，保留其开战时的冒险强化。")


func _refresh(message: String) -> void:
	_definition_label.text = "%s\nID  %s\n\n%s\n\n共享配置 · 运行中不写回" % [
		character.display_name, character.definition_id, _format_stats(character.base_stats),
	]
	_run_label.text = "个体 A  ·  %s\n%s\n\n个体 B  ·  %s\n生命上限 %d  /  物攻 %d\n强化来源：本轮奖励，仅作用于 A" % [
		_run_a.run_unit_id, _format_stats(_run_a.get_stats()), _run_b.run_unit_id,
		_run_b.get_stats().max_hp, _run_b.get_stats().physical_attack,
	]
	_battle_label.text = "实体 A  ·  %s\n当前生命 %d / %d   气势 %d / %d\n%s\n\n实体 B：生命 %d / %d，物攻 %d\n气势 %d / %d  ·  %s" % [
		_battle_a.entity_id, _battle_a.current_hp, _battle_a.get_stats().max_hp,
		_battle_a.current_morale, _battle_a.morale_capacity, _format_stats(_battle_a.get_stats()),
		_battle_b.current_hp, _battle_b.get_stats().max_hp, _battle_b.get_stats().physical_attack,
		_battle_b.current_morale, _battle_b.morale_capacity,
		"A 存活" if _battle_a.is_alive() else "A 已死亡",
	]
	_status.text = message


func _format_stats(stats: UnitStats) -> String:
	return "生命上限  %d\n物攻 / 魔攻  %d / %d\n物防 / 魔防  %d / %d\n速度  %d\n暴击 / 抗暴  %.1f%% / %.1f%%\n破击 / 格挡  %.1f%% / %.1f%%\n命中 / 闪避  %.1f%% / %.1f%%" % [
		stats.max_hp, stats.physical_attack, stats.magic_attack,
		stats.physical_defense, stats.magic_defense, stats.speed,
		stats.critical_rate * 100.0, stats.anti_critical_rate * 100.0,
		stats.break_rate * 100.0, stats.block_rate * 100.0,
		stats.hit_rate * 100.0, stats.evasion_rate * 100.0,
	]
