extends SceneTree
## Read locally simulated, disjoint batches. The summary never decides moves.
## Example --prefix=release30 --count=96 --batch=16
const OUT := "res://.godot/rotation-routes/"
const SETS := ["blind","fixed","five","anchor","selective","command","respect","flexible"]
const KITS := ["guard","care","pursuit","bind","escort","mixed"]
var errors := 0

func _initialize() -> void:
	var prefix := "release30"
	var count := 96
	var batch := 16
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--prefix="): prefix = arg.get_slice("=",1).validate_filename()
		if arg.begins_with("--count="): count = int(arg.get_slice("=",1))
		if arg.begins_with("--batch="): batch = int(arg.get_slice("=",1))
	if count <= 0 or batch <= 0:
		quit(1)
		return
	var report := {}
	for name: String in SETS+KITS:
		var runs := {}
		for i in range(0,count,batch):
			var path := OUT+prefix+"-"+name+str(i)+".json"
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if not data is Dictionary or data.size()!=1:
				_fail("Unreadable batch "+path)
				continue
			for run: Dictionary in data.values()[0].runs:
				if runs.has(run.seed):
					_fail("Duplicate seed "+name+" "+run.seed)
					continue
				runs[run.seed] = run
		for i in range(count):
			if not runs.has("act-one-%d"%i): _fail("Missing seed %d in %s" % [i,name])
		if runs.size()!=count: _fail("Unexpected sample size in "+name)
		report[name] = summarize(name,runs.values())
		print("TEAM_ROUTE ",name," ",report[name].clears," ",report[name].fights," encounters")
	if errors:
		quit(1)
		return
	var out := FileAccess.open(OUT+prefix+"-review.json",FileAccess.WRITE)
	if out == null:
		quit(1)
		return
	out.store_string(JSON.stringify(report,"\t"))
	out.close()
	quit()

func _fail(message: String) -> void:
	if errors < 5: push_error(message)
	errors += 1

func summarize(name: String, runs: Array) -> Dictionary:
	var stats := {"clears":[0,0,0],"fights":0,"acts":{},"units":{},"links":{},"linked_runs":{},
		"paired":0,"rescued":0,"lost":0,"both_win":0,"shorter":0,"longer":0,"survived_more":0,
		"survived_fewer":0,"actions_saved":0,"survivor_delta":0,"flips":[]}
	for run: Dictionary in runs:
		var seen := {}
		for i in int(run.cleared): stats.clears[i] += 1
		for b: Dictionary in run.battles:
			stats.fights += 1
			for pool: Array in [[stats.acts,str(int(b.act))],[stats.units,b.enemy]]:
				var rows: Dictionary = pool[0]
				var group: String = pool[1]
				if not rows.has(group): rows[group] = {"count":0,"losses":0,"overtime":0,"actions":[]}
				var total: Dictionary = rows[group]
				total.count += 1
				if b.outcome!="victory": total.losses += 1
				if b.overtime: total.overtime += 1
				total.actions.append(int(b.actions))
			for link: String in b.links:
				stats.links[link] = stats.links.get(link,0)+int(b.links[link])
				seen[link] = true
			if name not in KITS: continue
			if b.kit != name: _fail("Unexpected kit "+name)
			if b.links.is_empty(): continue
			if not b.has_all(["without_links","prior_actions","prior_survivors","survivors"]) or b.without_links not in ["victory","defeat","draw"]:
				_fail("Incomplete replay "+run.seed)
				continue
			stats.paired += 1
			if b.outcome=="victory" and b.without_links=="victory":
				stats.both_win += 1
				var actions := int(b.prior_actions)-int(b.actions)
				var survivors := int(b.survivors)-int(b.prior_survivors)
				stats.actions_saved += actions
				stats.survivor_delta += survivors
				if actions: stats["shorter" if actions>0 else "longer"] += 1
				if survivors: stats["survived_more" if survivors>0 else "survived_fewer"] += 1
			elif (b.outcome=="victory") != (b.without_links=="victory"):
				stats["rescued" if b.outcome=="victory" else "lost"] += 1
				stats.flips.append([run.seed,int(b.act),int(b.row),b.enemy,b.outcome,b.links])
		for link in seen: stats.linked_runs[link] = stats.linked_runs.get(link,0)+1
	for pool: Dictionary in [stats.acts,stats.units]:
		for row: Dictionary in pool.values():
			row.actions.sort()
			row.p90 = row.actions[ceili(0.9*row.count)-1]
			row.erase("actions")
	return stats
