extends RefCounted
## Bounded actual-run acquisition; counterfactual battles never award resources.
const POLICY = preload("res://scripts/analysis/first_act_strategy_report.gd")
const OUTPUT := "res://.godot/milestone-20261204/exam-counterplay/"
const IDS := [&"exam_heavy_elite", &"exam_ward_elite", &"exam_healing_boss"]
var errors: Array[String] = []
var cases: Dictionary = {}

func require(value: bool, message: String) -> void:
	if not value:
		errors.append(message)
		push_error(message)

func generate(tree: SceneTree) -> Dictionary:
	var sources := POLICY.fingerprint()
	for path in ["res://scripts/analysis/first_act_exam_counterplay.gd", "res://tests/run_first_act_exam_counterplay_tests.gd"]:
		sources[path] = FileAccess.get_sha256(path)
	var runs: Array = []
	for seed_index in range(5): runs.append(await run_route(tree, seed_index))
	var missing: Array = []
	for id in IDS:
		if not cases.has(id): missing.append(id)
	return {"schema":"exam-counterplay-v1", "date":"2026-12-04", "source_sha256":sources,
		"source_at_end":POLICY.fingerprint(), "route":"public elite priority, then smallest column; ties by node id",
		"policy":"recruitment; existing consume_shop unchanged", "runs":runs, "cases":cases,
		"missing":missing, "errors":errors, "scope":"First reached example of each exam across fixed old seeds 0..4. Counterfactuals use only the actual owned team and equipment; original adventure is unmodified. No win-rate inference; no native timing."}

func run_route(tree: SceneTree, seed_index: int) -> Dictionary:
	var ui = POLICY.SCENE.instantiate()
	ui.act = POLICY.ACT
	tree.root.add_child(ui)
	ui.start_new_run("act-one-%d" % seed_index)
	var flow: RunFlowState = ui.flow
	var runner = POLICY.new()
	var report := {"seed":flow.root_seed, "policy":"recruitment", "spending":{"recruitment":0,"promotion":0,"replacement":0,"equipment":0,"refresh":0},
		"milestones":{"full_team":null,"first_promotion":null,"first_above_c":null,"first_equipment":null,"first_s":null},"shops":[],"battles":[],"route":[]}
	var iterations := 0
	while iterations < 100 and flow.phase not in [&"won", &"lost", &"error"]:
		iterations += 1
		match flow.phase:
			&"shopping":
				runner.consume_shop(flow, "recruitment", seed_index, report)
				ui.shop_view.sync()
				ui.shop_view.leave_shop()
			&"choosing":
				var choices := flow.get_available_nodes()
				choices.sort_custom(func(a: StringName, b: StringName) -> bool:
					var first := flow.inspect_node(a)
					var second := flow.inspect_node(b)
					if (first.map_type == &"elite") != (second.map_type == &"elite"): return first.map_type == &"elite"
					if first.column != second.column: return first.column < second.column
					return String(a) < String(b))
				report.route.append({"available":choices.duplicate(),"chosen":choices[0]})
				ui.select_node(choices[0])
				ui.confirm_enter()
			&"in_room": ui.continue_room()
			&"preparing_battle":
				var encounter := flow.current_encounter()
				if encounter.id in IDS and not cases.has(encounter.id): capture_case(flow, report)
				var battle = ui.battle_view
				battle.start_battle()
				battle.get_node("ActionTimer").stop()
				var steps := 0
				while battle.mode == &"battle" and steps < 5000:
					battle._advance_battle()
					steps += 1
				require(battle.mode == &"result" and flow.get_pending_result() != null, "Actual route battle must produce result")
				if battle.mode != &"result": break
				report.battles.append({"at":POLICY.mark(flow),"encounter":encounter.id,"buffs":encounter.battle_buffs.duplicate(),"result":battle.simulation.result,"rounds":battle.simulation.round_number,"actions":battle.simulation.action_number})
				battle.return_to_formation()
			_: require(false, "Unexpected flow " + String(flow.phase)); break
		await tree.process_frame
	require(runner.errors.is_empty(), "Existing real purchasing driver succeeded")
	require(flow.phase in [&"won", &"lost"], "Actual route terminates")
	report["phase"] = flow.phase
	report["end"] = POLICY.snapshot(flow)
	report["transactions"] = flow.shop.transactions.duplicate(true)
	report["visits"] = flow.visit_history.duplicate(true)
	var income := 0
	for visit: Dictionary in flow.visit_history: income += int(visit.get(&"gold_reward", 0))
	var spent := 0
	for amount: int in report.spending.values(): spent += amount
	require(flow.shop.gold == 50 + income - spent, "Actual route gold conservation")
	print("EXAM_COUNTERPLAY_ROUTE: %s %s fights=%d cases=%d" % [flow.root_seed,flow.phase,report.battles.size(),cases.size()])
	ui.free()
	await tree.process_frame
	return report

func capture_case(flow: RunFlowState, history: Dictionary) -> void:
	var encounter := flow.current_encounter()
	var before := POLICY.snapshot(flow)
	var layout := flow.player_layout.duplicate()
	var variants := layouts(flow)
	var record := {"run_seed":flow.root_seed,"at":POLICY.mark(flow),"encounter":encounter.id,
		"buffs":encounter.battle_buffs.duplicate(),"original_battle_seed":flow.battle_seed(),"snapshot":before,
		"public_description":POLICY.THREAT_INFO.describe_encounter(encounter,flow.act.battle_rules),
		"transactions":flow.shop.transactions.duplicate(true),"shops_to_date":history.shops.duplicate(true),
		"gold_each_arm":flow.shop.gold,"additional_spend_each_arm":0,"original_layout":layout,"variants":[],"pairs":[]}
	for variant: Dictionary in variants:
		require(flow.is_player_layout_valid(variant.layout, false), "Counterfactual layout uses acquired legal team")
		record.variants.append(variant)
	for seed_value in range(20261204,20261209):
		var baseline := simulate(flow,layout,seed_value)
		for variant: Dictionary in variants:
			var changed := simulate(flow,variant.layout,seed_value)
			var metrics: Array = []
			for key in ["winner","actions","ally_actions","enemy_key_actions","enemy_healing","enemy_shared_consumed","ally_survivors"]:
				if baseline[key] != changed[key]: metrics.append(key)
			record.pairs.append({"seed":seed_value,"variant":variant.name,"baseline":baseline,"changed":changed,"changed_non_hp_metrics":metrics})
	var coverage := {}
	for variant: Dictionary in variants:
		var changed_count := 0
		var fewer_actions := 0
		var worsened_wins := 0
		for pair: Dictionary in record.pairs:
			if pair.variant != variant.name: continue
			if not pair.changed_non_hp_metrics.is_empty(): changed_count += 1
			if pair.changed.winner == &"ally" and (pair.baseline.winner != &"ally" or pair.changed.ally_actions < pair.baseline.ally_actions): fewer_actions += 1
			if pair.baseline.winner == &"ally" and pair.changed.winner != &"ally": worsened_wins += 1
		coverage[variant.name] = {"non_hp_difference_seeds":changed_count,"win_or_fewer_ally_actions_seeds":fewer_actions,"lost_previous_win_seeds":worsened_wins}
	record["coverage"] = coverage
	require(POLICY.snapshot(flow) == before and flow.player_layout == layout, "Paired battles do not mutate real run, inventory or layout")
	cases[encounter.id] = record

func layouts(flow: RunFlowState) -> Array[Dictionary]:
	var actors: Array = flow.player_layout.values()
	var panels := {}
	for index: int in actors:
		var unit := POLICY.SHOP.make_recruit(POLICY.FLOW.STARTER_ROSTER.characters[index],flow.shop.owned[index],&"layout")
		flow.shop.equipment.apply_to(unit,index)
		var stats := unit.get_stats()
		panels[index] = {"hp":stats.max_hp,"attack":maxi(stats.physical_attack,stats.magic_attack)}
	var ordered := actors.duplicate()
	var is_heavy := flow.current_encounter().id == &"exam_heavy_elite"
	ordered.sort_custom(func(a: int,b: int) -> bool:
		var key := "hp" if is_heavy else "attack"
		if panels[a][key] == panels[b][key]: return a < b
		return panels[a][key] > panels[b][key] if is_heavy else panels[a][key] < panels[b][key])
	var safe := {}
	for index in range(ordered.size()): safe[flow.act.formation.ordered_slots[index]] = ordered[index]
	ordered.sort_custom(func(a: int,b: int) -> bool:
		if panels[a].attack == panels[b].attack: return a < b
		return panels[a].attack > panels[b].attack)
	var focus := {}
	var focus_slots := [2,5,8,4,6]
	for index in range(ordered.size()): focus[focus_slots[index]] = ordered[index]
	return [{"name":"durable_front" if is_heavy else "low_attack_first","layout":safe},
		{"name":"strong_center_row","layout":focus}]

func simulate(flow: RunFlowState, layout: Dictionary, seed_value: int) -> Dictionary:
	var party := {}
	for slot: int in layout:
		var index: int = layout[slot]
		var recruit := POLICY.SHOP.make_recruit(POLICY.FLOW.STARTER_ROSTER.characters[index],flow.shop.owned[index],StringName("actual:%d" % index))
		flow.shop.equipment.apply_to(recruit,index)
		party[slot] = recruit
	var sim := BattleSimulation.new()
	sim.formation = flow.act.formation
	sim.rules = flow.act.battle_rules
	require(sim.start(party,flow.current_encounter().create_party(),seed_value), "Acquired counterfactual starts")
	var steps := 0
	while sim.phase == &"running" and steps < 5000:
		sim.step()
		steps += 1
	require(sim.phase == &"finished", "Acquired counterfactual terminates")
	var result := {"winner":sim.result,"rounds":sim.round_number,"actions":sim.action_number,"ally_actions":0,
		"enemy_key_actions":0,"enemy_healing":0,"enemy_shared_consumed":0,"ally_survivors":0,
		"ally_hp":0,"overtime":sim.overtime_active,"events":sim.events.duplicate(true)}
	for unit in sim.units:
		if unit.team_id == &"ally":
			result.ally_hp += unit.current_hp
			if unit.is_alive(): result.ally_survivors += 1
	for event: Dictionary in sim.events:
		if event.type in [&"attack",&"skill"]:
			if event.team == &"ally": result.ally_actions += 1
			if event.actor == &"enemy:5": result.enemy_key_actions += 1
		if event.type == &"keyword_effect" and event.get("keyword") == &"heal" and String(event.get("owner","")).begins_with("enemy:"):
			result.enemy_healing += int(event.get("actual",0))
		if event.type == &"immunity_consumed" and event.get("shared",false) and String(event.get("owner","")).begins_with("enemy:"):
			result.enemy_shared_consumed += 1
	return result
