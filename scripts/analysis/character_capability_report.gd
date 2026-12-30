extends RefCounted
## Read-only C1 audit. All instances are private; no catalog or balance writes.
const ROSTER = preload("res://data/characters/starter_roster.tres")
const FORMATION = preload("res://data/battle/block_formation.tres")
const RULES = preload("res://data/battle/prototype_battle_rules.tres")
const RUN = preload("res://scripts/units/run_unit.gd")
const SIM = preload("res://scripts/battle/battle_simulation.gd")
const CATALOG = preload("res://scripts/battle/enemy_skill_catalog.gd")
const STAT_KEYS = ["max_hp", "physical_attack", "magic_attack", "physical_defense", "magic_defense", "speed", "hit_rate", "critical_rate", "break_rate", "evasion_rate", "anti_critical_rate", "block_rate"]
const OUTPUT := "res://.godot/milestone-20261201/character/"

static func stats_of(stats: UnitStats) -> Dictionary:
	var result := {}
	for key: String in STAT_KEYS: result[key] = stats.get(key)
	return result

static func target_of(target: TargetKeyword) -> Dictionary:
	return {"mode": target.mode, "count": target.count, "exclude_self": target.exclude_self,
		"uncontrolled_first": target.uncontrolled_first, "fallback_default": target.fallback_default,
		"include_dead": target.include_dead, "label": target.label()}

static func skill_of(skill: AttackSkillDefinition) -> Dictionary:
	if skill == null: return {}
	return {"id": skill.skill_id, "summary": skill.summary(), "multiplier": skill.multiplier,
		"secondary_multiplier": skill.secondary_multiplier, "scaling": skill.scaling,
		"deals_damage": skill.deals_damage, "extra_action_target": skill.extra_action_target,
		"target": target_of(skill.target_keyword), "validation_errors": skill.validation_errors()}

static func recruit(index: int, route: StringName = &"", grade: int = 0) -> RunUnit:
	return RecruitmentShop.make_recruit(ROSTER.characters[index],
		{"route": route, "tier": mini(grade, 2), "grade": grade}, StringName("audit_%d" % index))

static func snapshot(index: int, route: StringName, grade: int) -> Dictionary:
	var unit := recruit(index, route, grade)
	if unit == null: return {"error": "Invalid promotion", "index": index, "route": route, "grade": grade}
	var bindings: Array = []
	for binding: SkillBinding in unit.get_bindings():
		bindings.append({"id": binding.binding_id, "trigger": binding.trigger, "skill": binding.skill_filter,
			"form": binding.form_filter, "target": target_of(binding.target), "effect": binding.effect.parameters.duplicate(true),
			"condition": binding.condition.duplicate(true), "limit": binding.limit.duplicate(true),
			"group": binding.group, "description": binding.describe(), "validation_errors": binding.validation_errors()})
	var forms := {"normal": {"basic": skill_of(unit.get_basic_skill()), "ultimate": skill_of(unit.get_ultimate_skill())}}
	if unit.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM:
		forms.spirit = {"basic": skill_of(unit.get_spirit_basic_skill()), "ultimate": skill_of(unit.get_spirit_ultimate_skill())}
	return {"index": index, "id": unit.definition_id, "name": unit.display_name, "base_name": ROSTER.characters[index].display_name,
		"route": route, "tier": unit.promotion_tier, "grade": RecruitmentShop.GRADES[grade], "stats": stats_of(unit.get_stats()),
		"forms": forms, "bindings": bindings, "description": unit.describe_build(),
		"hero_hp": unit.get_hero_skill().amount if unit.get_hero_skill() != null else 0,
		"soul": {"mode": unit.get_soul_mode(), "threshold": unit.spirit_threshold,
			"first_death": unit.get_first_death_souls(), "chain_cap": unit.get_soul_chain_cap(),
			"description": unit.describe_souls() if forms.has("spirit") else ""}}

static func collect_sources(path: String, result: Dictionary) -> void:
	for file: String in DirAccess.get_files_at(path):
		if file.get_extension() in ["tres", "json", "gd"]:
			result[path + "/" + file] = FileAccess.get_sha256(path + "/" + file)
	for folder: String in DirAccess.get_directories_at(path): collect_sources(path + "/" + folder, result)

static func generate() -> Dictionary:
	var variants: Array = []
	var sources := {}
	for path: String in ["res://data/characters", "res://data/builds", "res://data/skills", "res://data/battle", "res://scripts/units", "res://scripts/skills"]:
		collect_sources(path, sources)
	for path: String in ["res://data/enemies/validation_skills.json", "res://scripts/battle/battle_simulation.gd", "res://scripts/battle/keyword_runtime.gd", "res://scripts/battle/battle_rules.gd", "res://scripts/battle/damage_resolver.gd", "res://scripts/run/recruitment_shop.gd", "res://data/run/recruitment_rules.json", "res://scripts/analysis/character_capability_report.gd"]:
		sources[path] = FileAccess.get_sha256(path)
	for index in range(ROSTER.characters.size()):
		variants.append(snapshot(index, &"", 0))
		if ROSTER.characters[index].build_path.is_empty(): continue
		for route: StringName in [&"A", &"B"]:
			for grade in [1, 2, 3]: variants.append(snapshot(index, route, grade))
	return {"schema": "character-capabilities-v2", "date": "2026-12-30",
		"config_version": JSON.stringify(sources, "", true).sha256_text(), "source_sha256": sources,
		"scope": "C/B/A/S panels exclude equipment and entry effects. A and S share tier 2. Probes use fixed lab fixtures.",
		"rules": {"initial_morale": RULES.initial_morale, "ultimate_threshold": RULES.ultimate_threshold,
			"ultimate_cost": RULES.ultimate_cost, "basic_morale": RULES.basic_attack_morale,
			"received_morale": RULES.hit_received_morale, "shared_ward_scope": RULES.shared_ward_scope},
		"variants": variants}

static func startup_probes() -> Array:
	# Four legal archetypes, equal grade and no equipment. Fixed slots are explicit.
	# No purchase, candidate placement, rewards, or chapter multipliers are simulated.
	var teams := {"combo": [0, 7, 5, 6, 1], "area": [0, 8, 2, 11, 12],
		"control": [0, 9, 12, 13, 2], "immunity": [0, 10, 14, 13, 1]}
	var catalog := CATALOG.new()
	var results: Array = []
	for strategy: String in teams:
		for grade in range(4):
			for threat: String in ["damage_1", "heal_1", "ward_1"]:
				var party := {}
				var enemy := {}
				var roster_snapshot: Array = []
				for i in range(5):
					var slot: int = [2, 4, 5, 6, 8][i]
					var index: int = teams[strategy][i]
					var route: StringName = &"B" if strategy == "control" else &"A"
					party[slot] = recruit(index, route if grade > 0 else &"", grade)
					roster_snapshot.append({"slot": slot, "id": party[slot].definition_id, "tier": party[slot].promotion_tier,
						"grade": RecruitmentShop.GRADES[grade],
						"route": party[slot].promotion_route, "equipment": [], "stats": stats_of(party[slot].get_stats())})
					var enemy_id: String = ["neutral_guard", "neutral_archer", threat, "neutral_archer", "neutral_guard"][i]
					enemy[slot] = RUN.create(catalog.character(enemy_id), StringName("lab_%d" % slot))
				var sim := SIM.new()
				sim.rules = RULES.duplicate(true)
				sim.formation = FORMATION.duplicate(true)
				var seed_value := 20261201
				if not sim.start(party, enemy, seed_value):
					results.append({"error": sim.last_error}); continue
				var steps := 0
				while sim.phase == &"running" and steps < 1000:
					sim.step()
					steps += 1
				var combatants: Array = []
				for fighter: BattleUnit in sim.units:
					var actions := sim.events.filter(func(e): return e.get("actor") == fighter.entity_id and e.type in [&"attack", &"skill"])
					var ultimates := actions.filter(func(e): return e.ultimate)
					var spirits := sim.events.filter(func(e): return e.type == &"spirit_transformed" and e.get("entity") == fighter.entity_id)
					var resets := sim.events.filter(func(e): return e.type == &"spirit_state_reset" and e.get("entity") == fighter.entity_id)
					combatants.append({"entity": fighter.entity_id, "id": fighter.definition_id, "team": fighter.team_id,
						"actions": actions.size(), "ultimates": ultimates.size(), "spirit_count": spirits.size(),
						"souls_before_reset": resets[0].souls_before if not resets.is_empty() else fighter.spirit_souls, "alive_end": fighter.is_alive(),
						"first_ultimate": ultimates[0] if not ultimates.is_empty() else null,
						"first_spirit": spirits[0] if not spirits.is_empty() else null})
				results.append({"seed": seed_value, "strategy": strategy, "tier": mini(grade, 2),
					"grade": RecruitmentShop.GRADES[grade], "node": "isolated_lab_" + threat,
					"roster": roster_snapshot, "gold": null, "spending": null, "availability": "not measured; hand-authored fixture",
					"result": sim.result, "phase": sim.phase, "rounds": sim.round_number, "steps": steps,
					"actual_actions": sim.action_number, "native_seconds": null, "combatants": combatants, "events": sim.events.duplicate(true)})
	return results

static func save_report(report: Dictionary, filename: String = "capabilities.json") -> Error:
	var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	if error != OK: return error
	var file := FileAccess.open(OUTPUT + filename, FileAccess.WRITE)
	if file == null: return FileAccess.get_open_error()
	file.store_string(JSON.stringify(report, "\t", true))
	return OK
