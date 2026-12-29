extends "res://tests/run_promotion_tests.gd"
## New authored characters; forced turns isolate mechanics, not natural progression.
const SECOND_RESPONSE := preload("res://scripts/run/second_act_content.gd")
const THIRD_RESPONSE := preload("res://scripts/run/third_act_content.gd")
const OUT_RESPONSE := "res://.godot/response-characters-20261221/"
var comparisons: Array[Dictionary] = []

func run() -> void:
	create_timer(90).timeout.connect(func(): quit(1))
	for test: StringName in [&"test_response_catalog", &"test_response_shop", &"test_silencer_targeting",
			&"test_silencer_counters", &"test_escort_support", &"test_escort_positions"]:
		check(call(test) == true, String(test) + " completes")
	compare_response_teams()
	await response_ui()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_RESPONSE))
	var file := FileAccess.open(OUT_RESPONSE + "results.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"checks": checks, "failures": failures,
		"scope": "Mechanisms use forced turns and durable targets. Chapter comparisons use explicit equal-grade, unequipped authored parties, same enemy and seed; not naturally purchased assets or balance acceptance.",
		"comparisons": comparisons}, "\t"))
	print("RESPONSE_CHARACTER_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func test_response_catalog() -> bool:
	check(ROSTER.validation_errors().is_empty(), "Expanded roster validates")
	check(ROSTER.characters.size() == 17, "17 authored characters")
	for index: int in [15,16]:
		var base := unit(index)
		for route: StringName in [&"A", &"B"]:
			var earlier := base.describe_build()
			for tier: int in [1,2]:
				var value := unit(index,route,tier)
				check(value.get_stats().max_hp > base.get_stats().max_hp, "Promotion grows health")
				check(value.describe_build() != earlier, "Every stage has distinct actual skills")
				check(not value.promote(&"B" if route == &"A" else &"A"), "Routes remain mutually exclusive")
				earlier = value.describe_build()
				var sim := battle({5:value, 2:unit(1)})
				var event := act(sim,sim.get_unit(&"ally",5))
				check(event.type in [&"attack",&"skill"], "Every new stage performs its ultimate")
		check(base.promotion_tier == 0 and base.describe_build() == unit(index).describe_build(), "Promoted instances never mutate base")
	return true

func stock_offer(shop: RecruitmentShop, index: int, grade: int, route: StringName = &"A") -> void:
	var candidates := shop.stock.filter(func(card: Dictionary): return int(card.index) == index and int(card.grade) == grade)
	check(not candidates.is_empty(), "Physical card exists")
	if candidates.is_empty(): return
	shop.offers = [candidates[0].duplicate(true), {}, {}, {}, {}]
	shop.offers[0].route = String(route)
	shop.revision += 1

func test_response_shop() -> bool:
	for index: int in [15,16]:
		for route: StringName in [&"A",&"B"]:
			var shop := RecruitmentShop.new()
			shop.initialize(ROSTER,RunRandom.create_rng("response", &"shop", &"characters"),null,0)
			shop.open_shop(true)
			check(shop.stock.size() == 102, "Six physical cards per character")
			stock_offer(shop,index,1)
			check(shop.quote(0).is_empty(), "New B card unavailable in first act")
			stock_offer(shop,index,0)
			check(shop.buy(0,shop.revision), "Buy new base for 15")
			stock_offer(shop,index,0)
			check(shop.buy(0,shop.revision,route) and shop.gold == 20, "Two natural-budget C purchases promote on selected route")
			check(shop.owned[index].route == String(route) and shop.owned[index].tier == 1, "Purchased record keeps chosen route")
			shop.unlock_offer_grade(1)
			stock_offer(shop,index,1)
			check(not shop.quote(0).is_empty(), "Second act permits new B")
			shop.unlock_offer_grade(2)
			stock_offer(shop,index,2)
			check(not shop.quote(0).is_empty(), "Third act permits new A")
			var recruit := RecruitmentShop.make_recruit(ROSTER.characters[index],shop.owned[index],&"purchased")
			check(recruit != null and recruit.promotion_route == route, "Purchased character becomes effective battle recruit")
		var event_shop := RecruitmentShop.new()
		event_shop.initialize(ROSTER,RunRandom.create_rng("response-event",&"event",&"recruit"),null,0)
		var candidate := event_shop.event_recruit_candidates().filter(func(card: Dictionary): return int(card.index) == index)
		check(candidate.size() == 2 and event_shop.recruit_from_event(candidate[0].id,15), "New character available through existing recruitment events")
		check(event_shop.owned[index].tier == 0 and event_shop.gold == 35, "Event gives base only and deducts once")
	return true

func test_silencer_targeting() -> bool:
	var sim := battle({2:unit(15)})
	var actor := sim.get_unit(&"ally",2)
	var high := sim.get_unit(&"enemy",8)
	high.gain_morale(50)
	var event := act(sim,actor)
	check(event.target == high.entity_id and high.blocks(&"ultimate"), "Base targets highest morale enemy and really seals ultimate")
	check(not high.is_controlled, "Seal is not a skipped-turn stun")
	var response := act(sim,high)
	check(not response.ultimate and response.type == &"attack" and high.current_morale == 100, "Sealed full-morale enemy still attacks and retains morale")
	sim.round_number = 2
	sim.effects.begin_round()
	check(high.blocks(&"ultimate"), "Seal remains through next round")
	sim.round_number = 3
	sim.effects.begin_round()
	check(not high.blocks(&"ultimate"), "Seal expires after next round")
	sim = battle({2:unit(15,&"A",2)})
	actor = sim.get_unit(&"ally",2)
	event = act(sim,actor)
	check(event.targets.size() == 2, "Coverage route attacks two enemies")
	var sealed := 0
	for target: BattleUnit in sim.units:
		if target.team_id == &"enemy" and target.blocks(&"ultimate"): sealed += 1
	check(sealed == 2, "Coverage route seals exactly its two landed targets")
	sim = battle({2:unit(15,&"A",2)})
	var taunter := sim.get_unit(&"enemy",6)
	effect(sim,taunter,taunter,"taunt",1)
	event = act(sim,sim.get_unit(&"ally",2))
	check(event.targets.size() == 1 and event.target == taunter.entity_id and taunter.blocks(&"ultimate"), "Enemy taunt collapses high-morale AoE to taunter")
	return true

func test_silencer_counters() -> bool:
	var sim := battle({2:unit(15,&"B",2)})
	var target := sim.get_unit(&"enemy",2)
	effect(sim,target,target,"control_guard",1)
	var event := act(sim,sim.get_unit(&"ally",2))
	check(not target.blocks(&"ultimate") and sim.effects.state(target).control_guard.is_empty(), "Control guard prevents seal and spends one charge")
	check(target.current_morale == 50 + sim.rules.hit_received_morale - 25, "Drain route still removes 25 after received-hit morale")
	check(events(sim,&"control_blocked").size() == 1, "Blocked seal reported once")
	sim = battle({2:unit(15,&"B",2)})
	target = sim.get_unit(&"enemy",2)
	effect(sim,target,target,"ward",1)
	event = act(sim,sim.get_unit(&"ally",2))
	check(event.resolution.outcome == &"IMMUNE" and not target.blocks(&"ultimate") and target.current_morale == 50, "Attack immunity prevents damage, seal and drain")
	sim = battle({2:unit(15,&"B",2)})
	target = sim.get_unit(&"enemy",2)
	sim.get_unit(&"ally",2).add_temporary_modifier(StatModifier.create(&"miss",&"fixture",&"hit_rate",-1))
	event = act(sim,sim.get_unit(&"ally",2))
	check(event.resolution.outcome == &"MISS" and not target.blocks(&"ultimate") and target.current_morale == 50, "Miss prevents both on-hit effects")
	return true

func test_escort_support() -> bool:
	var sim := battle({2:unit(1),5:unit(16),8:unit(2)})
	var front := sim.get_unit(&"ally",2)
	var other := sim.get_unit(&"ally",8)
	var enemy := sim.get_unit(&"enemy",2)
	front.lose_hp_directly(10000)
	for kind: String in ["stun","ultimate_seal","spirit_seal","healing_block"]:
		effect(sim,enemy,front,kind)
	effect(sim,enemy,other,"stun")
	var event := act(sim,sim.get_unit(&"ally",5))
	check(event.type == &"skill" and not event.deals_damage, "Escort ultimate is pure support")
	check(not front.is_controlled and not front.blocks(&"ultimate") and not front.blocks(&"spirit"), "Base cleanse removes all existing control categories")
	check(front.is_healing_blocked and front.current_hp == 10000, "Base cannot cleanse healing block or heal")
	check(other.is_controlled and not sim.effects.state(other).has("control_guard"), "Other teammate never receives front-only effects")
	check(sim.effects.state(front).control_guard.size() == 1, "Front receives one control guard")
	check(sim.effects.state(front).control_guard[0].expires == sim.round_number+1, "Guard lasts through next round")
	sim.effects.control_round.erase(front.entity_id)
	effect(sim,enemy,front,"stun")
	check(not front.is_controlled and sim.effects.state(front).control_guard.is_empty(), "New guard actually prevents subsequent control")
	sim = battle({2:unit(1),5:unit(16,&"B",2)})
	front = sim.get_unit(&"ally",2)
	front.lose_hp_directly(10000)
	front.add_status(BattleUnit.StatusEffect.HEALING_BLOCKED,&"fixture")
	event = act(sim,sim.get_unit(&"ally",5))
	var expected := ceili(front.get_stats().max_hp * .12)
	check(not front.is_healing_blocked and front.current_hp == 10000+expected, "Sustain route cleanses before actual 12 percent healing")
	act(sim,sim.get_unit(&"ally",5))
	check(front.current_hp == 10000+expected and sim.effects.state(front).control_guard.size() == 2, "Same-round repeats cannot repeat heal, guard capped at two")
	sim.round_number += 1
	sim.effects.begin_round()
	act(sim,sim.get_unit(&"ally",5))
	check(front.current_hp == 10000+expected*2, "Healing refreshes next round")
	sim = battle({2:unit(1),5:unit(16,&"A",2)})
	front = sim.get_unit(&"ally",2)
	front.add_temporary_modifier(StatModifier.create(&"no_crit",&"fixture",&"critical_rate",-1))
	var before := act(sim,front,false)
	act(sim,sim.get_unit(&"ally",5))
	check(is_equal_approx(sim.effects.state(front).damage_buff.amount,.3), "Advance route gives 30 percent next attack bonus")
	var after := act(sim,front,false)
	check(after.hp_lost > before.hp_lost and not sim.effects.state(front).has("damage_buff"), "Bonus changes actual damage and is consumed by one attack")
	return true

func test_escort_positions() -> bool:
	for layout: Dictionary in [{2:unit(16,&"B",2),5:unit(1)}, {5:unit(16,&"B",2),8:unit(1)}]:
		var sim := battle(layout)
		var actor: BattleUnit
		var friend: BattleUnit
		for fighter: BattleUnit in sim.units:
			if fighter.team_id != &"ally": continue
			if fighter.definition_id == &"escort": actor = fighter
			else: friend = fighter
		friend.lose_hp_directly(10000)
		friend.add_status(BattleUnit.StatusEffect.CONTROL,&"fixture")
		var event := act(sim,actor)
		check(event.type == &"skill" and event.target == &"" and actor.current_morale == 0, "Empty front spends ultimate without fallback")
		check(friend.is_controlled and friend.current_hp == 10000 and not sim.effects.state(friend).has("control_guard"), "No front means no accidental support on another slot")
	var sim := battle({2:unit(1),5:unit(16,&"B",2)})
	var front := sim.get_unit(&"ally",2)
	front.lose_hp_directly(front.current_hp)
	act(sim,sim.get_unit(&"ally",5))
	check(not front.is_alive(), "Dead front never revived")
	sim = battle({2:unit(1),5:unit(16)})
	var escort := sim.get_unit(&"ally",5)
	var protection := sim.effects.state(sim.get_unit(&"ally",2))
	check(protection.get("control_guard",[]).size() == 1, "Entry grants one guard before escort acts")
	escort.add_status(BattleUnit.StatusEffect.CONTROL,&"fixture")
	var skipped := act(sim,escort)
	check(skipped.type == &"action_skipped" and protection.get("control_guard",[]).size() == 1, "Controlled escort cannot add a guard by casting support")
	return true

func response_report(sim: BattleSimulation) -> Dictionary:
	var report := {"result": sim.result, "rounds": sim.round_number, "actions": sim.action_number,
		"damage_taken": 0, "deaths": 0, "ally_seals": 0, "enemy_ultimates": 0, "support_effects": 0}
	for event: Dictionary in sim.events:
		if event.type == &"keyword_effect" and event.applied:
			var owner := sim._find_entity(event.owner)
			if owner != null and owner.team_id == &"ally":
				if event.keyword == &"ultimate_seal": report.ally_seals += 1
				if owner.definition_id == &"escort": report.support_effects += 1
		if event.type in [&"attack",&"skill"] and event.team == &"enemy":
			if event.ultimate: report.enemy_ultimates += 1
			for hit: Dictionary in event.targets: report.damage_taken += int(hit.hp_lost)
	for fighter: BattleUnit in sim.units:
		if fighter.team_id == &"ally" and not fighter.is_alive(): report.deaths += 1
	return report

func compare_response_teams() -> void:
	# Same companion composition, grade, no gear/relics, fixed seed; only new recruit route or placement changes.
	var cases := [
		{"act":SECOND_RESPONSE.create_act(),"enemy":&"second_interdict_commander","kind":&"boss","row":16,"index":15,"position":6,"other":13,"routes":[&"A",&"B"]},
		{"act":THIRD_RESPONSE.create_act(),"enemy":&"third_famine_ritual","kind":&"elite","row":12,"index":16,"position":5,"other":2,"routes":[&"A",&"B"]}]
	for item: Dictionary in cases:
		var act_def: ActDefinition = item.act
		var pool: Array[EncounterDefinition] = act_def.boss_encounters if item.kind == &"boss" else act_def.elite_encounters
		var source: EncounterDefinition = pool.filter(func(e: EncounterDefinition): return e.id == item.enemy)[0]
		var encounter := act_def.scaled_encounter(source,item.row,item.kind)
		for route: StringName in item.routes:
			var party := {2:unit(0,&"B",2),4:unit(1,&"A",2),8:unit(6,&"B",2)}
			party[int(item.position)] = unit(item.index,route,2)
			party[5 if item.position == 6 else 6] = unit(item.other,&"A",2)
			var sim := BattleSimulation.new()
			sim.formation = act_def.formation
			sim.rules = act_def.battle_rules.duplicate(true)
			check(sim.start(party,encounter.create_party(),2121), "Representative chapter battle starts")
			sim.run_to_end()
			check(sim.phase == &"finished", "Representative chapter battle ends")
			var report := response_report(sim)
			report.merge({"encounter":item.enemy,"route":route,"recruit":ROSTER.characters[item.index].definition_id,"layout":party.keys(),"grade":"A","equipment":[],"relics":[],"special_buffs":[]})
			comparisons.append(report)
			check(report.ally_seals > 0 if item.index == 15 else report.support_effects > 0, "New recruit produces actual chapter effects")

func response_ui() -> void:
	var ui = SCENE.instantiate()
	root.add_child(ui)
	root.size = Vector2i(1280,720)
	await process_frame
	await process_frame
	await create_timer(.18).timeout
	for index: int in [15,16]:
		ui.selected_character = index
		ui._on_roster_pressed(index)
		await process_frame
		check(ui.formation_ui.inspect_popup.visible, "New recruit inspector opens: %d" % index)
		var body: RichTextLabel = ui.formation_ui.inspect_body
		var base_text := body.get_parsed_text()
		if index == 15:
			check("气势最高的 1 名敌方" in base_text and "85%" in base_text and "封技" in base_text, "Base silencer targets one high-morale enemy")
		else:
			check("入场，正前方队友获得 1 层控制保护" in base_text and "净化" in base_text and "禁疗" not in base_text, "Base escort shows entry protection and limited cleanse")
		check(ui.selected_recruit().promotion_tier == 0, "Inspector opens current base stage")
		if "--visual" in OS.get_cmdline_user_args():
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(OUT_RESPONSE + ["silencer","escort"][index-15] + ".png")
		ui.formation_ui.inspect_body.scroll_to_line(ui.formation_ui.inspect_body.get_line_count()-1)
		await process_frame
		if "--visual" in OS.get_cmdline_user_args():
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(OUT_RESPONSE + ["silencer","escort"][index-15] + "-effects.png")
		var route: StringName = &"A" if index == 15 else &"B"
		var button: Button = ui.get_node("%PromoteA" if route == &"A" else "%PromoteB")
		button.pressed.emit()
		button.pressed.emit()
		await process_frame
		check(ui.selected_recruit().promotion_tier == 2, "Existing promotion button advances new recruit twice")
		var promoted_text := body.get_parsed_text()
		if index == 15:
			check("气势最高的 2 名敌方" in promoted_text and "80%" in promoted_text and "85%" not in promoted_text, "Promoted silencer shows updated target count and power")
		else:
			check("正前方队友" in promoted_text and "禁疗" in promoted_text and "12% 目标生命上限" in promoted_text, "Promoted escort adds healing-block cleanse and healing")
		ui.formation_ui.inspect_body.scroll_to_line(ui.formation_ui.inspect_body.get_line_count()-1)
		await process_frame
		if "--visual" in OS.get_cmdline_user_args():
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(OUT_RESPONSE + ["silencer","escort"][index-15] + "-promoted.png")
		ui.formation_ui.inspect_popup.hide()
		await create_timer(.18).timeout
	ui.queue_free()
	await process_frame
