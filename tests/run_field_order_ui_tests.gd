extends SceneTree
## Use real third-act encounters on the actual battle, slot and preview scenes.
const SCENE := preload("res://scenes/battle/minimal_battle.tscn")
const ORDERS := preload("res://scripts/run/field_order.gd")
const PREVIEW := preload("res://scripts/ui/encounter_threat_view.gd")
var visual := "--visual" in OS.get_cmdline_user_args()
var failures := 0
var checks := 0

func _initialize() -> void:
	create_timer(45.0).timeout.connect(func(): quit(1))
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func capture(tag: String) -> void:
	for i in 4: await process_frame
	if not visual: return
	await create_timer(0.42).timeout
	RenderingServer.force_draw(false)
	check(root.get_texture().get_image().save_png("res://.godot/orders-"+tag+".png")==OK,"capture "+tag)

func run() -> void:
	var act := preload("res://scripts/run/third_act_content.gd").create_act()
	var flow := RunFlowState.new()
	if not flow.start_campaign([act],"act-one-0"):
		push_error(flow.last_error)
		quit(1)
		return
	var context := RoomResult.new()
	for member in [0,1,2,3,4,5,6,8,11,12,13,14,15,16]:
		flow.shop.owned[member] = {"tier":0,"grade":0,"route":""}
	context.player_promotions = flow.shop.owned.duplicate(true)
	context.available_roster.assign(flow.shop.owned.keys())
	context.relic_ids.assign([&"crit_sigil",&"counter_bastion",&"echo_hourglass",&"cleave_mark"])
	var preview := PREVIEW.new()
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel",preload("res://scripts/ui/journal_art.gd").skin("folio",24))
	root.add_child(frame)
	frame.add_child(preview)
	preview.setup(func(): frame.hide())
	var node := flow.map.get_node(&"r06_c1")
	frame.size = preview.present(node)
	frame.position = (Vector2(root.size)-frame.size)*0.5
	await capture("map")
	check(not preview.order_line.visible and preview.marks.has_node("Order_drum"),"Map order appears only once")
	check(frame.get_global_rect().encloses(preview.marks.get_global_rect()),"Map flag fits the folio")
	var hidden := RunMapNode.new()
	hidden.map_type = &"unknown"
	hidden.encounter = node.encounter
	preview.present(hidden)
	check(preview.order_line.text.is_empty() and not preview.order_line.visible and preview.grid.get_child_count()==0 and preview.details.text.is_empty() and preview.marks.get_child_count()==0,"No leftover leader or direction in unknown room")
	frame.hide()
	frame.queue_free()
	await process_frame
	for width in [1280,1920]:
		root.size = Vector2i(width,width*9/16)
		root.content_scale_size = root.size
		var encounter := node.encounter
		var b = SCENE.instantiate()
		b.formation = act.formation
		b.rules = act.battle_rules
		b.configure_run(encounter,{2:8,4:3,5:12,6:16,8:5},730,context)
		root.add_child(b)
		var ui = b.formation_ui
		ui.enable_loadout(flow,func(): pass)
		await capture("preview-"+str(width))
		check(ui.marks.has_node("Order_drum") and "震鼓" not in ui.effects.text and "同路" not in ui.effects.text,"Only the icon describes the order")
		check(root.get_visible_rect().encloses(b._start_button.get_global_rect()),"Start on screen")
		check(b._cells.enemy[3]._badge.visible and b._cells.ally[6]._badge==null,"Only the enemy commander is marked")
		ui.open_editor()
		await capture("edit-"+str(width))
		check(ui.bench_marks.has_node("Order_drum"),"Order is inspectable in the editor")
		check(b.switch_formation("燕尾阵") and b.placements.is_empty(),"Clear formation")
		check(b._cells.ally[3]._badge==null and b._cells.ally[6]._badge==null,"No suggested lane")
		for slot: int in [1,3,4,6,8]:
			check(b.place_character({1:0,3:8,4:12,6:16,8:5}[slot],slot),"Place combatant")
		check(ui.bench_marks.has_node("Order_drum"),"The editor shows public rules only")
		ui.finish_editing()
		check("保护可能先挡封印" not in ui.effects.text and "震鼓" not in ui.effects.text,"No predicted entry outcome after moving into the pair")
		# The seal priest acts before the drum. The first guard blocks that seal only.
		var spirit: BattleUnit = b.simulation.get_unit(&"ally",3)
		check(not spirit.blocks(&"spirit") and spirit.is_controlled,"First protection consumed by entry seal")
		ui.open_editor()
		check(b.place_character(8,1),"Move spirit away, leave guard ahead of escort")
		check(ui.bench_marks.has_node("Order_drum"),"Editor keeps the same flag")
		ui.finish_editing()
		check(not b.simulation.get_unit(&"ally",3).is_controlled,"New front ally blocks drum")
		await capture("protected-"+str(width))
		b.start_battle()
		await capture("fight-"+str(width))
		check("震鼓" in b.stage.buff_names and "眩晕" in b.stage.buff_detail,"Playback names the same order")
		check("震鼓未生效" in "\n".join(b.stage.history),"Ward visible in history")
		b.queue_free()
		await process_frame
	print("FIELD_ORDER_UI ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)
