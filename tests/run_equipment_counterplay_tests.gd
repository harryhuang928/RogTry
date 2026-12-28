extends SceneTree
const REPORT = preload("res://scripts/analysis/equipment_counterplay_report.gd")
var analysis = REPORT.new()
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
	var historical_before: Dictionary = analysis.helper.historical_hashes()
	report = analysis.generate()
	check(not report.is_empty() and report.get("errors",["aborted"]).is_empty(),"Report completes; factual replays match")
	for message: String in analysis.errors: push_error(message)
	if failures > 0:
		analysis.save({"failures":failures,"errors":analysis.errors},"failed-generation.json")
		quit(1)
		return
	var cases := [&"conditional_contracts",&"natural_contracts",&"reward_contracts",&"historical_input_contracts"]
	for test: StringName in cases:
		if call(test) != true:
			failures += 1
			push_error("Case aborted: "+String(test))
	check(analysis.save(report),"Report saved")
	check(analysis.helper.historical_hashes() == historical_before,"E2 generation and saving cannot overwrite historical inputs")
	check(analysis.save({"cases":cases.size(),"checks_before_final_save":checks,"failures":failures,"battles":analysis.helper.battles,"errors":analysis.errors,"historical_inputs_before":historical_before,"historical_inputs_after":analysis.helper.historical_hashes(),"historical_validation":report.historical_validation},"validation.json"),"Validation saved")
	print("EQUIPMENT_COUNTERPLAY_TESTS: %d cases, %d checks, %d battles, %d failures" % [cases.size(),checks,analysis.helper.battles,failures])
	quit(1 if failures else 0)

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
		if int(series.completed_after_fight) == 12:
			terminal_only += 1
			check(series.paired_future_battles.is_empty() and series.first_direct_hit_benefit == null,"Terminal completion cannot benefit the completed act")
		for pair: Dictionary in series.paired_future_battles:
			check(pair.equipment_base_retained,"Reward-only ablation retains original item")
			check(pair.with_reward.seed == pair.reward_disabled_only.seed,"Paired replay uses identical exact seed")
	check(positive > 0,"At least one real hit or mitigation benefit observed")
	check(terminal_only > 0,"At least one completion too late observed")
	return true
