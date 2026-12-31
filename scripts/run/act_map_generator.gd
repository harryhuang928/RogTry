class_name ActMapGenerator
extends RefCounted
## Pure generation: no UI, clock, global random, or mutable run state.

const SPECIAL_TYPES: Array[StringName] = [&"rest_site", &"shop", &"elite", &"unknown"]
const NO_ADJACENT: Array[StringName] = [&"elite", &"rest_site", &"shop", &"treasure"]
const COMBAT_TYPES: Array[StringName] = [&"monster", &"elite", &"boss"]


static func generate(act: ActDefinition, seed_text: String, opening_rewards := false, difficulty := 0, previous_groups: Dictionary = {}) -> ActMap:
	var result := ActMap.new()
	result.seed = seed_text
	result.reserved_groups = previous_groups.duplicate()
	result.generator_version = RunRandom.VERSION
	if act == null:
		result.errors.append("缺少章节配置。")
		return result
	result.errors.append_array(act.validation_errors())
	if not RunRandom.valid_token(seed_text):
		result.errors.append("种子必须为非空且不含换行的字符串。")
	if not result.errors.is_empty():
		return result
	var map_rng := RunRandom.create_rng(seed_text, act.id, &"map")
	var content_rng := RunRandom.create_rng(seed_text, act.id, &"known_content")
	var rest_target := _normal_target(map_rng, act.rest_mean, act.rest_deviation, act.rest_min, act.rest_max)
	var unknown_target := _normal_target(map_rng, act.unknown_mean, act.unknown_deviation, act.unknown_min, act.unknown_max)
	if rest_target < 0 or unknown_target < 0:
		result.errors.append("受限正态目标在 4096 次采样内未收敛，种子：%s" % seed_text)
		return result
	result.targets = {&"rest_site": rest_target, &"shop": act.shop_target, &"elite": act.elite_target, &"unknown": unknown_target}
	# The authored campaign has fewer rooms across each row than the sandbox.
	if _campaign_routes(act):
		# Shorter chapters keep room for ordinary fights alongside the four elite targets.
		result.targets[&"unknown"] = roundi(clampi(unknown_target - 4, 7, 9) * act.rows / 15.0)
		result.targets[&"elite"] = mini(act.elite_target, 4)
	_build_topology(act, result, map_rng)
	_assign_fixed(act, result, opening_rewards and act.id == &"first_act")
	_assign_types(act, result, map_rng)
	var bags: Dictionary = {}
	for node in sorted_nodes(result):
		if node.map_type in COMBAT_TYPES:
			node.encounter = _bind_encounter(act, result, node, bags, content_rng)
			if node.encounter == null:
				return result
	for _cycle in range(3):
		var removed := prune_equivalent_branches(result, map_rng)
		var repaired := _repair_types(act, result, map_rng)
		for node in repaired:
			node.encounter = null
			if node.map_type in COMBAT_TYPES:
				node.encounter = _bind_encounter(act, result, node, bags, content_rng)
				if node.encounter == null:
					return result
		if removed == 0 and repaired.is_empty():
			break
	# Preserve the original paths, encounters and RNG stream on both sides of 40.
	if difficulty >= 40 and _campaign_routes(act):
		_add_pressure(act, result, bags)
	# Prepare surviving encounters once, including pressure conversions. Hidden
	# rooms use the same chapter rule when their encounter is revealed.
	for node in sorted_nodes(result):
		if node.encounter == null: continue
		act.configure_lineup(node.encounter, node, difficulty, result.seed, node.map_type)
		if _campaign_routes(act) and not preload("res://scripts/run/formation_deck.gd").assign(
				node.encounter, act.id, node, result.seed, result.reserved_groups):
			result.errors.append("无法为 %s 分配未出现的敌阵。" % node.id)
			return result
	_count_types(result)
	for kind in SPECIAL_TYPES:
		var missing: int = maxi(0, int(result.targets.get(kind, 0)) - int(result.actual_counts.get(kind, 0)))
		result.missing_counts[kind] = missing
		if missing > 0:
			result.diagnostics.append("%s 随机目标 %d，实际 %d，缺额 %d（布局约束优先）。" % [kind, result.targets[kind], result.actual_counts.get(kind, 0), missing])
	var fallback_siblings := _count_monster_siblings(result)
	if fallback_siblings > 0:
		result.diagnostics.append("保留 %d 对普通战斗兄弟节点；敌阵签名参与等价分支检查。" % fallback_siblings)
	result.errors.append_array(validate_map(act, result))
	return result


static func _normal_target(rng: RandomNumberGenerator, mean: float, deviation: float, lower: int, upper: int) -> int:
	for _attempt in range(4096):
		var value := rng.randfn(mean, deviation)
		var floor_value := floori(value)
		var fraction := value - float(floor_value)
		var rounded: int = floor_value
		if fraction > 0.5 or (fraction == 0.5 and floor_value % 2 != 0):
			rounded += 1
		if rounded >= lower and rounded <= upper:
			return rounded
	return -1


static func sorted_nodes(map: ActMap) -> Array[RunMapNode]:
	var result: Array[RunMapNode] = []
	for node: RunMapNode in map.nodes.values():
		result.append(node)
	result.sort_custom(func(a: RunMapNode, b: RunMapNode) -> bool:
		if a.row != b.row:
			return a.row < b.row
		if a.column != b.column:
			return a.column < b.column
		return String(a.id) < String(b.id))
	return result


static func _make_node(map: ActMap, row: int, column: int, node_id: StringName = &"") -> RunMapNode:
	var stable_id := node_id if node_id != &"" else StringName("r%02d_c%d" % [row, column])
	if map.nodes.has(stable_id):
		return map.get_node(stable_id)
	var node := RunMapNode.new()
	node.id = stable_id
	node.row = row
	node.column = column
	map.nodes[stable_id] = node
	return node


static func _connect(parent: RunMapNode, child: RunMapNode) -> void:
	if child.id not in parent.children:
		parent.children.append(child.id)
		parent.children.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	if parent.id not in child.parents:
		child.parents.append(parent.id)
		child.parents.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))


static func _campaign_routes(act: ActDefinition) -> bool:
	return act.recruitment_act and act.rows > act.treasure_row and act.columns == 7 and act.treasure_row == 9


static func _campaign_topology(act: ActDefinition, map: ActMap, rng: RandomNumberGenerator) -> void:
	var wide := [1, 3, 5]
	var narrow := [2, 4]
	# Pairs of junctions span both wings without dead ends or crossing edges.
	var route := RunRandom.create_rng(map.seed, act.id, &"branch_shapes")
	var bridges := [[wide, narrow], [narrow, wide], [[1, 4], narrow], [[2, 5], narrow],
			[[1, 2, 4, 5], narrow], [[1, 3, 4, 5], narrow], [[1, 2, 3, 5], narrow]]
	var bridge: Array = bridges[route.randi_range(0, bridges.size() - 1)]
	var approaches := [[1, 2, 3, 4, 5], [1, 2, 4, 5], [1, 3, 4, 5], [1, 2, 3, 5]]
	var approach: Array = approaches[route.randi_range(0, approaches.size() - 1)]
	var gates := [2, 3, 4] if 3 in approach or route.randi_range(0, 1) else narrow
	var lanes := [[3], wide, narrow, wide, bridge[0], bridge[1], wide, approach, gates, [3]]
	# Preserve the map-type stream's original single draw before assigning rooms.
	var exit_side := 2 if rng.randi_range(0, 1) == 0 else 4
	var approach_side := 2 if route.randi_range(0, 1) == 0 else 4
	for row in range(act.treasure_row + 1, act.rows + 1):
		if row == act.treasure_row + 1 and row + 1 >= act.rows and route.randi_range(0, 1) == 0:
			lanes.append([2, 3] if exit_side == 2 else [3, 4])
		else:
			lanes.append(wide if row < act.rows and row % 2 == 1 else narrow)
	lanes.append([3])
	var previous: Array[RunMapNode] = []
	for row in range(lanes.size()):
		var current: Array[RunMapNode] = []
		for col: int in lanes[row]:
			var id := map.entry_id if row == 0 else (map.boss_id if row == act.rows + 1 else &"")
			var next := _make_node(map, row, col, id)
			for parent in previous:
				if row == act.treasure_row - 1 and parent.column == 3 and col != 3: continue
				if row == 7 and approach.size() == 5 and parent.column == 3 and col == approach_side: continue
				if row == 1 or absi(parent.column - col) <= 1:
					_connect(parent, next)
			current.append(next)
		previous = current


static func _build_topology(act: ActDefinition, map: ActMap, rng: RandomNumberGenerator) -> void:
	if _campaign_routes(act):
		_campaign_topology(act, map, rng)
		return
	var first_start := -1
	for path_index in range(act.path_count):
		var start_candidates: Array[int] = []
		for column in range(act.columns):
			if path_index != 1 or column != first_start:
				start_candidates.append(column)
		var start: int = start_candidates[rng.randi_range(0, start_candidates.size() - 1)]
		if path_index == 0:
			first_start = start
		var current := _make_node(map, 1, start)
		for row in range(2, act.rows + 1):
			var candidates: Array[int] = []
			for column in range(maxi(0, current.column - 1), mini(act.columns, current.column + 2)):
				if not _would_cross(map, row - 1, current.column, column):
					candidates.append(column)
			# A zero-horizontal step is always legal with adjacent-column edges.
			var next_column: int = candidates[rng.randi_range(0, candidates.size() - 1)]
			var next := _make_node(map, row, next_column)
			_connect(current, next)
			current = next
	var entry := _make_node(map, 0, act.columns / 2, map.entry_id)
	var boss := _make_node(map, act.rows + 1, act.columns / 2, map.boss_id)
	for node in sorted_nodes(map):
		if node.row == 1:
			_connect(entry, node)
		elif node.row == act.rows:
			_connect(node, boss)


static func _would_cross(map: ActMap, row: int, from_column: int, to_column: int) -> bool:
	for node: RunMapNode in map.nodes.values():
		if node.row != row:
			continue
		for child_id in node.children:
			var child := map.get_node(child_id)
			if child != null and (node.column - from_column) * (child.column - to_column) < 0:
				return true
	return false


static func _assign_fixed(act: ActDefinition, map: ActMap, opening_rewards := false) -> void:
	for node in sorted_nodes(map):
		if node.id == map.entry_id:
			node.map_type = &"ancient"
		elif node.id == map.boss_id:
			node.map_type = &"boss"
		elif opening_rewards and node.row in [1, 2]:
			node.map_type = &"monster"
			node.opening_gold = 26 + node.row
		elif node.row == 1:
			node.map_type = &"monster"
		elif node.row == act.treasure_row:
			node.map_type = &"treasure"
		elif node.row == act.rows:
			node.map_type = &"rest_site" if act.rest_enabled else &"monster"
		else:
			continue
		node.is_fixed = true


static func _can_assign(act: ActDefinition, map: ActMap, node: RunMapNode, kind: StringName) -> bool:
	if node.is_fixed:
		return false
	if kind in [&"elite", &"rest_site"] and node.row <= act.early_safe_rows:
		return false
	if kind == &"rest_site" and node.row > act.rows - act.top_rest_exclusion:
		return false
	if kind in NO_ADJACENT:
		for adjacent_id in node.parents + node.children:
			var adjacent := map.get_node(adjacent_id)
			if adjacent == null or adjacent.map_type == kind:
				return false
	for parent_id in node.parents:
		var parent := map.get_node(parent_id)
		if parent == null:
			return false
		for sibling_id in parent.children:
			var sibling := map.get_node(sibling_id)
			if sibling == null or (sibling_id != node.id and sibling.map_type == kind):
				return false
	return true


static func _assign_types(act: ActDefinition, map: ActMap, rng: RandomNumberGenerator) -> void:
	var queue: Array[StringName] = []
	for kind in SPECIAL_TYPES:
		for _index in range(int(map.targets[kind])):
			queue.append(kind)
	if _campaign_routes(act):
		# Both paths into a fork can choose a detour or a fight.
		var forks := [3, 6]
		for row in range(act.treasure_row + 2, act.rows, 2): forks.append(row)
		for row in forks:
			var detour := map.get_node(StringName("r%02d_c3" % row))
			if &"unknown" in queue:
				detour.map_type = &"unknown"
				queue.erase(&"unknown")
		for row in forks:
			if row <= act.early_safe_rows: continue
			var side := 1 if rng.randi_range(0, 1) == 0 else 5
			var challenge := map.get_node(StringName("r%02d_c%d" % [row, side]))
			if &"elite" in queue and _can_assign(act, map, challenge, &"elite"):
				challenge.map_type = &"elite"
				queue.erase(&"elite")
	for _pass in range(3):
		var candidates: Array[RunMapNode] = []
		for node in sorted_nodes(map):
			if not node.is_fixed and node.map_type == &"unassigned":
				candidates.append(node)
		RunRandom.shuffle(candidates, rng)
		for node in candidates:
			for _attempt in range(queue.size()):
				var kind: StringName = queue.pop_front()
				if _can_assign(act, map, node, kind):
					node.map_type = kind
					break
				queue.append(kind)
	for node in sorted_nodes(map):
		if node.map_type == &"unassigned":
			node.map_type = &"monster"


static func _repair_types(act: ActDefinition, map: ActMap, rng: RandomNumberGenerator) -> Array[RunMapNode]:
	_count_types(map)
	var repaired: Array[RunMapNode] = []
	var candidates: Array[RunMapNode] = []
	for node in sorted_nodes(map):
		if not node.is_fixed and node.map_type == &"monster":
			candidates.append(node)
	RunRandom.shuffle(candidates, rng)
	for kind in SPECIAL_TYPES:
		var missing: int = int(map.targets[kind]) - int(map.actual_counts.get(kind, 0))
		for node in candidates:
			if missing <= 0:
				break
			if node.map_type != &"monster" or not _can_assign(act, map, node, kind):
				continue
			node.map_type = kind
			node.encounter = null
			repaired.append(node)
			missing -= 1
	return repaired


static func _add_pressure(act: ActDefinition, map: ActMap, bags: Dictionary) -> void:
	var choices: Array[RunMapNode] = []
	var count := 0
	for node in sorted_nodes(map):
		if node.map_type == &"elite": count += 1
		if node.map_type != &"monster" or node.row <= 5: continue
		if act.id == &"first_act" and node.row <= act.treasure_row: continue
		if _can_assign(act, map, node, &"elite"): choices.append(node)
	map.targets[&"elite"] = 5
	var rng := RunRandom.create_rng(map.seed, act.id, &"elite_pressure")
	RunRandom.shuffle(choices, rng)
	for node in choices:
		if count >= 5: break
		if not _can_assign(act, map, node, &"elite"): continue
		node.map_type = &"elite"
		node.encounter = _bind_encounter(act, map, node, bags, rng)
		count += 1


static func _bind_encounter(act: ActDefinition, map: ActMap, node: RunMapNode, bags: Dictionary, rng: RandomNumberGenerator) -> EncounterDefinition:
	var pool := act.encounter_pool(node.map_type, node.row).duplicate()
	pool.sort_custom(func(a: EncounterDefinition, b: EncounterDefinition) -> bool: return String(a.id) < String(b.id))
	var bag_key := String(node.map_type)
	if node.map_type == &"monster":
		bag_key = "weak" if node.row <= act.weak_last_row else "regular"
	# Teaching candidates are weighted opportunities, never mandatory bag leftovers.
	# Rebind cached entries by stable ID: factories return fresh resources per call.
	var rotating: Array[EncounterDefinition] = []
	var teaching: Array[EncounterDefinition] = []
	var signature := PackedStringArray()
	for encounter in pool:
		signature.append(String(encounter.id))
		if _is_teaching(encounter): teaching.append(encounter)
		else: rotating.append(encounter)
	var signature_key := bag_key + ":pool_ids"
	if not bags.has(bag_key) or (bags.has(signature_key) and bags[signature_key] != signature) or bags[bag_key].is_empty():
		bags[bag_key] = rotating.duplicate()
	else:
		var remaining_ids: Array[StringName] = []
		for previous: EncounterDefinition in bags[bag_key]: remaining_ids.append(previous.id)
		bags[bag_key] = rotating.filter(func(entry): return entry.id in remaining_ids)
	bags[signature_key] = signature
	var forbidden_ids: Array[StringName] = []
	var preferred_tags: Array[StringName] = []
	for parent_id in node.parents:
		var parent := map.get_node(parent_id)
		if parent.map_type != node.map_type or parent.encounter == null:
			continue
		forbidden_ids.append(parent.encounter.id)
		for tag in parent.encounter.tags:
			if tag not in preferred_tags:
				preferred_tags.append(tag)
	var legal: Array[EncounterDefinition] = []
	for encounter: EncounterDefinition in bags[bag_key]:
		if encounter.id not in forbidden_ids:
			legal.append(encounter)
	if legal.is_empty():
		for encounter: EncounterDefinition in rotating:
			if encounter.id not in forbidden_ids:
				legal.append(encounter)
		bags[bag_key] = legal.duplicate()
	if legal.is_empty():
		map.errors.append("节点 %s 无合法常规遭遇，不能以教学候选强制补位。" % node.id)
		return null
	for encounter in teaching:
		if encounter.id not in forbidden_ids: legal.append(encounter)
	if legal.is_empty():
		map.errors.append("节点 %s 无可绑定遭遇：全部 %s 遭遇与直接父节点 ID 重复。" % [node.id, bag_key])
		return null
	var preferred: Array[EncounterDefinition] = []
	for encounter in legal:
		var overlaps := false
		for tag in encounter.tags:
			if tag in preferred_tags:
				overlaps = true
				break
		if not overlaps:
			preferred.append(encounter)
	if not preferred.is_empty() and preferred.any(func(entry): return not _is_teaching(entry)):
		legal = preferred
	elif not preferred.is_empty():
		# Tag preference must not turn a 20% teaching opportunity into a forced draw.
		legal = legal.filter(func(entry): return not _is_teaching(entry) or entry in preferred)
	var ordinary_weight := 0.0
	var teaching_weight := 0.0
	for encounter in legal:
		if _is_teaching(encounter): teaching_weight += encounter.weight
		else: ordinary_weight += encounter.weight
	var teaching_scale := 1.0
	if teaching_weight > 0 and ordinary_weight > 0:
		teaching_scale = minf(1.0, ordinary_weight * act.teaching_weight_share / (1.0 - act.teaching_weight_share) / teaching_weight)
	var weight_total := 0.0
	for encounter in legal:
		weight_total += encounter.weight * (teaching_scale if _is_teaching(encounter) else 1.0)
	var roll := rng.randf() * weight_total
	var selected: EncounterDefinition = legal.back()
	for encounter in legal:
		roll -= encounter.weight * (teaching_scale if _is_teaching(encounter) else 1.0)
		if roll < 0.0:
			selected = encounter
			break
	var remaining: Array = bags[bag_key]
	if not _is_teaching(selected): remaining.erase(selected)
	bags[bag_key] = remaining
	var assigned := act.scaled_encounter(selected, node.row, node.map_type, node.opening_gold > 0)
	if node.opening_gold:
		# Keep the existing lane rules and let an ordinary opening purchase act quickly.
		assigned.hp_multiplier = 0.12 if node.row == 1 else 0.16
		assigned.attack_multiplier = 0.16 if node.row == 1 else 0.21
		# Defense is subtracted after skill scaling. A lone escort can now clear
		# a guard in two basics, including one block, without changing its skill.
		for i in assigned.enemy_characters.size():
			var original := assigned.enemy_characters[i]
			if original.definition_id != &"guard": continue
			var guard := original.duplicate() as CharacterDefinition
			guard.base_stats = original.base_stats.copy()
			guard.base_stats.max_hp = 25000
			guard.base_stats.physical_defense = 1000
			guard.base_stats.magic_defense = 1000
			assigned.enemy_characters[i] = guard
		assigned.description = "补给战 · 过关得 " + node.opening_reward_text() + "。本场守卫的生命和双防较低。每场满状态开战。"
	if act.encounter_buffs_enabled and node.map_type in [&"elite", &"boss"]:
		assigned = assigned.duplicate(true) as EncounterDefinition
		assigned.battle_buffs = preload("res://scripts/run/encounter_buff_catalog.gd").roll(
			3 if node.map_type == &"boss" else 1,
			RunRandom.create_rng(map.seed, act.id, &"encounter_buffs", node.id))
	return assigned


static func _is_teaching(encounter: EncounterDefinition) -> bool:
	return encounter.has_meta(&"candidate_id")


static func _exclusive_path(map: ActMap, child_id: StringName) -> Dictionary:
	var chain: Array[StringName] = []
	var signatures: Array[String] = []
	var current := map.get_node(child_id)
	while current != null and current.parents.size() == 1 and current.children.size() == 1:
		chain.append(current.id)
		signatures.append(current.content_signature())
		current = map.get_node(current.children[0])
	if chain.is_empty() or current == null:
		return {}
	return {"chain": chain, "join": current.id, "signature": "|".join(signatures)}


static func prune_equivalent_branches(map: ActMap, rng: RandomNumberGenerator) -> int:
	var removed := 0
	for fork in sorted_nodes(map):
		if not map.nodes.has(fork.id) or fork.children.size() < 2:
			continue
		var groups: Dictionary = {}
		for child_id in fork.children:
			var path := _exclusive_path(map, child_id)
			if path.is_empty():
				continue
			var key := "%s/%s/%s" % [path["join"], path["chain"].size(), path["signature"]]
			if not groups.has(key):
				groups[key] = []
			groups[key].append(path)
		var keys := groups.keys()
		keys.sort()
		for key in keys:
			var paths: Array = groups[key]
			if paths.size() < 2:
				continue
			RunRandom.shuffle(paths, rng)
			for index in range(1, paths.size()):
				if fork.children.size() <= 2 and _branch_count(map) <= 1:
					break
				var path: Dictionary = paths[index]
				var chain: Array = path["chain"]
				var join := map.get_node(path["join"])
				fork.children.erase(chain.front())
				join.parents.erase(chain.back())
				for id: StringName in chain:
					map.nodes.erase(id)
					removed += 1
	map.pruned_nodes += removed
	return removed


static func _branch_count(map: ActMap) -> int:
	var count := 0
	for node: RunMapNode in map.nodes.values():
		if node.children.size() > 1:
			count += 1
	return count


static func _count_types(map: ActMap) -> void:
	map.actual_counts.clear()
	map.fixed_counts.clear()
	for node: RunMapNode in map.nodes.values():
		var counts: Dictionary = map.fixed_counts if node.is_fixed else map.actual_counts
		counts[node.map_type] = int(counts.get(node.map_type, 0)) + 1


static func _count_monster_siblings(map: ActMap) -> int:
	var pairs: Dictionary = {}
	for parent: RunMapNode in map.nodes.values():
		for index in range(parent.children.size()):
			var first := map.get_node(parent.children[index])
			if first.is_fixed or first.map_type != &"monster":
				continue
			for other_index in range(index + 1, parent.children.size()):
				var second := map.get_node(parent.children[other_index])
				if not second.is_fixed and second.map_type == &"monster":
					pairs["%s/%s" % [first.id, second.id]] = true
	return pairs.size()


static func validate_map(act: ActDefinition, map: ActMap) -> Array[String]:
	var errors: Array[String] = []
	if not map.nodes.has(map.entry_id) or not map.nodes.has(map.boss_id):
		return ["地图缺少章首或首领。"]
	if map.get_node(map.entry_id).row != 0 or not map.get_node(map.entry_id).parents.is_empty():
		errors.append("章首必须位于第 0 层且没有父节点。")
	if map.get_node(map.boss_id).row != act.rows + 1 or not map.get_node(map.boss_id).children.is_empty():
		errors.append("首领必须位于末层之后且没有后继。")
	if _branch_count(map) == 0:
		errors.append("地图没有保留有效分叉。")
	var reached: Dictionary = {map.entry_id: true}
	var reaches_boss: Dictionary = {map.boss_id: true}
	var ordered := sorted_nodes(map)
	for node in ordered:
		if not reached.has(node.id):
			errors.append("节点 %s 无法从章首到达。" % node.id)
		if node.row < 0 or node.row > act.rows + 1 or node.column < 0 or node.column >= act.columns:
			errors.append("节点 %s 坐标越界。" % node.id)
		if node.id != map.boss_id and node.children.is_empty():
			errors.append("节点 %s 是死路。" % node.id)
		for child_id in node.children:
			var child := map.get_node(child_id)
			if child == null:
				errors.append("节点 %s 引用不存在的后继。" % node.id)
				continue
			reached[child_id] = true
			if node.id not in child.parents or child.row != node.row + 1:
				errors.append("节点 %s 的连接不对称或跨层。" % node.id)
			if node.id != map.entry_id and child.id != map.boss_id and absi(child.column - node.column) > 1:
				errors.append("节点 %s 的连线跨越多列。" % node.id)
			if node.id != map.entry_id and child.id != map.boss_id and _would_cross(map, node.row, node.column, child.column):
				errors.append("节点 %s 存在非法交叉。" % node.id)
		for parent_id in node.parents:
			var parent := map.get_node(parent_id)
			if parent == null or node.id not in parent.children:
				errors.append("节点 %s 的父连接不对称。" % node.id)
		var expected: StringName = &""
		if node.id == map.entry_id:
			expected = &"ancient"
		elif node.id == map.boss_id:
			expected = &"boss"
		elif node.row == 1 or node.opening_gold > 0:
			expected = &"monster"
		elif node.row == act.treasure_row:
			expected = &"treasure"
		elif node.row == act.rows:
			expected = &"rest_site" if act.rest_enabled else &"monster"
		if expected != &"" and (not node.is_fixed or node.map_type != expected):
			errors.append("节点 %s 固定类型错误。" % node.id)
		if expected == &"" and node.is_fixed:
			errors.append("节点 %s 不应标记为固定节点。" % node.id)
		if node.map_type not in [&"ancient", &"monster", &"elite", &"unknown", &"shop", &"treasure", &"rest_site", &"boss"]:
			errors.append("节点 %s 包含未发布类型。" % node.id)
		if not node.is_fixed and node.map_type in SPECIAL_TYPES:
			var legal := _can_assign(act, map, node, node.map_type)
			if not legal:
				errors.append("节点 %s 的随机类型位置、邻接或兄弟约束非法。" % node.id)
		if node.map_type in COMBAT_TYPES:
			if node.encounter == null:
				errors.append("节点 %s 未绑定敌阵。" % node.id)
			else:
				errors.append_array(node.encounter.validation_errors(act.allowed_enemy_slots))
				for parent_id in node.parents:
					var parent := map.get_node(parent_id)
					if parent != null and parent.map_type == node.map_type and parent.encounter != null and parent.encounter.id == node.encounter.id:
						errors.append("节点 %s 与同类直接父节点敌阵重复。" % node.id)
	ordered.reverse()
	for node in ordered:
		for child_id in node.children:
			if reaches_boss.has(child_id):
				reaches_boss[node.id] = true
		if not reaches_boss.has(node.id):
			errors.append("节点 %s 无法到达首领。" % node.id)
	return errors
