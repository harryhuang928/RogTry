extends SceneTree
const SCENE := preload("res://scenes/battle/minimal_battle.tscn")
var failures := 0

func check(value: bool, message: String) -> void:
	if not value:
		push_error(message)
		failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	if "--visual" in OS.get_cmdline_user_args(): root.size = Vector2i(1280,720)
	var acts := [load("res://data/run/first_act.tres"),preload("res://scripts/run/second_act_content.gd").create_act(),preload("res://scripts/run/third_act_content.gd").create_act()]
	var counts := {}
	var roster := preload("res://data/characters/starter_roster.tres")
	var hp := {}
	for c in roster.characters: hp[c.definition_id] = c.base_stats.max_hp
	for act: ActDefinition in acts:
		var map := ActMapGenerator.generate(act,"act-one-0")
		check(map.errors.is_empty(),str(map.errors))
		check(act.formation.ordered_slots.size() == 5 and not act.formation.is_open(1),"Player remains five")
		for node in map.nodes.values():
			if node.encounter == null: continue
			var enc: EncounterDefinition = node.encounter
			var n := enc.enemy_slots.size()
			counts[n] = true
			check(enc.create_party().size() == n,"All slots instantiated")
			check(n <= 5 if act.id == &"first_act" else n >= 6,"Chapter size")
		var boss: EncounterDefinition = map.get_node(map.boss_id).encounter
		var ui = SCENE.instantiate()
		var context := RoomResult.new()
		context.available_roster = [0,1,2,3,4]
		ui.configure_run(boss,{2:0,4:1,5:2,6:3,8:4},42,context)
		ui.formation = act.formation
		ui.rules = act.battle_rules
		root.add_child(ui)
		await process_frame
		var n := boss.enemy_slots.size()
		check(ui.simulation.units.size() == n+5,"Preview count")
		for slot in boss.enemy_slots:
			check(ui._cells[&"enemy"][slot]._fighter_present and ui._cells[&"enemy"][slot]._open,"Visible hostile slot")
		if n == 9: await capture_frame("nine-preview")
		check(not ui.place_character(0,1),"Player cannot use enemy corners")
		ui.start_battle()
		check(ui.stage.after.size() == 5+n,"Full stage count")
		if n == 9: await capture_frame("nine-battle")
		ui.stage.skip()
		for i in 160:
			if ui.mode == &"result": break
			await process_frame
		check(ui.mode == &"result" and ui.simulation.result != &"error","Finished with valid result")
		ui.queue_free()
		await process_frame
	for c in roster.characters: check(c.base_stats.max_hp == hp[c.definition_id],"Roster unchanged")
	for n in [3,4,5,6,7,8,9]: check(counts.has(n),"Missing enemy count "+str(n))
	print("LINEUP_TESTS counts=",counts.keys()," failures=",failures)
	quit(1 if failures else 0)

func capture_frame(label: String) -> void:
	if "--visual" not in OS.get_cmdline_user_args(): return
	if label == "nine-preview": await create_timer(0.4).timeout
	await process_frame
	RenderingServer.force_draw(false)
	check(root.get_texture().get_image().save_png("res://.godot/"+label+".png") == OK,"Save preview")

