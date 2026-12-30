extends "res://tests/run_promotion_tests.gd"
## Real attack/target resolution. Adjacent and charging probes use natural turn
## order. Forced skill choices isolate cooldowns, cancellations and queue order.
const PATTERNS := preload("res://scripts/skills/workshop_patterns.gd")
const SHEET := preload("res://scripts/ui/skill_sheet.gd")
const GUARD := 0
const SWORD := 1
const MAGE := 2
const MUSIC := 6
const AMY := 7
const WARLOCK := 12


func run() -> void:
	for probe: StringName in [&"gates", &"positional", &"cancelled_command", &"natural_chain", &"natural_combo", &"delayed_relay", &"three_conditions", &"one_contributor",
			&"source_lifetime", &"control_combo", &"spirit_support", &"chain_priority", &"chain_cap"]:
		check(call(probe) == true, String(probe) + " completed")
	print("IMPRINT_SYNERGY_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func marked(index: int, skill: String, mark: String, initial_bonus := 0) -> RunUnit:
	var value := unit(index)
	check(PATTERNS.compatible(value, skill, mark), "Compatible %s/%s" % [mark, skill])
	value.imprints[skill] = mark
	value.entry_morale_bonus = initial_bonus
	return value


func triggers(sim: BattleSimulation, phase: String) -> Array[Dictionary]:
	return events(sim, &"imprint_triggered").filter(func(e): return e.phase == phase)


func gates() -> bool:
	for key: String in PATTERNS.MARKS:
		var binding := PATTERNS.imprint("ultimate", key)
		var copied := binding.copy()
		check(copied.validation_errors().is_empty() and copied.effect.get_script() == binding.effect.get_script()
			and copied.effect.parameters.get("imprint") == key, "Copy retains keyword and parameters for " + key)
	for key: String in ["传令","蓄势"]:
		check(not PATTERNS.compatible(unit(SWORD),"basic",key), "Ultimate-only inscription")
	check(not PATTERNS.compatible(unit(MUSIC),"ultimate","蓄势"), "Non-damaging support cannot charge")
	check(not PATTERNS.compatible(unit(MUSIC),"ultimate","合击"), "Combo requires damage")
	var malformed := unit(MAGE)
	malformed.imprints.basic = "蓄势"
	var rejected := BattleSimulation.new()
	rejected.formation = FORMATION.duplicate(true)
	rejected.rules = RULES.duplicate(true)
	check(not rejected.start({2:malformed},{2:unit(GUARD)},4388) and rejected.last_error == "Incompatible skill imprint",
		"Bad snapshots cannot evade the 150 cost with a charged basic")
	var recruit := marked(MAGE, "ultimate", "蓄势", 90)
	check(PATTERNS.initial_morale(recruit) == 100 and PATTERNS.ultimate_threshold(recruit) == 150, "Equipment alone never pays the 150 cost")
	check("150" in SHEET.full(recruit) and "65" in SHEET.full(recruit), "Tooltip shows both charge requirement and power")
	var sim := battle({2:recruit}, {2:unit(GUARD)})
	var actor := sim.get_unit(&"ally", 2)
	check(actor.current_morale == 100 and actor.morale_capacity == 150, "Charged fighter starts at capped equipment bonus")
	var basic := sim.step()
	check(not basic.ultimate and basic.actor_morale_after == 125, "100 cannot secretly cast a charged ultimate")
	sim.step()
	check(actor.current_morale == 150, "Taking a hit fills the remaining 25")
	var ultimate := sim.step()
	check(ultimate.ultimate and ultimate.morale_spent == 150 and actor.current_morale == 0, "Natural turn spends exactly 150")
	var charge := triggers(sim,"charge")
	check(charge.size() == 1 and "150 气势" in charge[0].label and "+65 个百分点" in charge[0].label, "Replay reports charge cost and additive multiplier")
	check(is_equal_approx(ultimate.resolution.base_power, 16500 * 1.65), "Unpromoted mage adds 65 percentage points")
	var ordinary := unit(MAGE)
	ordinary.entry_morale_bonus = 50
	sim = battle({2:ordinary}, {2:unit(GUARD)})
	ultimate = sim.step()
	check(ultimate.ultimate and ultimate.morale_spent == 100 and ultimate.resolution.base_power == 16500, "Standard ultimate still casts at 100")
	check(unit(MAGE).get_resource_profile().initial_morale == 50, "No persistent morale change")
	return true


func positional() -> bool:
	for slot: int in [4,5,8]:
		var party := {2:marked(SWORD,"ultimate","传令",50), slot:marked(MAGE,"ultimate","蓄势",50)}
		var sim := battle(party, {2:unit(GUARD)})
		var first := sim.step()
		var back := sim.get_unit(&"ally", slot)
		check(first.actor == &"ally:2" and first.ultimate, "Front casts first")
		if slot != 5:
			check(triggers(sim, "command").is_empty() and back.current_morale == 100 and sim.step().team == &"enemy", "No diagonal or gap fallback")
			continue
		var next := sim.step()
		check(next.actor == back.entity_id and next.extra_kind == &"imprint" and next.ultimate and next.actor_morale_before == 150, "Adjacent mage spends the command supply immediately")
		check(next.root_action == first.root_action and not next.consumes_normal, "Command does not replace a regular turn")
		var command := triggers(sim,"command")
		check(command.size() == 1 and command[0].target == back.entity_id and command[0].morale == 50, "Prediction gets actual command recipient and amount")
	var sealed := battle({2:marked(SWORD,"ultimate","传令"),5:marked(MAGE,"ultimate","蓄势",50)})
	var mage := sealed.get_unit(&"ally",5)
	effect(sealed, sealed.get_unit(&"enemy",2), mage, "ultimate_seal")
	act(sealed, sealed.get_unit(&"ally",2))
	var denied := sealed.step()
	check(not denied.ultimate and mage.current_morale == 150, "Seal forces basic without wasting a full charge")
	act(sealed, sealed.get_unit(&"ally",2))
	check(triggers(sealed,"command").size() == 1, "Repeated ultimate in the same round cannot reissue orders")
	var mirrored := battle({2:unit(GUARD)}, {2:marked(SWORD,"ultimate","传令",50),5:marked(MAGE,"ultimate","蓄势",50)})
	var opening := mirrored.step()
	var extra := mirrored.step()
	check(opening.actor == &"enemy:2" and extra.actor == &"enemy:5" and extra.morale_spent == 150, "Both teams use the same depth convention")
	return true


func cancelled_command() -> bool:
	var sim := battle({2:marked(SWORD,"ultimate","传令",50),5:unit(MAGE)}, {2:unit(GUARD)})
	var receiver := sim.get_unit(&"ally",5)
	effect(sim,sim.get_unit(&"enemy",2),receiver,"stun")
	var opening := sim.step()
	var skipped := sim.step()
	check(opening.ultimate and skipped.type == &"action_skipped" and skipped.extra_kind == &"imprint" and not skipped.consumes_normal, "Stun consumes the issued opportunity only")
	check(skipped.granted_by == opening.actor and skipped.root_action == opening.root_action, "Skipped extra action keeps the grantor and chain trace")
	check(receiver.current_morale == 100 and not receiver.is_controlled, "Skipping a command does not waste the charge")
	check(sim.step().team == &"enemy" and sim.step().actor == receiver.entity_id, "Both regular turn cursors survive the stun")
	sim = battle({2:marked(SWORD,"ultimate","传令",50),5:unit(MAGE)}, {2:unit(GUARD)})
	receiver = sim.get_unit(&"ally",5)
	receiver.lose_hp_directly(receiver.current_hp)
	sim.step()
	check(triggers(sim,"command").is_empty() and sim._extra_actions.is_empty(), "A dead recipient cannot receive or pass an order")
	sim = battle({2:marked(SWORD,"ultimate","传令",50),5:unit(MAGE)}, {2:unit(GUARD)})
	var enemy := sim.get_unit(&"enemy",2)
	enemy.lose_hp_directly(enemy.current_hp - 1)
	opening = sim.step()
	check(not opening.extra_granted and events(sim,&"extra_action_granted").is_empty(), "A winning command cannot report an extra turn as granted")
	var commands := triggers(sim,"command")
	check(commands.size() == 1 and "回气 +50" in commands[0].label and "出手" not in commands[0].label, "A winning command only reports the actual energy gain")
	return true


func equip_initial(recruit: RunUnit, part := "R12") -> void:
	var inventory := EquipmentInventory.new()
	var uid := inventory.acquire(part)
	check(inventory.move(uid,0,0,{0:recruit},inventory.revision), "Equipment equipped via inventory")
	if part == "B05":
		var opener := inventory.acquire("R12")
		check(inventory.move(opener,0,1,{0:recruit},inventory.revision),"Enter with enough morale to stun")
	inventory.apply_to(recruit,0)
	check(recruit.entry_morale_bonus == (20 if part == "C07" else 50), "Snapshot includes opening morale from " + part)


func natural_chain() -> bool:
	var lead := unit(AMY,&"A",1)
	lead.imprints.ultimate = "传令"
	equip_initial(lead)
	var middle := marked(WARLOCK,"ultimate","传令")
	var rear := marked(MAGE,"ultimate","蓄势")
	equip_initial(rear)
	var sim := battle({2:lead,5:middle,8:rear}, {2:unit(GUARD,&"A",2),5:unit(MUSIC,&"B",2)})
	var root_event := sim.step()
	check(root_event.actor == &"ally:2" and root_event.ultimate, "Natural lead spends real equipment morale")
	for expected: Array in [[&"ally:5",&"imprint",100],[&"ally:8",&"imprint",150],[&"ally:2",&"skill",0],[&"ally:2",&"skill",0]]:
		var turn := sim.step()
		check(turn.actor == expected[0] and turn.extra_kind == expected[1] and turn.morale_spent == expected[2]
			and turn.root_action == root_event.root_action, "Natural chain expects %s, got %s %s %d" % [expected, turn.actor, turn.extra_kind, turn.morale_spent])
	check(triggers(sim,"command").size() == 2 and sim._extra_actions.is_empty() and sim.step().team == &"enemy", "Two linked orders and two personal attacks resolve before the enemy")
	equip_initial(rear,"C07")
	sim = battle({2:lead,5:middle,8:rear}, {2:unit(GUARD,&"A",2),5:unit(MUSIC,&"B",2)})
	sim.step()
	sim.step()
	var weaker := sim.step()
	check(weaker.actor == &"ally:8" and weaker.extra_kind == &"imprint" and weaker.actor_morale_before == 120
		and not weaker.ultimate and weaker.morale_spent == 0 and weaker.actor_morale_after == 145,
		"C07 grants 20, command grants 50 and the basic attack grants 25, leaving the charged ultimate five short")
	return true


func natural_combo() -> bool:
	var front := marked(GUARD,"basic","裂甲")
	var middle := marked(WARLOCK,"ultimate","传令")
	equip_initial(middle)
	var finisher := marked(SWORD,"ultimate","合击")
	for with_relic: bool in [false,true]:
		var relics: Array[StringName] = []
		if with_relic: relics.append(&"cleave_mark")
		for with_guard_mark: bool in [true,false]:
			var party := {2:front if with_guard_mark else unit(GUARD),5:middle,8:finisher}
			var sim := BattleSimulation.new()
			sim.formation = FORMATION.duplicate(true)
			sim.rules = RULES.duplicate(true)
			check(sim.start(party,{2:unit(GUARD),5:unit(MUSIC)},4388,relics), "Natural combo battle starts")
			check(sim.step().actor == &"ally:2" and sim.step().team == &"enemy", "Armor setup precedes enemy response")
			var opener := sim.step()
			check(events(sim,&"relic_support").size() == (4 if with_relic else 0), "Relic applies both debuffs to both victims")
			var combo := sim.step()
			check(opener.actor == &"ally:5" and opener.ultimate and combo.actor == &"ally:8" and combo.extra_kind == &"imprint" and combo.ultimate, "Warlock supplies second condition and grants the equipped skill")
			var power := sim.get_unit(&"ally",8).get_stats().physical_attack
			var multiplier := 1.8 if with_guard_mark else 1.4 if with_relic else 1.0
			check(is_equal_approx(combo.resolution.base_power,power * multiplier),
				"Expected %.1f multiplier with guard mark=%s, cleave_mark=%s" % [multiplier,with_guard_mark,with_relic])
			check(triggers(sim,"combo").size() == int(with_guard_mark or with_relic), "Both debuffs are required for the base combo")
			if with_guard_mark:
				var echo := sim.step()
				check(echo.actor == &"ally:8" and echo.extra_kind == &"delayed" and echo.root_action == opener.root_action,
					"Distinct contributors survive the relic refresh and grant the delayed attack")
			check(sim._extra_actions.is_empty() and sim.step().team == &"enemy", "Relic alone cannot supply a second teammate")
	return true


func delayed_relay() -> bool:
	var sim := battle({2:marked(GUARD,"basic","接力"),5:unit(AMY,&"A",1)})
	var issuer := sim.get_unit(&"ally", 2)
	var receiver := sim.get_unit(&"ally", 5)
	receiver.gain_morale(25)
	act(sim,issuer,false)
	check(receiver.current_morale == 100 and triggers(sim,"relay").size() == 1, "Relay credits highest other attack")
	var chain := act(sim,receiver)
	for i in 2:
		var extra := sim.step()
		check(extra.actor == receiver.entity_id and extra.extra_kind == &"skill", "Both Amy attacks beat deferred relay")
	var echo := sim.step()
	check(echo.actor == issuer.entity_id and echo.extra_kind == &"delayed" and echo.root_action == chain.root_action, "Delayed turn belongs to teammate's ultimate chain")
	check(triggers(sim,"delayed").size() == 1 and "链末待命" in triggers(sim,"delayed")[0].label, "A queued turn is clearly marked as pending")
	check(sim._extra_actions.is_empty(), "No self-renewal")
	sim = battle({2:marked(GUARD,"basic","接力"),5:unit(MAGE)})
	act(sim,sim.get_unit(&"ally",2),false)
	sim._begin_round()
	act(sim,sim.get_unit(&"ally",5))
	check(sim._extra_actions.is_empty(), "Expired relay cannot bank turns across rounds")
	sim = battle({2:marked(GUARD,"basic","接力"),4:marked(MUSIC,"basic","接力"),5:unit(MAGE,&"A",1)})
	act(sim,sim.get_unit(&"ally",2),false)
	act(sim,sim.get_unit(&"ally",4),false)
	receiver = sim.get_unit(&"ally",5)
	check(receiver.current_morale == 100 and triggers(sim,"relay").size() == 2, "Two distinct issuers can prepare one recipient")
	act(sim,receiver)
	check(sim.step().actor == &"ally:2" and sim.step().actor == &"ally:4" and sim._extra_actions.is_empty(), "Each issuer returns once in registration order")
	act(sim,receiver)
	check(sim._extra_actions.is_empty(), "A later ultimate cannot reuse completed registrations")
	return true


func three_conditions() -> bool:
	var sim := battle({2:marked(GUARD,"basic","裂甲"),5:marked(MAGE,"basic","蚀魔"),8:marked(SWORD,"basic","合击")})
	var installer := sim.get_unit(&"ally", 2)
	var second := sim.get_unit(&"ally", 5)
	var finisher := sim.get_unit(&"ally", 8)
	var enemy := sim.get_unit(&"enemy", 2)
	act(sim,installer,false)
	act(sim,second,false)
	check(second.current_morale == 50 and triggers(sim, "refund").size() == 1, "Complementary team debuff gives one additional 25")
	var regular := act(sim,finisher,false)
	check(regular.resolution.base_power == finisher.get_stats().physical_attack * .5, "Both marks alone do not trigger on ordinary actions")
	effect(sim,enemy,enemy,"ward")
	sim._grant_extra(installer,finisher,&"probe",regular.root_action)
	check(sim.step().resolution.outcome == &"IMMUNE" and triggers(sim,"combo").is_empty(), "Immunity does not consume combo quota")
	sim._grant_extra(installer,finisher,&"probe",regular.root_action)
	var combined := sim.step()
	check(is_equal_approx(combined.resolution.base_power, finisher.get_stats().physical_attack * 1.30), "Two distinct helpers unlock the enhanced 80-point strike")
	var repeat := sim.step()
	check(repeat.extra_kind == &"delayed" and repeat.resolution.base_power == regular.resolution.base_power, "Bonus delayed attack cannot double dip")
	check(sim._extra_actions.is_empty() and triggers(sim,"combo").size() == 1, "Only one successful combo this round")
	return true


func one_contributor() -> bool:
	var sim := battle({2:marked(WARLOCK,"basic","裂甲"),5:marked(SWORD,"basic","合击")})
	var warlock := sim.get_unit(&"ally", 2)
	var ally := sim.get_unit(&"ally", 5)
	var opening := act(sim,warlock,false)
	sim._grant_extra(warlock,ally,&"probe",opening.root_action)
	var result := sim.step()
	check(is_equal_approx(result.resolution.base_power, ally.get_stats().physical_attack * .9) and sim._extra_actions.is_empty(), "One ally providing both marks earns only 40 points")
	var solo := marked(WARLOCK,"basic","合击")
	solo.imprints.ultimate = "裂甲"
	sim = battle({2:solo})
	warlock = sim.get_unit(&"ally", 2)
	opening = act(sim,warlock)
	sim._grant_extra(warlock,warlock,&"probe",opening.root_action)
	check(is_equal_approx(sim.step().resolution.base_power, warlock.get_stats().magic_attack * .9), "One caster can set up a smaller combo over two attacks")
	return true


func source_lifetime() -> bool:
	var sim := battle({2:marked(GUARD,"basic","裂甲"),5:marked(WARLOCK,"basic","裂甲"),8:marked(SWORD,"basic","合击")})
	act(sim,sim.get_unit(&"ally",2),false)
	sim._begin_round()
	var warlock := sim.get_unit(&"ally",5)
	var opener := act(sim,warlock,false)
	check(triggers(sim,"refund").is_empty(), "One actor cannot fund their own erosion and armor")
	sim._begin_round()
	var finisher := sim.get_unit(&"ally",8)
	sim._grant_extra(warlock,finisher,&"probe",opener.root_action)
	var turn := sim.step()
	check(is_equal_approx(turn.resolution.base_power,finisher.get_stats().physical_attack * .9)
		and sim._extra_actions.is_empty(), "Refreshing a debuff does not refresh an expired helper's credit")
	sim = battle({2:marked(GUARD,"basic","裂甲"),5:marked(MAGE,"basic","蚀魔"),8:marked(SWORD,"basic","合击")})
	act(sim,sim.get_unit(&"ally",2),false)
	var other := sim.get_unit(&"enemy",4)
	effect(sim,other,other,"taunt")
	opener = act(sim,sim.get_unit(&"ally",5),false)
	finisher = sim.get_unit(&"ally",8)
	sim._grant_extra(sim.get_unit(&"ally",2),finisher,&"probe",opener.root_action)
	turn = sim.step()
	check(opener.target == other.entity_id and turn.target != opener.target and triggers(sim,"combo").is_empty(),
		"Two debuffs on different targets cannot be pooled")
	return true


func control_combo() -> bool:
	for blocked: bool in [false,true]:
		var sim := battle({2:marked(GUARD,"basic","裂甲"),5:marked(SWORD,"basic","震荡"),8:unit(MAGE)})
		act(sim,sim.get_unit(&"ally",2),false)
		var target := sim.get_unit(&"enemy",2)
		if blocked: effect(sim,target,target,"control_guard")
		act(sim,sim.get_unit(&"ally",5),false)
		check(target.is_controlled != blocked and sim._extra_actions.size() == int(not blocked), "Actual stun after breach earns the rear attack")
		if not blocked: check(sim.step().actor == &"ally:8", "Stun calls the rear ally, never a random attacker")
		act(sim,sim.get_unit(&"ally",5),false)
		check(events(sim,&"control_applied").size() + events(sim,&"control_blocked").size() == 1, "Stun attempt is limited per battle")
	var sword := marked(SWORD,"ultimate","震荡")
	equip_initial(sword,"B05")
	var sim := battle({2:marked(GUARD,"basic","裂甲"),5:sword,8:unit(MAGE)}, {2:unit(GUARD),5:unit(MUSIC)})
	sim.step()
	sim.step()
	var stun := sim.step()
	var gear := sim.step()
	var delayed := sim.step()
	check(stun.actor == &"ally:5" and stun.ultimate and gear.actor == stun.actor and gear.extra_kind == &"skill"
		and delayed.actor == &"ally:8" and delayed.extra_kind == &"delayed", "Successful stun lets gear act before the deferred rear ally")
	for blocked: bool in [true, false]:
		var lead := marked(GUARD,"basic","裂甲") if blocked else unit(GUARD)
		sim = battle({2:lead,5:sword,8:unit(MAGE)}, {2:unit(GUARD),5:unit(MUSIC)})
		var target := sim.get_unit(&"enemy",2)
		if blocked: effect(sim,target,target,"control_guard")
		for i in 3: sim.step()
		check(sim._extra_actions.size() == int(not blocked) and triggers(sim,"delayed").is_empty(),
			"A protected target denies both callbacks, while absent breach still allows the equipment callback")
	return true


func spirit_support() -> bool:
	var sim := battle({2:unit(AMY),5:marked(GUARD,"basic","续战")})
	var medium := sim.get_unit(&"ally", 2)
	medium.gain_spirit_souls(medium.spirit_threshold)
	check(medium.trigger_spirit(), "Support fixture reaches spirit form")
	medium.lose_hp_directly(6000)
	check(medium.current_morale == 50, "Spirit preserves previous energy")
	act(sim,sim.get_unit(&"ally",5),false)
	check(medium.current_morale == 75 and medium.current_hp > 14000, "Actually healing a spirit restores 25 morale")
	sim._begin_round()
	effect(sim,medium,medium,"healing_block")
	act(sim,sim.get_unit(&"ally",5),false)
	check(medium.current_morale == 75 and triggers(sim,"refund").size() == 1, "Healing block also denies the refund")
	sim = battle({2:unit(MAGE),5:marked(GUARD,"basic","守望")})
	var protected := sim.get_unit(&"ally",2)
	effect(sim,protected,protected,"ward")
	act(sim,sim.get_unit(&"ally",5),false)
	var hit := act(sim,sim.get_unit(&"enemy",2),false)
	check(hit.resolution.outcome == &"IMMUNE" and protected.current_morale == 50, "Another source's earlier ward receives no inscription bonus")
	hit = act(sim,sim.get_unit(&"enemy",2),false)
	check(hit.resolution.outcome == &"IMMUNE" and protected.current_morale == 75, "Only consuming the inscription ward restores morale")
	sim = battle({2:marked(GUARD,"basic","裂甲"),5:marked(MAGE,"basic","蚀魔"),8:marked(AMY,"basic","合击")})
	act(sim,sim.get_unit(&"ally",2),false)
	act(sim,sim.get_unit(&"ally",5),false)
	medium = sim.get_unit(&"ally",8)
	medium.gain_spirit_souls(medium.spirit_threshold)
	check(medium.trigger_spirit(), "Combo fixture reaches spirit form")
	var strike := act(sim,medium,false)
	check(strike.consumes_normal and triggers(sim,"combo").size() == 1 and sim.step().extra_kind == &"delayed",
		"Spirit form meets the third condition even on a normal attack")
	return true


func chain_priority() -> bool:
	var amy := unit(AMY,&"A",2)
	amy.imprints.ultimate = "传令"
	var sim := battle({2:amy,5:marked(MAGE,"ultimate","蓄势",50)})
	var medium := sim.get_unit(&"ally",2)
	medium.gain_spirit_souls(medium.spirit_threshold - 1)
	var root_turn := act(sim,medium)
	for expected: StringName in [&"spirit",&"imprint",&"skill",&"skill"]:
		var turn := sim.step()
		check(turn.extra_kind == expected and turn.root_action == root_turn.root_action, "Expected %s on root %d, saw %s on root %d" % [expected,root_turn.root_action,turn.extra_kind,turn.root_action])
	check(sim._extra_actions.is_empty(), "Unmodified hero chain terminates")
	return true


func chain_cap() -> bool:
	var sim := battle({2:unit(GUARD),5:unit(SWORD)})
	var owner := sim.get_unit(&"ally",2)
	var target := sim.get_unit(&"ally",5)
	var root_turn := act(sim,owner,false)
	for i in 7: sim.effects.imprints._grant("合击",owner,target)
	check(sim.effects.flush_extras(root_turn.root_action) == 6 and triggers(sim,"limit").size() == 1, "Boundary probe queues at most six imprint turns per chain")
	sim._grant_extra(owner,owner,&"probe",root_turn.root_action)
	check(sim.step().actor == owner.entity_id, "Ordinary extra actions still take priority after the imprint cap")
	for i in 6: check(sim.step().extra_kind == &"delayed", "Queued delayed turn is respected")
	check(sim._extra_actions.is_empty(), "No grants left past boundary")
	act(sim,owner,false)
	check(sim.effects.imprints.chain_grants == 0, "A new normal action renews the chain budget")
	return true
