class_name RunFlowState
extends RefCounted
## Owns a single run. Inspecting nodes never consumes random numbers.

const INITIAL_PLAYER_LAYOUT := {2: 0, 4: 1, 5: 3, 6: 4, 8: 2}
const MAX_HEARTS := 3
const CHALLENGE := preload("res://scripts/run/challenge.gd")
const STARTER_ROSTER := preload("res://data/characters/starter_roster.tres")
const BASE_UNKNOWN_ODDS := {&"monster": 0.1, &"treasure": 0.02, &"shop": 0.03}
const COMBAT_TYPES: Array[StringName] = [&"monster", &"elite", &"boss"]
const RELICS := preload("res://scripts/relics/relic_catalog.gd")
const EVENT_CHOICES := preload("res://scripts/run/event_choice_runtime.gd")

var act: ActDefinition
var campaign_acts: Array[ActDefinition] = []
var act_index: int = 0
var cleared_act_ids: Array[StringName] = []
var map: ActMap
var root_seed: String = ""
var run_id: String = ""
var hearts: int = MAX_HEARTS
var battle_attempt: int = 1
var difficulty := 0
var first_after_cache := false
var phase: StringName = &"generating"
var current_node_id: StringName = &""
var visit_id: int = 0
var visit_history: Array[Dictionary] = []
var completed_nodes: Array[StringName] = []
var unknown_odds: Dictionary = BASE_UNKNOWN_ODDS.duplicate()
var last_completed_type: StringName = &""
var player_pattern := ""
var player_layout: Dictionary = INITIAL_PLAYER_LAYOUT.duplicate()
var formation_memory: Dictionary = {}
var _after_imprint: StringName = &""
var player_promotions: Dictionary = {}
var diagnostics: Array[String] = []
var last_error: String = ""
const EXPEDITION := preload("res://scripts/run/expedition_rewards.gd")
const FIELD_ORDERS := preload("res://scripts/run/field_order.gd")
var workshop: EXPEDITION
var shop: RecruitmentShop
var shop_reason: StringName = &""
var last_gold_reward: int = 0
var relic_ids: Array[StringName] = []
var opening_relic_choices: Array[StringName] = []
var last_relic_reward: StringName = &""
var event_result_text: String = ""
var _event_choices: RefCounted
var _after_shop_phase: StringName = &"choosing"

var _last_completed_node_id: StringName = &""
var _unknown_rng: RandomNumberGenerator
var _events_rng: RandomNumberGenerator
var _used_event_ids: Array[StringName] = []
var _last_event_id: StringName = &""
var _pending_result: RoomResult


func start_run(act_definition: ActDefinition, seed: String = "", opening_rewards := false, level := 0) -> bool:
	_reset()
	difficulty = clampi(level, 0, CHALLENGE.MAX_LEVEL)
	act = act_definition
	root_seed = seed if not seed.is_empty() else Crypto.new().generate_random_bytes(16).hex_encode()
	run_id = Crypto.new().generate_random_bytes(16).hex_encode()
	if act == null:
		return _fail("章节配置为空。")
	if root_seed.contains("\n") or root_seed.contains("\r"):
		return _fail("种子不能包含换行。")
	map = ActMapGenerator.generate(act, root_seed, opening_rewards, difficulty)
	if map == null:
		return _fail("地图生成器没有返回地图。")
	diagnostics.append_array(map.diagnostics)
	if not map.errors.is_empty():
		return _fail("\n".join(map.errors))
	_unknown_rng = RunRandom.create_rng(root_seed, act.id, &"unknown")
	_events_rng = RunRandom.create_rng(root_seed, act.id, &"events")
	var entry: RunMapNode = map.get_node(map.entry_id)
	if entry == null:
		return _fail("地图缺少章首节点。")
	shop = RecruitmentShop.new()
	shop.initialize(STARTER_ROSTER, RunRandom.create_rng(root_seed, act.id, &"recruitment"), RunRandom.create_rng(root_seed, act.id, &"equipment"), act.recruitment_max_grade)
	return _open_node(entry)


func restart_run(seed: String = "") -> bool:
	if not campaign_acts.is_empty():
		var acts: Array[ActDefinition] = campaign_acts.duplicate()
		return start_campaign(acts, seed, difficulty)
	return start_run(act, seed, false, difficulty)


func start_campaign(acts: Array[ActDefinition], seed: String = "", level := 0) -> bool:
	var definitions: Array[ActDefinition] = acts.duplicate()
	var ids: Array[StringName] = []
	if definitions.is_empty():
		_reset()
		return _fail("冒险缺少章节。")
	for definition in definitions:
		if definition == null or definition.id in ids:
			_reset()
			return _fail("冒险章节为空或标识重复。")
		ids.append(definition.id)
	if not start_run(definitions[0], seed, definitions[0].recruitment_act, level): return false
	campaign_acts = definitions
	if act.recruitment_act:
		workshop = EXPEDITION.new()
		workshop.enter_act()
		shop.use_workshop()
		_prepare_challenge()
	return true

func _pause_for_imprint() -> void:
	if workshop == null or workshop.pending_mark.is_empty(): return
	_after_imprint = phase
	phase = &"imprinting"


func _prepare_challenge() -> void:
	first_after_cache = false
	shop.refresh_surcharge = 1 if difficulty >= 20 and act_index > 0 else 0
	if difficulty >= 30:
		for node: RunMapNode in map.nodes.values():
			if node.map_type == &"elite" and (act_index > 0 or node.row > act.treasure_row):
				CHALLENGE.add_elite_buff(node.encounter, root_seed, node.id)
	FIELD_ORDERS.prepare_map(map, act)


func treasure_gold() -> int:
	var base := 25 if difficulty >= 50 and act_index > 0 else act.treasure_gold
	return base + (9 if &"cache_map" in relic_ids else 0)


func has_next_act() -> bool:
	return act_index + 1 < campaign_acts.size()


func advance_act(source_run_id: String, source_act_id: StringName) -> bool:
	if phase != &"between_acts" or source_run_id != run_id or act == null or source_act_id != act.id or not has_next_act(): return false
	var next_act := campaign_acts[act_index + 1]
	var next_map := ActMapGenerator.generate(next_act, root_seed, false, difficulty, map.reserved_groups)
	if not next_map.is_valid(): return _fail("下一幕地图生成失败：\n" + "\n".join(next_map.errors))
	act_index += 1
	if workshop != null: workshop.enter_act()
	act = next_act
	shop.unlock_offer_grade(act.recruitment_max_grade)
	map = next_map
	if workshop != null: _prepare_challenge()
	diagnostics.append_array(map.diagnostics)
	completed_nodes.clear()
	unknown_odds = BASE_UNKNOWN_ODDS.duplicate()
	last_completed_type = &""
	_last_completed_node_id = &""
	_used_event_ids.clear()
	_last_event_id = &""
	_pending_result = null
	_unknown_rng = RunRandom.create_rng(root_seed, act.id, &"unknown")
	_events_rng = RunRandom.create_rng(root_seed, act.id, &"events")
	# Ownership, finite stock, locks, RNG streams and equipment progress belong to the run.
	return _open_node(map.get_node(map.entry_id))


func inspect_node(node_id: StringName) -> RunMapNode:
	return map.get_node(node_id) if map != null else null


func get_available_nodes() -> Array[StringName]:
	var available: Array[StringName] = []
	if phase != &"choosing" or map == null:
		return available
	var node: RunMapNode = map.get_node(_last_completed_node_id)
	if node != null:
		available.assign(node.children)
		available.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return available


func enter_node(node_id: StringName) -> bool:
	if phase != &"choosing" or node_id not in get_available_nodes():
		return false
	var node: RunMapNode = map.get_node(node_id)
	if node == null or node_id in completed_nodes:
		return false
	return _open_node(node)


func current_room_type() -> StringName:
	var node := inspect_node(current_node_id)
	return node.resolved_type if node != null else &""


func current_encounter() -> EncounterDefinition:
	var node := inspect_node(current_node_id)
	if node == null:
		return null
	return node.resolved_encounter if node.map_type == &"unknown" else node.encounter


func current_event() -> NeutralEventDefinition:
	var node := inspect_node(current_node_id)
	return node.resolved_event if node != null else null


func event_choices() -> Array[Dictionary]:
	if phase != &"in_room" or _event_choices == null or not event_result_text.is_empty(): return []
	return _event_choices.views(self)


func choose_event(option_id: StringName, source_run_id: String, source_visit_id: int) -> bool:
	if phase != &"in_room" or source_run_id != run_id or source_visit_id != visit_id \
		or _event_choices == null or not event_result_text.is_empty() or current_node_id in completed_nodes:
		return false
	var result: Dictionary = _event_choices.commit(option_id, self)
	if result.is_empty():
		last_error = _event_choices.last_error
		if last_error.is_empty(): last_error = "选项已失效，请重新查看当前事件。"
		return false
	last_error = ""
	event_result_text = String(result.text)
	if workshop != null and &"pilgrim" not in relic_ids: workshop.pilgrim_steps = 0
	last_gold_reward = int(result.gold_reward)
	visit_history[-1][&"event_choice"] = result.duplicate(true)
	visit_history[-1][&"gold_reward"] = last_gold_reward
	if bool(result.get("recruited", false)):
		player_promotions = shop.owned.duplicate(true)
		_fill_player_positions()
	_pause_for_imprint()
	return true


func battle_seed() -> int:
	if act == null or current_node_id == &"": return 0
	return RunRandom.create_rng(root_seed, act.id, &"battle", current_node_id).seed


## Only intrinsic and equipped bonuses belong in the out-of-battle sheet.
func preview_morale(_index: int, unit: RunUnit) -> int:
	const Patterns := preload("res://scripts/skills/workshop_patterns.gd")
	var base := act.battle_rules.initial_morale
	if &"war_banner" in relic_ids: base += RELICS.BANNER_MORALE
	return Patterns.initial_morale(unit,base)

func active_formation() -> FormationDefinition:
	if player_pattern.is_empty(): return act.formation
	return act.formation.with_pattern(player_pattern)


func begin_battle(pattern: String = "", layout: Dictionary = {}) -> bool:
	if phase != &"preparing_battle" or current_encounter() == null:
		return false
	if not pattern.is_empty():
		if not FormationDefinition.PATTERNS.has(pattern): return false
		if not is_player_layout_valid(layout, false, pattern): return false
		player_pattern = pattern
		player_layout = layout.duplicate()
		formation_memory[pattern] = player_layout.duplicate()
	elif shop != null and not is_player_layout_valid(player_layout, false): return false
	phase = &"battling"
	return true


func make_result(outcome: StringName, diagnostic: String = "") -> RoomResult:
	var result := RoomResult.new()
	result.run_id = run_id
	result.visit_id = visit_id
	result.node_id = current_node_id
	result.outcome = outcome
	result.diagnostic = diagnostic
	result.player_layout = player_layout.duplicate(true)
	result.player_promotions = player_promotions.duplicate(true)
	result.relic_ids = relic_ids.duplicate()
	if shop != null: result.available_roster.assign(shop.owned.keys())
	if shop != null: result.equipment_snapshot = shop.equipment.snapshot()
	return result


func await_result(result: RoomResult) -> bool:
	if phase != &"battling" or not _matches_active_visit(result):
		return false
	if result.relic_ids != relic_ids: return false
	if shop != null and result.available_roster != shop.owned.keys(): return false
	if not equipment_result_valid(result): return false
	if result.outcome not in [&"victory", &"defeat", &"draw", &"error"]:
		return false
	if not is_player_layout_valid(result.player_layout) or not promotions_valid(result.player_promotions):
		return false
	_pending_result = result.copy()
	phase = &"awaiting_result"
	return true


func get_pending_result() -> RoomResult:
	return _pending_result.copy() if _pending_result != null else null


func complete_room(result: RoomResult) -> bool:
	if not _matches_active_visit(result):
		return false
	if result.relic_ids != relic_ids: return false
	if shop != null and result.available_roster != shop.owned.keys(): return false
	if not equipment_result_valid(result): return false
	if not is_player_layout_valid(result.player_layout) or not promotions_valid(result.player_promotions):
		return false
	if phase == &"in_room":
		if current_event() != null and current_event().choice_kind != &"" and event_result_text.is_empty(): return false
		if not result.equipment_metrics.is_empty(): return false
		if result.outcome != &"completed":
			return false
	elif phase == &"awaiting_result":
		if _pending_result == null or not _pending_result.same_value(result):
			return false
	else:
		return false
	# Commit only value data; mutable battle entities never become run state.
	if not result.player_layout.is_empty():
		player_layout = result.player_layout.duplicate(true)
	player_promotions = result.player_promotions.duplicate(true)
	_pending_result = null
	visit_history[-1][&"outcome"] = result.outcome
	if result.outcome == &"error":
		_fail(result.diagnostic if not result.diagnostic.is_empty() else "战斗内部错误。")
		return true
	if result.costs_heart():
		var before := hearts
		hearts = result.hearts_after(before)
		visit_history[-1][&"hearts_spent"] = before - hearts
		visit_history[-1][&"hearts_left"] = hearts
	# A confirmed defeat spends a heart but clears the same stop as a victory.
	# Keep the actual outcome in history, including when the last heart is spent.
	completed_nodes.append(current_node_id)
	visit_history[-1][&"completed"] = true
	_last_completed_node_id = current_node_id
	last_completed_type = current_room_type()
	last_relic_reward = &""
	if workshop != null and last_completed_type == &"treasure" and inspect_node(current_node_id).row == act.treasure_row:
		first_after_cache = difficulty >= 10
		if act_index == 2: shop.unlock_offer_grade(3)
	if workshop == null and act.relics_enabled and (last_completed_type == &"elite" \
		or (result.outcome == &"completed" and last_completed_type == &"treasure" and inspect_node(current_node_id).row == act.treasure_row)):
		_grant_room_relic()
	if shop != null and result.outcome == &"completed":
		if (inspect_node(current_node_id).map_type == &"ancient" and act_index > 0) or (current_event() != null and current_event().choice_kind != &""):
			last_gold_reward = int(visit_history[-1].get(&"gold_reward", 0))
		else:
			last_gold_reward = room_gold_reward()
			shop.gold += last_gold_reward
		visit_history[-1][&"gold_reward"] = last_gold_reward
	if last_completed_type == &"boss":
		cleared_act_ids.append(act.id)
		phase = &"between_acts" if has_next_act() else &"won"
	else:
		phase = &"choosing"
	if hearts == 0: phase = &"lost"
	if shop != null and last_completed_type in COMBAT_TYPES:
		shop.equipment.commit_battle("%s:%d" % [run_id, visit_id], result.equipment_metrics, result.outcome == &"victory")
		var node := inspect_node(current_node_id)
		if workshop != null: workshop.victory(last_completed_type, node.row, self)
		last_gold_reward = battle_gold(node, last_completed_type)
		if workshop != null:
			last_gold_reward += workshop.settle_contracts(last_completed_type, result.outcome, visit_history[-1])
		shop.gold += last_gold_reward
		visit_history[-1][&"gold_reward"] = last_gold_reward
		# Terminal stops pay out, but cannot open a shop or start another chapter.
		if phase == &"lost" or (phase == &"won" and not campaign_acts.is_empty()): return true
		_after_shop_phase = phase
		shop_reason = &"battle"
		shop.open_shop(false, player_layout.values())
		phase = &"shopping"
		_pause_for_imprint()
	return true


func battle_gold(node: RunMapNode, kind: StringName) -> int:
	if not act.recruitment_act:
		return int(shop.rules.battle_gold_base) + int(shop.rules.battle_gold_per_row) * maxi(1, node.row)
	var reward := act.battle_gold_base + act.battle_gold_per_row * maxi(1, node.row)
	if node.opening_gold > 0: reward = node.opening_gold
	if &"road_pay" in relic_ids and kind == &"monster": reward += 3
	if &"old_purse" in relic_ids: reward += mini(4,floori(shop.gold / 25.0))
	if &"hunter_permit" in relic_ids and kind == &"elite": reward += 12
	if &"boss_voucher" in relic_ids and kind == &"boss": reward += 10
	if kind == &"elite": reward += act.elite_gold_bonus
	if kind == &"boss": reward += act.boss_gold_bonus
	return reward


func room_gold_reward() -> int:
	if act == null or not act.recruitment_act: return 0
	if current_room_type() == &"treasure": return treasure_gold()
	var event := current_event()
	return event.gold_reward if event != null and event.choice_kind == &"" else 0


func choose_opening_relic(id: StringName, source_run_id: String, source_visit_id: int = -1) -> bool:
	if phase != &"choosing_relic" or source_run_id != run_id or id not in opening_relic_choices:
		return false
	if source_visit_id >= 0 and source_visit_id != visit_id: return false
	if act_index > 0 and source_visit_id < 0: return false
	if act_index > 0 and difficulty < 80:
		for old_id in RELICS.opening_ids():
			if old_id in relic_ids and old_id != id: relic_ids.erase(old_id)
	if id not in relic_ids:
		relic_ids.append(id)
		last_relic_reward = id
	else:
		last_relic_reward = &""
	visit_history[-1][&"relic_reward"] = id
	opening_relic_choices.clear()
	phase = &"shopping"
	return true


func _grant_room_relic() -> void:
	var rng := RunRandom.create_rng(root_seed, act.id, &"relic_reward", current_node_id)
	last_relic_reward = RELICS.draw_reward(last_completed_type, act.recruitment_max_grade + 1, relic_ids, rng)
	if last_relic_reward == &"": return
	relic_ids.append(last_relic_reward)
	visit_history[-1][&"relic_reward"] = last_relic_reward


func summary_text() -> String:
	var battles := 0
	var elites := 0
	var earned := 0
	for visit: Dictionary in visit_history:
		if visit.get(&"outcome") == &"victory":
			battles += 1
			if visit.room_type == &"elite": elites += 1
		earned += int(visit.get(&"gold_reward", 0))
	var team := PackedStringArray()
	if shop != null:
		for index: int in shop.owned:
			var recruit := RecruitmentShop.make_recruit(STARTER_ROSTER.characters[index], shop.owned[index], &"summary")
			team.append("%s %s" % [RecruitmentShop.GRADES[int(shop.owned[index].grade)], recruit.display_name])
	var completed := 0
	for visit in visit_history:
		if visit.map_type != &"ancient" and bool(visit.get(&"completed", false)): completed += 1
	var total := act.rows + 1 if act != null else 0
	if not campaign_acts.is_empty():
		total = 0
		for definition in campaign_acts: total += definition.rows + 1
	var heading := "已完成章节 %d／%d\n" % [cleared_act_ids.size(), campaign_acts.size()] if not campaign_acts.is_empty() else ""
	if not campaign_acts.is_empty(): heading = "挑战难度  %s\n" % CHALLENGE.label(difficulty) + heading
	heading += "剩余爱心 %d／%d\n" % [hearts, MAX_HEARTS]
	return heading + "已过关卡 %d／%d\n战斗胜利 %d 场（含精英 %d 场）\n旅途获得 %d 金币 · 剩余 %d 金币\n\n队伍：%s\n\n本局遗物：\n%s\n\n种子：%s" % [completed, total, battles, elites, earned, shop.gold if shop != null else 0, "、".join(team), RELICS.describe(relic_ids), root_seed]


func promotions_valid(values: Dictionary) -> bool:
	# A battle may rearrange ownership snapshots, but cannot mint or promote units.
	if shop != null: return values == shop.owned
	for index in values:
		if not index is int or index < 0 or index >= STARTER_ROSTER.characters.size(): return false
		if not values[index] is Dictionary: return false
		var value: Dictionary = values[index]
		if value.get("route") not in ["A", "B"] or value.get("tier") not in [1, 2]: return false
		var recruit := RunUnit.create(STARTER_ROSTER.characters[index], &"validate_promotion")
		for tier in range(int(value.tier)):
			if not recruit.promote(StringName(value.route)): return false
	for index in player_promotions:
		if not values.has(index) or values[index].route != player_promotions[index].route or values[index].tier < player_promotions[index].tier: return false
	return true


func is_player_layout_valid(layout: Dictionary, allow_empty: bool = true, pattern: String = player_pattern) -> bool:
	if layout.is_empty():
		return allow_empty
	if act == null or layout.size() > 5:
		return false
	var legal_slots: Array[int] = act.allowed_enemy_slots.duplicate()
	if not pattern.is_empty():
		if not FormationDefinition.PATTERNS.has(pattern): return false
		legal_slots.assign(FormationDefinition.PATTERNS[pattern])
	elif act.formation != null:
		legal_slots.assign(act.formation.ordered_slots)
	var used_indices: Array[int] = []
	var spirit_media := 0
	for slot: Variant in layout:
		var index: Variant = layout[slot]
		if typeof(slot) != TYPE_INT or slot not in legal_slots or typeof(index) != TYPE_INT:
			return false
		if index < 0 or index >= STARTER_ROSTER.characters.size() or index in used_indices:
			return false
		if shop != null and not shop.owned.has(index): return false
		used_indices.append(index)
		if STARTER_ROSTER.characters[index].profession == CharacterDefinition.Profession.SPIRIT_MEDIUM:
			spirit_media += 1
			if spirit_media > 1:
				return false
	return true


static func unknown_type_for_roll(roll: float, odds: Dictionary, shop_allowed: bool = true) -> StringName:
	var ceiling: float = 0.0
	for kind: StringName in [&"monster", &"treasure", &"shop"]:
		if kind == &"shop" and not shop_allowed:
			continue
		ceiling += float(odds.get(kind, 0.0))
		if roll < ceiling:
			return kind
	return &"event"


static func updated_unknown_odds(previous: Dictionary, selected: StringName, shop_allowed: bool = true) -> Dictionary:
	var updated := previous.duplicate()
	for kind: StringName in [&"monster", &"treasure", &"shop"]:
		if kind == &"shop" and not shop_allowed:
			continue
		var baseline: float = BASE_UNKNOWN_ODDS[kind]
		updated[kind] = baseline if selected == kind else float(previous[kind]) + baseline
	return updated


func _record_visit(node: RunMapNode) -> void:
	visit_id += 1
	visit_history.append({
		&"act_id": act.id,
		&"visit_id": visit_id, &"node_id": node.id, &"map_type": node.map_type,
		&"room_type": node.resolved_type, &"completed": false,
		&"attempt": battle_attempt,
		&"encounter_id": node.resolved_encounter.id if node.resolved_encounter != null else &"",
		&"group_key": node.resolved_encounter.group_key() if node.resolved_encounter != null else "",
		&"wing": node.resolved_encounter.wing_name if node.resolved_encounter != null else "",
		&"battle_buffs": node.resolved_encounter.battle_buffs.duplicate() if node.resolved_encounter != null else [],
		&"event_id": node.resolved_event.id if node.resolved_event != null else &"",
	})


func _open_node(node: RunMapNode) -> bool:
	phase = &"resolving"
	var unknown_state: int = _unknown_rng.state
	var events_state: int = _events_rng.state
	var resolved := _resolve_room(node)
	if resolved.has(&"error"):
		_unknown_rng.state = unknown_state
		_events_rng.state = events_state
		return _fail(str(resolved[&"error"]))
	# Resolve first, then commit the complete visit in one operation.
	current_node_id = node.id
	last_relic_reward = &""
	event_result_text = ""
	_event_choices = null
	battle_attempt = 1
	node.resolved_type = resolved[&"type"]
	node.resolved_encounter = resolved.get(&"encounter")
	if node.map_type == &"unknown" and node.resolved_encounter != null:
		map.reserved_groups[node.resolved_encounter.group_key()] = node.resolved_encounter.skill_group_key()
	if node.resolved_encounter != null and first_after_cache:
		node.resolved_encounter.after_cache = true
		first_after_cache = false
	node.resolved_event = resolved.get(&"event")
	if resolved.has(&"odds"):
		unknown_odds = resolved[&"odds"]
	if node.map_type == &"unknown" and node.resolved_event != null:
		_used_event_ids.append(node.resolved_event.id)
		_last_event_id = node.resolved_event.id
	_record_visit(node)
	phase = &"preparing_battle" if node.resolved_type in COMBAT_TYPES else &"in_room"
	if node.resolved_event != null and node.resolved_event.choice_kind != &"":
		_event_choices = EVENT_CHOICES.new()
		_event_choices.prepare(node.resolved_event, self)
	if shop != null and (node.map_type == &"ancient" or node.resolved_type == &"shop"):
		shop_reason = &"entry" if node.map_type == &"ancient" else &"node"
		last_gold_reward = int(shop.rules.starting_gold) if shop_reason == &"entry" else 0
		if node.map_type == &"ancient" and act_index > 0:
			last_gold_reward = act.entry_gold
			shop.gold += last_gold_reward
			visit_history[-1][&"gold_reward"] = last_gold_reward
		shop.open_shop(shop_reason == &"entry" and act_index == 0)
		phase = &"shopping"
		if node.map_type == &"ancient" and act.relics_enabled:
			opening_relic_choices = RELICS.opening_ids()
			if difficulty >= 80 and act_index > 0:
				for held in relic_ids: opening_relic_choices.erase(held)
			phase = &"choosing_relic"
	return true


func can_reopen_shop() -> bool:
	if shop == null or shop.is_open: return false
	return phase in [&"choosing", &"preparing_battle"] or (phase == &"in_room" and _event_choices == null)


func reopen_shop(source_run_id: String, source_visit_id: int, pattern: String = "", layout: Dictionary = {}) -> bool:
	if run_id != source_run_id or visit_id != source_visit_id or not can_reopen_shop(): return false
	if phase == &"preparing_battle" and not pattern.is_empty():
		if not FormationDefinition.PATTERNS.has(pattern) or not is_player_layout_valid(layout, true, pattern): return false
	if not shop.resume_shop(): return false
	_after_shop_phase = phase
	shop_reason = &"preparation" if phase == &"preparing_battle" else &"map"
	if phase == &"preparing_battle" and not pattern.is_empty():
		player_pattern = pattern
		player_layout = layout.duplicate()
		formation_memory[pattern] = player_layout.duplicate()
	phase = &"shopping"
	return true


func buy_character(slot: int, expected_revision: int, source_run_id: String, route: StringName = &"") -> bool:
	if phase != &"shopping" or shop == null or source_run_id != run_id: return false
	var quote := shop.quote(slot)
	var index := int(quote.get("index", -1))
	var newly_owned := not shop.owned.has(index)
	if not shop.buy(slot, expected_revision, route): return false
	if &"promotion_pin" in relic_ids and quote.get("kind") == "晋升": shop.gold += 6
	player_promotions = shop.owned.duplicate(true)
	if shop_reason != &"preparation":
		_fill_player_positions()
	elif newly_owned:
		# Never put an intentionally benched ally back into the player's edited formation.
		_fill_player_positions(index)
	return true


func _fill_player_positions(only_index: int = -1) -> void:
	# New recruits fill legal vacant positions; surplus units remain on the bench.
	for index: int in shop.owned:
		if only_index >= 0 and index != only_index: continue
		if index in player_layout.values(): continue
		var slots: Array[int] = []
		slots.assign(active_formation().ordered_slots if act.formation != null else act.allowed_enemy_slots)
		for slot_id: int in slots:
			if player_layout.has(slot_id): continue
			var candidate := player_layout.duplicate()
			candidate[slot_id] = index
			if is_player_layout_valid(candidate, false):
				player_layout = candidate
				break

func sell_character(index: int, shop_version: int, bag_version: int, source_run: String, visit: int) -> bool:
	if phase != &"shopping" or shop == null or source_run != run_id or visit != visit_id: return false
	if not shop.sell(index, shop_version, bag_version): return false
	var position: Variant = player_layout.find_key(index)
	if position != null: player_layout.erase(position)
	for remembered: Dictionary in formation_memory.values():
		var old_slot: Variant = remembered.find_key(index)
		if old_slot != null: remembered.erase(old_slot)
	player_promotions = shop.owned.duplicate(true)
	if player_layout.is_empty(): _fill_player_positions()
	return true


func refresh_shop(expected_revision: int, source_run_id: String) -> bool:
	if phase != &"shopping" or shop == null or source_run_id != run_id or not shop.refresh(expected_revision): return false
	if &"owl_ticket" in relic_ids and shop.refresh_count == 3: shop.gold += 3
	return true


func workshop_action(action: String, params: Array, source_run: String, visit: int, shop_version: int, bag_version: int) -> bool:
	if workshop == null or shop == null: return false
	var can_prepare := phase == &"preparing_battle" and action in ["combine", "claim"]
	if action == "forge":
		if phase != &"imprinting" or _after_imprint not in [&"shopping", &"in_room"]: return false
	elif not can_prepare and (phase != &"shopping" or not shop.is_open): return false
	if source_run != run_id or visit != visit_id or shop.revision != shop_version or shop.equipment.revision != bag_version: return false
	const PATTERNS := preload("res://scripts/skills/workshop_patterns.gd")
	match action:
		"claim":
			if params.size() != 1 or params[0] not in PATTERNS.PARTS or workshop.supplies < 1: return false
			if shop.equipment.acquire(params[0]) < 0: return false
			workshop.supplies -= 1
		"combine":
			if params.size() != 2 or not params[0] is int or not params[1] is int: return false
			if shop.equipment.combine(params[0],params[1],bag_version) < 0: return false
		"forge":
			if params.size() != 3 or not params[0] is int or not params[1] is String or not shop.owned.has(params[0]): return false
			if params[2] != workshop.pending_mark or not workshop.accepts(params[0],params[1]): return false
			var record: Dictionary = shop.owned[params[0]]
			if not workshop.mark_error(shop.owned, params[0], params[1], params[2], workshop.replacing).is_empty(): return false
			if not record.has("imprints"): record.imprints = {}
			record.imprints[params[1]] = params[2]
			var target_name := STARTER_ROSTER.characters[params[0]].display_name
			var summary := "%s · %s已刻下【%s】" % [target_name,"普攻" if params[1]=="basic" else "大招",params[2]]
			visit_history[-1][&"imprint"] = params.duplicate()
			phase = _after_imprint
			_after_imprint = &""
			if phase == &"in_room": event_result_text = summary + "\n" + event_result_text
			else: workshop.receipt = (workshop.receipt + "   " + summary).strip_edges()
			workshop.pending_mark = ""
			workshop.pending_targets.clear()
			workshop.replacing = false
			player_promotions = shop.owned.duplicate(true)
		_: return false
	shop.transactions.append({"workshop":action,"selection":params.duplicate(),"visit":visit})
	shop.revision += 1
	return true


func buy_equipment(slot: int, expected_revision: int, source_run_id: String) -> bool:
	return workshop == null and phase == &"shopping" and shop != null and source_run_id == run_id and shop.buy_equipment(slot, expected_revision)


func lock_equipment_slot(slot: int, expected_revision: int, source_run_id: String) -> bool:
	return workshop == null and phase == &"shopping" and shop != null and source_run_id == run_id and shop.toggle_equipment_lock(slot, expected_revision)


func move_equipment(uid: int, owner: int, slot: int, expected_revision: int, source_run_id: String, target_uid := -1) -> bool:
	if phase not in [&"shopping", &"choosing", &"in_room", &"preparing_battle"] or shop == null or source_run_id != run_id: return false
	return shop.equipment.move(uid, owner, slot, shop.owned, expected_revision, workshop != null, target_uid)


func equipment_result_valid(value: RoomResult) -> bool:
	return shop == null or (value.equipment_snapshot == shop.equipment.snapshot() and shop.equipment.valid_metrics(value.equipment_metrics, value.player_layout))


func lock_shop_slot(slot: int, expected_revision: int, source_run_id: String) -> bool:
	return phase == &"shopping" and shop != null and source_run_id == run_id and shop.toggle_lock(slot, expected_revision)


func close_shop(expected_revision: int, source_run_id: String) -> bool:
	if phase != &"shopping" or shop == null or source_run_id != run_id or expected_revision != shop.revision: return false
	if shop.owned.is_empty():
		shop.last_error = "至少招募一名角色后再出发。"
		return false
	if shop_reason == &"battle" and _after_shop_phase in [&"won", &"between_acts"]:
		shop.close_shop()
	else:
		shop.suspend_shop()
	if shop_reason in [&"battle", &"map", &"preparation"]:
		phase = _after_shop_phase
		return true
	phase = &"in_room"
	return complete_room(make_result(&"completed"))


func _resolve_room(node: RunMapNode) -> Dictionary:
	var kind: StringName = node.map_type
	var resolved: Dictionary = {}
	if kind == &"unknown":
		var shop_allowed: bool = act.standalone_shops and last_completed_type != &"shop"
		kind = unknown_type_for_roll(_unknown_rng.randf(), unknown_odds, shop_allowed)
		resolved[&"odds"] = updated_unknown_odds(unknown_odds, kind, shop_allowed)
		if kind == &"monster":
			var pool: Array[EncounterDefinition] = act.encounter_pool(&"monster", node.row)
			var candidates: Array[EncounterDefinition] = []
			for encounter: EncounterDefinition in pool:
				if encounter == null or not encounter.validation_errors(act.allowed_enemy_slots).is_empty():
					return {&"error": "问号战斗遭遇配置非法：%s" % node.id}
				candidates.append(encounter)
			candidates.sort_custom(func(a: EncounterDefinition, b: EncounterDefinition) -> bool: return String(a.id) < String(b.id))
			if candidates.is_empty():
				return {&"error": "问号战斗缺少合法遭遇：%s" % node.id}
			var content_rng := RunRandom.create_rng(root_seed, act.id, &"unknown_content", node.id)
			var total_weight: float = 0.0
			for encounter: EncounterDefinition in candidates:
				total_weight += encounter.weight
			var weight_roll: float = content_rng.randf() * total_weight
			var chosen: EncounterDefinition = candidates[-1]
			for encounter: EncounterDefinition in candidates:
				weight_roll -= encounter.weight
				if weight_roll < 0.0:
					chosen = encounter
					break
			resolved[&"encounter"] = act.scaled_encounter(chosen, node.row, kind)
			act.configure_lineup(resolved[&"encounter"], node, difficulty, map.seed, kind)
			if ActMapGenerator._campaign_routes(act) and not preload("res://scripts/run/formation_deck.gd").assign(
					resolved[&"encounter"], act.id, node, map.seed, map.reserved_groups.duplicate()):
				return {&"error": "问号战斗缺少未出现的敌阵：%s" % node.id}
			if workshop != null:
				FIELD_ORDERS.assign(resolved[&"encounter"],map.seed,act.id,node)
		elif kind == &"event":
			var event := _choose_event(node.row)
			if event == null:
				return {&"error": "问号事件缺少合格内容：%s" % node.id}
			resolved[&"event"] = event.duplicate() if workshop != null else event
	elif kind in COMBAT_TYPES:
		if node.encounter == null:
			return {&"error": "战斗节点缺少遭遇：%s" % node.id}
		resolved[&"encounter"] = node.encounter
	elif kind == &"ancient":
		kind = &"event"
		var event := NeutralEventDefinition.new()
		event.id = &"chapter_entry"
		event.display_name = "章首"
		event.description = "流程占位：确认本章路线后继续，不授予效果。"
		resolved[&"event"] = event
	elif kind not in [&"shop", &"treasure", &"rest_site"]:
		return {&"error": "无法进入未知地图类型：%s" % node.map_type}
	# Fixed chests and newly revealed treasure use the same two trays.
	if kind == &"treasure" and workshop != null:
		resolved[&"event"] = workshop.cache_event(treasure_gold())
	resolved[&"type"] = kind
	return resolved


func _choose_event(row: int = 0) -> NeutralEventDefinition:
	var eligible: Array[NeutralEventDefinition] = []
	var unseen: Array[NeutralEventDefinition] = []
	var pool := act.event_pool() if workshop != null else act.events
	for event: NeutralEventDefinition in pool:
		if event != null and _is_event_eligible(event, row):
			eligible.append(event)
			if event.id not in _used_event_ids:
				unseen.append(event)
	var candidates: Array[NeutralEventDefinition] = unseen if not unseen.is_empty() else eligible
	if candidates.is_empty():
		return null
	if unseen.is_empty() and candidates.size() > 1:
		candidates = candidates.filter(func(event: NeutralEventDefinition) -> bool: return event.id != _last_event_id)
	candidates.sort_custom(func(a: NeutralEventDefinition, b: NeutralEventDefinition) -> bool: return String(a.id) < String(b.id))
	return candidates[_events_rng.randi_range(0, candidates.size() - 1)]


func _is_event_eligible(event: NeutralEventDefinition, row: int = 0) -> bool:
	if workshop != null:
		match event.choice_kind:
			&"journey": return act.id != &"first_act" or row > 3
			&"quartermaster_conversion", &"equipment_recovery": return not shop.equipment.loose_parts().is_empty()
			&"field_reforge", &"last_forge", &"relic_repurposing", &"breach_supply", &"frontline_loadout", &"final_logistics", &"merchant_cache": return true
	return EVENT_CHOICES.is_eligible(event, self, row) and event.is_eligible({
		&"act_id": act.id, &"root_seed": root_seed,
		&"completed_nodes": completed_nodes.duplicate(),
		&"visited_event_ids": _used_event_ids.duplicate(),
	})


func _matches_active_visit(result: RoomResult) -> bool:
	return result != null and result.run_id == run_id and result.visit_id == visit_id \
		and result.node_id == current_node_id and visit_id > 0 \
		and current_node_id not in completed_nodes


func _fail(message: String) -> bool:
	last_error = message
	diagnostics.append(message)
	phase = &"error"
	return false


func _reset() -> void:
	hearts = MAX_HEARTS
	difficulty = 0
	first_after_cache = false
	battle_attempt = 1
	workshop = null
	campaign_acts.clear()
	act_index = 0
	cleared_act_ids.clear()
	map = null
	phase = &"generating"
	root_seed = ""
	run_id = ""
	current_node_id = &""
	visit_id = 0
	visit_history.clear()
	completed_nodes.clear()
	unknown_odds = BASE_UNKNOWN_ODDS.duplicate()
	last_completed_type = &""
	player_pattern = ""
	player_layout = {}
	formation_memory = {}
	_after_imprint = &""
	player_promotions.clear()
	shop = null
	shop_reason = &""
	last_gold_reward = 0
	relic_ids.clear()
	opening_relic_choices.clear()
	last_relic_reward = &""
	event_result_text = ""
	_event_choices = null
	_after_shop_phase = &"choosing"
	diagnostics.clear()
	last_error = ""
	_last_completed_node_id = &""
	_unknown_rng = null
	_events_rng = null
	_used_event_ids.clear()
	_last_event_id = &""
	_pending_result = null
