extends SceneTree

const GUARD := preload("res://data/characters/guard.tres")

class RestrictedFlow:
	extends RunFlowState

	func _is_event_eligible(event: NeutralEventDefinition, _row: int = 0) -> bool:
		return event.id != &"ineligible"


class IneligibleEvent:
	extends NeutralEventDefinition

	func is_eligible(context: Dictionary = {}) -> bool:
		# The qualification hook receives independent history containers.
		context.get(&"completed_nodes", []).clear()
		return false


var _checks: int = 0
var _failures: int = 0


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	var cases: Array[StringName] = [
		&"test_unknown_boundaries", &"test_unknown_growth_and_shop_ban",
		&"test_inspection_and_illegal_moves_are_readonly", &"test_placeholder_sequence",
		&"test_battle_freeze_and_confirmation", &"test_loss_draw_and_error", &"test_clear_unknown_and_boss",
		&"test_unknown_single_commit", &"test_unknown_rollback",
		&"test_event_deduplication_and_eligibility", &"test_unknown_depth_and_content_isolation",
		&"test_restart_and_old_callback", &"test_real_start_and_invalid_config", &"test_result_layout_validation",
	]
	for case: StringName in cases:
		if call(case) != true:
			_failures += 1
			push_error("%s did not finish" % case)
	print("RUN_FLOW_TESTS: %d cases, %d checks, %d failures" % [cases.size(), _checks, _failures])
	quit(1 if _failures > 0 else 0)


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(message)


func _encounter(id: StringName) -> EncounterDefinition:
	var encounter := EncounterDefinition.new()
	encounter.id = id
	encounter.display_name = String(id)
	encounter.enemy_slots = [5]
	encounter.enemy_characters = [GUARD]
	return encounter


func _event(id: StringName) -> NeutralEventDefinition:
	var event := NeutralEventDefinition.new()
	event.id = id
	event.display_name = String(id)
	event.description = "流程占位。"
	return event


func _fixture(types: Array[StringName], restricted: bool = false) -> RunFlowState:
	var flow: RunFlowState = RestrictedFlow.new() if restricted else RunFlowState.new()
	flow.act = ActDefinition.new()
	flow.act.id = &"flow_fixture"
	flow.act.weak_encounters = [_encounter(&"weak_a"), _encounter(&"weak_b")]
	flow.act.regular_encounters = [_encounter(&"regular_a"), _encounter(&"regular_b")]
	flow.act.elite_encounters = [_encounter(&"elite_a")]
	flow.act.boss_encounters = [_encounter(&"boss_a")]
	flow.act.events = [_event(&"event_a"), _event(&"event_b")]
	flow.map = ActMap.new()
	flow.root_seed = "flow-fixture"
	flow.run_id = "fixture-run"
	flow._unknown_rng = RunRandom.create_rng(flow.root_seed, flow.act.id, &"unknown")
	flow._events_rng = RunRandom.create_rng(flow.root_seed, flow.act.id, &"events")
	var all_types: Array[StringName] = [&"ancient"]
	all_types.append_array(types)
	for index: int in range(all_types.size()):
		var node := RunMapNode.new()
		node.id = &"entry" if index == 0 else StringName("n%d" % index)
		node.row = index
		node.column = 3
		node.map_type = all_types[index]
		if index > 0:
			node.parents.append(&"entry" if index == 1 else StringName("n%d" % (index - 1)))
		if index + 1 < all_types.size():
			node.children.append(StringName("n%d" % (index + 1)))
		if node.map_type in [&"monster", &"elite", &"boss"]:
			node.encounter = flow.act.encounter_pool(node.map_type, node.row)[0]
		flow.map.nodes[node.id] = node
	flow._open_node(flow.map.get_node(&"entry"))
	return flow


func _continue_room(flow: RunFlowState) -> bool:
	return flow.complete_room(flow.make_result(&"completed"))


func _force_next_roll(flow: RunFlowState, lower: float, upper: float) -> void:
	for seed: int in range(100000):
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		var roll: float = rng.randf()
		if roll >= lower and roll < upper:
			rng.seed = seed
			flow._unknown_rng.state = rng.state
			return
	check(false, "Could not construct random draw fixture")


func test_unknown_boundaries() -> bool:
	var odds: Dictionary = RunFlowState.BASE_UNKNOWN_ODDS.duplicate()
	var treasure_end: float = 0.1 + 0.02
	var shop_end: float = treasure_end + 0.03
	for fixture: Array in [[0.0, &"monster"], [0.09999, &"monster"], [0.1, &"treasure"],
		[treasure_end, &"shop"], [shop_end, &"event"], [0.99999, &"event"]]:
		check(RunFlowState.unknown_type_for_roll(fixture[0], odds) == fixture[1], "Question boundary %s" % str(fixture))
	check(RunFlowState.unknown_type_for_roll(treasure_end, odds, false) == &"event", "Banned shop mass remains event")
	check(RunFlowState.unknown_type_for_roll(0.9, {&"monster": 0.8, &"treasure": 0.5, &"shop": 0.3}) == &"treasure",
		"Odds exceeding one use cumulative truncation, without normalization")
	return true


func test_unknown_growth_and_shop_ban() -> bool:
	var odds := RunFlowState.updated_unknown_odds(RunFlowState.BASE_UNKNOWN_ODDS, &"event")
	check(is_equal_approx(odds[&"monster"], 0.2) and is_equal_approx(odds[&"treasure"], 0.04)
		and is_equal_approx(odds[&"shop"], 0.06), "Event increases all legal odds")
	odds = RunFlowState.updated_unknown_odds(odds, &"monster")
	check(is_equal_approx(odds[&"monster"], 0.1) and is_equal_approx(odds[&"treasure"], 0.06)
		and is_equal_approx(odds[&"shop"], 0.09), "Hit resets only its own odds")
	var held: float = odds[&"shop"]
	odds = RunFlowState.updated_unknown_odds(odds, &"event", false)
	check(is_equal_approx(odds[&"shop"], held), "Disabled shop probability is held")
	var flow := _fixture([&"shop", &"unknown"])
	_continue_room(flow)
	flow.enter_node(&"n1")
	_continue_room(flow)
	_force_next_roll(flow, 0.12, 0.15)
	check(flow.enter_node(&"n2") and flow.current_room_type() == &"event", "Previous actual shop disables question shop")
	check(is_equal_approx(flow.unknown_odds[&"shop"], 0.03), "Question commit holds banned shop odds")
	return true


func test_inspection_and_illegal_moves_are_readonly() -> bool:
	var flow := _fixture([&"unknown", &"monster"])
	var before_unknown: int = flow._unknown_rng.state
	var before_events: int = flow._events_rng.state
	var before_odds: Dictionary = flow.unknown_odds.duplicate()
	for repetition: int in range(20):
		check(flow.inspect_node(&"n1").resolved_type == &"", "Unentered question stays hidden")
		check(not flow.enter_node(&"n1"), "Active chapter entry locks movement")
	check(flow._unknown_rng.state == before_unknown and flow._events_rng.state == before_events
		and flow.unknown_odds == before_odds, "Inspection and illegal enter preserve RNG and odds")
	check(flow.visit_history.size() == 1 and flow.visit_id == 1, "No extra visits from inspection")
	check(_continue_room(flow), "Chapter entry can complete")
	check(flow.get_available_nodes() == [&"n1"], "Only direct successor is available")
	check(not flow.enter_node(&"n2") and not flow.enter_node(&"entry") and not flow.enter_node(&"missing"), "Jump, history and invalid IDs rejected")
	check(flow.get_available_nodes() == [&"n1"], "Illegal enters do not move cursor")
	check(not flow.await_result(flow.make_result(&"victory")), "Cannot receive battle result outside battle")
	return true


func test_placeholder_sequence() -> bool:
	var flow := _fixture([&"shop", &"treasure", &"rest_site"])
	check(flow.current_room_type() == &"event" and flow.current_event().id == &"chapter_entry", "Ancient entry resolves to chapter event")
	var layout: Dictionary = flow.player_layout.duplicate()
	for index: int in range(4):
		check(flow.phase == &"in_room" and not flow.begin_battle(), "Placeholder permits Continue only")
		var result := flow.make_result(&"completed")
		check(flow.complete_room(result), "Placeholder completes")
		check(not flow.complete_room(result), "Repeated Continue rejected")
		check(flow.player_layout == layout, "Placeholder leaves player formation unchanged")
		if index < 3:
			check(flow.enter_node(StringName("n%d" % (index + 1))), "Next placeholder opens")
	check(flow.completed_nodes.size() == 4 and flow.visit_history.size() == 4, "Entry and placeholders complete once")
	check(flow.last_completed_type == &"rest_site", "Track actual completed room type")
	return true


func test_battle_freeze_and_confirmation() -> bool:
	var flow := _fixture([&"monster", &"boss"])
	_continue_room(flow)
	check(flow.enter_node(&"n1") and flow.phase == &"preparing_battle", "Known combat opens preparation")
	check(flow.current_encounter() == flow.map.get_node(&"n1").encounter, "Published encounter is actual combat input")
	check(not flow.complete_room(flow.make_result(&"victory")), "Preparation cannot complete directly")
	check(flow.begin_battle() and not flow.begin_battle(), "Start accepted once")
	check(not flow.complete_room(flow.make_result(&"victory")), "Unfinished combat cannot complete")
	var result := flow.make_result(&"victory")
	result.player_layout = {2: 5, 4: 1, 5: 3, 6: 4, 8: 6}
	check(flow.await_result(result), "Battle result freezes")
	check(not flow.await_result(result), "Repeated battle notification rejected")
	result.outcome = &"defeat"
	check(not flow.complete_room(result) and flow.phase == &"awaiting_result", "Frozen outcome cannot be replaced")
	var pending := flow.get_pending_result()
	pending.player_layout[2] = 0
	check(flow.get_pending_result().player_layout[2] == 5, "Pending result is defensive copy")
	var frozen := flow.get_pending_result()
	check(flow.complete_room(frozen) and flow.phase == &"choosing", "Victory advances after confirmation")
	check(flow.player_layout[2] == 5 and not flow.complete_room(frozen), "Final formation is kept and duplicate rejected")
	check(flow.enter_node(&"n2") and flow.begin_battle(), "Boss can start")
	check(not flow.await_result(frozen), "Previous visit callback cannot finish current battle")
	var invalid := flow.make_result(&"completed")
	check(not flow.await_result(invalid), "Battle accepts battle outcomes only")
	check(flow.await_result(flow.make_result(&"victory")) and flow.complete_room(flow.get_pending_result()), "Boss result confirmed")
	check(flow.phase == &"won" and flow.get_available_nodes().is_empty(), "Boss victory finishes chapter")
	check(not flow.enter_node(&"n1"), "Won run cannot revisit")
	return true


func test_loss_draw_and_error() -> bool:
	for outcome: StringName in [&"defeat", &"draw", &"error"]:
		var flow := _fixture([&"monster", &"elite", &"boss"])
		_continue_room(flow)
		check(flow.hearts == 3, "Three hearts at the start")
		var previous: RoomResult
		var rolls := []
		for attempt in range(1, 4):
			var id := StringName("n%d" % attempt)
			check(flow.enter_node(id), "Move forward to a new battle")
			var roll := flow.battle_seed()
			check(roll not in rolls and roll == flow.battle_seed(), "One stable combat seed per attempt")
			rolls.append(roll)
			check(flow.begin_battle(), "Battle can start")
			if previous != null:
				check(not flow.await_result(previous), "Late signal from a lost attempt cannot freeze the new one")
			var result := flow.make_result(outcome, "diagnostic fixture" if outcome == &"error" else "")
			check(flow.await_result(result) and flow.phase == &"awaiting_result", "Result awaits confirmation")
			var forged := result.copy()
			forged.outcome = &"victory"
			check(not flow.complete_room(forged) and flow.hearts == 4 - attempt, "Preview and forged results cost nothing")
			check(flow.complete_room(result) and not flow.complete_room(result), "Confirm once")
			if outcome == &"error":
				check(flow.completed_nodes == [&"entry"] and not flow.enter_node(&"n2"), "Diagnostic never advances")
				check(flow.phase == &"error" and flow.hearts == 3 and flow.last_error == "diagnostic fixture", "Error preserves hearts and diagnostics")
				break
			check(flow.hearts == 3 - attempt and flow.get_pending_result() == null, "Only confirmed loss spends one heart")
			check(flow.phase == (&"lost" if attempt == 3 else &"choosing"), "Only last heart ends run")
			check(flow.completed_nodes.count(id)==1 and not flow.enter_node(id), "No return to the failed battle")
			check(flow.visit_history.size()==attempt+1 and flow.visit_history[-1].completed, "One visit per stop")
			previous = result
		check(not flow.begin_battle() and not flow.can_reopen_shop(), "No retry or shop after terminal outcome")
	return true


func test_clear_unknown_and_boss() -> bool:
	var flow := _fixture([&"unknown", &"boss"])
	_continue_room(flow)
	_force_next_roll(flow, 0.0, 0.1)
	for id: StringName in [&"n1", &"n2"]:
		check(flow.enter_node(id) and flow.begin_battle(), "Start revealed fight")
		var enemy := flow.current_encounter()
		var odds := flow.unknown_odds.duplicate()
		var state := flow._unknown_rng.state
		var token := flow.visit_id
		check(flow.await_result(flow.make_result(&"defeat")) and flow.complete_room(flow.get_pending_result()), "Clear with one heart spent")
		check(flow.current_node_id == id and flow.current_encounter() == enemy and flow.visit_id == token, "No extra visit is issued")
		check(flow._unknown_rng.state == state and flow.unknown_odds == odds, "Never resolve a question twice")
		check(flow.visit_history[-1].completed and flow.visit_history[-1].outcome == &"defeat", "Record the battle loss and room clear")
		check(not flow.begin_battle(), "Cannot retry a cleared battle")
		check(flow.completed_nodes.count(id) == 1 and flow.hearts == (2 if id == &"n1" else 1), "Only one completion, victory never heals")
	check(flow.phase == &"won" and flow.hearts == 1, "Boss defeat leaving a heart clears the chapter")
	return true


func test_unknown_single_commit() -> bool:
	for fixture: Array in [[0.0, 0.1, &"monster"], [0.1, 0.12, &"treasure"], [0.12, 0.15, &"shop"], [0.15, 1.0, &"event"]]:
		var flow := _fixture([&"unknown", &"monster"])
		_continue_room(flow)
		_force_next_roll(flow, fixture[0], fixture[1])
		var known: EncounterDefinition = flow.inspect_node(&"n2").encounter
		check(flow.enter_node(&"n1") and flow.current_room_type() == fixture[2], "Question resolves intended actual room")
		check(flow.inspect_node(&"n1").map_type == &"unknown", "Original question identity retained")
		var rng_after: int = flow._unknown_rng.state
		var odds_after: Dictionary = flow.unknown_odds.duplicate()
		for repetition: int in range(4):
			check(not flow.enter_node(&"n1"), "Question repeated enter rejected")
			flow.inspect_node(&"n1")
		check(flow._unknown_rng.state == rng_after and flow.unknown_odds == odds_after, "Question odds and random advance exactly once")
		check(flow.visit_history.size() == 2 and flow.visit_history[-1][&"map_type"] == &"unknown", "Question visit committed once")
		check(flow.inspect_node(&"n2").encounter == known, "Question does not alter published enemies")
	return true


func test_unknown_rollback() -> bool:
	for kind: StringName in [&"event", &"monster"]:
		var flow := _fixture([&"unknown"])
		_continue_room(flow)
		if kind == &"event":
			flow.act.events = []
			_force_next_roll(flow, 0.15, 1.0)
		else:
			flow.act.weak_encounters = []
			_force_next_roll(flow, 0.0, 0.1)
		var odds_before: Dictionary = flow.unknown_odds.duplicate()
		var random_before: int = flow._unknown_rng.state
		var event_before: int = flow._events_rng.state
		check(not flow.enter_node(&"n1") and flow.phase == &"error", "Missing content enters diagnostic state")
		check(flow._unknown_rng.state == random_before and flow._events_rng.state == event_before
			and flow.unknown_odds == odds_before, "Failed question resolution rolls back all random and odds state")
		check(flow.visit_id == 1 and flow.visit_history.size() == 1 and flow.current_node_id == &"entry", "Failed transaction does not publish visit")
		check(flow.inspect_node(&"n1").resolved_type == &"" and not flow.last_error.is_empty(), "Failed question remains unresolved with diagnostic")
	return true


func test_event_deduplication_and_eligibility() -> bool:
	var flow := _fixture([&"unknown", &"unknown", &"unknown"])
	_continue_room(flow)
	var observed: Array[StringName] = []
	for index: int in range(1, 4):
		# Keep this fixture inside the event interval while testing the event stream independently.
		flow.unknown_odds = RunFlowState.BASE_UNKNOWN_ODDS.duplicate()
		_force_next_roll(flow, 0.15, 1.0)
		check(flow.enter_node(StringName("n%d" % index)), "Event question opens")
		observed.append(flow.current_event().id)
		_continue_room(flow)
	check(observed[0] != observed[1], "Unvisited eligible events precede repeats")
	check(observed[1] != observed[2] and observed[0] == observed[2], "Exhausted pool allows repeat and avoids most recent event")
	var restricted := _fixture([&"unknown"], true)
	restricted.act.events = [_event(&"ineligible")]
	_continue_room(restricted)
	_force_next_roll(restricted, 0.15, 1.0)
	check(not restricted.enter_node(&"n1") and restricted.phase == &"error", "No eligible event returns diagnostic")
	var resource_filtered := _fixture([&"unknown"])
	var event := IneligibleEvent.new()
	event.id = &"resource_ineligible"
	event.display_name = "不合格事件"
	resource_filtered.act.events = [event]
	_continue_room(resource_filtered)
	_force_next_roll(resource_filtered, 0.15, 1.0)
	check(not resource_filtered.enter_node(&"n1") and resource_filtered.phase == &"error", "Event resource qualification hook is respected")
	check(resource_filtered.completed_nodes == [&"entry"], "Resource qualification cannot mutate run history through context")
	return true


func test_unknown_depth_and_content_isolation() -> bool:
	var first := _fixture([&"unknown", &"shop", &"rest_site", &"unknown"])
	var second := _fixture([&"unknown", &"shop", &"rest_site", &"unknown"])
	for flow: RunFlowState in [first, second]:
		_continue_room(flow)
		_force_next_roll(flow, 0.0, 0.1)
		flow.enter_node(&"n1")
	check(String(first.current_encounter().id).begins_with("weak"), "Early question combat uses weak pool")
	check(first.current_encounter().id == second.current_encounter().id, "Node content stream is reproducible")
	first.begin_battle()
	first.await_result(first.make_result(&"victory"))
	first.complete_room(first.get_pending_result())
	first.enter_node(&"n2")
	_continue_room(first)
	first.enter_node(&"n3")
	_continue_room(first)
	_force_next_roll(first, 0.0, 0.1)
	first.enter_node(&"n4")
	check(String(first.current_encounter().id).begins_with("regular"), "Later question combat uses regular pool by depth")
	check(first.battle_seed() == RunRandom.create_rng(first.root_seed, first.act.id, &"battle", &"n4").seed,
		"Battle seed is node-specific and independently derived")
	return true


func test_restart_and_old_callback() -> bool:
	var act: ActDefinition = load("res://data/run/prototype_act.tres")
	var flow := RunFlowState.new()
	check(flow.start_run(act, "flow-restart"), "Real start succeeds")
	var old_run: String = flow.run_id
	var delayed := flow.make_result(&"completed")
	flow.player_layout[2] = 6
	flow.unknown_odds[&"monster"] = 0.9
	var old_map: ActMap = flow.map
	check(flow.restart_run("flow-restart"), "Same-seed restart succeeds")
	check(flow.run_id != old_run and flow.root_seed == "flow-restart", "Restart has fresh identity and preserved explicit seed")
	check(not flow.complete_room(delayed) and flow.phase == &"shopping", "Old-run callbacks are rejected")
	check(flow.player_layout.is_empty() and flow.unknown_odds == RunFlowState.BASE_UNKNOWN_ODDS,
		"Restart resets formation and question history")
	check(flow.completed_nodes.is_empty() and flow.visit_history.size() == 1 and flow.visit_id == 1, "Restart starts fresh entry visit")
	check(flow.map != old_map and flow.map.nodes.size() == old_map.nodes.size(), "Restart creates a new reproducible map")
	for node_id: StringName in flow.map.nodes:
		var a: RunMapNode = flow.map.get_node(node_id)
		var b: RunMapNode = old_map.get_node(node_id)
		check(a.map_type == b.map_type and a.children == b.children
			and (a.encounter.id if a.encounter != null else &"") == (b.encounter.id if b.encounter != null else &""),
			"Same seed preserves known map and enemy content")
	check(flow.restart_run() and flow.root_seed != "flow-restart", "Omitted seed creates a new root seed")
	return true


func test_real_start_and_invalid_config() -> bool:
	var flow := RunFlowState.new()
	check(not flow.start_run(null, "invalid") and flow.phase == &"error", "Null act fails with diagnostic")
	var act: ActDefinition = load("res://data/run/prototype_act.tres")
	check(not flow.start_run(act, "a\nb") and flow.phase == &"error", "Line breaks in seed rejected")
	check(flow.start_run(act, "Case Sensitive Seed"), "Explicit seed accepted without normalization")
	check(flow.root_seed == "Case Sensitive Seed" and flow.phase == &"shopping" and flow.current_node_id == flow.map.entry_id,
		"Start auto-enters chapter entry")
	check(flow.get_available_nodes().is_empty(), "Chapter entry must complete before route opens")
	return true


func test_result_layout_validation() -> bool:
	var flow := _fixture([&"monster"])
	check(flow.is_player_layout_valid({}) and not flow.is_player_layout_valid({}, false), "Empty result layout optionally preserves current formation")
	check(flow.is_player_layout_valid({2: 6}) and flow.is_player_layout_valid(RunFlowState.INITIAL_PLAYER_LAYOUT), "Legal bench selections and initial five validate")
	var malformed_layouts: Array[Dictionary] = [
		{1: 0}, {"2": 0}, {2: 0.0}, {2: -1}, {2: RunFlowState.STARTER_ROSTER.characters.size()},
		{2: 1, 4: 1}, {2: 0, 4: 1, 5: 2, 6: 3, 8: 4, 9: 5},
	]
	for layout: Dictionary in malformed_layouts:
		check(not flow.is_player_layout_valid(layout), "Malformed formation rejected: %s" % str(layout))
		var result := flow.make_result(&"completed")
		result.player_layout = layout
		check(not flow.complete_room(result) and flow.phase == &"in_room", "Malformed placeholder result cannot alter formation or phase")
	check(flow.player_layout == RunFlowState.INITIAL_PLAYER_LAYOUT and flow.visit_history.size() == 1,
		"Invalid room submissions leave state unchanged")
	_continue_room(flow)
	flow.enter_node(&"n1")
	flow.begin_battle()
	var random_state: int = flow._unknown_rng.state
	for layout: Dictionary in malformed_layouts:
		var result := flow.make_result(&"victory")
		result.player_layout = layout
		check(not flow.await_result(result) and flow.phase == &"battling" and flow.get_pending_result() == null,
			"Malformed battle callback cannot freeze or lock result state")
	check(flow.player_layout == RunFlowState.INITIAL_PLAYER_LAYOUT and flow._unknown_rng.state == random_state,
		"Invalid battle result leaves formation and random state unchanged")
	var valid := flow.make_result(&"victory")
	valid.player_layout = {}
	check(flow.await_result(valid) and flow.complete_room(valid), "Empty battle result layout preserves existing formation")
	check(flow.player_layout == RunFlowState.INITIAL_PLAYER_LAYOUT, "Optional empty layout makes no player changes")
	return true
