extends SceneTree

func _initialize() -> void:
	call_deferred(&"run")

func run() -> void:
	var analyzer = preload("res://scripts/analysis/first_act_teaching_calibration.gd").new()
	var result: Dictionary = analyzer.run()
	for error: String in result.errors: push_error(error)
	print("FIRST_ACT_TEACHING_CALIBRATION_TESTS: %d checks, %d battles, %d failures; smallest effective HP factor %s" % [result.checks,result.completed_battles,result.failures,result.smallest_tested_factor_with_effective_healing])
	quit(1 if result.failures else 0)
