extends SceneTree
## Small integration check: isolated reward transactions, then one actual adventure.
const ACT := preload("res://data/run/first_act.tres")
const SCENE := preload("res://scenes/run/adventure.tscn")
const CATALOG := preload("res://scripts/relics/relic_catalog.gd")
const POLICY := preload("res://scripts/analysis/first_act_strategy_report.gd")
const OUT := "res://.godot/events-20261207/adventure/"
var checks := 0
var failures := 0
var battles := 0
var visual := false
var route: Array[Dictionary] = []
var events: Array[Dictionary] = []

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func run() -> void:
	await process_frame
	root.size = Vector2i(1280, 720)
	visual = "--visual" in OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	create_timer(240).timeout.connect(func() -> void:
		push_error("Content adventure timed out")
		quit(1))
	if reward_transactions() != true: check(false, "Reward checks completed")
	if await adventure() != true: check(false, "Adventure completed")
	var report := {"checks": checks, "failures": failures, "battles": battles, "route": route,
		"events": events,
		"visual": visual, "scope": "One fixed actual-purchase route; default ActionTimer in visual mode. Reward edge cases use explicitly isolated node/result fixtures. Not a balance certification."}
	var file := FileAccess.open(OUT + ("native.json" if visual else "headless.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "\t"))
	print("CONTENT_ADVENTURE_TESTS: %d checks, %d actual battles, %d failures" % [checks, battles, failures])
	quit(1 if failures else 0)

func reward_transactions() -> bool:
	var flow := RunFlowState.new()
	check(flow.start_run(ACT, "relic-transactions"), "Start with opening relic choice")
	check(flow.phase == &"choosing_relic" and flow.opening_relic_choices.size() == 3 and flow.shop.gold == 50, "Three opening choices and existing gold")
	check(not flow.close_shop(flow.shop.revision, flow.run_id), "Cannot bypass opening choice")
	check(not flow.choose_opening_relic(&"war_banner", "stale"), "Reject stale choice")
	check(not flow.choose_opening_relic(&"march_drum", flow.run_id), "Cannot select a run relic at opening")
	check(flow.choose_opening_relic(&"war_banner", flow.run_id), "Opening choice succeeds")
	check(not flow.choose_opening_relic(&"counter_bastion", flow.run_id), "Opening reward once only")
	var copied := flow.make_result(&"completed").copy()
	copied.relic_ids.clear()
	check(flow.relic_ids == [&"war_banner"], "Room snapshots own their arrays")
	# Isolated fixture nodes exercise reward boundaries without pretending to be a played route.
	var expected_rewards: Array[StringName] = []
	for index in range(7):
		var node := RunMapNode.new()
		node.id = StringName("reward_fixture_%d" % index)
		node.row = ACT.treasure_row if index == 0 else 10
		node.map_type = &"treasure" if index == 0 else &"elite"
		if index > 0: node.encounter = ACT.encounter_pool(&"elite", 10)[0]
		flow.map.nodes[node.id] = node
		check(flow._open_node(node), "Open isolated reward fixture")
		var before := flow.shop.gold
		var result := flow.make_result(&"completed")
		if index > 0:
			flow.phase = &"battling"
			result.outcome = &"victory"
			var forged := result.copy()
			forged.relic_ids.append(&"soul_lantern")
			check(not flow.await_result(forged), "Battle cannot grant its own relic")
			check(flow.await_result(result), "Freeze fixture victory")
		check(flow.complete_room(result), "Commit isolated reward")
		var count_after := flow.relic_ids.size()
		var gold_after := flow.shop.gold
		check(gold_after > before, "Existing gold reward preserved")
		check(not flow.complete_room(result) and flow.relic_ids.size() == count_after and flow.shop.gold == gold_after, "Duplicate reward rejected")
		if index < 5:
			check(flow.last_relic_reward != &"" and flow.last_relic_reward not in expected_rewards, "Fresh relic awarded")
			expected_rewards.append(flow.last_relic_reward)
		else:
			check(flow.last_relic_reward == &"" and count_after == 6, "Empty pool retains gold and progression")
	var old_run := flow.run_id
	flow.restart_run("relic-transactions")
	check(flow.relic_ids.is_empty() and flow.phase == &"choosing_relic", "Restart clears inventory and offers choice again")
	check(not flow.choose_opening_relic(&"war_banner", old_run), "Old callback rejected after restart")
	return true

func capture(ui: Control, label: String) -> void:
	if not visual: return
	await process_frame
	await RenderingServer.frame_post_draw
	check(ui.get_viewport().get_texture().get_image().save_png(OUT + label + ".png") == OK, "Save " + label)

func adventure() -> bool:
	var policy := POLICY.new()
	var purchases := {"shops": [], "spending": {"recruitment": 0, "promotion": 0, "replacement": 0, "equipment": 0, "refresh": 0}, "milestones": {"first_above_c": null, "first_promotion": null, "first_s": null, "first_equipment": null, "full_team": null}}
	var ui = SCENE.instantiate()
	ui.campaign_enabled = false
	root.add_child(ui)
	ui.start_new_run("act-one-0")
	await process_frame
	await process_frame
	check(ui.relic_view.visible, "Opening choice is visible in actual scene")
	await capture(ui, "opening")
	var choice: Button = ui.relic_view.find_child("Choose_war_banner", true, false)
	check(choice != null and choice.get_global_rect().end.y <= root.size.y, "Opening choice fits viewport")
	choice.pressed.emit()
	check(ui.flow.phase == &"shopping" and ui.flow.relic_ids == [&"war_banner"] and not ui.relic_view.visible, "UI selection enters real shop")
	var observed_reward := false
	var observed_battle := false
	var observed_inventory := false
	for visit in range(85):
		if ui.flow.phase in [&"won", &"lost", &"error"]: break
		if not observed_inventory and ui.flow.last_relic_reward != &"":
			check(not ui.relic_view.visible, "No mandatory inventory after reward")
			await capture(ui, "relic-reward")
			observed_inventory = true
		match ui.flow.phase:
			&"shopping":
				# Existing buyer consumes actual offers and budget, never injected items or gold.
				policy.consume_shop(ui.flow, "public_threat", 0, purchases)
				ui.shop_view.sync()
				ui.shop_view.leave_shop()
			&"choosing":
				var available: Array[StringName] = ui.flow.get_available_nodes()
				var next := available[0]
				for id in available:
					if ui.flow.inspect_node(id).map_type == &"unknown":
						next = id
						break
				ui.select_node(next)
				ui.confirm_enter()
			&"in_room":
				var event: NeutralEventDefinition = ui.flow.current_event()
				if event != null and event.choice_kind != &"" and ui.flow.event_result_text.is_empty():
					await capture(ui, "route-event-%d" % events.size())
					var choices: Array[Dictionary] = ui.flow.event_choices()
					# Accept a known available offer using actual run assets, with no fixture injection.
					var option: Dictionary = {}
					for candidate: Dictionary in choices:
						if bool(candidate.enabled):
							option = candidate
							break
					# Prefer the known item in the free supply choice to carry it into combat.
					for candidate: Dictionary in choices:
						if bool(candidate.enabled) and candidate.id == &"equipment": option = candidate
					check(not option.is_empty(), "Event has an affordable choice")
					if option.is_empty(): return false
					var button: Button = ui.event_view.find_child("ChooseEvent_" + String(option.id), true, false)
					check(button != null, "Actual event option is presented")
					if button == null: return false
					button.pressed.emit()
					check(not ui.flow.event_result_text.is_empty(), "Actual route event commits")
					events.append({"row": ui.flow.inspect_node(ui.flow.current_node_id).row,
						"event": event.id, "option": option.id, "result": ui.flow.event_result_text})
					await capture(ui, "route-event-result-%d" % events.size())
				var is_treasure: bool = ui.flow.current_room_type() == &"treasure"
				ui.continue_room()
				if is_treasure: observed_reward = true
			&"preparing_battle":
				var battle = ui.battle_view
				check(battle.simulation.relic_runtime.ids == ui.flow.relic_ids, "Battle receives actual owned relics")
				if not observed_battle:
					await capture(ui, "battle-formation")
					observed_battle = true
				battle.start_battle()
				if visual:
					while battle.mode == &"battle": await process_frame
				else:
					battle.get_node("ActionTimer").stop()
					for action in range(5000):
						if battle.mode != &"battle": break
						battle._advance_battle()
				check(battle.mode == &"result", "Real battle terminates")
				battles += 1
				route.append({"row": ui.flow.inspect_node(ui.flow.current_node_id).row,
					"encounter": ui.flow.current_encounter().id, "result": battle.simulation.result,
					"actions": battle.simulation.action_number, "relics": ui.flow.relic_ids.duplicate()})
				battle.return_to_formation()
		await process_frame
	check(ui.flow.phase in [&"won", &"lost"], "Adventure reaches a genuine terminal state")
	check(policy.errors.is_empty(), "All actual purchases succeed")
	check(not events.is_empty(), "Actual route encounters a choice event")
	check(observed_reward and ui.flow.relic_ids.size() >= 2, "Actual route collects a treasure relic")
	await capture(ui, "ending")
	print("CONTENT_ADVENTURE_RESULT: %s, relics=%s" % [ui.flow.phase, ui.flow.relic_ids])
	ui.queue_free()
	await process_frame
	return true
