extends SceneTree

const ROSTER := preload("res://data/characters/starter_roster.tres")
const ACT := preload("res://data/run/prototype_act.tres")
const ADVENTURE := preload("res://scenes/run/adventure.tscn")
var checks := 0
var failures := 0
var battles := 0


func _initialize() -> void:
	call_deferred(&"run")


func run() -> void:
	create_timer(100.0).timeout.connect(func() -> void: quit(1))
	var cases := [&"initial_pool", &"purchase_chain", &"higher_grade_and_routes", &"atomic_failures",
		&"stock_invalidation", &"random_and_locks", &"cross_visit_locks", &"flow_integrity", &"terminal_income",
		&"all_characters", &"shop_ui", &"two_battles"]
	for test in cases:
		if await call(test) != true:
			failures += 1
			push_error("Test did not complete: " + String(test))
	print("RECRUITMENT_TESTS: %d cases, %d checks, %d battles, %d failures" % [cases.size(), checks, battles, failures])
	quit(1 if failures > 0 else 0)


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)


func new_shop(seed_value: String = "recruitment") -> RecruitmentShop:
	var result := RecruitmentShop.new()
	result.initialize(ROSTER, RunRandom.create_rng(seed_value, &"test", &"shop"))
	result.open_shop(true)
	return result


# Only the test selects physical stock cards. Production offers always use the shop RNG.
func offer(shop: RecruitmentShop, index: int, grade: int, route: String = "A") -> int:
	for card in shop.stock:
		if int(card.index) == index and int(card.grade) == grade:
			shop.offers = [card.duplicate(true), {}, {}, {}, {}]
			shop.offers[0].route = route
			shop.locked.clear()
			shop.revision += 1
			return 0
	return -1


func snapshot(shop: RecruitmentShop) -> Array:
	return [shop.gold, shop.owned.duplicate(true), shop.stock.duplicate(true), shop.offers.duplicate(true), shop.revision, shop._rng.state]


func initial_pool() -> bool:
	var shop := new_shop()
	check(shop.gold == 50 and shop.owned.is_empty(), "Opening wallet and empty roster")
	check(shop.stock.size() == 102 and shop.offers.size() == 5, "17 heroes, six physical cards each")
	for index in range(ROSTER.characters.size()):
		for grade in range(3):
			check(shop.stock.filter(func(card: Dictionary) -> bool: return card.index == index and card.grade == grade).size() == 2, "Exactly two copies of each grade")
	check(shop.stock.all(func(card: Dictionary) -> bool: return card.grade < 3), "S is absent from stock")
	for slot in range(3): check(shop.offers[slot].grade == 0, "Opening has affordable C options")
	var ids: Array[int] = []
	for card in shop.offers:
		check(int(card.id) not in ids, "Physical cards cannot occupy two slots")
		ids.append(int(card.id))
	var before := snapshot(shop)
	check(not shop.open_shop() and before == snapshot(shop), "Opening twice cannot reroll")
	return true


func purchase_chain() -> bool:
	var shop := new_shop()
	offer(shop, 2, 0)
	check(shop.buy(0, shop.revision) and shop.gold == 35, "First C costs 15")
	check(shop.stock.size() == 101 and shop.owned.size() == 1 and shop.owned[2].grade == 0, "First C removed, single recruit")
	offer(shop, 2, 0)
	check(shop.quote(0).needs_route, "Second C requests a route")
	check(shop.buy(0, shop.revision, &"B") and shop.gold == 20, "Second C pays once and upgrades")
	check(shop.owned.size() == 1 and shop.owned[2] == {"grade": 1, "tier": 1, "route": "B"}, "C+C is one B on chosen route")
	shop.gold = 120
	offer(shop, 2, 1, "A")
	check(shop.buy(0, shop.revision) and shop.owned[2].grade == 2 and shop.gold == 85, "B+B becomes A for 35")
	check(shop.owned[2].route == "B", "Owned route wins over offer route")
	var at_a := RecruitmentShop.make_recruit(ROSTER.characters[2], shop.owned[2], &"same_id")
	offer(shop, 2, 2)
	check(shop.buy(0, shop.revision) and shop.gold == 15 and shop.owned[2].grade == 3, "A+A becomes S for 70")
	check(shop.owned.size() == 1 and shop.owned[2].tier == 2, "S keeps a single A-stage battle build")
	var at_s := RecruitmentShop.make_recruit(ROSTER.characters[2], shop.owned[2], &"same_id")
	check(at_s.is_s_grade and at_s.get_stats().magic_attack == roundi(at_a.get_stats().magic_attack * 1.12)
		and at_s.get_ultimate_skill().multiplier > at_a.get_ultimate_skill().multiplier, "S improves the A route's attack and ultimate")
	check(not shop.stock.any(func(card: Dictionary) -> bool: return card.index == 2 and card.grade < 2), "Purchasing A clears all lower cards")
	check(shop.stock.filter(func(card: Dictionary) -> bool: return card.index == 2 and card.grade == 2).size() == 1, "Only the purchased A is physically removed")
	offer(shop, 2, 2)
	check(shop.quote(0).is_empty() and not shop.buy(0, shop.revision), "S rejects further same-hero purchases")
	return true


func higher_grade_and_routes() -> bool:
	var shop := new_shop()
	shop.gold = 300
	offer(shop, 1, 0)
	shop.buy(0, shop.revision)
	offer(shop, 1, 1, "B")
	check(shop.buy(0, shop.revision) and shop.owned[1].grade == 1 and shop.owned[1].route == "B", "C plus bought B replaces at B with displayed random route")
	offer(shop, 1, 2, "A")
	check(shop.buy(0, shop.revision) and shop.owned[1].grade == 2 and shop.owned[1].route == "B", "B plus bought A replaces at A and preserves chosen route")
	check(shop.owned.size() == 1, "Cross-grade replacement never makes a duplicate")
	var direct := new_shop()
	direct.gold = 70
	offer(direct, 3, 2, "B")
	check(direct.buy(0, direct.revision) and direct.gold == 0 and direct.owned[3].tier == 2, "Direct A costs 70 and applies both stages")
	check(direct.stock.size() == 97, "Direct A removes one A plus four B/C")
	return true


func atomic_failures() -> bool:
	var shop := new_shop()
	offer(shop, 2, 2)
	var before := snapshot(shop)
	check(not shop.buy(0, shop.revision) and before == snapshot(shop), "Insufficient gold does not change anything")
	check(not shop.buy(-1, shop.revision) and not shop.buy(20, shop.revision), "Invalid slots rejected")
	offer(shop, 2, 0)
	var revision := shop.revision
	shop.buy(0, revision)
	before = snapshot(shop)
	check(not shop.buy(0, revision) and before == snapshot(shop), "Double click cannot double-pay")
	offer(shop, 2, 0)
	before = snapshot(shop)
	check(not shop.buy(0, shop.revision) and not shop.buy(0, shop.revision, &"X") and before == snapshot(shop), "Missing or invalid route is atomic")
	shop.close_shop()
	before = snapshot(shop)
	check(not shop.buy(0, shop.revision) and not shop.refresh(shop.revision) and before == snapshot(shop), "Closed shop rejects transactions")
	var empty := new_shop()
	empty.gold = 15
	before = snapshot(empty)
	check(not empty.refresh(empty.revision) and before == snapshot(empty), "Cannot spend last recruit money on refresh")
	return true


func stock_invalidation() -> bool:
	var shop := new_shop()
	shop.gold = 100
	var cards: Array[Dictionary] = []
	for card in shop.stock:
		if card.index == 2 and cards.size() < 5: cards.append(card.duplicate(true))
	shop.offers = cards
	shop.locked = [0, 2]
	shop.revision += 1
	check(shop.buy(4, shop.revision), "Buy A while lower cards are displayed and locked")
	check(shop.offers.all(func(card: Dictionary) -> bool: return card.is_empty()) and shop.locked.is_empty(), "Invalid lower cards disappear from every slot, including locks")
	check(not shop.buy(0, shop.revision), "Invalidated slot cannot still sell a removed card")
	return true


func random_and_locks() -> bool:
	var first := new_shop("same")
	var second := new_shop("same")
	check(first.offers == second.offers, "Same seed reproduces offers and routes")
	var stock_before := first.stock.duplicate(true)
	var card := first.offers[0].duplicate(true)
	first.toggle_lock(0, first.revision)
	second.toggle_lock(0, second.revision)
	for iteration in range(4):
		for n in range(10): first.quote(0)
		first.refresh(first.revision)
		second.refresh(second.revision)
		check(first.offers == second.offers and first.offers[0] == card, "Read-only quotes and locks do not drift randomness")
		check(first.stock == stock_before, "Refreshing never consumes stock")
	check(first.gold == 35 and first.refresh_cost() == 16, "Test refresh prices are 1,2,4,8")
	for slot in range(1, 5): first.toggle_lock(slot, first.revision)
	var before := snapshot(first)
	check(not first.refresh(first.revision) and before == snapshot(first), "All locked does not charge")
	var locked_offers := first.offers.duplicate(true)
	var rng_state := first._rng.state
	first.close_shop()
	first.open_shop()
	check(first.refresh_cost() == 1 and first.locked.size() == 5, "New visit resets refresh counter but preserves locks")
	check(first.offers == locked_offers and first._rng.state == rng_state, "Fully locked visits preserve all cards and do not reroll routes")
	first.stock.clear()
	first.locked.clear()
	first.offers = [{}, {}, {}, {}, {}]
	before = snapshot(first)
	check(not first.refresh(first.revision) and before == snapshot(first), "Empty pool cannot burn currency")
	var last_card := new_shop()
	var remaining := last_card.offers[0].duplicate(true)
	last_card.stock = [remaining]
	last_card.offers = [remaining, {}, {}, {}, {}]
	last_card.locked = [0]
	before = snapshot(last_card)
	check(not last_card.refresh(last_card.revision) and before == snapshot(last_card), "Only locked stock remaining cannot charge for empty slots")
	return true


func cross_visit_locks() -> bool:
	var flow := RunFlowState.new()
	# Isolate high-grade lock persistence; formal chapter gating has its own test.
	var fixture := load("res://data/run/first_act.tres").duplicate(true) as ActDefinition
	fixture.recruitment_max_grade = 2
	check(flow.start_run(fixture, "cross-visit-lock"), "Start lock fixture with all direct grades enabled")
	check(flow.choose_opening_relic(flow.opening_relic_choices[0], flow.run_id), "Choose opening relic before shopping")
	var shop := flow.shop
	offer(shop, 0, 0)
	check(flow.buy_character(0, shop.revision, flow.run_id), "Recruit before departing")
	offer(shop, 2, 2, "B")
	var retained := shop.offers[0].duplicate(true)
	check(flow.lock_shop_slot(0, shop.revision, flow.run_id), "Lock a high-grade offer with a fixed route")
	var old_revision := shop.revision
	var stock_before := shop.stock.duplicate(true)
	check(flow.close_shop(shop.revision, flow.run_id), "Leave opening shop through production flow")
	check(shop.offers[0] == retained and shop.locked == [0], "Closing retains locked card and slot")
	check(shop.quote(0).is_empty() and not shop.buy(0, shop.revision), "Retained closed offer cannot be purchased")
	check(flow.enter_node(flow.get_available_nodes()[0]) and flow.begin_battle(), "Enter next battle")
	var result := flow.make_result(&"victory")
	check(flow.await_result(result) and flow.complete_room(result), "Victory opens the next shop")
	check(flow.phase == &"shopping" and shop.offers[0] == retained and shop.locked == [0], "Next battle shop keeps card ID, grade and route")
	check(shop.stock == stock_before and shop.refresh_cost() == 1, "Retention does not remove stock; new shop resets refresh cost")
	var before := snapshot(shop)
	check(not flow.lock_shop_slot(0, old_revision, flow.run_id) and before == snapshot(shop), "Previous visit callbacks cannot unlock the retained card")
	for visit in range(2):
		check(shop.refresh(shop.revision) and shop.offers[0] == retained, "Refresh preserves carried card")
		var ids: Array[int] = []
		for card in shop.offers:
			if card.is_empty(): continue
			check(int(card.id) not in ids, "Retained physical card never duplicates into another slot")
			ids.append(int(card.id))
		shop.close_shop()
		check(shop.offers.slice(1).all(func(card: Dictionary) -> bool: return card.is_empty()), "Unlocked offers are discarded when leaving")
		check(shop.open_shop() and shop.offers[0] == retained and shop.locked == [0], "Lock persists over multiple visits")
	check(shop.toggle_lock(0, shop.revision), "Explicitly unlock carried offer")
	shop.close_shop()
	check(shop.locked.is_empty() and shop.offers[0].is_empty(), "Unlocked offer is no longer reserved on departure")
	shop.open_shop()
	offer(shop, 2, 2, "B")
	shop.toggle_lock(0, shop.revision)
	shop.gold = 70
	check(shop.buy(0, shop.revision) and shop.locked.is_empty(), "Buying retained card clears its lock")
	shop.close_shop()
	shop.open_shop()
	check(not shop.offers.any(func(card: Dictionary) -> bool: return not card.is_empty() and card.id == retained.id), "Purchased physical card cannot reappear")
	shop.toggle_lock(0, shop.revision)
	check(flow.restart_run("cross-visit-lock") and flow.shop.locked.is_empty() and flow.shop.owned.is_empty(), "New run clears all reservations and ownership")
	return true


func flow_integrity() -> bool:
	var flow := RunFlowState.new()
	flow.start_run(ACT, "flow-shop")
	check(flow.phase == &"shopping" and flow.player_layout.is_empty(), "Real entry opens shop with no free team")
	check(not flow.complete_room(flow.make_result(&"completed")) and flow.get_available_nodes().is_empty(), "Entry cannot bypass the shop")
	check(not flow.close_shop(flow.shop.revision, flow.run_id), "Empty team cannot leave")
	offer(flow.shop, 2, 0)
	check(flow.buy_character(0, flow.shop.revision, flow.run_id), "Flow buys a character")
	check(flow.player_layout.size() == 1 and flow.player_layout.values()[0] == 2, "Purchased character auto-fields")
	check(flow.promotions_valid(flow.player_promotions) and not flow.promotions_valid({}), "Result cannot add or remove purchased progression")
	check(not flow.is_player_layout_valid({2: 0}), "Unowned hero cannot be fielded")
	flow.close_shop(flow.shop.revision, flow.run_id)
	check(flow.phase == &"choosing" and flow.completed_nodes.size() == 1, "Closing opening shop completes entry exactly once")
	flow.enter_node(flow.get_available_nodes()[0])
	flow.begin_battle()
	var forged := flow.make_result(&"victory")
	forged.player_promotions[2] = {"grade": 2, "tier": 2, "route": "A"}
	check(not flow.await_result(forged), "Battle cannot fabricate paid upgrades")
	forged = flow.make_result(&"victory")
	forged.available_roster.append(0)
	check(not flow.await_result(forged), "Battle cannot fabricate additional owned heroes")
	var good := flow.make_result(&"victory")
	var before_gold := flow.shop.gold
	check(flow.await_result(good) and flow.shop.gold == before_gold, "Frozen result does not award early")
	check(flow.complete_room(good) and flow.phase == &"shopping" and flow.shop.gold == before_gold + 12, "Confirmed first battle rewards once and opens shop")
	check(not flow.complete_room(good) and flow.shop.gold == before_gold + 12, "Repeated confirmation cannot mint gold")
	check(flow.get_available_nodes().is_empty(), "Post-battle shop blocks route advancement")
	var old_run := flow.run_id
	var revision := flow.shop.revision
	flow.restart_run("flow-shop")
	check(flow.shop.gold == 50 and flow.shop.stock.size() == 102 and flow.shop.owned.is_empty(), "Restart restores full pool and wallet")
	check(not flow.buy_character(0, revision, old_run) and not flow.close_shop(flow.shop.revision, old_run), "Old-run callbacks cannot buy or close")
	return true


func terminal_income() -> bool:
	for outcome: StringName in [&"defeat", &"draw", &"error"]:
		var flow := RunFlowState.new()
		flow.start_run(ACT, "terminal-shop")
		offer(flow.shop, 1, 0)
		flow.buy_character(0, flow.shop.revision, flow.run_id)
		flow.close_shop(flow.shop.revision, flow.run_id)
		flow.enter_node(flow.get_available_nodes()[0])
		flow.begin_battle()
		var gold := flow.shop.gold
		flow.await_result(flow.make_result(outcome))
		flow.complete_room(flow.get_pending_result())
		if outcome == &"error":
			check(flow.shop.gold == gold and not flow.shop.is_open and flow.hearts==3, "Diagnostic cannot pay or cost a heart")
		else:
			check(flow.shop.gold == gold + 12 and flow.shop.is_open and flow.hearts==2, "Normal first battle payout on " + String(outcome))
	return true


func all_characters() -> bool:
	for index in range(ROSTER.characters.size()):
		var shop := new_shop()
		shop.gold = 150
		offer(shop, index, 2, "B")
		check(shop.buy(0, shop.revision), "Every hero can be bought at A")
		check(RecruitmentShop.make_recruit(ROSTER.characters[index], shop.owned[index], &"owned") != null, "Every purchased build is valid")
		offer(shop, index, 2, "A")
		check(shop.buy(0, shop.revision) and shop.owned[index].grade == 3, "Every hero supports A+A to S")
		check(shop.owned.size() == 1, "Every hero remains unique")
	return true


func shop_ui() -> bool:
	for dimensions in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = dimensions
		root.content_scale_size = dimensions
		var ui := ADVENTURE.instantiate()
		ui.act = load("res://data/run/prototype_act.tres")
		root.add_child(ui)
		await process_frame
		await process_frame
		var view: RecruitmentShopView = ui.shop_view
		check(view.is_visible_in_tree() and view._wallet.text == "50" and "金币" in view._wallet.accessibility_name, "Opening wallet shows the amount with an accessible unit")
		for control: Control in [view._heading, view._wallet, view._cards, view._refresh, view._leave]:
			check(ui.get_viewport_rect().grow(1).encloses(control.get_global_rect()), "Shop control fits viewport: " + control.name)
		offer(ui.flow.shop, 2, 0)
		view.sync()
		view.request_purchase(0, ui.flow.shop.revision, ui.flow.run_id)
		check(ui.flow.shop.gold == 35, "UI buys first card")
		offer(ui.flow.shop, 2, 0)
		view.request_purchase(0, ui.flow.shop.revision, ui.flow.run_id)
		check(not view._pending.is_empty() and view._leave.disabled and ui.flow.shop.gold == 35, "Route picker reserves no currency and blocks leaving")
		view.cancel_purchase()
		check(ui.flow.shop.gold == 35 and ui.flow.shop.owned[2].grade == 0, "Cancel preserves C and wallet")
		view.request_purchase(0, ui.flow.shop.revision, ui.flow.run_id)
		view.choose_route(&"A")
		check(ui.flow.shop.gold == 20 and ui.flow.shop.owned[2].grade == 1, "UI confirms paid route")
		view.leave_shop()
		ui.select_node(ui.flow.get_available_nodes()[0])
		ui.confirm_enter()
		await process_frame
		check(not ui.battle_view.promote_selected(&"A"), "Adventure has no free promotion")
		check(not ui.battle_view.place_character(0, 2), "Adventure rejects unowned selection")
		check(ui.battle_view._roster_buttons.filter(func(button: Button) -> bool: return button.visible).size() == 1, "Only purchased heroes visible")
		check(ui.battle_view.simulation.get_unit(&"ally", 2).get_stats().magic_attack > ROSTER.characters[2].base_stats.magic_attack, "Paid build reaches actual battle preview")
		await dispose_ui(ui)
	return true


func two_battles() -> bool:
	var ui := ADVENTURE.instantiate()
	ui.act = load("res://data/run/prototype_act.tres")
	root.add_child(ui)
	await process_frame
	ui.start_new_run("0")
	# Deterministic stock fixture, actual 50-gold wallet and real purchase UI.
	for index in [0, 1, 2]:
		offer(ui.flow.shop, index, 0)
		ui.shop_view.request_purchase(0, ui.flow.shop.revision, ui.flow.run_id)
	check(ui.flow.shop.gold == 5 and ui.flow.shop.owned.size() == 3, "Opening 50 recruits three C heroes for 45")
	offer(ui.flow.shop, 1, 2, "B")
	ui.shop_view._toggle_lock(0, ui.flow.shop.revision, ui.flow.run_id)
	var carried_card: Dictionary = ui.flow.shop.offers[0].duplicate(true)
	ui.shop_view.leave_shop()
	for encounter_index in range(2):
		var available: Array[StringName] = ui.flow.get_available_nodes()
		check(not available.is_empty(), "Next fight exists")
		ui.select_node(available[0])
		ui.confirm_enter()
		var battle: Control = ui.battle_view
		check(battle != null, "Two consecutive combat nodes open battle")
		battle.start_battle()
		battle.get_node("ActionTimer").stop()
		var steps := 0
		while battle.mode == &"battle" and steps < 5000:
			battle._advance_battle()
			steps += 1
		battles += 1
		check(battle.simulation.result == &"ally", "Purchased team wins real encounter")
		var frozen: RoomResult = ui.flow.get_pending_result()
		var wallet: int = ui.flow.shop.gold
		battle.return_to_formation()
		check(ui.flow.phase == &"shopping" and ui.flow.shop.gold == wallet + 12 + encounter_index * 2, "Victory enters paid shop with expected income")
		check(ui.flow.shop.offers[0] == carried_card and ui.flow.shop.locked == [0], "Real victory shop preserves locked offer and route")
		var lock := ui.shop_view._cards.find_child("Lock0", true, false) as Button
		check(lock.text.is_empty() and lock.button_pressed and lock.icon == RecruitmentShopView.CLOSED_LOCK, "Next shop UI displays retained lock icon")
		check(not ui.flow.complete_room(frozen), "Victory replay cannot reopen reward")
		if encounter_index == 0:
			offer(ui.flow.shop, 2, 0)
			ui.shop_view.request_purchase(0, ui.flow.shop.revision, ui.flow.run_id)
			ui.shop_view.choose_route(&"B")
			check(ui.flow.shop.owned[2].grade == 1 and ui.flow.shop.gold == 2, "First victory finances a real C+C promotion")
			offer(ui.flow.shop, 1, 2, "B")
			ui.shop_view._toggle_lock(0, ui.flow.shop.revision, ui.flow.run_id)
		else:
			check(frozen.player_promotions[2].route == "B" and frozen.player_promotions[2].tier == 1, "Second real battle preserves paid promotion")
		ui.shop_view.leave_shop()
	await dispose_ui(ui)
	return true


func dispose_ui(ui: Node) -> void:
	# Allow deferred map layout and its two frame waits to finish before teardown.
	for frame in range(3):
		await process_frame
	ui.free()
