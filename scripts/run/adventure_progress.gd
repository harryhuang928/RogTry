extends RefCounted
## Two independent records allow a partial write to recover from the last completed save.
const CHALLENGE := preload("res://scripts/run/challenge.gd")
var path := "user://adventure_progress.cfg"
var highest := 0
var selected := 0
var best_clear := -1
var save_error := false
var _generation := 0

func read() -> void:
	highest = 0
	selected = 0
	best_clear = -1
	_generation = 0
	save_error = false
	for target: String in [path, path + ".bak"]:
		if not FileAccess.file_exists(target): continue
		var data := ConfigFile.new()
		if data.load(target) != OK: continue
		var stamp: Variant = data.get_value("adventure", "revision", 0)
		var cap: Variant = data.get_value("adventure", "highest", -1)
		var last: Variant = data.get_value("adventure", "selected", -1)
		var cleared: Variant = data.get_value("adventure", "cleared", -1)
		if not (stamp is int and cap is int and last is int and cleared is int): continue
		if stamp <= _generation or cap < 0 or cap > CHALLENGE.MAX_LEVEL or last < 0 or last > cap: continue
		if cleared < -1 or cleared > cap: continue
		_generation = stamp
		highest = cap
		selected = last
		best_clear = cleared

func save() -> void:
	var config := ConfigFile.new()
	_generation += 1
	config.set_value("adventure", "revision", _generation)
	config.set_value("adventure", "highest", highest)
	config.set_value("adventure", "selected", selected)
	config.set_value("adventure", "cleared", best_clear)
	# Write a complete recovery copy first. Never overwrite both on a failed save.
	save_error = config.save(path + ".bak") != OK
	if not save_error: save_error = config.save(path) != OK

func select(level: int) -> bool:
	if level < 0 or level > highest: return false
	selected = level
	save()
	return true

func settle(flow: RunFlowState) -> Dictionary:
	var old := highest
	if flow.phase == &"won" and flow.hearts > 0 and flow.cleared_act_ids == [&"first_act", &"second_act", &"third_act"] and flow.difficulty <= highest:
		highest = CHALLENGE.unlocked(highest, flow.difficulty, flow.hearts)
		best_clear = maxi(best_clear, flow.difficulty)
		if highest > old: selected = highest
		save()
	return {"previous":old, "highest":highest, "best":best_clear, "save_error":save_error}
