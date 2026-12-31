class_name BattleSimulation
extends RefCounted
## One step executes a normal opportunity or a queued extra action.

const ALLY: StringName = &"ally"
const ENEMY: StringName = &"enemy"
const PATTERNS := preload("res://scripts/skills/workshop_patterns.gd")

var formation: FormationDefinition
var rules: BattleRules
var units: Array[BattleUnit] = []
var events: Array[Dictionary] = []
var round_number: int = 0
var action_number: int = 0
var first_team: StringName = ALLY
var team_speeds: Dictionary = {}
var phase: StringName = &"preparation"
var result: StringName = &""
var last_error: String = ""
var battle_seed: int = 0
var overtime_active: bool = false
var effects: KeywordRuntime
const ORDER_RUNTIME := preload("res://scripts/battle/field_order_runtime.gd")
const CHALLENGE_RUNTIME := preload("res://scripts/battle/challenge_runtime.gd")
var challenge := CHALLENGE_RUNTIME.new()
var field_order := ORDER_RUNTIME.new()
var encounter_buff_runtime = preload("res://scripts/battle/encounter_buff_runtime.gd").new()
var relic_runtime = preload("res://scripts/relics/relic_battle_runtime.gd").new()

var _rng := RandomNumberGenerator.new()
var _orders: Dictionary = {}
var _remaining: Dictionary = {}
var _cursors: Dictionary = {}
var _current_team: StringName
var _skip_once: Dictionary = {}
var _extra_actions: Array[Dictionary] = []
var _extra_sequence: int = 0
var _reported_deaths: Dictionary = {}
var _first_death_souls: Dictionary = {}


func start(ally: Dictionary, enemy: Dictionary, seed_value: int, relic_ids: Array[StringName] = []) -> bool:
	if phase == &"running":
		last_error = "Battle already running"
		return false
	last_error = _validate(ally, enemy)
	if not last_error.is_empty():
		return false
	units.clear()
	events.clear()
	_skip_once.clear()
	_extra_actions.clear()
	_extra_sequence = 0
	_reported_deaths.clear()
	_first_death_souls.clear()
	_orders = {ALLY: [], ENEMY: []}
	team_speeds = {ALLY: 0, ENEMY: 0}
	round_number = 0
	action_number = 0
	result = &""
	overtime_active = false
	battle_seed = seed_value
	_rng.seed = seed_value
	effects = KeywordRuntime.new()
	effects.setup(self)
	for team: StringName in [ALLY, ENEMY]:
		var placements: Dictionary = ally if team == ALLY else enemy
		for slot: int in formation.slots_for(team):
			if not placements.has(slot):
				continue
			var recruit: RunUnit = placements[slot]
			var fighter := BattleUnit.create_from_run(
				recruit, StringName("%s:%d" % [team, slot]), team, StringName(str(slot)),
				-1, rules.initial_morale
			)
			if fighter.ultimate_threshold != PATTERNS.CHARGED_ULTIMATE:
				fighter.ultimate_threshold = rules.ultimate_threshold
				fighter.ultimate_cost = rules.ultimate_cost
			units.append(fighter)
			_orders[team].append(fighter)
			team_speeds[team] = int(team_speeds[team]) + fighter.get_stats().speed
	first_team = ALLY if int(team_speeds[ALLY]) > int(team_speeds[ENEMY]) else ENEMY
	if int(team_speeds[ALLY]) == int(team_speeds[ENEMY]):
		first_team = ALLY if _rng.randf() < 0.5 else ENEMY
	if not BattleEntrySetup.apply(units):
		last_error = "Entry setup failed"
		return false
	phase = &"running"
	_record({"type": &"battle_started", "seed": battle_seed,
		"first_team": first_team, "team_speeds": team_speeds.duplicate()})
	encounter_buff_runtime = preload("res://scripts/battle/encounter_buff_runtime.gd").new()
	var buff_source: RunUnit = enemy.values()[0]
	encounter_buff_runtime.setup(self, buff_source.encounter_buffs)
	field_order = ORDER_RUNTIME.new()
	field_order.setup(self,buff_source.field_order)
	challenge = CHALLENGE_RUNTIME.new()
	challenge.setup(self, buff_source.challenge)
	relic_runtime = preload("res://scripts/relics/relic_battle_runtime.gd").new()
	relic_runtime.setup(self, relic_ids)
	_begin_round()
	for hostile in [false, true]:
		if hostile: field_order.prepare_defense()
		for fighter: BattleUnit in units:
			effects.emit(&"entry", fighter, {"groups": {}, "hostile_phase": hostile})
	relic_runtime.apply_entry()
	field_order.enter()
	challenge.enter()
	return true


func _validate(ally: Dictionary, enemy: Dictionary) -> String:
	if formation == null or not formation.validation_errors().is_empty():
		return "Invalid formation"
	if rules == null or not rules.validation_errors().is_empty():
		return "Invalid rules"
	for team in [ALLY, ENEMY]:
		var party: Dictionary = ally if team == ALLY else enemy
		if party.is_empty():
			return "Both teams need at least one fighter"
		var ids: Array[StringName] = []
		var spirit_media := 0
		for key: Variant in party:
			if not key is int or int(key) not in formation.slots_for(team):
				return "Placement outside formation"
			var recruit := party[key] as RunUnit
			if recruit == null or recruit.run_unit_id in ids:
				return "Invalid or duplicate recruit"
			ids.append(recruit.run_unit_id)
			if recruit.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM:
				spirit_media += 1
				if spirit_media > 1:
					return "Each team can field at most one spirit medium"
			if recruit.get_resource_profile().morale_capacity < rules.initial_morale:
				return "Morale capacity is below required initial morale"
			if recruit.get_basic_skill() == null or recruit.get_ultimate_skill() == null:
				return "Fighter needs basic and ultimate skills"
			for skill: String in recruit.imprints:
				if not PATTERNS.compatible(recruit, skill, recruit.imprints[skill]):
					return "Incompatible skill imprint"
	return ""


func step() -> Dictionary:
	if phase != &"running":
		return {}
	# Reconcile each death life-cycle; only the first one per entity generates souls.
	var boundary_deaths: Array[BattleUnit] = []
	for fighter: BattleUnit in units:
		if not fighter.is_alive() and _note_death(fighter, &"external"):
			boundary_deaths.append(fighter)
	var boundary_spirits: Array[Dictionary] = []
	if not boundary_deaths.is_empty():
		if _extra_actions.is_empty(): effects.begin_chain()
	if not boundary_deaths.is_empty() or _has_spirit_release():
		boundary_spirits = _settle_spirits(null, false, boundary_deaths, action_number)
	if _check_victory():
		return {}
	effects.flush_extras(action_number)
	_queue_spirit_actions(boundary_spirits)
	var request := _take_extra_request()
	var is_extra := not request.is_empty()
	var actor: BattleUnit = _find_entity(request.actor) if is_extra else _take_next(_current_team)
	if not is_extra:
		if actor == null:
			_current_team = _other(_current_team)
			actor = _take_next(_current_team)
		if actor == null:
			if challenge.grant_reinforcement(): return step()
			_record({"type": &"round_ended"})
			_begin_round()
			var round_spirits: Array[Dictionary] = []
			if _has_spirit_release(): round_spirits = _settle_spirits(null, false, [], action_number)
			if _check_victory(): return {}
			effects.flush_extras(action_number)
			_queue_spirit_actions(round_spirits)
			if not _extra_actions.is_empty(): return step()
			actor = _take_next(_current_team)
	if actor == null:
		last_error = "No legal action after round initialization"
		_finish(&"error")
		return {}
	if not is_extra:
		_remaining.erase(actor.entity_id)
	# Extra actions never advance or replace the saved normal-side cursor.
	var next_team := _current_team if is_extra else _other(_current_team)
	if actor.is_controlled or (not is_extra and _skip_once.has(actor.entity_id)):
		effects.consume_stun(actor)
		if not is_extra:
			_skip_once.erase(actor.entity_id)
		var skipped := _record({"type": &"action_skipped", "actor": actor.entity_id,
			"actor_name": actor.display_name, "reason": &"controlled", "consumes_normal": not is_extra,
			"source": &"extra" if is_extra else &"normal", "extra_kind": request.get("extra_kind", &""),
			"team": actor.team_id, "root_action": request.get("root_action", action_number),
			"cause_action": request.get("cause_action", 0), "granted_by": request.get("granted_by", &""),
			"grant_id": request.get("grant_id", 0)})
		_current_team = next_team
		return skipped
	if is_extra and actor.pending_gear_morale.has("B01"):
		var grantor := _find_entity(request.get("granted_by",&""))
		if grantor != null and grantor != actor and grantor.team_id == actor.team_id:
			# This opportunity survived control. Its skill has yet to be chosen.
			effects.equipment_morale(actor,"B01",grantor.entity_id,action_number + 1)
	var ultimate := actor.current_morale >= actor.ultimate_threshold and (
		actor.current_morale >= actor.ultimate_cost
	)
	if ultimate and actor.blocks(&"ultimate"):
		ultimate = false
		_record({"type": &"ultimate_sealed", "actor": actor.entity_id, "morale": actor.current_morale}, action_number + 1)
	var payload := actor.prepare_ultimate_attack() if ultimate else actor.prepare_basic_attack()
	effects.begin_action(actor, ultimate, request)
	if not ultimate and request.get("precision", false):
		payload.target_keyword = TargetKeyword.from_data({"mode": "enemy_morale", "uncontrolled_first": true, "fallback_default": true})
		payload.scaling_value = actor.get_stats().physical_attack
		payload.damage_type = AttackPayload.DamageType.PHYSICAL
		payload.multiplier = 1.0
		payload.base_power = float(payload.scaling_value)
	var target: BattleUnit
	var targets_list: Array[BattleUnit] = []
	if payload.deals_damage:
		targets_list = effects.targets(actor, payload)
		target = targets_list[0] if not targets_list.is_empty() else null
	elif payload.extra_action_target == AttackPayload.ExtraActionTarget.SELF:
		target = actor
	elif payload.extra_action_target == AttackPayload.ExtraActionTarget.ADJACENT_FRONT:
		target = select_adjacent_front(actor)
	else:
		var receivers := payload.target_keyword.select(actor, self)
		target = receivers[0] if not receivers.is_empty() else null
	if payload.deals_damage and target == null:
		_check_victory()
		return {}
	# Count completed skill attempts, including MISS, but not controlled skips.
	action_number += 1
	effects.commit_skill(actor, payload)
	if not overtime_active and action_number > rules.max_actions:
		_activate_overtime(&"actions")
	var actor_before := actor.current_morale
	var target_before := target.current_morale if target != null else 0
	var hp_before := target.current_hp if target != null else 0
	if ultimate:
		actor.try_spend_morale(actor.ultimate_cost)
	var damage := {"outcome": &"SUPPORT", "damage": 0, "base_power": 0.0,
		"hit": &"not_checked", "block": &"not_checked", "critical": &"not_checked"}
	var hp_lost := 0
	var resolutions: Array[Dictionary] = []
	var damage_deaths: Array[BattleUnit] = []
	# Consume previous "next attack" charges before granting new ones.
	if payload.deals_damage: effects.prepare_bonuses(actor)
	effects.emit(&"after", actor, effects.current, true)
	if payload.deals_damage:
		effects.current.fallen = damage_deaths
		var pierced := {}
		var spearhead := field_order.leads_attack(actor)
		for victim: BattleUnit in targets_list:
			pierced[victim.entity_id] = effects.pierces(actor, victim) or (spearhead and victim == target)
		var hit_flags: Array[bool] = []
		var hit_traces: Array[Dictionary] = []
		# Preflight only for shared protection; ordinary single-target RNG stays compatible.
		var shared_active: bool = not effects.shared.get(target.team_id, []).is_empty()
		# A secondary target may consume the last shared charge during preflight.
		var pierced_order := field_order.would_pierce(pierced,shared_active)
		if shared_active:
			for victim: BattleUnit in targets_list:
				var trace := {}
				hit_flags.append(DamageResolver._roll(clampf(actor.get_stats().hit_rate - victim.get_stats().evasion_rate, 0, 1), _rng, trace, "hit"))
				hit_traces.append(trace)
		var immunities: Dictionary = effects.immunities(targets_list, hit_flags, actor, pierced) if shared_active else {}
		for index: int in range(targets_list.size()):
			var victim := targets_list[index]
			var options := {}
			if shared_active:
				options.hit_passed = hit_flags[index]
				options.hit_roll = hit_traces[index].hit_roll
				options.immune = immunities.has(victim.entity_id)
			elif not pierced[victim.entity_id] and not effects.state(victim).get("ward", []).is_empty():
				var trace := {}
				var passed := DamageResolver._roll(clampf(actor.get_stats().hit_rate - victim.get_stats().evasion_rate, 0, 1), _rng, trace, "hit")
				options.hit_passed = passed
				options.hit_roll = trace.hit_roll
				if passed:
					effects.immune_event([victim], effects.state(victim).ward.pop_front(), false, actor, int(effects.current.get("immune_souls", 0)) < 6)
					effects.current.immune_souls = int(effects.current.get("immune_souls", 0)) + 2
					options.immune = true
			# Check hit and protection exactly once before applying skill statuses.
			if not options.has("hit_passed"):
				var trace := {}
				options.hit_passed = DamageResolver._roll(clampf(actor.get_stats().hit_rate - victim.get_stats().evasion_rate, 0, 1), _rng, trace, "hit")
				options.hit_roll = trace.hit_roll
			var hit_context := effects.current.duplicate()
			hit_context.had_breach = effects.state(victim).has("armor_down") or effects.state(victim).has("magic_down")
			hit_context.target = victim
			hit_context.attacker = actor
			if options.hit_passed and not options.get("immune", false):
				effects.emit(&"hit", actor, hit_context, true)
				if index == 0 and request.get("stun", false):
					var key := "%s:granted_stun:%d" % [actor.entity_id, round_number]
					if not effects.limits.has(key) and effects.stun(actor, victim, {"actual_only": true}, hit_context): effects.limits[key] = 1
			options.merge(effects.options(actor, victim))
			options["encounter_multiplier"] = encounter_buff_runtime.damage_multiplier(actor, victim, is_extra, ultimate, payload.damage_type) * relic_runtime.damage_factor(actor, victim, is_extra, ultimate)
			var order_effect := field_order.adjust(actor,victim,payload,options)
			var original_power := payload.base_power
			if index > 0 and payload.secondary_multiplier >= 0: payload.base_power = payload.scaling_value * payload.secondary_multiplier
			var resolved := DamageResolver.resolve(actor, victim, payload, rules, _rng, options)
			if pierced[victim.entity_id]: resolved["immunity_pierce"] = true
			if spearhead and victim == target: order_effect = "号令增伤 · 穿透"
			payload.base_power = original_power
			var lost := victim.apply_damage(int(resolved.damage))
			if lost > 0:
				if options.has("imprint_combo"):
					effects.imprints.commit_combo(actor, victim, options.imprint_combo)
				if pierced_order and victim == field_order.leader: field_order.on_pierced()
				if not order_effect.is_empty(): resolved["field_order"] = order_effect
				for label: String in options.get("gear_effects",[]):
					effects.presentation.append({"source":actor.entity_id,"target":victim.entity_id,
						"kind":&"equipment","label":label,"hp":0,"morale":0})
			encounter_buff_runtime.on_hit(victim, lost, int(request.get("root_action", action_number)))
			relic_runtime.after_resolution(victim, resolved)
			resolutions.append({"target": victim.entity_id, "target_name": victim.display_name, "resolution": resolved, "hp_lost": lost, "hp_after_hit": victim.current_hp, "killed": not victim.is_alive()})
			if index == 0:
				damage = resolved
				hp_lost = lost
			if not victim.is_alive():
				damage_deaths.append(victim)
				effects.current.kills += 1
			elif resolved.outcome not in [&"MISS", &"IMMUNE"]:
				if lost > 0: effects.links.follow_control(actor,victim)
				victim.gain_morale(rules.hit_received_morale)
				effects.emit(&"hit", actor, hit_context)
				if resolved.outcome == &"BLOCK": effects.emit(&"block", victim, hit_context)
	if not ultimate:
		actor.gain_morale(rules.basic_attack_morale)
	effects.finish_wards()
	effects.links.after_hits(actor,resolutions)
	effects.after_action(actor)
	var event := _record({
		"type": &"attack" if payload.deals_damage else &"skill",
		"source": &"extra" if is_extra else &"normal", "consumes_normal": not is_extra,
		"extra_kind": request.get("extra_kind", &""),
		"grant_id": request.get("grant_id", 0),
		"cause_action": request.get("cause_action", 0),
		"root_action": request.get("root_action", action_number),
		"granted_by": request.get("granted_by", &""),
		"actor": actor.entity_id, "actor_name": actor.display_name, "team": actor.team_id,
		"target": target.entity_id if target != null else &"",
		"target_name": target.display_name if target != null else "无有效目标",
		"actor_slot": int(String(actor.slot_id)),
		"target_slot": int(String(target.slot_id)) if target != null else -1,
		"skill_id": payload.skill_id, "ultimate": ultimate, "resolution": damage,
		"ultimate_threshold": actor.ultimate_threshold, "morale_spent": actor.ultimate_cost if ultimate else 0,
		"hp_before": hp_before, "hp_after": target.current_hp if target != null else 0, "hp_lost": hp_lost,
		"actor_morale_before": actor_before, "actor_morale_after": actor.current_morale,
		"target_morale_before": target_before,
		"target_morale_after": target.current_morale if target != null else 0,
		"deals_damage": payload.deals_damage,
		"targets": resolutions, "target_count": targets_list.size(),
		"overtime": overtime_active,
	})
	var deaths: Array[BattleUnit] = []
	for victim: BattleUnit in damage_deaths:
		if _note_death(victim, &"damage"): deaths.append(victim)
	# An actor always completes this cost, even when its attack defeated the last enemy.
	# Resolve both deaths before checking victory, allowing a mutual defeat to be a draw.
	var actor_hp_before := actor.current_hp
	var direct_loss := 0
	if overtime_active:
		var actor_max_hp := actor.get_stats().max_hp
		var requested := ceili(float(actor_max_hp) * rules.overtime_hp_loss_ratio)
		direct_loss = actor.lose_hp_directly(requested)
		_record({"type": &"overtime_hp_lost", "entity": actor.entity_id,
			"actor_name": actor.display_name, "team": actor.team_id,
			"max_hp": actor_max_hp, "requested_hp_loss": requested, "hp_lost": direct_loss,
			"hp_before": actor_hp_before, "hp_after": actor.current_hp,
			"cause_action": action_number})
		if not actor.is_alive() and _note_death(actor, &"overtime"):
			deaths.append(actor)
	event["actor_hp_before_cost"] = actor_hp_before
	event["actor_hp_after_cost"] = actor.current_hp
	event["direct_hp_lost"] = direct_loss
	event["extra_granted"] = false
	event["extra_count"] = 0
	var spirit_actions := _settle_spirits(actor, is_extra, deaths, int(event.root_action))
	encounter_buff_runtime.after_action(actor, is_extra, int(event.root_action), resolutions)
	relic_runtime.after_action(actor, is_extra, int(event.root_action), resolutions, ultimate)
	_current_team = next_team
	if not _check_victory():
		event["extra_count"] = effects.flush_extras(int(event.root_action))
		event["extra_granted"] = int(event.extra_count) > 0
		if payload.extra_action_target != AttackPayload.ExtraActionTarget.NONE:
			var receiver := actor if payload.extra_action_target == AttackPayload.ExtraActionTarget.SELF else select_adjacent_front(actor)
			if receiver != null and receiver.is_alive():
				_grant_extra(actor, receiver, payload.skill_id, int(event.root_action))
				event["extra_granted"] = true
				event["extra_count"] += 1
			else:
				_record({"type": &"extra_action_not_granted", "actor": actor.entity_id,
					"skill_id": payload.skill_id, "reason": &"no_live_recipient", "cause_action": action_number})
		_queue_spirit_actions(spirit_actions)
	return event


func _note_death(fighter: BattleUnit, reason: StringName) -> bool:
	if int(_reported_deaths.get(fighter.entity_id, -1)) == fighter.death_count:
		return false
	_reported_deaths[fighter.entity_id] = fighter.death_count
	if fighter == field_order.leader and fighter.death_count == 1: field_order.dismiss()
	for target: BattleUnit in units: target.remove_status_source(fighter.entity_id)
	_remaining.erase(fighter.entity_id)
	_record({"type": &"unit_died", "entity": fighter.entity_id, "team": fighter.team_id,
		"reason": reason, "death_count": fighter.death_count, "cause_action": action_number})
	return true


func _has_spirit_release() -> bool:
	return units.any(func(unit: BattleUnit): return unit.spirit_release_pending)


func _settle_spirits(actor: BattleUnit, is_extra: bool, deaths: Array[BattleUnit], root_action: int) -> Array[Dictionary]:
	effects.remove_dead_sources()
	encounter_buff_runtime.after_deaths(deaths)
	challenge.after_deaths(deaths)
	# Batch all gains before transformation: the prepared skill never changes midway.
	var activations: Array[Dictionary] = []
	effects.flush_souls()
	for dead: BattleUnit in deaths:
		if not _first_death_souls.has(dead.entity_id):
			_first_death_souls[dead.entity_id] = true
			_award_spirit_souls(dead.team_id, 1, &"first_death", dead.entity_id)
	if actor != null:
		_award_spirit_souls(actor.team_id, 2 if is_extra else 1,
			&"extra_action" if is_extra else &"action", actor.entity_id)
	for fighter: BattleUnit in units:
		fighter.spirit_release_pending = false
		while fighter.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM and fighter.spirit_souls >= fighter.spirit_threshold:
			var hp_before := fighter.current_hp
			var was_dead := not fighter.is_alive()
			var was_controlled := fighter.is_controlled
			var was_healing_blocked := fighter.is_healing_blocked
			if not fighter.trigger_spirit():
				break
			var cleared_skip := _skip_once.erase(fighter.entity_id)
			var activation := _record({"type": &"spirit_transformed", "entity": fighter.entity_id,
				"actor_name": fighter.display_name, "team": fighter.team_id,
				"souls_spent": fighter.spirit_threshold, "souls_after": fighter.spirit_souls,
				"transform_count": fighter.spirit_transform_count, "cause_action": action_number,
				"root_action": root_action, "hp_before": hp_before, "hp_after": fighter.current_hp,
				"hp_restored": fighter.current_hp - hp_before, "revived": was_dead,
				"cleared_control": was_controlled or cleared_skip,
				"cleared_healing_block": was_healing_blocked, "immediate_granted": false})
			activations.append(activation)
			effects.emit(&"spirit", fighter, {"groups": {}})
			relic_runtime.on_spirit(fighter)
	return activations


func _queue_spirit_actions(activations: Array[Dictionary]) -> void:
	# Push in reverse so simultaneous activations keep deterministic unit order.
	for index: int in range(activations.size() - 1, -1, -1):
		var activation := activations[index]
		var fighter := _find_entity(activation.entity)
		if fighter != null and fighter.is_alive():
			_grant_extra(fighter, fighter, &"spirit_activation", int(activation.root_action), true, &"spirit")
			activation["immediate_granted"] = true


func _award_spirit_souls(team: StringName, amount: int, reason: StringName, source: StringName) -> void:
	for fighter: BattleUnit in units:
		if fighter.team_id != team:
			continue
		if reason not in [&"first_death",&"spirit_chime"]:
			var mode := &"action" if reason in [&"action", &"extra_action"] else reason
			if fighter.soul_mode != mode and not (fighter.soul_mode == &"chain" and mode == &"action"): continue
		var requested := amount
		if reason == &"first_death": requested = fighter.first_death_souls
		elif reason != &"spirit_chime" and fighter.soul_mode == &"chain": requested = mini(fighter.soul_chain_cap, int(effects.chain_actions.get(source, 1)))
		var before := fighter.spirit_souls
		var gained := fighter.gain_spirit_souls(requested)
		if gained > 0:
			_record({"type": &"spirit_souls_gained", "entity": fighter.entity_id,
				"actor_name": fighter.display_name, "team": team, "amount": gained,
				"souls_before": before, "souls_after": fighter.spirit_souls,
				"reason": reason, "source_entity": source, "cause_action": action_number})


func select_target(actor: BattleUnit) -> BattleUnit:
	var candidates: Array[BattleUnit] = []
	var same_row: Array[BattleUnit] = []
	var actor_row := FormationDefinition.row_of(int(String(actor.slot_id)))
	for candidate: BattleUnit in units:
		if candidate.team_id == actor.team_id or not candidate.is_alive():
			continue
		candidates.append(candidate)
		if FormationDefinition.row_of(int(String(candidate.slot_id))) == actor_row:
			same_row.append(candidate)
	if not same_row.is_empty():
		candidates = same_row
	candidates.sort_custom(func(a: BattleUnit, b: BattleUnit) -> bool:
		var a_slot := int(String(a.slot_id))
		var b_slot := int(String(b.slot_id))
		var a_depth := FormationDefinition.depth_of(a_slot)
		var b_depth := FormationDefinition.depth_of(b_slot)
		return a_depth < b_depth if a_depth != b_depth else a_slot < b_slot
	)
	return candidates[0] if not candidates.is_empty() else null


func get_unit(team: StringName, slot: int) -> BattleUnit:
	for unit: BattleUnit in units:
		if unit.team_id == team and int(String(unit.slot_id)) == slot:
			return unit
	return null


func select_adjacent_front(actor: BattleUnit) -> BattleUnit:
	var slot := int(String(actor.slot_id))
	if FormationDefinition.depth_of(slot) == 0:
		return null
	# Slot numbers are column-major: the immediately preceding depth is slot - 3.
	var front := get_unit(actor.team_id, slot - 3)
	return front if front != null and front.is_alive() else null


func _find_entity(id: StringName) -> BattleUnit:
	for unit: BattleUnit in units:
		if unit.entity_id == id:
			return unit
	return null


func _grant_extra(grantor: BattleUnit, receiver: BattleUnit, skill_id: StringName, root_action: int,
	priority: bool = false, extra_kind: StringName = &"skill", modifiers: Dictionary = {}) -> void:
	_extra_sequence += 1
	var request := {"grant_id": _extra_sequence, "actor": receiver.entity_id,
		"granted_by": grantor.entity_id, "skill_id": skill_id,
		"cause_action": action_number, "root_action": root_action, "extra_kind": extra_kind}
	for key: String in ["damage_bonus", "stun", "precision"]:
		if modifiers.has(key): request[key] = modifiers[key]
	if priority:
		_extra_actions.push_front(request)
	elif extra_kind != &"delayed" and not _extra_actions.is_empty() and _extra_actions.back().extra_kind == &"delayed":
		# Ordinary follow-ups created by a combo still run ahead of deferred turns.
		var position := _extra_actions.size() - 1
		while position > 0 and _extra_actions[position - 1].extra_kind == &"delayed":
			position -= 1
		_extra_actions.insert(position, request)
	else:
		_extra_actions.append(request)
	var granted := request.duplicate()
	granted["type"] = &"extra_action_granted"
	_record(granted)


func _take_extra_request() -> Dictionary:
	while not _extra_actions.is_empty():
		var request: Dictionary = _extra_actions.pop_front()
		var recipient := _find_entity(request.actor)
		if recipient != null and recipient.is_alive():
			return request
		var cancelled := request.duplicate()
		cancelled["type"] = &"extra_action_cancelled"
		cancelled["reason"] = &"recipient_dead"
		_record(cancelled)
	return {}


func skip_normal_once(entity_id: StringName) -> void:
	# A small control hook for deterministic scheduler verification; no authored CC yet.
	_skip_once[entity_id] = true


func run_to_end() -> StringName:
	while phase == &"running":
		step()
	return result


func _begin_round() -> void:
	round_number += 1
	effects.begin_round()
	encounter_buff_runtime.begin_round()
	field_order.begin_round()
	relic_runtime.begin_round()
	challenge.begin_round()
	_remaining.clear()
	_cursors = {ALLY: 0, ENEMY: 0}
	_current_team = first_team
	for unit: BattleUnit in units:
		if unit.is_alive():
			_remaining[unit.entity_id] = true
	_record({"type": &"round_started"})
	if not overtime_active and round_number > rules.max_rounds:
		_activate_overtime(&"rounds")


func _activate_overtime(reason: StringName) -> void:
	overtime_active = true
	_record({"type": &"overtime_started", "reason": reason,
		"hp_loss_ratio": rules.overtime_hp_loss_ratio})


func _take_next(team: StringName) -> BattleUnit:
	var order: Array = _orders[team]
	while int(_cursors[team]) < order.size():
		var index := int(_cursors[team])
		_cursors[team] = index + 1
		var unit: BattleUnit = order[index]
		if unit.is_alive() and _remaining.has(unit.entity_id):
			return unit
		_remaining.erase(unit.entity_id)
	return null


func _check_victory() -> bool:
	var ally_alive := false
	var enemy_alive := false
	for unit: BattleUnit in units:
		if unit.is_alive():
			if unit.team_id == ALLY:
				ally_alive = true
			else:
				enemy_alive = true
	if ally_alive and enemy_alive:
		return false
	_finish(ALLY if ally_alive else (ENEMY if enemy_alive else &"draw"))
	return true


func _finish(outcome: StringName) -> void:
	if phase != &"running":
		return
	result = outcome
	phase = &"finished"
	_extra_actions.clear()
	effects.pending_extras.clear()
	effects.pending_limits.clear()
	for fighter: BattleUnit in units:
		if fighter.spirit_souls > 0 or fighter.is_spirit_form:
			_record({"type": &"spirit_state_reset", "entity": fighter.entity_id,
				"souls_before": fighter.spirit_souls, "transform_count": fighter.spirit_transform_count})
		fighter.reset_spirit_state()
	_record({"type": &"battle_ended", "result": outcome})


func _record(event: Dictionary, event_action := -1) -> Dictionary:
	event["sequence"] = events.size() + 1
	event["round"] = round_number
	event["action"] = action_number if event_action < 0 else event_action
	events.append(event)
	return event


func _other(team: StringName) -> StringName:
	return ENEMY if team == ALLY else ALLY
