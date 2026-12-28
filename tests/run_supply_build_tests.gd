extends SceneTree
## Same actual purchased assets; event budgets are explicit fixtures, not a natural route.
const SECOND := preload("res://scripts/run/second_act_content.gd")
const THIRD := preload("res://scripts/run/third_act_content.gd")
const ROSTER := preload("res://data/characters/starter_roster.tres")
const INPUT := "res://../../.validation/migration-20261217/original-godot-cache/build-relics-20261214/adventure/headless.json"
const OUT := "res://.godot/supply-choices-20261218/"
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(label)

func int_keys(data: Dictionary) -> Dictionary:
	var result := {}
	for key: Variant in data: result[int(key)] = data[key]
	return result

func sample_for(data: Dictionary, third: bool) -> Dictionary:
	for row: Dictionary in data.route:
		if row.act == "second_act" and (row.kind == "boss" if third else int(row.row) == 8): return row
	return {}

func fight(act: ActDefinition, sample: Dictionary, option: StringName) -> Dictionary:
	var flow := RunFlowState.new()
	check(flow.start_run(act, "supply-build-fixed"), "Start point fixture")
	flow.choose_opening_relic(&"war_banner", flow.run_id)
	flow.shop.close_shop()
	flow.shop.owned = int_keys(sample.party.owned)
	flow.player_layout = int_keys(sample.party.layout)
	flow.shop.equipment.instances = int_keys(sample.party.equipment)
	for uid: int in flow.shop.equipment.instances:
		flow.shop.equipment._next_id = maxi(flow.shop.equipment._next_id, uid + 1)
	flow.relic_ids.clear()
	for id: String in sample.relics: flow.relic_ids.append(StringName(id))
	var event: NeutralEventDefinition = act.events[-1]
	flow.shop.gold = event.offer_price # Explicit identical 24/40-gold budget, not claimed acquired.
	flow.act.events.assign([event])
	var node := RunMapNode.new()
	node.id = &"supply_build"
	node.row = 6
	node.map_type = &"unknown"
	flow.map.nodes[node.id] = node
	flow.unknown_odds = {&"monster": 0.0, &"treasure": 0.0, &"shop": 0.0}
	check(flow._open_node(node), "Open real event transaction")
	var old := flow.shop.equipment.snapshot()
	check(flow.choose_event(option, flow.run_id, flow.visit_id), "Choose actual event proposal")
	check(flow.shop.gold == 0, "Pay identical budget")
	var rewards: Array[Dictionary] = []
	var reward_index := 0
	for uid: int in flow.shop.equipment.instances:
		if old.has(uid): continue
		var record: Dictionary = flow.shop.equipment.instances[uid]
		var item: EquipmentDefinition = flow.shop.equipment.catalog[String(record.definition)]
		var attack := float(item.stats.get("pa", 0)) > 0 or float(item.stats.get("ma", 0)) > 0
		var owner := 2 if float(item.stats.get("ma", 0)) > float(item.stats.get("pa", 0)) else 5
		if not attack:
			owner = (2 if reward_index == 0 else 5) if act.id == &"second_act" else 14
		check(flow.shop.equipment.move(uid, owner, 2, flow.shop.owned, flow.shop.equipment.revision), "Wear received item through normal move")
		rewards.append({"id": String(item.id), "owner": owner, "name": item.display_name})
		reward_index += 1
	check(rewards.size() == (1 if option == &"focus" else 2), "Wear all received items")
	var party := {}
	var panels := {}
	for slot: int in flow.player_layout:
		var owner := int(flow.player_layout[slot])
		var recruit := RecruitmentShop.make_recruit(ROSTER.characters[owner], flow.shop.owned[owner], StringName("ally:%s" % ROSTER.characters[owner].definition_id))
		flow.shop.equipment.apply_to(recruit, owner)
		party[slot] = recruit
		var stats := recruit.get_stats()
		panels[str(owner)] = {"hp": stats.max_hp, "pa": stats.physical_attack, "ma": stats.magic_attack, "pd": stats.physical_defense, "md": stats.magic_defense}
	var enemy_id: StringName = &"third_flanking_volley" if act.id == &"third_act" else &"second_shock_patrol"
	var source: EncounterDefinition = act.regular_encounters.filter(func(e: EncounterDefinition): return e.id == enemy_id)[0]
	var enemy := act.scaled_encounter(source, 10 if act.id == &"third_act" else 8, &"monster")
	var sim := BattleSimulation.new()
	sim.formation = act.formation
	sim.rules = act.battle_rules
	check(sim.start(party, enemy.create_party(), int(sample.seed), flow.relic_ids), "Real battle starts")
	for step in range(1500):
		if sim.phase != &"running": break
		sim.step()
	check(sim.phase == &"finished" and not sim.overtime_active, "Battle finishes without overtime")
	var damage := 0
	for e: Dictionary in sim.events:
		if e.type not in [&"attack", &"skill"] or e.get("team") != &"enemy": continue
		for hit: Dictionary in e.get("targets", []): damage += int(hit.hp_lost)
	var deaths := 0
	for unit: BattleUnit in sim.units:
		if unit.team_id == &"ally" and not unit.is_alive(): deaths += 1
	return {"act": act.id, "option": option, "budget_fixture": event.offer_price, "rewards": rewards, "panels": panels, "enemy": enemy_id,
		"result": sim.result, "rounds": sim.round_number, "actions": sim.action_number, "allied_damage": damage, "deaths": deaths}

func exercise(data: Dictionary, act: ActDefinition) -> Array[Dictionary]:
	var sample := sample_for(data, act.id == &"third_act")
	check(not sample.is_empty(), "Actual purchase snapshot exists")
	if sample.is_empty(): return []
	var focus := fight(act, sample, &"focus")
	var spread := fight(act, sample, &"spread")
	check(focus.panels != spread.panels, "Choice changes real equipped stats")
	check(focus.allied_damage != spread.allied_damage or focus.actions != spread.actions or focus.deaths != spread.deaths, "Equipment choice changes actual combat")
	return [focus, spread]

func run() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(INPUT))
	var reports: Array[Dictionary] = []
	for act: ActDefinition in [SECOND.create_act(), THIRD.create_act()]:
		var pair := exercise(data, act)
		check(pair.size() == 2, "Both comparison branches finish")
		reports.append_array(pair)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var file := FileAccess.open(OUT + "builds.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"checks": checks, "failures": failures, "source": INPUT, "scope": "Isolated comparison: same purchased assets, seed and layout; 24/40 event gold explicitly supplied to both branches. New rewards replace slot2 equipment, old items remain idle. No natural event or third-act coverage claim.", "battles": reports}, "\t"))
	print("SUPPLY_BUILD_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
