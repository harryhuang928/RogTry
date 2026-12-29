extends RefCounted
## Per-battle leadership. Status protection, healing, wards and pierce use the
## same machinery as hero skills. No lasting changes to recruits or the map.
const ORDERS := preload("res://scripts/run/field_order.gd")
var order: Dictionary = {}
var leader: BattleUnit
var lane: int
var suppressed_until := 0
var _battle: WeakRef
var battle: BattleSimulation:
	get: return _battle.get_ref()

func setup(sim: BattleSimulation, data: Dictionary) -> void:
	if data.is_empty(): return
	_battle = weakref(sim)
	order = data.duplicate()
	leader = sim.get_unit(&"enemy", order.slot)
	lane = FormationDefinition.row_of(order.slot)

func active() -> bool:
	if leader == null or not leader.is_alive() or leader.death_count > 0 or leader.is_controlled or leader.blocks(&"ultimate"): return false
	if battle.round_number <= suppressed_until: return false
	match order.kind:
		"iron": return not battle.effects.state(leader).has("armor_down")
		"mirror": return not battle.effects.state(leader).has("magic_down")
		"triage": return not leader.is_healing_blocked
	return true

func prepare_defense() -> void:
	if leader == null or not order.get("guard",false): return
	var state := battle.effects.state(leader)
	if not state.has("control_guard"): state.control_guard = []
	if state.control_guard.size() < 2:
		state.control_guard.push_front({"owner":leader.entity_id,"expires":1,"from_order":true})

func enter() -> void:
	if leader == null: return
	note(leader, ORDERS.heading(order))
	if not active(): return
	match order.kind:
		"ward": _raise_wards()
		"drum":
			for slot in range(lane+1,10,3):
				var target := battle.get_unit(&"ally",slot)
				if target == null or not target.is_alive(): continue
				var guard_count: int = battle.effects.state(target).get("control_guard",[]).size()
				if battle.effects.stun(leader,target,{"actual_only":true},{"groups":{}}):
					note(target,"震鼓 · 眩晕")
				else:
					note(target,"震鼓未生效")
					if battle.effects.state(target).get("control_guard",[]).size() < guard_count:
						suppressed_until = battle.round_number + 1
						note(leader,"震鼓被挡 · 号令暂停")
				break

func _raise_wards() -> void:
	var state := battle.effects.state(leader)
	if not state.has("ward"): state.ward = []
	var count := mini(2,maxi(0,3-state.ward.size()))
	for i in count:
		state.ward.append({"owner":leader.entity_id,"expires":battle.round_number,"from_order":true})
	state.ward.sort_custom(func(a,b): return a.expires < b.expires)
	if count > 0: note(leader,"盾卫 · 免疫 +%d" % count)

func dismiss() -> void:
	var state := battle.effects.state(leader)
	for kind in ["ward","control_guard"]:
		if state.has(kind): state[kind] = state[kind].filter(func(charge): return not charge.get("from_order",false))
	note(leader,"号令解除")

func leads_attack(actor: BattleUnit) -> bool:
	return actor.team_id == &"enemy" and order.get("guard",false) and active() and FormationDefinition.row_of(int(String(actor.slot_id)))==lane

func would_pierce(pierced: Dictionary, shared: bool) -> bool:
	if leader == null or order.kind != "ward" or leader.death_count > 0 or suppressed_until >= battle.round_number: return false
	if not pierced.get(leader.entity_id,false): return false
	return shared or not battle.effects.state(leader).get("ward",[]).is_empty()

func on_pierced() -> void:
	if leader.death_count > 0: return
	suppressed_until = battle.round_number + 1
	note(leader,"穿透盾卫 · 号令暂停")

func begin_round() -> void:
	if leader == null: return
	if battle.round_number == 2 and active() and order.kind == "ward": _raise_wards()
	if order.kind != "triage" or battle.round_number not in [2,3]: return
	if not active():
		if leader.death_count == 0 and leader.is_healing_blocked: note(leader,"禁疗 · 回春失效")
		return
	var restored := leader.heal(ceili(leader.get_stats().max_hp * 0.5))
	if restored > 0: note(leader,"回春 +%d" % restored)

func adjust(attacker: BattleUnit, victim: BattleUnit, payload: AttackPayload, options: Dictionary) -> String:
	if leader == null or leader.death_count > 0: return ""
	if attacker.team_id == &"enemy":
		if not active(): return ""
		options.encounter_multiplier *= 1.0 + 0.01 * order.attack
		return "号令增伤"
	var enabled := active()
	var labels := PackedStringArray()
	var aligned := victim == leader and FormationDefinition.row_of(int(String(attacker.slot_id))) == lane
	if enabled:
		var cover := int(order.cover)
		if aligned: cover = floori(cover*0.5)
		options.encounter_multiplier *= 1.0 - 0.01 * cover
		labels.append("同路攻将" if aligned else "号令减伤")
	elif aligned:
		options.encounter_multiplier *= 2.0
		labels.append("同路追击")
	if enabled:
		var iron: bool = order.kind == "iron" and payload.damage_type == AttackPayload.DamageType.PHYSICAL
		var mirror: bool = order.kind == "mirror" and payload.damage_type == AttackPayload.DamageType.MAGIC
		if iron or mirror:
			options.encounter_multiplier *= 0.15
			labels.append(ORDERS.NAMES[order.kind]+"减伤")
	return " · ".join(labels)

func note(unit: BattleUnit, label: String) -> void:
	battle._record({"type":&"field_order","entity":unit.entity_id,"label":label,"hp_after":unit.current_hp})

func describe() -> String:
	if leader == null: return ""
	if leader.death_count > 0: return "号令已解除"
	return ORDERS.describe(order) + ("" if active() else "\n号令已暂停")
