extends "res://tests/run_promotion_tests.gd"
## Reuse the roster test harness; each case below verifies a gameplay boundary.

func run() -> void:
	create_timer(100.0).timeout.connect(func() -> void: quit(1))
	var cases := [&"amy_builds", &"double_combo_chain", &"transform_keeps_chain",
		&"progressive_souls", &"first_death_and_reset", &"followup_resolution",
		&"outnumbered_quota", &"cancelled_combo", &"amy_purchase", &"amy_replay"]
	for case in cases:
		if call(case) != true:
			failures += 1
			push_error("Incomplete Amy case: " + String(case))
	print("AMY_PROMOTION_TESTS: %d cases, %d checks, %d failures" % [cases.size(), checks, failures])
	quit(1 if failures else 0)

func amy_builds() -> bool:
	var base := unit(7)
	check(base.get_stats().magic_attack == 15000 and base.get_soul_mode() == &"action", "C Amy keeps original stats and soul mode")
	check(base.get_bindings().is_empty() and base.get_ultimate_skill().extra_action_target == AttackPayload.ExtraActionTarget.SELF, "Base extra action unchanged")
	for route: StringName in [&"A", &"B"]:
		var recruit := unit(7,route,1)
		check(recruit.get_stats().max_hp == 24000 and recruit.get_stats().magic_attack == 18000, "Tier1 magic growth")
		check(recruit.promote(route) and not recruit.promote(route), "Two tiers only")
		check(recruit.get_stats().max_hp == 30000 and recruit.get_stats().magic_attack == 22500, "Tier2 cumulative growth")
		var sim := battle({2:recruit})
		var actor := sim.get_unit(&"ally",2)
		check(actor.get_stats().magic_attack == 24750 and not actor.is_spirit_form, "Entry passive and fresh form")
		check(not recruit.promote(&"B" if route == &"A" else &"A"), "Routes cannot mix")
		check(recruit.describe_build().contains("通灵积魂"), "Purchase preview describes soul policy")
		if route == &"A":
			check(recruit.describe_build().contains("完整行动链") and actor.first_death_souls == 2, "A chain quota and death reward are visible/configured")
		else:
			check(recruit.describe_build().contains("本战最多3次") and actor.first_death_souls == 1, "B battle quota is not mislabeled as round quota")
	return true

func double_combo_chain() -> bool:
	var sim := battle({2:unit(7,&"A",1),5:unit(0)})
	var amy := sim.get_unit(&"ally",2)
	amy._spirit_threshold = 1000
	var first := act(sim,amy)
	check(first.extra_count == 2, "A1 ultimate replaces original one with exactly two")
	amy.gain_morale(100)
	var extra := sim.step()
	check(extra.ultimate and extra.source == &"extra" and extra.extra_count == 0, "Extra ultimate cannot recurse in same chain")
	sim.step()
	check(sim._extra_actions.is_empty(), "Two extra opportunities drain without renewal")
	check(act(sim,amy).extra_count == 2, "Next normal action opens fresh combo quota")
	var spirit := battle({2:unit(7,&"A",2)})
	amy = spirit.get_unit(&"ally",2)
	amy.gain_spirit_souls(10)
	amy.trigger_spirit()
	amy._spirit_threshold = 1000
	check(act(spirit,amy,false).extra_count == 2, "A2 spirit basic grants double combo")
	amy.gain_morale(100)
	check(spirit.step().extra_count == 0 and spirit.step().extra_count == 0, "Spirit basic/ultimate share one combo quota")
	return true

func transform_keeps_chain() -> bool:
	var sim := battle({2:unit(7,&"A",2)})
	var amy := sim.get_unit(&"ally",2)
	amy.gain_spirit_souls(9)
	var first := act(sim,amy)
	check(first.extra_count == 2 and amy.is_spirit_form, "First ultimate triggers spirit after granting two")
	var chain := sim.effects.chain_id
	var immediate := sim.step()
	check(immediate.extra_kind == &"spirit" and immediate.extra_count == 0, "Spirit takes priority but cannot renew combo")
	check(sim.effects.chain_id == chain and amy.spirit_souls == 2, "Immediate spirit is second action of same chain")
	check(sim.step().extra_count == 0 and amy.spirit_souls == 5, "Third action yields three souls")
	check(sim.step().extra_count == 0 and amy.spirit_souls == 9, "Fourth action yields four souls")
	check(sim._extra_actions.is_empty(), "No autonomous infinite chain")
	return true

func progressive_souls() -> bool:
	var sim := battle({2:unit(7,&"A",2),5:unit(0),6:unit(1)})
	var amy := sim.get_unit(&"ally",2)
	amy._spirit_threshold = 1000
	var friend := sim.get_unit(&"ally",5)
	var other := sim.get_unit(&"ally",6)
	var first := act(sim,friend,false)
	for receiver: BattleUnit in [friend,other,friend,friend,friend]:
		sim._grant_extra(friend,receiver,&"test_chain",int(first.root_action))
	for i in range(5): sim.step()
	var gains: Array = events(sim,&"spirit_souls_gained").filter(func(x): return x.entity == amy.entity_id)
	check(gains.map(func(x): return x.amount) == [1,2,1,3,4,4], "Per-actor chain count grows 1/2/3/4, another actor starts at one")
	check(amy.spirit_souls == 15, "Progressive rewards replace original extra +2")
	var previous := int(sim.effects.chain_actions[friend.entity_id])
	sim._grant_extra(friend,friend,&"skip_test",int(first.root_action))
	friend.add_status(BattleUnit.StatusEffect.CONTROL,&"test")
	check(sim.step().type == &"action_skipped" and int(sim.effects.chain_actions[friend.entity_id]) == previous, "Control skip neither counts nor grants souls")
	friend.clear_status(BattleUnit.StatusEffect.CONTROL)
	act(sim,friend,false)
	check(amy.spirit_souls == 16 and sim.effects.chain_actions[friend.entity_id] == 1, "Next normal action resets chain count")
	return true

func first_death_and_reset() -> bool:
	var party := {2:unit(7,&"A",2),5:unit(0)}
	var sim := battle(party)
	var amy := sim.get_unit(&"ally",2)
	amy.apply_damage(amy.current_hp)
	sim.step()
	var death_gains: Array = events(sim,&"spirit_souls_gained").filter(func(x): return x.reason == &"first_death")
	check(death_gains.size() == 1 and death_gains[0].amount == 2, "Dead A2 Amy receives own first-death two souls")
	amy.gain_spirit_souls(10)
	sim._settle_spirits(null,false,[],sim.action_number)
	check(amy.is_alive(), "Spirit revives promoted Amy")
	amy.apply_damage(amy.current_hp)
	sim.step()
	check(events(sim,&"spirit_souls_gained").filter(func(x): return x.reason == &"first_death").size() == 1, "Repeated death cannot farm souls")
	var fresh := battle(party)
	amy = fresh.get_unit(&"ally",2)
	check(amy.spirit_souls == 0 and not amy.is_spirit_form, "New battle resets soul/form")
	check(amy.get_stats().magic_attack == 24750 and amy.first_death_souls == 2, "New battle keeps promotion snapshot")
	return true

func followup_resolution() -> bool:
	var sim := battle({2:unit(7,&"B",1)})
	var amy := sim.get_unit(&"ally",2)
	var target := sim.get_unit(&"enemy",2)
	amy.add_temporary_modifier(StatModifier.create(&"crit",&"test",&"critical_rate",-.05))
	var normal := act(sim,amy,false)
	check(normal.resolution.damage == 13850 and normal.resolution.followup_damage == 4950, "B1 combines 8900 main and 4950 follow-up")
	check(normal.target_morale_after-normal.target_morale_before == 25 and amy.spirit_souls == 1, "One attack, one hit morale, one action soul")
	amy.add_temporary_modifier(StatModifier.create(&"crit",&"test",&"critical_rate",1))
	var critical := act(sim,amy,false)
	check(critical.resolution.damage == 22750, "Critical doubles main damage only")
	target.add_temporary_modifier(StatModifier.create(&"block",&"test",&"block_rate",1))
	var blocked := act(sim,amy,false)
	check(blocked.resolution.damage == 11625 and blocked.resolution.critical == &"not_checked", "Block reduces main only, preserves short circuit")
	target.add_temporary_modifier(StatModifier.create(&"dodge",&"test",&"evasion_rate",1))
	check(act(sim,amy,false).resolution.damage == 0, "Miss cancels entire hit including follow-up")
	target.remove_temporary_from_source(&"test")
	effect(sim,target,target,"ward")
	check(act(sim,amy,false).resolution.outcome == &"IMMUNE", "Personal immunity absorbs entire hit")
	effect(sim,target,target,"shared_ward")
	check(act(sim,amy,false).resolution.damage == 0, "Shared immunity also absorbs follow-up")
	var lethal := battle({2:unit(7,&"B",1)})
	var owner := lethal.get_unit(&"ally",2)
	owner.add_temporary_modifier(StatModifier.create(&"crit",&"test",&"critical_rate",-.05))
	var victim := lethal.get_unit(&"enemy",2)
	victim.apply_damage(victim.current_hp-11000)
	var kill := act(lethal,owner,false)
	check(kill.hp_lost == 11000 and not victim.is_alive(), "Follow-up can finish a target surviving main damage")
	check(events(lethal,&"unit_died").size() == 1 and victim.current_morale == 50, "Combined lethal hit reports one death and no surviving-hit morale")
	var high := battle({2:unit(7,&"B",2)})
	owner = high.get_unit(&"ally",2)
	owner.add_temporary_modifier(StatModifier.create(&"crit",&"test",&"critical_rate",-.05))
	owner.add_temporary_modifier(StatModifier.create(&"odd",&"test",&"magic_attack",1))
	var fractional := act(high,owner,false)
	check(fractional.resolution.damage == 20039 and is_equal_approx(fractional.resolution.followup_damage,8662.85), "B2 combines fractional follow-up before upward rounding")
	var payload := owner.prepare_basic_attack()
	var adjusted := DamageResolver.resolve(owner,high.get_unit(&"enemy",2),payload,high.rules,high._rng,
		{"hit_passed":true,"followup_damage":8662.85,"damage_bonus":.2,"reduction":.1})
	check(adjusted.damage == 21642, "Damage bonus and reduction affect both main and follow-up before one rounding")
	return true

func outnumbered_quota() -> bool:
	var sim := battle({2:unit(7,&"B",2)})
	var amy := sim.get_unit(&"ally",2)
	amy.gain_spirit_souls(50)
	var activations := sim._settle_spirits(null,false,[],1)
	check(activations.size() == 5 and sim.effects.pending_extras.size() == 3, "Five transformations reserve at most three inverse extras")
	check(sim.effects.flush_extras(1) == 3, "Three successful grants commit three battle uses")
	sim._queue_spirit_actions(activations)
	check(sim._extra_actions[0].extra_kind == &"spirit", "Spirit immediate actions stay before inverse extras")
	sim._extra_actions.clear()
	amy.gain_spirit_souls(10)
	sim._settle_spirits(null,false,[],2)
	check(sim.effects.pending_extras.is_empty(), "Repeated spirit cannot reset battle quota")
	var tie := battle({2:unit(7,&"B",2),5:unit(0)}, {2:unit(4),5:unit(1)})
	amy = tie.get_unit(&"ally",2)
	amy.apply_damage(amy.current_hp)
	amy.gain_spirit_souls(10)
	tie._settle_spirits(null,false,[],1)
	check(amy.is_alive() and tie.effects.pending_extras.is_empty(), "Restored Amy counts in 2-vs-2 tie, no inverse grant")
	var friend := tie.get_unit(&"ally",5)
	friend.apply_damage(friend.current_hp)
	amy.gain_spirit_souls(10)
	tie._settle_spirits(null,false,[],2)
	check(tie.effects.flush_extras(2) == 1, "Earlier tie did not spend a battle use")
	check(battle({2:unit(7,&"B",2)}).effects.limits.is_empty(), "Fresh battle resets inverse quota")
	return true

func cancelled_combo() -> bool:
	var sim := battle({2:unit(7,&"A",1),5:unit(0)})
	var amy := sim.get_unit(&"ally",2)
	sim.rules.max_actions = 1
	sim.action_number = 1
	amy.apply_damage(amy.current_hp-1)
	var cast := act(sim,amy)
	check(not amy.is_alive() and cast.extra_count == 0, "Overtime death cancels pending double combo")
	check(not sim.effects.limits.has("ally:2:double_combo:chain:1") and sim.effects.pending_limits.is_empty(), "Cancelled batch spends no shared quota")
	return true

func offer_amy(shop: RecruitmentShop, grade: int, route: String = "A") -> void:
	for card in shop.stock:
		if card.index == 7 and card.grade == grade:
			shop.offers = [card.duplicate(true), {}, {}, {}, {}]
			shop.offers[0].route = route
			shop.revision += 1
			return

func amy_purchase() -> bool:
	for route: StringName in [&"A",&"B"]:
		var shop := RecruitmentShop.new()
		shop.initialize(ROSTER,RunRandom.create_rng("amy-purchase",&"test",&"shop"))
		shop.open_shop(true)
		offer_amy(shop,0)
		check(shop.buy(0,shop.revision), "Recruit C Amy")
		offer_amy(shop,0)
		check(shop.quote(0).needs_route and not shop.buy(0,shop.revision), "C+C requires route without spending on missing choice")
		check(shop.buy(0,shop.revision,route) and shop.gold == 20, "Second C selects actual Amy route")
		shop.gold = 100
		offer_amy(shop,1)
		check(shop.buy(0,shop.revision), "B+B advances Amy to tier2")
		var recruit := RecruitmentShop.make_recruit(ROSTER.characters[7],shop.owned[7],&"amy_owned")
		check(recruit.promotion_route == route and recruit.promotion_tier == 2, "Owned route retained")
		var first := battle({2:recruit})
		first.get_unit(&"ally",2).apply_damage(999)
		var next := battle({2:RecruitmentShop.make_recruit(ROSTER.characters[7],shop.owned[7],&"amy_owned")})
		check(next.get_unit(&"ally",2).current_hp == 30000 and not next.get_unit(&"ally",2).is_spirit_form, "Purchased promotion survives rebuilding while wounds reset")
		offer_amy(shop,2)
		check(shop.buy(0,shop.revision) and shop.owned[7].grade == 3, "A+A still supports S transaction")
		var top := RecruitmentShop.make_recruit(ROSTER.characters[7],shop.owned[7],&"amy_owned")
		check(top.describe_build() == recruit.describe_build(), "S retains designed tier2 without invented third tier")
	return true

func amy_replay() -> bool:
	for route: StringName in [&"A",&"B"]:
		var histories: Array = []
		for repeat in range(2):
			var sim := battle({2:unit(0),4:unit(1),5:unit(7,route,2),6:unit(5),8:unit(6)})
			var steps := 0
			while sim.phase == &"running" and steps < 1500:
				sim.step()
				steps += 1
			check(sim.phase == &"finished" and sim.result in [&"ally",&"enemy",&"draw"], "Promoted Amy team terminates")
			histories.append(sim.events.duplicate(true))
		check(histories[0] == histories[1], "Promotion chain replays deterministically")
	return true
