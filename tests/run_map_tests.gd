extends SceneTree

const ACT := preload("res://data/run/prototype_act.tres")

var _checks: int = 0
var _failures: int = 0


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	for method: StringName in [&"test_resource_validation", &"test_random_derivation", &"test_content_binding", &"test_equivalent_pruning", &"test_seed_sweep"]:
		if call(method) != true:
			_failures += 1
			push_error("%s did not complete" % method)
	print("RUN_MAP_TESTS: 5 cases, %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(message)


func test_resource_validation() -> bool:
	check(ACT.validation_errors().is_empty(), "Default chapter and all authored encounters validate")
	check(ACT.formation != null and ACT.battle_rules != null, "Chapter references existing formation and battle rules")
	var invalid := ACT.duplicate() as ActDefinition
	invalid.weak_encounters = []
	check(not ActMapGenerator.generate(invalid, "bad-pool").is_valid(), "Missing pool is a generation error")
	check(not ActMapGenerator.generate(ACT, "").is_valid(), "Empty seed rejected")
	check(not ActMapGenerator.generate(ACT, "a\nb").is_valid(), "Newline seed rejected")
	var encounter := ACT.weak_encounters[0].duplicate() as EncounterDefinition
	encounter.enemy_slots = [2, 2]
	encounter.enemy_characters = [ACT.weak_encounters[0].enemy_characters[0], ACT.weak_encounters[0].enemy_characters[0]]
	check(not encounter.validation_errors().is_empty(), "Duplicate enemy slots rejected")
	invalid = ACT.duplicate() as ActDefinition
	invalid.rest_mean = 100.0
	invalid.rest_deviation = 0.0
	check(not ActMapGenerator.generate(invalid, "bounded").is_valid(), "Unreachable truncated distribution exhausts bounded sampling with error")
	var broken_map := ActMapGenerator.generate(ACT, "broken-validation")
	broken_map.nodes.erase(broken_map.get_node(broken_map.entry_id).children[0])
	check(not ActMapGenerator.validate_map(ACT, broken_map).is_empty(), "Malformed missing-node links return diagnostics without crashing validation")
	return true


func test_random_derivation() -> bool:
	var first := RunRandom.create_rng("seed", ACT.id, &"map")
	var second := RunRandom.create_rng("seed", ACT.id, &"map")
	check(first.seed == second.seed, "SHA seed derivation repeats")
	check(first.seed == -7943545237897911776, "SHA-256 LF payload uses signed little-endian first eight bytes")
	check(first.seed != RunRandom.create_rng("seed", ACT.id, &"battle", &"r01_c0").seed, "Independent stream and node seeds differ")
	check(first.seed != RunRandom.create_rng("Seed", ACT.id, &"map").seed, "Root seed case preserved")
	for _index in range(10):
		check(first.randi() == second.randi(), "RNG sequence deterministic")
	check(ActMapGenerator._normal_target(first, 6.5, 0.0, 0, 10) == 6, "Exact half rounds to even lower integer")
	check(ActMapGenerator._normal_target(first, 7.5, 0.0, 0, 10) == 8, "Exact half rounds to even upper integer")
	return true


func _node(map: ActMap, id: StringName, row: int, kind: StringName = &"monster") -> RunMapNode:
	var node := RunMapNode.new()
	node.id = id
	node.row = row
	node.map_type = kind
	map.nodes[id] = node
	return node


func _link(a: RunMapNode, b: RunMapNode) -> void:
	a.children.append(b.id)
	b.parents.append(a.id)


func test_content_binding() -> bool:
	var act := ACT.duplicate() as ActDefinition
	var first := ACT.regular_encounters[0].duplicate() as EncounterDefinition
	var second := ACT.regular_encounters[1].duplicate() as EncounterDefinition
	var third := ACT.regular_encounters[2].duplicate() as EncounterDefinition
	first.tags = [&"shared"]
	second.tags = [&"shared"]
	third.tags = [&"different"]
	act.regular_encounters = [first, second, third]
	var map := ActMap.new()
	var parent_a := _node(map, &"pa", 6)
	var parent_b := _node(map, &"pb", 6)
	var child := _node(map, &"child", 7)
	parent_a.encounter = first
	parent_b.encounter = second
	_link(parent_a, child)
	_link(parent_b, child)
	var rng := RunRandom.create_rng("binding", act.id, &"known_content")
	var bags: Dictionary = {}
	var chosen := ActMapGenerator._bind_encounter(act, map, child, bags, rng)
	check(chosen == third, "All same-kind direct parents excluded simultaneously")
	parent_b.map_type = &"unknown"
	bags = {"regular": [second, third]}
	check(ActMapGenerator._bind_encounter(act, map, child, bags, rng) == third, "Tag-disjoint candidate preferred")
	bags = {"regular": [second]}
	check(ActMapGenerator._bind_encounter(act, map, child, bags, rng) == second, "Tag preference relaxes when bag has only same-tag legal ID")
	bags = {"regular": [first]}
	check(ActMapGenerator._bind_encounter(act, map, child, bags, rng).id != first.id, "Bag of blocked IDs refills from full legal pool")
	act.regular_encounters = [first]
	bags.clear()
	check(ActMapGenerator._bind_encounter(act, map, child, bags, rng) == null and not map.errors.is_empty(), "Insufficient full pool reports configuration error")
	return true


func _diamond(different_encounter: bool) -> ActMap:
	var map := ActMap.new()
	var fork := _node(map, &"fork", 1, &"unknown")
	var join := _node(map, &"join", 3, &"treasure")
	for index in range(3):
		var node := _node(map, StringName("branch%d" % index), 2)
		node.encounter = ACT.weak_encounters[index if different_encounter else (1 if index == 2 else 0)]
		_link(fork, node)
		_link(node, join)
	return map


func test_equivalent_pruning() -> bool:
	var rng := RunRandom.create_rng("prune", ACT.id, &"map")
	var map := _diamond(true)
	check(ActMapGenerator.prune_equivalent_branches(map, rng) == 0 and map.nodes.size() == 5, "Same room type but different encounters preserves meaningful branches")
	map = _diamond(false)
	check(ActMapGenerator.prune_equivalent_branches(map, rng) == 1 and map.get_node(&"fork").children.size() == 2, "Equivalent exclusive branch safely pruned")
	for node: RunMapNode in map.nodes.values():
		for id in node.children:
			check(map.get_node(id) != null and node.id in map.get_node(id).parents, "Pruned graph child/parent links remain symmetric")
	map = _diamond(false)
	var external := _node(map, &"external", 1, &"shop")
	_link(external, map.get_node(&"branch0"))
	check(ActMapGenerator.prune_equivalent_branches(map, rng) == 0, "Externally shared branch is never removed")
	return true


func _fingerprint(map: ActMap) -> String:
	var rows: Array[String] = []
	for node in ActMapGenerator.sorted_nodes(map):
		rows.append("%s:%d:%d:%s:%s:%s:%s" % [node.id, node.row, node.column, node.is_fixed, node.content_signature(), node.parents, node.children])
	return "\n".join(rows) + str(map.targets) + str(map.actual_counts) + str(map.fixed_counts) + str(map.missing_counts)


func test_seed_sweep() -> bool:
	var min_nodes := 10000
	var max_nodes := 0
	var total_nodes := 0
	var missing_totals: Dictionary = {&"rest_site": 0, &"shop": 0, &"elite": 0, &"unknown": 0}
	var target_totals: Dictionary = missing_totals.duplicate()
	var actual_totals: Dictionary = missing_totals.duplicate()
	var pruned_total := 0
	for index in range(1000):
		var seed_text := str(index)
		var map := ActMapGenerator.generate(ACT, seed_text)
		check(map.is_valid(), "Seed %s validates: %s" % [seed_text, map.errors])
		if not map.is_valid():
			continue
		check(ActMapGenerator.validate_map(ACT, map).is_empty(), "Published seed %s remains valid" % seed_text)
		min_nodes = mini(min_nodes, map.nodes.size())
		max_nodes = maxi(max_nodes, map.nodes.size())
		total_nodes += map.nodes.size()
		pruned_total += map.pruned_nodes
		for kind: StringName in missing_totals:
			missing_totals[kind] += int(map.missing_counts.get(kind, 0))
			target_totals[kind] += int(map.targets.get(kind, 0))
			actual_totals[kind] += int(map.actual_counts.get(kind, 0))
			check(int(map.missing_counts[kind]) == maxi(0, int(map.targets[kind]) - int(map.actual_counts.get(kind, 0))), "Fixed nodes never count against random quota")
		check(int(map.targets[&"rest_site"]) in [6, 7] and int(map.targets[&"unknown"]) >= 10 and int(map.targets[&"unknown"]) <= 14, "Truncated targets remain in accepted range")
		if index % 100 == 0:
			print("MAP_SWEEP_PROGRESS: %d / 1000" % index)
		var copy := ActMapGenerator.generate(ACT, seed_text)
		check(_fingerprint(map) == _fingerprint(copy), "Seed %s map, content and statistics repeat" % seed_text)
	print("MAP_SWEEP: seeds=1000 nodes_min=%d nodes_max=%d nodes_mean=%.3f pruned=%d targets=%s actual=%s missing=%s" % [min_nodes, max_nodes, float(total_nodes) / 1000.0, pruned_total, target_totals, actual_totals, missing_totals])
	return true
