extends SceneTree

const CATALOG := preload("res://scripts/relics/relic_catalog.gd")
const ROSTER := preload("res://data/characters/starter_roster.tres")
const FORMATION := preload("res://data/battle/block_formation.tres")
const RULES := preload("res://data/battle/prototype_battle_rules.tres")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Relics: " + message)

func recruit(id: StringName, spirit: bool = false) -> RunUnit:
	var definition := ROSTER.characters[7 if spirit else 4].duplicate(true) as CharacterDefinition
	definition.build_path = ""
	definition.entry_passives = []
	definition.passive_skills = []
	definition.hero_skill = null
	definition.base_stats.max_hp = 100000
	definition.base_stats.physical_attack = 1000
	definition.base_stats.magic_attack = 1000
	definition.base_stats.physical_defense = 0
	definition.base_stats.magic_defense = 0
	definition.base_stats.speed = 1000 if id == &"ally" else 100
	for field in UnitStats.RATE_FIELDS: definition.base_stats.set(field, 1.0 if field == &"hit_rate" else 0.0)
	definition.basic_skill.bindings = []
	definition.ultimate_skill.bindings = []
	return RunUnit.create(definition, id)

func begin(ids: Array[StringName], spirit: bool = false) -> BattleSimulation:
	var sim := BattleSimulation.new()
	sim.formation = FORMATION
	sim.rules = RULES.duplicate(true) as BattleRules
	check(sim.start({2: recruit(&"ally", spirit)}, {2: recruit(&"enemy")}, 123, ids), "battle starts")
	return sim

func count(sim: BattleSimulation, id: StringName) -> int:
	return sim.events.filter(func(event: Dictionary): return event.type == &"relic_triggered" and event.relic_id == id).size()

func to_round(sim: BattleSimulation, wanted: int) -> void:
	for index in range(100):
		if sim.round_number >= wanted or sim.phase != &"running": break
		sim.step()
	check(sim.round_number == wanted, "requested round reached")

func run() -> void:
	check(CATALOG.opening_ids().size() == 3 and CATALOG.run_ids().size() == 41, "forty-four relics in two acquisition pools")
	var all_ids := CATALOG.opening_ids()
	all_ids.append_array(CATALOG.run_ids())
	for id in all_ids:
		check(CATALOG.is_valid(id) and not CATALOG.description_of(id).is_empty(), "relic has a description")
	var copy := CATALOG.opening_ids()
	copy.clear()
	check(CATALOG.opening_ids().size() == 3, "catalog pool is immutable to callers")

	var banner := begin([&"war_banner", &"war_banner", &"unknown"])
	check(banner.units[0].current_morale == banner.rules.initial_morale + 15, "banner applies once despite duplicate IDs")
	check(banner.units[1].current_morale == banner.rules.initial_morale, "relic never changes enemy morale")
	check(banner.relic_runtime.ids.size() == 1, "invalid relic ignored")
	banner.run_to_end()
	check(banner.start({2: recruit(&"ally")}, {2: recruit(&"enemy")}, 123), "same simulation restarts without relics")
	check(banner.units[0].current_morale == banner.rules.initial_morale and banner.relic_runtime.ids.is_empty(), "no relic state leaks into next battle")

	var wall := begin([&"counter_bastion"])
	wall.step()
	var before := wall.units[0].current_morale
	var incoming := wall.step()
	check(incoming.resolution.outcome == &"IMMUNE" and wall.units[0].current_hp == 100000, "opening ward actually prevents attack damage")
	check(wall.units[0].current_morale == before + 10, "first immunity grants counter morale")
	to_round(wall, 3)
	check(count(wall, &"counter_bastion") == 2, "one opening ward and one counter per ally")
	check(wall.effects.state(wall.units[0]).get("ward", []).is_empty(), "opening ward has expired by round three")

	var drum := begin([&"march_drum"])
	drum.step()
	check(drum.units[0].current_morale == drum.rules.initial_morale + drum.rules.basic_attack_morale + 3, "drum grants three after normal action")
	drum._grant_extra(drum.units[0], drum.units[0], &"test_extra", 1)
	drum.step()
	check(count(drum, &"march_drum") == 1, "drum ignores extra actions")
	to_round(drum, 5)
	check(count(drum, &"march_drum") == 3, "drum stops after three normal actions per unit")

	var reserve := begin([&"reserve_ward"])
	check(reserve.effects.state(reserve.units[0]).get("ward", []).is_empty(), "reserve does not protect round one")
	to_round(reserve, 2)
	check(count(reserve, &"reserve_ward") == 1 and reserve.effects.state(reserve.units[0]).ward.size() == 1, "reserve grants ward at round two")
	reserve.step()
	check(reserve.events.any(func(event: Dictionary): return event.type == &"immunity_consumed"), "reserve ward blocks an actual attack")

	var medicine := begin([&"field_medicine"])
	medicine.units[0].lose_hp_directly(50000)
	to_round(medicine, 2)
	var healed := medicine.events.filter(func(event: Dictionary): return event.type == &"relic_triggered" and event.relic_id == &"field_medicine")
	check(healed.size() == 1 and healed[0].amount == 15000, "medicine restores fifteen percent max HP")
	to_round(medicine, 3)
	healed = medicine.events.filter(func(event: Dictionary): return event.type == &"relic_triggered" and event.relic_id == &"field_medicine")
	check(healed.size() == 1, "medicine no longer repeats in round three")
	var blocked_medicine := begin([&"field_medicine"])
	blocked_medicine.units[0].lose_hp_directly(50000)
	blocked_medicine.units[0].add_status(BattleUnit.StatusEffect.HEALING_BLOCKED, &"test")
	to_round(blocked_medicine, 2)
	var blocked_heal := blocked_medicine.events.filter(func(event: Dictionary): return event.type == &"relic_triggered" and event.relic_id == &"field_medicine")
	check(blocked_heal.size() == 1 and blocked_heal[0].amount == 0, "medicine obeys healing block")

	var echo := begin([&"echo_hourglass"])
	for index in range(30):
		if echo.relic_runtime.normal_actions >= 9: break
		echo.step()
	check(count(echo, &"echo_hourglass") == 1, "echo grants exactly once after eight normal actions")
	check(echo.events.any(func(event: Dictionary): return event.type in [&"attack", &"skill"] and event.get("extra_kind") == &"relic"), "echo extra action executes")

	var spirit := begin([&"soul_lantern", &"spirit_chime"], true)
	check(spirit.units[0].spirit_souls == 2, "lantern supplies two opening souls")
	for index in range(50):
		if spirit.units[0].spirit_transform_count >= 2: break
		spirit.step()
	check(spirit.units[0].spirit_transform_count >= 2 and count(spirit, &"spirit_chime") == 1, "chime triggers on actual transformation only once")
	var enemy_souls := spirit.units[1].spirit_souls
	check(enemy_souls == 0, "lantern never grants enemy souls")
	var sealed := begin([&"soul_lantern", &"spirit_chime"], true)
	var seal := preload("res://scripts/skills/statuses/spirit_seal_definition.gd").new()
	sealed.effects.apply_control_status(sealed.units[1], sealed.units[0], seal, {"rounds": 3}, {})
	sealed.units[0].gain_spirit_souls(8)
	sealed.step()
	check(sealed.units[0].spirit_transform_count == 0 and count(sealed, &"spirit_chime") == 0, "sealed souls do not trigger chime early")
	sealed.units[0].remove_status_source(sealed.units[1].entity_id)
	sealed.step()
	check(sealed.units[0].spirit_transform_count == 1 and count(sealed, &"spirit_chime") == 1, "released seal allows existing transformation and chime")

	var combined := begin(all_ids, true)
	combined.run_to_end()
	check(combined.result in [&"ally", &"enemy", &"draw"], "combined relic battle terminates")
	check(test_recipients(), "limited-recipient checks finish")
	check(test_rewards(), "quality and acquisition checks finish")
	print("RELIC_BATTLE_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func test_recipients() -> bool:
	var sim := BattleSimulation.new()
	sim.formation = FORMATION
	sim.rules = RULES.duplicate(true) as BattleRules
	check(sim.start({8: recruit(&"back"), 2: recruit(&"front"), 5: recruit(&"middle")}, {2: recruit(&"enemy")}, 123, [&"counter_bastion", &"reserve_ward", &"field_medicine"]), "multi-unit test starts")
	check(sim.effects.state(sim.get_unit(&"ally", 2)).get("ward", []).size() == 1 and sim.effects.state(sim.get_unit(&"ally", 5)).get("ward", []).size() == 1, "bastion protects lowest two slot numbers")
	check(sim.effects.state(sim.get_unit(&"ally", 8)).get("ward", []).is_empty(), "bastion does not protect whole party")
	var back := sim.get_unit(&"ally", 8)
	back.lose_hp_directly(60000)
	var before := back.current_morale
	sim.relic_runtime.after_resolution(back, {"outcome": &"IMMUNE"})
	check(back.current_morale == before, "non-recipient cannot claim bastion counter")
	to_round(sim, 2)
	check(count(sim, &"reserve_ward") == 1 and sim.effects.state(back).get("ward", []).size() == 1, "reserve chooses only lowest HP ratio ally")
	check(sim.effects.state(sim.get_unit(&"ally", 5)).get("ward", []).is_empty(), "unused bastion ward expires after round one")
	var heal := sim.events.filter(func(event: Dictionary): return event.type == &"relic_triggered" and event.relic_id == &"field_medicine")
	check(heal.size() == 1 and heal[0].entity == back.entity_id, "medicine and ward choose same pre-heal recipient")
	return true

func test_rewards() -> bool:
	for id in CATALOG.opening_ids():
		check(CATALOG.quality_of(id) in [&"rare", &"epic"], "opening rewards remain high quality")
	var common_pool := CATALOG.reward_pool(&"treasure", 1)
	check(common_pool.size() == 17 and common_pool.all(func(id: StringName): return CATALOG.quality_of(id) == &"common"), "first-act treasure supplies only common relics")
	check(&"echo_hourglass" not in CATALOG.reward_pool(&"elite", 1) and &"echo_hourglass" in CATALOG.reward_pool(&"elite", 2), "run epic unlocks from second-act elite")
	var rng := RandomNumberGenerator.new()
	rng.seed = 123
	var owned := CATALOG.reward_pool(&"elite", 1)
	check(CATALOG.draw_reward(&"elite", 1, owned, rng) == &"", "empty quality pool does not spill into locked epic")
	check(CATALOG.quality_of(CATALOG.draw_reward(&"elite", 2, owned, rng)) == &"epic", "remaining eligible quality receives normalized weight")
	owned = CATALOG.reward_pool(&"elite", 3)
	check(CATALOG.draw_reward(&"elite", 3, owned, rng) == &"", "exhausted elite pool grants no duplicate")
	var common_exchanges := CATALOG.exchange_candidates(&"march_drum", [&"march_drum"])
	check(common_exchanges.size() == common_pool.size() - 1 and common_exchanges.all(func(id: StringName): return CATALOG.quality_of(id) == &"common"), "common exchange cannot upgrade")
	check(CATALOG.exchange_candidates(&"echo_hourglass", [&"echo_hourglass"]).size() == CATALOG.RUN.size() - 1, "epic can exchange into all other run relics")
	check(CATALOG.exchange_candidates(&"counter_bastion", [&"counter_bastion"]).is_empty(), "opening relic cannot be exchanged")
	return true
