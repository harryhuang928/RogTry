extends SceneTree
## Explicit native-window smoke, separate from headless suites and sample counts.
const SCENE := preload("res://scenes/run/adventure.tscn")
const STRATEGY := preload("res://scripts/analysis/first_act_strategy_report.gd")
const OUTPUT := "res://.godot/milestone-20261202/native-first-act/"
var failures := 0
var checks := 0
var fights := 0
var shots: Array[String] = []
var seed_index := 0
var policy_name := "public_threat"
var enemy_healing := 0
var healing_captured := false
var shot_prefix := ""

func _initialize() -> void:
	call_deferred(&"run")

func check(ok: bool, text: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(text)

func click(control: Control) -> void:
	var position := control.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = position
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)
		await process_frame

func capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	var file := OUTPUT + shot_prefix + label + ".png"
	check(root.get_texture().get_image().save_png(file) == OK, "Native frame saved: " + label)
	shots.append(file)

func run() -> void:
	await process_frame
	if DisplayServer.get_name() == "headless":
		push_error("Run this explicit smoke without --headless")
		quit(1)
		return
	create_timer(180).timeout.connect(func() -> void: push_error("Native first-act smoke timeout"); quit(1))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--seed-index="): seed_index = int(argument.trim_prefix("--seed-index="))
		if argument.begins_with("--policy="): policy_name = argument.trim_prefix("--policy=")
	if seed_index != 0 or policy_name != "public_threat": shot_prefix = "act-one-%d-%s-" % [seed_index,policy_name]
	root.size = Vector2i(1280, 720)
	var ui = SCENE.instantiate()
	root.add_child(ui)
	await process_frame
	ui.start_new_run("act-one-%d" % seed_index)
	var policy = STRATEGY.new()
	var report := {"seed": "act-one-%d" % seed_index, "policy": policy_name, "spending": {"recruitment":0,"promotion":0,"replacement":0,"equipment":0,"refresh":0},
		"milestones":{"full_team":null,"first_promotion":null,"first_above_c":null,"first_equipment":null,"first_s":null},"shops":[]}
	var iterations := 0
	while ui.flow.phase not in [&"won", &"lost", &"error"] and iterations < 100:
		iterations += 1
		match ui.flow.phase:
			&"shopping":
				if not ui.shop_view._threat.disabled:
					await click(ui.shop_view._threat)
					check(ui.threat_view.visible, "Mouse can inspect before this purchase")
					if not ui.threat_view._node_ids.is_empty(): ui.threat_view._select(seed_index % ui.threat_view._node_ids.size())
					if fights == 0: await capture("opening-threat")
					await click(ui.threat_view._return)
				policy.consume_shop(ui.flow, policy_name, seed_index, report)
				ui.shop_view.sync()
				await process_frame
				await click(ui.shop_view._leave)
			&"choosing":
				var routes: Array[StringName] = ui.flow.get_available_nodes()
				ui.select_node(routes[seed_index % routes.size()])
				await click(ui.get_node("%EnterButton"))
			&"in_room": await click(ui.get_node("%ContinueButton"))
			&"preparing_battle":
				var battle = ui.battle_view
				if fights == 0: await capture("first-formation")
				await click(battle._start_button)
				check(battle.mode == &"battle", "Mouse starts actual battle")
				battle.get_node("ActionTimer").stop()
				var steps := 0
				while battle.mode == &"battle" and steps < 5000:
					var prior_events: int = battle.simulation.events.size()
					battle._advance_battle()
					steps += 1
					for event: Dictionary in battle.simulation.events.slice(prior_events):
						if event.type == &"keyword_effect" and event.get("keyword") == &"heal" and String(event.get("owner", "")).begins_with("enemy:"):
							enemy_healing += int(event.get("actual",0))
							if not healing_captured and int(event.get("actual",0)) > 0:
								healing_captured = true
								await capture("healing-activated")
				check(battle.mode == &"result" and ui.flow.get_pending_result() != null, "Actual battle reaches pending result")
				if fights == 0: await capture("first-result")
				fights += 1
				await click(battle._return_button)
			_: check(false, "Unexpected native flow phase"); break
		await process_frame
	check(ui.flow.phase in [&"won", &"lost"], "Native adventure reaches genuine terminal state")
	check(policy.errors.is_empty(), "All strategy transactions were legal")
	if seed_index == 2 and policy_name == "equipment": check(enemy_healing > 0, "Calibrated healing is observed in actual native adventure")
	await capture("terminal")
	var result := {"checks":checks,"failures":failures,"seed":report.seed,"policy":policy_name,"phase":ui.flow.phase,"actual_battles":fights,"enemy_effective_healing":enemy_healing,
		"spending":report.spending,"native_playback_seconds":null,"screenshots":shots,
		"scope":"Native F5 scene, mouse controls, actual supply and battles; action playback advanced programmatically. Additional smoke, not a sixteenth independent strategy sample."}
	var file := FileAccess.open(OUTPUT+shot_prefix+"report.json",FileAccess.WRITE)
	check(file != null,"Native smoke report writable")
	if file != null: file.store_string(JSON.stringify(result,"\t"))
	ui.queue_free()
	await process_frame
	print("NATIVE_FIRST_ACT_SMOKE: %d checks, %d actual battles, %d failures" % [checks,fights,failures])
	quit(1 if failures else 0)
