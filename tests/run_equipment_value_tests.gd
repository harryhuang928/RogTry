extends SceneTree
const Report = preload("res://scripts/analysis/equipment_value_report.gd")
const Inventory = preload("res://scripts/equipment/equipment_inventory.gd")
var analysis := Report.new()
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
	var historical_before := analysis.historical_hashes()
	check(Report.OUT != "res://.godot/milestone-20261201/equipment/","Regression output cannot overwrite original E1 path")
	check(not Report.ACT.teaching_encounters_enabled,"Historical configuration excludes integrated teaching pools")
	report = analysis.generate()
	check(not report.is_empty() and report.get("errors",["aborted"]).is_empty(),"Generation completes without runtime/resource failures")
	var cases := [&"coverage",&"resolver_anchor",&"budget_and_transfer",&"growth_evidence",&"supply_and_exceptions"]
	for test: StringName in cases:
		if call(test) != true:
			failures += 1
			push_error("Test aborted: " + String(test))
	check(analysis.write(report),"Machine report saved to E1 private directory")
	check(analysis.historical_hashes() == historical_before,"E1 generation and save preserve all historical inputs byte for byte")
	var summary := {"cases":cases.size(),"checks":checks,"failures":failures,"battles":analysis.battles,"report_errors":analysis.errors,
		"historical_inputs_before":historical_before,"historical_inputs_after":analysis.historical_hashes()}
	var file := FileAccess.open(Report.OUT+"validation.json",FileAccess.WRITE)
	if file == null: failures += 1
	else: file.store_string(JSON.stringify(summary,"\t"))
	print("EQUIPMENT_VALUE_TESTS: %d cases, %d checks, %d real battles, %d failures" % [cases.size(),checks,analysis.battles,failures])
	quit(1 if failures > 0 else 0)

func coverage() -> bool:
	check(report.panel.size() == 720,"All 54 items, three roles, four grades and six initial/mature pairs")
	var boots: Array = report.panel.filter(func(row): return row.item.begins_with("B") and row.grade == 3)
	check(boots.size() == 18 and boots.all(func(row): return not row.shop_allowed), "All six crafted boots measured at S for all three roles, never sold directly")
	check(report.budgets.size() == 120,"Three roles/grades, both routes, empty/full, budget alternatives")
	check(report.growth.size() == 90,"Six special items x three acquisition times x five seeds")
	for row: Dictionary in report.panel:
		check(row.after.stats.max_hp >= row.before.stats.max_hp,"Nonnegative equipment HP")
		check(row.after.standard.normal >= 100,"Current damage floor")
	return true

func resolver_anchor() -> bool:
	var sword := analysis.recruit(1,0)
	var guard := analysis.recruit(0,0)
	var before := analysis.damage(sword,guard,0.5)
	var after := analysis.damage(analysis.recruit(1,0,"A",["C01"]),guard,0.5)
	check(before.normal == 5500 and after.normal == 7000,"Actual x3 attack data: 15000 to 18000, same 2000 defense")
	check(is_equal_approx(before.expected,5500.0*(0.05*0.75+0.95*1.05)),"Exclusive block/critical branches weighted correctly")
	var high_def := analysis.recruit(0,0)
	high_def.add_upgrade(StatModifier.create(&"wall",&"probe",&"physical_defense",100000))
	var floor_hit := analysis.damage(sword,high_def,0.5)
	check(floor_hit.normal == 100 and floor_hit.critical == 100 and floor_hit.blocked == 100,"Minimum applied independently after outcome rounding")
	for row: Dictionary in report.counters:
		check(row.damage.hit_probability >= 0 and row.damage.hit_probability <= 1,"Counter probability bounded")
	return true

func budget_and_transfer() -> bool:
	for row: Dictionary in report.budgets:
		check(row.spent+row.remaining == row.budget and row.remaining >= 0,"Equal budget cap; leftover not hidden")
		check(row.budget == [15,35,70][row.grade_before], "Promotion competes with the current matching ticket price")
		check(row.gear_after.size() <= 3,"Three-slot constraint")
		check(row.battles.size() == 3,"Three deterministic combat replays per option")
	var inv := Inventory.new()
	var old: int = inv.acquire("C01")
	var newer: int = inv.acquire("R01")
	var owned := {1:{},5:{}}
	check(inv.move(old,1,0,owned,inv.revision),"Initial item")
	check(inv.move(newer,1,0,owned,inv.revision) and inv.instances[old].owner == -1,"Replacement returns old item to inventory")
	check(inv.move(old,5,0,owned,inv.revision),"Old item transfers freely")
	var sword := analysis.recruit(1,0)
	var ranger := analysis.recruit(5,0)
	inv.apply_to(sword,1)
	inv.apply_to(ranger,5)
	check(sword.get_stats().physical_attack == 20400 and ranger.get_stats().physical_attack == 18000,"Recipient keeps old 3000; donor only receives 5400")
	return true

func growth_evidence() -> bool:
	for row: Dictionary in report.growth:
		var rewarded := false
		for fight: Dictionary in row.records:
			check(fight.battle.result in ["ally","enemy","draw"],"Real combat terminates")
			check(fight.committed == (fight.battle.result == "ally"),"Only victorious evidence commits")
			for uid: Variant in fight.equipment_before:
				var before: Dictionary = fight.equipment_before[uid]
				var after: Dictionary = fight.equipment_after[uid]
				check(int(after.layers)-int(before.layers) <= 2 and int(after.layers) <= 6,"Real per-battle growth caps")
				if not fight.committed: check(before == after,"Defeat has no progress")
				if before.definition == row.item and (before.layers > 0 or before.completed): rewarded = true
		check(rewarded == (row.fights_using_reward > 0),"Terminal reward distinguished from usable growth")
	return true

func supply_and_exceptions() -> bool:
	check(report.supply.quality_counts == {"普通":18,"稀有":16,"史诗":11},"Only 45 unrestricted items in analytical supply")
	check(report.supply.searches.size() == 400,"Four searches x 100 fixed seeds")
	for row: Dictionary in report.supply.searches:
		check(row.refresh_spent == row.refreshes*(row.refreshes+1)/2,"Escalating refresh actually paid")
		check(row.refresh_spent+row.purchase_spent+row.remaining == row.budget,"No extra search budget")
	check(report.exceptions.size() == 6, "Three reference roles on both routes compared at A and S")
	for row: Dictionary in report.exceptions:
		var previous: Dictionary = row.before.stats
		var promoted: Dictionary = row.after.stats
		check(row.price == 70 and row.direct_purchase_price == 140, "An A ticket and a direct S ticket have distinct prices")
		check(promoted.max_hp == roundi(previous.max_hp * 1.15)
			and promoted.physical_attack == roundi(previous.physical_attack * 1.12)
			and promoted.magic_attack == roundi(previous.magic_attack * 1.12), "S upgrades base HP and both attacks")
		check(promoted.speed == previous.speed and row.after.actual_basic_payload.normal > row.before.actual_basic_payload.normal,
			"Real S basic damage improves against the same A target without a speed bonus")
	return true
