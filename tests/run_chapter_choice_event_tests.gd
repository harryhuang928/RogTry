extends SceneTree
## Explicit asset fixtures validate transactions, not natural-run availability/balance.
const CONTENT := preload("res://scripts/run/chapter_choice_events.gd")
const OFFERS := preload("res://scripts/run/chapter_event_offers.gd")
const RELICS := preload("res://scripts/relics/relic_catalog.gd")
const ACT := preload("res://data/run/first_act.tres")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func run() -> void:
	for test: StringName in [&"transactions", &"stale_assets", &"eligibility"]:
		if call(test) != true: check(false, "%s completed" % test)
	print("CHAPTER_CHOICE_EVENTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func definitions() -> Array[NeutralEventDefinition]:
	var result := CONTENT.second_events()
	result.append_array(CONTENT.third_events())
	return result

func fresh() -> RunFlowState:
	var flow := RunFlowState.new()
	check(flow.start_run(ACT.duplicate(true), "chapter-event-fixture"), "Start fixture")
	flow.choose_opening_relic(&"war_banner", flow.run_id)
	flow.shop.close_shop()
	flow.shop.gold = 100
	flow.shop.equipment.acquire("C03")
	flow.shop.equipment.acquire("R04")
	flow.relic_ids.append(&"reserve_ward")
	return flow

func open_event(flow: RunFlowState, event: NeutralEventDefinition) -> bool:
	flow.act.events.assign([event])
	var node := RunMapNode.new()
	node.id = &"chapter_event_fixture"
	node.row = 6
	node.map_type = &"unknown"
	flow.map.nodes[node.id] = node
	flow.unknown_odds = {&"monster": 0.0, &"treasure": 0.0, &"shop": 0.0}
	return flow._open_node(node)

func state(flow: RunFlowState) -> Dictionary:
	return {"gold": flow.shop.gold, "items": flow.shop.equipment.snapshot(), "revision": flow.shop.equipment.revision,
		"relics": flow.relic_ids.duplicate(), "stock": flow.shop.stock.duplicate(true), "owned": flow.shop.owned.duplicate(true),
		"offers": flow.shop.offers.duplicate(true), "locked": flow.shop.locked.duplicate()}

func transactions() -> bool:
	for event in definitions():
		check(event.validation_errors().is_empty(), "Definition valid: %s" % event.id)
		var sample := fresh()
		check(open_event(sample, event), "Open %s" % event.id)
		var proposals: Array[Dictionary] = sample._event_choices.proposals.duplicate(true)
		check(proposals.size() == 3, "Two concrete trades and leave: %s" % event.id)
		var views := sample.event_choices()
		var rng_before: int = sample.shop._rng.state
		var equipment_rng_before: int = sample.shop._equipment_rng.state
		check(sample.event_choices() == views and sample._event_choices.proposals == proposals, "View freezes choices")
		check(sample.shop._rng.state == rng_before and sample.shop._equipment_rng.state == equipment_rng_before, "Viewing preserves shop streams")
		var replay := fresh()
		check(open_event(replay, event) and replay._event_choices.proposals == proposals, "Seed/visit reproduces fixed candidates")
		for selected in proposals:
			var flow := fresh()
			check(open_event(flow, event), "Open transaction %s/%s" % [event.id, selected.id])
			var before := state(flow)
			check(not flow.choose_event(selected.id, "stale-run", flow.visit_id), "Reject stale run")
			check(not flow.choose_event(selected.id, flow.run_id, flow.visit_id - 1), "Reject stale visit")
			check(state(flow) == before, "Stale callbacks preserve all assets")
			check(flow.choose_event(selected.id, flow.run_id, flow.visit_id), "Execute %s/%s" % [event.id, selected.id])
			check(flow.shop.gold == int(before.gold) - int(selected.get("cost", 0)) + int(selected.get("gain", 0)), "Exact cash delta")
			check(flow.shop.stock == before.stock and flow.shop.owned == before.owned and flow.shop.offers == before.offers and flow.shop.locked == before.locked, "No recruit stock/grade/lock mutation")
			match selected.kind:
				&"equipment", &"reforge":
					var new_ids: Array[int] = []
					for uid: int in flow.shop.equipment.instances:
						if not before.items.has(uid): new_ids.append(uid)
					check(new_ids.size() == 1, "Exactly one fresh equipment instance")
					if new_ids.size() == 1:
						var record: Dictionary = flow.shop.equipment.instances[new_ids[0]]
						check(record.definition == selected.equipment and int(record.owner) == -1 and int(record.layers) == 0, "Displayed item in idle inventory without copied progress")
						var target: EquipmentDefinition = flow.shop.equipment.catalog[String(record.definition)]
						check(target.shop_allowed and target.kind == "static", "No restricted/growth/quest rewards")
					if selected.kind == &"reforge":
						check(not flow.shop.equipment.instances.has(int(selected.uid)) and flow.shop.equipment.instances.size() == before.items.size(), "Consume precisely displayed old instance")
					else: check(flow.shop.equipment.instances.size() == before.items.size() + 1, "Purchase keeps old items")
				&"equipment_bundle":
					var new_ids: Array[int] = []
					for uid: int in flow.shop.equipment.instances:
						if not before.items.has(uid): new_ids.append(uid)
					check(new_ids.size() == 2 and flow.shop.equipment.instances.size() == before.items.size() + 2, "Both bundle items acquired together")
					var received: Array[String] = []
					for uid: int in new_ids:
						var record: Dictionary = flow.shop.equipment.instances[uid]
						received.append(String(record.definition))
						check(int(record.owner) == -1 and int(record.slot) == -1 and int(record.layers) == 0, "Fresh bundle item is idle")
					check(received == selected.equipments, "Bundle is exactly the two displayed definitions")
				&"sell":
					check(not flow.shop.equipment.instances.has(int(selected.uid)) and flow.shop.equipment.instances.size() == before.items.size() - 1, "Sale removes precisely displayed instance")
				&"relic":
					check(selected.new_relic in flow.relic_ids and selected.old_relic not in flow.relic_ids and flow.relic_ids.size() == before.relics.size(), "Relic replaces without duplication")
					check(&"war_banner" in flow.relic_ids and RELICS.QUALITIES.find(RELICS.quality_of(selected.new_relic)) <= RELICS.QUALITIES.find(RELICS.quality_of(selected.old_relic)), "Opening relic and rarity boundary preserved")
				&"leave": check(state(flow) == before, "Leave preserves all assets")
			var after := state(flow)
			check(not flow.choose_event(selected.id, flow.run_id, flow.visit_id) and state(flow) == after, "Repeat cannot pay out")
			check(flow.complete_room(flow.make_result(&"completed")) and state(flow) == after, "Continue pays no second reward")
			sample.shop.gold = 0
			if int(selected.get("cost", 0)) > 0:
				var poor_before := state(sample)
				check(not sample.choose_event(selected.id, sample.run_id, sample.visit_id) and state(sample) == poor_before, "Insufficient gold is atomic")
	return true

func stale_assets() -> bool:
	for event in definitions():
		var flow := fresh()
		check(open_event(flow, event), "Open stale asset fixture")
		for selected: Dictionary in flow._event_choices.proposals:
			if selected.kind == &"reforge":
				flow.shop.owned[0] = {"grade": 0, "tier": 0, "route": ""}
				check(flow.shop.equipment.move(int(selected.uid), 0, 0, flow.shop.owned, flow.shop.equipment.revision), "Equip displayed old item")
				var before := state(flow)
				check(not flow.choose_event(selected.id, flow.run_id, flow.visit_id) and state(flow) == before, "Equipped item cannot be consumed")
				check(not flow._event_choices.unavailable_reason(selected, flow).is_empty(), "Unavailable item has visible reason")
				break
			if selected.kind == &"relic":
				flow.relic_ids.erase(selected.old_relic)
				var before := state(flow)
				check(not flow.choose_event(selected.id, flow.run_id, flow.visit_id) and state(flow) == before, "Missing relic cannot consume gold")
				break
		check(flow.choose_event(&"leave", flow.run_id, flow.visit_id), "Leave remains available after stale asset")
	return true

func eligibility() -> bool:
	var catalog := EquipmentDefinition.load_catalog()
	for id: String in OFFERS.SUPPLY_ATTACK + OFFERS.FORGE_ATTACK:
		var item: EquipmentDefinition = catalog[id]
		check(float(item.stats.get("pa", 0)) > 0 or float(item.stats.get("ma", 0)) > 0, "Attack offer has actual attack stats: " + id)
	for id: String in OFFERS.SUPPLY_DEFENSE + OFFERS.FORGE_DEFENSE:
		var item: EquipmentDefinition = catalog[id]
		check(float(item.stats.get("hp", 0)) > 0, "Defense offer has actual survival stats: " + id)
	for event in definitions():
		var flow := fresh()
		check(OFFERS.is_eligible(event, flow, 6), "Complete fixture eligible")
		flow.shop.equipment.instances.clear()
		flow.relic_ids.assign([&"war_banner"])
		if event.choice_kind in [&"frontline_loadout", &"final_logistics"]:
			check(OFFERS.is_eligible(event, flow, 6), "Supply events need no old asset")
			check(not OFFERS.is_eligible(event, flow, 3), "Supply events start at row four")
			continue
		check(not OFFERS.is_eligible(event, flow, 6), "No usable old assets prevents meaningless event")
		flow.shop.equipment.acquire("G01")
		flow.shop.equipment.acquire("T01")
		flow.shop.equipment.acquire("R11")
		flow.shop.equipment.acquire("R11")
		check(not OFFERS.is_eligible(event, flow, 6), "Growth/quest/restricted gear cannot enable event")
	return true
