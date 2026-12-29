extends RefCounted
## One instance per battle. The normal effect dispatcher still owns cooldowns,
## targeting and the base six effects. Only cross-unit consequences live here.
const MAX_CHAIN_GRANTS := 6
var _sim: WeakRef
var sim: BattleSimulation:
	get: return _sim.get_ref()
var chain_grants := 0
var relay_waiting: Dictionary = {}
var combo_used: Dictionary = {}


func setup(battle: BattleSimulation) -> void:
	_sim = weakref(battle)


func begin_round() -> void:
	relay_waiting.clear()
	combo_used.clear()


func _note(mark: String, phase: String, owner: BattleUnit, target: BattleUnit, text: String, gain := 0) -> void:
	sim._record({"type":&"imprint_triggered", "mark":mark, "phase":phase,
		"owner":owner.entity_id, "target":target.entity_id,
		"label":"锻印·%s  %s" % [mark,text], "morale":gain})


func _rear(actor: BattleUnit) -> BattleUnit:
	var slot := int(String(actor.slot_id))
	if slot > 6: return null
	var receiver := sim.get_unit(actor.team_id, slot + 3)
	return receiver if receiver != null and receiver.is_alive() else null


func _grant(mark: String, owner: BattleUnit, receiver: BattleUnit, immediate := false) -> bool:
	if receiver == null or not receiver.is_alive(): return false
	if chain_grants >= MAX_CHAIN_GRANTS:
		_note(mark, "limit", owner, receiver, "本链锻印再动已达 %d 次" % MAX_CHAIN_GRANTS)
		return false
	chain_grants += 1
	sim.effects.pending_extras.append({"owner":owner, "target":receiver, "parameters":{},
		"kind":&"imprint" if immediate else &"delayed", "mark":mark})
	if not immediate:
		_note(mark, "delayed", owner, receiver, "链末待命")
	return true


func command(owner: BattleUnit) -> bool:
	var receiver := _rear(owner)
	if receiver == null: return false
	var gain := receiver.gain_morale(50)
	_grant("传令", owner, receiver, true)
	_note("传令", "command", owner, receiver, "回气 +%d" % gain if gain > 0 else "气势已满", gain)
	return true


func after_ultimate(actor: BattleUnit) -> void:
	for source: BattleUnit in relay_waiting.get(actor.entity_id, []):
		_grant("接力", source, source)
	relay_waiting.erase(actor.entity_id)


func _refund(mark: String, owner: BattleUnit, receiver: BattleUnit) -> void:
	var gain := receiver.gain_morale(25)
	if gain > 0: _note(mark, "refund", owner, receiver, "回气 +%d" % gain, gain)


func consume_ward(charge: Dictionary, receiver: BattleUnit) -> void:
	if charge.get("imprint") == "守望":
		_refund("守望", sim._find_entity(charge.owner), receiver)


# Defense debuffs refresh globally. Track contribution deadlines separately so
# another unit refreshing a debuff never extends a prior caster's credit.
func record_source(target: BattleUnit, kind: StringName, owner: BattleUnit, prior: Dictionary) -> void:
	var debuff: Dictionary = sim.effects.state(target)[kind]
	prior[owner.entity_id] = int(debuff.expires)
	debuff.sources = prior


func _partners(actor: BattleUnit, target: BattleUnit, key: String) -> Array[StringName]:
	var result: Array[StringName] = []
	var sources: Dictionary = sim.effects.state(target).get(key, {}).get("sources", {})
	for id: StringName in sources:
		if id != actor.entity_id and sources[id] >= sim.round_number and sim._find_entity(id).team_id == actor.team_id:
			result.append(id)
	return result


func combo(owner: BattleUnit, target: BattleUnit, context: Dictionary) -> bool:
	if combo_used.has(owner.entity_id) or not (context.extra or owner.is_spirit_form): return false
	var state := sim.effects.state(target)
	if state.get("armor_down",{}).get("amount",0) <= 0 or state.get("magic_down",{}).get("amount",0) <= 0: return false
	var armor := _partners(owner, target, "armor_down")
	var magic := _partners(owner, target, "magic_down")
	var coordinated := not armor.is_empty() and not magic.is_empty() and (
		armor.size() > 1 or magic.size() > 1 or armor[0] != magic[0])
	context.power_bonus += 0.80 if coordinated else 0.40
	context.imprint_combo = coordinated
	return true


# Called only after a damaging hit. A miss or immunity cannot use the combo.
func commit_combo(owner: BattleUnit, target: BattleUnit, coordinated: bool) -> void:
	combo_used[owner.entity_id] = true
	_note("合击", "combo", owner, target, "双人铺垫 · 倍率 +80 个百分点" if coordinated else "倍率 +40 个百分点")
	if coordinated: _grant("合击", owner, owner)


func after_effect(mark: String, owner: BattleUnit, target: BattleUnit, context: Dictionary, hp_before: int, morale_before: int, previous_wards: Array) -> void:
	match mark:
		"裂甲","蚀魔":
			var other := "magic_down" if mark == "裂甲" else "armor_down"
			if not _partners(owner, target, other).is_empty():
				_refund(mark, owner, owner)
				sim.effects.links.strip_guard(owner,target,mark)
		"接力":
			var gain := target.current_morale - morale_before
			if not relay_waiting.has(target.entity_id): relay_waiting[target.entity_id] = []
			relay_waiting[target.entity_id].append(owner)
			var energy := "回气 +%d" % gain if gain > 0 else "气势已满"
			_note(mark, "relay", owner, target, energy + " · 本回合开大可接力", gain)
		"守望":
			for charge: Dictionary in sim.effects.state(target).ward:
				if not previous_wards.any(func(old): return is_same(old,charge)):
					charge.imprint = mark
		"续战":
			if target.is_spirit_form and target.current_hp > hp_before: _refund(mark, owner, target)
		"震荡":
			if target.is_controlled and context.get("had_breach", false):
				_grant(mark, owner, _rear(owner))
		"蓄势":
			_note(mark, "charge", owner, owner, "消耗 %d 气势 · 大招倍率 +65 个百分点" % owner.ultimate_cost)
