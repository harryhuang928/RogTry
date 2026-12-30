extends "res://tests/four_replay.gd"
## Export one side in isolation. No combat RNG, opponent, actions or results.
## The inherited fields describe RunUnit. entry_* adds only deterministic
## hero HP and personal passives. Relics, encounter triggers and hostile
## effects are left to the caller, so they cannot be counted twice.

const PROFILE_DIR := "res://.godot/independent/"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].is_valid_int() or int(args[0]) < 0:
		quit(1)
		return
	var source := FileAccess.open(PROFILE_DIR + "profiles" + args[0] + ".jsonl", FileAccess.READ)
	if source == null:
		quit(2)
		return
	var output := FileAccess.open(PROFILE_DIR + "stats" + args[0] + ".jsonl", FileAccess.WRITE)
	if output == null:
		quit(2)
		return
	var line_number := 0
	while not source.eof_reached():
		var line := source.get_line()
		line_number += 1
		if line.strip_edges().is_empty(): continue
		var row: Variant = JSON.parse_string(line)
		var units := _extract(row) if row is Dictionary else {}
		if failed or units.is_empty():
			push_error("Cannot reconstruct profiles%s.jsonl line %d" % [args[0], line_number])
			quit(3)
			return
		output.store_line(JSON.stringify({"key":row.key, "units":units}))
		if output.get_error() != OK:
			quit(4)
			return
	output.close()
	quit(0)

func _extract(row: Dictionary) -> Dictionary:
	if not row.get("key") is String or row.has("p") == row.has("e"): return {}
	var player := row.has("p")
	var spec: Dictionary = row.p if player else row.e
	var chapter := int(spec.get("act", 1))
	if chapter < 1 or chapter > acts.size(): return {}
	var act := acts[chapter - 1]
	var team: Dictionary
	if player:
		var built := _player(spec)
		if failed or built.is_empty(): return {}
		team = built.party
	else:
		team = _enemies(spec, act)
	if team.is_empty(): return {}
	var side := BattleSimulation.ALLY if player else BattleSimulation.ENEMY
	var slots := team.keys()
	slots.sort()
	var fighters: Array[BattleUnit] = []
	for slot: int in slots:
		var fighter := BattleUnit.create_from_run(team[slot], StringName("%s:%d" % [side, slot]),
			side, StringName(str(slot)), -1, act.battle_rules.initial_morale)
		if fighter == null: return {}
		if fighter.ultimate_threshold != BattleSimulation.PATTERNS.CHARGED_ULTIMATE:
			fighter.ultimate_threshold = act.battle_rules.ultimate_threshold
			fighter.ultimate_cost = act.battle_rules.ultimate_cost
		fighters.append(fighter)
	if not BattleEntrySetup.apply(fighters): return {}
	var units := _profile(team)
	for i in slots.size():
		var slot: int = slots[i]
		_enrich(units[slot], team[slot], fighters[i])
	return units

func _enrich(data: Dictionary, unit: RunUnit, fighter: BattleUnit) -> void:
	var stats := unit.get_stats()
	var entry := fighter.get_stats()
	data.definition_id = unit.definition_id
	data.profession = unit.profession
	data.physical_attack = stats.physical_attack
	data.magic_attack = stats.magic_attack
	for field: StringName in UnitStats.RATE_FIELDS:
		data[field] = stats.get(field)
	data.entry_hp = entry.max_hp
	data.entry_physical_attack = entry.physical_attack
	data.entry_magic_attack = entry.magic_attack
	var hero := unit.get_hero_skill()
	data.hero_hp = hero.amount if hero != null else 0.0
	data.passives = []
	for passive in unit.get_entry_passives():
		data.passives.append({"id":passive.effect_id, "kind":passive.kind, "amount":passive.amount})
	data.initial_morale = fighter.current_morale
	data.morale_capacity = fighter.morale_capacity
	data.ultimate_threshold = fighter.ultimate_threshold
	data.ultimate_cost = fighter.ultimate_cost
	data.spirit_threshold = unit.spirit_threshold if unit.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM else 0
	data.soul_mode = unit.get_soul_mode() if data.spirit_threshold > 0 else &""
	data.first_death_souls = unit.get_first_death_souls() if data.spirit_threshold > 0 else 0
	data.soul_chain_cap = unit.get_soul_chain_cap() if data.spirit_threshold > 0 else 0
	data.basic = _skill_data(unit.get_basic_skill(), entry)
	data.ultimate = _skill_data(unit.get_ultimate_skill(), entry)
	data.spirit_basic = _skill_data(unit.get_spirit_basic_skill(), entry)
	data.spirit_ultimate = _skill_data(unit.get_spirit_ultimate_skill(), entry)
	data.bindings = []
	for link in unit.get_bindings():
		# Reconstructed equipment instance IDs depend on input iteration order.
		# Its catalog ID is stable and preserves duplicate equipped effects.
		var params := link.effect.parameters
		var binding := {"id":params.get("gear_id", link.binding_id), "kind":link.effect.kind,
			"trigger":link.trigger, "skill":link.skill_filter, "form":link.form_filter,
			"parameters":params, "condition":link.condition, "limit":link.limit, "group":link.group}
		_add_target(binding, link.target)
		data.bindings.append(binding)

func _skill_data(skill: AttackSkillDefinition, stats: UnitStats) -> Dictionary:
	if skill == null: return {}
	var attack := skill.prepare(stats)
	if attack == null:
		failed = true
		return {}
	var data := {"id":attack.skill_id, "damage":attack.deals_damage,
		"magic":int(attack.damage_type == AttackPayload.DamageType.MAGIC),
		"multiplier":attack.multiplier, "secondary":attack.secondary_multiplier,
		"scaling":attack.scaling_stat, "power":attack.base_power, "extra":attack.extra_action_target}
	_add_target(data, attack.target_keyword)
	return data

func _add_target(data: Dictionary, target: TargetKeyword) -> void:
	data.target = target.mode
	data.count = target.count
	data.exclude_self = target.exclude_self
	data.include_dead = target.include_dead
	data.uncontrolled_first = target.uncontrolled_first
	data.fallback_default = target.fallback_default
