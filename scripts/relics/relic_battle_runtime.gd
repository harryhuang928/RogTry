extends RefCounted
## Explicit, bounded relic hooks. Never modify authored characters or run recruits.
const CATALOG := preload("res://scripts/relics/relic_catalog.gd")
var _battle: WeakRef
var battle: BattleSimulation:
	get: return _battle.get_ref()
var ids: Array[StringName] = []
var countered: Dictionary = {}
var bastion_recipients: Dictionary = {}
var drum_actions: Dictionary = {}
var normal_actions := 0
var echo_used := false
var chime_used := false
var build_uses: Dictionary = {}
var control_actions: Dictionary = {}

func setup(value: BattleSimulation, relic_ids: Array[StringName]) -> void:
	_battle = weakref(value)
	for id in relic_ids:
		if CATALOG.is_valid(id) and id not in ids: ids.append(id)

func allies() -> Array[BattleUnit]:
	var result: Array[BattleUnit] = []
	for unit: BattleUnit in battle.units:
		if unit.team_id == BattleSimulation.ALLY and unit.is_alive(): result.append(unit)
	result.sort_custom(func(a: BattleUnit, b: BattleUnit) -> bool: return int(String(a.slot_id)) < int(String(b.slot_id)))
	return result

func apply_entry() -> void:
	if ids.is_empty(): return
	battle._record({"type": &"relics_started", "relic_ids": ids.duplicate()})
	for unit in allies():
		if &"war_banner" in ids: trigger(&"war_banner", unit, unit.gain_morale(15))
		if &"counter_bastion" in ids and bastion_recipients.size() < 2:
			bastion_recipients[unit.entity_id] = true
			grant_ward(&"counter_bastion", unit, 1)
		if &"soul_lantern" in ids and unit.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM:
			trigger(&"soul_lantern", unit, unit.gain_spirit_souls(2))
			if unit.spirit_souls >= unit.spirit_threshold: unit.spirit_release_pending = true

func begin_round() -> void:
	var living := allies()
	if battle.round_number != 2 or living.is_empty(): return
	var receiver := living[0]
	for unit in living:
		if float(unit.current_hp) / unit.get_stats().max_hp < float(receiver.current_hp) / receiver.get_stats().max_hp:
			receiver = unit
	# Both select before healing, so the medic does not redirect the ward to another unit.
	if &"reserve_ward" in ids: grant_ward(&"reserve_ward", receiver, 2)
	if &"field_medicine" in ids:
		trigger(&"field_medicine", receiver, receiver.heal(ceili(receiver.get_stats().max_hp * 0.15)))

func after_resolution(target: BattleUnit, resolution: Dictionary) -> void:
	if target.team_id == BattleSimulation.ALLY and target.is_alive() and resolution.outcome == &"BLOCK" and use_build(&"guard_clasp", 2):
		trigger(&"guard_clasp", target, target.heal(ceili(target.get_stats().max_hp * 0.05)))
	if &"counter_bastion" not in ids or target.team_id != BattleSimulation.ALLY or not target.is_alive(): return
	if not bastion_recipients.has(target.entity_id): return
	if resolution.outcome != &"IMMUNE" or countered.has(target.entity_id): return
	countered[target.entity_id] = true
	trigger(&"counter_bastion", target, target.gain_morale(10))

func after_action(actor: BattleUnit, is_extra: bool, root_action: int, resolutions: Array[Dictionary] = []) -> void:
	after_build_action(actor, is_extra, resolutions)
	if actor.team_id != BattleSimulation.ALLY or is_extra: return
	normal_actions += 1
	if &"march_drum" in ids and actor.is_alive():
		var used := int(drum_actions.get(actor.entity_id, 0))
		if used < 3:
			drum_actions[actor.entity_id] = used + 1
			trigger(&"march_drum", actor, actor.gain_morale(3))
	if &"echo_hourglass" not in ids or echo_used or normal_actions != 8: return
	echo_used = true
	if not actor.is_alive() or not battle.units.any(func(unit: BattleUnit): return unit.team_id == BattleSimulation.ENEMY and unit.is_alive()): return
	battle._grant_extra(actor, actor, &"relic_echo", root_action, false, &"relic")
	trigger(&"echo_hourglass", actor, 1)

func use_build(id: StringName, limit: int) -> bool:
	var used := int(build_uses.get(id, 0))
	if id not in ids or used >= limit: return false
	build_uses[id] = used + 1
	return true

func after_control(owner: BattleUnit, target: BattleUnit, blocked: bool) -> void:
	if blocked or owner.team_id != BattleSimulation.ALLY or target.team_id != BattleSimulation.ENEMY: return
	if control_actions.has(battle.action_number) or &"binding_seal" not in ids: return
	var receiver: BattleUnit
	for unit in allies():
		if unit == owner: continue
		if receiver == null or unit.current_morale < receiver.current_morale: receiver = unit
	if receiver == null or not use_build(&"binding_seal", 2): return
	control_actions[battle.action_number] = true
	trigger(&"binding_seal", receiver, receiver.gain_morale(8))

func after_build_action(actor: BattleUnit, is_extra: bool, resolutions: Array[Dictionary]) -> void:
	if actor.team_id == BattleSimulation.ALLY:
		var extra_reward := is_extra and use_build(&"followthrough_badge", 1)
		if not actor.is_alive(): return
		var damaged := {}
		var critical := false
		for hit: Dictionary in resolutions:
			if int(hit.get("hp_lost", 0)) <= 0: continue
			damaged[hit.target] = true
			if hit.resolution.outcome == &"CRITICAL": critical = true
		if critical and use_build(&"crit_sigil", 3): trigger(&"crit_sigil", actor, actor.gain_morale(5))
		if damaged.size() >= 2 and use_build(&"cleave_mark", 2): trigger(&"cleave_mark", actor, actor.gain_morale(8))
		if extra_reward: trigger(&"followthrough_badge", actor, actor.gain_morale(15))
		return
	if &"ward_pact" not in ids or int(build_uses.get(&"ward_pact", 0)) > 0: return
	var first_immune: StringName = &""
	for hit: Dictionary in resolutions:
		if hit.resolution.outcome == &"IMMUNE":
			first_immune = hit.target
			break
	if first_immune == &"": return
	var receiver: BattleUnit
	for unit in allies():
		if unit.entity_id == first_immune: continue
		if receiver == null or float(unit.current_hp) / unit.get_stats().max_hp < float(receiver.current_hp) / receiver.get_stats().max_hp: receiver = unit
	if receiver != null and use_build(&"ward_pact", 1): grant_ward(&"ward_pact", receiver, battle.round_number)

func on_spirit(fighter: BattleUnit) -> void:
	if &"spirit_chime" not in ids or chime_used or fighter.team_id != BattleSimulation.ALLY: return
	chime_used = true
	for unit in allies(): trigger(&"spirit_chime", unit, unit.gain_morale(10))

func grant_ward(id: StringName, unit: BattleUnit, expires: int) -> void:
	var state := battle.effects.state(unit)
	if not state.has("ward"): state.ward = []
	var added: bool = battle.effects.add_charges(state.ward, 1, 3, unit, expires)
	trigger(id, unit, 1 if added else 0)

func trigger(id: StringName, unit: BattleUnit, amount: int) -> void:
	battle._record({"type": &"relic_triggered", "relic_id": id, "entity": unit.entity_id,
		"actor_name": unit.display_name, "amount": amount, "hp_after": unit.current_hp,
		"morale_after": unit.current_morale, "souls_after": unit.spirit_souls})
