extends SceneTree
const REPORT = preload("res://scripts/analysis/first_act_exam_counterplay.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func run() -> void:
	create_timer(240).timeout.connect(func(): quit(1))
	var path := REPORT.OUTPUT + "report.json"
	check(not FileAccess.file_exists(path), "Existing counterplay evidence is protected; choose fresh output before another generation")
	if failures: quit(1); return
	var runner := REPORT.new()
	var report: Dictionary = await runner.generate(self)
	check(runner.errors.is_empty(), "Acquisition and paired execution contracts")
	check(report.runs.size() == 5, "Exactly five prespecified old-seed routes")
	for path_key: String in report.source_at_end:
		check(report.source_sha256[path_key] == report.source_at_end[path_key], "Production source unchanged while collecting " + path_key)
	for record: Dictionary in report.cases.values():
		check(record.pairs.size() == 10, "Two prespecified variants x five seeds")
		check(record.gold_each_arm == record.snapshot.gold and record.additional_spend_each_arm == 0,"Same acquired budget, no additional purchases")
		check(record.buffs.size() == (3 if record.encounter == &"exam_healing_boss" else 1),"Actual official buff count")
		for variant: Dictionary in record.variants:
			var expected: Array = record.original_layout.values()
			var actual: Array = variant.layout.values()
			expected.sort()
			actual.sort()
			check(actual == expected, "Only actual owned deployed actors rearranged")
		for pair: Dictionary in record.pairs:
			check(pair.seed in range(20261204,20261209), "Fixed paired battle seeds")
			check(pair.baseline.winner in [&"ally",&"enemy",&"draw"] and pair.changed.winner in [&"ally",&"enemy",&"draw"], "Both arms complete")
	# Missing coverage or ineffective tactics are evidence gaps, not fake test success.
	report["checks"] = checks
	report["failures"] = failures
	check(REPORT.POLICY.save(report,"report.json",REPORT.OUTPUT) == OK,"New evidence saved")
	print("EXAM_COUNTERPLAY_TESTS: %d checks, %d failures, %d/3 cases, missing=%s" % [checks,failures,report.cases.size(),report.missing])
	quit(1 if failures else 0)
