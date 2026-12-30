extends "res://tests/four_replay.gd"
## Recheck three examples chosen after the main comparison. Never use these
## extra rolls to estimate how frequently a placement matters in the campaign.
const PICKS := ["5055-2-02","5038-3-05","5059-2-15"]
const PAIRS := "res://.godot/decisions/"

func _initialize() -> void:
	var results := {}
	for key: String in PICKS:
		var seed_id := int(key.get_slice("-",0))
		var path := DIR + "in%d.jsonl" % floori((seed_id-5000)/10.0)
		var raw := FileAccess.open(path,FileAccess.READ)
		var paired := FileAccess.open(PAIRS + "%d.jsonl" % (seed_id-seed_id%4),FileAccess.READ)
		if raw == null or paired == null:
			quit(1)
			return
		var layout := {}
		var fight := {}
		for line in paired.get_as_text().split("\n",false):
			var game: Dictionary = JSON.parse_string(line)
			for record in game.cases:
				if record.id.key == key: layout = record.built.party
		raw.get_line()
		while not raw.eof_reached():
			var line := raw.get_line()
			if line.is_empty(): continue
			var spec: Dictionary = JSON.parse_string(line)
			if spec.key == key:
				fight = spec
				break
		if layout.size()!=5 or fight.is_empty() or fight.pattern!="十字阵" or fight.party.size()!=5:
			quit(2)
			return
		var chapter := acts[int(fight.act)-1]
		var foe := _enemies(fight,chapter)
		var played := _player(fight)
		var original := _play(played,foe,chapter,int(fight.check_seed))
		var swaps := 0
		for pos in layout:
			if not fight.party.has(pos) or layout[pos] not in fight.party.values():
				quit(3)
				return
			if layout[pos]!=fight.party[pos]: swaps+=1
		var detail := {"default":layout,"actual":fight.party,"moved":swaps,"original":original,"pairs":[]}
		fight.party = layout
		var other := _player(fight)
		var seen := {}
		for j in 64:
			var roll := ("placement-check-2-%s-%d" % [key,j]).hash()
			if roll in seen or roll==int(fight.check_seed):
				quit(4)
				return
			seen[roll] = true
			detail.pairs.append([_play(other,foe,chapter,roll)[0],_play(played,foe,chapter,roll)[0]])
		if failed:
			quit(5)
			return
		results[key]=detail
	var output := FileAccess.open(PAIRS+"examples.json",FileAccess.WRITE)
	if not output:
		quit(6)
		return
	output.store_string(JSON.stringify(results))
	output.close()
	quit(0)
