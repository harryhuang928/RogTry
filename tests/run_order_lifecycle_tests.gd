extends "res://tests/run_promotion_tests.gd"
## Exercise real attack resolution, round transitions and both battle logs.
## Forced turns isolate charge consumption and overlapping control effects.
const GUARD := 0
const SWORD := 1
const RAIN := 8
const SPEAR := 11
const MEDIC := 13


func run() -> void:
	for probe: StringName in [&"rebirth", &"spirit_revival", &"shared_ward", &"miss_then_retry", &"stun_then_pierce", &"control_logs"]:
		check(call(probe) == true, String(probe) + " completed")
	await process_frame
	print("ORDER_LIFECYCLE_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func ward_battle(revive := false) -> BattleSimulation:
	var leader := unit(GUARD)
	leader.field_order = {"kind":"ward", "slot":2, "attack":40, "cover":30, "guard":revive}
	if revive: leader.encounter_buffs.append(&"rebirth")
	return battle({2:unit(SPEAR),5:unit(SWORD)}, {2:leader,4:unit(MEDIC)})


func rebirth() -> bool:
	for personal: bool in [false, true]:
		var sim := ward_battle(true)
		var leader := sim.get_unit(&"enemy", 2)
		var sword := sim.get_unit(&"ally", 5)
		check(sim.effects.state(leader).ward.size() == 2, "The order grants two opening charges")
		if personal:
			check(act(sim, sword, false).resolution.outcome == &"IMMUNE", "Make room for a skill ward")
			check(effect(sim, leader, leader, "ward"), "A personal ward coexists with the remaining order ward")
			check(effect(sim, leader, leader, "control_guard"), "A skill guard coexists with the first-round order guard")
		leader.lose_hp_directly(leader.current_hp - 1)
		var killing_hit := act(sim, sim.get_unit(&"ally", 2), false)
		check(killing_hit.hp_lost == 1 and leader.is_alive() and leader.death_count == 1, "A piercing kill triggers rebirth")
		check(not sim.field_order.active() and "解除" in sim.field_order.describe(), "Reviving cannot restore command")
		check(sim.effects.state(leader).control_guard.size() == int(personal), "Rebirth removes only order-sourced control protection")
		var followup := act(sim, sword, false)
		check((followup.resolution.outcome == &"IMMUNE") == personal, "Only the unrelated skill ward survives rebirth")
		sim._begin_round()
		check(not sim.field_order.active() and sim.effects.state(leader).get("ward", []).is_empty(), "Dismissed wards do not return in round two")
	return true


func spirit_revival() -> bool:
	var medium := unit(RAIN)
	medium.field_order = {"kind":"ward", "slot":2, "attack":40, "cover":30}
	var sim := battle({2:unit(SPEAR)}, {2:medium})
	var leader := sim.get_unit(&"enemy", 2)
	leader.gain_spirit_souls(leader.spirit_threshold - leader.first_death_souls)
	leader.lose_hp_directly(leader.current_hp - 1)
	act(sim, sim.get_unit(&"ally", 2), false)
	var changes := events(sim, &"spirit_transformed")
	check(changes.size() == 1 and changes[0].revived, "First-death souls revive the defeated leader")
	check(leader.is_alive() and not sim.field_order.active(), "Spirit revival cannot reactivate command")
	check(sim.effects.state(leader).get("ward", []).is_empty(), "Spirit revival does not retain order wards")
	return true


func shared_ward() -> bool:
	for multi: bool in [false, true]:
		var sim := ward_battle()
		var leader := sim.get_unit(&"enemy", 2)
		for i in 2:
			check(act(sim, sim.get_unit(&"ally", 5), false).resolution.outcome == &"IMMUNE", "Spend one order ward")
		check(sim.field_order.active() and sim.effects.state(leader).ward.is_empty(), "Normal hits do not suppress the order")
		effect(sim, leader, leader, "shared_ward")
		var attack := act(sim, sim.get_unit(&"ally", 2), multi)
		check(attack.hp_lost > 0 and attack.target == leader.entity_id, "The primary bypasses shared protection")
		if multi:
			check(attack.targets[1].resolution.outcome == &"IMMUNE", "The secondary target uses the last shared charge")
		check(sim.effects.shared[&"enemy"].size() == (0 if multi else 1), "Only unpierced targets consume shared charges")
		check(not sim.field_order.active(), "Use protection at attack start even if a secondary consumed it")
	return true


func miss_then_retry() -> bool:
	var sim := ward_battle()
	var spear := sim.get_unit(&"ally", 2)
	var leader := sim.get_unit(&"enemy", 2)
	spear.add_temporary_modifier(StatModifier.create(&"miss", &"fixture", &"hit_rate", -1))
	check(act(sim, spear, false).resolution.outcome == &"MISS", "Pierce does not guarantee a hit")
	check(sim.field_order.active() and sim.effects.state(leader).ward.size() == 2, "A miss neither suppresses nor spends a ward")
	spear.remove_temporary_from_source(&"fixture")
	check(act(sim, spear, false).resolution.outcome == &"IMMUNE", "Miss still spends the first-attack opportunity")
	return true


func stun_then_pierce() -> bool:
	var sim := ward_battle()
	var leader := sim.get_unit(&"enemy", 2)
	effect(sim, sim.get_unit(&"ally", 5), leader, "stun")
	check(not sim.field_order.active(), "Stun suppresses leadership")
	check(act(sim, sim.get_unit(&"ally", 2), false).hp_lost > 0, "Spear pierces during stun")
	check(act(sim, leader, false).type == &"action_skipped" and not leader.is_controlled, "Skipped turn consumes stun")
	check(not sim.field_order.active(), "Piercing suppression outlasts the consumed stun")
	sim._begin_round()
	check(not sim.field_order.active() and sim.effects.state(leader).ward.is_empty(),"Piercing cancels the next round of wards")
	sim._begin_round()
	check(sim.field_order.active() and sim.effects.state(leader).ward.is_empty(),"Suppression ends after the next round")
	var normal := ward_battle()
	normal._begin_round()
	check(normal.effects.state(normal.field_order.leader).ward.size()==2,"Without disruption, order renews wards in round two")
	return true


func control_logs() -> bool:
	var ui = SCENE.instantiate()
	root.add_child(ui)
	var names := {&"stun":"眩晕", &"ultimate_seal":"封技", &"spirit_seal":"封灵"}
	for kind: StringName in names:
		for blocked: bool in [false, true]:
			var recruit := unit(RAIN, &"A", 2)
			recruit.field_order = {"kind":"triage", "slot":2, "attack":40, "cover":30, "guard":blocked}
			var sim := battle({2:unit(SWORD),4:unit(GUARD)}, {2:recruit})
			# Keep damage and initiative identical while changing only the on-hit status.
			sim.get_unit(&"ally", 2).bindings.append(SkillBinding.from_data("probe", {
				"trigger":"hit", "target":{"mode":"recipient"}, "effect":{"kind":kind}
			}))
			ui.mode = &"battle"
			ui.simulation = sim
			ui._log.clear()
			ui.stage.begin(sim, "")
			ui._advance_battle(true)
			var controls := events(sim, &"control_blocked" if blocked else &"control_applied")
			check(controls.size() == 1 and controls[0].get("status_id") == kind, "Control event identifies %s" % kind)
			check(sim.field_order.active() == (blocked or kind == &"spirit_seal"), "Only stun and ultimate seal suppress orders")
			for text: String in [ui._log.get_parsed_text(), ui.stage.history[-1]]:
				check(names[kind] in text and (kind == &"stun" or "眩晕" not in text), "Log distinguishes %s, blocked=%s" % [kind, blocked])
			if not blocked and kind == &"ultimate_seal":
				sim._begin_round()
				check(not sim.field_order.active(), "Seal remains through the following round")
				sim._begin_round()
				check(sim.field_order.active(), "Order returns after seal expiry")
	ui.queue_free()
	return true
