extends SceneTree
## One joined campaign: the actual controllers choose and pay rewards, injected
## results isolate boundary behavior. The combat suite uses real BattleSimulation.
const UI := preload("res://scenes/run/adventure.tscn")
const FIRST := preload("res://data/run/first_act.tres")
const SECOND := preload("res://scripts/run/second_act_content.gd")
const THIRD := preload("res://scripts/run/third_act_content.gd")
const RULE := preload("res://scripts/run/challenge.gd")
const PROFILE := preload("res://scripts/run/adventure_progress.gd")
const PATH := "res://.godot/integration/"
var failures := 0
var checks := 0
var visual := false
var config := ""

func _initialize() -> void:
	visual = "--visual" in OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PATH))
	config = PATH + "profile_%s.cfg" % Time.get_ticks_usec()
	create_timer(160).timeout.connect(func(): quit(2))
	run.call_deferred()

func check(ok: bool, note: String) -> void:
	checks += 1
	if ok: return
	failures += 1
	push_error(note)

func frames() -> void:
	await process_frame
	await process_frame

func shot(tag: String) -> void:
	await frames()
	if not visual: return
	await create_timer(0.52).timeout
	RenderingServer.force_draw()
	check(root.get_texture().get_image().save_png(PATH + tag + ".png") == OK,"save "+tag)

func acts() -> Array[ActDefinition]:
	return [FIRST, SECOND.create_act(), THIRD.create_act()]

func node_of(flow: RunFlowState, kind: StringName, after := 0) -> RunMapNode:
	for node: RunMapNode in ActMapGenerator.sorted_nodes(flow.map):
		if node.row > after and node.map_type == kind: return node
	return null

func settle(flow: RunFlowState, outcome: StringName) -> void:
	check(flow.begin_battle(), "begin " + str(flow.phase))
	var r := flow.make_result(outcome)
	check(flow.await_result(r) and flow.complete_room(r), "frozen outcome " + String(outcome))
	check(not flow.complete_room(r), "duplicate outcome rejected")

func choose(flow: RunFlowState, n: int) -> void:
	check(flow.opening_relic_choices.size() == n, "opening choice count %d" % n)
	check(flow.choose_opening_relic(flow.opening_relic_choices[0], flow.run_id,flow.visit_id), "one new relic")

func starter(flow: RunFlowState) -> void:
	for slot in flow.shop.offers.size():
		if flow.shop.quote(slot).get("kind") == "招募": check(flow.buy_character(slot,flow.shop.revision,flow.run_id), "real C transaction")
		if flow.shop.owned.size() == 2: break
	check(flow.shop.owned.size() == 2, "two opening hires")

func leave(flow: RunFlowState) -> void:
	check(flow.close_shop(flow.shop.revision,flow.run_id),"leave current shop")

func transaction_tests() -> void:
	var f := RunFlowState.new()
	check(f.start_campaign(acts(),"sale-audit",35), "sale fixture")
	choose(f,3)
	starter(f)
	var target: int = f.shop.owned.keys()[0]
	var bag := f.shop.equipment
	var uid := bag.acquire("C07")
	check(f.move_equipment(uid,target,0,bag.revision,f.run_id), "dress hire")
	var before := f.shop.gold
	var shop_version := f.shop.revision
	var revision := bag.revision
	check(not f.sell_character(target,shop_version,revision-1,f.run_id,f.visit_id), "reject stale gear")
	check(f.sell_character(target,shop_version,revision,f.run_id,f.visit_id), "sell hero")
	check(f.shop.gold == before+10 and bag.instances[uid].owner==-1 and not target in f.player_layout.values() and not f.player_promotions.has(target), "refund and unequip")
	check(not f.sell_character(target,shop_version,revision,f.run_id,f.visit_id),"no double refund")
	check(not f.sell_character(f.shop.owned.keys()[0],f.shop.revision,bag.revision,f.run_id,f.visit_id),"last hero retained")
	var hero: int = f.shop.owned.keys()[0]
	for card in f.shop.stock:
		if card.index==hero and card.grade==0:
			f.shop.offers.assign([card.duplicate(true),{},{},{},{}])
			break
	check(f.buy_character(0,f.shop.revision,f.run_id,&"A"),"promotion")
	check(f.shop.sale_quote(hero).refund==21,"refund includes both payments, rounded only once")
	leave(f)
	var mystery := node_of(f,&"unknown")
	f.unknown_odds = {&"monster":0.0,&"treasure":1.0,&"shop":0.0}
	check(mystery != null and f._open_node(mystery) and f.current_room_type()==&"treasure","Reveal treasure after entering a question mark")
	var options := f.event_choices()
	check(options.size()==6 and options.filter(func(o):return o.has("equipment_ids")).size()==3,"Mystery treasure has both trays")
	if not options.is_empty():
		var gold := f.shop.gold
		check(f.choose_event(options[-1].id,f.run_id,f.visit_id) and f.complete_room(f.make_result(&"completed")), "Claim one mystery reward")
		check(f.shop.gold==gold+f.treasure_gold() and not f.first_after_cache, "Single payout, no early checkpoint modifier")
	# This last check exercises the shop's free-ticket ledger in isolation.
	var extra: Dictionary = f.shop.event_recruit_candidates()[0]
	check(f.shop.recruit_from_event(extra.id,0), "free hire from event")
	check(f.reopen_shop(f.run_id,f.visit_id) and f.shop.sale_quote(extra.index).refund==0, "no refund from a free hire")

func maps() -> void:
	var actual := [0,0,0]
	var chapters := acts()
	for i in 3:
		for seed_index in 10:
			var key := "paired-elite-%d" % seed_index
			var low := ActMapGenerator.generate(chapters[i],key,i==0,39)
			var high := ActMapGenerator.generate(chapters[i],key,i==0,40)
			check(low.is_valid() and high.is_valid() and low.nodes.size()==high.nodes.size(),"paired maps valid")
			check(high.targets.elite == 5 and high.actual_counts.elite >= low.actual_counts.elite,"increased pressure")
			for n: RunMapNode in high.nodes.values():
				var prior := low.get_node(n.id)
				check(n.children==prior.children and n.parents==prior.parents, "same route")
				if n.map_type == prior.map_type: continue
				check(n.map_type==&"elite" and prior.map_type==&"monster" and n.row > (9 if i==0 else 5), "eligible conversion")
				actual[i] += 1
	print("EXTRA_ELITES ",actual)
	for n in actual: check(n>0,"added elites in every act")

func levels() -> void:
	check(RULE.rank_name(37)=="A3-07" and RULE.rank_name(90)=="A8-10" and RULE.rank_name(100)=="A8-20","rank notation")
	check(RULE.unlocked(10,10,3)==13 and RULE.unlocked(10,9,2)==11 and RULE.unlocked(75,9,2)==75 and RULE.unlocked(99,99,3)==100,"uncapped steps and no regression")
	for level in [9,10,19,20,29,30,49,50,79,80,89,90,99,100]:
		var f := RunFlowState.new()
		check(f.start_campaign(acts(),"camp-audit",level), "campaign at %d" % level)
		for i in 3:
			choose(f,3-i if level>=80 else 3)
			if i==0: starter(f)
			check(f.relic_ids.filter(func(id):return id in RunFlowState.RELICS.OPENING).size()==(i+1 if level>=80 else 1),"opener stacking")
			var prices := [1,3,4] if level>=20 and i>0 else [1,2,3]
			for cost in prices:
				check(f.shop.refresh_cost()==cost and f.refresh_shop(f.shop.revision,f.run_id),"refresh tariff")
			leave(f)
			var next_cost := f.shop.refresh_cost()
			check(f.reopen_shop(f.run_id,f.visit_id) and f.shop.refresh_cost()==next_cost, "same shop retains fee")
			leave(f)
			for n: RunMapNode in f.map.nodes.values():
				if n.map_type != &"elite": continue
				var count := 2 if level>=30 and (i>0 or n.row>9) else 1
				var buffs := n.encounter.battle_buffs
				check(buffs.size()==count, "elite buff count")
				if count==2 and buffs.size()==2:
					check(buffs[1] == (&"triage" if buffs[0] in [&"damage",&"impatience"] else &"impatience"),"elite pair")
			check(f._open_node(node_of(f,&"treasure")), "open treasure")
			var offers := f.event_choices()
			check(offers.size()==6 and offers==f.event_choices(), "both trays frozen")
			var relics := offers.filter(func(o):return o.has("relic_id"))
			var gear := offers.filter(func(o):return o.has("equipment_ids"))
			check(relics.size()==3 and gear.size()==3,"three offers per type")
			var ids := {}
			for offer in offers: ids[offer.id] = true
			check(ids.size()==6,"unique offers")
			var balance := f.shop.gold
			var chosen: Dictionary = gear[0] if i!=1 else relics[0]
			check(f.choose_event(chosen.id,f.run_id,f.visit_id) and not f.choose_event(offers[1].id,f.run_id,f.visit_id),"take exactly one")
			check(f.complete_room(f.make_result(&"completed")), "close the chest")
			check(f.shop.gold==balance+(25 if level>=50 and i>0 else 30), "treasure pays once")
			if i==1: check(chosen.relic_id in f.relic_ids,"chosen relic")
			else: check(f.shop.equipment.instances.values()[-1].definition==chosen.equipment_ids[0],"chosen gear")
			check(f.shop.max_offer_grade==(3 if i==2 else i),"S direct sale after last chest")
			if i==2:
				f.shop.open_shop()
				var seen := false
				for k in 24:
					f.shop._draw()
					var s_slots := f.shop.offers.filter(func(card):return card.get("grade")==3)
					check(s_slots.size()<=1,"at most one S per shelf")
					if s_slots.size()==1: seen=true
				check(seen and int(f.shop.rules.prices.S)==140,"direct S in pool")
				f.shop.suspend_shop()
			var first := node_of(f,&"monster",9)
			check(f._open_node(first) and f.current_encounter().after_cache==(level>=10), "first fight after treasure")
			settle(f,&"victory")
			leave(f)
			check(f._open_node(f.map.get_node(f.map.boss_id)) and not f.current_encounter().after_cache,"only one marked combat")
			if i==2:
				settle(f,&"defeat")
				check(f.hearts==(1 if level>=90 else 2) and f.phase==&"preparing_battle","boss cost")
			settle(f,&"victory")
			if i<2:
				leave(f)
				check(f.advance_act(f.run_id,f.act.id),"advance")
		check(f.phase==&"won" and f.cleared_act_ids.size()==3, "three chapters")
		if level==10:
			var saved := PROFILE.new()
			saved.path = config
			saved.highest = 10
			saved.settle(f)
			var reload := PROFILE.new()
			reload.path = config
			reload.read()
			check(reload.highest==12 and not reload.select(13) and reload.select(7), "saved and gated")
			var damaged := ConfigFile.new()
			damaged.set_value("adventure","highest",-5)
			damaged.save(config)
			reload.read()
			check(reload.highest==12 and reload.selected==7,"read last complete backup")
	for start in [1,2,3]:
		for outcome: StringName in [&"defeat",&"draw"]:
			var f := RunFlowState.new()
			f.start_campaign(acts(),"last-heart",90)
			choose(f,3)
			starter(f)
			leave(f)
			f.hearts = start
			f._open_node(f.map.get_node(f.map.boss_id))
			settle(f,outcome)
			check(f.hearts==maxi(0,start-(1 if outcome==&"draw" else 2)) and (f.phase==&"lost")== (f.hearts==0), "boss payment at %d" % start)

func ui_case() -> void:
	var ui = UI.instantiate()
	root.gui_embed_subwindows = true
	root.add_child(ui)
	await frames()
	ui.enable_lobby(config+"-interface")
	ui.show_lobby()
	check(ui.lobby.visible and ui.lobby.level==0 and ui.lobby._plus.disabled, "new account")
	await shot("01-entry")
	ui.progress.highest = 100
	ui.show_lobby()
	ui.lobby.set_level(90)
	await shot("02-challenge")
	ui.lobby._begin.pressed.emit()
	var f: RunFlowState = ui.flow
	check(f.difficulty==90 and not ui.lobby.visible, "lock the chosen difficulty")
	ui.start_new_run("retry-0")
	ui.relic_view.find_child("Choose_war_banner",true,false).pressed.emit()
	var shop = ui.shop_view
	starter(f)
	shop.sync()
	await shot("03-shop")
	var first: int = f.shop.owned.keys()[0]
	var sale = shop.find_child("Sell_%d"%first,true,false)
	check(sale!=null and not sale.disabled, "sell action for owned hero")
	sale.pressed.emit()
	await shot("04-sell")
	shop._sale_dialog.canceled.emit()
	shop._sale_dialog.hide()
	check(f.shop.owned.size()==2 and f.shop.gold==20,"cancel sale")
	sale.pressed.emit()
	shop._sale_dialog.get_ok_button().pressed.emit()
	await frames()
	check(f.shop.gold==30 and f.shop.owned.size()==1,"pay refund once")
	shop.gear.open_box()
	await shot("05-parts")
	check(f.workshop.supplies==1,"preview does not consume")
	for window in shop.gear.find_children("*","Window",true,false):
		if window.visible: window.hide()
	shop.leave_shop()
	await shot("06-map")
	var chest := node_of(f,&"treasure")
	check(f._open_node(chest),"visit treasure")
	ui.selected_id = chest.id
	ui._sync()
	await shot("07-relics")
	var initial := f.event_choices()
	ui.event_view._item_tab.pressed.emit()
	await shot("08-gear")
	ui.event_view._relic_tab.pressed.emit()
	ui.event_view._item_tab.pressed.emit()
	check(f.event_choices()==initial,"switching tabs preserves all offers")
	var pick = ui.event_view._items.find_children("ChooseEvent_*","Button",true,false)
	check(pick.size()==3, "three visible choices")
	pick[0].pressed.emit()
	var coins := f.shop.gold
	ui.event_view._continue_button.pressed.emit()
	await frames()
	check(f.shop.equipment.instances.size()==1 and coins==60 and coins==f.shop.gold,"single payment")
	check(f._open_node(f.map.get_node(f.map.boss_id)), "boss after cache")
	ui.selected_id = f.current_node_id
	ui._open_battle()
	ui._sync()
	await shot("09-boss")
	var battle = ui.battle_view
	check(battle.defeat_cost==2 and f.current_encounter().after_cache,"boss preview")
	battle.start_battle()
	battle.get_node("ActionTimer").stop()
	for i in 1000:
		if battle.mode!=&"battle": break
		battle._advance_battle()
	check(f.get_pending_result().outcome==&"defeat" and battle.stage.hearts==1, "actual defeat previews two hearts")
	await shot("10-penalty")
	battle.stage.exit_button.pressed.emit()
	await shot("11-retry")
	check(f.hearts==1 and f.current_encounter().after_cache,"retry one heart")
	battle = ui.battle_view
	battle.start_battle()
	battle.get_node("ActionTimer").stop()
	for i in 1000:
		if battle.mode!=&"battle": break
		battle._advance_battle()
	battle.stage.exit_button.pressed.emit()
	await shot("12-loss")
	check(f.phase==&"lost" and ui.progress.highest==100 and ui.settlement.highest==100,"no downgrade")
	ui.map_ui.lobby_button.pressed.emit()
	await frames()
	ui.progress.highest = 10
	ui.lobby.set_level(10)
	ui.lobby._begin.pressed.emit()
	for i in 3:
		choose(f,3)
		if i==0: starter(f)
		leave(f)
		check(f._open_node(f.map.get_node(f.map.boss_id)),"settlement fixture")
		settle(f,&"victory")
		if i<2:
			leave(f)
			check(f.advance_act(f.run_id,f.act.id),"prepare following chapter")
	ui.selected_id = f.current_node_id
	ui._sync()
	await shot("13-clear")
	check(ui.settlement.highest==13 and ui.progress.highest==13 and "13 级" in ui._room_text.text,"ten plus three")
	ui._sync()
	ui.map_ui.lobby_button.pressed.emit()
	await frames()
	check(ui.lobby.level==13 and ui.progress.highest==13,"reopen with no duplicate award")
	await shot("14-unlock")
	root.content_scale_size = Vector2i(1920,1080)
	root.size = Vector2i(1920,1080)
	await shot("15-wide")
	check(ui.lobby.get_global_rect().encloses(ui.lobby._begin.get_global_rect()), "wide screen fits")
	ui.queue_free()
	await frames()

func standard_retry() -> void:
	var ui = UI.instantiate()
	root.size = Vector2i(1280,720)
	root.content_scale_size = root.size
	root.add_child(ui)
	ui.enable_lobby(config + "-standard")
	ui.start_new_run("retry-0")
	ui.relic_view.find_child("Choose_war_banner",true,false).pressed.emit()
	var f: RunFlowState = ui.flow
	var hired := false
	for slot in f.shop.offers.size():
		var member: int = f.shop.offers[slot].index
		if RunFlowState.STARTER_ROSTER.characters[member].display_name == "乐师":
			ui.shop_view.find_child("Buy%d" % slot,true,false).pressed.emit()
			hired = true
			break
	check(hired and f.shop.owned.size()==1 and f.hearts==3, "Start a real standard run with three hearts")
	if not hired:
		ui.queue_free()
		return
	var losses := 0
	for visit in 32:
		if f.phase==&"lost": break
		if f.phase==&"shopping":
			ui.shop_view.leave_shop()
		elif f.phase==&"choosing":
			ui.select_node(f.get_available_nodes()[0])
			ui.confirm_enter()
		elif f.phase==&"in_room":
			if not f.event_choices().is_empty() and f.event_result_text.is_empty():
				for offer in f.event_choices():
					if offer.enabled:
						check(f.choose_event(offer.id,f.run_id,f.visit_id),"Claim available event option")
						break
			ui.continue_room()
		elif f.phase==&"preparing_battle":
			var battle = ui.battle_view
			var node := f.current_node_id
			var gold := f.shop.gold
			battle.start_battle()
			battle.get_node("ActionTimer").stop()
			for step in 1000:
				if battle.mode != &"battle": break
				battle._advance_battle()
			var result := f.get_pending_result()
			if result == null: break
			check(f.hearts==3-losses, "No premature heart loss")
			if result.costs_heart():
				losses += 1
				await shot("heart-%d" % (3-losses))
			battle.stage.exit_button.pressed.emit()
			check(f.hearts==3-losses, "Exactly one heart per confirmed standard loss")
			if result.costs_heart():
				check(f.shop.gold==gold and f.current_node_id==node, "No payout or advancement on retry")
				check(not f.complete_room(result), "Stale confirmation cannot cost a second heart")
				if losses<3: check(f.phase==&"preparing_battle", "Still able to prepare")
		else:
			break
	check(losses==3 and f.hearts==0 and f.phase==&"lost", "Exhaust the actual run after three losses")
	if f.phase==&"lost":
		await shot("heart-end")
		ui.map_ui.restart_button.pressed.emit()
		check(f.hearts==3 and f.phase==&"choosing_relic","Fresh campaign restores three hearts")
	ui.queue_free()
	await frames()

func run() -> void:
	if not visual:
		transaction_tests()
		maps()
		levels()
	await standard_retry()
	await ui_case()
	print("JOURNEY_UPGRADE_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
