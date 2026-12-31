extends SceneTree
## The same public rules must be available before a fight without resolving an action.
const INFO := preload("res://scripts/run/threat_breakdown.gd")
const ORDERS := preload("res://scripts/run/field_order.gd")
const STRIP := preload("res://scripts/ui/threat_strip.gd")
const GUIDE := preload("res://scripts/ui/field_guide.gd")
const PREVIEW := preload("res://scripts/ui/encounter_threat_view.gd")
const SCENE := preload("res://scenes/battle/minimal_battle.tscn")
var checks := 0
var failures := 0

func _initialize() -> void:
	create_timer(40.0).timeout.connect(func(): quit(1))
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func settle() -> void:
	for i in 4: await process_frame

func hover(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	root.push_input(event,true)

func pin(point: Vector2) -> void:
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_RIGHT
		event.pressed = pressed
		root.push_input(event,true)

func capture(label: String) -> void:
	if "--visual" not in OS.get_cmdline_user_args(): return
	await create_timer(0.35).timeout
	RenderingServer.force_draw(false)
	check(root.get_texture().get_image().save_png("res://.godot/threat-"+label+".png")==OK,"Capture "+label)

func inspect(target: Control) -> Dictionary:
	var provider: Callable = target.get_meta(GUIDE.KEY)
	return provider.call()

func run() -> void:
	root.size = Vector2i(1280,720)
	root.content_scale_size = root.size
	var guide := GUIDE.new()
	root.add_child(guide)
	var marks := STRIP.new()
	root.add_child(marks)
	marks.position = Vector2(210,100)
	var fight := EncounterDefinition.new()
	fight.id = &"scouting"
	fight.display_name = "首领守阵"
	fight.enemy_slots.assign([2,5,8])
	fight.enemy_characters.assign([RunFlowState.STARTER_ROSTER.characters[0], RunFlowState.STARTER_ROSTER.characters[1], RunFlowState.STARTER_ROSTER.characters[2]])
	fight.boss_slot = 5
	fight.difficulty = 90
	fight.challenge_chapter = 3
	fight.after_cache = true
	fight.rebirth_slot = 2
	fight.battle_buffs.assign([&"damage",&"bastion",&"rebirth"])
	fight.order = {"slot":2,"attack":40,"cover":31,"guard":true,"health":1.45,"kind":"drum"}
	var distinct := {}
	for kind: String in ORDERS.TYPES:
		var order := fight.order.duplicate()
		order.kind = kind
		marks.configure(order,[])
		var button: Button = marks.get_child(0)
		var description := inspect(button)
		check(description.title == ORDERS.NAMES[kind]+"令" and description.command,"Correct command name "+kind)
		check("+40%" in description.preview and "31%" in description.preview and "15%" in description.preview,"Actual order percentages and floored half cover "+kind)
		check("压制" in description.body and "将领首次阵亡" in description.body and "45%" in description.body,"Command counters and persistent health "+kind)
		distinct[[button.get_node("Insignia").command,button.get_node("Insignia").symbol]] = true
	for key: StringName in EncounterBuffCatalog.IDS:
		marks.configure({},[key])
		var button: Button = marks.get_child(0)
		var description := inspect(button)
		check(description.title == EncounterBuffCatalog.DATA[key][0] and not description.command,"Correct buff name "+String(key))
		check("应对" not in description.body and description.body == description.preview,"Buff facts only "+String(key))
		distinct[[button.get_node("Insignia").command,button.get_node("Insignia").symbol]] = true
	check(distinct.size() == EncounterBuffCatalog.IDS.size()+5,"Five flags and thirty seals including both triage keys")
	marks.present(fight)
	await settle()
	var drum: Button = marks.get_node("Order_drum")
	var point := drum.get_global_rect().get_center()
	hover(point)
	await create_timer(0.32).timeout
	check(guide.source == drum and not guide.pinned and "震鼓" in guide.heading.text,"Hover opens a short rule")
	pin(point)
	await settle()
	check(guide.pinned and "复生不恢复" in guide.body.get_parsed_text(),"Right click pins full text")
	guide.body.meta_hover_started.emit("command_lane")
	check(guide.note.visible and "同一横排" in guide.note.text,"Related terms can be read without leaving the card")
	hover(Vector2(5,5))
	await settle()
	check(guide.card.visible and root.get_visible_rect().encloses(guide.card.get_global_rect()),"Pinned card stays in view")
	await capture("locked")
	hover(point)
	pin(point)
	await settle()
	check(not guide.card.visible,"Second right click dismisses")
	marks.update_status("号令已暂停")
	check("已暂停" in inspect(drum).caption,"Flag reflects suppression")
	marks.update_status("号令已解除")
	check("已解除" in inspect(drum).caption,"Flag reflects dismissal")
	marks.queue_free()
	await settle()
	var party := fight.create_party()
	var units := INFO.entry_units(party,50)
	var guard := INFO.guard_for(fight,units)
	check(guard in [5,8],"Guard uses the strongest non-commander")
	var facts := INFO.details(fight,guard)
	check("首领战败" not in facts and "210%" not in facts and "震鼓" not in facts,"No duplicate command, combined forecast or extra heart penalty")
	for sample in ["复生 ×2","首轮攻击免疫","开箱后首战","额外出手","生命 +90%","双攻 +36%"]:
		check(sample in facts,"Public modifier "+sample)
	var preview := PREVIEW.new()
	root.add_child(preview)
	preview.setup(func(): pass)
	var node := RunMapNode.new()
	node.map_type = &"boss"
	node.encounter = fight
	preview.size = preview.present(node)
	await settle()
	var cell: Control = preview.grid.get_node("Slot2")
	var card := inspect(cell)
	check("将领" in card.caption and "复生 ×2" in card.caption and "属性来源" in card.body,"Map shows correct actor and sources")
	check("物攻" in card.body and "魔攻" in card.body and "格挡" in card.body and "命中" in card.body,"Full enemy stats")
	check(preview.details.text.begins_with(facts) and preview.details.scroll_active,"All effects in a scrollable map panel")
	await capture("map")
	GUIDE.pin(cell)
	node.map_type = &"unknown"
	preview.present(node)
	await settle()
	check(not guide.card.visible and preview.details.text.is_empty() and preview.marks.get_child_count()==0 and preview.grid.get_child_count()==0,"Unknown node clears pinned and visible data")
	check(node.resolved_type == &"","No room resolution")
	preview.queue_free()
	await settle()
	var context := RoomResult.new()
	context.available_roster.assign([0,1,2])
	var b = SCENE.instantiate()
	b.configure_run(fight,{2:0,5:1,8:2},67,context)
	root.add_child(b)
	await settle()
	var ui = b.formation_ui
	check(ui.effects.get_parsed_text()==facts and not b.has_method("first_round") and b.simulation.action_number==0,"Same facts before the fight with no projected turn")
	check(ui.marks.has_node("Order_drum") and ui.marks.has_node("Buff_rebirth"),"Both command and buff are inspectable in preparation")
	var enemy: BattleUnit = b.simulation.get_unit(&"enemy",2)
	check(INFO.fighter_numbers(enemy) in card.body,"Map and battle agree on actual stats")
	await capture("preparation")
	b.start_battle()
	var stage = b.stage
	stage.paused = true
	check(stage.marks.has_node("Order_drum") and stage.marks.has_node("Buff_bastion"),"Same flags in combat")
	var records := 0
	for i in 40:
		if b.simulation.phase == &"finished": break
		b._advance_battle(true)
	var history := "\n".join(stage.history)
	for event in b.simulation.events:
		if event.type != &"difficulty_triggered": continue
		records += 1
		check(event.message in history,"Each activation or skip reaches the journal: "+event.message)
	check(records > 0 and "首领战败 −2 心" not in history,"Journal includes difficulty rules and actual events")
	b.queue_free()
	guide.queue_free()
	await settle()
	print("THREAT_INSPECTION: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)
