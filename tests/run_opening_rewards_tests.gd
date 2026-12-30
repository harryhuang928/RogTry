extends SceneTree
## First two fights use real purchases and simulation. Later reward ledgers inject
## victories so both paths see all chapters independent of the player's build.
const ACT := preload("res://data/run/first_act.tres")
const SECOND := preload("res://scripts/run/second_act_content.gd")
const THIRD := preload("res://scripts/run/third_act_content.gd")
const ADVENTURE := preload("res://scenes/run/adventure.tscn")
const OUT := "res://../../outputs/RogTry-opening-rewards-20261230/"
var checks := 0
var failures := 0
var rounds := {1: [], 3: []}
var action_counts := {1: [], 3: []}
var drops := {}
var choices_used := [0, 0, 0]

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func campaign(key: String, relic := &"war_banner") -> RunFlowState:
	var flow := RunFlowState.new()
	check(flow.start_campaign([ACT, SECOND.create_act(), THIRD.create_act()], key), "Generate " + key)
	check(flow.choose_opening_relic(relic, flow.run_id), "Opening relic")
	return flow

func buy_team(flow: RunFlowState, size: int) -> void:
	var shop := flow.shop
	for slot in shop.offers.size():
		if shop.owned.size() >= size: break
		var q := shop.quote(slot)
		if not q.is_empty() and q.kind == "招募":
			check(flow.buy_character(slot, shop.revision, flow.run_id), "Pay for C hire")

func play(flow: RunFlowState) -> BattleSimulation:
	var party := {}
	for slot: int in flow.player_layout:
		var index: int = flow.player_layout[slot]
		var unit := RecruitmentShop.make_recruit(flow.STARTER_ROSTER.characters[index], flow.shop.owned[index], StringName("opening-%d" % index))
		flow.shop.equipment.apply_to(unit, index)
		party[slot] = unit
	var sim := BattleSimulation.new()
	sim.formation = flow.active_formation()
	sim.rules = flow.act.battle_rules
	check(sim.start(party, flow.current_encounter().create_party(), flow.battle_seed(), flow.relic_ids), "Start combat")
	for step in 1500:
		if sim.phase != &"running": break
		sim.step()
	return sim

func first_fights(key: String, team_size: int, refresh: bool) -> Array:
	var flow := campaign(key)
	var shop := flow.shop
	buy_team(flow, team_size)
	if refresh: check(flow.refresh_shop(shop.revision, flow.run_id), "Refresh independently of loot")
	var items := []
	for row in [1, 2]:
		check(flow.close_shop(shop.revision, flow.run_id), "Exit shop")
		var choices := flow.get_available_nodes()
		for id in choices:
			var node := flow.inspect_node(id)
			check(node.map_type == &"monster" and node.row == row and node.opening_gold == 26 + row, "All opening paths are reward battles")
		check(flow.enter_node(choices[0]) and flow.begin_battle(), "Begin opening fight")
		var sim := play(flow)
		check(sim.result == &"ally", "Opening victory %s row %s team %s" % [key,row,flow.player_layout])
		if sim.result != &"ally": return []
		rounds[team_size].append(sim.round_number)
		action_counts[team_size].append(sim.action_number)
		if key == "supply-19" and team_size == 1:
			check(sim.get_unit(&"ally",2).definition_id == &"escort", "Real single-escort reproduction")
			check(sim.round_number <= 10 and sim.action_number <= 30, "Avoid the 21-round double-guard stall")
			print("SUPPLY_19 row=", row, " rounds=", sim.round_number, " actions=", sim.action_number)
		var before := shop.gold
		var result := flow.make_result(&"victory")
		result.equipment_metrics = EquipmentInventory.battle_metrics(sim, flow.STARTER_ROSTER)
		check(flow.await_result(result) and flow.complete_room(result), "Settle victory")
		check(flow.phase == &"shopping" and shop.is_open and shop.gold == before + 26 + row, "Victory opens the existing shop and pays exactly once")
		var drop: Dictionary = flow.visit_history[-1].part_drop
		var bag := shop.equipment
		var item: Dictionary = bag.instances[drop.instance]
		check(item.definition == drop.definition and item.owner == -1 and item.slot == -1, "Drop is idle in inventory")
		check(bag.catalog[drop.definition].display_name in flow.workshop.receipt, "Item is named in the receipt")
		check(flow.workshop.supplies == row and flow.workshop.stamps == 1, "Deferred choice survives both fights")
		check(not flow.complete_room(result) and bag.instances.size() == row and shop.gold == before + 26 + row, "Stale confirmation cannot repeat loot")
		items.append(drop.definition)
		if not refresh: drops[drop.definition] = drops.get(drop.definition, 0) + 1
	if not refresh: equip_for_opening_ultimate(flow)
	return items

func equip_for_opening_ultimate(flow: RunFlowState) -> void:
	var shop := flow.shop
	var bag := shop.equipment
	var available := bag.loose_parts()
	var selected := []
	for part in ["C03", "C07"]:
		var matches := available.filter(func(uid): return bag.instances[uid].definition == part)
		if matches.is_empty():
			check(flow.workshop_action("claim", [part], flow.run_id, flow.visit_id, shop.revision, bag.revision), "Fill missing recipe input")
			selected.append(bag.loose_parts()[-1])
		else: selected.append(matches[0])
	choices_used[2 - flow.workshop.supplies] += 1
	check(flow.workshop_action("combine", selected, flow.run_id, flow.visit_id, shop.revision, bag.revision), "Combine the opening recipe")
	var uid: int = bag.instances.keys()[-1]
	var owner: int = flow.player_layout.values()[0]
	check(bag.instances[uid].definition == "R12" and flow.move_equipment(uid, owner, 0, bag.revision, flow.run_id), "Wear the completed item")
	var unit := RecruitmentShop.make_recruit(flow.STARTER_ROSTER.characters[owner], shop.owned[owner], &"opener")
	bag.apply_to(unit, owner)
	var fighter := BattleUnit.create_from_run(unit, &"ally:2", &"ally", &"2", -1, flow.act.battle_rules.initial_morale)
	check(fighter.current_morale == 100 and fighter.ultimate_threshold == 100, "100 morale with no shop refresh")

func workshop(flow: RunFlowState, action: String, params: Array) -> void:
	check(flow.workshop_action(action, params, flow.run_id, flow.visit_id, flow.shop.revision, flow.shop.equipment.revision), "Paid workshop action " + action)

func command_path() -> void:
	# Reproduce one legal early route. No event choice, victory or item is injected.
	var flow := campaign("supply-4", &"counter_bastion")
	var shop := flow.shop
	var bag := shop.equipment
	for slot in [0,3,2]:
		check(flow.buy_character(slot, shop.revision, flow.run_id), "Buy visible C card")
	for id in [&"r01_c1", &"r02_c2"]:
		check(flow.close_shop(shop.revision, flow.run_id) and flow.enter_node(id) and flow.begin_battle(), "Enter supply battle")
		var sim := play(flow)
		check(sim.result == &"ally", "Earn the drop")
		if sim.result != &"ally": return
		var result := flow.make_result(&"victory")
		result.equipment_metrics = EquipmentInventory.battle_metrics(sim, flow.STARTER_ROSTER)
		check(flow.await_result(result) and flow.complete_room(result), "Earned supply settlement")
	check(shop.gold == 60 and flow.workshop.supplies == 2 and flow.workshop.stamps == 1, "First two rewards")
	check(flow.close_shop(shop.revision, flow.run_id) and flow.enter_node(&"r03_c3"), "Travel to third stop")
	check(flow.current_event() != null and flow.current_event().id == &"field_reforge", "Natural field forge")
	check(flow.choose_event(&"stamp", flow.run_id, flow.visit_id) and flow.complete_room(flow.make_result(&"completed")), "Second stamp")
	check(flow.reopen_shop(flow.run_id, flow.visit_id) and flow.workshop.stamps == 2, "Open real workshop")
	for i in 2: workshop(flow, "claim", ["C07"])
	var inputs := bag.loose_parts()
	check(inputs.map(func(uid): return bag.instances[uid].definition) == ["C03","C07","C07","C07"], "Two natural and two selected inputs")
	if inputs.size() != 4: return
	var front: int = flow.player_layout[2]
	var rear: int = flow.player_layout[5]
	for pair in [[0,front,"R12","传令"],[2,rear,"E05","蓄势"]]:
		workshop(flow, "combine", inputs.slice(pair[0],pair[0]+2))
		var product: int = bag.instances.keys()[-1]
		check(bag.instances[product].definition == pair[2] and flow.move_equipment(product, pair[1], 0, bag.revision, flow.run_id), "Equip " + pair[2])
		workshop(flow, "forge", [pair[1],"ultimate",pair[3]])
	check(flow.workshop.stamps == 0 and bag.morale_bonus(front) == 50 and bag.morale_bonus(rear) == 50, "Two equipped characters and two imprints")
	check(flow.close_shop(shop.revision, flow.run_id) and flow.enter_node(&"r04_c2") and flow.begin_battle(), "First possible combat after two stamps")
	var battle := play(flow)
	check(battle.events.any(func(e): return e.type == &"imprint_triggered" and e.phase == "command" and e.morale == 50 and e.target == &"ally:5"), "The command fills the missing 50 morale")
	var attacks := battle.events.filter(func(e): return e.type in [&"attack",&"skill"] and e.team == &"ally")
	check(attacks.size() >= 2, "Two actors had an opportunity")
	if attacks.size() < 2: return
	check(attacks[0].actor == &"ally:2" and attacks[0].actor_morale_before == 100 and attacks[0].ultimate, "Command from 100 morale")
	check(attacks[1].actor == &"ally:5" and attacks[1].ultimate and attacks[1].morale_spent == 150 and attacks[1].extra_kind == &"imprint"
		and attacks[0].root_action == attacks[1].root_action and not attacks[1].consumes_normal, "Charge consumes 150 on the command action")
	print("COMMAND_PATH lineup=", flow.player_layout, " items=", bag.instances, " gold=", shop.gold, " result=", battle.result,
		" actions=", attacks[0].action, "/", attacks[1].action, " morale=", attacks[0].actor_morale_before, "/", attacks[1].actor_morale_before)

func next_node(flow: RunFlowState, hunt: bool) -> StringName:
	var ids := flow.get_available_nodes()
	for kind in ([&"elite",&"unknown",&"monster"] if hunt else [&"monster",&"unknown",&"elite"]):
		for id in ids:
			if flow.inspect_node(id).map_type == kind: return id
	return ids[0]

func event_choice(flow: RunFlowState, hunt: bool) -> bool:
	var choices := flow.event_choices().filter(func(option: Dictionary) -> bool: return option.enabled)
	if choices.is_empty(): return true
	for id in ([&"hunt",&"supply",&"weapon",&"guard",&"keep",&"buckler"] if hunt else [&"gold",&"stamp"]):
		for option in choices:
			if option.id == id: return flow.choose_event(id, flow.run_id, flow.visit_id)
	return flow.choose_event(choices[0].id, flow.run_id, flow.visit_id)

func event_supply_audit() -> void:
	# Isolate every authored event using the same workshop offer path as a real visit.
	var visited := 0
	var grants := 0
	for chapter: ActDefinition in [ACT, SECOND.create_act(), THIRD.create_act()]:
		var flow := RunFlowState.new()
		check(flow.start_campaign([chapter], "supply-events") and flow.choose_opening_relic(&"war_banner", flow.run_id), "Audit " + String(chapter.id))
		workshop(flow,"claim",["C03"])
		var bag := flow.shop.equipment
		for template in chapter.events:
			visited += 1
			var offers := RunFlowState.EVENT_CHOICES.new()
			offers.prepare(template.duplicate(), flow)
			var views := offers.views(flow)
			for index in offers.proposals.size():
				var option: Dictionary = offers.proposals[index]
				check(option.kind not in [&"equipment_bundle",&"reforge"] and option.get("parts",0) <= 1, "No legacy bundles in " + String(template.id))
				if option.kind != &"equipment": continue
				check(option.equipment in flow.workshop.PARTS and option.cost == 0 and views[index].equipment_ids == [option.equipment], "One visible free component")
				check("散件" in views[index].description and "支付0" not in views[index].description, "Event preview names the component")
				var before := bag.instances.size()
				var result := offers.commit(option.id, flow)
				check(bag.instances.size() == before + 1 and bag.instances.values()[-1].definition == option.equipment and bag.instances.values()[-1].owner == -1, "Event delivers exactly the displayed component")
				check("已入装备栏" in result.get("text","") and bag.catalog[option.equipment].display_name in result.text, "Event receipt matches preview")
				grants += 1
	check(visited == 18 and grants == 11, "Audit all campaign event templates and every direct offer, including last-forge boots")

func ledger(key: String, hunt: bool) -> Array:
	var flow := campaign(key)
	buy_team(flow, 1)
	var shop := flow.shop
	var parts := 0
	var elite_count := 0
	var spending := 15
	var stamps := [0, 0, 0]
	for step in 200:
		match flow.phase:
			&"shopping": check(flow.close_shop(shop.revision, flow.run_id), "Leave shop")
			&"choosing": check(flow.enter_node(next_node(flow, hunt)), "Advance one legal edge")
			&"in_room":
				var stock_before := shop.equipment.instances.size() + flow.workshop.supplies
				var before := flow.workshop.stamps
				var gold := shop.gold
				check(event_choice(flow, hunt) and flow.complete_room(flow.make_result(&"completed")), "Commit event")
				stamps[flow.act_index] += flow.workshop.stamps - before
				spending += int(flow.visit_history[-1].get("event_choice",{}).get("gold_spent",0))
				if flow.current_room_type() == &"treasure":
					check(shop.equipment.instances.size() + flow.workshop.supplies == stock_before, "Treasure adds no extra parts")
					check(shop.gold == gold + flow.act.treasure_gold, "Both kinds of treasure pay gold once")
					check(flow.visit_history[-1].has("relic_reward") and flow.event_choices().is_empty(), "A fixed or hidden treasure pays only the chosen relic")
			&"preparing_battle":
				var node := flow.inspect_node(flow.current_node_id)
				if flow.act_index > 0:
					check(node.opening_gold == 0 and flow.current_encounter().enemy_slots.size() >= 6, "Later chapters retain full lineups")
				var elite := flow.current_room_type() == &"elite"
				var expected := node.opening_gold > 0 or (elite and flow.workshop.first_elite)
				var before := flow.workshop.stamps
				var expected_choices := flow.workshop.supplies + int((node.opening_gold > 0 and node.row == 2) or (elite and flow.workshop.bounty))
				var gold := shop.gold + flow.battle_gold(node, flow.current_room_type())
				if elite: elite_count += 1
				check(flow.begin_battle(), "Ledger battle")
				var result := flow.make_result(&"victory")
				check(flow.await_result(result) and flow.complete_room(result), "Ledger settlement")
				check(flow.visit_history[-1].has(&"part_drop") == expected, "Only the designated fights drop parts")
				check(shop.gold == gold and flow.workshop.supplies == expected_choices, "Battle preview and bounty match payment")
				check(flow.workshop.stamps == before + int(node.row == 1), "Each act's first fight adds exactly one imprint")
				stamps[flow.act_index] += flow.workshop.stamps - before
				check(("已入装备栏" in flow.workshop.receipt) == expected, "Receipt is cleared on ordinary victories")
				if expected: parts += 1
			&"between_acts":
				var prior := flow.workshop.supplies
				check(flow.advance_act(flow.run_id, flow.act.id), "Advance act")
				check(flow.workshop.supplies == prior and flow.workshop.first_elite and not flow.workshop.bounty, "No repeated starting grant")
			&"choosing_relic": check(flow.choose_opening_relic(&"war_banner", flow.run_id, flow.visit_id), "Keep relic")
			&"won":
				check(parts <= 5 and flow.workshop.stamps >= 3, "At most five automatic drops over three acts")
				check(stamps.min() >= 1 and stamps[0]+stamps[1]+stamps[2] == flow.workshop.stamps, "Stamped choices carry across chapters")
				return [shop.equipment.instances.size() + flow.workshop.supplies, parts, elite_count, shop.gold + spending, stamps]
			_: break
	check(false, "Ledger should finish " + key + ": " + String(flow.phase))
	return [0, 0, 0, 0]

func capture(name: String) -> void:
	await create_timer(0.58).timeout
	await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path(OUT).simplify_path()
	DirAccess.make_dir_recursive_absolute(path)
	check(root.get_texture().get_image().save_png(path.path_join(name+".png")) == OK, "Save " + name)

func show_scene() -> void:
	var ui = ADVENTURE.instantiate()
	root.add_child(ui)
	ui.start_new_run("supply-1")
	await process_frame
	ui.relic_view.find_child("Choose_war_banner", true, false).pressed.emit()
	var flow: RunFlowState = ui.flow
	buy_team(flow, 3)
	for row in [1,2]:
		ui.shop_view.leave_shop()
		var id := flow.get_available_nodes()[0]
		ui.select_node(id)
		await capture("opening-map-%d" % row)
		check("补给战" in ui.map_ui.preview_title.text and "随机散件" in ui.map_ui.preview_text.text, "Reward preview on the existing map")
		check(ui.map_ui.reward_icon.visible and ui.map_ui.reward_amount.text == "+%d" % ui.flow.inspect_node(ui.selected_id).opening_gold, "Reward amount appears beside its coin")
		ui.confirm_enter()
		await process_frame
		var battle = ui.battle_view
		battle.start_battle()
		battle.get_node("ActionTimer").stop()
		for step in 1000:
			if battle.mode != &"battle": break
			battle._advance_battle()
		check(battle.mode == &"result" and battle.simulation.result == &"ally", "Native opening victory")
		battle.return_to_formation()
		await capture("opening-shop-%d" % row)
		check(flow.phase == &"shopping" and "已入装备栏" in ui.shop_view._notice.text, "No claim prompt after settlement")
	ui.queue_free()
	await process_frame

func run() -> void:
	if "--visual" in OS.get_cmdline_user_args():
		await show_scene()
		print("OPENING_VISUAL: %d checks, %d failures" % [checks, failures])
		quit(1 if failures else 0)
		return
	command_path()
	event_supply_audit()
	for i in 24:
		var key := "supply-%d" % i
		var a := first_fights(key, 3, false)
		var b := first_fights(key, 1, true)
		check(a == b, "Same path and seed reproduce loot across different purchases and refreshes")
	for n in rounds:
		var values: Array = rounds[n]
		var turns: Array = action_counts[n]
		print("OPENING hires=", n, " battles=", values.size(), " mean rounds=", float(values.reduce(func(a,b): return a+b,0))/maxi(1,values.size()), " max=",values.max(),
			" first-round wins=", values.count(1), " mean actions=", float(turns.reduce(func(a,b): return a+b,0))/maxi(1,turns.size()), " max=",turns.max(), " drops=", drops)
	print("R12 opening claims used [0,1,2]=", choices_used)
	for hunt in [false, true]:
		var samples := []
		for i in 12:
			samples.append(ledger("supply-%d" % i, hunt))
		print("SUPPLY_LEDGER hunt=",hunt," [parts,automatic,elites,grossGold,stampsByAct]=",samples)
	print("OPENING_REWARDS_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
