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
var fallen_this_round := 0
var damaged := {}
var cleansed := {}
var fed := {}
var surge_used := false
var first_move_used := false
var siphons := 0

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
	fallen_this_round = 0
	if ids.is_empty(): return
	var round_id := battle.round_number
	if round_id == 1 and &"calm" in ids:
		var line := enemies()
		line.sort_custom(func(a,b): return int(String(a.slot_id)) < int(String(b.slot_id)))
		for unit: BattleUnit in line.slice(0,2):
			_guard(unit,"control_guard",2,&"calm","控制保护")
	if round_id == 2 and &"rally" in ids:
		var wounded := enemies()
		wounded.sort_custom(func(a,b):
			var left: float = float(a.current_hp) / a.get_stats().max_hp
			var right: float = float(b.current_hp) / b.get_stats().max_hp
			return int(String(a.slot_id)) < int(String(b.slot_id)) if left == right else left < right)
		for unit: BattleUnit in wounded.slice(0,2):
			_guard(unit,"ward",2,&"rally","攻击免疫")
	if round_id == 3 and &"toll" in ids:
		for unit in enemies(): trigger(&"toll", unit, unit.gain_morale(35))
	if &"triage" not in ids or battle.round_number not in [2, 3]: return
	for unit in enemies(): trigger(&"triage", unit, unit.heal(ceili(unit.get_stats().max_hp * 0.12)))

func _guard(unit: BattleUnit, key: String, expiry: int, id: StringName, label: String) -> void:
	var state := battle.effects.state(unit)
	if not state.has(key): state[key] = []
	var added := battle.effects.add_charges(state[key],1,3 if key=="ward" else 2,unit,expiry)
	if added: trigger(id,unit,1,label)

func on_hit(unit: BattleUnit, amount: int, root_action: int) -> void:
	if ids.is_empty() or amount <= 0 or unit.team_id != BattleSimulation.ENEMY: return
	var key := unit.entity_id
	damaged[key] = true
	if not unit.is_alive() or 2 * unit.current_hp > unit.get_stats().max_hp: return
	if &"surge" in ids and not surge_used:
		surge_used = true
		battle._grant_extra(unit,unit,&"surge",root_action,false,&"encounter_buff")
		trigger(&"surge",unit,1,"额外出手")
	if &"molt" in ids and not cleansed.has(key):
		cleansed[key] = true
		unit.clear_status(BattleUnit.StatusEffect.CONTROL)
		unit.clear_status(BattleUnit.StatusEffect.HEALING_BLOCKED)
		for state_id in ["stun","healing_block"]: battle.effects.state(unit).erase(state_id)
		trigger(&"molt",unit,unit.heal(ceili(unit.get_stats().max_hp*0.09)),"净化并回复生命")

func after_deaths(deaths: Array[BattleUnit]) -> void:
	if &"revenge" in ids:
		for victim in deaths:
			if victim.team_id == BattleSimulation.ENEMY and fallen_this_round < 3:
				fallen_this_round += 1
				trigger(&"revenge",victim,8,"敌军增伤%")
	if &"rebirth" not in ids: return
	for unit in deaths:
		if unit.team_id != BattleSimulation.ENEMY or unit.is_alive() or revived.has(unit.entity_id): continue
		revived[unit.entity_id] = true
		trigger(&"rebirth", unit, unit.revive(0.30))

func after_action(actor: BattleUnit, is_extra: bool, root_action: int, hits: Array[Dictionary] = []) -> void:
	var damage := 0
	if &"blood_price" in ids or &"siphon" in ids:
		for hit in hits: damage += int(hit.get("hp_lost",0))
	if actor.team_id == BattleSimulation.ENEMY:
		if &"tailwind" in ids and not first_move_used and not is_extra and actor.is_alive():
			first_move_used = true
			battle._grant_extra(actor,actor,&"tailwind",root_action,false,&"encounter_buff")
			trigger(&"tailwind",actor,1,"额外出手")
		if &"blood_price" in ids and damage > 0 and actor.is_alive() and not fed.has(actor.entity_id):
			fed[actor.entity_id] = true
			trigger(&"blood_price",actor,actor.heal(ceili(minf(damage*0.2,actor.get_stats().max_hp*0.12))),"生命")
		if &"fervor" in ids and not is_extra and actor.is_alive(): trigger(&"fervor", actor, actor.gain_morale(10))
		return
	ally_actions += 1
	if is_extra and &"overreach" in ids:
		for unit in enemies(): trigger(&"overreach",unit,unit.gain_morale(4))
	if &"siphon" in ids and siphons < 6 and actor.is_alive() and damage > 0:
		siphons += 1
		var drained := mini(actor.current_morale,8)
		actor.try_spend_morale(drained)
		trigger(&"siphon",actor,-drained)
	if &"impatience" not in ids or impatience_used or ally_actions != 7: return
	impatience_used = true
	var living := enemies()
	if living.is_empty(): return
	var receiver := living[_rng.randi_range(0, living.size() - 1)]
	battle._grant_extra(receiver, receiver, &"encounter_impatience", root_action, false, &"encounter_buff")
	trigger(&"impatience", receiver, 1)

func damage_multiplier(attacker: BattleUnit, target: BattleUnit, extra := false, ultimate := false, damage_type := 0) -> float:
	if ids.is_empty(): return 1.0
	var result := 1.35 if &"noon" in ids and battle.round_number == 2 else 1.0
	var health := float(target.current_hp) / target.get_stats().max_hp
	if attacker.team_id == BattleSimulation.ENEMY:
		if &"damage" in ids: result *= 1.5
		if &"last_stand" in ids and enemies().size() == 1: result *= 1.3
		if &"pursuit" in ids and health <= 0.4: result *= 1.28
		if &"sunder" in ids and health >= 1.0: result *= 1.25
		if &"revenge" in ids: result *= 1.0 + 0.08 * fallen_this_round
		if &"crescendo" in ids: result *= 1.0 + 0.07 * clampi(battle.round_number - 1,0,4)
		if &"focus_fire" in ids and (target.is_controlled or target.is_healing_blocked or target.blocks(&"ultimate") or target.blocks(&"spirit")): result *= 1.35
		if &"outnumber" in ids and enemies().size() > battle.relic_runtime.allies().size(): result *= 1.15
	if target.team_id == BattleSimulation.ENEMY:
		if &"bastion" in ids and battle.round_number <= 2: result *= 0.7
		if &"rampart" in ids and not damaged.has(target.entity_id): result *= 0.6
		if &"redoubt" in ids and health <= 0.35: result *= 0.73
		if &"veil" in ids and FormationDefinition.row_of(int(String(attacker.slot_id))) != FormationDefinition.row_of(int(String(target.slot_id))): result *= 0.77
		if &"overreach" in ids and extra: result *= 0.65
		if &"hush" in ids: result *= 0.8 if ultimate else 1.1
		if &"full_moon" in ids and (damage_type == AttackPayload.DamageType.PHYSICAL) == (battle.round_number % 2 == 1): result *= 0.78
	return result

func trigger(id: StringName, unit: BattleUnit, amount: int, stat := "") -> void:
	var event := {"type": &"encounter_buff_triggered", "buff_id": id,
		"entity": unit.entity_id, "actor_name": unit.display_name, "amount": amount,
		"ally_actions": ally_actions, "hp_after": unit.current_hp, "morale_after": unit.current_morale}
	if not stat.is_empty(): event["stat"] = stat
	if amount == 0:
		if id == &"triage": event["blocked_reason"] = "禁疗" if unit.is_healing_blocked else "生命已满"
		elif id in [&"fervor", &"initiative"]: event["blocked_reason"] = "气势已满"
	battle._record(event)

func describe() -> String:
	var text := CATALOG.describe(ids)
	if &"impatience" in ids: text += "\n忍无可忍：%d/7 次%s" % [mini(ally_actions, 7), "（已结算）" if impatience_used else ""]
	var order := battle.field_order.describe()
	return text if order.is_empty() else order + ("\n" + text if not text.is_empty() else "")
