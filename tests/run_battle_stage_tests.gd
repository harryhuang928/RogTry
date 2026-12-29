extends SceneTree
const SCENE := preload("res://scenes/battle/minimal_battle.tscn")
const OUT := "res://.godot/stage-20261227/"
var failed := 0
var captured := {}

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, msg: String) -> void:
	if not ok:
		failed += 1
		push_error(msg)

func snap(stage, label: String, at: float) -> void:
	if captured.has(label): return
	captured[label] = true
	if not "--visual" in OS.get_cmdline_user_args(): return
	stage.paused = true
	stage.time = at
	stage.queue_redraw()
	if label == "result": await create_timer(0.5).timeout
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT+label+".png")
	stage.paused = false

func click(button: Button) -> void:
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = button.get_global_rect().get_center()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event,true)

func run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var ui = SCENE.instantiate()
	root.add_child(ui)
	await process_frame
	ui.placements = {2:0,4:1,5:7,6:4,8:2}
	ui.enemy_placements = {2:0,4:6,5:7,6:3,8:5}
	var reference: BattleSimulation = ui._new_simulation()
	reference.run_to_end()
	ui.start_battle()
	var stage = ui.stage
	await process_frame
	stage.toggle_pause()
	var stamp: float = stage.time
	await process_frame
	check(stage.time == stamp and ui.simulation.action_number == 0,"Pause freezes timeline")
	stage.toggle_pause()
	stage.change_speed()
	stage.change_speed()
	await snap(stage,"opening",0.4)
	for i in 600:
		if ui.mode != &"battle": break
		if stage.playing:
			if stage.actor != &"":
				await snap(stage,"ultimate" if stage.ultimate else "normal",stage.impact-0.10)
				await snap(stage,"impact",stage.impact+0.14)
				if not stage.transforms.is_empty(): await snap(stage,"spirit",stage.impact+0.85)
				if stage.targets.size() > 1: await snap(stage,"area",stage.impact+0.15)
				if ui.simulation.phase == &"finished": check(ui.mode == &"battle","Result deferred")
			stage.time = stage.length
		await process_frame
	check(ui.mode == &"result","Playback completes")
	check(ui.simulation.events == reference.events,"Playback preserves every seeded event")
	check(stage.counts.ally + stage.counts.enemy == reference.action_number,"Action count")
	check(captured.has("ultimate") and captured.has("normal"),"Cast coverage")
	check(stage.visible and stage.exit_button.visible,"Result remains on battlefield")
	await snap(stage,"result",2.0)
	click(stage.exit_button)
	await process_frame
	check(ui.mode == &"formation" and not stage.visible,"Result button returns to formation")
	ui.start_battle()
	stage.toggle_log()
	check(stage.paused and stage.journal.visible,"History pauses")
	stage.toggle_log()
	stage.skip()
	for i in 160:
		if ui.mode == &"result": break
		await process_frame
	check(ui.mode == &"result" and ui.simulation.events == reference.events,"Skip preserves outcome")
	check(stage.history.size() >= reference.action_number,"Skip retains history")
	ui.return_to_formation()
	ui.placements = {2:0,4:1,5:2,6:13,8:5}
	ui.promotions = {2:{"tier":1,"route":"A","grade":1}}
	ui.enemy_placements = {2:0,4:6,5:1,6:3,8:5}
	if "--visual" in OS.get_cmdline_user_args(): root.size = Vector2i(1920,1080)
	ui.start_battle()
	await process_frame
	for unit in stage.after.values(): check(unit.threshold == 0,"No medium should have no gauge")
	click(stage.pause_button)
	check(stage.paused,"Pause button")
	click(stage.pause_button)
	await create_timer(0.32).timeout
	check(ui.simulation.action_number >= 1,"Clock advances into next action")
	for i in 400:
		if ui.mode != &"battle": break
		if stage.playing:
			if stage.targets.size() > 1: await snap(stage,"area",stage.impact+0.15)
			if stage.effect == "support": await snap(stage,"support",stage.impact+0.22)
			stage.time = stage.length
		await process_frame
	check(captured.has("area"),"Multi-target coverage")
	check(ui.mode == &"result","Second battle completes")
	ui.queue_free()
	await process_frame
	await boss_battle()
	print("STAGE_TESTS failures=",failed," actions=",reference.action_number," frames=",captured.keys())
	quit(1 if failed else 0)

func boss_battle() -> void:
	var adventure = preload("res://scenes/run/adventure.tscn").instantiate()
	root.add_child(adventure)
	await process_frame
	adventure.start_new_run("act-one-0")
	var boss: EncounterDefinition = adventure.flow.map.get_node(adventure.flow.map.boss_id).encounter
	adventure.queue_free()
	await process_frame
	var battle = SCENE.instantiate()
	var context := RoomResult.new()
	context.available_roster = [0,1,2,3,4]
	battle.configure_run(boss,{2:0,4:1,5:3,6:4,8:2},42,context)
	root.add_child(battle)
	await process_frame
	var baseline: BattleSimulation = battle._new_simulation()
	baseline.run_to_end()
	battle.start_battle()
	var stage = battle.stage
	await process_frame
	for id in boss.battle_buffs:
		check(EncounterBuffCatalog.DATA[id][0] in stage.buff_names,"Persistent boss buffs")
	await snap(stage,"boss",0.45)
	click(stage.rate_button)
	click(stage.rate_button)
	check(stage.speed == 2,"4x playback selected")
	if "--visual" not in OS.get_cmdline_user_args(): click(stage.skip_button)
	for i in 9000:
		if battle.mode == &"result": break
		await process_frame
	check(battle.mode == &"result" and not battle._confirmed,"Awaiting confirmation")
	check(baseline.events == battle.simulation.events,"Boss timeline preserves results")
	stage.toggle_log()
	await snap(stage,"history",2.0)
	stage.toggle_log()
	click(stage.exit_button)
	check(battle._confirmed and stage.exit_button.disabled,"Adventure confirms once")
	battle.queue_free()
	await process_frame
