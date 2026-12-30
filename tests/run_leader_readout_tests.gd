extends SceneTree
## Read both late boss rooms using the live map generator. The same encounter is
## played with two different deployments independently of earlier shop purchases.
const SCREEN := preload("res://scenes/battle/minimal_battle.tscn")
const ORDERS := preload("res://scripts/run/field_order.gd")
const SEED_TEXT := "act-one-19"
var visual := "--visual" in OS.get_cmdline_user_args()
var failures := 0
var checks := 0
var finished := 0

func _initialize() -> void:
	create_timer(45.0).timeout.connect(func(): quit(1))
	call_deferred(&"_run_views")

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _run_views() -> void:
	root.size = Vector2i(1280,720)
	root.content_scale_size = root.size
	var acts: Array[ActDefinition] = [preload("res://scripts/run/second_act_content.gd").create_act(),preload("res://scripts/run/third_act_content.gd").create_act()]
	for act in acts:
		var map := ActMapGenerator.generate(act,SEED_TEXT)
		_check(map.is_valid(),"Generate the original boss map "+String(act.id))
		if not map.is_valid(): continue
		ORDERS.prepare_map(map,act)
		var boss := map.get_node(map.boss_id)
		var fight := boss.encounter
		var chapter := 2 if act.id == &"second_act" else 3
		fight.configure_challenge(0,chapter,boss.row,boss.map_type,map.seed,boss.id)
		_check(fight.boss_slot in fight.enemy_slots and fight.order.slot in fight.enemy_slots,"Both command and boss positions belong to the generated enemy")
		_check(fight.battle_buffs.size()==3,"All three boss effects present")
		var seed_value := RunRandom.derive_seed(map.seed,act.id,&"battle",boss.id)
		var spear := await _review(act,fight,seed_value,11)
		var reserve := await _review(act,fight,seed_value,12)
		_check(not spear.is_empty() and spear==reserve,"Changing a deployed attacker keeps exactly the same public threats")
	_check(finished==4,"Both real deployments must play through each boss")
	print("LEADER_READOUT_TESTS: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)

func _shot(tag: String) -> void:
	for i in 4: await process_frame
	if not visual: return
	await create_timer(0.5).timeout
	RenderingServer.force_draw(false)
	var file := "res://.godot/late-acts/leader-"+tag+".png"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(file).get_base_dir())
	_check(root.get_texture().get_image().save_png(file)==OK,"Export "+tag)

func _review(act: ActDefinition, fight: EncounterDefinition, seed_value: int, specialist: int) -> String:
	var room := RoomResult.new()
	room.available_roster.assign([0,1,2,8,11,12])
	for index: int in room.available_roster:
		room.player_promotions[index] = {"grade":2,"tier":2,"route":"A"}
	var b = SCREEN.instantiate()
	b.formation = act.formation.with_pattern("燕尾阵")
	b.rules = act.battle_rules
	b.configure_run(fight,{1:0,3:specialist,4:1,6:8,8:2},seed_value,room)
	root.add_child(b)
	var tag := "%s-%d" % [act.id,specialist]
	await _shot(tag)
	var ui = b.formation_ui
	var panel: String = ui.effects.get_parsed_text()
	var heading := ORDERS.heading(fight.order)
	_check(heading in panel and "同路" in panel and "增伤" in panel and "减伤" in panel,"Public percentages and lane for "+tag)
	_check(ui.marks.has_node("Order_"+fight.order.kind) and b._cells.enemy[fight.order.slot]._badge.visible,"Banner is tied to the real leader")
	for id: StringName in fight.battle_buffs:
		_check(ui.marks.has_node("Buff_"+String(id)) and EncounterBuffCatalog.DATA[id][0] in panel,"Inspect "+String(id))
	_check(not b.has_method("first_round") and "已挡住" not in panel and b.simulation.action_number==0,"No early action or projected result")
	var reference: BattleSimulation = b._new_simulation()
	_check(reference.phase==&"running","Prepared formation is legal "+tag)
	if reference.phase != &"running":
		b.queue_free()
		return ""
	var outcome := reference.run_to_end()
	b.start_battle()
	_check(b.mode==&"battle" and heading in b.stage.buff_detail,"Real playback names the same order")
	b.stage.skip()
	for i in 500:
		if b.mode == &"result": break
		await process_frame
	var actual: BattleSimulation = b.simulation
	_check(b.mode==&"result" and actual.phase==&"finished" and actual.action_number>0,"Resolve real combat "+tag)
	_check(actual.result==outcome and actual.events==reference.events,"Target, control and damage events match the seeded replay "+tag)
	var history := "\n".join(b.stage.history)
	_check(heading in history and "第 1 回合" in history,"Battle log includes the order and resolved actions")
	for event: Dictionary in actual.events:
		if event.type == &"field_order": _check(event.label in history,"Report the order event "+event.label)
	if b.mode==&"result" and actual.phase==&"finished": finished += 1
	print("LEADER ",tag," ",heading," ",actual.result," ",actual.action_number)
	b.queue_free()
	await process_frame
	return panel
