extends SceneTree
## Isolated visits exercise six event transactions; the adventure test covers the real route.
const ACT := preload("res://data/run/first_act.tres")
const EVENTS := preload("res://scripts/run/event_choice_runtime.gd")
const RELICS := preload("res://scripts/relics/relic_catalog.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func run() -> void:
	var order := fresh("relic-order")
	order.relic_ids.assign([&"spirit_chime",&"field_medicine",&"cleave_mark",&"guard_clasp"])
	check(EVENTS.owned_relics(order,true)==[&"cleave_mark",&"field_medicine",&"guard_clasp",&"spirit_chime"],"Sort exchange offers by stable text, independent of loading order")
	for test: StringName in [&"test_options", &"test_boundaries", &"test_recruitment", &"test_equipment", &"test_relics", &"test_eligibility_and_legacy"]:
		if call(test) != true: check(false, "%s completed without runtime errors" % test)
	print("CHOICE_EVENT_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func fresh(seed_value: String = "choice-event-fixture") -> RunFlowState:
	var flow := RunFlowState.new()
	check(flow.start_run(ACT.duplicate(true), seed_value), "Start fixture")
	flow.choose_opening_relic(&"war_banner", flow.run_id)
	# Explicit fixture ownership avoids purchasing a randomized starter for each transaction case.
	flow.shop.owned[0] = {"grade": 0, "route": "", "tier": 0}
	flow.player_promotions = flow.shop.owned.duplicate(true)
	flow.player_layout = {2: 0}
	flow.shop.close_shop()
	return flow

func definition(kind: StringName) -> NeutralEventDefinition:
	for event: NeutralEventDefinition in ACT.events:
		if event.choice_kind == kind: return event
	return null

func open_event(flow: RunFlowState, kind: StringName, row: int = 6) -> bool:
	var event := definition(kind)
	if event == null: return false
	flow.act.events.assign([event])
	var node := RunMapNode.new()
	node.id = StringName("event_fixture_%s_%d" % [kind, flow.visit_id])
	node.row = row
	node.map_type = &"unknown"
	flow.map.nodes[node.id] = node
	flow.unknown_odds = {&"monster": 0.0, &"treasure": 0.0, &"shop": 0.0}
	return flow._open_node(node)

func setup_assets(flow: RunFlowState) -> void:
	flow.shop.equipment.acquire(EVENTS.equipment_pool(flow, "普通")[0])
	flow.relic_ids.append(&"march_drum")

func proposal(flow: RunFlowState, id: StringName) -> Dictionary:
	for value: Dictionary in flow._event_choices.proposals:
		if value.id == id: return value.duplicate(true)
	return {}

func state(flow: RunFlowState) -> Dictionary:
	return {"gold": flow.shop.gold, "stock": flow.shop.stock.duplicate(true), "owned": flow.shop.owned.duplicate(true),
		"equipment": flow.shop.equipment.snapshot(), "relics": flow.relic_ids.duplicate(), "layout": flow.player_layout.duplicate(),
		"offers": flow.shop.offers.duplicate(true), "locks": flow.shop.locked.duplicate(), "shop_revision": flow.shop.revision,
		"equipment_revision": flow.shop.equipment.revision}

func test_options() -> bool:
	for event: NeutralEventDefinition in ACT.events:
		var kind := event.choice_kind
		var initial := fresh()
		setup_assets(initial)
		check(open_event(initial, kind), "Open " + String(kind))
		var ids: Array[StringName] = []
		for value: Dictionary in initial.event_choices(): ids.append(value.id)
		check(ids.size() >= 2, "Each event provides a real choice")
		for id: StringName in ids:
			var flow := fresh()
			setup_assets(flow)
			if not open_event(flow, kind): return false
			var selected := proposal(flow, id)
			var gold_before := flow.shop.gold
			var old_snapshot := flow.make_result(&"completed")
			check(not flow.complete_room(old_snapshot), "Cannot bypass unselected " + String(kind))
			check(flow.choose_event(id, flow.run_id, flow.visit_id), "Choose %s/%s" % [kind, id])
			check(flow.phase == &"in_room" and not flow.event_result_text.is_empty() and flow.event_choices().is_empty(), "Result remains visible before continue")
			check(flow.shop.gold == gold_before + int(selected.get("gain", 0)) - int(selected.get("cost", 0)), "Exact event gold delta")
			var after := state(flow)
			check(not flow.choose_event(id, flow.run_id, flow.visit_id) and state(flow) == after, "Choice pays out only once")
			var result := flow.make_result(&"completed")
			check(flow.complete_room(result), "Continue after selection")
			check(state(flow) == after and flow.phase == &"choosing", "Continue neither pays again nor opens shop")
			check(not flow.complete_room(result), "Node completion cannot repeat")
	return true

func test_boundaries() -> bool:
	var flow := fresh()
	check(open_event(flow, &"merchant_cache"), "Merchant fixture")
	var views := flow.event_choices()
	var frozen: Array[Dictionary] = flow._event_choices.proposals.duplicate(true)
	var recruit_rng := flow.shop._rng.state
	var equipment_rng := flow.shop._equipment_rng.state
	flow.event_choices()
	views[0].description = "tampered UI copy"
	check(flow._event_choices.proposals == frozen, "Viewing does not mutate frozen offers")
	check(flow.shop._rng.state == recruit_rng and flow.shop._equipment_rng.state == equipment_rng, "Offers do not consume shop RNG")
	flow.shop.gold = 17
	var before := state(flow)
	check(not flow.event_choices()[0].enabled and not String(flow.event_choices()[0].reason).is_empty(), "Insufficient funds have a reason")
	check(not flow.choose_event(&"rare", flow.run_id, flow.visit_id) and state(flow) == before, "Insufficient funds are atomic")
	check(not flow.choose_event(&"leave", "old-run", flow.visit_id), "Reject foreign run")
	check(not flow.choose_event(&"leave", flow.run_id, flow.visit_id - 1), "Reject old visit")
	check(not flow.choose_event(&"missing", flow.run_id, flow.visit_id), "Reject unknown option")
	flow.shop.gold = 18
	check(flow.choose_event(&"rare", flow.run_id, flow.visit_id) and flow.shop.gold == 0, "Exact price succeeds")
	var old_run := flow.run_id
	var old_visit := flow.visit_id
	flow.restart_run("choice-event-fixture")
	check(flow.event_result_text.is_empty() and flow.event_choices().is_empty(), "Restart clears event state")
	check(not flow.choose_event(&"rare", old_run, old_visit), "Old callback cannot affect restarted run")
	var other := fresh()
	check(open_event(other, &"merchant_cache"), "Repeat seed fixture")
	check(other._event_choices.proposals == frozen, "Same seed and visit yield identical offers")
	var bench := fresh()
	bench.shop.owned[1] = {"grade": 0, "route": "", "tier": 0}
	bench.player_promotions = bench.shop.owned.duplicate(true)
	check(open_event(bench, &"crossroad_supplies"), "Bench preservation fixture")
	check(bench.choose_event(&"gold", bench.run_id, bench.visit_id) and bench.player_layout == {2: 0}, "Gold choice leaves deliberately benched units alone")
	return true

func test_recruitment() -> bool:
	var flow := fresh()
	var reserved: Dictionary = flow.shop.event_recruit_candidates()[0]
	flow.shop.offers.assign([reserved.duplicate(true)])
	flow.shop.locked.assign([0])
	check(flow.shop.event_recruit_candidates().all(func(card: Dictionary) -> bool: return card.index != reserved.index), "Exclude all cards of locked character")
	check(open_event(flow, &"stranded_recruit"), "Recruit event opens")
	var card: Dictionary = proposal(flow, &"recruit").card
	var stock_before := flow.shop.stock.size()
	var offer_before := flow.shop.offers.duplicate(true)
	var rng_before := flow.shop._rng.state
	check(flow.choose_event(&"recruit", flow.run_id, flow.visit_id), "Recruit succeeds")
	check(flow.shop.stock.size() == stock_before - 1 and not flow.shop._in_stock(int(card.id)), "Consume exactly selected finite card")
	check(flow.shop.offers == offer_before and flow.shop.locked == [0] and flow.shop._rng.state == rng_before, "Preserve lock and shop sequence")
	check(flow.shop.owned[int(card.index)].grade == 0 and flow.player_promotions == flow.shop.owned, "C recruit synchronizes ownership")
	check(flow.is_player_layout_valid(flow.player_layout, false) and flow.make_result(&"completed").available_roster.has(int(card.index)), "New recruit reaches valid battle snapshot")
	flow.complete_room(flow.make_result(&"completed"))
	check(flow.shop.open_shop() and flow.shop.offers[0] == reserved, "Reserved card survives next shop")
	var invalid := fresh()
	check(open_event(invalid, &"stranded_recruit"), "Recruit invalidation fixture")
	var invalid_card: Dictionary = proposal(invalid, &"recruit").card
	invalid.shop.stock = invalid.shop.stock.filter(func(entry: Dictionary) -> bool: return entry.id != invalid_card.id)
	var before := state(invalid)
	check(not invalid.choose_event(&"recruit", invalid.run_id, invalid.visit_id) and state(invalid) == before, "Missing card cannot charge")
	check(invalid.choose_event(&"delivery", invalid.run_id, invalid.visit_id), "Recruit fallback remains possible")
	return true

func test_equipment() -> bool:
	var flow := fresh()
	var id := EVENTS.equipment_pool(flow, "普通")[0]
	var uid := flow.shop.equipment.acquire(id)
	check(open_event(flow, &"equipment_recovery"), "Recovery opens")
	check(flow.move_equipment(uid, 0, 0, flow.shop.equipment.revision, flow.run_id), "Equip displayed item while event open")
	var before := state(flow)
	check(not flow.choose_event(StringName("sell_%d" % uid), flow.run_id, flow.visit_id) and state(flow) == before, "Equipped item cannot be sold")
	check(not flow.event_choices()[0].enabled, "Invalidated sale disabled")
	check(flow.choose_event(&"leave", flow.run_id, flow.visit_id), "Sale can be declined")
	var forge := fresh()
	var old_uid := forge.shop.equipment.acquire(id)
	check(open_event(forge, &"field_reforge"), "Forge opens")
	var target := String(proposal(forge, &"reforge").equipment)
	var snapshot_before := forge.make_result(&"completed")
	check(forge.choose_event(&"reforge", forge.run_id, forge.visit_id), "Forge succeeds")
	check(not forge.shop.equipment.instances.has(old_uid) and forge.shop.equipment.instances.size() == 1, "Forge replaces precisely one instance")
	var new_uid: int = forge.shop.equipment.instances.keys()[0]
	var instance: Dictionary = forge.shop.equipment.instances[new_uid]
	check(new_uid != old_uid and instance.definition == target and instance.owner == -1 and instance.layers == 0 and instance.progress == 0, "Forge creates a clean backpack instance")
	check(not forge.complete_room(snapshot_before), "Stale equipment snapshot rejected after trade")
	check(forge.complete_room(forge.make_result(&"completed")), "Fresh snapshot closes traded event")
	var invalid := fresh()
	invalid.shop.equipment.acquire(id)
	check(open_event(invalid, &"field_reforge"), "Missing replacement fixture")
	var bad_target := String(proposal(invalid, &"reforge").equipment)
	invalid.shop.equipment.catalog.erase(bad_target)
	before = state(invalid)
	check(not invalid.choose_event(&"reforge", invalid.run_id, invalid.visit_id) and state(invalid) == before, "Missing replacement preserves old item and gold")
	return true

func test_relics() -> bool:
	var flow := fresh()
	flow.relic_ids.append(&"march_drum")
	check(open_event(flow, &"relic_exchange"), "Relic exchange opens")
	var choice := proposal(flow, &"exchange")
	var previous := flow.make_result(&"completed")
	check(flow.choose_event(&"exchange", flow.run_id, flow.visit_id), "Relic exchange succeeds")
	check(flow.relic_ids.size() == 2 and &"war_banner" in flow.relic_ids and choice.new_relic in flow.relic_ids and choice.old_relic not in flow.relic_ids, "Replace run relic, keep opening relic")
	check(choice.old_relic in EVENTS.owned_relics(flow, false), "Given relic returns to future reward candidates")
	check(not flow.complete_room(previous), "Pre-exchange relic snapshot rejected")
	check(flow.make_result(&"completed").relic_ids == flow.relic_ids, "Next battle context contains new relic only")
	var roster := preload("res://data/characters/starter_roster.tres")
	var battle := BattleSimulation.new()
	battle.formation = ACT.formation
	battle.rules = ACT.battle_rules
	check(battle.start({2: RunUnit.create(roster.characters[0], &"event_ally")}, {2: RunUnit.create(roster.characters[1], &"event_enemy")}, 123, flow.make_result(&"completed").relic_ids), "Start next battle with traded relics")
	check(choice.new_relic in battle.relic_runtime.ids and choice.old_relic not in battle.relic_runtime.ids, "Battle runtime contains received relic and omits given relic")
	check(flow.complete_room(flow.make_result(&"completed")), "Exchange can continue")
	return true

func test_eligibility_and_legacy() -> bool:
	var flow := fresh()
	check(ACT.events.size() == 6 and ACT.events.all(func(event: NeutralEventDefinition) -> bool: return event.choice_kind != &""), "Live act uses six choice events")
	check(EVENTS.is_eligible(definition(&"crossroad_supplies"), flow, 1), "Supplies always eligible")
	check(not EVENTS.is_eligible(definition(&"merchant_cache"), flow, 3) and EVENTS.is_eligible(definition(&"merchant_cache"), flow, 4), "Merchant starts at row four")
	check(not EVENTS.is_eligible(definition(&"equipment_recovery"), flow, 6) and not EVENTS.is_eligible(definition(&"field_reforge"), flow, 6), "No idle items means no asset events")
	check(not EVENTS.is_eligible(definition(&"relic_exchange"), flow, 6), "Opening relic alone cannot be exchanged")
	flow.relic_ids.append_array(RELICS.run_ids())
	check(not EVENTS.is_eligible(definition(&"relic_exchange"), flow, 6), "Full relic pool cannot be exchanged")
	flow.shop.equipment.acquire("G01")
	flow.shop.equipment.acquire("T01")
	check(EVENTS.idle_items(flow).is_empty(), "Growth and quest equipment excluded")
	flow.shop.equipment.catalog.clear()
	check(open_event(flow, &"crossroad_supplies"), "Empty catalog retains supplies")
	check(not flow.event_choices()[1].enabled and flow.choose_event(&"gold", flow.run_id, flow.visit_id), "Empty catalog leaves safe gold option")
	var legacy := fresh()
	var event := NeutralEventDefinition.new()
	event.id = &"legacy_fixture"
	event.display_name = "旧事件"
	event.gold_reward = 12
	legacy.act.events.assign([event])
	var node := RunMapNode.new()
	node.id = &"legacy_fixture"
	node.row = 6
	node.map_type = &"unknown"
	legacy.map.nodes[node.id] = node
	legacy.unknown_odds = {&"monster": 0.0, &"treasure": 0.0, &"shop": 0.0}
	check(legacy._open_node(node) and legacy.event_choices().is_empty(), "Legacy event remains direct continue")
	var gold_before := legacy.shop.gold
	check(legacy.complete_room(legacy.make_result(&"completed")) and legacy.shop.gold == gold_before + 12, "Legacy reward stays compatible")
	return true
