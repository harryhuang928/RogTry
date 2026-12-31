extends SceneTree

const FIRST := preload("res://data/run/first_act.tres")
const ROUTES := preload("res://scripts/run/route_events.gd")
const RELICS := preload("res://scripts/relics/relic_catalog.gd")
var failures := 0
var actions := 0
var checks := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, reason: String) -> void:
	checks += 1
	if ok: return
	failures += 1
	push_error(reason)


func run() -> void:
	var chapters := [FIRST, preload("res://scripts/run/second_act_content.gd").create_act(),
			preload("res://scripts/run/third_act_content.gd").create_act()]
	for act: ActDefinition in chapters:
		var f := RunFlowState.new()
		check(f.start_campaign([act], "offer-audit"), "chapter " + act.display_name)
		check(f.choose_opening_relic(&"war_banner", f.run_id, f.visit_id), "opening")
		check(f.buy_character(0, f.shop.revision, f.run_id), "member")
		check(act.event_pool().size() == 14, "chapter event pool")
		for event in ROUTES.for_act(act.id):
			var choices := RunFlowState.EVENT_CHOICES.new()
			f.shop.gold = 0
			f.relic_ids = [&"war_banner"]
			choices.prepare(event, f)
			var views := choices.views(f)
			check(views.size() == 3 and views.any(func(o):return o.enabled), "affordable option " + event.display_name)
			check(views == choices.views(f), "stable offers")
			var replay := RunFlowState.EVENT_CHOICES.new()
			replay.prepare(event, f)
			check(replay.proposals == choices.proposals, "fixed draw")
			for i in views.size():
				var deal: Dictionary = choices.proposals[i]
				var view: Dictionary = views[i]
				check(not view.has("draw"), "no leak")
				f._event_choices = choices
				f.phase = &"in_room"
				f.event_result_text = ""
				f.shop.gold = 0
				if view.cost > 0:
					check(not f.choose_event(view.id, f.run_id, f.visit_id) and f.shop.gold == 0, "reject insufficient funds")
				f.shop.gold = 100
				var boxes: int = f.workshop.supplies
				var items := f.shop.equipment.instances.size()
				check(f.choose_event(view.id, f.run_id, f.visit_id), "commit " + view.title)
				check(not f.choose_event(view.id, f.run_id, f.visit_id), "do not pay twice")
				actions += 1
				check(f.shop.gold == 100 - int(view.cost) + int(deal.get("draw",view.gain)), "accurate payment " + view.title)
				check(f.workshop.supplies == boxes + int(deal.get("parts", 0)), "box quantity")
				if deal.kind == &"equipment": check(f.shop.equipment.instances.size() == items + 1, "part delivered")
				if deal.kind == &"cache": check(deal.new_relic in f.relic_ids, "paid relic delivered")
				if deal.has("contract"):
					var room := &"monster" if deal.contract == "win" else StringName(deal.contract)
					check(str(deal.payment) in f.workshop.contract_summary(f), "map shows pending reward")
					if room != &"monster":
						check(f.workshop.settle_contracts(&"monster", &"victory", {}) == 0, "hold contract")
					check(f.workshop.settle_contracts(room, &"victory", {}) == deal.payment, "pay contract")
					check(f.workshop.settle_contracts(room, &"victory", {}) == 0, "contract spent")
					if deal.contract == "win":
						choices.commit(view.id, f)
						check(f.workshop.settle_contracts(room, &"defeat", {}) == 0 and f.workshop.contracts.is_empty(), "victory condition")
					elif room == &"elite":
						choices.commit(view.id, f)
						f.workshop.enter_act()
						check(f.workshop.contracts.is_empty() and f.workshop.settle_contracts(room, &"victory", {}) == 0, "expire at chapter boundary")
			f.relic_ids = RELICS.run_ids()
			f.shop.gold = 0
			choices.prepare(event, f)
			check(choices.views(f).any(func(o):return o.enabled), "exit with exhausted relics")
	check(actions == 72, "all event actions")
	check_economy()
	if "--visual" in OS.get_cmdline_user_args(): await event_screen()
	print("ROUTE_EVENT_TESTS: checks=", checks, " actions=", actions, ", ", failures, " failures")
	quit(int(failures > 0))


func check_economy() -> void:
	var f := RunFlowState.new()
	check(f.start_campaign([FIRST], "timed-offers") and f.choose_opening_relic(&"war_banner",f.run_id,f.visit_id), "econ")
	f.shop.gold = 300
	check(f.buy_character(0,f.shop.revision,f.run_id), "recruit")
	var member: int = f.shop.owned.keys()[0]
	for card in f.shop.stock:
		if card.index == member and card.grade == 0:
			f.shop.offers[0] = card
			break
	var before := f.shop.gold
	var price := int(f.shop.quote(0).get("price", -1))
	f.relic_ids.append(&"promotion_pin")
	check(f.buy_character(0, f.shop.revision, f.run_id, &"A"), "promote")
	check(f.shop.gold == before - price + 6, "promotion rebate " + str([before, price, f.shop.gold]))
	f.relic_ids.append(&"owl_ticket")
	for i in 4:
		before = f.shop.gold
		var fee := f.shop.refresh_cost()
		check(f.refresh_shop(f.shop.revision, f.run_id), "refresh")
		check(f.shop.gold == before - fee + (3 if i == 2 else 0), "third paid refresh")
	var node := f.map.get_node(f.map.boss_id)
	var dues := {}
	for kind in [&"boss", &"monster", &"elite"]: dues[kind] = f.battle_gold(node, kind)
	f.relic_ids = [&"boss_voucher", &"road_pay", &"hunter_permit", &"old_purse", &"pilgrim", &"cache_map"]
	check(f.treasure_gold() == FIRST.treasure_gold + 9, "chest rebate")
	for kind in [&"boss", &"monster", &"elite"]:
		var bonus := int({&"boss":10, &"monster":3, &"elite":12}[kind])
		check(f.battle_gold(node, kind) == dues[kind] + bonus + 4, "battle rebate " + kind)
	var supplies: int = f.workshop.supplies
	for i in 3: f.workshop.victory(&"monster", 4, f)
	check(f.workshop.supplies == supplies, "not due yet")
	f.workshop.victory(&"boss", 13, f)
	check(f.workshop.supplies == supplies + 2, "fourth battle and boss boxes stack")


func event_screen() -> void:
	root.size = Vector2i(1280,720)
	var ui = preload("res://scenes/run/adventure.tscn").instantiate()
	root.add_child(ui)
	ui.start_new_run("pond-preview")
	var f: RunFlowState = ui.flow
	f.choose_opening_relic(&"war_banner",f.run_id,f.visit_id)
	f.buy_character(0, f.shop.revision, f.run_id)
	f.close_shop(f.shop.revision, f.run_id)
	var node := f.map.get_node(&"r06_c3")
	for event in FIRST.event_pool():
		if event.id != &"road_pond": f._used_event_ids.append(event.id)
	f.unknown_odds = {&"monster":0.0, &"shop":0.0, &"treasure":0.0}
	check(f._open_node(node) and f.current_event().id == &"road_pond", "actual event room")
	ui.selected_id = node.id
	ui._sync()
	await create_timer(0.7).timeout
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("res://.godot/integration/road-pond.png") == OK, "capture")
	ui.queue_free()
	await process_frame
