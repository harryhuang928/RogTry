extends SceneTree

const ROSTER := preload("res://data/characters/starter_roster.tres")
const ACT := preload("res://data/run/first_act.tres")
const ADVENTURE := preload("res://scenes/run/adventure.tscn")
const FORMATION := preload("res://data/battle/block_formation.tres")
const RULES := preload("res://data/battle/prototype_battle_rules.tres")
var checks := 0
var failures := 0
var battles := 0

func _initialize() -> void:
	call_deferred(&"run")

func run() -> void:
	create_timer(120).timeout.connect(func() -> void: push_error("Equipment test timeout"); quit(1))
	var cases := [&"catalog_and_stats", &"shop_transactions", &"locks_and_random", &"three_slots_and_transfer", &"growth_caps", &"quests_and_bench", &"event_deduplication", &"real_battle_metrics", &"real_growth_commit", &"result_lifecycle", &"ui_and_battle", &"reset_and_stale_callbacks"]
	for test: StringName in cases:
		if await call(test) != true:
			failures += 1
			push_error("Test did not finish: " + String(test))
	print("EQUIPMENT_TESTS: %d cases, %d checks, %d battles, %d failures" % [cases.size(), checks, battles, failures])
	quit(1 if failures else 0)

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func owned() -> Dictionary:
	return {0: {"grade": 0, "tier": 0, "route": ""}, 1: {"grade": 0, "tier": 0, "route": ""}, 2: {"grade": 0, "tier": 0, "route": ""}}

func metrics(crits: int = 0, ultimates: int = 0, blocks: int = 0, kills: int = 0, targets: int = 0, taken: int = 0, alive: bool = true) -> Dictionary:
	return {1: {"crits": crits, "ultimates": ultimates, "blocks": blocks, "kills": kills, "targets": targets, "taken": taken, "alive": alive}}

func new_shop(seed_value: String = "equipment") -> RecruitmentShop:
	var shop := RecruitmentShop.new()
	shop.initialize(ROSTER, RunRandom.create_rng(seed_value, &"test", &"recruitment"), RunRandom.create_rng(seed_value, &"test", &"equipment"))
	shop.open_shop(true)
	return shop

func equip(inv: EquipmentInventory, id: String, owner: int = 1, slot: int = 0) -> int:
	var uid := inv.acquire(id)
	check(inv.move(uid, owner, slot, owned(), inv.revision), "Fixture equips " + id)
	return uid

func catalog_and_stats() -> bool:
	var inv := EquipmentInventory.new()
	check(inv.catalog.size() == 54, "All 54 definitions loaded")
	var counts := {"散件":0,"成装":0}
	var restricted := 0
	var growth := 0
	var quests := 0
	for id: String in inv.catalog:
		var definition: EquipmentDefinition = inv.catalog[id]
		check(definition.validation_errors().is_empty(), "Valid definition " + id)
		counts[definition.quality] += 1
		restricted += int(not definition.shop_allowed)
		growth += int(definition.kind == "growth")
		quests += int(definition.kind == "quest")
		check(definition.price == {"散件": 12, "成装": 24}[definition.quality], "Catalog price " + id)
		var original := definition.stats.duplicate(true)
		var uid := equip(inv, id)
		var recruit := RunUnit.create(ROSTER.characters[1], &"catalog")
		var base := recruit.get_stats()
		for mature: bool in [false, true]:
			inv.instances[uid].layers = 6 if mature else 0
			inv.instances[uid].completed = mature
			inv.apply_to(recruit, 1)
			var actual := recruit.get_stats()
			for key: String in EquipmentDefinition.STAT_NAMES:
				var stat := StringName(EquipmentDefinition.STAT_NAMES[key])
				var delta := float(definition.stats.get(key, 0)) + (float(definition.reward.get(key, 0)) if mature else 0.0)
				if stat in UnitStats.RATE_FIELDS: delta /= 100.0
				check(is_equal_approx(float(actual.get(stat)), float(base.get(stat)) + delta), "Applied " + id + " " + key)
		check(definition.stats == original, "Shared template unchanged " + id)
		check(inv.move(uid, -1, -1, owned(), inv.revision), "Unequip " + id)
		inv.apply_to(recruit, 1)
		check(recruit.get_stats().physical_attack == base.physical_attack and recruit.get_stats().max_hp == base.max_hp, "Removed stats without drift " + id)
	check(counts == {"散件":18,"成装":36} and restricted == 9 and growth == 3 and quests == 3, "Catalog composition")
	return true

func shop_transactions() -> bool:
	var shop := new_shop()
	shop.equipment_offers = ["C01", "R01", "E01"]
	shop.gold = 20
	check(not shop.buy_equipment(0, shop.revision) and shop.gold == 20, "Cannot strand empty roster below 15 gold")
	shop.owned = owned()
	var version := shop.revision
	check(shop.buy_equipment(0, version) and shop.gold == 8 and shop.equipment.instances.size() == 1, "Purchase exact price and one independent instance")
	check(not shop.buy_equipment(0, version) and shop.gold == 8, "Repeated/stale purchase rejected")
	check(not shop.buy_equipment(1, shop.revision) and shop.gold == 8, "Unaffordable is atomic")
	check(not shop.buy_equipment(-1, shop.revision), "Invalid slot")
	shop.gold = 100
	shop.equipment_offers[0] = "R11"
	check(not shop.buy_equipment(0, shop.revision), "Restricted dodge is not sold")
	shop.equipment_offers[0] = "C01"
	check(shop.buy_equipment(0, shop.revision) and shop.equipment.instances.size() == 2, "Duplicate definitions produce distinct instances")
	check(shop.equipment.move(1,1,0,shop.owned,shop.equipment.revision), "Equip before paid promotion")
	var before := shop.equipment.snapshot()
	for card: Dictionary in shop.stock:
		if card.index == 1 and card.grade == 0:
			shop.offers.assign([card.duplicate(true),{},{},{},{}])
			break
	check(shop.buy(0,shop.revision,&"A") and before == shop.equipment.snapshot(), "Real paid promotion retains equipment and progress")
	shop.close_shop()
	check(not shop.buy_equipment(1, shop.revision), "Closed shop rejects purchase")
	return true

func locks_and_random() -> bool:
	var a := new_shop("lock")
	var b := new_shop("lock")
	var plain := RecruitmentShop.new()
	plain.initialize(ROSTER, RunRandom.create_rng("lock", &"test", &"recruitment"))
	plain.open_shop(true)
	check(a.offers == plain.offers and a.equipment_offers == b.equipment_offers, "Independent equipment stream preserves character draws")
	a.gold = 100
	a.equipment_offers = ["G01", "C01", "R01"]
	check(a.toggle_equipment_lock(0, a.revision), "Lock equipment")
	var old_gold := a.gold
	check(a.refresh(a.revision) and a.gold == old_gold - 1 and a.equipment_offers[0] == "G01", "Shared refresh charges once and retains locked gear")
	a.close_shop()
	a.open_shop()
	check(a.equipment_offers[0] == "G01" and a.equipment_locked == [0] and a.refresh_cost() == 1, "Lock persists between shops and fee resets")
	for slot in range(a.offers.size()): a.locked.append(slot)
	check(a.refresh(a.revision), "Can refresh equipment while all characters locked")
	a.equipment_locked = [0, 1, 2]
	old_gold = a.gold
	check(not a.refresh(a.revision) and a.gold == old_gold, "Everything locked means no payment")
	a.equipment_locked.clear()
	a.locked.clear()
	a.gold = 100000
	for roll in range(120):
		a.refresh(a.revision)
		for id: String in a.equipment_offers: check(a.equipment.catalog[id].shop_allowed, "Restricted gear never enters weighted pool")
	return true

func three_slots_and_transfer() -> bool:
	var inv := EquipmentInventory.new()
	var a := equip(inv, "C01")
	var b := equip(inv, "C04", 1, 1)
	var c := equip(inv, "C07", 1, 2)
	var d := inv.acquire("G01")
	check(not inv.move(d, 1, 3, owned(), inv.revision), "Fourth slot forbidden")
	check(not inv.move(d, 99, 0, owned(), inv.revision), "Unowned hero forbidden")
	check(not inv.move(d, -1, 0, owned(), inv.revision), "Inventory location is canonical")
	var before := inv.snapshot()
	check(not inv.move(d, 1, 0, owned(), inv.revision-1) and before == inv.snapshot(), "Stale move is atomic")
	check(inv.move(d, 1, 0, owned(), inv.revision) and inv.instances[a].owner == -1, "Replacement returns old item to inventory")
	inv.instances[d].layers = 3
	inv.instances[d].progress = 1
	check(inv.move(d, 2, 2, owned(), inv.revision) and inv.instances[d].layers == 3 and inv.instances[d].progress == 1, "Transfer retains growth")
	var sword := RunUnit.create(ROSTER.characters[1], &"sword")
	inv.apply_to(sword, 1)
	check(sword.get_stats().physical_attack == 15000 and sword.get_stats().physical_defense == 1000, "Old owner retains only remaining gear")
	var mage := RunUnit.create(ROSTER.characters[2], &"mage")
	inv.apply_to(mage, 2)
	check(mage.get_stats().physical_attack == 8700, "New owner receives mature portion")
	var snap := inv.snapshot()
	snap[b].owner = 2
	check(inv.instances[b].owner == 1 and inv.instances[c].slot == 2, "Snapshot is detached")
	return true

func growth_caps() -> bool:
	var inv := EquipmentInventory.new()
	var blood := equip(inv, "G01", 1, 0)
	var ember := equip(inv, "G02", 1, 1)
	var armor := equip(inv, "G03", 1, 2)
	check(inv.commit_victory("v1", metrics(2,1,2)), "Commit partial counters")
	check(inv.instances[blood].progress == 2 and inv.instances[ember].progress == 1 and inv.instances[armor].progress == 2, "Partial counters cross battles")
	check(inv.commit_victory("v2", metrics(30,30,30)), "Commit overflowing battle")
	for uid: int in [blood,ember,armor]: check(inv.instances[uid].layers == 2 and inv.instances[uid].progress == 0, "Two layers maximum; excess discarded")
	var before := inv.snapshot()
	check(not inv.commit_victory("v2", metrics(30,30,30)) and before == inv.snapshot(), "Victory token idempotent")
	for token in ["v3","v4","v5"]: inv.commit_victory(token, metrics(30,30,30))
	for uid: int in [blood,ember,armor]: check(inv.instances[uid].layers == 6, "Six layers lifetime cap")
	var recruit := RunUnit.create(ROSTER.characters[1], &"growth")
	inv.apply_to(recruit, 1)
	check(recruit.get_stats().physical_attack == 23100 and recruit.get_stats().magic_attack == 9600, "Full attack growth")
	check(recruit.get_stats().max_hp == 39000 and recruit.get_stats().physical_defense == 1200 and recruit.get_stats().magic_defense == 1200, "Revised G03 grants HP and smaller dual defense")
	return true

func quests_and_bench() -> bool:
	var inv := EquipmentInventory.new()
	var hunt := equip(inv, "T01", 1, 0)
	var chart := equip(inv, "T02", 1, 1)
	var shield := equip(inv, "T03", 1, 2)
	var bench := equip(inv, "G01", 2, 0)
	inv.commit_victory("one", metrics(30,30,30,5,11,3,false))
	check(inv.instances[hunt].progress == 5 and inv.instances[chart].progress == 11 and inv.instances[shield].progress == 0, "Quest counts and survivor requirement")
	check(inv.instances[bench].layers == 0, "Benched hero never gains progress")
	for token in ["two","three","four"]: inv.commit_victory(token, metrics(0,0,0,10,20,3,true))
	for uid: int in [hunt,chart,shield]: check(inv.instances[uid].completed, "All quest rewards complete")
	var before := inv.snapshot()
	inv.commit_victory("five", metrics(0,0,0,10,20,3,true))
	check(before == inv.snapshot(), "Completed quest never rewards twice")
	return true

func event_deduplication() -> bool:
	var sim := BattleSimulation.new()
	var hero := RunUnit.create(ROSTER.characters[1], &"ally:swordsman")
	sim.units = [BattleUnit.create_from_run(hero, &"ally:2", &"ally", &"2")]
	for slot in [2,4]: sim.units.append(BattleUnit.create_from_run(RunUnit.create(ROSTER.characters[0], StringName("enemy%d"%slot)), StringName("enemy:%d"%slot), &"enemy", StringName(str(slot))))
	var hit1 := {"target": &"enemy:2", "hp_lost": 10, "resolution": {"outcome": &"CRITICAL"}, "killed": true}
	var hit2 := {"target": &"enemy:4", "hp_lost": 10, "resolution": {"outcome": &"CRITICAL"}, "killed": true}
	var event := {"type": &"attack", "actor": &"ally:2", "action": 1, "ultimate": true, "targets": [hit1,hit2]}
	sim.events = [event, event.duplicate(true)]
	var extra := event.duplicate(true)
	extra.action = 2
	sim.events.append(extra)
	var incoming := {"type": &"attack", "actor": &"enemy:2", "action": 3, "ultimate": false, "targets": [{"target": &"ally:2", "hp_lost": 5, "resolution": {"outcome": &"BLOCK"}}]}
	sim.events.append(incoming)
	sim.events.append(incoming.duplicate(true))
	var row: Dictionary = EquipmentInventory.battle_metrics(sim, ROSTER)[1]
	check(row.crits == 2 and row.ultimates == 2, "AoE once per action; distinct extra action counts; duplicate event ignored")
	check(row.kills == 2 and row.targets == 2, "Same entity resurrected or hit again does not advance quest twice")
	check(row.blocks == 1 and row.taken == 1, "Received action deduplicated")
	return true

func real_battle_metrics() -> bool:
	var sim := BattleSimulation.new()
	sim.formation = FORMATION
	sim.rules = RULES.duplicate(true)
	var hero := RunUnit.create(ROSTER.characters[1], &"ally:swordsman")
	hero.add_upgrade(StatModifier.create(&"crit", &"fixture", &"critical_rate", 1.0))
	var enemy := RunUnit.create(ROSTER.characters[0], &"foe")
	enemy.add_upgrade(StatModifier.create(&"hp", &"fixture", &"max_hp", -99000))
	enemy.add_upgrade(StatModifier.create(&"evasion", &"fixture", &"evasion_rate", -1.0))
	enemy.add_upgrade(StatModifier.create(&"block", &"fixture", &"block_rate", -1.0))
	check(sim.start({2:hero},{2:enemy},123), "Real simulator starts")
	check(sim.run_to_end() == &"ally", "Actual lethal critical battle wins")
	battles += 1
	var row: Dictionary = EquipmentInventory.battle_metrics(sim, ROSTER)[1]
	check(row.crits == 1 and row.kills == 1 and row.targets == 1, "Runtime hit trace supplies critical, kill and target evidence")
	return true

func battle_flow() -> RunFlowState:
	var flow := RunFlowState.new()
	flow.start_run(ACT, "gear-flow")
	check(flow.choose_opening_relic(&"soul_lantern", flow.run_id), "Choose opening relic before equipment flow")
	flow.shop.owned = owned()
	flow.player_promotions = owned()
	flow.player_layout = {2:1,4:0,5:2}
	flow.close_shop(flow.shop.revision, flow.run_id)
	flow.enter_node(flow.get_available_nodes()[0])
	return flow

func real_growth_commit() -> bool:
	var flow := battle_flow()
	flow.player_layout = {2:1}
	var inv := flow.shop.equipment
	var uid := equip(inv,"G01",1,0)
	var hunt := equip(inv,"T01",1,1)
	var chart := equip(inv,"T02",1,2)
	var hero := RunUnit.create(ROSTER.characters[1],&"ally:swordsman")
	inv.apply_to(hero,1)
	var before_attack := hero.get_stats().physical_attack
	for stat: StringName in [&"critical_rate",&"hit_rate",&"break_rate"]:
		hero.add_upgrade(StatModifier.create(stat,&"fixture",stat,1.0))
	var target := ROSTER.characters[0].duplicate(true) as CharacterDefinition
	target.base_stats = target.base_stats.copy()
	# Durable fixture observes six growth-triggering attacks.
	target.base_stats.max_hp = 400000
	target.base_stats.physical_attack = 0
	target.base_stats.magic_attack = 0
	var enemy := RunUnit.create(target,&"foe")
	var sim := BattleSimulation.new()
	sim.formation = FORMATION
	sim.rules = RULES
	check(flow.begin_battle() and sim.start({2:hero},{2:enemy},9123), "Equipped real battle begins")
	check(sim.run_to_end() == &"ally", "Equipped team wins growth battle")
	battles += 1
	var result := flow.make_result(&"victory")
	result.equipment_metrics = EquipmentInventory.battle_metrics(sim,ROSTER)
	check(int(result.equipment_metrics[1].crits) >= 6, "Six actual critical actions observed")
	check(flow.await_result(result) and inv.instances[uid].layers == 0, "Live metrics do not modify current-battle gear")
	check(flow.complete_room(flow.get_pending_result()), "Real result confirms once")
	check(inv.instances[uid].layers == 2 and inv.instances[hunt].progress == 1 and inv.instances[chart].progress == 1, "Actual trace commits growth and unique quest counts")
	var next := RunUnit.create(ROSTER.characters[1],&"next")
	inv.apply_to(next,1)
	check(next.get_stats().physical_attack == before_attack + 600, "Growth only becomes stats for the next battle")
	return true

func result_lifecycle() -> bool:
	var flow := battle_flow()
	var inv := flow.shop.equipment
	var uid := equip(inv, "G01")
	var old_version := inv.revision
	check(flow.begin_battle(), "Flow begins battle")
	check(not flow.move_equipment(uid,-1,-1,old_version,flow.run_id), "No changes in combat")
	var result := flow.make_result(&"victory")
	result.equipment_metrics = metrics(6)
	var forged := result.copy()
	forged.equipment_snapshot[uid].layers = 6
	check(not flow.await_result(forged), "Forged inventory rejected")
	forged = result.copy()
	forged.equipment_metrics[1].crits = -1
	check(not flow.await_result(forged), "Invalid progress rejected")
	check(flow.await_result(result) and inv.instances[uid].layers == 0, "Result is frozen but reward not yet committed")
	result.equipment_metrics[1].crits = 30
	check(not flow.complete_room(result), "Changed result cannot commit")
	check(flow.complete_room(flow.get_pending_result()) and inv.instances[uid].layers == 2, "Confirmed victory applies growth")
	check(not flow.complete_room(result) and inv.instances[uid].layers == 2, "Duplicate result cannot reapply growth")
	for outcome: StringName in [&"defeat",&"draw",&"error"]:
		flow = battle_flow()
		inv = flow.shop.equipment
		uid = equip(inv, "G01")
		var shield := equip(inv, "T03", 1, 1)
		flow.begin_battle()
		result = flow.make_result(outcome)
		result.equipment_metrics = metrics(6,0,0,0,0,3,true)
		check(flow.await_result(result) and flow.complete_room(result), "Resolve " + String(outcome))
		check(inv.instances[uid].layers == (0 if outcome == &"error" else 2), "Only completed battles bank actual equipment triggers")
		check(inv.instances[shield].progress == 0, "A clear without a victory never counts as a surviving win")
		var settled := inv.snapshot()
		check(not flow.complete_room(result) and settled == inv.snapshot(), "Repeated callbacks grant no extra equipment progress")
	return true

func ui_and_battle() -> bool:
	for dimensions in [Vector2i(1280,720),Vector2i(1920,1080)]:
		root.size = dimensions
		root.content_scale_size = dimensions
		var ui := ADVENTURE.instantiate()
		root.add_child(ui)
		await process_frame
		ui.relic_view._choose(ui.flow, &"soul_lantern", ui.flow.run_id, ui.flow.visit_id)
		ui.flow.shop.owned = owned()
		ui.flow.player_promotions = owned()
		ui.flow.player_layout = {2:1,4:0,5:2}
		ui.shop_view.sync()
		ui.shop_view.gear.open_box()
		var page = ui.shop_view.gear._guide
		page.find_child("Pick_C01",true,false).pressed.emit()
		page.find_child("WorkshopConfirm",true,false).pressed.emit()
		await process_frame
		check(ui.flow.shop.gold == 50 and ui.flow.workshop.supplies == 0 and ui.flow.shop.equipment.instances.size() == 1, "Workshop exchanges one earned supply without spending gold")
		var view = ui.shop_view
		view._bag.get_child(0).pressed.emit()
		for tile in view.gear.targets:
			if tile.get_meta("gear_owner") == 1 and tile.get_meta("gear_slot") == 0:
				tile.pressed.emit()
				break
		await process_frame
		await process_frame
		view._inspect_owned(1)
		var guide = ui.get_node("FieldGuide")
		check(guide.pinned and "18000" in guide.body.get_parsed_text(), "Equipped attack in inline character info")
		guide.dismiss()
		for control: Control in [view,view._team,view._bag]: check(ui.get_viewport_rect().grow(1).encloses(control.get_global_rect()), "Inline loadout fits " + str(dimensions))
		check(ui.flow.shop.equipment.catalog.size() == 54, "Removing codex preserves all equipment definitions")
		ui.shop_view.leave_shop()
		ui.select_node(ui.flow.get_available_nodes()[0])
		ui.confirm_enter()
		var battle: Control = ui.battle_view
		check(battle.simulation.get_unit(&"ally",2).get_stats().physical_attack == 19800, "Equipment applies before entry passive")
		var editor = battle.formation_ui
		battle._cells[&"ally"][2]._items[0].pressed.emit()
		editor.reserve.get_child(0).pressed.emit()
		check(battle.simulation.get_unit(&"ally",2).get_stats().physical_attack == 16500, "Prebattle unequip rebuilds battle preview")
		editor.reserve.get_child(0).pressed.emit()
		battle._cells[&"ally"][2]._items[0].pressed.emit()
		battle.start_battle()
		battle.get_node("ActionTimer").stop()
		var steps := 0
		while battle.mode == &"battle" and steps < 5000:
			battle._advance_battle()
			steps += 1
		battles += 1
		check(battle.mode == &"result" and ui.flow.phase == &"awaiting_result", "Equipment battle reaches valid frozen result")
		battle.return_to_formation()
		check(ui.flow.shop.equipment.instances[1].owner == 1, "Equipment persists after real combat")
		ui.free()
	return true

func reset_and_stale_callbacks() -> bool:
	var flow := battle_flow()
	var uid := equip(flow.shop.equipment, "G01")
	var old_run := flow.run_id
	var old_version := flow.shop.equipment.revision
	flow.restart_run("gear-flow")
	check(flow.shop.equipment.instances.is_empty() and flow.shop.equipment_locked.is_empty(), "New run discards instances, progress and locks")
	check(not flow.move_equipment(uid,1,0,old_version,old_run), "Old run callbacks cannot move items")
	check(not flow.buy_equipment(0,flow.shop.revision,old_run), "Old run purchase rejected")
	return true
