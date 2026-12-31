extends SceneTree
## One real-purchase campaign attempt. No gold, recruits, equipment or victories are injected.
const ACT := preload("res://data/run/first_act.tres")
const SCENE := preload("res://scenes/run/adventure.tscn")
const CATALOG := preload("res://scripts/relics/relic_catalog.gd")
const POLICY := preload("res://scripts/analysis/first_act_strategy_report.gd")
const OUT := "res://.godot/supply-choices-20261218/adventure/"
var checks := 0
var failures := 0
var builds := preload("res://tests/expedition_route.gd").new()
var use_workshop := "--use-workshop" in OS.get_cmdline_user_args()
var battles := 0
var visual := false
var route: Array[Dictionary] = []
var events: Array[Dictionary] = []
var final_state: Dictionary = {}
var chapter_relics: Dictionary = {}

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
	create_timer(600).timeout.connect(func() -> void:
		push_error("Content adventure timed out")
		quit(1))
	if await adventure() != true: check(false, "Adventure completed")
	var report := {"checks": checks, "failures": failures, "battles": battles, "route": route,
		"third_act_reached": final_state.get("third_act_reached", false),
		"events": events, "chapter_relics": chapter_relics,
		"final": final_state,
		"visual": visual, "scope": "One actual-purchase campaign route. Native rendering uses fast battle stepping with --fast-battles, otherwise default ActionTimer. No asset or victory injection. No difficulty or balance certification."}
	var file := FileAccess.open(OUT + ("hunt.json" if "--hunt" in OS.get_cmdline_user_args() else "workshop.json" if use_workshop else "native.json" if visual else "headless.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "\t"))
	print("CAMPAIGN_ADVENTURE_TESTS: %d checks, %d actual battles, %d failures" % [checks, battles, failures])
	quit(1 if failures else 0)

func capture(ui: Control, label: String) -> void:
	if not visual: return
	await process_frame
	await RenderingServer.frame_post_draw
	check(ui.get_viewport().get_texture().get_image().save_png(OUT + label + ".png") == OK, "Save " + label)

func adventure() -> bool:
	var policy := POLICY.new()
	var purchases := {"shops": [], "spending": {"recruitment": 0, "promotion": 0, "replacement": 0, "equipment": 0, "refresh": 0}, "milestones": {"first_above_c": null, "first_promotion": null, "first_s": null, "first_equipment": null, "full_team": null}}
	var ui = SCENE.instantiate()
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
	for visit in range(250):
		chapter_relics[String(ui.flow.act.id)] = {"count": ui.flow.relic_ids.size(), "ids": ui.flow.relic_ids.duplicate()}
		if ui.flow.phase in [&"won", &"lost", &"error"]: break
		if ui.flow.phase == &"choosing_relic":
			var keep: Button = ui.relic_view.find_child("Choose_counter_bastion", true, false)
			check(keep != null, "Later opening choice is visible")
			if keep == null: return false
			await capture(ui, "act-%d-opening" % ui.flow.act_index)
			keep.pressed.emit()
		if not observed_inventory and ui.flow.last_relic_reward != &"":
			check(not ui.relic_view.visible, "No mandatory inventory after reward")
			await capture(ui, "relic-reward")
			observed_inventory = true
		match ui.flow.phase:
			&"imprinting":
				var target: Array = ui.flow.workshop.pending_targets.front()
				var button := ui.imprint_view.find_child("Imprint_%d_%s"%target,true,false) as Button
				check(button != null and not button.disabled, "An eligible skill is offered")
				button.pressed.emit()
				ui.imprint_view._confirm.pressed.emit()
				check(ui.flow.phase in [&"shopping",&"in_room"], "Return to the exact reward source")
			&"between_acts":
				await capture(ui, "act-%d-complete" % ui.flow.act_index)
				var previous: int = ui.flow.act_index
				ui.continue_room()
				check(ui.flow.act_index == previous + 1, "Continue enters next real chapter")
			&"shopping":
				# Existing buyer consumes actual offers and budget, never injected items or gold.
				if use_workshop: builds.shop(ui.flow)
				else: policy.consume_shop(ui.flow, "public_threat", 0, purchases)
				ui.shop_view.sync()
				ui.shop_view.leave_shop()
			&"choosing":
				var available: Array[StringName] = ui.flow.get_available_nodes()
				var next := available[0]
				for id in available:
					if ui.flow.inspect_node(id).map_type == &"unknown":
						next = id
						break
				if use_workshop and "--hunt" in OS.get_cmdline_user_args() and ui.flow.workshop.first_elite:
					for id in available:
						if ui.flow.inspect_node(id).map_type == &"elite":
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
					if use_workshop and "--hunt" in OS.get_cmdline_user_args():
						for candidate: Dictionary in choices:
							if candidate.enabled and candidate.id == &"hunt": option = candidate
					var button: Button = ui.event_view.find_child("ChooseEvent_" + String(option.id), true, false)
					check(button != null, "Actual event option is presented")
					if button == null: return false
					button.pressed.emit()
					check(not ui.flow.event_result_text.is_empty(), "Actual route event commits")
					events.append({"act": ui.flow.act.id, "row": ui.flow.inspect_node(ui.flow.current_node_id).row,
						"event": event.id, "option": option.id, "result": ui.flow.event_result_text})
					await capture(ui, "route-event-result-%d" % events.size())
				if ui.flow.phase == &"imprinting": continue
				var is_treasure: bool = ui.flow.current_room_type() == &"treasure"
				ui.continue_room()
				if is_treasure: observed_reward = true
			&"preparing_battle":
				var battle = ui.battle_view
				# Use the public formation control: keep the owned guard on the central front.
				for index: int in ui.flow.player_layout.values():
					if ui.flow.STARTER_ROSTER.characters[index].definition_id == &"guard":
						check(battle.place_character(index, 2), "Position owned guard in front through formation UI")
						break
				var before_battle := {"owned": ui.flow.shop.owned.duplicate(true),
					"layout": battle.placements.duplicate(), "equipment": ui.flow.shop.equipment.snapshot(),
					"gold": ui.flow.shop.gold, "supply_grade": ui.flow.shop.max_offer_grade}
				check(battle.simulation.relic_runtime.ids == ui.flow.relic_ids, "Battle receives actual owned relics")
				if not observed_battle or ui.flow.inspect_node(ui.flow.current_node_id).row == 1:
					await capture(ui, "act-%d-battle-formation" % ui.flow.act_index)
					observed_battle = true
				battle.start_battle()
				if visual and "--fast-battles" not in OS.get_cmdline_user_args():
					while battle.mode == &"battle": await process_frame
				else:
					battle.get_node("ActionTimer").stop()
					for action in range(5000):
						if battle.mode != &"battle": break
						battle._advance_battle()
				check(battle.mode == &"result", "Real battle terminates")
				battles += 1
				route.append({"act": ui.flow.act.id, "row": ui.flow.inspect_node(ui.flow.current_node_id).row,
					"kind": ui.flow.current_room_type(), "seed": str(battle.simulation.battle_seed),
					"buffs": ui.flow.current_encounter().battle_buffs.duplicate(),
					"encounter": ui.flow.current_encounter().id, "result": battle.simulation.result,
					"actions": battle.simulation.action_number, "relics": ui.flow.relic_ids.duplicate(),
					"relic_triggers": battle.simulation.events.filter(func(event: Dictionary): return event.type == &"relic_triggered"),
					"party": before_battle})
				battle.return_to_formation()
		await process_frame
	check(ui.flow.phase in [&"won", &"lost"], "Adventure reaches a genuine terminal state")
	# A genuine loss is a valid route attempt; report missing chapter coverage explicitly.
	if "--require-third-act" in OS.get_cmdline_user_args():
		check(ui.flow.act_index == 2, "Real route reaches third chapter")
	if use_workshop:
		check(builds.errors.is_empty() and not builds.equipped.is_empty(),"Workshop choices applied "+str(builds.errors))
	check(policy.errors.is_empty(), "All actual purchases succeed")
	check(not events.is_empty(), "Actual route encounters a choice event")
	check(observed_reward and ui.flow.relic_ids.size() >= 2, "Actual route collects a treasure relic")
	await capture(ui, "ending")
	final_state = {"phase": ui.flow.phase, "cleared": ui.flow.cleared_act_ids.duplicate(),
		"third_act_reached": ui.flow.act_index == 2,
		"summary": ui.flow.summary_text(), "owned": ui.flow.shop.owned.duplicate(true), "relics": ui.flow.relic_ids.duplicate()}
	print("CAMPAIGN_ADVENTURE_RESULT: %s, chapters_cleared=%s, relics=%s" % [ui.flow.phase, ui.flow.cleared_act_ids, ui.flow.relic_ids])
	ui.queue_free()
	await process_frame
	return true
