extends "res://tests/run_promotion_tests.gd"
## Central integration suite. Uses the same encounter snapshots, promotion path,
## action queue and event log that the actual preparation and battle screens use.
const FIRST := preload("res://data/run/first_act.tres")
const SECOND := preload("res://scripts/run/second_act_content.gd")
const THIRD := preload("res://scripts/run/third_act_content.gd")


func run() -> void:
	create_timer(150).timeout.connect(func(): quit(1))
	_all_routes()
	_stat_boundary()
	_boss_rosters()
	_cache_and_ward()
	_rebirth_and_reinforcement()
	_missed_buffs()
	_gear_assignment()
	await _player_preview()
	print("CHALLENGE_COMBAT_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func _all_routes() -> void:
	var healing := 0
	var spirit_skills := 0
	for index in ROSTER.characters.size():
		for route: StringName in [&"A", &"B"]:
			var definition := ROSTER.characters[index]
			var veteran := RecruitmentShop.make_recruit(definition, {"grade":2, "route":route, "tier":2}, &"veteran")
			var master := RecruitmentShop.make_recruit(definition, {"grade":3, "route":route, "tier":2}, &"master")
			check(master != null and master.is_s_grade and master.promotion_route == route, "S retains the route on %s" % definition.definition_id)
			if master == null or veteran == null: continue
			check(not master.apply_s_grade(), "S boost cannot stack")
			var a := veteran.get_stats()
			var s := master.get_stats()
			check(s.max_hp == roundi(a.max_hp * 1.15) and s.physical_attack == roundi(a.physical_attack * 1.12) and s.magic_attack == roundi(a.magic_attack * 1.12), "S personal growth")
			check(s.speed == a.speed and s.magic_defense == a.magic_defense and s.physical_defense == a.physical_defense, "No hidden speed or defense modifier")
			var actor := BattleUnit.create_from_run(master, &"ally:2", &"ally", &"2")
			for transformed in [false, true]:
				if transformed and master.profession != CharacterDefinition.Profession.SPIRIT_MEDIUM: continue
				for ultimate in [false, true]:
					var original := veteran.get_spirit_ultimate_skill() if ultimate else veteran.get_spirit_basic_skill()
					if not transformed: original = veteran.get_ultimate_skill() if ultimate else veteran.get_basic_skill()
					var active := actor.inspection_skill(ultimate, transformed)
					check(active.skill_id == original.skill_id and active.deals_damage == original.deals_damage, "Same attack identity")
					if not original.deals_damage: continue
					if transformed: spirit_skills += 1
					check(is_equal_approx(active.multiplier, snappedf(original.multiplier * 1.1, 0.0001)), "S main coefficient")
					if original.secondary_multiplier >= 0:
						check(is_equal_approx(active.secondary_multiplier, snappedf(original.secondary_multiplier * 1.1, 0.0001)), "S secondary coefficient")
			var own := master.get_bindings()
			var plain := veteran.get_bindings()
			for k in own.size():
				if own[k].effect.kind not in [&"heal", &"followup"]: continue
				for stat in ["magic", "hp"]:
					if not own[k].effect.parameters.has(stat): continue
					healing += 1
					var coefficient := float(plain[k].effect.parameters[stat])
					check(is_equal_approx(own[k].effect.parameters[stat], snappedf(coefficient * 1.1, 0.0001)), "S supporting coefficient")
			check(unit(index, route, 2).get_stats().max_hp == a.max_hp, "S does not edit the shared A build")
	check(healing > 0 and spirit_skills > 0, "Coverage includes support and transformed attacks")


func _stat_boundary() -> void:
	var encounter := EncounterDefinition.new()
	encounter.id = &"scaled_test"
	encounter.display_name = "测试受令单位"
	encounter.enemy_slots.assign([2])
	encounter.enemy_characters.assign([ROSTER.characters[2]])
	encounter.order = {"kind":"mirror", "slot":2, "attack":40, "cover":30, "health":1.45}
	encounter.battle_buffs.assign([&"vitality"])
	encounter.hp_multiplier = 1.315
	encounter.attack_multiplier = 1.037
	var base: UnitStats = encounter.create_party()[2].get_stats()
	for level in [0, 1, 10, 25, 37, 50, 80, 99, 100]:
		encounter.configure_challenge(level, 1, 6, &"monster", "stats", &"six")
		var actual: UnitStats = encounter.create_party()[2].get_stats()
		check(actual.max_hp == roundi(base.max_hp * (100+level) / 100.0), "Global health after order and vitality")
		check(actual.magic_attack == roundi(base.magic_attack * (250+level) / 250.0) and actual.physical_attack == roundi(base.physical_attack * (250+level) / 250.0), "Both attacks rounded once")
		check(actual.speed == base.speed and encounter.enemy_grades[2] == 0, "First chapter before cache has scaling only")
		check(encounter.create_party()[2].get_stats().max_hp == actual.max_hp, "No compounding on preview")


func _boss_rosters() -> void:
	var expected := {&"exam_healing_boss":5, &"content_spirit_gate_boss":4, &"second_oathbreaker":5,
		&"second_interdict_commander":2, &"third_final_nexus":5, &"third_relentless_warlord":4}
	var acts: Array[ActDefinition] = [FIRST, SECOND.create_act(), THIRD.create_act()]
	var fought := 0
	for depth in acts.size():
		var act := acts[depth]
		for authored in act.encounter_pool(&"boss", act.rows + 1):
			var fight := act.scaled_encounter(authored, act.rows + 1, &"boss")
			var core := fight.enemy_slots.find(expected[authored.id])
			var signature := fight.enemy_characters[core].ultimate_skill.skill_id
			for level in [0, 9, 10, 34, 35, 64, 65, 69, 70, 80, 100]:
				fight.configure_challenge(level, depth+1, act.rows + 1, &"boss", "roster", &"end")
				var party := fight.create_party()
				check(not party.is_empty() and fight.boss_slot == expected[authored.id], "Authored boss identity")
				if party.is_empty(): continue
				check(party[fight.boss_slot].get_ultimate_skill().skill_id == signature, "Authored special skill is preserved")
				var media := party.values().filter(func(recruit): return recruit.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM)
				check(media.size() == 1, "Exactly one medium per boss")
				if media.is_empty(): continue
				var grade := 3 if level >= 65 else 2 if level >= 35 else 1 if level >= 10 else 0
				check(fight.enemy_grades.values().max() == grade, "Grade threshold on "+String(authored.id))
				for slot in party:
					var recruit: RunUnit = party[slot]
					check(recruit.promotion_tier == mini(2, fight.enemy_grades[slot]) and recruit.is_s_grade == (fight.enemy_grades[slot] == 3), "Visible enemy grade matches its real kit")
				check((fight.rebirth_slot in fight.enemy_slots) == (level >= 70 and depth > 0), "Rebirth on every later boss only")
				if level != 80: continue
				var sim := BattleSimulation.new()
				sim.formation = act.formation
				sim.rules = act.battle_rules
				check(sim.start({2:unit(0), 4:unit(1), 5:unit(2), 6:unit(3), 8:unit(7)}, party, 1301), "Both teams can field a medium")
				if sim.phase != &"running": continue
				var medium: BattleUnit = sim.get_unit(&"enemy", party.find_key(media[0]))
				medium.gain_spirit_souls(medium.spirit_threshold)
				medium.spirit_release_pending = true
				sim.step()
				check(medium.spirit_transform_count >= 1, "Enemy can release its spirit")
				check(sim.run_to_end() in [&"ally", &"enemy", &"draw"], "Boss finishes with a real combat result")
				fought += 1
		for kind: StringName in [&"monster", &"elite"]:
			var ordinary := act.scaled_encounter(act.encounter_pool(kind, 8)[0], 8, kind)
			ordinary.configure_challenge(70, depth+1, 8, kind, "stable", &"next")
			var slot := ordinary.rebirth_slot
			check((slot in ordinary.enemy_slots) == (depth > 0), "Rebirth on all later battle types")
			var roster_before := ordinary.create_party()
			check(roster_before.values().filter(func(recruit): return recruit.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM).size() == int(depth > 0), "One medium after the first boss, none before")
			ordinary.configure_challenge(70, depth+1, 8, kind, "stable", &"next")
			var repeated := ordinary.create_party()
			check(slot == ordinary.rebirth_slot and not repeated.is_empty(), "Stable challenge draw")
			for pos in roster_before:
				check(roster_before[pos].display_name == repeated[pos].display_name, "Stable enemies on repeated builds")
	check(fought == 6, "All six boss parties played out")


func _fixture(level: int, chapter := 2, with_team_rebirth := false, marked := 0, commander := 4) -> BattleSimulation:
	var opposition := {}
	for pos in [2, 4, 5]:
		var recruit := RunUnit.create(ROSTER.characters[0], StringName("test_%d" % pos))
		recruit.add_upgrade(StatModifier.create(&"hp", &"test", &"max_hp", 1000000))
		recruit.field_order = {"kind":"iron", "slot":2, "attack":0, "cover":0}
		recruit.challenge = {"level":level, "chapter":chapter, "after_cache":true, "boss":commander, "rebirth":marked}
		if with_team_rebirth: recruit.encounter_buffs.append(&"rebirth")
		opposition[pos] = recruit
	var tank := unit(0)
	tank.add_upgrade(StatModifier.create(&"hp", &"test", &"max_hp", 1000000))
	return battle({2:tank}, opposition)


func _cache_and_ward() -> void:
	for level in [9, 10]:
		for suppress in [false, true]:
			var sim := _fixture(level)
			var leader := sim.get_unit(&"enemy", 2)
			var before := leader.current_morale
			if suppress: sim.field_order.suppressed_until = 2
			sim._begin_round()
			sim._begin_round()
			check(leader.current_morale == before + (25 if level >= 10 and not suppress else 0), "Cache morale is conditional, with no delayed retry")
			check(events(sim, &"difficulty_triggered").size() == int(level >= 10), "Cache trigger or suppression is logged once")
	for threshold in [59, 60]:
		for chapter in [1, 2, 3]:
			var sim := _fixture(threshold, chapter)
			var guard := sim.get_unit(&"enemy", 4)
			check(EncounterDefinition.guard_slot_for(sim.units, 2) == 4, "Guard excludes the leader and breaks ties by slot")
			var active: bool = threshold >= 60 and chapter > 1
			check(sim.effects.state(guard).get("ward", []).size() == int(active), "Guard unlocks only at difficulty 60")
			sim._begin_round()
			check(sim.effects.state(guard).get("ward", []).is_empty(), "Guard expires before second round")


func _rebirth_and_reinforcement() -> void:
	var sim := _fixture(80, 2, true, 4)
	var boss := sim.get_unit(&"enemy", 4)
	var before := boss.current_morale
	for death in [1,2,3]:
		boss.apply_damage(boss.current_hp)
		check(sim._note_death(boss, &"external"), "Distinct death life cycle")
		var fallen: Array[BattleUnit] = [boss]
		sim._settle_spirits(null, false, fallen, 0)
		check(boss.current_hp == (ceili(boss.get_stats().max_hp * 0.30) if death < 3 else 0), "Two distinct lives, one per death")
		check(boss.current_morale == before and sim._extra_actions.is_empty(), "No free morale or action from revival")
	check(not sim.challenge.grant_reinforcement(), "Dead boss cannot grant an action")
	var lone := _fixture(80)
	for slot in [2, 5]: lone.get_unit(&"enemy", slot).apply_damage(99999999)
	check(not lone.challenge.grant_reinforcement(), "No living allies to reinforce")
	for level in [79, 80, 100]:
		var live := _fixture(level, 1)
		var grants := {}
		for tick in 40:
			if live.round_number > 2: break
			var action := live.step()
			if action.get("extra_kind", &"") != &"reinforcement": continue
			check(action.granted_by == &"enemy:4" and action.actor in [&"enemy:2", &"enemy:5"], "Only a living teammate gets the action")
			check(not grants.has(action.round), "Reinforcement cannot recursively trigger itself")
			grants[action.round] = true
		check(grants.size() == (2 if level >= 80 else 0), "Exactly one bonus opportunity per completed round")


func _missed_buffs() -> void:
	var target := unit(0)
	target.encounter_buffs.assign([&"triage", &"fervor", &"initiative"])
	target.entry_morale_bonus = 50
	var sim := battle({2:unit(1)}, {2:target})
	var enemy := sim.get_unit(&"enemy", 2)
	sim.encounter_buff_runtime.after_action(enemy, false, 0)
	sim._begin_round()
	enemy.apply_damage(100)
	enemy.add_status(BattleUnit.StatusEffect.HEALING_BLOCKED, &"test")
	sim._begin_round()
	var reasons := events(sim, &"encounter_buff_triggered").map(func(event): return event.get("blocked_reason", ""))
	check(reasons == ["气势已满", "气势已满", "生命已满", "禁疗"], "Log separates full morale, health and blocked healing")


func _gear_assignment() -> void:
	const ROUTE := preload("res://tests/expedition_route.gd")
	var bag := EquipmentInventory.new()
	var first := bag.acquire("B02")
	var second := bag.acquire("B02")
	var held := {1:{}, 2:{}}
	check(bag.move(first, 1, 0, held, bag.revision, true), "Equip an existing finished item")
	check(ROUTE.recipient(bag, second, [1, 2], 1) == 2, "Avoid duplicate on the preferred carry")
	check(ROUTE.recipient(bag, second, [1], 1) == -1 and bag.instances[second].owner == -1, "Reserve a duplicate if no eligible teammate exists")


func _player_preview() -> void:
	var ui: Variant = SCENE.instantiate()
	var context := RoomResult.new()
	context.player_promotions = {2:{"grade":3, "tier":2, "route":"B"}}
	context.available_roster.assign([2])
	var first := FIRST.scaled_encounter(FIRST.encounter_pool(&"boss",FIRST.rows + 1)[0], FIRST.rows + 1, &"boss")
	first.configure_challenge(0, 1, FIRST.rows + 1, &"boss", "test", &"boss")
	ui.configure_run(first, {2:2}, 42, context)
	root.add_child(ui)
	await process_frame
	var expected := RecruitmentShop.make_recruit(ROSTER.characters[2], context.player_promotions[2], &"shop")
	check(ui.preview_recruit(2).is_s_grade and ui.preview_recruit(2).get_stats().magic_attack == expected.get_stats().magic_attack, "Purchased S build reaches preparation")
	var control := BattleUnit.create_from_run(expected, &"ally:2", &"ally", &"2")
	var solo: Array[BattleUnit] = [control]
	check(BattleEntrySetup.apply(solo) and ui.simulation.get_unit(&"ally",2).get_stats().magic_attack == control.get_stats().magic_attack, "S attack resolves before entry passives")
	check(ui.simulation.get_unit(&"ally",2).prepare_ultimate_attack().multiplier == expected.get_ultimate_skill().multiplier, "Actual battle uses S multiplier")
	ui.queue_free()
	await process_frame
