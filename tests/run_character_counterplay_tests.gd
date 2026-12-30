extends SceneTree
const REPORT = preload("res://scripts/analysis/character_counterplay_report.gd")
const BASELINE := {
	"heavy_patrol": [10, 0.525, 0.825],
	"healing_patrol": [12, 0.575, 0.875],
	"ward_patrol": [15, 0.650, 0.950],
}
var checks := 0
var failures := 0
var report: Dictionary = {}

func _initialize() -> void:
	call_deferred(&"run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func run() -> void:
	create_timer(120).timeout.connect(func(): quit(1))
	var cases := [&"generate_and_supply", &"timing_and_counterplay", &"replay_and_boundaries"]
	for case: StringName in cases:
		if call(case) != true:
			failures += 1
			push_error("Incomplete case: " + String(case))
	report["test_result"] = {"cases":cases.size(),"checks_before_write":checks,"failures":failures}
	check(REPORT.save_report(report) == OK,"Report saved")
	print("CHARACTER_COUNTERPLAY_TESTS: %d cases, %d checks, %d failures" % [cases.size(),checks,failures])
	quit(1 if failures else 0)

func generate_and_supply() -> bool:
	var factory := REPORT.FACTORY.new()
	var live := factory.for_row(REPORT.ACT, &"heavy_patrol", 10)
	report = REPORT.generate()
	check(not report.has("errors"),"All requested supplies found")
	if report.has("errors"): return false
	var after := factory.for_row(REPORT.ACT, &"heavy_patrol", 10)
	check(live.enemy_slots.size() == 5 and live.enemy_slots == after.enemy_slots and live.hp_multiplier == after.hp_multiplier
		and live.attack_multiplier == after.attack_multiplier, "Historical fixtures leave campaign reinforcements and scaling intact")
	for key: String in report.supplies:
		var supply: Dictionary = report.supplies[key]
		var expected_spend := 50 if key == "b_control" else 45
		check(supply.gold_start == 50 and supply.character_spend == expected_spend and supply.gold_end == 50 - expected_spend,"One B plus one C costs 50, three C units cost 45")
		var spend := 0
		for transaction: Dictionary in supply.transactions: spend += int(transaction.price)
		check(spend == expected_spend and supply.refresh_spend == 0,"Transactions reconcile without gifts")
		check(REPORT.buy_opening(supply.wanted) == supply,"Actual opening seed search reproduces")
	check(report.supplies.b_control.owned[14].tier == 1 and report.supplies.b_control.owned[14].route == "A","B control route actually purchased")
	return true

func timing_and_counterplay() -> bool:
	check(report.comparisons.size() == 15 and report.alternatives.size() == 12,"42 isolated timing battles")
	for comparison: Dictionary in report.comparisons:
		var before: Dictionary = comparison.before
		var after: Dictionary = comparison.after
		check(before.phase == &"finished" and after.phase == &"finished","Both placements finish")
		check(before.shop_seed == after.shop_seed and before.seed == after.seed,"Paired supply and battle seed")
		if comparison.candidate == "heavy_patrol": check(after.counters.ally_hp_left > before.counters.ally_hp_left,"Guard placement improves retained HP")
		elif comparison.candidate == "healing_patrol": check(after.counters.enemy_heal < before.counters.enemy_heal,"Focus/placement reduces actual enemy recovery")
		else: check(after.actions < before.actions,"Adjacent relay reduces required actions")
		for battle: Dictionary in [before,after]: audit_timing(battle)
	for alternative: Dictionary in report.alternatives:
		check(alternative.battle.phase == &"finished","Alternative may lose but must finish")
		audit_timing(alternative.battle)
		if alternative.supply == "b_control":
			var battle: Dictionary = alternative.battle
			check(battle.first_control_on_key != null and battle.first_enemy_key != null and battle.first_control_on_key.action < battle.first_enemy_key.action and battle.counters.enemy_key_control_skips > 0,"Purchased B-A warder controls key enemy before first ward")
	return true

func audit_timing(battle: Dictionary) -> void:
	var expected: Array = BASELINE[battle.candidate]
	check(battle.enemy_preview.units.map(func(unit): return unit.slot) == [2,5,6], "Original escort, mechanism and archer only")
	check(battle.row == expected[0] and is_equal_approx(battle.chapter_hp_multiplier, expected[1])
		and is_equal_approx(battle.chapter_attack_multiplier, expected[2]), "Historical HP and attack scaling applied once")
	check(battle.counters.ally_healing_block == 0,"No unpurchased Zhuli B2 healing block")
	var actions: Array = battle.events.filter(func(e): return e.type in [&"attack",&"skill"])
	check(actions.size() == battle.actions,"Committed actions distinguished from steps")
	for entity: String in battle.actors:
		var actor: Dictionary = battle.actors[entity]
		for key: String in ["first_basic","first_ultimate","first_spirit","first_death"]:
			if actor[key] != null: check(battle.events[actor[key].sequence] == actor[key].event,"Timing points to full source event")
	check(battle.native_seconds == null,"No invented playback duration")

func replay_and_boundaries() -> bool:
	for candidate: String in ["heavy_patrol","healing_patrol","ward_patrol"]:
		var pair: Dictionary = report.comparisons.filter(func(c): return c.candidate == candidate)[0]
		check(REPORT.simulate(StringName(candidate),pair.after.layout,report.supplies[pair.supply],pair.after.seed) == pair.after,"Exact bought-team event replay")
	for index in [4,9,14]:
		var definition: CharacterDefinition = REPORT.ROSTER.characters[index]
		var route := "B"
		var tier := 2
		var a := REPORT.SHOP.make_recruit(definition,{"grade":2,"route":route,"tier":tier},&"a")
		var s := REPORT.SHOP.make_recruit(definition,{"grade":3,"route":route,"tier":tier},&"s")
		check(s.is_s_grade and s.promotion_route == a.promotion_route and s.get_stats().max_hp == roundi(a.get_stats().max_hp * 1.15),
			"S retains the route and gains health in an isolated recruit comparison")
	return true
