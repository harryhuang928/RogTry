extends SceneTree
## Mechanism fixtures are deliberately isolated; comparison parties use authored recruits.
const ROSTER := preload("res://data/characters/starter_roster.tres")
const FORMATION := preload("res://data/battle/block_formation.tres")
const RULES := preload("res://data/battle/prototype_battle_rules.tres")
const SECOND := preload("res://scripts/run/second_act_content.gd")
const OUT := "res://.godot/build-relics-20261214/"
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(label)

func run() -> void:
	for test: String in ["test_damage_rewards", "test_block", "test_control", "test_extra", "test_ward", "test_reset"]:
		check(call(test) == true, test + " completed")
	var comparisons := compare_builds()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var file := FileAccess.open(OUT + "combat-results.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"checks": checks, "failures": failures, "scope": "Isolated mechanism fixtures and authored A-tier, unequipped parties; not naturally purchased assets, no balance acceptance", "comparisons": comparisons}, "\t"))
	print("BUILD_RELIC_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func fixture(id: StringName, options: Dictionary = {}) -> RunUnit:
	var d := ROSTER.characters[0].duplicate(true) as CharacterDefinition
	d.build_path = ""
	d.entry_passives = []
	d.passive_skills = []
	d.hero_skill = null
	d.base_stats.max_hp = 100000
	d.base_stats.physical_attack = 1000
	d.base_stats.magic_attack = 1000
	d.base_stats.physical_defense = 0
	d.base_stats.magic_defense = 0
	d.base_stats.speed = 1000 if String(id).begins_with("ally") else 100
	for field in UnitStats.RATE_FIELDS: d.base_stats.set(field, 1.0 if field == &"hit_rate" else 0.0)
	for field: String in options.get("stats", {}): d.base_stats.set(field, options.stats[field])
	for skill: AttackSkillDefinition in [d.basic_skill, d.ultimate_skill]:
		skill.bindings = []
		skill.multiplier = 1.0
		skill.deals_damage = true
		skill.extra_action_target = AttackPayload.ExtraActionTarget.NONE
		skill.target_keyword = TargetKeyword.from_data({"mode": "enemy", "count": options.get("targets", 1)})
		if options.get("control", false):
			skill.bindings.append(SkillBinding.from_data("fixture_stun", {"trigger": "hit", "target": {"mode": "recipient"}, "effect": {"kind": "stun", "amount": 1}}))
	return RunUnit.create(d, id)

func begin(ids: Array[StringName], ally_options: Dictionary = {}, enemy_options: Dictionary = {}, ally_count: int = 2, enemy_count: int = 2) -> BattleSimulation:
	var sim := BattleSimulation.new()
	sim.formation = FORMATION
	sim.rules = RULES.duplicate(true)
	var ally := {}
	var enemy := {}
	for index in range(ally_count): ally[FORMATION.ordered_slots[index]] = fixture(StringName("ally%d" % index), ally_options)
	for index in range(enemy_count): enemy[FORMATION.ordered_slots[index]] = fixture(StringName("enemy%d" % index), enemy_options)
	check(sim.start(ally, enemy, 1401, ids), "mechanism fixture starts")
	return sim

func events_for(sim: BattleSimulation, id: StringName) -> Array[Dictionary]:
	return sim.events.filter(func(e: Dictionary): return e.type == &"relic_triggered" and e.relic_id == id)

func step_until(sim: BattleSimulation, predicate: Callable, bound: int = 80) -> void:
	for index in range(bound):
		if predicate.call() or sim.phase != &"running": return
		sim.step()

func test_damage_rewards() -> bool:
	var sim := begin([&"crit_sigil", &"cleave_mark"], {"targets": 0, "stats": {"critical_rate": 1.0}})
	var attack := sim.step()
	check(attack.targets.size() == 2 and attack.targets.all(func(hit: Dictionary): return hit.resolution.outcome == &"CRITICAL"), "actual multi-target critical")
	check(events_for(sim, &"crit_sigil").size() == 1 and events_for(sim, &"crit_sigil")[0].amount == 5, "group critical rewards once")
	check(events_for(sim, &"cleave_mark").size() == 1 and events_for(sim, &"cleave_mark")[0].amount == 8, "two damaged enemies reward once")
	for index in range(30): sim.step()
	check(events_for(sim, &"crit_sigil").size() == 3 and events_for(sim, &"cleave_mark").size() == 2, "caps shared across two allied actors")
	var normal := begin([&"crit_sigil", &"cleave_mark"])
	normal.step()
	check(events_for(normal, &"crit_sigil").is_empty() and events_for(normal, &"cleave_mark").is_empty(), "ordinary single hit yields neither bonus")
	var missed := begin([&"crit_sigil", &"cleave_mark"], {"targets": 0, "stats": {"hit_rate": 0.0, "critical_rate": 1.0}})
	missed.step()
	check(events_for(missed, &"crit_sigil").is_empty() and events_for(missed, &"cleave_mark").is_empty(), "missed group attack yields no bonus")
	var warded := begin([&"crit_sigil", &"cleave_mark"], {"targets": 0, "stats": {"critical_rate": 1.0}})
	warded.effects.shared[&"enemy"] = [{"owner": warded.units[2].entity_id, "expires": 1}]
	warded.step()
	check(events_for(warded, &"crit_sigil").is_empty() and events_for(warded, &"cleave_mark").is_empty(), "fully immune group attack yields no bonus")
	var partial := begin([&"cleave_mark"], {"targets": 0})
	partial.effects.state(partial.units[2]).ward = [{"owner": partial.units[2].entity_id, "expires": 1}]
	partial.step()
	check(events_for(partial, &"cleave_mark").is_empty(), "one damaged plus one immune enemy is not group damage")
	var full := begin([&"crit_sigil"], {"stats": {"critical_rate": 1.0}})
	full.rules.basic_attack_morale = 10000
	full.step()
	check(events_for(full, &"crit_sigil").size() == 1 and events_for(full, &"crit_sigil")[0].amount == 0, "morale cap still spends critical charge")
	return true

func test_block() -> bool:
	var sim := begin([&"guard_clasp"], {"stats": {"block_rate": 1.0}}, {"targets": 0})
	for unit in sim.relic_runtime.allies(): unit.lose_hp_directly(20000)
	sim.step()
	var attack := sim.step()
	check(attack.targets.all(func(hit: Dictionary): return hit.resolution.outcome == &"BLOCK"), "actual group block")
	var triggered := events_for(sim, &"guard_clasp")
	check(triggered.size() == 2 and triggered[0].amount == 5000 and triggered[1].amount == 5000, "two allies share exactly two heals")
	for index in range(16): sim.step()
	check(events_for(sim, &"guard_clasp").size() == 2, "block healing ends at team cap")
	var blocked := begin([&"guard_clasp"], {"stats": {"block_rate": 1.0}})
	blocked.units[0].add_status(BattleUnit.StatusEffect.HEALING_BLOCKED, &"fixture")
	blocked.step()
	blocked.step()
	check(events_for(blocked, &"guard_clasp").size() == 1 and events_for(blocked, &"guard_clasp")[0].amount == 0, "healing block stops recovery and consumes charge")
	var lethal := begin([&"guard_clasp"], {"stats": {"block_rate": 1.0}})
	lethal.units[0].lose_hp_directly(99999)
	lethal.step()
	lethal.step()
	check(not lethal.units[0].is_alive() and events_for(lethal, &"guard_clasp").is_empty(), "lethal block cannot resurrect")
	var immune := begin([&"guard_clasp", &"counter_bastion"], {"stats": {"block_rate": 1.0}})
	immune.step()
	immune.step()
	check(events_for(immune, &"guard_clasp").is_empty(), "immunity is not block")
	return true

func test_control() -> bool:
	var sim := begin([&"binding_seal"], {"targets": 0, "control": true})
	sim.step()
	check(events_for(sim, &"binding_seal").size() == 1 and events_for(sim, &"binding_seal")[0].entity == sim.units[1].entity_id and events_for(sim, &"binding_seal")[0].amount == 8, "two actual controls support only one other ally")
	var prior := events_for(sim, &"binding_seal").size()
	sim.effects.stun(sim.units[0], sim.units[2], {}, {})
	check(events_for(sim, &"binding_seal").size() == prior, "repeated stun does not refresh relic reward")
	for index in range(40): sim.step()
	check(events_for(sim, &"binding_seal").size() == 2, "control cap spans actors and rounds")
	var protected := begin([&"binding_seal"], {"control": true})
	protected.effects.state(protected.units[2]).control_guard = [{"owner": protected.units[2].entity_id, "expires": 1}]
	protected.step()
	check(protected.events.any(func(e: Dictionary): return e.type == &"control_blocked") and events_for(protected, &"binding_seal").is_empty(), "blocked control earns no relic reward")
	var solo := begin([&"binding_seal"], {"control": true}, {}, 1)
	solo.step()
	check(events_for(solo, &"binding_seal").is_empty(), "control cannot support self")
	var sealed := begin([&"binding_seal"])
	var seal := preload("res://scripts/skills/statuses/ultimate_seal_definition.gd").new()
	sealed.effects.apply_control_status(sealed.units[0], sealed.units[2], seal, {}, {})
	check(events_for(sealed, &"binding_seal").size() == 1, "new seal grants support")
	sealed.action_number += 1
	sealed.effects.apply_control_status(sealed.units[0], sealed.units[2], seal, {}, {})
	check(events_for(sealed, &"binding_seal").size() == 1, "same-source seal duration refresh gives no reward")
	sealed.effects.apply_control_status(sealed.units[1], sealed.units[2], seal, {}, {})
	check(events_for(sealed, &"binding_seal").size() == 1, "other-source duplicate seal gives no reward")
	return true

func test_extra() -> bool:
	var sim := begin([&"followthrough_badge"])
	sim.step()
	check(events_for(sim, &"followthrough_badge").is_empty(), "normal action does not earn extra reward")
	sim.units[0].try_spend_morale(50)
	sim._grant_extra(sim.units[0], sim.units[0], &"fixture", 1)
	sim.step()
	check(events_for(sim, &"followthrough_badge").size() == 1 and events_for(sim, &"followthrough_badge")[0].amount == 15, "completed extra gains 15 morale")
	sim._grant_extra(sim.units[1], sim.units[1], &"fixture", 1)
	sim.step()
	check(events_for(sim, &"followthrough_badge").size() == 1 and sim._extra_actions.is_empty(), "whole-team once and reward never queues more actions")
	var skip := begin([&"followthrough_badge"])
	skip.units[0].add_status(BattleUnit.StatusEffect.CONTROL, &"fixture")
	skip._grant_extra(skip.units[0], skip.units[0], &"fixture", 1)
	skip.step()
	check(events_for(skip, &"followthrough_badge").is_empty() and skip.relic_runtime.build_uses.is_empty(), "controlled skip does not consume reward")
	var overtime := begin([&"followthrough_badge"])
	overtime.overtime_active = true
	overtime.units[0].lose_hp_directly(85000)
	overtime._grant_extra(overtime.units[0], overtime.units[0], &"fixture", 1)
	overtime.step()
	check(not overtime.units[0].is_alive() and events_for(overtime, &"followthrough_badge").is_empty(), "overtime death occurs before benefit")
	overtime._grant_extra(overtime.units[1], overtime.units[1], &"fixture", 1)
	overtime.step()
	check(events_for(overtime, &"followthrough_badge").is_empty(), "failed first extra cannot defer benefit to another actor")
	var full := begin([&"followthrough_badge"])
	full.rules.basic_attack_morale = 10000
	full._grant_extra(full.units[0], full.units[0], &"fixture", 1)
	full.step()
	check(events_for(full, &"followthrough_badge").size() == 1 and events_for(full, &"followthrough_badge")[0].amount == 0, "full morale consumes first extra benefit")
	return true

func test_ward() -> bool:
	var sim := begin([&"ward_pact"], {}, {"targets": 0}, 3)
	sim.effects.shared[&"ally"] = [{"owner": sim.units[0].entity_id, "expires": 1}]
	sim.units[2].lose_hp_directly(30000)
	sim.step()
	var attack := sim.step()
	check(attack.targets.size() == 3 and attack.targets.all(func(hit: Dictionary): return hit.resolution.outcome == &"IMMUNE"), "one shared ward prevents entire enemy group action")
	var rewards := events_for(sim, &"ward_pact")
	check(rewards.size() == 1 and rewards[0].entity == sim.units[2].entity_id and rewards[0].amount == 1, "shared immunity grants one ward to lowest-HP other ally")
	check(sim.effects.state(sim.units[2]).ward[0].expires == sim.round_number, "ward expires this round")
	# Another real group action consumes the granted ward, without replenishing it.
	step_until(sim, func(): return sim.events.filter(func(e: Dictionary): return e.type == &"attack" and e.team == &"enemy").size() >= 2)
	check(events_for(sim, &"ward_pact").size() == 1, "subsequent immunity cannot replenish pact")
	step_until(sim, func(): return sim.round_number >= 2)
	check(sim.effects.state(sim.units[2]).get("ward", []).is_empty(), "ward does not carry past round")
	var absent := begin([&"ward_pact"])
	absent.step()
	absent.step()
	check(events_for(absent, &"ward_pact").is_empty(), "no immunity means no free ward")
	var solo := begin([&"ward_pact", &"counter_bastion"], {}, {}, 1)
	solo.step()
	solo.step()
	check(events_for(solo, &"ward_pact").is_empty(), "pact requires another living ally")
	return true

func test_reset() -> bool:
	var sim := begin([&"crit_sigil"], {"stats": {"critical_rate": 1.0}})
	sim.step()
	check(events_for(sim, &"crit_sigil").size() == 1, "first battle activates relic")
	sim.run_to_end()
	check(sim.start({2: fixture(&"ally", {"stats": {"critical_rate": 1.0}})}, {2: fixture(&"enemy")}, 1401, [&"crit_sigil"]), "same simulation next battle starts")
	sim.step()
	check(events_for(sim, &"crit_sigil").size() == 1 and sim.relic_runtime.build_uses[&"crit_sigil"] == 1, "next battle has fresh team cap")
	sim.run_to_end()
	check(sim.start({2: fixture(&"ally", {"stats": {"critical_rate": 1.0}})}, {2: fixture(&"enemy")}, 1401, []), "next battle after removal starts")
	sim.step()
	check(events_for(sim, &"crit_sigil").is_empty(), "removed relic has no stale effect")
	return true

func compare_builds() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var builds := [
		{"name": "连击", "units": [[0, "A"], [5, "A"], [6, "A"], [1, "A"], [4, "B"]], "relics": [&"followthrough_badge"]},
		{"name": "群攻", "units": [[0, "A"], [2, "A"], [12, "A"], [6, "A"], [4, "B"]], "relics": [&"cleave_mark"]},
		{"name": "控制防护", "units": [[0, "B"], [2, "B"], [12, "B"], [14, "A"], [6, "A"]], "relics": [&"binding_seal", &"ward_pact"]},
	]
	var act: ActDefinition = SECOND.create_act()
	var encounter: EncounterDefinition = act.scaled_encounter(act.boss_encounters[1], 16, &"boss")
	for build: Dictionary in builds:
		var pair := {"build": build.name, "encounter": encounter.id, "party": [], "without": {}, "with": {}}
		for active: bool in [false, true]:
			var party := {}
			for index in range(build.units.size()):
				var item: Array = build.units[index]
				var unit := RunUnit.create(ROSTER.characters[int(item[0])], StringName("comparison_%d" % index))
				unit.promote(StringName(item[1]))
				unit.promote(StringName(item[1]))
				party[FORMATION.ordered_slots[index]] = unit
				if not active: pair.party.append({"name": unit.display_name, "slot": FORMATION.ordered_slots[index], "route": item[1], "grade": "A", "equipment": []})
			var sim := BattleSimulation.new()
			sim.formation = act.formation
			sim.rules = act.battle_rules
			var ids: Array[StringName] = []
			if active: ids.assign(build.relics)
			check(sim.start(party, encounter.create_party(), 1401, ids), "authored comparison starts")
			sim.run_to_end()
			check(sim.phase == &"finished", "authored comparison completes")
			var report := {"result": sim.result, "actions": sim.action_number, "rounds": sim.round_number, "ally_damage_taken": 0, "ally_deaths": 0, "triggers": [], "ultimate_actions": []}
			for event: Dictionary in sim.events:
				if event.type == &"relic_triggered": report.triggers.append(event)
				if event.type == &"attack" and event.team == &"enemy":
					for hit: Dictionary in event.targets: report.ally_damage_taken += hit.hp_lost
				if event.type in [&"attack", &"skill"] and event.team == &"ally" and event.ultimate: report.ultimate_actions.append({"actor": event.actor_name, "action": event.action})
			for unit: BattleUnit in sim.units:
				if unit.team_id == &"ally" and not unit.is_alive(): report.ally_deaths += 1
			if active: check(not report.triggers.is_empty(), "build obtains actual bounded benefit: " + String(build.name))
			pair["with" if active else "without"] = report
		result.append(pair)
	return result
