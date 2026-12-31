class_name KeywordRuntime
extends RefCounted
## Battle-owned interpreter. Authored resources never hold counters or status stacks.

var _battle: WeakRef
var links := preload("res://scripts/battle/team_links.gd").new()
var imprints := preload("res://scripts/battle/imprint_runtime.gd").new()
var control_round: Dictionary = {}
var soul_round: Dictionary = {}
var states: Dictionary = {}
var shared: Dictionary = {}
var limits: Dictionary = {}
var pending_souls: Array[Dictionary] = []
var pending_extras: Array[Dictionary] = []
var relays: Array[Dictionary] = []
var current: Dictionary = {}
var shared_capacity: int = 3
var chain_id: int = 0
var chain_actions: Dictionary = {}
var pending_limits: Dictionary = {}
var _extra_batch: int = 0
var skill_counts: Dictionary = {}
# Optional UI trace, separate from the deterministic event stream.
var trace_enabled := false
var presentation: Array[Dictionary] = []

func setup(battle) -> void:
	_battle = weakref(battle)
	imprints.setup(battle)
	links.setup(battle)
	shared_capacity = battle.rules.shared_ward_capacity

func sim():
	return _battle.get_ref()

func state(unit: BattleUnit) -> Dictionary:
	if not states.has(unit.entity_id): states[unit.entity_id] = {}
	return states[unit.entity_id]

func begin_round() -> void:
	imprints.begin_round()
	links.begin_round()
	for unit: BattleUnit in sim().units:
		unit.expire_statuses(sim().round_number)
		var values := state(unit)
		for key: String in values.keys():
			if values[key] is Array:
				values[key] = values[key].filter(func(x): return x.expires >= sim().round_number)
			elif values[key] is Dictionary and int(values[key].get("expires", 0)) < sim().round_number:
				values.erase(key)
				if key == "stun": unit.remove_status(BattleUnit.StatusEffect.CONTROL, &"keyword_stun")
				if key == "healing_block": unit.remove_status(BattleUnit.StatusEffect.HEALING_BLOCKED, &"keyword_healing_block")
	for team in shared:
		shared[team] = shared[team].filter(func(x): return x.expires >= sim().round_number)

func consume_stun(unit: BattleUnit) -> void:
	state(unit).erase("stun")
	unit.remove_status(BattleUnit.StatusEffect.CONTROL, &"keyword_stun")

func begin_action(actor: BattleUnit, ultimate: bool, request: Dictionary) -> Dictionary:
	if request.is_empty() or chain_id == 0: begin_chain()
	chain_actions[actor.entity_id] = int(chain_actions.get(actor.entity_id, 0)) + 1
	current = {"actor": actor, "ultimate": ultimate, "extra": not request.is_empty(), "request": request,
		"groups": {}, "kills": 0, "target_count": 0, "primary": null, "target": null,
		"damage_bonus": float(request.get("damage_bonus", 0.0)), "power_bonus": 0.0, "break_bonus": 0.0}
	for index in range(relays.size() - 1, -1, -1):
		var relay: Dictionary = relays[index]
		if relay.team == actor.team_id and (not relay.exclude_self or relay.owner != actor.entity_id):
			pending_extras.append({"owner": sim()._find_entity(relay.owner), "target": actor, "parameters": {}})
			relays.remove_at(index)
	return current

func begin_chain() -> void:
	chain_id += 1
	chain_actions.clear()
	imprints.chain_grants = 0

func targets(actor: BattleUnit, payload: AttackPayload) -> Array[BattleUnit]:
	var result := payload.target_keyword.select(actor, sim(), current)
	for candidate: BattleUnit in sim().units:
		if candidate.team_id != actor.team_id and candidate.is_alive() and state(candidate).has("taunt"):
			result.assign([candidate])
			current.taunted = candidate.entity_id
			state(candidate).taunt.amount -= 1
			if state(candidate).taunt.amount <= 0: state(candidate).erase("taunt")
			break
	current.target_count = result.size()
	current.primary = result[0] if not result.is_empty() else null
	return result

func emit(trigger: StringName, owner: BattleUnit, context: Dictionary, early := false) -> void:
	if owner == null or not owner.is_alive(): return
	for binding: SkillBinding in owner.bindings:
		if binding.trigger != trigger or binding.before_damage() != early: continue
		if trigger == &"entry" and context.has("hostile_phase"):
			var hostile := binding.effect.kind in [&"stun", &"ultimate_seal", &"spirit_seal", &"drain", &"healing_block"]
			if hostile != bool(context.hostile_phase): continue
		if binding.skill_filter != &"" and ((binding.skill_filter == &"ultimate") != bool(context.get("ultimate", false))): continue
		if binding.form_filter != &"" and ((binding.form_filter == &"spirit") != owner.is_spirit_form): continue
		if not matches(binding.condition, owner, context): continue
		var scope: String = binding.limit.get("scope", "round")
		var scope_id: int = sim().round_number if scope == "round" else sim().action_number if scope == "action" else chain_id if scope == "chain" else 0
		var limit_key := "%s:%s:%s:%d" % [owner.entity_id, binding.limit.get("id", binding.binding_id), scope, scope_id]
		if binding.limit.has("count") and int(limits.get(limit_key, 0)) + int(pending_limits.get(limit_key, 0)) >= int(binding.limit.count): continue
		var selected: Array[BattleUnit] = []
		var group_key := "%s:%s" % [owner.entity_id, binding.group]
		var groups: Dictionary = context.get("groups", {})
		if binding.group != &"" and groups.has(group_key): selected.assign(groups[group_key])
		else:
			selected = binding.target.select(owner, sim(), context)
			if binding.group != &"": groups[group_key] = selected.duplicate()
		var maximum := int(binding.effect.parameters.get("max_targets", selected.size()))
		if binding.effect.kind == &"shared_ward": maximum = 1
		if selected.size() > maximum:
			selected = selected.duplicate()
			selected.resize(maximum)
		var applied := false
		var pending_start := pending_extras.size()
		for target: BattleUnit in selected:
			if not target.is_alive() and not binding.target.include_dead: continue
			var hp_before := target.current_hp
			var morale_before := target.current_morale
			var mark: String = binding.effect.parameters.get("imprint", "")
			var previous_wards: Array = state(target).get("ward", []).duplicate() if mark == "守望" else []
			var erosion := binding.effect.kind in [&"armor_down", &"magic_down"]
			var sources: Dictionary = state(target).get(binding.effect.kind, {}).get("sources", {}) if erosion else {}
			context["previous_success"] = binding.effect.execute(self, owner, target, binding, context)
			if binding.effect.kind == &"heal" and target.current_hp > hp_before:
				links.on_heal(owner,target,hp_before,mark)
			if erosion and context.previous_success:
				imprints.record_source(target, binding.effect.kind, owner, sources)
			if not mark.is_empty() and context.previous_success:
				imprints.after_effect(mark, owner, target, context, hp_before, morale_before, previous_wards)
			if trace_enabled and context.previous_success and trigger == &"damage" and String(binding.binding_id).begins_with("成装·"):
				# Damage modifiers are evaluated before hit/ward resolution.
				if not context.has("gear_effects"): context.gear_effects = []
				context.gear_effects.append(String(binding.binding_id).get_slice("/",0) + " " + binding.effect.label())
			elif trace_enabled and context.previous_success and mark not in ["合击","传令","蓄势","接力"]:
				var label := binding.effect.label()
				var origin := String(binding.binding_id).get_slice("/",0)
				if origin.begins_with("锻印·") or origin.begins_with("成装·"): label = origin + " " + label
				presentation.append({"source":owner.entity_id,"target":target.entity_id,
					"kind":binding.effect.kind,"label":label,
					"hp":target.current_hp-hp_before,"morale":target.current_morale-morale_before})
			applied = bool(context.previous_success) or applied
		if applied or binding.limit.get("consume", "success") == "attempt":
			if binding.effect.kind == &"extra":
				_extra_batch += 1
				pending_limits[limit_key] = int(pending_limits.get(limit_key, 0)) + 1
				for index in range(pending_start, pending_extras.size()):
					pending_extras[index].limit_key = limit_key
					pending_extras[index].limit_batch = _extra_batch
			else: limits[limit_key] = int(limits.get(limit_key, 0)) + 1

func matches(condition: Dictionary, owner: BattleUnit, context: Dictionary) -> bool:
	var target: BattleUnit = context.get("target")
	for key: String in condition:
		var value = condition[key]
		match key:
			"ultimate_period":
				if not context.get("ultimate", false) or (int(context.get("ultimate_count", 0)) - 1) % maxi(1, int(value)) != 0: return false
			"targets_min":
				if int(context.get("target_count", 0)) < int(value): return false
			"targets_exact":
				if int(context.get("target_count", 0)) != int(value): return false
			"extra":
				if bool(context.get("extra", false)) != bool(value): return false
			"kill":
				if int(context.get("kills", 0)) == 0: return false
			"target_status":
				if target == null or not state(target).has(value): return false
			"control_kind":
				if context.get("status_id",&"") != value: return false
			"target_controlled":
				if target == null or target.is_controlled != bool(value): return false
			"self_taunt":
				if not state(owner).has("taunt") and context.get("taunted") != owner.entity_id: return false
			"primary":
				if target != context.get("primary"): return false
			"first_spirit":
				if owner.spirit_transform_count != 1: return false
			"outnumbered":
				var allies := 0
				var enemies := 0
				for unit: BattleUnit in sim().units:
					if not unit.is_alive(): continue
					if unit.team_id == owner.team_id: allies += 1
					else: enemies += 1
				if (allies < enemies) != bool(value): return false
			"previous_success":
				if not context.get("previous_success", false): return false
	return true

func apply_effect(effect: EffectKeyword, owner: BattleUnit, target: BattleUnit, binding: SkillBinding, context: Dictionary) -> bool:
	return effect.execute(self, owner, target, binding, context)

func add_charges(pool: Array, amount: int, capacity: int, owner: BattleUnit, expires: int, relic: StringName = &"") -> bool:
	var added := false
	for index in range(amount):
		if pool.size() < capacity:
			var charge := {"owner": owner.entity_id, "expires": expires}
			if relic != &"": charge.relic = relic
			pool.append(charge)
			added = true
		else:
			pool.sort_custom(func(a, b): return a.expires < b.expires)
			pool[0].expires = expires
	pool.sort_custom(func(a, b): return a.expires < b.expires)
	return added

func stun(owner: BattleUnit, target: BattleUnit, parameters: Dictionary, context: Dictionary) -> bool:
	if not target.is_alive(): return false
	if control_round.get(target.entity_id, -1) == sim().round_number:
		if parameters.get("fallback_drain", 0) > 0:
			target.try_spend_morale(mini(int(parameters.fallback_drain), target.current_morale))
			return true
		return false
	if target.is_controlled: return false
	var chance := float(parameters.get("chance", 1.0))
	if chance < 1.0 and sim()._rng.randf() >= chance: return false
	var blocked: bool = not state(target).get("control_guard", []).is_empty()
	if blocked: links.protect(target,state(target).control_guard.pop_front())
	else:
		control_round[target.entity_id] = sim().round_number
		state(target).stun = {"expires": sim().round_number + 1}
		target.add_status(BattleUnit.StatusEffect.CONTROL, &"keyword_stun")
	control_event(owner, target, blocked, context)
	return not blocked if parameters.get("actual_only", false) else true

static func control_name(event: Dictionary) -> String:
	return {&"ultimate_seal":"封技",&"spirit_seal":"封灵"}.get(event.get("status_id",&"stun"),"眩晕")

# These grants have their own timing and one-use budget. The normal item
# binding still owns the separate damage or healing effect.
func equipment_morale(wearer: BattleUnit, gear: String, source: StringName, event_action := -1) -> void:
	if not wearer.is_alive() or not wearer.pending_gear_morale.has(gear): return
	var label: String = wearer.pending_gear_morale[gear]
	wearer.pending_gear_morale.erase(gear)
	var gained := wearer.gain_morale(25)
	sim()._record({"type":&"equipment_morale","gear":gear,"entity":wearer.entity_id,
		"source":source,"label":label,"amount":gained}, event_action)

func control_event(owner: BattleUnit, target: BattleUnit, blocked: bool, context: Dictionary, status_id: StringName = &"stun") -> void:
	if soul_round.get(target.entity_id, -1) != sim().round_number:
		soul_round[target.entity_id] = sim().round_number
		pending_souls.append({"team": owner.team_id, "amount": 2, "mode": &"control", "source": target.entity_id})
	sim()._record({"type": &"control_blocked" if blocked else &"control_applied", "owner": owner.entity_id, "target": target.entity_id, "status_id":status_id})
	sim().relic_runtime.after_control(owner, target, blocked)
	if status_id == &"stun" and not blocked and owner.team_id != target.team_id:
		for ally: BattleUnit in sim().units:
			if ally.team_id == owner.team_id and ally != owner:
				equipment_morale(ally,"R08",owner.entity_id)
	var nested := context.duplicate()
	nested.target = target
	nested.status_id = status_id
	emit(&"control_blocked" if blocked else &"control_applied", owner, nested)
func immunities(targets_list: Array[BattleUnit], hit_flags: Array[bool], actor: BattleUnit, pierced: Dictionary = {}) -> Dictionary:
	var result := {}
	var protected: Array[BattleUnit] = []
	for index in range(targets_list.size()):
		if hit_flags[index] and not pierced.get(targets_list[index].entity_id, false): protected.append(targets_list[index])
	if protected.is_empty(): return result
	var pool: Array = shared.get(protected[0].team_id, [])
	if not pool.is_empty() and sim().rules.shared_ward_scope == "action":
		var charge: Dictionary = pool.pop_front()
		for unit: BattleUnit in protected: result[unit.entity_id] = true
		immune_event(protected, charge, true, actor)
	else:
		var gained := 0
		for unit: BattleUnit in protected:
			if not pool.is_empty():
				result[unit.entity_id] = true
				immune_event([unit], pool.pop_front(), true, actor, gained < 6)
				gained += 2
				continue
			var personal: Array = state(unit).get("ward", [])
			if personal.is_empty(): continue
			result[unit.entity_id] = true
			immune_event([unit], personal.pop_front(), false, actor, gained < 6)
			gained += 2
	return result

func immune_event(protected: Array[BattleUnit], charge: Dictionary, is_shared: bool, attacker: BattleUnit, gives_soul: bool = true) -> void:
	var ids: Array[StringName] = []
	for unit: BattleUnit in protected: ids.append(unit.entity_id)
	sim()._record({"type": &"immunity_consumed", "shared": is_shared, "protected": ids, "owner": charge.owner})
	links.on_immune(protected,charge,attacker)
	if gives_soul: pending_souls.append({"team": protected[0].team_id, "amount": 2, "mode": &"immunity", "source": protected[0].entity_id})
	for unit: BattleUnit in protected:
		var ctx := current.duplicate()
		ctx.target = unit
		ctx.attacker = attacker
		emit(&"immune", unit, ctx)
		if not is_shared: imprints.consume_ward(charge, unit)
		equipment_morale(unit,"R13",charge.owner)
		if not is_shared and not charge.has("relic"):
			# Choose living recipients after a group attack has resolved all its targets.
			if current.get("target_count",0) > 1:
				if not current.has("ward_rewards"): current.ward_rewards = []
				current.ward_rewards.append([charge.owner,unit,attacker])
			else:
				emit(&"owned_immune",sim()._find_entity(charge.owner),ctx)

func finish_wards() -> void:
	for reward: Array in current.get("ward_rewards",[]):
		var ctx := current.duplicate()
		ctx.target = reward[1]
		ctx.attacker = reward[2]
		emit(&"owned_immune",sim()._find_entity(reward[0]),ctx)
	current.erase("ward_rewards")

func prepare_bonuses(actor: BattleUnit) -> void:
	for pair: Array in [["damage_buff", "damage_bonus"], ["power_buff", "power_bonus"], ["break_buff", "break_bonus"]]:
		if state(actor).has(pair[0]):
			current[pair[1]] = float(current.get(pair[1], 0)) + float(state(actor)[pair[0]].amount)
			state(actor).erase(pair[0])
	emit(&"power", actor, current)

func options(actor: BattleUnit, target: BattleUnit) -> Dictionary:
	var ctx := current.duplicate()
	ctx.target = target
	ctx.reduction = 0.0
	emit(&"damage", actor, ctx)
	emit(&"defense", target, ctx)
	ctx.armor_down = float(state(target).get("armor_down", {}).get("amount", 0))
	ctx.magic_down = float(state(target).get("magic_down", {}).get("amount", 0))
	return ctx

func after_action(actor: BattleUnit) -> void:
	emit(&"after", actor, current)
	if current.ultimate: imprints.after_ultimate(actor)
	if current.target_count > 0:
		pending_souls.append({"team": actor.team_id, "amount": mini(3, int(current.target_count)), "mode": &"targets", "source": actor.entity_id})
	var request: Dictionary = current.request
	if request.has("granted_by"):
		emit(&"grant_completed", sim()._find_entity(request.granted_by), current)

func flush_souls() -> void:
	for gain: Dictionary in pending_souls:
		sim()._award_spirit_souls(gain.team, gain.amount, gain.mode, gain.source)
	pending_souls.clear()

func flush_extras(root_action: int) -> int:
	var granted := 0
	var counted := {}
	for item: Dictionary in pending_extras:
		if item.target.is_alive() and item.owner != null:
			var kind: StringName = item.get("kind", &"skill")
			var id := StringName("锻印·" + String(item.mark)) if item.has("mark") else &"keyword_extra"
			sim()._grant_extra(item.owner, item.target, id, root_action, kind == &"imprint", kind, item.parameters)
			granted += 1
			var key: String = item.get("limit_key", "")
			var batch: int = item.get("limit_batch", -1)
			if not key.is_empty() and not counted.has(batch):
				limits[key] = int(limits.get(key, 0)) + 1
				counted[batch] = true
	pending_extras.clear()
	pending_limits.clear()
	return granted

func describe(unit: BattleUnit) -> String:
	var lines: PackedStringArray = []
	for status in unit.status_instances:
		lines.append("%s：至第%d回合结束" % [status.definition.label, status.expires])
	var values := state(unit)
	for kind: String in values:
		if values[kind] is Array:
			if not values[kind].is_empty(): lines.append("%s：%d 层" % ["攻击免疫" if kind == "ward" else "控制保护", values[kind].size()])
		elif kind == "taunt": lines.append("嘲讽：剩余%d次攻击" % int(values[kind].amount))
		elif values[kind].has("amount"): lines.append(EffectKeyword.from_data({"kind": kind, "amount": values[kind].amount}).label())
	if links.pierce.has(unit.entity_id): lines.append("下次攻击穿透主目标免疫")
	if links.bound.has(unit.entity_id): lines.append("缚敌刻印 · 队友追击可禁疗")
	var pool: Array = shared.get(unit.team_id, [])
	if not pool.is_empty(): lines.append("全队共御：共享%d次" % pool.size())
	return "\n".join(lines)

func commit_skill(actor: BattleUnit, payload: AttackPayload) -> void:
	var key := "%s:%s" % [actor.entity_id, payload.skill_id]
	skill_counts[key] = int(skill_counts.get(key, 0)) + 1
	current.ultimate_count = skill_counts[key]

func pierces(actor: BattleUnit, target: BattleUnit) -> bool:
	var context := current.duplicate()
	context.target = target
	emit(&"pre_immunity", actor, context)
	return links.take_pierce(actor,target) or bool(context.get("immunity_pierce", false))

func apply_control_status(owner: BattleUnit, target: BattleUnit, definition: BattleStatusDefinition, parameters: Dictionary, context: Dictionary) -> bool:
	if not target.is_alive() and not definition.permits_dead_target: return false
	var expires: int = sim().round_number + (int(parameters.get("rounds", 1)) - 1 if definition.status_id == &"spirit_seal" else 1)
	var existing: BattleStatusInstance
	var already := false
	for status in target.status_instances:
		if status.definition.status_id == definition.status_id:
			already = true
			if status.source == owner.entity_id: existing = status
	if existing != null:
		existing.expires = maxi(existing.expires, expires)
		return true
	var blocked: bool = not already and not state(target).get("control_guard", []).is_empty()
	if blocked: links.protect(target,state(target).control_guard.pop_front())
	else:
		var instance := BattleStatusInstance.new()
		instance.definition = definition
		instance.source = owner.entity_id
		instance.expires = expires
		target.status_instances.append(instance)
	if not already: control_event(owner, target, blocked, context, definition.status_id)
	return not blocked

func remove_dead_sources() -> void:
	for owner: BattleUnit in sim().units:
		if not owner.is_alive():
			for target: BattleUnit in sim().units: target.remove_status_source(owner.entity_id)
