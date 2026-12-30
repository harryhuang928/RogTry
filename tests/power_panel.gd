extends "res://tests/four_replay.gd"
## Cross unrelated loadouts and encounters. Never use the campaign battle seed.
const PANEL := "res://.godot/independent/"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size()!=1 or not args[0].is_valid_int():
		quit(1)
		return
	var file := FileAccess.open(PANEL+"tests"+args[0]+".jsonl",FileAccess.READ)
	var out := FileAccess.open(PANEL+"scores"+args[0]+".jsonl",FileAccess.WRITE)
	if not file or not out:
		quit(2)
		return
	var bank: Dictionary = JSON.parse_string(file.get_line())
	var allies := {}
	var opponents := {}
	for key in bank.p: allies[key] = _player(bank.p[key])
	for key in bank.e:
		var spec: Dictionary = bank.e[key]
		opponents[key] = _enemies(spec,acts[int(spec.act)-1])
		if opponents[key].is_empty(): failed=true
	if failed:
		push_error("Invalid benchmark")
		quit(3)
		return
	while not file.eof_reached():
		var line := file.get_line()
		if line.is_empty(): continue
		var t: Array = JSON.parse_string(line)
		var ally: Dictionary = allies[t[0]]
		var chapter: ActDefinition = acts[int(bank.e[t[1]].act)-1]
		var battle := BattleSimulation.new()
		battle.formation = chapter.formation.with_pattern(ally.pattern)
		battle.rules = chapter.battle_rules
		if not battle.start(ally.party,opponents[t[1]],int(t[2]),ally.relics):
			push_error(battle.last_error)
			quit(4)
			return
		var outcome := battle.run_to_end()
		if outcome not in [&"ally",&"enemy",&"draw"]:
			quit(5)
			return
		var hp := {&"ally":0.0,&"enemy":0.0}
		var cap := {&"ally":0.0,&"enemy":0.0}
		for u in battle.units:
			hp[u.team_id] += u.current_hp
			cap[u.team_id] += u.get_stats().max_hp
		var margin: float = hp.ally/cap.ally-hp.enemy/cap.enemy
		out.store_line(JSON.stringify([t[0],t[1],int(t[2]),int(outcome==&"ally"),snappedf(margin,0.00001)]))
	out.close()
	quit(0)
