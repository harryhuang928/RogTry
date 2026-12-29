extends SceneTree
const REPORT = preload("res://scripts/analysis/equipment_counterplay_report.gd")
var legacy := "--legacy" in OS.get_cmdline_user_args()
var analysis = REPORT.new(legacy)
var report: Dictionary = {}
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func run() -> void:
	var mode := "legacy" if legacy else "current"
	print("E2 mode: "+mode)
	var historical_before: Dictionary = analysis.helper.historical_hashes()
	report = analysis.generate()
	check(not report.is_empty() and report.get("errors",["aborted"]).is_empty(),"E2 "+mode+" generation or replay verification failed")
	if failures > 0:
		for message: String in analysis.errors.slice(0,5): push_error(message)
		var directory: String = REPORT.LEGACY_OUT if legacy else REPORT.OUT
		if legacy:
			print("Legacy mode requires matching 2026-12-03 archives and game version. No substitute selected. Omit --legacy to run the current suite.")
		check(analysis.save({"mode":mode,"failures":failures,"errors":analysis.errors,"battles":analysis.helper.battles},"failed-generation.json"),"Save failure details")
		check(analysis.helper.historical_hashes() == historical_before,"Failure cannot change historical inputs")
		print("E2 stopped: %d diagnostics -> %sfailed-generation.json" % [analysis.errors.size(),directory])
		quit(1)
		return
	var cases := [&"conditional_contracts",&"reward_contracts"]
	cases.append_array([&"natural_contracts",&"historical_input_contracts"] if legacy else [&"live_contracts",&"opening_contracts"])
	for test: StringName in cases:
		if call(test) != true:
			failures += 1
			push_error("Case aborted: "+String(test))
	check(analysis.save(report),"Report saved")
	check(analysis.helper.historical_hashes() == historical_before,"E2 generation and saving cannot overwrite historical inputs")
	var summary := {"mode":mode,"cases":cases.size(),"checks_before_final_save":checks,"failures":failures,
		"battles":analysis.helper.battles,"errors":analysis.errors,"historical_inputs_before":historical_before,
		"historical_inputs_after":analysis.helper.historical_hashes()}
	if legacy: summary.historical_validation = report.historical_validation
	else: summary.current_validation = report.current_validation
	check(analysis.save(summary,"validation.json"),"Validation saved")
	print("EQUIPMENT_COUNTERPLAY_TESTS: %d cases, %d checks, %d battles, %d failures" % [cases.size(),checks,analysis.helper.battles,failures])
	quit(1 if failures else 0)

func live_contracts() -> bool:
	check(report.mode == "current" and report.chapter == REPORT.LIVE_ACT.resource_path and not report.has("historical_validation"),"Live results have distinct provenance")
	check(REPORT.LEGACY_OUT != REPORT.OUT and not REPORT.OUT.contains("milestone-") and not REPORT.LEGACY_OUT.contains("milestone-"),"Separate, nonhistorical outputs")
	var probe := REPORT.new(true)
	check(probe.verified_json(REPORT.LIVE_ACT.resource_path,"invalid").is_empty() and probe.errors[0].contains("mismatch"),"Legacy rejects a changed input")
	probe = REPORT.new(true)
	check(probe.verified_json(REPORT.LEGACY_OUT+"deliberately-missing.json","missing").is_empty() and probe.errors[0].contains("Missing"),"Legacy rejects absent inputs")
	var originals := 0
	var pairs := 0
	for series in report.growth:
		check(series.verified_battles in range(1,13) and (series.verified_battles == 12 or series.terminal_result in ["enemy","draw"]),"Replay every reached fight through terminal state")
		check(series.fights_using_reward == series.paired_future_battles.size(),"Every earned reward actually in play has a pair")
		originals += series.verified_battles
		pairs += series.paired_future_battles.size()
		for pair in series.paired_future_battles:
			check(pair.fight > series.first_reward_after_fight and (pair.state_before.completed or pair.state_before.layers > 0),"Reward available before paired battle")
			check(pair.with_reward.encounter == pair.reward_disabled_only.encounter,"Same current enemy lineup, multipliers and buffs")
	check(originals == report.current_validation.source_battles and pairs == report.current_validation.paired_future_battles,"Live counters agree with individual evidence")
	check(report.battles == report.controlled.size()+originals*2+pairs+report.opening.size()*3,"Count generated, exact, and reward-only runs separately")
	return true

func opening_contracts() -> bool:
	var first := {}
	var crafted := 0
	for row in report.opening:
		var record: Dictionary = row.snapshot.equipment[row.item_uid]
		check(record.owner == row.holder and record.definition == row.item and row.snapshot.gold >= 0,"Recorded workshop item, owner and wallet")
		check(row.replay_equal and row.with_item.result in ["ally","enemy","draw"],"Standalone replay from purchased party reproduces all events")
		check(row.with_item.seed == row.unequipped.seed and row.with_item.encounter == row.unequipped.encounter,"Bench control keeps the encounter and exact seed")
		check(row.with_item.start_units != row.unequipped.start_units,"Unequipping changes the fighter's actual stats")
		if row.station == 1:
			check(row.item == "C07" and row.snapshot.transactions.any(func(tx):return tx.get("workshop")=="claim"),"Claimed, equipped opening gloves through RunFlowState")
			first[row.root_seed] = row
		else:
			var previous: Dictionary = first[row.root_seed]
			check(row.station == 2 and previous.with_item.result == "ally" and not previous.drop.is_empty(),"Continue only a settled win")
			check(row.item == EquipmentInventory.recipe(previous.item,previous.drop.definition) and row.snapshot.equipment.size()==1,"Actual first drop combined with the equipped part")
			crafted += 1
	check(first.size() == 5 and crafted > 0,"Five fixed openings and at least one earned craft")
	return true

func historical_input_contracts() -> bool:
	check(REPORT.E1_PATH != "res://.godot/milestone-20261201/equipment/report.json","E2 never consumes the overwritten original E1 path")
	check(not REPORT.E1_PATH.begins_with(REPORT.E1.OUT),"E2 input is isolated from every E1 regression save")
	check(REPORT.E1_SHA != REPORT.ORIGINAL_E1_SHA,"Reconstruction is explicitly a different artifact")
	check(report.historical_input_provenance.kind == "reconstructed_selected_E1_not_original_bytes","Reconstruction provenance is explicit")
	check(report.historical_validation.series == 13 and report.historical_validation.paired_future_battles == 28,"Every selected historical segment is verified")
	check(report.historical_validation.scalar_fields > 0 and report.historical_validation.differences == 0,"Preserved series, complete paired events and outcomes match field by field")
	check(report.battles == 219,"Original battle coverage retained")
	var probe = REPORT.new()
	check(probe.verified_json(REPORT.E1_PATH,"invalid-sha").is_empty() and probe.errors.size() == 1,"Wrong historical hash is rejected before battle generation")
	probe = REPORT.new()
	check(probe.verified_json(REPORT.OUT+"deliberately-missing-history.json","invalid-sha").is_empty() and probe.errors.size() == 1,"Missing historical input fails without a substitute")
	return true

func conditional_contracts() -> bool:
	check(report.controlled.size() == 140,"Four targeted cases, seven variants, five seeds")
	for row: Dictionary in report.controlled:
		check(row.battle.result in ["ally","enemy","draw"],"Real terminal result, no win assertion")
		if row.diagnostic_not_purchasable:
			check(row.cost == null and row.remaining == null,"Skill/panel separation is not a purchasable build")
		else: check(row.cost+row.remaining == row.budget,"Conditional budget conserved")
		check(row.equipment.size() <= 3,"Current slots")
	for case: String in ["mage_healing","mage_ward","guard_heavy","sword_heavy"]:
		var options := {}
		for row: Dictionary in report.controlled:
			if row.case == case and row.battle.seed == "202612020": options[row.option] = row.battle.start_units
		check(options.panel_only == options.promote_A,"Panel-only really matches full promotion panels")
		check(options.skill_only == options.hold_B,"Skill-only really retains B panels")
	var weights: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/equipment/shop_rules.json"))
	check(int(weights.quality_weights["普通"]) == 70 and int(weights.quality_weights["稀有"]) == 25 and int(weights.quality_weights["史诗"]) == 5,"Supply weights unchanged")
	for definition: EquipmentDefinition in analysis.helper.catalog.values():
		check(definition.price == {"普通":12,"稀有":24,"史诗":40}[definition.quality],"Current prices retained")
	return true

func natural_contracts() -> bool:
	check(report.natural.baseline_runs == 15 and report.natural.baseline_battles == 192,"Read final P1 baseline without rerunning strategies")
	check(report.natural.special_purchases.size() == 1 and report.natural.special_purchases[0].decision.definition == "G03","No invented natural task purchases")
	check(report.natural.G03_replays.size() == 9,"All nine actual acquired G03 battles rechecked")
	for row: Dictionary in report.natural.G03_replays:
		check(int(row.metric.blocks) == 0,"Actual holder had no growth triggers")
		check(row.with_item.result in ["ally","enemy","draw"],"Factual trace exists")
	check(report.natural_promotion.size() == 5,"Real B-card vs three legal replacement slots")
	for row: Dictionary in report.natural_promotion:
		check(row.spent+row.remaining == 37,"Real purchase budget kept")
		check(row.snapshot.gold == row.remaining,"Counterfactual snapshot wallet matches decision")
	return true

func reward_contracts() -> bool:
	check(report.growth.size() == 13,"Only selected E1 series, not full matrix")
	var positive := 0
	var terminal_only := 0
	for series: Dictionary in report.growth:
		if series.first_direct_hit_benefit != null:
			positive += 1
			check(int(series.first_direct_hit_benefit.fight) > int(series.first_reward_after_fight),"First direct benefit occurs in a later battle")
		if (int(series.completed_after_fight) == 12 if legacy else series.first_reward_after_fight == series.verified_battles):
			terminal_only += 1
			check(series.paired_future_battles.is_empty() and series.first_direct_hit_benefit == null,"Terminal completion cannot benefit the completed act")
		for pair: Dictionary in series.paired_future_battles:
			check(pair.equipment_base_retained,"Reward-only ablation retains original item")
			check(pair.with_reward.seed == pair.reward_disabled_only.seed,"Paired replay uses identical exact seed")
	check(positive > 0,"At least one real hit or mitigation benefit observed")
	check(terminal_only > 0,"At least one completion too late observed")
	return true
