extends SceneTree
const SECOND := preload("res://scripts/run/second_act_content.gd")
const THIRD := preload("res://scripts/run/third_act_content.gd")
const OFFERS := preload("res://scripts/run/chapter_event_offers.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(label)

func snapshot(flow: RunFlowState) -> Dictionary:
	return {"gold": flow.shop.gold, "items": flow.shop.equipment.snapshot(), "revision": flow.shop.equipment.revision,
		"next": flow.shop.equipment._next_id, "stock": flow.shop.stock.duplicate(true), "owned": flow.shop.owned.duplicate(true),
		"shop_rng": flow.shop._rng.state, "equipment_rng": flow.shop._equipment_rng.state, "relics": flow.relic_ids.duplicate()}

func fresh(act: ActDefinition, event: NeutralEventDefinition) -> RunFlowState:
	var flow := RunFlowState.new()
	check(flow.start_run(act, "supply-transaction-20261218"), "Start chapter")
	flow.choose_opening_relic(&"war_banner", flow.run_id)
	flow.shop.close_shop()
	flow.shop.gold = event.premium_price
	flow.act.events.assign([event])
	var node := RunMapNode.new()
	node.id = &"supply_transaction"
	node.row = 6
	node.map_type = &"unknown"
	flow.map.nodes[node.id] = node
	flow.unknown_odds = {&"monster": 0.0, &"treasure": 0.0, &"shop": 0.0}
	check(flow._open_node(node) and flow.current_event().id == event.id, "Resolve isolated event")
	return flow

func exercise(act: ActDefinition) -> bool:
	check(act.events.size() == 6 and act.regular_encounters.size() == 8 and act.elite_encounters.size() == 4, "Only event pool expands")
	var event: NeutralEventDefinition = act.events[-1]
	check(event.choice_kind in [&"frontline_loadout", &"final_logistics"] and event.validation_errors().is_empty(), "Supply event in official pool")
	var flow := fresh(act, event)
	check(OFFERS.is_eligible(event, flow, 4) and not OFFERS.is_eligible(event, flow, 3), "Row boundary without idle equipment requirement")
	var proposal: Dictionary = flow._event_choices.proposals.filter(func(row: Dictionary): return row.id == &"spread")[0]
	var ids: Array = proposal.equipments.duplicate()
	check(ids.size() == 2 and ids[0] != ids[1], "Two distinct displayed items")
	for id: String in ids:
		var item: EquipmentDefinition = flow.shop.equipment.catalog[id]
		check(item.shop_allowed and item.kind == "static", "Allowed static equipment")
	var frozen := flow.event_choices()
	var original: EquipmentDefinition = flow.shop.equipment.catalog[ids[1]]
	flow.shop.equipment.catalog.erase(ids[1])
	var before := snapshot(flow)
	check(not flow.choose_event(&"spread", flow.run_id, flow.visit_id) and snapshot(flow) == before, "Invalid second item cannot grant first or deduct money")
	check(not flow.event_choices().filter(func(row: Dictionary): return row.id == &"spread")[0].enabled, "Unavailable bundle is disabled")
	flow.shop.equipment.catalog[ids[1]] = original
	check(flow.event_choices() == frozen, "Restoring availability does not redraw candidates")
	flow.shop.gold = event.premium_price - 1
	before = snapshot(flow)
	check(not flow.choose_event(&"spread", flow.run_id, flow.visit_id) and snapshot(flow) == before, "Insufficient money is atomic")
	flow.shop.gold += 1
	before = snapshot(flow)
	check(not flow.choose_event(&"spread", "old-run", flow.visit_id) and snapshot(flow) == before, "Stale callback has no side effect")
	check(flow.choose_event(&"spread", flow.run_id, flow.visit_id), "Full budget commits")
	check(flow.shop.gold == 0 and flow.shop.equipment.instances.size() == before.items.size() + 2, "One payment grants both items")
	check(flow.shop.equipment._next_id == before.next + 2, "Exactly two fresh identities")
	check(flow.shop.stock == before.stock and flow.shop.owned == before.owned and flow.relic_ids == before.relics, "Recruitment and relics untouched")
	var after := snapshot(flow)
	check(not flow.choose_event(&"spread", flow.run_id, flow.visit_id) and snapshot(flow) == after, "No duplicate reward")
	for bad: Array in [["C03"], ["C03", "C03"], ["C03", "G01"], ["C03", "T01"], ["C03", "R11"], ["C03", "absent"]]:
		var inventory := EquipmentInventory.new()
		check(inventory.acquire_event_bundle(bad).is_empty() and inventory.instances.is_empty() and inventory.revision == 0 and inventory._next_id == 1, "Malformed or restricted list never partially acquires")
	return true

func run() -> void:
	for act: ActDefinition in [SECOND.create_act(), THIRD.create_act()]:
		if exercise(act) != true: check(false, "Supply exercise completes")
	print("SUPPLY_CHOICE_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
