extends "res://tests/run_command_journey.gd"
## Real shop, earned loot and native drag gestures. Supply-16 has a third-room
## fight where one consumed ward can feed the badge and the rear attacker.
const AMY := 7
const WARDER := 14
const BANNER := 4
const SEED_KEY := "supply-16"

func run() -> void:
	create_timer(90.0).timeout.connect(func(): push_error("Guard journey timeout"); quit(1))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(REPORT))
	root.size = Vector2i(1280,720)
	root.content_scale_size = root.size
	game = SCENE.instantiate()
	root.add_child(game)
	if game.flow.root_seed != SEED_KEY: game.start_new_run(SEED_KEY)
	check(game.flow.root_seed == SEED_KEY,"Start the natural guard route")
	store = game.shop_view
	await press("Choose_war_banner")
	await shot("guard-01-opening")
	for slot in [0,3,1]: await press("Buy%d" % slot)
	check(game.flow.player_layout == {2:AMY,4:WARDER,5:BANNER},"Buy Amy, warder and standard bearer in order")
	for node in [&"r01_c5",&"r02_c4"]:
		await click(store._leave)
		await _enter(node)
		await _complete()
	var flow: RunFlowState = game.flow
	var bag := flow.shop.equipment
	var items := bag.loose_parts()
	check(flow.shop.gold == 60 and flow.workshop.supplies == 2 and flow.workshop.stamps == 1,"Retain earned supplies")
	check(items.map(func(uid): return bag.instances[uid].definition) == ["C03","C14"],"Natural belt and shield")
	await shot("guard-02-supplies")
	await press("Open_claim")
	for i in 2:
		await press("Pick_C14")
		await press("WorkshopConfirm")
	await press("WorkshopBack")
	items = bag.loose_parts()
	check(items.map(func(uid): return bag.instances[uid].definition) == ["C03","C14","C14","C14"],"Two more shields from choices")
	if items.size() != 4:
		quit(1)
		return
	for i in 4:
		var target := _portrait(store,WARDER if i < 2 else AMY)
		var product := ["","守护者徽章","","不落壁垒"]
		await _drag_item(store.gear,_find(store.gear,items[i]),target,"guard-03-drag-"+str(i),product[i])
	check(bag.instances[bag.at(WARDER,0)].definition == "R06" and bag.instances[bag.at(AMY,0)].definition == "E03","Wear both auto-fused items")
	await press("Open_forge")
	await press("Owner%d" % WARDER)
	await press("Skill_basic")
	await press("Pick_守望")
	var hint := game.find_child("ImprintHint",true,false) as Label
	check(hint != null and hint.is_visible_in_tree() and "守护者徽章" in hint.text and "破甲" in hint.text,"Forge explains the interaction before spending the mark")
	await shot("guard-04-forge")
	await press("WorkshopConfirm")
	await press("WorkshopBack")
	check(flow.shop.owned[WARDER].get("imprints",{}) == {"basic":"守望"},"Warder owns the basic mark")
	check(flow.workshop.stamps == 0 and flow.workshop.supplies == 0 and bag.loose_parts().is_empty(),"Exactly two choices and one mark spent")
	await click(store._leave)
	await _enter(&"r03_c5")
	check(flow.phase == &"preparing_battle" and flow.current_encounter().id == &"weak_line","Enter front patrol")
	var field = game.battle_view
	var panel = field.formation_ui
	if not panel.showing_forecast: await click(panel.forecast_button)
	var initial := bag.snapshot()
	var preview: Dictionary = field.first_round().duplicate(true)
	check(panel.effects.is_visible_in_tree() and panel.effects.text == preview.text,"Visible first-round forecast")
	for note in ["守望","守护者徽章","破甲 20%","不落壁垒","穿透","战旗手"]:
		check(note in panel.effects.text,"Guard forecast includes " + note)
	check("守护者徽章 · 我2 艾米 回气 20" in panel.effects.get_parsed_text(),"The extra 20 morale is credited to the badge")
	await _place_banner(5,6)
	check("守护者徽章" in panel.effects.text and "不落壁垒" not in panel.effects.text,"Badge survives, off-axis ally loses pierce")
	var alternate: Array = field.first_round().actions
	check(alternate.any(func(e): return e.actor == &"enemy:6" and e.target == &"ally:6" and e.hp_lost > 0),"The hero hits the displaced standard bearer")
	check(alternate.any(func(e): return e.actor == &"enemy:8" and e.target == &"ally:2" and e.resolution.outcome == &"IMMUNE"),"Instead, Amy now blocks the enemy mage")
	await _show_links("guard-05-off-axis")
	await _place_banner(6,5)
	check(panel.effects.text == preview.text and field.simulation.action_number == 0,"Move back to restore the handoff without starting combat")
	check(bag.snapshot() == initial,"Repositioning keeps gear")
	await _show_links("guard-06-plan")
	await _watch_guard(field,preview.actions)
	print("SUPPLY_16: ",flow.player_layout," gold=",flow.shop.gold," rounds=",field.simulation.round_number," actions=",field.simulation.action_number)
	game.queue_free()
	await settle()
	print("LINK_JOURNEY: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)

func _place_banner(from: int, to: int) -> void:
	var field = game.battle_view
	var panel = field.formation_ui
	await click(panel.edit_button)
	var cells: Dictionary = field._cells[&"ally"]
	await gesture(center(cells[from]),center(cells[to]))
	check(field.placements.get(to,-1) == BANNER and not field.placements.has(from),"Move the rear attacker to " + str(to))
	await click(panel.done_button)
	if not panel.showing_forecast: await click(panel.forecast_button)
	await settle()

func _show_links(label: String) -> void:
	var text: RichTextLabel = game.battle_view.formation_ui.effects
	await pointer(Vector2(630,620),false,false)
	var lines := text.get_parsed_text().split("\n")
	for i in lines.size():
		if "守护者徽章" in lines[i]:
			text.scroll_to_paragraph(maxi(i-4,0))
			break
	await settle()
	await shot(label)

func _watch_guard(field, projected: Array) -> void:
	await click(field._start_button)
	var stage = field.stage
	var watched := 4
	for frame in 10000:
		await process_frame
		var sim: BattleSimulation = field.simulation
		if sim.action_number > 7: break
		if sim.action_number != watched+1 or stage.time < stage.impact+0.26: continue
		watched += 1
		stage.paused = true
		if watched == 5:
			var grant: String = stage.history[-1]
			check("守望" in grant and grant.count("攻击免疫") == 1 and "1.0" not in grant,"Show the new ward once, in whole layers")
		if watched == 6:
			check("守护者徽章" in stage.summary and "不落壁垒" in stage.summary,"The brief names both effects during retaliation")
			var breach: Dictionary = sim.effects.state(sim.get_unit(&"enemy",6)).get("armor_down",{})
			check(breach.get("amount",0) == 0.2 and breach.get("sources",{}).has(&"ally:4"),"The warder breaches the attacking hero")
			check(sim.effects.links.pierce.has(&"ally:5"),"Amy hands off to the adjacent rear slot")
		if watched == 7:
			check(not sim.effects.links.pierce.has(&"ally:5"),"The next attack spends pierce")
		await shot("guard-07-action-"+str(watched))
		if watched == 7:
			await click(stage.log_button)
			var journal: String = stage.journal.get_parsed_text()
			check(stage.journal.visible and "守护者徽章" in journal and "不落壁垒" in journal,"Both events reach the battle journal")
			await shot("guard-08-history")
			await click(stage.log_button)
		stage.paused = false
		if watched == 7: break
	check(watched == 7,"Watch ward, retaliation and follow-up at impact")
	await click(stage.skip_button)
	for i in 400:
		if field.mode == &"result": break
		await process_frame
	var battle: BattleSimulation = field.simulation
	check(field.mode == &"result" and battle.result == &"ally","Real third-room victory")
	var first := battle.events.filter(func(e): return e.round == 1)
	var links := first.filter(func(e): return e.type == &"team_link")
	check(links.map(func(e): return [e.action,e.link,e.source,e.target]) == [
		[6,&"cover",&"ally:4",&"enemy:6"], [6,&"cover_pierce",&"ally:2",&"ally:5"],
		[7,&"pierce",&"ally:5",&"enemy:2"]],"One protected teammate enables both items")
	check(first.any(func(e): return e.type == &"immunity_consumed" and e.action == 6 and not e.shared and e.owner == &"ally:4" and e.protected == [&"ally:2"]),"Spend the warder's personal shield")
	check(first.any(func(e): return e.type == &"imprint_triggered" and e.action == 6 and e.mark == "守望" and e.target == &"ally:2" and e.morale == 25),"Mark refunds Amy 25 morale")
	var actual := first.filter(func(e): return e.type in [&"attack",&"skill",&"action_skipped"])
	check(actual.size() == projected.size() and actual.size() >= 7,"All projected actions ran")
	for i in mini(actual.size(),projected.size()):
		for key in ["actor","source","ultimate","targets","actor_morale_before","target_morale_after"]:
			check(actual[i].get(key) == projected[i].get(key),"Action %d matches forecast %s" % [i+1,key])
	if actual.size() >= 7:
		check(actual[1].actor == &"ally:2" and actual[1].morale_spent == 100 and actual[2].actor == &"ally:2" and actual[2].source == &"extra","Amy spends full morale and acts twice before receiving the ward")
		check(actual[5].resolution.outcome == &"IMMUNE" and actual[5].hp_lost == 0,"Zero damage received by Amy")
		check(actual[5].target_morale_before == 25 and actual[5].target_morale_after == 70,"Mark plus badge restore 25 + 20 morale")
		check(actual[6].resolution.get("immunity_pierce",false) and actual[6].hp_lost > 0,"The rear attack actually carries pierce")
	print("GUARD_LINKS: ",links)
