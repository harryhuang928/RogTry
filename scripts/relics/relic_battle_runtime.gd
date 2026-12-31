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
var ultimate_count := 0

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
	var vanguard := false
	for unit in allies():
		if &"cleave_mark" in ids and not vanguard:
			var basic := unit.inspection_skill(false,false)
			var ultimate := unit.inspection_skill(true,false)
			if CATALOG.cleave_eligible(basic,ultimate):
				trigger(&"cleave_mark",unit,unit.gain_morale(CATALOG.CLEAVE_MORALE))
				vanguard = true
		if &"war_banner" in ids: trigger(&"war_banner", unit, unit.gain_morale(CATALOG.BANNER_MORALE))
		if &"counter_bastion" in ids and bastion_recipients.size() < 2:
			bastion_recipients[unit.entity_id] = true
			grant_ward(&"counter_bastion", unit, 1)
		if &"soul_lantern" in ids and unit.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM:
			trigger(&"soul_lantern", unit, unit.gain_spirit_souls(2))
			if unit.spirit_souls >= unit.spirit_threshold: unit.spirit_release_pending = true
	var team := allies()
	if not team.is_empty() and &"iron_leaf" in ids: _support(&"iron_leaf",team[0],"control_guard",1)
	if &"spear_tip" in ids: _support(&"spear_tip",_partner(null),"damage_buff",0.25)

func damage_factor(actor: BattleUnit, target: BattleUnit, extra: bool, ultimate: bool) -> float:
	if ids.is_empty(): return 1.0
	var factor := 1.0
	if actor.team_id == BattleSimulation.ALLY:
		if &"dawn_blade" in ids and not ultimate and battle.round_number==1: factor *= 1.18
		if &"ink_bow" in ids and FormationDefinition.row_of(int(String(actor.slot_id))) != FormationDefinition.row_of(int(String(target.slot_id))): factor *= 1.15
		if &"sun_coin" in ids and target.current_hp == target.get_stats().max_hp: factor *= 1.19
		if &"glass_dart" in ids and (battle.effects.state(target).has("armor_down") or battle.effects.state(target).has("magic_down")): factor *= 1.17
		if &"rift_fang" in ids and ultimate and 2*target.current_hp <= target.get_stats().max_hp: factor *= 1.27
		if &"sky_spur" in ids and extra: factor *= 1.23
		if &"lone_lily" in ids and allies().size()==1: factor *= 1.30
		if &"soul_prism" in ids:
			if actor.is_spirit_form: factor *= 1.25
			if target.is_spirit_form: factor *= 1.15
	elif target.team_id == BattleSimulation.ALLY:
		if &"red_thread" in ids and 2*target.current_hp <= target.get_stats().max_hp: factor *= 0.88
		if &"wave_guard" in ids and battle.round_number in [2,4]: factor *= 0.86
		if &"lone_lily" in ids and allies().size()==1: factor *= 0.82
	return factor

func _partner(source: BattleUnit) -> BattleUnit:
	var best: BattleUnit
	var power := -1
	for ally in allies():
		if ally == source: continue
		var stats := ally.get_stats()
		var score := maxi(stats.physical_attack, stats.magic_attack)
		if score > power:
			power = score
			best = ally
	return best

# Use existing keyword states. A stronger buff wins, repeated effects refresh duration.
func _support(id: StringName, unit: BattleUnit, kind: String, amount: float) -> void:
	if unit == null or not unit.is_alive(): return
	var state := battle.effects.state(unit)
	var expires := maxi(1,battle.round_number) + 1
	if kind == "control_guard":
		if not state.has(kind): state[kind] = []
		if not battle.effects.add_charges(state[kind],1,2,unit,expires): return
	else:
		# A relic refreshes the effect without erasing or extending individual
		# heroes' contribution deadlines used by team imprints.
		var status: Dictionary = state.get(kind,{})
		status.amount = maxf(amount,float(status.get("amount",0)))
		status.expires = maxi(expires,int(status.get("expires",0)))
		state[kind] = status
	var names := {"armor_down":"破甲","magic_down":"蚀魔","damage_buff":"下次增伤","control_guard":"控制保护"}
	battle._record({"type":&"relic_support","relic_id":id,"entity":unit.entity_id,
		"effect":kind,"label":CATALOG.name_of(id)+" · "+names[kind]+(" +1" if kind=="control_guard" else " %d%%" % roundi(amount*100))})

func begin_round() -> void:
	var living := allies()
	if battle.round_number == 3 and &"river_flask" in ids:
		for unit in living: trigger(&"river_flask",unit,unit.heal(ceili(unit.get_stats().max_hp*0.08)),"生命")
	if battle.round_number != 2 or living.is_empty(): return
	var receiver := living[0]
	for unit in living:
		if float(unit.current_hp) / unit.get_stats().max_hp < float(receiver.current_hp) / receiver.get_stats().max_hp:
			receiver = unit
	# Both select before healing, so the medic does not redirect the ward to another unit.
	if &"reserve_ward" in ids:
		grant_ward(&"reserve_ward", receiver, 2)
		_support(&"reserve_ward", receiver, "damage_buff",0.3)
	if &"field_medicine" in ids:
		_support(&"field_medicine",receiver,"control_guard",1)
		var restored := receiver.heal(ceili(receiver.get_stats().max_hp * 0.15))
		trigger(&"field_medicine",receiver,restored)
		if restored > 0: battle.effects.links.rescue(receiver,receiver,"急救药箱")

func after_resolution(target: BattleUnit, resolution: Dictionary) -> void:
	if target.team_id == BattleSimulation.ALLY and target.is_alive():
		if resolution.outcome == &"BLOCK" and use_build(&"shell_bell",2):
			trigger(&"shell_bell",target,target.gain_morale(12))
		if resolution.get("damage",0)>0 and target.current_hp <= target.get_stats().max_hp*0.35 and use_build(&"snow_pear",1):
			trigger(&"snow_pear",target,target.heal(ceili(target.get_stats().max_hp*0.20)),"生命")
	if target.team_id == BattleSimulation.ALLY and target.is_alive() and resolution.outcome == &"BLOCK" and use_build(&"guard_clasp", 2):
		_support(&"guard_clasp",_partner(target),"control_guard",1)
		trigger(&"guard_clasp", target, target.heal(ceili(target.get_stats().max_hp * 0.05)))
	if &"counter_bastion" not in ids or target.team_id != BattleSimulation.ALLY or not target.is_alive(): return
	if not bastion_recipients.has(target.entity_id): return
	if resolution.outcome != &"IMMUNE" or countered.has(target.entity_id): return
	countered[target.entity_id] = true
	trigger(&"counter_bastion", target, target.gain_morale(10))

func after_action(actor: BattleUnit, is_extra: bool, root_action: int, resolutions: Array[Dictionary] = [], ultimate := false) -> void:
	after_build_action(actor, is_extra, resolutions)
	if actor.team_id == BattleSimulation.ALLY:
		if is_extra and use_build(&"dove",1) and actor.is_alive():
			trigger(&"dove",actor,actor.heal(ceili(actor.get_stats().max_hp*0.12)),"生命")
		if ultimate:
			ultimate_count += 1
			if use_build(&"moon_veil",2): _support(&"moon_veil",_partner(actor),"control_guard",1)
			if ultimate_count==3 and &"twin_kite" in ids and actor.is_alive() and not battle.encounter_buff_runtime.enemies().is_empty():
				battle._grant_extra(actor,actor,&"twin_kite",root_action,false,&"relic")
				trigger(&"twin_kite",actor,1,"额外出手")
		if &"horn" in ids and resolutions.any(func(hit): return hit.get("killed",false)) and use_build(&"horn",1) and actor.is_alive():
			trigger(&"horn",actor,actor.gain_morale(25))
			grant_ward(&"horn",actor,battle.round_number)
	if actor.team_id != BattleSimulation.ALLY or is_extra: return
	normal_actions += 1
	if &"star_chart" in ids and normal_actions in [4,8]:
		var lowest: BattleUnit
		for unit in allies():
			if lowest==null or unit.current_morale < lowest.current_morale: lowest = unit
		if lowest != null: trigger(&"star_chart",lowest,lowest.gain_morale(18))
	if &"march_drum" in ids and actor.is_alive():
		var used := int(drum_actions.get(actor.entity_id, 0))
		if used < 3:
			drum_actions[actor.entity_id] = used + 1
			if used == 2: _support(&"march_drum",_partner(actor),"damage_buff",0.2)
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
	battle.effects.links.on_bound(owner,target)
	_support(&"binding_seal",receiver,"damage_buff",0.25)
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
		if critical and use_build(&"crit_sigil", 3):
			trigger(&"crit_sigil", actor, actor.gain_morale(5))
			_support(&"crit_sigil",_partner(actor),"damage_buff",0.2)
		if damaged.size() >= 2 and use_build(&"reed_fan",1):
			for member in allies(): trigger(&"reed_fan",member,member.gain_morale(9))
		if damaged.size() >= 2 and use_build(&"cleave_mark", 2):
			trigger(&"cleave_mark", actor, actor.gain_morale(8))
			for id in damaged:
				var victim := battle._find_entity(id)
				_support(&"cleave_mark",victim,"armor_down",0.2)
				_support(&"cleave_mark",victim,"magic_down",0.2)
		if extra_reward:
			trigger(&"followthrough_badge", actor, actor.gain_morale(15))
			_support(&"followthrough_badge",_partner(actor),"damage_buff",0.3)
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
	if fighter.team_id == BattleSimulation.ALLY and use_build(&"spirit_key",1):
		for unit in allies():
			if unit != fighter: grant_ward(&"spirit_key",unit,battle.round_number)
	if &"spirit_chime" not in ids or chime_used or fighter.team_id != BattleSimulation.ALLY: return
	chime_used = true
	_support(&"spirit_chime",fighter,"damage_buff",0.3)
	for unit in allies(): trigger(&"spirit_chime", unit, unit.gain_morale(10))

func grant_ward(id: StringName, unit: BattleUnit, expires: int) -> void:
	var state := battle.effects.state(unit)
	if not state.has("ward"): state.ward = []
	var added: bool = battle.effects.add_charges(state.ward, 1, 3, unit, expires, id)
	trigger(id, unit, 1 if added else 0, "攻击免疫")

func trigger(id: StringName, unit: BattleUnit, amount: int, stat := "") -> void:
	if stat.is_empty():
		match id:
			&"field_medicine", &"guard_clasp": stat = "生命"
			&"echo_hourglass": stat = "额外出手"
			&"soul_lantern": stat = "积魂"
			_: stat = "气势"
	battle._record({"type": &"relic_triggered", "stat":stat, "relic_id": id, "entity": unit.entity_id,
		"actor_name": unit.display_name, "amount": amount, "hp_after": unit.current_hp,
		"morale_after": unit.current_morale, "souls_after": unit.spirit_souls})
