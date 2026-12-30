extends RefCounted
## Battle-local challenge state. No node, adventurer, or global resource
## remembers whether a one-shot effect has already been spent on this attempt.
var _battle: WeakRef
var battle: BattleSimulation:
	get: return _battle.get_ref()
var level := 0
var chapter := 0
var boss_slot := 0
var rebirth_slot := 0
var after_cache := false
var _last_reinforcement := 0
var _rng := RandomNumberGenerator.new()


func setup(sim: BattleSimulation, data: Dictionary) -> void:
	_battle = weakref(sim)
	level = int(data.get("level", 0))
	chapter = int(data.get("chapter", 0))
	boss_slot = int(data.get("boss", 0))
	rebirth_slot = int(data.get("rebirth", 0))
	after_cache = data.get("after_cache", false)
	if level >= 80 and boss_slot > 0:
		_rng.seed = RunRandom.derive_seed(str(sim.battle_seed), &"battle", &"boss_reinforcement")


func enter() -> void:
	if level < 60 or chapter < 2 or boss_slot == 0: return
	var slot := EncounterDefinition.guard_slot_for(battle.units, int(battle.field_order.order.get("slot", 0)))
	if slot == 0:
		_note(60, null, "首领护卫 · 没有存活的非将领")
		return
	var escort := battle.get_unit(&"enemy", slot)
	var state := battle.effects.state(escort)
	if not state.has("ward"): state.ward = []
	# The normal charge helper refreshes an existing charge at capacity.
	# A full pool should never have its duration shortened to the first round.
	if state.ward.size() >= 2:
		_note(60, escort, "首领护卫 · %s的攻击免疫已满" % _label(escort))
		return
	battle.effects.add_charges(state.ward, 1, 2, escort, 1)
	_note(60, escort, "首领护卫 · %s获得 1 层攻击免疫，仅第 1 回合有效" % _label(escort), 1)


func begin_round() -> void:
	if level < 10 or not after_cache or battle.round_number != 2: return
	after_cache = false
	var leader: BattleUnit = battle.field_order.leader
	if leader == null:
		_note(10, null, "开箱后首战 · 无将领，未获得气势")
	elif not battle.field_order.active():
		var reason := "号令已解除" if leader.death_count > 0 else "号令被压制"
		_note(10, leader, "开箱后首战 · %s%s，未获得气势" % [_label(leader), reason])
	else:
		var actual := leader.gain_morale(25)
		var suffix := "（达到上限）" if actual < 25 else ""
		_note(10, leader, "开箱后首战 · %s气势 +%d%s" % [_label(leader), actual, suffix], actual)


func after_deaths(fallen: Array[BattleUnit]) -> void:
	if level < 70 or chapter < 2 or rebirth_slot == 0: return
	# The team-wide encounter buff resolves first. A successful revival skips this
	# charge on the same death, so the marked enemy can revive a second time.
	for unit in fallen:
		if unit.team_id != &"enemy" or int(String(unit.slot_id)) != rebirth_slot or unit.is_alive(): continue
		rebirth_slot = 0
		var restored := unit.revive(0.30)
		_note(70, unit, "随机复生 · %s复生，恢复 %d 生命" % [_label(unit), restored], restored)
		return


## Both normal cursors are exhausted and the remaining action queue is empty.
## Run the reinforcement before the round expires, with its own chain budget.
func grant_reinforcement() -> bool:
	if level < 80 or boss_slot == 0 or _last_reinforcement == battle.round_number: return false
	_last_reinforcement = battle.round_number
	var boss := battle.get_unit(&"enemy", boss_slot)
	if boss == null or not boss.is_alive():
		_note(80, boss, "首领增援 · 首领已阵亡，无法增援")
		return false
	var others: Array[BattleUnit] = []
	for unit in battle.units:
		if unit.team_id == &"enemy" and unit.is_alive() and unit != boss: others.append(unit)
	if others.is_empty():
		_note(80, boss, "首领增援 · %s没有存活的队友" % _label(boss))
		return false
	var receiver := others[_rng.randi_range(0, others.size() - 1)]
	battle.effects.begin_chain()
	battle._grant_extra(boss, receiver, &"boss_reinforcement", battle.action_number + 1, false, &"reinforcement")
	_note(80, receiver, "首领增援 · %s令%s额外出手 1 次" % [_label(boss), _label(receiver)], 1, boss)
	return true


func _label(unit: BattleUnit) -> String:
	return "敌%s %s" % [unit.slot_id, unit.display_name]


func _note(threshold: int, target: BattleUnit, message: String, amount := 0, source: BattleUnit = null) -> void:
	var event := {"type": &"difficulty_triggered", "level": threshold, "message": message,
		"amount": amount, "entity": target.entity_id if target != null else &""}
	if target != null:
		event["hp_after"] = target.current_hp
		event["morale_after"] = target.current_morale
	if source != null: event["source"] = source.entity_id
	battle._record(event)
