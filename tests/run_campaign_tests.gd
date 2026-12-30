extends SceneTree
## Transaction fixtures on three real generated maps. Boss victories are injected,
## not simulated: this suite proves inheritance and flow, never balance or difficulty.
const FIRST := preload("res://data/run/first_act.tres")
const SECOND := preload("res://scripts/run/second_act_content.gd")
const THIRD := preload("res://scripts/run/third_act_content.gd")
const RELICS := preload("res://scripts/relics/relic_catalog.gd")
const OUT := "res://.godot/build-relics-20261214/transactions/"
var checks := 0
var failures := 0
var chapters: Array[Dictionary] = []

func _initialize() -> void:
	call_deferred(&"run")

func run() -> void:
	for test: StringName in [&"campaign_transactions", &"restart_and_stale_callbacks", &"single_act_compatibility"]:
		if call(test) != true: check(false, "%s finished without runtime error" % test)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var report := {"checks": checks, "failures": failures, "chapters": chapters,
		"scope": "Three real factory-generated maps; boss victories are explicitly injected transaction fixtures. Does not establish playable difficulty, battle success or balance."}
	var file := FileAccess.open(OUT + "result.json", FileAccess.WRITE)
	if file != null: file.store_string(JSON.stringify(report, "\t"))
	else: check(false, "Write campaign transaction result")
	print("CAMPAIGN_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func acts() -> Array[ActDefinition]:
	var result: Array[ActDefinition] = [FIRST.duplicate(true), SECOND.create_act(), THIRD.create_act()]
	# Explicit fixture reward values; these are not a balance recommendation.
	result[1].entry_gold = 30
	result[2].entry_gold = 40
	return result

func initial_purchase(flow: RunFlowState) -> bool:
	if not flow.choose_opening_relic(&"war_banner", flow.run_id): return false
	for slot in range(flow.shop.offers.size()):
		var quote := flow.shop.quote(slot)
		if quote.is_empty() or int(quote.grade) != 0: continue
		if not flow.buy_character(slot, flow.shop.revision, flow.run_id): return false
		return true
	return false

func persistent_state(flow: RunFlowState) -> Dictionary:
	return {"owned": flow.shop.owned.duplicate(true), "stock": flow.shop.stock.duplicate(true),
		"equipment": flow.shop.equipment.snapshot(), "layout": flow.player_layout.duplicate(),
		"promotions": flow.player_promotions.duplicate(true), "relics": flow.relic_ids.duplicate(),
		"locks": flow.shop.locked.duplicate(), "equipment_locks": flow.shop.equipment_locked.duplicate()}

func locked_offers(flow: RunFlowState) -> Dictionary:
	var result := {"characters": {}, "equipment": {}}
	for slot: int in flow.shop.locked: result.characters[slot] = flow.shop.offers[slot].duplicate(true)
	for slot: int in flow.shop.equipment_locked: result.equipment[slot] = flow.shop.equipment_offers[slot]
	return result

func map_signature(flow: RunFlowState) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var ids: Array = flow.map.nodes.keys()
	ids.sort()
	for id: StringName in ids:
		var node: RunMapNode = flow.map.nodes[id]
		result.append({"id": id, "type": node.map_type, "children": node.children.duplicate(),
			"encounter": node.encounter.id if node.encounter != null else &"",
			"buffs": node.encounter.battle_buffs.duplicate() if node.encounter != null else []})
	return result

func add_preservation_fixture(flow: RunFlowState) -> void:
	# Earned progress is injected specifically to check that transitions preserve it.
	var uid := flow.shop.equipment.acquire("G01")
	flow.shop.equipment.instances[uid].layers = 2
	flow.shop.equipment.instances[uid].progress = 1
	var owner: int = flow.shop.owned.keys()[0]
	check(flow.move_equipment(uid, owner, 0, flow.shop.equipment.revision, flow.run_id), "Equip progress fixture")
	var quest_uid := flow.shop.equipment.acquire("T01")
	flow.shop.equipment.instances[quest_uid].progress = 3
	flow.relic_ids.append_array(RELICS.run_ids())
	for slot in range(flow.shop.offers.size()):
		if not flow.shop.offers[slot].is_empty():
			check(flow.lock_shop_slot(slot, flow.shop.revision, flow.run_id), "Reserve a character across chapters")
			break
	check(flow.shop.equipment_offers.is_empty() and not flow.lock_equipment_slot(0, flow.shop.revision, flow.run_id), "Campaign has no equipment sales or lockable gear offers")

func boss_fixture(flow: RunFlowState) -> RoomResult:
	# Bypasses the path and injects victory on the map's authored boss. Real-route
	# combat, purchases and UI are covered by the main-line campaign adventure test.
	var boss := flow.map.get_node(flow.map.boss_id)
	check(boss != null and boss.encounter != null, "Generated map has an authored boss")
	if boss == null or boss.encounter == null: return null
	check(flow._open_node(boss), "Open explicitly isolated generated boss fixture")
	if flow.act_index < 2:
		var enemy := flow.current_encounter()
		var buffs := enemy.battle_buffs.duplicate()
		var order := enemy.order.duplicate(true)
		var wallet := flow.shop.gold
		var before := persistent_state(flow)
		check(flow.begin_battle() and flow.await_result(flow.make_result(&"defeat")), "Lose once in each of the first two chapters")
		check(flow.complete_room(flow.get_pending_result()) and flow.phase == &"preparing_battle", "Boss must be fought again")
		check(flow.current_encounter() == enemy and enemy.battle_buffs == buffs and enemy.order == order, "Keep boss, buffs and order")
		check(flow.cleared_act_ids.size() == flow.act_index and flow.shop.gold == wallet and before == persistent_state(flow), "No boss reward or chapter progress on loss")
	check(flow.begin_battle(), "Fixture enters battle phase")
	var result := flow.make_result(&"victory")
	check(flow.await_result(result), "Freeze injected boss victory")
	check(flow.complete_room(result), "Commit injected boss victory")
	return result

func campaign_transactions() -> bool:
	var flow := RunFlowState.new()
	var campaign := acts()
	check(flow.start_campaign(campaign, "campaign-transactions"), "Start three-chapter campaign")
	check(flow.act_index == 0 and flow.campaign_acts.size() == 3 and flow.has_next_act(), "Campaign starts at first chapter")
	check(flow.shop.gold == int(flow.shop.rules.starting_gold), "First opening gold is not doubled")
	check(initial_purchase(flow), "Purchase a real starting C card")
	add_preservation_fixture(flow)
	check(flow.close_shop(flow.shop.revision, flow.run_id), "Close starting shop")
	var run_token := flow.run_id
	var shop_identity := flow.shop.get_instance_id()
	var inventory_identity := flow.shop.equipment.get_instance_id()
	var old_result: RoomResult
	for index in range(3):
		check(flow.hearts == 3 - index, "Hearts carry into every chapter")
		check(flow.act_index == index and flow.act.id == campaign[index].id, "Current chapter matches sequence")
		check(flow.shop.max_offer_grade == index, "Direct supply advances C/B/A with chapter")
		check(flow.map.is_valid() and flow.map.nodes.size() > 0, "Factory chapter generates a valid map")
		check(flow.has_next_act() == (index < 2), "Next chapter availability")
		var asset_state := persistent_state(flow)
		var gold_before := flow.shop.gold
		var before_visit := flow.visit_id
		var expected_reward := flow.act.battle_gold_base + flow.act.battle_gold_per_row * flow.map.get_node(flow.map.boss_id).row + flow.act.boss_gold_bonus
		old_result = boss_fixture(flow)
		if old_result == null: return false
		check(flow.hearts == maxi(1, 2 - index), "Winning a chapter grants no extra hearts")
		check(flow.shop.gold == gold_before + expected_reward, "Boss reward paid exactly once")
		check(flow.visit_id > before_visit and persistent_state(flow) == asset_state, "Boss fixture preserves persistent assets")
		var gold_after := flow.shop.gold
		check(not flow.complete_room(old_result) and flow.shop.gold == gold_after, "Duplicate boss result cannot pay twice")
		check(flow.visit_history[-1].get(&"act_id") == flow.act.id, "History binds visit to chapter")
		chapters.append({"act_id": flow.act.id, "nodes": flow.map.nodes.size(), "boss": flow.current_encounter().id,
			"visit_id": flow.visit_id, "boss_reward": expected_reward, "fixture": true})
		if index == 2:
			check(flow.phase == &"won" and not flow.shop.is_open, "Final boss ends run without a terminal shop")
			check(not flow.advance_act(flow.run_id, flow.act.id), "Cannot advance after final chapter")
			break
		check(flow.phase == &"shopping", "Intermediate boss offers its battle shop")
		check(not flow.advance_act(flow.run_id, flow.act.id), "Cannot skip an open boss shop")
		check(flow.close_shop(flow.shop.revision, flow.run_id) and flow.phase == &"between_acts", "Boss shop closes to chapter transition")
		var outgoing_act := flow.act.id
		var outgoing_visit := flow.visit_id
		var outgoing_history := flow.visit_history.duplicate(true)
		var incoming_gold := flow.shop.gold
		var offers := locked_offers(flow)
		var before_transition := persistent_state(flow)
		flow._used_event_ids.append(&"fixture_seen_event")
		flow._last_event_id = &"fixture_seen_event"
		flow.event_result_text = "Fixture completed event"
		check(not flow.advance_act("previous-run", outgoing_act), "Reject foreign run transition")
		check(not flow.advance_act(run_token, &"previous-act"), "Reject wrong chapter transition")
		check(flow.advance_act(run_token, outgoing_act), "Advance to next authored chapter")
		check(flow.run_id == run_token and flow.visit_id > outgoing_visit, "Cross-chapter run token stable and visit increases")
		check(flow.shop.get_instance_id() == shop_identity and flow.shop.equipment.get_instance_id() == inventory_identity, "Preserve shop and inventory objects")
		check(persistent_state(flow) == before_transition and locked_offers(flow) == offers, "Preserve inventory, stock, promotion, formation and locked products")
		check(flow.shop.gold == incoming_gold + campaign[index + 1].entry_gold, "New chapter gold paid once")
		check(flow.completed_nodes.is_empty() and flow._used_event_ids.is_empty() and flow.event_result_text.is_empty(), "Reset chapter-local progress and event state")
		check(flow.visit_history.slice(0, outgoing_history.size()) == outgoing_history, "Keep all previous chapter history")
		check(not flow.advance_act(run_token, outgoing_act) and flow.shop.gold == incoming_gold + campaign[index + 1].entry_gold, "Repeated transition cannot double entry reward")
		check(not flow.await_result(old_result) and not flow.complete_room(old_result), "Old boss callbacks rejected in new chapter")
		check(flow.phase == &"choosing_relic", "Later chapter presents opening relic choice")
		check(not flow.choose_opening_relic(&"counter_bastion", flow.run_id, outgoing_visit) and flow.phase == &"choosing_relic", "Previous chapter opening callback cannot choose in new chapter")
		check(not flow.choose_opening_relic(&"counter_bastion", flow.run_id), "Later chapter requires visit-bound opening callback")
		check(flow.choose_opening_relic(&"counter_bastion", flow.run_id, flow.visit_id), "Replace or retain opening relic")
		var opening_count := 0
		for id: StringName in flow.relic_ids:
			if id in RELICS.opening_ids(): opening_count += 1
		check(opening_count == 1 and &"counter_bastion" in flow.relic_ids and &"march_drum" in flow.relic_ids, "Opening relic does not stack; run relic survives")
		check(not flow.choose_opening_relic(&"soul_lantern", flow.run_id, flow.visit_id), "Opening choice settles once")
		var context := flow.make_result(&"completed")
		check(context.equipment_snapshot == before_transition.equipment and context.player_promotions == before_transition.promotions and context.relic_ids == flow.relic_ids, "New chapter battle context keeps correct assets")
		check(flow.close_shop(flow.shop.revision, flow.run_id), "Close later chapter entry shop")
		check(int(flow.visit_history[-1].get(&"gold_reward", 0)) == flow.act.entry_gold, "Closing later entry shop preserves its already-paid gold history")
		check(flow.phase == &"choosing" and flow.completed_nodes.size() == 1, "New map starts from its own entry")
	check(flow.cleared_act_ids.size() == 3, "All three chapters recorded as cleared")
	check(flow.restart_run("campaign-transactions") and flow.hearts == 3 and flow.battle_attempt == 1, "Same-seed restart restores three hearts")
	return true

func restart_and_stale_callbacks() -> bool:
	var flow := RunFlowState.new()
	check(flow.start_campaign(acts(), "campaign-restart"), "Restart fixture starts")
	var original_map := map_signature(flow)
	check(initial_purchase(flow), "Restart fixture purchases starter")
	flow.close_shop(flow.shop.revision, flow.run_id)
	var old_result := boss_fixture(flow)
	if old_result == null: return false
	flow.close_shop(flow.shop.revision, flow.run_id)
	check(flow.advance_act(flow.run_id, flow.act.id), "Reach second chapter before restarting")
	var stale_run := flow.run_id
	var stale_act := flow.act.id
	var stale_visit := flow.visit_id
	check(flow.restart_run("campaign-restart"), "Restart entire campaign")
	check(flow.act_index == 0 and flow.act.id == FIRST.id and flow.campaign_acts.size() == 3, "Restart returns to first chapter with sequence intact")
	check(flow.run_id != stale_run and flow.shop.owned.is_empty() and flow.shop.equipment.instances.is_empty() and flow.relic_ids.is_empty(), "Restart clears run assets and token")
	check(flow.visit_history.size() == 1 and flow.visit_id == 1 and flow.cleared_act_ids.is_empty(), "Restart clears history and chapter completion")
	check(flow.shop.stock.size() == RunFlowState.STARTER_ROSTER.characters.size() * 3 * int(flow.shop.rules.copies_per_grade), "Restart restores finite starting stock")
	check(map_signature(flow) == original_map, "Same-seed restart reproduces first map")
	check(not flow.advance_act(stale_run, stale_act), "Old transition callback rejected after restart")
	check(not flow.choose_opening_relic(&"war_banner", stale_run), "Old opening callback rejected after restart")
	check(not flow.choose_event(&"gold", stale_run, stale_visit), "Old event callback rejected after restart")
	check(not flow.complete_room(old_result), "Old battle result rejected after restart")
	return true

func single_act_compatibility() -> bool:
	var flow := RunFlowState.new()
	check(flow.start_run(FIRST, "single-act-compatibility"), "Legacy single-act start still works")
	check(not flow.has_next_act(), "Single act has no next chapter")
	check(initial_purchase(flow), "Single act keeps opening purchase")
	flow.close_shop(flow.shop.revision, flow.run_id)
	if boss_fixture(flow) == null: return false
	check(flow.phase == &"shopping", "Legacy single act retains final battle shop")
	check(flow.close_shop(flow.shop.revision, flow.run_id) and flow.phase == &"won", "Legacy final shop closes to won")
	check(not flow.advance_act(flow.run_id, flow.act.id), "Single act cannot advance")
	return true
