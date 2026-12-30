extends "res://tests/run_market_tests.gd"
## This fixture grants known materials for gestures. Real supplies have a separate route test.
const Patterns := preload("res://scripts/skills/workshop_patterns.gd")
const REPORT := "res://.godot/opening-interaction/"
var visual := "--visual" in OS.get_cmdline_user_args()

func run() -> void:
	create_timer(100.0).timeout.connect(func(): push_error("Opening interaction timeout"); quit(1))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(REPORT))
	check(_atomic_moves(),"Inventory probes finished")
	for w in [1280,1920]:
		root.size = Vector2i(w,w*9/16)
		root.content_scale_size = root.size
		check(await _scenario(str(w)),"Interactive scenario finished")
	print("OPENING_INTERACTION_TESTS: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)

func _atomic_moves() -> bool:
	var bag := EquipmentInventory.new()
	var owners := {1:{},2:{}}
	for a: String in Patterns.PARTS:
		for b: String in Patterns.PARTS:
			var lhs := bag.acquire(a)
			var rhs := bag.acquire(b)
			var rev := bag.revision
			var initial := bag.snapshot()
			var plan := bag.move_plan(lhs,-1,-1,owners,rev,true,rhs)
			check(plan.definition == EquipmentInventory.recipe(a,b) and bag.snapshot() == initial,"Non-mutating pair "+a+b)
			check(not bag.move(lhs,-1,-1,owners,rev,true,lhs),"No self fuse")
			check(not bag.move(lhs,-1,-1,owners,rev-1,true,rhs),"No stale fuse")
			check(not bag.move(lhs,2,0,owners,rev,true,rhs),"Destination still owns second ingredient")
			check(bag.snapshot() == initial and bag.revision == rev,"Rejected pair is atomic")
			check(bag.move(lhs,-1,-1,owners,rev,true,rhs),"Drag fuse")
			check(bag.instances[plan.result].definition == plan.definition and bag.revision == rev+1,"One transaction")
			check(not bag.move(rhs,-1,-1,owners,rev+1,true,lhs),"Spent ingredients")
	var hand := bag.acquire("C07")
	var guard := bag.acquire("C03")
	var hat := bag.acquire("E01")
	var other := bag.acquire("R09")
	check(bag.move(hand,2,2,owners,bag.revision,true),"Transferred ingredient")
	check(bag.move(guard,1,2,owners,bag.revision,true),"Equipped ingredient")
	check(bag.move(hat,1,0,owners,bag.revision,true),"Keep hat")
	check(bag.move(other,1,1,owners,bag.revision,true),"Keep weapon")
	check(bag.quick_slot(hand,1,true) == 2,"Full hero can combine")
	var predicted := bag.move_plan(hand,1,0,owners,bag.revision,true,hat)
	check(predicted.slot == 2 and predicted.partner == guard,"Preview uses the component slot")
	check(bag.move(hand,1,0,owners,bag.revision,true,hat),"Combine worn + worn")
	check(bag.at(1,0) == hat and bag.at(1,1) == other and bag.at(2,2) == -1,"Keep unrelated finished gear")
	check(bag.at(1,2) == predicted.result and bag.instances[predicted.result].definition == "R12","Product stays on hero")
	check(bag.quick_slot(bag.acquire("E01"),1,true) == -1,"Do not silently replace")
	var recruit := RunUnit.create(RunFlowState.STARTER_ROSTER.characters[1],&"test_entry")
	bag.apply_to(recruit,1)
	check(recruit.entry_morale_bonus == 50,"Entry bonus applied")
	var extra := bag.acquire("E05")
	check(bag.move(extra,1,0,owners,bag.revision,true),"Second opener")
	bag.apply_to(recruit,1)
	check(recruit.entry_morale_bonus == 50 and bag.morale_bonus(1) == 100,"No 150 from equipment stacking")
	recruit.imprints.ultimate = "蓄势"
	var fighter := BattleUnit.create_from_run(recruit,&"ally:2",&"ally",&"2")
	check(fighter.current_morale == 100 and fighter.morale_capacity == 150,"Charged limit on a real loadout")
	bag.apply_to(recruit,2)
	check(recruit.entry_morale_bonus == 0 and recruit.item_bindings.is_empty(),"Reapply clears previous loadout")
	return true

func shot(label: String) -> void:
	if not visual: return
	await create_timer(0.34).timeout
	RenderingServer.force_draw(false)
	check(root.get_texture().get_image().save_png(REPORT+label+".png")==OK,"capture "+label)

func _find(gear, uid: int) -> Button:
	for item: Button in gear.targets:
		if item.is_visible_in_tree() and item.get_meta("gear_uid") == uid: return item
	return null

func _portrait(view: RecruitmentShopView, owner: int) -> Button:
	for box in view._team.get_children():
		if box.get_meta("party_owner",-1)==owner: return box.get_child(1)
	return null

func _drag_item(gear, button: Button, target: Control, label: String, product := "") -> void:
	var start := center(button)
	var point := center(target)
	await pointer(start,false,false)
	await pointer(start,true)
	await pointer(start+Vector2(27,12),true,false)
	check(root.gui_is_dragging(),"Native gear drag "+label)
	await pointer(point,true,false)
	await pointer(point+Vector2(1,1),true,false)
	await settle()
	check(gear._preview.visible,"Visible before drop "+label)
	if product != "":
		check(product in gear._preview.title.text and gear._preview.ingredients.visible,"Pair result "+label+" "+gear._preview.title.text)
	if label.begins_with("field-fusion-") or label.begins_with("hero-"):
		var receiving = _find(gear,7 if label.begins_with("field-fusion-") else 3)
		check(gear._highlight.get_global_rect().is_equal_approx(receiving.get_global_rect()),"Mark the actual occupied slot on fusion")
		check("自动合成" in gear._preview.outcome.text and "不可拆" in gear._preview.outcome.text,"Warn about auto-fusion before release")
	await shot(label)
	check(gear._preview.size.y < 360 and gear._preview.get_global_rect().end.y <= root.size.y,"Compact move preview "+label)
	await pointer(point,false)
	await settle()
	check(not gear._preview.visible,"Card dismissed "+label)

func _relic_estimates(flow: RunFlowState) -> void:
	var previous := flow.shop.owned.duplicate(true)
	var previous_slots := flow.player_layout.duplicate()
	var previous_ids := flow.relic_ids.duplicate()
	flow.relic_ids.assign([&"war_banner",&"cleave_mark"])
	var candidates := {}
	for i in RunFlowState.STARTER_ROSTER.characters.size():
		var def: CharacterDefinition = RunFlowState.STARTER_ROSTER.characters[i]
		var record := {"grade":0,"route":"","tier":0}
		for stage in 2:
			if stage == 1 and def.build_path.is_empty(): continue
			if stage == 1: record = {"grade":2,"route":"A","tier":2}
			var recruit := RecruitmentShop.make_recruit(def,record,StringName("candidate%d" % i))
			if recruit != null and RunFlowState.RELICS.cleave_eligible(recruit.get_basic_skill(),recruit.get_ultimate_skill()):
				candidates[i] = recruit
				flow.shop.owned[i] = record
				break
		if candidates.size() == 2: break
	check(candidates.size()==2,"Two real cleave candidates")
	if candidates.size()==2:
		var a: int = candidates.keys()[0]
		var b: int = candidates.keys()[1]
		for layout in [{5:b,2:a},{5:a,2:b}]:
			flow.player_layout = layout
			var sim := BattleSimulation.new()
			sim.formation = flow.active_formation()
			sim.rules = flow.act.battle_rules
			var enemy := RunUnit.create(RunFlowState.STARTER_ROSTER.characters[0],&"trial_enemy")
			check(sim.start({2:candidates[layout[2]],5:candidates[layout[5]]},{2:enemy},42,flow.relic_ids),"Relic preview fight")
			for slot: int in layout:
				var idx: int = layout[slot]
				var projected := flow.preview_morale(idx,candidates[idx])
				check(projected == sim.get_unit(&"ally",slot).current_morale,"Banner and vanguard match the live slot %d %s predicted=%d actual=%d" % [slot,candidates[idx].display_name,projected,sim.get_unit(&"ally",slot).current_morale])
		if candidates[b].display_name == "破晓英雄":
			var old := a
			a = b
			b = old
		flow.player_layout = {5:b}
		check(flow.preview_morale(a,candidates[a]) == 65 and flow.preview_morale(b,candidates[b]) == 90,"Reserve does not steal cleave bonus")
		candidates[b].entry_morale_bonus = 75
		candidates[b].imprints["ultimate"] = "蓄势"
		check(flow.preview_morale(b,candidates[b]) == 140,"Even full equipment with both relics needs another ten")
		flow.player_layout = {5:b,8:a}
		check(flow.preview_morale(b,candidates[b]) == 150,"A promoted ally can satisfy the missing condition")
	flow.shop.owned = previous
	flow.player_layout = previous_slots
	flow.relic_ids = previous_ids

func _scenario(key: String) -> bool:
	var screen = SCENE.instantiate()
	root.add_child(screen)
	screen.start_new_run("workshop-30")
	var flow: RunFlowState = screen.flow
	await settle()
	await click(screen.find_child("Choose_counter_bastion",true,false))
	_relic_estimates(flow)
	var shop := flow.shop
	var bag := shop.equipment
	var view: RecruitmentShopView = screen.shop_view
	for index in [1,2,0,4,5,6]: shop.owned[index] = {"grade":0,"route":"","tier":0}
	flow.player_layout = {2:1,5:2,4:0,6:4,8:5}
	flow.player_promotions = shop.owned.duplicate(true)
	flow.workshop.stamps = 2
	for pair in [[1,"传令"],[2,"蓄势"]]:
		check(flow.workshop_action("forge",[pair[0],"ultimate",pair[1]],flow.run_id,flow.visit_id,shop.revision,bag.revision),"Engrave "+pair[1])
	for part in ["C03","C07","C07","C07","C02","C01","C14","C01","C02"]:
		bag.acquire(part)
	view.sync()
	await settle()
	await _drag_item(view.gear,_find(view.gear,2),_find(view.gear,1),"tray-"+key,bag.catalog.R12.display_name)
	check(bag.instances.has(10) and bag.instances[10].definition=="R12","Fuse in tray")
	if not bag.instances.has(10): return false
	await _drag_item(view.gear,_find(view.gear,10),_portrait(view,1),"shop-"+key)
	check(bag.at(1,0) == 10,"Drop product on real portrait")
	(view._bag.get_parent() as ScrollContainer).ensure_control_visible(_find(view.gear,3))
	await settle()
	await click(_find(view.gear,3))
	await click(_portrait(view,2))
	check(bag.at(2,0)==3,"Two clicks equip")
	await _drag_item(view.gear,_find(view.gear,4),_portrait(view,2),"hero-"+key,bag.catalog.E05.display_name)
	check(bag.at(2,0)==11 and bag.instances[11].definition=="E05","Second ingredient combines automatically")
	await click(_find(view.gear,5))
	await pointer(center(_find(view.gear,6)),false,false)
	await settle()
	check(view.gear._preview.visible and view.gear._preview.ingredients.visible,"Click preview")
	await click(_find(view.gear,6))
	check(bag.instances.has(12) and bag.instances[12].definition=="E06","Two clicks synthesize")
	await shot("market-"+key)
	view.leave_shop()
	screen.select_node(flow.get_available_nodes()[0])
	screen.confirm_enter()
	await settle()
	var battle = screen.battle_view
	var editor = battle.formation_ui
	var gear = editor.gear
	check(battle.simulation.action_number == 0,"No live turn consumed by preview")
	await click(_find(gear,7))
	check(gear.selected==7,"Selected before visiting shop")
	await click(editor.shop_button)
	await click(view._leave)
	check(gear.selected<0 and not gear._preview.visible and bag.at(0,0)<0,"Returning from a shop never auto-applies the previous selection")
	await settle()
	await _drag_item(gear,_find(gear,7),battle._cells[&"ally"][4],"field-"+key)
	check(bag.at(0,0)==7,"Drop on deployed character")
	await _drag_item(gear,_find(gear,8),battle._cells[&"ally"][4]._items[2],"field-fusion-"+key,bag.catalog.R09.display_name)
	check(bag.at(0,0)==13 and bag.at(0,2)==-1,"Empty slot redirects to component")
	check(battle._room_context.equipment_snapshot==bag.snapshot(),"Context updated before start")
	editor.open_editor()
	await settle()
	await _drag_item(gear,_find(gear,9),battle._roster_buttons[6],"bench-"+key)
	check(bag.at(6,0)==9,"Bench portrait accepts gear")
	check(not editor.inspect_popup.visible,"No inspector during transfer")
	editor.finish_editing()
	await settle()
	await shot("plan-"+key)
	var preview: Dictionary = preload("res://scripts/ui/opening_forecast.gd").build(battle._new_simulation())
	check(preview.entries[&"ally:2"].morale == 100,"Front starts with an ultimate")
	check(preview.entries[&"ally:5"].threshold == 150 and preview.entries[&"ally:5"].morale < 150,"Rear awaits help")
	var public_rules: String = editor.effects.text
	check(not battle.has_method("first_round") and "蓄势" not in public_rules,"Keep the handoff out of the enemy summary")
	check(battle.simulation.action_number == 0 and not flow.shop.equipment.instances.is_empty(),"Preview has no side effects")
	check(battle.place_character(2,4),"Swap out of lane")
	check(editor.effects.text == public_rules,"Changing lanes does not show a predicted damage difference")
	check(battle.place_character(2,5),"Restore lane")
	check(editor.effects.text == public_rules,"Same encounter has the same rules")
	var initial := bag.snapshot()
	battle.start_battle()
	battle.stage.paused = true
	check(not flow.move_equipment(10,-1,-1,bag.revision,flow.run_id),"No combat edits")
	for i in preview.actions.size():
		var expected: Dictionary = preview.actions[i]
		battle._advance_battle(true)
		var actual: Dictionary = {}
		for e: Dictionary in battle.simulation.events:
			if e.type in [&"attack",&"skill",&"action_skipped"]: actual = e
		for field in ["type","actor","source","extra_kind","target","ultimate","actor_morale_before","hp_lost","hp_after","targets"]:
			check(expected.get(field)==actual.get(field),"Forecast agrees: "+str(i)+" "+field)
		if actual.get("extra_kind")==&"imprint":
			check(actual.actor == &"ally:5" and actual.ultimate and actual.actor_morale_before==150,"Immediate 150 cast")
			battle.stage.time = battle.stage.impact + 0.25
			battle.stage.queue_redraw()
			await shot("chain-"+key)
	check(initial==bag.snapshot(),"No preview reward or gear progress")
	check("锻印·传令" in str(battle.stage.history) and "锻印·蓄势" in str(battle.stage.history),"Action history explains both")
	screen.queue_free()
	await settle()
	return true
