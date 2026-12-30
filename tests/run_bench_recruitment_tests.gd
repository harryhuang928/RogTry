extends SceneTree
## Play the opening through real shops and combat. No grants, seeded cards or forced victories.
const FIRST := preload("res://data/run/first_act.tres")
const ROSTER := RunFlowState.STARTER_ROSTER
var checks := 0
var failures := 0
var event_count := 0

func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func fight(flow: RunFlowState) -> bool:
	if not flow.begin_battle(): return false
	var party := {}
	for slot: int in flow.player_layout:
		var index: int = flow.player_layout[slot]
		var unit := RecruitmentShop.make_recruit(ROSTER.characters[index], flow.shop.owned[index], StringName("fighter:%d" % index))
		flow.shop.equipment.apply_to(unit, index)
		party[slot] = unit
	var sim := BattleSimulation.new()
	sim.formation = flow.active_formation()
	sim.rules = flow.act.battle_rules
	if not sim.start(party, flow.current_encounter().create_party(), flow.battle_seed(), flow.relic_ids): return false
	for step in 5000:
		if sim.phase != &"running": break
		sim.step()
	if sim.result != &"ally": return false
	var result := flow.make_result(&"victory")
	result.equipment_metrics = EquipmentInventory.battle_metrics(sim, ROSTER)
	return flow.await_result(result) and flow.complete_room(result)


func pick(flow: RunFlowState, want_medium: bool) -> int:
	for slot in flow.shop.offers.size():
		var q := flow.shop.quote(slot)
		if q.is_empty() or q.kind != "招募": continue
		var medium := ROSTER.characters[q.index].profession == CharacterDefinition.Profession.SPIRIT_MEDIUM
		if medium == want_medium: return slot
	return -1


func enter_fight(flow: RunFlowState) -> bool:
	var shop := flow.shop
	if not flow.close_shop(shop.revision, flow.run_id): return false
	for step in 4:
		for id in flow.get_available_nodes():
			if flow.inspect_node(id).map_type == &"monster": return flow.enter_node(id)
		var nodes := flow.get_available_nodes()
		if nodes.is_empty() or not flow.enter_node(nodes[0]): return false
		if flow.phase == &"preparing_battle": return true
		if flow.phase != &"in_room": return false
		var previous := shop._last_fighters.duplicate()
		for choice in flow.event_choices():
			if flow.choose_event(choice.id, flow.run_id, flow.visit_id): break
		if not flow.complete_room(flow.make_result(&"completed")): return false
		event_count += 1
		check(flow.phase == &"choosing" and shop._last_fighters == previous, "An event finishes without changing the last combat lineup")
	return false


func opening(seed_text: String) -> RunFlowState:
	var flow := RunFlowState.new()
	if not flow.start_campaign([FIRST], seed_text) or not flow.choose_opening_relic(&"war_banner", flow.run_id): return null
	var shop := flow.shop
	for visit in 7:
		while shop.gold >= 15 and shop.owned.size() < 6:
			var slot := pick(flow, shop.owned.size() in [0, 5])
			if slot == -1:
				if shop.gold < 15 + shop.refresh_cost() or not flow.refresh_shop(shop.revision, flow.run_id): break
				continue
			if not flow.buy_character(slot, shop.revision, flow.run_id): return null
		if shop.owned.size() == 6 and shop.gold >= 15 + shop.refresh_cost():
			if enter_fight(flow): return flow
			return null
		if not enter_fight(flow) or not fight(flow): return null
	return null


func reserve_slot(shop: RecruitmentShop, reserve: int) -> int:
	for slot in shop.offers.size():
		if shop.quote(slot).get("index", -1) == reserve: return slot
	return -1


func exercise_market(seed_text: String, lock_promotion: bool) -> void:
	var flow := opening(seed_text)
	check(flow != null, "Reach six hires with enough earned gold for one C promotion")
	if flow == null: return
	print("Reached six hires: ", flow.root_seed, " row=", flow.inspect_node(flow.current_node_id).row, " gold=", flow.shop.gold)
	var shop := flow.shop
	var layout := flow.player_layout.duplicate()
	var active := flow.player_layout.values()
	var reserve: int = shop.owned.keys()[-1]
	check(active.size() == 5 and reserve not in active, "Second spirit medium stays in reserve")
	check(shop._extra_weight({"index":reserve, "grade":0}), "A reserve C promotion gets a second ticket")
	for member in active:
		check(not shop._extra_weight({"index":member, "grade":0}), "Last fighters get no bonus")
	check(flow.current_encounter() != null, "Choose an enemy before reopening")
	check(flow.reopen_shop(flow.run_id, flow.visit_id, "十字阵", {}), "Return to shop with an intentionally cleared formation")
	check(flow.player_layout.is_empty() and shop._last_fighters == active, "Clearing the board does not change draw weights")
	var locked := reserve_slot(shop, reserve)
	var retained := {}
	if lock_promotion:
		check(locked >= 0 and flow.lock_shop_slot(locked, shop.revision, flow.run_id), "Lock the offered C twin")
		if locked < 0: return
		retained = shop.offers[locked].duplicate()
	else:
		check(locked < 0, "No guaranteed reserve promotion")
	var gold := shop.gold
	var cost := shop.refresh_cost()
	var stock := shop.stock.duplicate(true)
	check(flow.refresh_shop(shop.revision, flow.run_id) and shop.gold == gold - cost, "Pay the actual refresh price")
	check(shop.stock == stock, "Refresh tickets never consume physical stock")
	if lock_promotion: check(shop.offers[locked] == retained, "A lock preserves the exact physical card")
	var seen := {}
	for card in shop.offers:
		if not card.is_empty(): seen[card.index] = true
	check(seen.size() == 5, "Five distinct options")
	var slot := reserve_slot(shop, reserve)
	check(slot >= 0, "This seed offers a paid C promotion")
	if slot < 0: return
	var view := RecruitmentShopView.new()
	root.add_child(view)
	view.present(flow)
	await process_frame
	check("备战 6" in view._owned.text and "晋升" in view._rules_label.text, "The market identifies the bench and promotion boost")
	check(view.get_combined_minimum_size().x <= root.size.x, "Market fits at 1280")
	check("备战晋升" in view._buttons[slot].text and "B 级" in view._buttons[slot].accessibility_name and view._buttons[slot].icon != null, "Bench promotion has a price icon and accessible rank")
	view.request_purchase(slot, shop.revision, flow.run_id)
	check(view._overlay.visible and shop.gold == gold - cost, "Choose a route before payment")
	view.choose_route(&"B")
	check(shop.owned[reserve].grade == 1 and shop.owned[reserve].route == "B", "Bench promotion paid and applied")
	check(shop.gold == gold - cost - 15 and shop.stock.size() == stock.size() - 1 and shop.locked.is_empty(), "One card, one payment, lock cleared")
	check(flow.player_layout.is_empty(), "A promotion does not undo a custom formation")
	view._close_panel()
	view.leave_shop()
	layout[layout.find_key(active[0])] = reserve
	check(flow.begin_battle("十字阵", layout) and reserve in flow.player_layout.values(), "Field the promoted second medium instead of the first")
	print("Promoted reserve=", ROSTER.characters[reserve].display_name, " gold=", shop.gold, " active=", flow.player_layout)
	view.queue_free()
	await process_frame
	if lock_promotion: check_later_supply(shop, reserve)


# Isolate the later chapter grade gates using the actual remaining stock.
# No further purchase or battle is simulated after expanding this pool.
func check_later_supply(shop: RecruitmentShop, reserve: int) -> void:
	var original := shop.stock.duplicate(true)
	for grade in [1, 2]:
		shop.unlock_offer_grade(grade)
		var pool := shop.stock.filter(shop._eligible)
		var weighted := shop._expanded_choices(pool, [])
		var counts := {}
		for card in weighted: counts[card.id] = counts.get(card.id, 0) + 1
		var weights_valid := true
		var seen_reserve := false
		for card in pool:
			var new_c: bool = card.grade == 0 and not shop.owned.has(card.index)
			var bench_b: bool = card.index == reserve and card.grade == 1
			if bench_b: seen_reserve = true
			if counts.get(card.id) != (2 if new_c or bench_b else 1): weights_valid = false
		check(seen_reserve and weights_valid, "Only new C and reserve B promotion cards gain weight, never A")
		var reserve_only := pool.filter(func(card: Dictionary) -> bool: return card.index == reserve)
		check(not shop._expanded_choices(reserve_only, [reserve]).is_empty(), "When variety runs out, remaining copies can still appear")
	check(shop.stock == original, "Unlocking grades and computing odds consume no cards")


func run() -> void:
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	await exercise_market("bench-7", true)
	await exercise_market("bench-2", false)
	check(event_count > 0, "At least one event occurred between real battles")
	print("BENCH_RECRUITMENT_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
