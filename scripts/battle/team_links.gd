extends RefCounted
## Battle-local interactions. Effects use the owner of an actual consumed charge,
## successful heal or damaging hit. Looking at the UI never arms a link.
var _battle: WeakRef
var sim: BattleSimulation:
	get: return _battle.get_ref()
var used := {}
var retaliation := {}
var pierce := {}
var bound := {}

func setup(value: BattleSimulation) -> void:
	_battle = weakref(value)

func begin_round() -> void:
	bound.clear()
	for id in pierce.keys():
		if pierce[id].expires < sim.round_number: pierce.erase(id)

func _once(key: String, unit: BattleUnit, per_round := false) -> bool:
	var token := key + "/" + String(unit.entity_id)
	var stamp := sim.round_number if per_round else 0
	if used.get(token,-1) == stamp: return false
	used[token] = stamp
	return true

func _note(kind: StringName, source: BattleUnit, receiver: BattleUnit, title: String, detail: String, badge: String) -> void:
	sim._record({"type":&"team_link", "link":kind, "source":source.entity_id, "target":receiver.entity_id,
		"source_name":source.display_name,"target_name":receiver.display_name,
		"title":title, "detail":detail, "badge":badge})

func _rear(unit: BattleUnit) -> BattleUnit:
	var slot := int(String(unit.slot_id))
	if slot > 6: return null
	var other := sim.get_unit(unit.team_id,slot+3)
	return other if other != null and other.is_alive() else null

# A single shared charge can protect several fighters. It can expose the
# attacker only once and only if the charge really saved a teammate.
func on_immune(protected: Array[BattleUnit], charge: Dictionary, attacker: BattleUnit) -> void:
	var owner := sim._find_entity(charge.owner)
	if owner == null or not owner.team_gear.has("R06"): return
	# A ward already granted at the start of this hit still protects an ally
	# if its source falls in the same attack, independent of target order.
	if not owner.is_alive() and owner not in sim.effects.current.get("fallen",[]): return
	if attacker == null or owner.team_id == attacker.team_id: return
	for unit: BattleUnit in protected:
		if unit == owner: continue
		if _once("R06",owner,true):
			retaliation[owner.entity_id] = unit.display_name
		break

# Apply defense effects after ALL targets have resolved. Hitting a tank first
# must not remove an order's damage bonus partway through the same group hit.
func after_hits(attacker: BattleUnit, hits: Array[Dictionary]) -> void:
	for id in retaliation:
		var owner := sim._find_entity(id)
		var state := sim.effects.state(attacker)
		var status: Dictionary = state.get("armor_down",{})
		status.amount = maxf(0.2,status.get("amount",0.0))
		status.expires = maxi(sim.round_number+1,status.get("expires",0))
		state.armor_down = status
		if not status.has("sources"): status.sources = {}
		status.sources[id] = maxi(sim.round_number+1,status.sources.get(id,0))
		_note(&"cover",owner,attacker,"守护者徽章","替%s挡下攻击，反施破甲 20%%" % retaliation[id],"反制破甲")
	retaliation.clear()
	for hit in hits:
		var victim := sim._find_entity(hit.target)
		if victim.is_alive() and hit.resolution.outcome in [&"BLOCK",&"IMMUNE"]:
			_arm_pierce(victim)
		if hit.killed and attacker.team_gear.has("R15"): _carry_over(attacker,victim)

func _arm_pierce(unit: BattleUnit) -> void:
	if not unit.team_gear.has("E03"): return
	var rear := _rear(unit)
	if rear == null or not _once("E03",unit): return
	pierce[rear.entity_id] = {"source":unit.entity_id,"expires":sim.round_number+1}
	_note(&"cover_pierce",unit,rear,"不落壁垒","下次攻击穿透主目标免疫，至下回合末","穿透待发")

func take_pierce(attacker: BattleUnit, victim: BattleUnit) -> bool:
	if not pierce.has(attacker.entity_id) or sim.effects.current.get("primary") != victim: return false
	pierce.erase(attacker.entity_id)
	_note(&"pierce",attacker,victim,"不落壁垒","本次主目标攻击可穿透免疫","穿透")
	return true

func on_bound(owner: BattleUnit, target: BattleUnit) -> void:
	bound[target.entity_id] = owner.entity_id
	_note(&"bind",owner,target,"缚敌刻印","本回合其他队友打伤此人可禁疗","待追击")

func follow_control(attacker: BattleUnit, victim: BattleUnit) -> void:
	var owner: StringName = bound.get(victim.entity_id,&"")
	if owner == &"" or owner == attacker.entity_id or attacker.team_id != BattleSimulation.ALLY: return
	bound.erase(victim.entity_id)
	victim.add_status(BattleUnit.StatusEffect.HEALING_BLOCKED,&"keyword_healing_block")
	sim.effects.state(victim).healing_block = {"expires":sim.round_number+1}
	_note(&"bind_follow",attacker,victim,"缚敌刻印","接应%s，禁疗至下回合末" % sim._find_entity(owner).display_name,"禁疗")

# Only vacant debuff types travel. Copy the original authors and expiry dates,
# never make the finisher a contributor or grant an extra turn of duration.
func _carry_over(finisher: BattleUnit, fallen: BattleUnit) -> void:
	var next: BattleUnit
	for slot in range(int(String(fallen.slot_id))+3,10,3):
		next = sim.get_unit(fallen.team_id,slot)
		if next != null and next.is_alive(): break
	if next == null or not next.is_alive(): return
	var previous := sim.effects.state(fallen)
	var recipient := sim.effects.state(next)
	var missing := PackedStringArray()
	for kind in ["armor_down","magic_down"]:
		if previous.has(kind) and not recipient.has(kind): missing.append(kind)
	if missing.is_empty() or not _once("R15",finisher,true): return
	var names := PackedStringArray()
	for kind in missing:
		recipient[kind] = previous[kind].duplicate(true)
		names.append("破甲" if kind == "armor_down" else "蚀魔")
	_note(&"pursuit",finisher,next,"角斗士腰封","接续%s身上的%s，持续时间不变" % [fallen.display_name,"和".join(names)],"接续"+"、".join(names))

func on_heal(owner: BattleUnit, patient: BattleUnit, before: int, mark: String) -> void:
	if patient.current_hp <= before or not patient.is_alive(): return
	if mark == "续战":
		var hp := patient.get_stats().max_hp
		if before*2 <= hp and patient.current_hp*2 > hp:
			var state := sim.effects.state(patient)
			if not state.has("control_guard"): state.control_guard = []
			if _once("recovery",owner,true) and state.control_guard.size() < 2:
				sim.effects.add_charges(state.control_guard,1,2,owner,sim.round_number+1)
				_note(&"recovery",owner,patient,"续战","脱离半血，控制保护 +1","控制保护")
	if owner == patient or owner.team_id != patient.team_id: return
	rescue(patient,owner,owner.display_name)
	if patient.team_id != BattleSimulation.ALLY or patient.profession != CharacterDefinition.Profession.SPIRIT_MEDIUM: return
	if patient.spirit_transform_count > 0 or &"spirit_chime" not in sim.relic_runtime.ids or not _once("chime",patient): return
	sim.effects.pending_souls.append({"team":patient.team_id,"amount":2,"mode":&"spirit_chime","source":owner.entity_id})
	_note(&"healing_souls",owner,patient,"唤灵风铃","首次受队友治疗，结算时积魂 +2","治疗引魂")

func rescue(patient: BattleUnit, source: BattleUnit, provider: String) -> void:
	if not patient.team_gear.has("R03"): return
	var statuses := PackedStringArray()
	if patient.is_controlled: statuses.append("眩晕")
	if patient.blocks(&"ultimate"): statuses.append("封技")
	if patient.blocks(&"spirit"): statuses.append("封灵")
	if statuses.is_empty() or not _once("R03",patient): return
	patient.clear_status(BattleUnit.StatusEffect.CONTROL)
	sim.effects.state(patient).erase("stun")
	_note(&"rescue",source,patient,"生命宝石","%s治疗，解除%s" % [provider,"、".join(statuses)],"解控")

func strip_guard(owner: BattleUnit, target: BattleUnit, mark: String) -> void:
	var charges: Array = sim.effects.state(target).get("control_guard",[])
	if charges.is_empty(): return
	charges.pop_front()
	_note(&"disarm",owner,target,mark,"两名队员合破双防，移除 1 层控制保护","破除保护")

# Only consuming protection against hostile control counts. A two-person
# breach removing a charge never creates an immunity window.
func protect(target: BattleUnit, protection: Dictionary) -> void:
	var owner := sim._find_entity(protection.owner)
	if owner == null or owner == target or owner.team_id != target.team_id: return
	if not owner.team_gear.has("R12") or not target.is_alive(): return
	if not owner.is_alive() and owner not in sim.effects.current.get("fallen",[]): return
	var state := sim.effects.state(target)
	if not state.has("ward"): state.ward = []
	if state.ward.size() >= 2 or not _once("R12",owner): return
	sim.effects.add_charges(state.ward,1,2,owner,maxi(1,sim.round_number)+1)
	_note(&"protect",owner,target,"安魂坠","替队友挡住控制，补 1 层攻击免疫","抵控护身")
