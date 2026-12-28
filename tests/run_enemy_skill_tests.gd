extends "res://tests/run_promotion_tests.gd"
var catalog := EnemySkillCatalog.new()
var dummy_sequence := 0

func enemy(id: String, instance_id: StringName = &"fixture") -> RunUnit:
	return RunUnit.create(catalog.character(id), instance_id)

func dummy() -> RunUnit:
	dummy_sequence += 1
	var definition := catalog.character("neutral_guard")
	definition.base_stats.max_hp = 1000000
	definition.base_stats.physical_defense = 1000
	definition.base_stats.magic_defense = 1000
	return RunUnit.create(definition, StringName("dummy_%d" % dummy_sequence))

func cast_seal(sim: BattleSimulation, owner: BattleUnit, target: BattleUnit, kind: String, rounds: int = 3) -> bool:
	return effect(sim,owner,target,kind,1,{"rounds":rounds})

func run() -> void:
	create_timer(120).timeout.connect(func(): quit(1))
	var cases := [&"catalog_cases", &"damage_heal_drain", &"wards_and_piercing", &"silence_cases",
		&"spirit_seal_cases", &"entry_protection", &"control_souls", &"shared_instances", &"scenario_replays"]
	for case in cases:
		if call(case) != true:
			failures += 1
			push_error("Incomplete case: " + String(case))
	await lab_ui()
	print("ENEMY_SKILL_TESTS: %d cases, %d checks, %d failures" % [cases.size()+1,checks,failures])
	quit(1 if failures else 0)

func catalog_cases() -> bool:
	check(catalog.data.characters.size() == 23 and catalog.data.scenarios.size() == 26, "21 graded enemies, 2 neutral, baseline and 4 combinations")
	for row: Dictionary in catalog.data.characters:
		var definition := catalog.character(row.id)
		check(definition.validation_errors().is_empty(), "Valid " + row.id)
		check(definition.basic_skill is SkillDefinition and definition.ultimate_skill is SkillDefinition, "Common skill base")
		check(definition.entry_passives.is_empty(), "No unintended 10-percent entry passive")
		var recruit := RunUnit.create(definition,&"preview")
		check(not recruit.describe_build().contains("入场较高双攻提升10%"), "Preview reports actual skills")
		check(recruit.get_bindings().size() == row.bindings.size()+row.passives.size(), "Each binding registered once")
	for i in range(26): check(catalog.encounter(i).validation_errors().is_empty(), "Encounter valid")
	check(EffectKeyword.from_data({"kind":"heal"}) is HealKeyword, "Polymorphic heal")
	check(EffectKeyword.from_data({"kind":"shared_ward"}) is SharedWardKeyword, "Polymorphic shared ward")
	return true

func damage_heal_drain() -> bool:
	for level in range(1,4):
		var sim := battle({2:enemy("damage_%d" % level)}, {2:dummy()})
		check(act(sim,sim.get_unit(&"ally",2)).resolution.damage == [21500,29000,36500][level-1], "High damage grade")
		sim = battle({2:enemy("heal_%d" % level),5:dummy(),8:dummy()})
		var healer := sim.get_unit(&"ally",2)
		var one := sim.get_unit(&"ally",5)
		var two := sim.get_unit(&"ally",8)
		one.apply_damage(200000)
		two.apply_damage(100000)
		act(sim,healer)
		var amount: int = [15000,22500,30000][level-1]
		check(one.current_hp == 800000+amount and two.current_hp == 900000+amount, "Heal frozen two lowest ratios")
		effect(sim,healer,one,"healing_block")
		act(sim,healer)
		check(one.current_hp == 800000+amount, "Healing block prevents ordinary recovery")
		check(events(sim,&"keyword_effect").filter(func(x): return x.keyword == &"heal" and x.actual == 0).size() == 1, "Actual healing recorded")
		sim = battle({2:enemy("drain_%d" % level)}, {2:dummy(),5:dummy()})
		for slot in [2,5]: sim.get_unit(&"enemy",slot).gain_morale(50)
		act(sim,sim.get_unit(&"ally",2))
		check(sim.get_unit(&"enemy",2).current_morale == 100-25*level and sim.get_unit(&"enemy",5).current_morale == 100-25*level, "Drain two highest morale")
		act(sim,sim.get_unit(&"ally",2))
		check(sim.get_unit(&"enemy",2).current_morale == maxi(0,100-50*level), "Drain clamps zero")
	return true

func wards_and_piercing() -> bool:
	for level in range(1,4):
		var sim := battle({2:enemy("ward_%d" % level),5:dummy()})
		act(sim,sim.get_unit(&"ally",2))
		check(sim.effects.shared[&"ally"].size() == level, "Ward amount shared not per target")
		act(sim,sim.get_unit(&"ally",2))
		check(sim.effects.shared[&"ally"].size() == mini(3,2*level), "Ward cap three")
		sim = battle({2:enemy("pierce_%d" % level)}, {2:dummy()})
		var actor := sim.get_unit(&"ally",2)
		var target := sim.get_unit(&"enemy",2)
		effect(sim,target,target,"ward",2)
		for cast in range(7):
			effect(sim,target,target,"shared_ward",3)
			var result := act(sim,actor)
			var pierces := cast % (4-level) == 0
			check((result.resolution.damage > 0) == pierces, "Pierce frequency follows committed casts")
			check(sim.effects.shared[&"enemy"].size() == (3 if pierces else 2), "Pierce preserves shared pool")
			check(sim.effects.state(target).ward.size() == 2, "Shared/pierce preserve personal pool")
	var sim := battle({2:enemy("pierce_3")},{2:unit(10)})
	var actor := sim.get_unit(&"ally",2)
	var target := sim.get_unit(&"enemy",2)
	target.add_temporary_modifier(StatModifier.create(&"pierce_fixture_hp",&"fixture",&"max_hp",1000000))
	target.heal(1000000)
	effect(sim,target,target,"ward",2)
	effect(sim,target,target,"shared_ward",3)
	var result := act(sim,actor)
	check(result.resolution.damage > 0 and target.spirit_souls == 0 and events(sim,&"immunity_consumed").is_empty(), "Pierced immunity gives no souls or consume callbacks")
	target.add_temporary_modifier(StatModifier.create(&"dodge",&"test",&"evasion_rate",1))
	check(act(sim,actor).resolution.outcome == &"MISS", "Piercing does not bypass dodge")
	target.remove_temporary_from_source(&"test")
	target.add_temporary_modifier(StatModifier.create(&"block",&"test",&"block_rate",1))
	check(act(sim,actor).resolution.outcome == &"BLOCK", "Piercing does not bypass block")
	target.remove_temporary_from_source(&"test")
	actor.add_temporary_modifier(StatModifier.create(&"crit",&"test",&"critical_rate",1))
	check(act(sim,actor).resolution.outcome == &"CRITICAL", "Piercing still permits critical")
	# Partial shared protection must allocate only to unpierced hit targets.
	sim = battle({2:dummy()}, {2:dummy(),5:dummy()})
	actor = sim.get_unit(&"ally",2)
	var a := sim.get_unit(&"enemy",2)
	var b := sim.get_unit(&"enemy",5)
	effect(sim,a,a,"shared_ward",3)
	var protected := sim.effects.immunities([a,b],[true,true],actor,{a.entity_id:true})
	check(not protected.has(a.entity_id) and protected.has(b.entity_id) and sim.effects.shared[&"enemy"].size() == 2, "Partial pierce consumes one shared charge for remaining target")
	sim.effects.immunities([a,b],[true,true],actor,{a.entity_id:true,b.entity_id:true})
	check(sim.effects.shared[&"enemy"].size() == 2, "All pierced does not consume")
	sim.effects.immunities([a,b],[false,false],actor)
	check(sim.effects.shared[&"enemy"].size() == 2, "All miss does not consume")
	# The shared attack context includes follow-up damage and ordinary on-hit effects.
	sim = battle({2:enemy("pierce_3")},{2:dummy()})
	actor = sim.get_unit(&"ally",2)
	target = sim.get_unit(&"enemy",2)
	actor.bindings.append(SkillBinding.from_data("followup", {"trigger":"damage","target":{"mode":"recipient"},"effect":{"kind":"followup","magic":.5}}))
	actor.bindings.append(SkillBinding.from_data("drain_hit", {"trigger":"hit","target":{"mode":"recipient"},"effect":{"kind":"drain","amount":25}}))
	effect(sim,target,target,"ward",2)
	result = act(sim,actor)
	check(result.resolution.damage == 15500 and sim.effects.state(target).ward.size() == 2, "Pierce includes follow-up without consuming protection")
	check(target.current_morale == 50, "Pierced hit still grants hit morale then applies drain")
	return true

func silence_cases() -> bool:
	for level in range(1,4):
		var sim := battle({2:enemy("silence_%d" % level)},{2:dummy(),5:dummy(),8:dummy()})
		act(sim,sim.get_unit(&"ally",2))
		check(sim.units.filter(func(x): return x.blocks(&"ultimate")).size() == level, "Seal high morale target count")
	var sim := battle({2:enemy("silence_1")},{2:unit(7)})
	var caster := sim.get_unit(&"ally",2)
	caster.add_temporary_modifier(StatModifier.create(&"seal_fixture_hp",&"fixture",&"max_hp",1000000))
	caster.heal(1000000)
	var amy := sim.get_unit(&"enemy",2)
	effect(sim,amy,amy,"ward",2)
	effect(sim,amy,amy,"taunt",2)
	act(sim,caster)
	check(sim.effects.state(amy).ward.size() == 2 and sim.effects.state(amy).taunt.amount == 2, "Pure seal ignores attack protection and taunt")
	var cast := act(sim,amy)
	check(not cast.ultimate and cast.actor_morale_after == 100 and cast.extra_count == 0, "Seal forces basic, keeps morale, no ultimate extra")
	check(amy.spirit_souls == 1 and not amy.is_controlled, "Seal still acts and collects souls")
	sim._grant_extra(amy,amy,&"test",1)
	check(not sim.step().ultimate, "Extra opportunity also obeys seal")
	amy.add_status(BattleUnit.StatusEffect.CONTROL,&"test")
	check(act(sim,amy).type == &"action_skipped" and amy.blocks(&"ultimate"), "Stun skip distinct from seal")
	amy.clear_status(BattleUnit.StatusEffect.CONTROL)
	check(not amy.blocks(&"ultimate"), "Control cleanse removes seal")
	cast_seal(sim,caster,amy,"ultimate_seal")
	sim.round_number = 2
	sim.effects.begin_round()
	check(amy.blocks(&"ultimate"), "Seal lasts next round")
	sim.round_number = 3
	sim.effects.begin_round()
	check(not amy.blocks(&"ultimate"), "Seal expires before following round")
	amy.gain_spirit_souls(10)
	amy.trigger_spirit()
	cast_seal(sim,caster,amy,"ultimate_seal")
	check(not act(sim,amy).ultimate, "Transformed ultimate also sealed")
	amy.gain_spirit_souls(10)
	check(amy.trigger_spirit() and not amy.blocks(&"ultimate"), "Spirit cleanse can remove ultimate seal")
	return true

func spirit_seal_cases() -> bool:
	var sim := battle({2:unit(7),5:dummy()},{2:enemy("seal_1"),5:dummy()})
	var amy := sim.get_unit(&"ally",2)
	var source := sim.get_unit(&"enemy",2)
	check(amy.blocks(&"spirit") and not amy.is_controlled, "Entry seal applied without disabling actions")
	amy.gain_spirit_souls(20)
	check(not amy.trigger_spirit() and amy.spirit_souls == 20, "No soul spending under seal")
	# End the real first round; expiry must settle before the next normal opportunity.
	sim._remaining.clear()
	sim._cursors = {&"ally":sim._orders[&"ally"].size(), &"enemy":sim._orders[&"enemy"].size()}
	var next := sim.step()
	check(sim.round_number == 2 and next.extra_kind == &"spirit" and amy.spirit_transform_count == 2, "Round expiry releases both transformations before normal action")
	check(not amy.blocks(&"spirit") and amy.is_spirit_form, "Form active after expiry")
	cast_seal(sim,source,amy,"spirit_seal")
	check(amy.is_spirit_form and amy.blocks(&"spirit"), "Re-seal retains transformed form")
	amy.gain_spirit_souls(10)
	effect(sim,amy,amy,"cleanse",1,{"control":true})
	check(sim.step().extra_kind == &"spirit", "External cleanse releases at safe boundary")
	# Dead medium preserves seal until its source dies; no farming first deaths.
	sim = battle({2:unit(7),5:dummy()},{2:enemy("seal_3"),5:dummy()})
	amy = sim.get_unit(&"ally",2)
	source = sim.get_unit(&"enemy",2)
	amy.apply_damage(amy.current_hp)
	amy.gain_spirit_souls(20)
	sim.step()
	check(not amy.is_alive() and amy.blocks(&"spirit") and amy.spirit_souls >= 20, "Dead sealed medium cannot revive")
	source.apply_damage(source.current_hp)
	var released := sim.step()
	check(amy.is_alive() and not amy.blocks(&"spirit") and released.extra_kind == &"spirit", "Source death releases dead medium before victory")
	# Restore the source as a resurrection fixture, then retry entry dispatch.
	source._current_hp = source.get_stats().max_hp
	sim.effects.emit(&"entry",source,{"groups":{},"hostile_phase":true})
	check(not amy.blocks(&"spirit"), "Revived source does not restore its once-per-battle entry seal")
	# Multiple sources are independent.
	var other := sim.get_unit(&"enemy",5)
	cast_seal(sim,other,amy,"spirit_seal")
	check(amy.blocks(&"spirit"), "Other source remains independent")
	amy.remove_status_source(source.entity_id)
	check(amy.blocks(&"spirit"), "Removing first source does not erase second")
	# Whole side dead cannot wait for expiration.
	sim = battle({2:unit(7)},{2:enemy("seal_3")})
	amy = sim.get_unit(&"ally",2)
	amy.gain_spirit_souls(20)
	amy.apply_damage(amy.current_hp)
	sim.step()
	check(sim.phase == &"finished" and sim.result == &"enemy", "Sealed full wipe loses immediately")
	return true

func entry_protection() -> bool:
	for reversed in [false,true]:
		var definition: CharacterDefinition = ROSTER.characters[7].duplicate(true)
		var protection := PassiveSkillDefinition.new()
		protection.skill_id = &"entry_guard"
		protection.display_name = "入场保护"
		protection.bindings.append(SkillBinding.from_data("guard",{"trigger":"entry","target":{"mode":"self"},"effect":{"kind":"control_guard"}}))
		definition.passive_skills.append(protection)
		var protected := RunUnit.create(definition,&"protected")
		var sim := battle({2:enemy("seal_3")} if reversed else {2:protected}, {2:protected} if reversed else {2:enemy("seal_3")})
		var amy := sim.get_unit(&"enemy" if reversed else &"ally",2)
		check(not amy.blocks(&"spirit") and sim.effects.state(amy).control_guard.is_empty(), "Entry protection precedes hostile seal regardless of side")
		var caster := sim.get_unit(&"ally" if reversed else &"enemy",2)
		sim.effects.emit(&"entry",caster,{"groups":{},"hostile_phase":true})
		check(not amy.blocks(&"spirit"), "Blocked entry attempt still spends once-per-battle limit")
	return true

func control_souls() -> bool:
	var sim := battle({2:unit(9),5:enemy("silence_1")},{2:unit(7)})
	var medium := sim.get_unit(&"ally",2)
	var caster := sim.get_unit(&"ally",5)
	var target := sim.get_unit(&"enemy",2)
	effect(sim,target,target,"control_guard")
	cast_seal(sim,caster,target,"ultimate_seal")
	sim.effects.flush_souls()
	check(medium.spirit_souls == 2 and not target.blocks(&"ultimate"), "Blocked seal grants controlling side souls")
	cast_seal(sim,caster,target,"ultimate_seal")
	cast_seal(sim,caster,target,"spirit_seal")
	sim.effects.stun(caster,target,{}, {"groups":{}})
	sim.effects.flush_souls()
	check(medium.spirit_souls == 2, "All three control types share target-round soul quota")
	var count := events(sim,&"control_applied").size()
	cast_seal(sim,caster,target,"spirit_seal")
	check(events(sim,&"control_applied").size() == count, "Refresh does not emit control applied twice")
	return true

func shared_instances() -> bool:
	var definition := catalog.character("pierce_1")
	var one := RunUnit.create(definition,&"one")
	var two := RunUnit.create(definition,&"two")
	var before := JSON.stringify(definition.ultimate_skill.bindings[0].condition)
	var sim := battle({2:one,5:two},{2:dummy()})
	var target := sim.get_unit(&"enemy",2)
	for slot in [2,2,5]:
		effect(sim,target,target,"shared_ward",3)
		var result := act(sim,sim.get_unit(&"ally",slot))
		check((result.resolution.damage > 0) == (slot == 5 or sim.action_number == 1), "Shared definition keeps separate skill counts")
	check(JSON.stringify(definition.ultimate_skill.bindings[0].condition) == before, "Shared definition unchanged")
	# Same resource on the opposing team follows the same calculation.
	var swapped := battle({2:dummy()},{2:RunUnit.create(definition,&"other")})
	target = swapped.get_unit(&"ally",2)
	effect(swapped,target,target,"shared_ward",3)
	check(act(swapped,swapped.get_unit(&"enemy",2)).resolution.damage == 14000, "Same skill works on enemy side")
	return true

func scenario_replays() -> bool:
	for index in range(26):
		var history: Array = []
		for repeat in range(2):
			var sim := battle({2:unit(0),4:unit(5),5:unit(7,&"A",2),6:unit(1),8:unit(6)},catalog.party(index))
			var count := 0
			while sim.phase == &"running" and count < 1500:
				sim.step()
				count += 1
			check(sim.phase == &"finished" and sim.result in [&"ally",&"enemy",&"draw"], "Scenario terminates")
			if repeat == 0: history = sim.events.duplicate(true)
			else: check(history == sim.events, "Scenario deterministic replay")
	return true

func lab_ui() -> void:
	var scene: PackedScene = load("res://scenes/battle/enemy_skill_lab.tscn")
	var ui = scene.instantiate()
	root.add_child(ui)
	await process_frame
	check(ui.scenario_picker.item_count == 26 and not ui.flow_mode, "Lab exposes all scenarios without changing adventure")
	ui.select_scenario(21)
	check(ui.simulation.get_unit(&"enemy",5).display_name.contains("镇魂"), "Selection rebuilds enemy party")
	ui._on_roster_pressed(7)
	check(ui.promote_selected(&"A"), "Lab supports player promotion")
	ui.start_battle()
	ui._timer.stop()
	check(ui.scenario_picker.disabled, "Cannot switch fixture during battle")
	var count := 0
	while ui.simulation.phase == &"running" and count < 1500:
		ui._advance_battle()
		count += 1
	ui.return_to_formation()
	check(not ui.scenario_picker.disabled and ui.promotions[7].tier == 1, "Return preserves trial team and restores selector")
	ui.queue_free()
	await process_frame
