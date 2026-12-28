extends SceneTree

const ACT := preload("res://data/run/first_act.tres")
const SCENE := preload("res://scenes/run/adventure.tscn")
var checks := 0
var failures := 0
var battles := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func run() -> void:
	await process_frame
	create_timer(180).timeout.connect(func() -> void: quit(1))
	for test: String in ["maps", "rewards_and_boundaries", "full_runs", "layouts"]:
		if await call(test) != true:
			failures += 1
			push_error("Test did not finish: " + test)
	print("FIRST_ACT_TESTS: 4 cases, %d checks, %d actual battles, %d failures" % [checks, battles, failures])
	quit(1 if failures else 0)

func maps() -> bool:
	for seed_index in range(100):
		var map := ActMapGenerator.generate(ACT, "act-map-%d" % seed_index)
		check(map.is_valid(), "First act map valid %d: %s" % [seed_index, map.errors])
		var branches := 0
		for node: RunMapNode in map.nodes.values():
			if node.children.size() > 1: branches += 1
			check(node.map_type not in [&"rest_site", &"shop"], "No rest or standalone shop")
			if node.row == ACT.rows: check(node.map_type == &"monster", "Last ordinary layer remains playable")
			if node.encounter != null: check(node.encounter.hp_multiplier > 0, "Scaled encounter valid")
		check(branches > 0, "Branch choices retained")
	return true

func rewards_and_boundaries() -> bool:
	var flow := RunFlowState.new()
	check(flow.start_run(ACT, "reward-check"), "Start first act")
	check(flow.choose_opening_relic(&"war_banner", flow.run_id), "Choose mandatory opening relic")
	check(flow.shop.gold == 50 and flow.shop.stock.size() == 102, "Actual opening budget and deck")
	# Visit the map through normal edges. Result fixtures isolate exactly-once transaction rules.
	buy_shop(flow)
	check(flow.close_shop(flow.shop.revision, flow.run_id), "Opening complete")
	var saved: RoomResult
	var visited := 0
	while flow.phase == &"choosing" and visited < 17:
		visited += 1
		check(flow.enter_node(flow.get_available_nodes()[0]), "Enter legal successor")
		choose_free_event(flow)
		var before := flow.shop.gold
		var expected := flow.room_gold_reward()
		var result := flow.make_result(&"completed")
		if flow.current_room_type() in RunFlowState.COMBAT_TYPES:
			check(flow.begin_battle(), "Begin fixture battle")
			result.outcome = &"victory"
			check(flow.await_result(result), "Freeze fixture result")
			check(flow.shop.gold == before, "No income before confirmation")
			expected = ACT.battle_gold_base + ACT.battle_gold_per_row * flow.inspect_node(flow.current_node_id).row
			if flow.current_room_type() == &"elite": expected += ACT.elite_gold_bonus
			if flow.current_room_type() == &"boss": expected += ACT.boss_gold_bonus
		check(flow.complete_room(result), "Confirm room")
		check(flow.shop.gold == before + expected, "Correct room income")
		check(not flow.complete_room(result) and flow.shop.gold == before + expected, "Duplicate confirmation never pays twice")
		saved = result
		if flow.phase == &"shopping": check(flow.close_shop(flow.shop.revision, flow.run_id), "Leave postfight shop")
	check(flow.phase == &"won" and flow.completed_nodes.size() == 17, "All layers and boss completed")
	check(flow.get_available_nodes().is_empty(), "Won is terminal")
	flow.restart_run("reward-check")
	check(not flow.complete_room(saved) and flow.shop.gold == 50 and flow.shop.owned.is_empty(), "Restart clears growth and rejects old result")
	# Force unknown roll into old shop interval; disabled shops resolve as events.
	var node := RunMapNode.new()
	node.id = &"unknown_test"
	node.map_type = &"unknown"
	node.row = 5
	for seed_value in range(10000):
		flow._unknown_rng.seed = seed_value
		var state := flow._unknown_rng.state
		var roll := flow._unknown_rng.randf()
		if roll >= 0.12 and roll < 0.15:
			flow._unknown_rng.state = state
			break
	var resolved := flow._resolve_room(node)
	check(resolved.get(&"type") == &"event", "Unknown rooms cannot revive removed shops")
	check(ACT.boss_encounters[0].hp_multiplier == 1.0, "Shared enemy templates remain unchanged")
	return true

func buy_shop(flow: RunFlowState) -> void:
	# Deterministic player policy: buy from actual offers, no injected cards or money.
	var steps := 0
	while steps < 12:
		steps += 1
		var best := -1
		var best_score := -1000
		for slot in range(flow.shop.offers.size()):
			var quote := flow.shop.quote(slot)
			if quote.is_empty() or int(quote.price) > flow.shop.gold: continue
			var index := int(quote.index)
			var existing := flow.shop.owned.has(index)
			var medium := RunFlowState.STARTER_ROSTER.characters[index].profession == CharacterDefinition.Profession.SPIRIT_MEDIUM
			var has_medium := false
			for owned_index: int in flow.shop.owned:
				if RunFlowState.STARTER_ROSTER.characters[owned_index].profession == CharacterDefinition.Profession.SPIRIT_MEDIUM: has_medium = true
			if not existing and (flow.shop.owned.size() >= 5 or (medium and has_medium)): continue
			var score := 20 + int(quote.target_grade) * 10 if existing else 60 - int(quote.price)
			if score > best_score:
				best = slot
				best_score = score
		if best >= 0:
			var quote := flow.shop.quote(best)
			check(flow.buy_character(best, flow.shop.revision, flow.run_id, &"A" if quote.needs_route else &""), "Buy real offer")
		elif flow.shop.refresh_count < 2 and flow.shop.gold >= 16 + flow.shop.refresh_cost():
			if not flow.refresh_shop(flow.shop.revision, flow.run_id): break
		else: break

func full_runs() -> bool:
	for seed_index in range(3):
		var ui = SCENE.instantiate()
		ui.campaign_enabled = false # This runner isolates the first act; campaign coverage has its own runner.
		root.add_child(ui)
		ui.start_new_run("act-one-%d" % seed_index)
		var opening: Button = ui.relic_view.find_child("Choose_war_banner",true,false)
		check(opening != null, "Mandatory opening relic is displayed")
		if opening != null: opening.pressed.emit()
		var visits := 0
		while visits < 80 and ui.flow.phase not in [&"won", &"lost", &"error"]:
			visits += 1
			if ui.flow.phase == &"shopping":
				buy_shop(ui.flow)
				ui.shop_view.sync()
				ui.shop_view.leave_shop()
			elif ui.flow.phase == &"choosing":
				var choices: Array = ui.flow.get_available_nodes()
				ui.select_node(choices[seed_index % choices.size()])
				ui.confirm_enter()
			elif ui.flow.phase == &"in_room":
				check("占位" not in ui.get_node("%RoomText").text, "First act room has actual reward")
				choose_free_event(ui.flow)
				ui._sync()
				ui.continue_room()
			elif ui.flow.phase == &"preparing_battle":
				var battle = ui.battle_view
				var wallet_before: int = ui.flow.shop.gold
				for unit: BattleUnit in battle.simulation.units:
					check(unit.current_hp == unit.get_stats().max_hp, "Each fight starts at full health")
				battle.start_battle()
				battle.get_node("ActionTimer").stop()
				var actions := 0
				while battle.mode == &"battle" and actions < 5000:
					battle._advance_battle()
					actions += 1
				battles += 1
				check(actions < 5000 and battle.mode == &"result", "Real battle terminates")
				print("ACT1_FIGHT: seed=%d row=%d result=%s actions=%d gold=%d" % [seed_index, ui.flow.inspect_node(ui.flow.current_node_id).row, battle.simulation.result, actions, ui.flow.shop.gold])
				battle.return_to_formation()
				if ui.flow.phase == &"lost":
					check(ui.flow.shop.gold == wallet_before and not ui.flow.shop.is_open, "Defeat preserves wallet and grants neither gold nor shop")
			await process_frame
		# Flow correctness is independent of whether a fixed greedy policy wins new exams.
		check(ui.flow.phase in [&"won", &"lost"], "Expected genuine terminal result for seed %d (phase %s)" % [seed_index, ui.flow.phase])
		if ui.flow.phase == &"won":
			check(ui.flow.act.id == &"first_act" and not ui.campaign_enabled, "Single-act runner stops at first-act boundary")
		check(ui.flow.get_available_nodes().is_empty(), "Terminal run cannot advance")
		print("ACT1_SUMMARY: seed=%d %s" % [seed_index, ui.flow.summary_text().replace("\n", " | ")])
		ui.queue_free()
		await process_frame
	return true

func layouts() -> bool:
	var ui = SCENE.instantiate()
	root.add_child(ui)
	for viewport_size: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = viewport_size
		await process_frame
		await process_frame
		check(ui.shop_view.get_global_rect().end.x <= float(viewport_size.x) + 1, "Shop fits viewport width")
		check(ui.shop_view._leave.get_global_rect().end.y <= float(viewport_size.y) + 1, "Continue remains inside viewport")
	ui.queue_free()
	await process_frame
	return true

# Resolve current choice events before room confirmation; rewards commit at selection time.
func choose_free_event(flow: RunFlowState) -> void:
	var choices := flow.event_choices()
	if choices.is_empty(): return
	for id: StringName in [&"leave",&"delivery",&"gold",&"equipment"]:
		for option: Dictionary in choices:
			if option.id == id and option.enabled:
				check(flow.choose_event(id,flow.run_id,flow.visit_id), "Choose existing free event option")
				var gold_after := flow.shop.gold
				check(not flow.choose_event(id,flow.run_id,flow.visit_id) and flow.shop.gold == gold_after, "Event reward cannot repeat")
				return
	check(false, "Event has a free way to continue")
