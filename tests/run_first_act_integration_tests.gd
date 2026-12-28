extends "res://tests/run_first_act_enemy_candidate_tests.gd"
const INTEGRATION_OUTPUT := "res://.godot/milestone-20261202/enemy-integration/calibrated-20261203/"
var samples := {}
var bound_examples := {}
var counter_records: Array[Dictionary] = []

func run() -> void:
	create_timer(240).timeout.connect(func(): quit(1))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(INTEGRATION_OUTPUT))
	if "--calibrated" in OS.get_cmdline_user_args():
		healing_calibration_contracts()
		calibrated_map_replays()
		contracts()
		var output := FileAccess.open(INTEGRATION_OUTPUT+"targeted.json",FileAccess.WRITE)
		output.store_string(JSON.stringify({"date":"2026-12-03","checks":checks,"failures":failures,"samples":samples,
			"scope":"Chapter healing HP contracts, five paired maps, unknown-content pairs, unchanged N1 contracts"},"\t"))
		output.close()
		print("FIRST_ACT_INTEGRATION_CALIBRATED_TESTS: 3 cases, %d checks, %d failures" % [checks,failures])
		quit(1 if failures else 0)
		return
	if "--focused" in OS.get_cmdline_user_args():
		healing_calibration_contracts()
		pool_contracts()
		bag_boundaries()
		contracts()
		var focused := FileAccess.open(INTEGRATION_OUTPUT+"focused-recheck.json",FileAccess.WRITE)
		focused.store_string(JSON.stringify({"cases":4,"checks":checks,"failures":failures,"samples":samples,
			"scope":"Pool, bag boundaries, N1 template/preview contracts. Reuses successful 200-map and 30-battle evidence from report.json."},"\t"))
		focused.close()
		print("FIRST_ACT_INTEGRATION_FOCUSED_TESTS: 4 cases, %d checks, %d failures" % [checks,failures])
		quit(1 if failures else 0)
		return
	healing_calibration_contracts()
	calibrated_map_replays()
	pool_contracts()
	bag_boundaries()
	map_sweep()
	unknown_contracts()
	bound_counter_battles()
	var report := {"date":"2026-12-03","config":"N2 teaching share 0.20; chapter healing I mechanism HP x1.5; N1 factory panels unchanged",
		"checks":checks,"failures":failures,"samples":samples,"counter_battles":counter_records,
		"completed_battles":completed_battles,"supplies":supplies,
		"scope":"Bound official map encounters + actual opening-shop purchases. Isolated comparisons, not natural whole-run progression."}
	var file := FileAccess.open(INTEGRATION_OUTPUT+"report.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t"))
	file.close()
	print("FIRST_ACT_INTEGRATION_TESTS: 7 cases, %d checks, %d battles, %d failures" % [checks,completed_battles,failures])
	quit(1 if failures else 0)

func is_candidate(encounter: EncounterDefinition) -> bool:
	return encounter != null and encounter.has_meta(&"candidate_id")

func check_calibrated_pair(before: EncounterDefinition, after: EncounterDefinition, factor: float) -> void:
	check(before.id == after.id and before.weight == after.weight and before.tags == after.tags and before.enemy_slots == after.enemy_slots, "Calibration preserves identity, selection weight, tags and formation")
	var normalized := after.duplicate(true) as EncounterDefinition
	for index in range(before.enemy_characters.size()):
		var old := before.enemy_characters[index]
		var current := after.enemy_characters[index]
		var targeted := old.definition_id == &"n1_healing_patrol_1_mechanism"
		var expected := roundi(old.base_stats.max_hp * factor) if targeted else old.base_stats.max_hp
		check(current.base_stats.max_hp == expected, "Only healing I mechanism gets chapter HP factor")
		if targeted: normalized.enemy_characters[index].base_stats.max_hp = old.base_stats.max_hp
	check(fingerprint(normalized) == fingerprint(before), "All remaining panels, skills and chapter multipliers unchanged")

func healing_calibration_contracts() -> void:
	check(ActDefinition.new().teaching_healing_hp_multiplier == 1.0, "Default chapter preserves original HP")
	check(ACT.teaching_healing_hp_multiplier == 1.5, "Official chapter selects 1.5")
	var original := ACT.duplicate(true) as ActDefinition
	original.teaching_healing_hp_multiplier = 1.0
	for value: float in [1.0,1.5,3.0]:
		var valid := ACT.duplicate() as ActDefinition
		valid.teaching_healing_hp_multiplier = value
		check(valid.validation_errors().is_empty(), "Finite inclusive calibration range")
	for value: float in [0.0,0.999,3.001,INF,-INF,NAN]:
		var invalid := ACT.duplicate() as ActDefinition
		invalid.teaching_healing_hp_multiplier = value
		check(not invalid.validation_errors().is_empty(), "Invalid calibration factor rejected")
	var isolated_before := {}
	for id in factory.ids(): isolated_before[id] = [fingerprint(factory.template(id)),fingerprint(factory.template(id,2,true))]
	for row in range(1,ACT.rows+1):
		var old_pool := original.encounter_pool(&"monster",row)
		var current_pool := ACT.encounter_pool(&"monster",row)
		check(old_pool.size() == current_pool.size(), "Calibration does not add encounters")
		for index in range(old_pool.size()):
			var before := old_pool[index]
			var after := current_pool[index]
			check_calibrated_pair(before,after,1.5)
			if not is_candidate(before): continue
			check(fingerprint(before) == fingerprint(factory.template(before.get_meta(&"candidate_id"))), "Factor 1 retains original N1 template")
			var scaled := ACT.scaled_encounter(after,row,&"monster")
			check(fingerprint(scaled) == fingerprint(ACT.scaled_encounter(scaled,row,&"monster")), "Calibrated HP and chapter curve applied once")
			var summary: Dictionary = factory.threat_summary(scaled)
			var party := enemies(scaled)
			for unit: Dictionary in summary.units:
				for field in UnitStats.NUMERIC_FIELDS:
					check(unit.stats[String(field)] == party[unit.slot].get_stats().get(field), "Calibrated public preview equals battle adapter")
			var saved := fingerprint(after)
			scaled.enemy_characters[1].base_stats.max_hp = 1
			scaled.enemy_characters[1].ultimate_skill.multiplier = 9
			check(fingerprint(after) == saved and fingerprint(ACT.encounter_pool(&"monster",row)[index]) == saved, "Independent pool and scaled resources never pollute later templates")
	for id in factory.ids():
		check(isolated_before[id] == [fingerprint(factory.template(id)),fingerprint(factory.template(id,2,true))], "N1 common factory and isolated II remain unchanged")
		check(factory.template(id,3,true) == null, "No new III template")
	for kind: StringName in [&"elite",&"boss"]:
		var before := original.encounter_pool(kind,12)
		var after := ACT.encounter_pool(kind,12)
		for index in range(before.size()): check(fingerprint(before[index]) == fingerprint(after[index]), "Other encounter categories unchanged")

func calibrated_map_replays() -> void:
	var original := ACT.duplicate(true) as ActDefinition
	original.teaching_healing_hp_multiplier = 1.0
	var healing_nodes := 0
	for index in range(5):
		var seed_text := "act-one-%d" % index
		var before := ActMapGenerator.generate(original,seed_text)
		var after := ActMapGenerator.generate(ACT,seed_text)
		check(before.errors.is_empty() and after.errors.is_empty(), "Paired official maps valid")
		check(before.nodes.keys() == after.nodes.keys(), "Same topology node IDs")
		for node: RunMapNode in before.nodes.values():
			var current: RunMapNode = after.get_node(node.id)
			check([node.row,node.column,node.parents,node.children,node.content_signature()] == [current.row,current.column,current.parents,current.children,current.content_signature()], "Same original path topology and encounter selection")
			if node.encounter != null:
				check_calibrated_pair(node.encounter,current.encounter,1.5)
				if node.encounter.get_meta(&"candidate_id",&"") == &"healing_patrol": healing_nodes += 1
	check(healing_nodes > 0, "Known-map healing cases actually exercised")
	var old_flow := RunFlowState.new()
	var new_flow := RunFlowState.new()
	check(old_flow.start_run(original,"n2-calibration") and new_flow.start_run(ACT,"n2-calibration"), "Paired unknown flows start")
	var unknown_healing := 0
	for row in [8,10,12]:
		for index in range(20):
			var node := RunMapNode.new()
			node.id = StringName("unknown_%d" % row)
			node.row = row
			node.map_type = &"unknown"
			for flow in [old_flow,new_flow]:
				flow.root_seed = "n2-unknown-%d" % index
				flow.unknown_odds = {&"monster":1.0,&"treasure":0.0,&"shop":0.0}
			var before: EncounterDefinition = old_flow._resolve_room(node).encounter
			var after: EncounterDefinition = new_flow._resolve_room(node).encounter
			check(node.resolved_encounter == null, "Unknown content not published by resolution probe")
			check_calibrated_pair(before,after,1.5)
			check(fingerprint(after) == fingerprint(ACT.scaled_encounter(after,row,&"monster")), "Unknown chapter scaling still once")
			if after.get_meta(&"candidate_id",&"") == &"healing_patrol": unknown_healing += 1
	check(unknown_healing > 0, "Unknown healing cases actually exercised")
	samples.calibration = {"paired_maps":5,"known_healing_nodes":healing_nodes,"unknown_pairs":60,"unknown_healing":unknown_healing}

func pool_ids(row: int) -> Array[StringName]:
	var result: Array[StringName] = []
	for entry in ACT.encounter_pool(&"monster",row): result.append(entry.id)
	return result

func legal_at(encounter: EncounterDefinition, row: int) -> bool:
	if not is_candidate(encounter): return true
	var spec: Dictionary = factory.specification(encounter.get_meta(&"candidate_id"))
	return not spec.is_empty() and row >= int(spec.row_min) and row <= int(spec.row_max) and int(encounter.get_meta(&"candidate_grade")) == 1

func pool_contracts() -> void:
	check(ACT.validation_errors().is_empty() and ACT.teaching_encounters_enabled, "Official chapter opts into valid integration")
	var baseline := ACT.duplicate(true) as ActDefinition
	baseline.teaching_encounters_enabled = false
	for row in range(1,ACT.rows+1):
		var pool := ACT.encounter_pool(&"monster",row)
		var weight := 0.0
		var teaching := 0.0
		var count := 0
		for entry in pool:
			weight += entry.weight
			check(entry.validation_errors().is_empty(), "Legal full pool entry")
			if is_candidate(entry):
				count += 1
				teaching += entry.weight
				check(legal_at(entry,row) and entry.hp_multiplier == 1 and entry.attack_multiplier == 1, "Only unscaled in-range I templates enter pool")
		check(count == factory.recommended_ids(row).size(), "Exact eligible candidate set at row %d" % row)
		check(teaching/weight <= .200001, "Pool candidate combined weight <=20 percent")
		if count: check(is_equal_approx(teaching/weight,.2), "Eligible pool uses configured combined share")
		check(baseline.encounter_pool(&"monster",row).size() == 6, "Opt-out retains six legacy templates")
	var legacy := ACT.duplicate() as ActDefinition
	legacy.exam_encounters_enabled = false
	check(legacy.encounter_pool(&"elite",10) == ACT.elite_encounters and legacy.encounter_pool(&"boss",16) == ACT.boss_encounters, "Exam opt-out preserves historical elite and boss resources")
	check(ACT.encounter_pool(&"elite",10).map(func(e): return e.id) == [&"exam_heavy_elite", &"exam_ward_elite"] and ACT.encounter_pool(&"boss",16)[0].id == &"exam_healing_boss", "Official exam pool explicitly replaces only elites and boss")
	var invalid := ACT.duplicate() as ActDefinition
	invalid.teaching_weight_share = .30
	check(not invalid.validation_errors().is_empty(), "Reject excessive share config")
	var one := ACT.encounter_pool(&"monster",10)
	var before := fingerprint(one[-1])
	var scaled := ACT.scaled_encounter(one[-1],10,&"monster")
	check(fingerprint(one[-1]) == before, "Scaling does not pollute authored template")
	check(fingerprint(scaled) == fingerprint(ACT.scaled_encounter(scaled,10,&"monster")), "Chapter multiplier applied once")
	scaled.enemy_characters[1].base_stats.max_hp = 1
	check(fingerprint(ACT.encounter_pool(&"monster",10)[-1]) == before, "New pool generation isolated from previous battle")

func bag_boundaries() -> void:
	var map := ActMap.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261202
	var bags := {}
	var node := RunMapNode.new()
	node.id = &"cache_test"
	node.map_type = &"monster"
	map.nodes[node.id] = node
	var counts := {}
	for row in [5,6,8,10,11,13,15]:
		node.row = row
		var seen := 0
		for draw in range(250):
			var chosen := ActMapGenerator._bind_encounter(ACT,map,node,bags,rng)
			check(chosen != null and legal_at(chosen,row), "Bag cannot leak expired candidate")
			if is_candidate(chosen): seen += 1
			check(bags.regular.all(func(entry): return not is_candidate(entry)), "Teaching is not a mandatory bag leftover")
		counts[str(row)] = {"draws":250,"teaching":seen}
		var expected := PackedStringArray()
		var entries := pool_ids(row)
		for id in entries: expected.append(String(id))
		expected.sort()
		check(bags["regular:pool_ids"] == expected, "Cached legal signature changes with layer")
		if row >= 6: check(seen > 20 and seen < 85, "Low-frequency opportunity sampled, not bag quota")
	check(map.errors.is_empty(), "Bag boundary checks remain legal")
	samples.bag = counts

func map_signature(map: ActMap) -> Array:
	var values := []
	for node in ActMapGenerator.sorted_nodes(map):
		values.append([node.id,node.row,node.map_type,node.parents,node.children,node.content_signature(),fingerprint(node.encounter) if node.encounter != null else ""])
	return values

func map_sweep() -> void:
	var eligible := 0
	var teaching := 0
	var by_id := {}
	var by_row := {}
	for index in range(200):
		var seed_value := "act-one-%d" % index if index < 5 else "n2-map-%d" % index
		var map := ActMapGenerator.generate(ACT,seed_value)
		check(map.is_valid(), "Integrated map valid: " + seed_value + str(map.errors))
		if index < 10: check(map_signature(map) == map_signature(ActMapGenerator.generate(ACT,seed_value)), "Official map deterministic replay")
		for node: RunMapNode in map.nodes.values():
			if node.map_type == &"unknown":
				check(node.encounter == null and node.resolved_encounter == null and node.resolved_type == &"", "Unrevealed unknown stays hidden at generation")
			if node.map_type != &"monster":
				check(not is_candidate(node.encounter), "Teaching only binds ordinary battles")
				continue
			check(node.encounter.id in pool_ids(node.row), "Known enemy belongs to same public pool")
			check(legal_at(node.encounter,node.row), "Known candidate within interval")
			for parent_id in node.parents:
				var parent := map.get_node(parent_id)
				if parent.map_type == &"monster": check(node.encounter.id != parent.encounter.id, "Parent encounter not repeated")
			if not factory.recommended_ids(node.row).is_empty(): eligible += 1
			var row_key := str(node.row)
			if not by_row.has(row_key): by_row[row_key] = {"ordinary":0,"teaching":0}
			by_row[row_key].ordinary += 1
			if is_candidate(node.encounter):
				teaching += 1
				by_row[row_key].teaching += 1
				var id: StringName = node.encounter.get_meta(&"candidate_id")
				by_id[String(id)] = int(by_id.get(String(id),0))+1
				var spec: Dictionary = factory.specification(id)
				if node.row == int(spec.row_max):
					if not bound_examples.has(id): bound_examples[id] = []
					if bound_examples[id].size() < 5: bound_examples[id].append({"root_seed":seed_value,"node":node.id,"row":node.row,"encounter":node.encounter})
	check(by_id.size() == 3, "All three I candidates actually bound")
	check(float(teaching)/eligible < .28, "Sample does not show bag-end teaching concentration")
	samples.maps = {"seeds":200,"eligible_ordinary_nodes":eligible,"teaching_nodes":teaching,"by_candidate":by_id,"by_row":by_row}

func unknown_contracts() -> void:
	var flow := RunFlowState.new()
	check(flow.start_run(ACT,"n2-hidden"), "Actual integrated flow starts")
	var state := flow._unknown_rng.state
	for node: RunMapNode in flow.map.nodes.values():
		if node.map_type == &"unknown":
			check(flow.inspect_node(node.id).resolved_encounter == null, "Inspection never reveals unknown")
	check(flow._unknown_rng.state == state, "Inspection never advances unknown RNG")
	var total := 0
	var teaching := 0
	var by_id := {}
	# Force only the room-type roll in this contract fixture. Enemy content still
	# uses the production unknown-content RNG and the official weighted pool.
	for row in range(5,16):
		for index in range(80):
			flow.root_seed = "n2-unknown-%d" % index
			flow.unknown_odds = {&"monster":1.0,&"treasure":0.0,&"shop":0.0}
			var node := RunMapNode.new()
			node.id = StringName("unknown_%d" % row)
			node.row = row
			node.map_type = &"unknown"
			var result := flow._resolve_room(node)
			var encounter: EncounterDefinition = result.get(&"encounter")
			check(encounter != null and encounter.id in pool_ids(row) and legal_at(encounter,row), "Unknown monster uses same pool and range")
			check(node.resolved_encounter == null, "Resolution builds result without prematurely publishing")
			check(is_equal_approx(encounter.hp_multiplier,.30+(row-1)*.025), "Unknown chapter scaling exactly once")
			var repeat := flow._resolve_room(node)
			check(fingerprint(encounter) == fingerprint(repeat.encounter), "Unknown content stream deterministic")
			if row >= 6:
				total += 1
				if is_candidate(encounter):
					teaching += 1
					var id := String(encounter.get_meta(&"candidate_id"))
					by_id[id] = int(by_id.get(id,0))+1
			if index == 0:
				flow.map.nodes[node.id] = node
				check(flow._open_node(node), "Resolved unknown commits")
				check(flow.current_encounter() == node.resolved_encounter, "Battle uses exact committed encounter")
	check(by_id.size() == 3 and float(teaching)/total < .28, "All three sampled in unknown pool at low frequency")
	samples.unknown = {"eligible_monsters":total,"teaching":teaching,"by_candidate":by_id,"note":"forced monster type; content draw unchanged"}

func bound_counter_battles() -> void:
	for id in factory.ids():
		check(bound_examples.has(id) and bound_examples[id].size() == 5, "Five actually bound examples for " + String(id))
		if not bound_examples.has(id): continue
		var indices := [0,1,2] if id == &"heavy_patrol" else [0,5,6]
		var supply := real_opening(indices)
		supplies.append(supply)
		var before := {2:1,5:0,6:2} if id == &"heavy_patrol" else {2:0,5:5,6:6}
		var after := {2:0,5:1,6:2} if id == &"heavy_patrol" else {2:0,4:6,6:5} if id == &"healing_patrol" else {2:0,5:5,8:6}
		for example: Dictionary in bound_examples[id]:
			var encounter: EncounterDefinition = example.encounter
			var summary: Dictionary = factory.threat_summary(encounter)
			var actual_party := enemies(encounter)
			for unit_summary: Dictionary in summary.units:
				for field in UnitStats.NUMERIC_FIELDS:
					check(unit_summary.stats[String(field)] == actual_party[unit_summary.slot].get_stats().get(field), "Bound preview equals actual chapter adapter")
			var seed_value := RunRandom.create_rng(example.root_seed,ACT.id,&"battle",example.node).seed
			var original := fingerprint(encounter)
			var first := simulate(encounter,before,supply,seed_value)
			var second := simulate(encounter,after,supply,seed_value)
			check(fingerprint(encounter) == original, "Two real battles do not mutate published encounter")
			counter_records.append({"candidate":String(id),"root_seed":example.root_seed,"node":example.node,"row":example.row,
				"encounter":String(encounter.id),"summary":summary,"budget":45,"before":first,"after":second})
