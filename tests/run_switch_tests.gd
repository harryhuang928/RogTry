extends SceneTree
const ADVENTURE = preload("res://scenes/run/adventure.tscn")
var failures := 0
func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func settle() -> void:
	for i in 3: await process_frame

func click(button: Button) -> void:
	var move := InputEventMouseMotion.new()
	move.position = button.get_global_rect().get_center()
	move.global_position = move.position
	root.push_input(move,true)
	await process_frame
	for down in [true,false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.position = button.get_global_rect().get_center()
		ev.global_position = ev.position
		ev.pressed = down
		root.push_input(ev,true)
		await process_frame
	await settle()

func capture(label: String) -> void:
	if not "--visual" in OS.get_cmdline_user_args(): return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.godot/formation-1228/"))
	await create_timer(0.5).timeout
	RenderingServer.force_draw(false)
	root.get_texture().get_image().save_png("res://.godot/formation-1228/"+label+".png")

func run() -> void:
	for width in [1280,1920]:
		root.size = Vector2i(width,width*9/16)
		root.content_scale_size = root.size
		var ui = ADVENTURE.instantiate()
		ui.campaign_enabled = false
		ui.act = load("res://data/run/prototype_act.tres")
		root.add_child(ui)
		await settle()
		ui.start_new_run("0")
		await settle()
		var flow: RunFlowState = ui.flow
		var shop := flow.shop
		var inv := shop.equipment
		for i in 12: shop.owned[i] = {"grade":0,"tier":0,"route":""}
		flow.player_promotions = shop.owned.duplicate(true)
		flow.player_layout = {2:0,4:1,5:2,6:4,8:5}
		for i in 8:
			var uid := inv.acquire(["C01","C08","R13","E02","G02","T03","R03","R04"][i])
			check(inv.move(uid,[0,0,0,1,2,4,5,6][i],[0,1,2,0,1,2,1,0][i],shop.owned,inv.revision),"Equip fixture")
		var initial := inv.snapshot()
		var revision := inv.revision
		ui.shop_view.leave_shop()
		ui.select_node(flow.get_available_nodes()[0])
		ui.confirm_enter()
		await settle()
		var b = ui.battle_view
		var f = b.formation_ui
		f.open_editor()
		await settle()
		check(f.pattern_buttons.size()==10,"Ten patterns")
		await create_timer(0.25).timeout
		await click(f.pattern_buttons["十字阵"])
		check(b.placements.size()==5,"No-op same formation")
		var hp: int = b.simulation.get_unit(&"ally",2).get_stats().max_hp
		for pattern in FormationDefinition.PATTERNS:
			if pattern == "十字阵": continue
			await click(f.pattern_buttons[pattern])
			check(b.formation.display_name == pattern and b.placements.is_empty(),pattern+" clears lineup")
			check(b._start_button.disabled and inv.revision == revision and inv.snapshot()==initial,"No mutation")
			check(b.formation.slots_for(&"enemy")==flow.act.formation.ordered_slots,"Enemy mask preserved")
			for i in 3:
				var tile: Button = b._roster_buttons[0].rack.get_child(i)
				check(tile.icon != null and tile.get_meta("gear_owner") == 0,"Equipment remains on bench")
			if pattern == "梅花阵": await capture("empty-"+str(width))
			var order := 0
			for slot in range(1,10):
				if slot in FormationDefinition.PATTERNS[pattern]:
					order += 1
					check(b.formation.action_order(slot)==order and b.place_character([0,1,2,4,5][order-1],slot),"Place on open tile")
				else: check(not b.placement_error(0,slot).is_empty(),"Closed tile")
			check(b.simulation.get_unit(&"ally",b.formation.ordered_slots[0]).get_stats().max_hp==hp,"HP unchanged")
		await settle()
		var benched = b._roster_buttons[6]
		var spare = b._roster_buttons[8]
		await click(benched.rack.get_child(0))
		await click(spare.rack.get_child(2))
		check(spare.rack.get_child(2).icon != null and benched.rack.get_child(0).icon == null,"Bench gear transfer refreshes")
		await click(spare.rack.get_child(2))
		await click(benched.rack.get_child(0))
		check(inv.snapshot()==initial,"Round trip restores equipment")
		await capture("editor-"+str(width))
		check(root.get_visible_rect().encloses(f.roster_panel.get_global_rect()),"Panel fits")
		f.finish_editing()
		b.start_battle()
		check(flow.phase == &"battling" and flow.player_pattern == "左弧阵","Run keeps pattern")
		check(not b.switch_formation("十字阵"),"Cannot change in battle")
		b.stage.skip()
		for i in 120:
			if b.mode == &"result": break
			await process_frame
		check(flow.phase == &"awaiting_result","Result accepted")
		b.return_to_formation()
		check(flow.active_formation().display_name == "左弧阵" and flow.is_player_layout_valid(flow.player_layout,false),"Selection persists")
		check(flow.act.formation.display_name == "十字阵","Template unchanged")
		if flow.phase == &"shopping": ui.shop_view.leave_shop()
		if flow.phase == &"choosing":
			ui.select_node(flow.get_available_nodes()[0])
			ui.confirm_enter()
			await settle()
			if flow.phase == &"shopping": ui.shop_view.leave_shop()
			await settle()
			check(is_instance_valid(ui.battle_view),"Reached second battle")
			if is_instance_valid(ui.battle_view):
				check(ui.battle_view.formation.display_name == "左弧阵" and ui.battle_view.placements == flow.player_layout,"Next battle positions")
		flow.act = preload("res://scripts/run/second_act_content.gd").create_act()
		check(flow.active_formation().slots_for(&"enemy").size()==9 and flow.active_formation().ordered_slots==PackedInt32Array([3,4,6,7,8]),"Next chapter keeps both masks")
		ui.queue_free()
		await settle()
	print("SWITCH_TESTS failures=",failures)
	quit(1 if failures else 0)
