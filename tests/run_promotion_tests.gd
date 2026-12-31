extends SceneTree
## Deterministic mechanics tests plus a battle smoke test for every authored stage.

var ROSTER: CharacterRoster = ResourceLoader.load("res://data/characters/starter_roster.tres", "", ResourceLoader.CACHE_MODE_REPLACE)
const FORMATION = preload("res://data/battle/block_formation.tres")
const RULES = preload("res://data/battle/prototype_battle_rules.tres")
const SCENE = preload("res://scenes/battle/minimal_battle.tscn")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func unit(index: int, route: StringName = &"", tier: int = 0) -> RunUnit:
	var recruit := RunUnit.create(ROSTER.characters[index], StringName("unit_%d" % index))
	for level in range(tier): check(recruit.promote(route), "Legal promotion %d %s %d" % [index, route, level])
	return recruit

func battle(party: Dictionary, opposition: Dictionary = {}) -> BattleSimulation:
	if opposition.is_empty():
		for slot in [2,4,5,6,8]:
			var target_def: CharacterDefinition = ROSTER.characters[0].duplicate(true)
			target_def.base_stats = target_def.base_stats.copy()
			target_def.base_stats.max_hp = 1000000
			target_def.base_stats.evasion_rate = 0
			target_def.base_stats.block_rate = 0
			opposition[slot] = RunUnit.create(target_def, StringName("dummy_%d" % slot))
	var result := BattleSimulation.new()
	result.formation = FORMATION.duplicate(true)
	result.rules = RULES.duplicate(true)
	check(result.start(party, opposition, 4388), "Battle starts: " + result.last_error)
	return result

func act(sim: BattleSimulation, actor: BattleUnit, ultimate: bool = true) -> Dictionary:
	sim._extra_actions.clear()
	sim._orders[actor.team_id] = [actor]
	sim._cursors[actor.team_id] = 0
	sim._remaining[actor.entity_id] = true
	sim._current_team = actor.team_id
	actor.try_spend_morale(actor.current_morale)
	if ultimate: actor.gain_morale(100)
	return sim.step()

func effect(sim: BattleSimulation, owner: BattleUnit, target: BattleUnit, kind: String, amount: float = 1, parameters: Dictionary = {}) -> bool:
	parameters.kind = kind
	parameters.amount = amount
	return sim.effects.apply_effect(EffectKeyword.from_data(parameters), owner, target, SkillBinding.new(), {"groups": {}})

func events(sim: BattleSimulation, type: StringName) -> Array[Dictionary]:
	return sim.events.filter(func(x): return x.type == type)

func run() -> void:
	var cases: Array[StringName] = [&"test_catalog_and_routes", &"test_rain", &"test_control", &"test_immunity",
		&"test_spearman", &"test_warlock", &"test_apothecary", &"test_warder", &"test_banner",
		&"test_guard", &"test_swordsman_mage", &"test_hero", &"test_ranger", &"test_musician",
		&"test_expiry_and_consumption", &"test_soul_boundary", &"test_immunity_edges", &"test_seeded_teams"]
	for case: StringName in cases:
		if call(case) != true:
			failures += 1
			push_error("Incomplete test: " + String(case))
	await test_ui_and_run_state()
	print("PROMOTION_TESTS: %d cases, %d checks, %d failures" % [cases.size()+1, checks, failures])
	quit(1 if failures else 0)

func test_catalog_and_routes() -> bool:
	check(ROSTER.characters.size() == 17 and ROSTER.validation_errors().is_empty(), "Complete catalog validates")
	var builds := 0
	for index in range(ROSTER.characters.size()):
		for route: StringName in [&"A", &"B"]:
			for tier in range(3):
				var recruit := unit(index,route,tier)
				if tier > 0: check(not recruit.promote(&"B" if route == &"A" else &"A"), "Routes cannot mix")
				if tier == 2: check(not recruit.promote(route), "Tier capped at two")
				var sim := battle({2:recruit})
				var actor := sim.get_unit(&"ally",2)
				check(actor.get_stats().max_hp >= recruit.get_stats().max_hp, "Entry takes promoted snapshot")
				var result := act(sim,actor)
				check(result.get("type") in [&"attack",&"skill"], "Authored ultimate executes")
				if index in [7,8,9,10]:
					actor.gain_spirit_souls(actor.spirit_threshold)
					check(actor.trigger_spirit(), "New medium transforms")
					check(not act(sim,actor).is_empty(), "Spirit ultimate executes")
				builds += 1
	check(builds == ROSTER.characters.size() * 6, "All characters x both routes x three stages exercised")
	var mage := unit(2,&"A",2)
	check(mage.get_stats().magic_attack == 22500, "Growth is cumulative, not tier1+tier2")
	var snap := battle({2:mage}).get_unit(&"ally",2)
	check(snap.get_stats().magic_attack == 24750, "Entry rounds promoted stat once")
	var other := unit(2)
	mage.get_basic_skill().multiplier = 99
	check(other.get_basic_skill().multiplier == .5 and mage.get_basic_skill().multiplier == .6, "Skills remain independently owned")
	return true

func test_rain() -> bool:
	var sim := battle({2:unit(8,&"B",2),5:unit(1)})
	var rain := sim.get_unit(&"ally",2)
	var friend := sim.get_unit(&"ally",5)
	friend.try_spend_morale(50)
	var ev := act(sim,rain)
	check(ev.target_count == 3 and rain.spirit_souls == 3, "Rain counts three final targets")
	check(friend.current_morale == 25, "Rain B2 retains exactly 25 morale")
	act(sim,rain)
	check(friend.current_morale == 25, "Rain morale once per round")
	rain.gain_spirit_souls(4)
	sim._queue_spirit_actions(sim._settle_spirits(null,false,[],sim.action_number))
	check(sim.effects.relays.size() == 1, "First transformation establishes relay")
	var spirit_ev := sim.step()
	check(spirit_ev.actor == rain.entity_id and sim.effects.relays.size() == 1, "Owner immediate action cannot collect relay")
	var ally_ev := act(sim,friend,false)
	check(ally_ev.extra_count == 1 and sim.effects.relays.is_empty(), "Next other ally receives relay once")
	rain.gain_spirit_souls(10)
	sim._settle_spirits(null,false,[],sim.action_number)
	check(sim.effects.relays.is_empty(), "Repeated transformation creates no second relay")
	var taunter := sim.get_unit(&"enemy",2)
	effect(sim,taunter,taunter,"taunt",2)
	var before := rain.spirit_souls
	ev = act(sim,rain)
	check(ev.target_count == 1 and ev.resolution.base_power > rain.prepare_ultimate_attack().base_power, "Taunt collapses AoE and activates single-target multiplier")
	check(rain.spirit_souls == before+1, "Taunted AoE earns one target soul")
	return true

func test_control() -> bool:
	for route: StringName in [&"",&"A",&"B"]:
		var recruit := unit(9,route,0 if route == &"" else 1)
		var duel := battle({2:recruit})
		var shooter := duel.get_unit(&"ally",2)
		var victim := duel.get_unit(&"enemy",2)
		var strike := act(duel,shooter)
		check(victim.is_controlled and is_equal_approx(strike.resolution.result_multiplier,1.20),"Stun immediately increases this hit once "+route)
		var sheet := preload("res://scripts/ui/skill_sheet.gd").full(recruit)
		check("出手前" in sheet and "眩晕" in sheet and "20%" in sheet,"Show stun timing and passive")
	for denial in ["ward","control_guard","miss"]:
		var def := ROSTER.characters[9].duplicate(true) as CharacterDefinition
		def.base_stats = def.base_stats.copy()
		if denial=="miss": def.base_stats.hit_rate = 0
		var duel := battle({2:RunUnit.create(def,&"test_zhuli")})
		var victim := duel.get_unit(&"enemy",2)
		if denial!="miss": effect(duel,victim,victim,denial)
		var strike := act(duel,duel.get_unit(&"ally",2))
		check(not victim.is_controlled and events(duel,&"control_applied").is_empty(),"No stun on "+denial)
		if denial=="control_guard": check(is_equal_approx(strike.resolution.result_multiplier,1.0),"No bonus on protected target")
		else: check(strike.resolution.damage==0,"No damage on "+denial)
	var sim := battle({2:unit(9,&"B",2)})
	var caster := sim.get_unit(&"ally",2)
	var enemy := sim.get_unit(&"enemy",2)
	effect(sim,enemy,enemy,"control_guard")
	act(sim,caster)
	check(not enemy.is_controlled and caster.spirit_souls == 2, "Blocked stun still gives two souls")
	check(enemy.current_morale == 50 and not enemy.is_healing_blocked, "Blocked control drains 25 before hit morale, no ban heal")
	act(sim,caster)
	check(enemy.is_controlled and enemy.is_healing_blocked, "Protection did not consume actual stun quota")
	check(caster.spirit_souls == 2, "Actual stun after blocked attempt gives no duplicate souls")
	var skip := act(sim,enemy,false)
	check(skip.type == &"action_skipped" and not enemy.is_controlled, "Stun consumes exactly one opportunity")
	act(sim,caster)
	check(not enemy.is_controlled and caster.spirit_souls == 2, "One actual stun per target per round")
	var aoe := battle({2:unit(9,&"A",2)})
	var medium := aoe.get_unit(&"ally",2)
	check(medium.spirit_threshold == 6, "Three control awards fill the gauge")
	medium.gain_spirit_souls(medium.spirit_threshold)
	check(medium.trigger_spirit() and medium.spirit_souls == 0,"One transformation consumes its threshold")
	var result := act(aoe,medium)
	check(result.target_count == 3 and medium.spirit_souls == 0 and medium.spirit_transform_count == 2, "Three stuns fill and consume the six-soul threshold")
	return true

func test_immunity() -> bool:
	var sim := battle({2:unit(10),4:unit(1),5:unit(2)}, {2:unit(2,&"A",2)})
	var serin := sim.get_unit(&"ally",2)
	var enemy := sim.get_unit(&"enemy",2)
	# Keep recipients alive to isolate charge accounting from lethal damage.
	for ally: BattleUnit in sim.units:
		if ally.team_id == &"ally":
			ally.add_temporary_modifier(StatModifier.create(&"ward_test_hp",&"fixture",&"max_hp",1000000))
			ally.heal(1000000)
	check(sim.effects.shared[&"ally"].size() == 1, "Teamwide entry grants one shared charge, not three")
	effect(sim,serin,sim.get_unit(&"ally",4),"ward")
	var result := act(sim,enemy)
	check(result.target_count == 3 and events(sim,&"immunity_consumed").size() == 1, "One enemy AoE consumes one shared charge")
	for hit in result.targets: check(hit.resolution.outcome == &"IMMUNE" and hit.hp_lost == 0, "Every hit target protected by shared charge")
	check(sim.effects.state(sim.get_unit(&"ally",4)).ward.size() == 1 and serin.spirit_souls == 2, "Personal charge preserved and only two souls earned")
	check(serin.current_morale == 50, "Immune hit provides no received-hit morale")
	act(sim,enemy)
	check(serin.spirit_souls == 4, "Personal ward contributes two independently")
	var b := battle({2:unit(10,&"B",2)})
	var s := b.get_unit(&"ally",2)
	s.gain_spirit_souls(10)
	b._settle_spirits(null,false,[],0)
	check(b.effects.shared[&"ally"].size() == 3, "Entry plus base spirit plus B first spirit reaches shared cap")
	act(b,s)
	check(not b.effects.state(s).has("taunt") and b.effects.shared[&"ally"].size() == 3, "B2 spirit ultimate removes taunt and grants three capped shared charges")
	var a := battle({2:unit(10,&"A",2)})
	var shield := a.get_unit(&"ally",2)
	check(a.effects.state(shield).has("taunt"), "A route starts taunting")
	act(a,a.get_unit(&"enemy",2),false)
	check(shield.current_morale == 65, "Immune event protects Serin and grants 15 morale")
	return true

func test_spearman() -> bool:
	var sim := battle({2:unit(11,&"A",2)})
	var actor := sim.get_unit(&"ally",2)
	var result := act(sim,actor)
	check(result.target_count == 2 and result.extra_count == 1, "Spear A ultimate targets two and grants extra")
	check(is_equal_approx(sim.effects.state(actor).break_buff.amount,.1), "Multi-target attack stores next-break buff")
	var extra := sim.step()
	check(extra.source == &"extra" and extra.resolution.result_multiplier >= 1.2, "First extra gains damage bonus")
	check(not sim.effects.state(actor).has("break_buff"), "Next-attack break consumed")
	check(act(sim,actor).extra_count == 0, "Spear extra grant limited once per round")
	var wide := battle({2:unit(11,&"B",2)})
	result = act(wide,wide.get_unit(&"ally",2))
	check(result.target_count == 3 and result.targets[0].resolution.base_power > result.targets[1].resolution.base_power, "Spear B2 primary and secondary multipliers differ")
	return true

func test_warlock() -> bool:
	var sim := battle({2:unit(12,&"A",2)})
	var actor := sim.get_unit(&"ally",2)
	var first := act(sim,actor)
	var second := act(sim,actor)
	check(first.target_count == 5 and second.resolution.damage_after_defense == first.resolution.damage_after_defense, "Erosion benefits the first hit")
	for hit in first.targets:
		var victim := sim._find_entity(hit.target)
		check(is_equal_approx(hit.resolution.defense,victim.get_stats().magic_defense*0.75),"Magic reduction applied on each current hit")
	check(sim.effects.state(sim.get_unit(&"enemy",2)).magic_down.amount == .25, "Erosion replaces 10/15 with 25 percent")
	var control := battle({2:unit(12,&"B",2)})
	var c := control.get_unit(&"ally",2)
	act(control,c)
	check(events(control,&"control_applied").size() == 1, "Warlock controls primary only")
	var primary := control.get_unit(&"enemy",2)
	var options := control.effects.options(c,primary)
	check(is_equal_approx(options.damage_bonus,.25), "Controlled-target bonus replaces base 10 percent")
	return true

func test_apothecary() -> bool:
	var sim := battle({2:unit(13,&"A",2),4:unit(1),5:unit(2)})
	var actor := sim.get_unit(&"ally",2)
	var one := sim.get_unit(&"ally",4)
	var two := sim.get_unit(&"ally",5)
	one.apply_damage(10000)
	two.apply_damage(8000)
	one.try_spend_morale(50)
	two.try_spend_morale(50)
	one.add_status(BattleUnit.StatusEffect.HEALING_BLOCKED,&"test")
	var result := act(sim,actor)
	check(not result.deals_damage and one.current_hp == 10000 and two.current_hp > 12000, "Pure healing respects ban heal")
	check(one.current_morale == 25 and two.current_morale == 25, "Both frozen recipients gain morale regardless of healing")
	check(sim.effects.state(one).power_buff.amount == .1 and not sim.effects.state(actor).has("power_buff"), "Buffs stay with same receivers after HP ranking changes")
	var cleanse := battle({2:unit(13,&"B",2),4:unit(1)})
	var patient := cleanse.get_unit(&"ally",4)
	patient.apply_damage(10000)
	patient.add_status(BattleUnit.StatusEffect.CONTROL,&"test")
	patient.add_status(BattleUnit.StatusEffect.HEALING_BLOCKED,&"test")
	act(cleanse,cleanse.get_unit(&"ally",2))
	check(patient.current_hp > 10000 and not patient.is_controlled and not patient.is_healing_blocked, "B2 cleanses before healing")
	check(cleanse.effects.state(patient).ward.size() == 1 and cleanse.effects.state(cleanse.get_unit(&"ally",2)).ward.size() == 1, "B2 wards both patients")
	return true

func test_warder() -> bool:
	var sim := battle({2:unit(14,&"A",2),5:unit(9)})
	var result := act(sim,sim.get_unit(&"ally",2))
	check(not result.deals_damage and events(sim,&"control_applied").size() == 1, "Warder pure control needs no hit roll")
	check(sim.get_unit(&"ally",5).spirit_souls == 2, "Pure-control skill feeds control souls")
	var support := battle({2:unit(14,&"B",2),5:unit(1)})
	var owner := support.get_unit(&"ally",2)
	owner.apply_damage(10000)
	act(support,owner)
	check(support.effects.state(owner).control_guard.size() == 1, "B grants control protection")
	var hp := owner.current_hp
	act(support,support.get_unit(&"enemy",2),false)
	check(owner.current_hp > hp and support.effects.state(owner).damage_buff.amount == .2, "Owned ward consumption heals self and arms damage buff")
	return true

func test_banner() -> bool:
	var sim := battle({5:unit(1),8:unit(4,&"A",2)})
	var front := sim.get_unit(&"ally",5)
	var banner := sim.get_unit(&"ally",8)
	check(front.current_morale == 75, "Banner A2 entry front gains 25")
	front.try_spend_morale(75)
	check(act(sim,banner).extra_count == 1 and front.current_morale == 35, "A2 buffs morale before extra")
	check(sim.effects.state(front).damage_buff.amount == .15, "Banner A uses 15 percent buff")
	check(act(sim,banner).extra_count == 0, "Banner once-round extra")
	var multi := battle({2:unit(4,&"B",2),4:unit(1),5:unit(2)})
	var m := multi.get_unit(&"ally",2)
	var result := act(multi,m)
	check(result.extra_count == 0 and multi.get_unit(&"ally",4).current_morale == 85 and multi.get_unit(&"ally",5).current_morale == 85, "B supports two others for 35, no extra")
	check(multi.effects.state(multi.get_unit(&"ally",5)).damage_buff.amount == .25, "B2 buff upgraded to 25 percent")
	return true

func test_guard() -> bool:
	var sim := battle({2:unit(0,&"A",2),5:unit(1)})
	var guard := sim.get_unit(&"ally",2)
	act(sim,guard)
	check(sim.effects.state(guard).ward.size() == 2 and sim.effects.state(guard).taunt.amount == 2, "Guard A2 grants two wards and taunt")
	var b := battle({2:unit(0,&"B",2)})
	var defender := b.get_unit(&"ally",2)
	var attacker := b.get_unit(&"enemy",2)
	b.effects.emit(&"block",defender,{"attacker":attacker,"groups":{}})
	check(attacker.is_controlled, "Guard B retaliatory stun")
	b.effects.consume_stun(attacker)
	b.effects.emit(&"block",defender,{"attacker":attacker,"groups":{}})
	check(not attacker.is_controlled, "Retaliation round quota consumed")
	return true

func test_swordsman_mage() -> bool:
	var sim := battle({2:unit(1,&"A",2)})
	var sword := sim.get_unit(&"ally",2)
	sim.get_unit(&"enemy",2).apply_damage(999900)
	check(act(sim,sword).extra_count == 1, "Sword ultimate kill grants extra")
	var ev := sim.step()
	check(ev.resolution.block_probability == 0, "Extra break bonus resolved")
	var broad := battle({2:unit(1,&"B",2)})
	var volley := act(broad,broad.get_unit(&"ally",2))
	check(volley.target_count == 3, "Sword B2 three targets")
	for hit in volley.targets:
		check(is_equal_approx(hit.resolution.defense,broad._find_entity(hit.target).get_stats().physical_defense*0.75),"Armor break before each hit")
	check(broad.effects.state(broad.get_unit(&"enemy",2)).armor_down.amount == .25, "Sword B2 applies 25 percent armor break")
	var frost := battle({2:unit(2,&"B",2)})
	check(act(frost,frost.get_unit(&"ally",2)).target_count == 2 and events(frost,&"control_applied").size() == 2, "Mage B2 two-target control")
	var mage := battle({2:unit(2,&"A",2)})
	check(act(mage,mage.get_unit(&"ally",2)).target_count == 5, "Mage A2 attacks all enemies")
	return true

func test_hero() -> bool:
	var sim := battle({2:unit(3,&"A",2),5:unit(1)})
	var hero := sim.get_unit(&"ally",2)
	check(sim.get_unit(&"ally",5).current_hp == 30000 and hero.current_morale == 70, "Hero A HP10000 and morale20 entry")
	check(act(sim,hero).target_count == 2 and sim.effects.state(sim.get_unit(&"ally",5)).damage_buff.amount == .25, "Hero A2 attack and strongest ally buff")
	var b := battle({2:unit(3,&"B",2),4:unit(1),5:unit(2)})
	var first := b.get_unit(&"ally",4)
	check(first.current_hp == 36000, "Hero B2 replaces HP10000 with HP16000")
	first.apply_damage(10000)
	act(b,b.get_unit(&"ally",2))
	check(first.current_hp == 29000 and b.effects.state(first).ward.size() == 1, "Hero B2 wards and heals 3000")
	act(b,b.get_unit(&"ally",2))
	check(first.current_hp == 29000 and b.effects.state(first).ward.size() == 1, "Hero B limited to first ultimate")
	return true

func test_ranger() -> bool:
	var sim := battle({2:unit(5,&"A",2)})
	var ranger := sim.get_unit(&"ally",2)
	check(act(sim,ranger).extra_count == 2, "Ranger A2 first ultimate grants two extras")
	var one := sim.step()
	var two := sim.step()
	check(one.source == &"extra" and two.source == &"extra" and one.resolution.result_multiplier >= 1.2 and two.resolution.result_multiplier >= 1.2, "Each granted opportunity owns its damage bonus")
	check(act(sim,ranger).extra_count == 1, "Subsequent ultimate retains one extra")
	var b := battle({2:unit(5,&"B",2)})
	var r := b.get_unit(&"ally",2)
	b.get_unit(&"enemy",8).gain_morale(50)
	act(b,r)
	var precise := b.step()
	check(precise.target == b.get_unit(&"enemy",8).entity_id and precise.resolution.base_power == r.get_stats().physical_attack, "Granted B2 basic uses highest morale and 100 percent physical")
	check(b.get_unit(&"enemy",8).is_controlled, "Granted primary hit stuns")
	return true

func test_musician() -> bool:
	var sim := battle({5:unit(1),8:unit(6,&"A",2)})
	var musician := sim.get_unit(&"ally",8)
	var front := sim.get_unit(&"ally",5)
	act(sim,musician)
	check(front.current_morale == 75, "Musician A2 grants 25 before extra")
	sim.step()
	check(musician.current_morale == 15, "Granted completion refunds owner15")
	var b := battle({5:unit(1),8:unit(6,&"B",2)})
	var m := b.get_unit(&"ally",8)
	var f := b.get_unit(&"ally",5)
	f.add_status(BattleUnit.StatusEffect.CONTROL,&"test")
	f.apply_damage(10000)
	act(b,m)
	check(not f.is_controlled and f.current_hp == 12000, "Musician B2 cleanses and first ward heals ten percent")
	check(b.effects.state(f).ward.size() == 1 and b.effects.state(f).control_guard.size() == 1, "Musician grants both protection types")
	act(b,m)
	check(f.current_hp == 12000 and b.effects.state(f).ward.size() == 2, "Healing limited once per round")
	return true

func test_expiry_and_consumption() -> bool:
	var sim := battle({2:unit(0)})
	var actor := sim.get_unit(&"ally",2)
	effect(sim,actor,actor,"ward",2)
	check(not effect(sim,actor,actor,"ward"), "Full ward refresh isn't a new charge")
	effect(sim,actor,actor,"damage_buff",.2)
	effect(sim,actor,actor,"healing_block")
	sim._begin_round()
	check(sim.effects.state(actor).ward.size() == 2 and actor.is_healing_blocked, "Effects survive next round start")
	sim._begin_round()
	check(sim.effects.state(actor).ward.is_empty() and not actor.is_healing_blocked and not sim.effects.state(actor).has("damage_buff"), "Effects expire after next round ends")
	var r := battle({2:unit(5)})
	var ranger := r.get_unit(&"ally",2)
	effect(r,ranger,ranger,"damage_buff",.2)
	act(r,ranger)
	check(r.effects.state(ranger).has("damage_buff"), "Pure utility never consumes next-attack buff")
	r.step()
	check(not r.effects.state(ranger).has("damage_buff"), "Damaging extra consumes buff")
	return true

func test_soul_boundary() -> bool:
	var sim := battle({2:unit(8)}, {2:unit(10),4:unit(1),5:unit(2)})
	var rain := sim.get_unit(&"ally",2)
	var serin := sim.get_unit(&"enemy",2)
	serin.gain_spirit_souls(8)
	act(sim,rain)
	var transforms := events(sim,&"spirit_transformed")
	check(transforms.size() == 1 and transforms[0].entity == serin.entity_id, "Immune souls settle once after entire attack")
	check(rain.spirit_souls == 3 and serin.is_spirit_form, "Immune targets still count for Rain")
	check(sim._extra_actions[0].extra_kind == &"spirit", "Spirit action keeps queue priority")
	var d := battle({2:unit(8),5:unit(1)})
	var dead := d.get_unit(&"ally",2)
	dead.apply_damage(dead.current_hp)
	dead.gain_spirit_souls(8)
	act(d,d.get_unit(&"ally",5),false)
	check(dead.is_alive() and dead.is_spirit_form, "Dead new medium collects first death and team target soul then revives")
	return true

func test_seeded_teams() -> bool:
	var teams := [[7,5,6,1,0],[8,2,11,4,0],[9,2,12,1,0],[10,14,13,2,3]]
	for indices: Array in teams:
		var results: Array = []
		for repeat in range(2):
			var party := {}
			for i in range(5): party[[2,4,5,6,8][i]] = unit(indices[i],&"A" if i%2 == 0 else &"B",0 if indices[i] == 7 else 2)
			var sim := battle(party)
			var steps := 0
			while sim.phase == &"running" and steps < 1500:
				sim.step()
				steps += 1
			check(sim.phase == &"finished" and sim.result != &"error", "Mixed archetype battle terminates including overtime")
			results.append(sim.events)
		check(results[0] == results[1], "Identical seed and builds replay exact events")
	return true

func test_immunity_edges() -> bool:
	var miss_def: CharacterDefinition = ROSTER.characters[11].duplicate(true)
	miss_def.base_stats = miss_def.base_stats.copy()
	miss_def.base_stats.hit_rate = 0
	var sim := battle({2:unit(10),4:unit(1),5:unit(2)}, {2:RunUnit.create(miss_def,&"missing")})
	var enemy := sim.get_unit(&"enemy",2)
	var result := act(sim,enemy)
	check(events(sim,&"immunity_consumed").is_empty() and sim.effects.shared[&"ally"].size() == 1, "All misses consume no shared protection")
	for hit in result.targets: check(hit.resolution.outcome == &"MISS" and hit.resolution.block == &"not_checked", "Miss short circuits later judgments")
	var personal := battle({2:unit(10),4:unit(0),5:unit(1),6:unit(2),8:unit(3)}, {2:unit(2,&"A",2)})
	personal.effects.shared[&"ally"].clear()
	for ally: BattleUnit in personal.units:
		if ally.team_id == &"ally": effect(personal,ally,ally,"ward")
	act(personal,personal.get_unit(&"enemy",2))
	check(personal.get_unit(&"ally",2).spirit_souls == 6 and events(personal,&"immunity_consumed").size() == 5, "Five personal consumers still capped at six souls per action")
	var taunt := battle({2:unit(10,&"A",2)}, {2:unit(1)})
	var serin := taunt.get_unit(&"ally",2)
	taunt.effects.shared[&"ally"].clear()
	var attacker := taunt.get_unit(&"enemy",2)
	act(taunt,attacker,false)
	var last := act(taunt,attacker,false)
	check(not taunt.effects.state(serin).has("taunt") and is_equal_approx(last.resolution.result_multiplier,.75), "Final taunt attempt still receives A2 reduction")
	var quota := battle({2:unit(11,&"A",2),5:unit(1)})
	var spear := quota.get_unit(&"ally",2)
	spear.apply_damage(spear.current_hp-1)
	quota.overtime_active = true
	var expired := act(quota,spear)
	check(not expired.extra_granted, "Overtime death cancels self-extra before grant")
	check(not quota.effects.limits.has("ally:2:extra:round:1"), "Unsuccessful deferred grant does not spend limit")
	var alternate := battle({2:unit(10),4:unit(1),5:unit(2)}, {2:unit(2,&"A",2)})
	alternate.rules.shared_ward_scope = "target"
	var medium := alternate.get_unit(&"ally",2)
	effect(alternate,medium,medium,"shared_ward",2)
	act(alternate,alternate.get_unit(&"enemy",2))
	check(alternate.effects.shared[&"ally"].is_empty() and medium.spirit_souls == 6, "Optional target consumption policy is configurable and independent of default")
	return true

func test_ui_and_run_state() -> void:
	var ui := SCENE.instantiate()
	root.add_child(ui)
	await process_frame
	ui._on_roster_pressed(8)
	check(ui.promote_selected(&"B") and ui.promote_selected(&"B"), "UI can promote new medium twice")
	check(not ui.promote_selected(&"A"), "UI prevents route switch")
	check(ui.get_node("%SelectionDetail").text.contains("雷潮统领"), "UI displays promoted identity")
	for index in range(ROSTER.characters.size()):
		ui._on_roster_pressed(index)
		await process_frame
		await process_frame
		for path: NodePath in [^"%PhaseLabel", ^"%StartButton", ^"%PromoteA", ^"%PromoteB"]:
			check(ui.get_viewport_rect().grow(1).encloses(ui.get_node(path).get_global_rect()), "Every roster selection keeps controls within viewport")
	ui._on_roster_pressed(8)
	check(ui.place_character(8,2), "New medium can be fielded")
	ui.start_battle()
	ui.get_node("ActionTimer").stop()
	check(not ui.promote_selected(&"B") and ui.simulation.get_unit(&"ally",2).display_name == "雷潮统领", "Combat locks promotion and retains snapshot")
	ui.free()
	var flow := RunFlowState.new()
	flow.player_promotions = {8:{"route":"B","tier":2}}
	check(flow.promotions_valid(flow.player_promotions) and not flow.promotions_valid({}), "Run progression prevents demotion")
	var result := flow.make_result(&"victory")
	var copy := result.copy()
	copy.player_promotions[8].tier = 1
	check(result.player_promotions[8].tier == 2 and not result.same_value(copy), "Room result owns and compares promotion data")
	flow._reset()
	check(flow.player_promotions.is_empty(), "New run resets promotions")
