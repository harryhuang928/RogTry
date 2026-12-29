extends "res://tests/run_late_acts_tests.gd"
## Record a full, normally bought party. Replay only the preparation screen
## with a different specialist in slot 3. Both alternatives use the same seed.
const SCREEN := preload("res://scenes/battle/minimal_battle.tscn")
var visual := "--visual" in OS.get_cmdline_user_args()

func _initialize() -> void:
	call_deferred(&"_run_views")

func _run_views() -> void:
	root.size = Vector2i(1280,720)
	root.content_scale_size = root.size
	policy = "selective"
	seed_text = "act-one-19"
	_check(_campaign(seed_text),"Collect a complete route")
	for row in rows:
		if row.kind != &"boss": continue
		if row.act == 2:
			_check(row.enemy == &"second_oathbreaker" and row.order.kind=="iron","Actual second-act iron boss")
			await _review(row,"oath")
		else:
			_check(row.enemy == &"third_final_nexus" and row.order.kind=="ward","Actual third-act ward boss")
			_check(row.layout[3]==11 and 12 in row.owned and 12 not in row.layout.values(),"A legal same-slot rotation")
			var alternative := row.duplicate(true)
			alternative.layout[3] = 12
			await _review(alternative,"reserve")
			await _review(row,"spear")
	print("LEADER_READOUT_TESTS: %d checks, %d failures" % [checks,failures])
	quit(1 if failures or checks<15 else 0)

func _shot(tag: String) -> void:
	for i in 4: await process_frame
	if not visual: return
	await create_timer(0.5).timeout
	RenderingServer.force_draw(false)
	var file := "res://.godot/late-acts/leader-"+tag+".png"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(file).get_base_dir())
	_check(root.get_texture().get_image().save_png(file)==OK,"Export "+tag)

func _review(row: Dictionary, tag: String) -> void:
	var room := RoomResult.new()
	room.player_promotions = row.owned.duplicate(true)
	room.available_roster.assign(row.owned.keys())
	room.equipment_snapshot = row.bag.duplicate(true)
	room.relic_ids.assign(row.relics)
	var b = SCREEN.instantiate()
	b.formation = acts[row.act-1].formation.with_pattern(row.pattern)
	b.rules = acts[row.act-1].battle_rules
	b.configure_run(_fight(row),row.layout,row.battle_seed,room)
	root.add_child(b)
	var ui = b.formation_ui
	await _shot(tag)
	var panel: String = ui.effects.get_parsed_text()
	if tag=="reserve": _check("备战席疾风枪圣" in panel,"Name reserve that can pierce")
	if tag=="spear": _check("同路我3 疾风枪圣" in panel,"Recognize deployed spear")
	_check(not ui.showing_forecast and "同路" in panel,"Order first")
	ui.forecast_button.pressed.emit()
	await _shot(tag+"-forecast")
	var preview: Dictionary = b.first_round()
	_check(ui.showing_forecast and preview.order_summary in ui.effects.get_parsed_text(),"Order result at the head of forecast")
	_check(b.simulation.action_number==0,"No turn lost to inspection")
	var actual: BattleSimulation = b.simulation
	for planned: Dictionary in preview.actions:
		var step := actual.step()
		_check(planned.actor==step.actor and planned.get("targets")==step.get("targets"),"Live target and damage replay")
	var victor := actual.run_to_end()
	if tag == "reserve":
		_check("将领免疫" in preview.order_summary and victor==&"enemy","Unchanged lane without counter")
	else:
		_check(victor==row.outcome and actual.action_number==row.actions,"Current formation reproduces the recorded battle")
	if tag=="spear": _check("穿透盾卫" in preview.text and "疾风枪圣压制号令" in preview.order_summary,"Suppression in the predicted and actual opening")
	print("LEADER ",tag," ",preview.order_summary," ",victor," ",actual.action_number," ",actual.round_number," ",panel.left(100).replace("\n"," "))
	b.queue_free()
	await process_frame
