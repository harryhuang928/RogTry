extends RefCounted
## Mutable state belongs to one BattleSimulation, never the run or resource.
const CATALOG := preload("res://scripts/run/encounter_buff_catalog.gd")
var _battle: WeakRef
var battle: BattleSimulation:
	get: return _battle.get_ref()
var ids: Array[StringName] = []
var ally_actions := 0
var revived: Dictionary = {}
var impatience_used := false
var _rng := RandomNumberGenerator.new()

func setup(value: BattleSimulation, buffs: Array[StringName]) -> void:
	_battle = weakref(value)
	ids = buffs.duplicate()
	_rng.seed = RunRandom.derive_seed(str(battle.battle_seed), &"battle", &"encounter_buff_targets")
	if ids.is_empty(): return
	battle._record({"type": &"encounter_buffs_started", "buff_ids": ids.duplicate()})
	if &"initiative" in ids:
		for unit in enemies(): trigger(&"initiative", unit, unit.gain_morale(25))

func enemies() -> Array[BattleUnit]:
	var result: Array[BattleUnit] = []
	for unit: BattleUnit in battle.units:
		if unit.team_id == BattleSimulation.ENEMY and unit.is_alive(): result.append(unit)
	return result

func begin_round() -> void:
	if &"triage" not in ids or battle.round_number not in [2, 3]: return
	for unit in enemies(): trigger(&"triage", unit, unit.heal(ceili(unit.get_stats().max_hp * 0.12)))

func after_deaths(deaths: Array[BattleUnit]) -> void:
	if &"rebirth" not in ids: return
	for unit in deaths:
		if unit.team_id != BattleSimulation.ENEMY or unit.is_alive() or revived.has(unit.entity_id): continue
		revived[unit.entity_id] = true
		trigger(&"rebirth", unit, unit.revive(0.30))

func after_action(actor: BattleUnit, is_extra: bool, root_action: int) -> void:
	if actor.team_id == BattleSimulation.ENEMY:
		if &"fervor" in ids and not is_extra and actor.is_alive(): trigger(&"fervor", actor, actor.gain_morale(10))
		return
	ally_actions += 1
	if &"impatience" not in ids or impatience_used or ally_actions != 7: return
	impatience_used = true
	var living := enemies()
	if living.is_empty(): return
	var receiver := living[_rng.randi_range(0, living.size() - 1)]
	battle._grant_extra(receiver, receiver, &"encounter_impatience", root_action, false, &"encounter_buff")
	trigger(&"impatience", receiver, 1)

func damage_multiplier(attacker: BattleUnit, target: BattleUnit) -> float:
	var result := 1.0
	if attacker.team_id == BattleSimulation.ENEMY:
		if &"damage" in ids: result *= 1.5
		if &"last_stand" in ids and enemies().size() == 1: result *= 1.3
	if target.team_id == BattleSimulation.ENEMY and &"bastion" in ids and battle.round_number <= 2: result *= 0.7
	return result

func trigger(id: StringName, unit: BattleUnit, amount: int) -> void:
	var event := {"type": &"encounter_buff_triggered", "buff_id": id,
		"entity": unit.entity_id, "actor_name": unit.display_name, "amount": amount,
		"ally_actions": ally_actions, "hp_after": unit.current_hp, "morale_after": unit.current_morale}
	if amount == 0:
		if id == &"triage": event["blocked_reason"] = "禁疗" if unit.is_healing_blocked else "生命已满"
		elif id in [&"fervor", &"initiative"]: event["blocked_reason"] = "气势已满"
	battle._record(event)

func describe() -> String:
	var text := CATALOG.describe(ids)
	if &"impatience" in ids: text += "\n忍无可忍：%d/7 次%s" % [mini(ally_actions, 7), "（已结算）" if impatience_used else ""]
	var order := battle.field_order.describe()
	return text if order.is_empty() else order + ("\n" + text if not text.is_empty() else "")
