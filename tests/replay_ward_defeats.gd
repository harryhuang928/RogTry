extends "res://tests/run_late_acts_tests.gd"
## December 30 cohort. Rebuild actual campaigns rather than loading a user's
## cache. Changing balance may change which of these runs still lose to a ward.
const COHORT := {
	"anchor":[21,69,77,85], "command":[27], "five":[19,21,69,77,85],
	"flexible":[12,21,41,45], "respect":[12,21,27,41,45,52,58,77],
	"selective":[27,41,58,70,77,85]
}
var unique: Array[Dictionary] = []
var stats := {}
var attempts := 0
var defeated := 0
var saved := 0

func _initialize() -> void:
	for strategy: String in COHORT:
		policy = strategy if strategy in ["anchor","five"] else "selective"
		command_kit = strategy in ["command","respect","flexible"]
		flex_kit = strategy == "flexible"
		respect_order = strategy == "respect" or flex_kit
		for index: int in COHORT[strategy]:
			seed_text = "act-one-%d" % index
			rows.clear()
			_check(_campaign(seed_text),strategy+" "+seed_text)
			if rows.is_empty(): continue
			var row := rows.back() as Dictionary
			if row.act != 3 or row.row != 16 or row.order.get("kind","") != "ward" or row.outcome != &"enemy":
				print("COHORT_CHANGED ",strategy," ",seed_text)
				continue
			_reorder(row,strategy)
	_check(defeated > 0,"At least one ward defeat to review")
	print("WARD_COHORT ",JSON.stringify(stats))
	print("WARD_REPLAY: %d original, %d recovered, %d distinct, %d trials, %d failures" % [
		defeated,saved,unique.size(),attempts,failures])
	quit(1 if failures else 0)

func _play(row: Dictionary, fight: EncounterDefinition, layout: Dictionary) -> Dictionary:
	var trial := row.duplicate()
	trial.layout = layout
	var sim := BattleSimulation.new()
	sim.formation = acts[2].formation.with_pattern(row.pattern)
	sim.rules = acts[2].battle_rules
	if not sim.start(_party(trial),fight.create_party(),row.battle_seed,row.relics):
		_check(false,sim.last_error)
		return {}
	sim.run_to_end()
	attempts += 1
	return {"winner":sim.result,"actions":sim.action_number,"rounds":sim.round_number}

func _reorder(row: Dictionary, strategy: String) -> void:
	var fight := _fight(row)
	var layout: Dictionary = row.layout
	_check(flow.is_player_layout_valid(layout,false,row.pattern),"Initial formation")
	var original := _play(row,fight,layout)
	_check(original.get("winner") == row.outcome and original.actions == row.actions and original.rounds == row.rounds,
		strategy+" "+seed_text+" matches the played battle")
	defeated += 1
	var moves := []
	var reserves := []
	var pairs := 0
	var replacements := 0
	for a: int in layout:
		for b: int in layout:
			if a >= b: continue
			var swap := layout.duplicate()
			swap[a] = layout[b]
			swap[b] = layout[a]
			if not flow.is_player_layout_valid(swap,false,row.pattern): continue
			pairs += 1
			var result := _play(row,fight,swap)
			if result.get("winner") == &"ally": moves.append([a,b,result.actions])
		for member: int in row.owned:
			if member in layout.values(): continue
			var changed := layout.duplicate()
			changed[a] = member
			if not flow.is_player_layout_valid(changed,false,row.pattern): continue
			replacements += 1
			var result := _play(row,fight,changed)
			if result.get("winner") == &"ally": reserves.append([a,member,result.actions])
	_check(pairs == layout.size()*(layout.size()-1)/2,"Every pair of occupied positions")
	print("WARD_OPTIONS ",strategy," ",seed_text," ",row.enemy," ",original.actions,
		" moves=",moves," reserves=",reserves," of ",replacements)
	if moves or reserves: saved += 1
	if row in unique: return
	unique.append(row)
	if not stats.has(row.enemy):
		stats[row.enemy] = {"distinct":0,"moves":0,"move_wins":0,"movable":0,
			"reserves":0,"reserve_wins":0,"replaceable":0}
	var summary: Dictionary = stats[row.enemy]
	summary.distinct += 1
	summary.moves += pairs
	summary.reserves += replacements
	summary.move_wins += moves.size()
	summary.reserve_wins += reserves.size()
	if moves: summary.movable += 1
	if reserves: summary.replaceable += 1
