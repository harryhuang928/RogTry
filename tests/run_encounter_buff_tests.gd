extends SceneTree
## Battle-only encounter modifiers: contract tests with independent authored fixtures.

const ROSTER := preload("res://data/characters/starter_roster.tres")
const FORMATION := preload("res://data/battle/block_formation.tres")
const RULES := preload("res://data/battle/prototype_battle_rules.tres")
const ACT := preload("res://data/run/first_act.tres")
const PUBLIC := preload("res://scripts/run/public_threat_info.gd")
const CATALOG := preload("res://scripts/run/encounter_buff_catalog.gd")

var checks := 0
var failures := 0
var combinations := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("Encounter BUFF: " + message)

func run() -> void:
	var cases: Array[StringName] = [&"catalog_contract", &"map_binding", &"snapshot_and_vitality", &"initiative_and_reset", &"final_damage", &"bastion_rounds", &"rebirth_lifecycle", &"impatience_boundary", &"impatience_support_extra_miss", &"fervor_normal_only", &"triage_windows", &"all_triples", &"expanded_interactions"]
	for method in cases:
		if call(method) != true:
			failures += 1
			push_error("Encounter BUFF case did not finish: %s" % method)
	print("ENCOUNTER_BUFF_TESTS: %d cases, %d checks, %d combinations, %d failures" % [cases.size(), checks, combinations, failures])
	quit(1 if failures else 0)

func character(index: int = 4, hp: int = 1000000, attack: int = 10001, speed: int = 100) -> CharacterDefinition:
	var d := ROSTER.characters[index].duplicate(true) as CharacterDefinition
	d.build_path = ""
	d.entry_passives = []
	d.passive_skills = []
	d.hero_skill = null
	d.base_stats.max_hp = hp
	d.base_stats.physical_attack = attack
	d.base_stats.magic_attack = attack
	d.base_stats.physical_defense = 0
	d.base_stats.magic_defense = 0
	d.base_stats.speed = speed
	for field in UnitStats.RATE_FIELDS: d.base_stats.set(field, 1.0 if field == &"hit_rate" else 0.0)
	d.basic_skill.bindings = []
	d.ultimate_skill.bindings = []
	return d

func recruit(side: StringName, slot: int, index: int = 4, hp: int = 1000000, attack: int = 10001) -> RunUnit:
	return RunUnit.create(character(index, hp, attack, 10000 if side == &"ally" else 100), StringName("%s_%d" % [side, slot]))

func encounter(ids: Array[StringName], hp: int = 1000000) -> EncounterDefinition:
	var e := EncounterDefinition.new()
	e.id = &"buff_test"
	e.display_name = "BUFF 测试"
	e.enemy_slots = [2]
	e.enemy_characters = [character(4, hp)]
	e.battle_buffs = ids.duplicate()
	return e

func begin(ids: Array[StringName], ally: Dictionary = {}, enemy: Dictionary = {}, seed_value: int = 1234) -> BattleSimulation:
	if ally.is_empty(): ally = {2: recruit(&"ally", 2)}
	if enemy.is_empty(): enemy = {2: recruit(&"enemy", 2)}
	for unit: RunUnit in enemy.values(): unit.encounter_buffs = ids.duplicate()
	var sim := BattleSimulation.new()
	sim.formation = FORMATION
	sim.rules = RULES.duplicate(true) as BattleRules
	check(sim.start(ally, enemy, seed_value), "scenario starts")
	return sim

func triggers(sim: BattleSimulation, id: StringName) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for event in sim.events:
		if event.type == &"encounter_buff_triggered" and event.get("buff_id") == id: result.append(event)
	return result

func finish_bounded(sim: BattleSimulation) -> void:
	for _step in range(1000):
		if sim.phase != &"running": break
		sim.step()
	check(sim.phase == &"finished" and sim.result in [&"ally", &"enemy", &"draw"], "battle terminates with legal outcome within 1000 opportunities")

func catalog_contract() -> bool:
	check(CATALOG.IDS.size() == 30, "thirty authored BUFFs")
	var covered := {}
	for seed_value in range(80):
		for count in [1, 3]:
			var a := RandomNumberGenerator.new()
			var b := RandomNumberGenerator.new()
			a.seed = seed_value
			b.seed = seed_value
			var rolled: Array[StringName] = CATALOG.roll(count, a)
			check(rolled == CATALOG.roll(count, b), "same seed repeats pool roll")
			check(rolled.size() == count, "requested count retained")
			var unique := {}
			for id in rolled:
				check(id in CATALOG.IDS and not unique.has(id), "roll contains legal distinct IDs")
				unique[id] = true
				covered[id] = true
			check(not CATALOG.describe(rolled).is_empty(), "selected effects have readable description")
	check(covered.size() == CATALOG.IDS.size(), "seed sweep reaches all effects")
	var empty_rng := RandomNumberGenerator.new()
	var previous := empty_rng.state
	check(CATALOG.roll(0, empty_rng).is_empty() and empty_rng.state == previous, "empty selection consumes no randomness")
	return true

func map_binding() -> bool:
	check(not ActDefinition.new().encounter_buffs_enabled, "legacy chapter defaults disabled")
	check(ACT.encounter_buffs_enabled, "official chapter opts in")
	var disabled := ACT.duplicate(true) as ActDefinition
	disabled.encounter_buffs_enabled = false
	var covered := {}
	for seed_index in range(28):
		var seed_text := "buff-contract-%d" % seed_index
		var a := ActMapGenerator.generate(ACT, seed_text)
		var b := ActMapGenerator.generate(ACT, seed_text)
		var old := ActMapGenerator.generate(disabled, seed_text)
		check(a.is_valid() and b.is_valid() and old.is_valid(), "generated maps validate")
		check(a.nodes.keys() == old.nodes.keys(), "BUFF stream preserves topology")
		for node: RunMapNode in a.nodes.values():
			var again := b.get_node(node.id)
			var legacy := old.get_node(node.id)
			check(node.children == legacy.children and node.map_type == legacy.map_type, "BUFF stream preserves routes and room types")
			if node.encounter == null: continue
			check(node.encounter.id == legacy.encounter.id, "BUFF stream does not perturb encounter selection")
			var ids := node.encounter.battle_buffs
			var count := 1 if node.map_type == &"elite" else (3 if node.map_type == &"boss" else 0)
			check(ids.size() == count and ids == again.encounter.battle_buffs, "elite one / boss three fixed to node")
			check(legacy.encounter.battle_buffs.is_empty(), "disabled historical chapter receives no effects")
			var expected: Array[StringName] = CATALOG.roll(count, RunRandom.create_rng(seed_text, ACT.id, &"encounter_buffs", node.id))
			check(ids == expected, "node uses independent named RNG stream")
			var saved := ids.duplicate()
			var first := PUBLIC.describe_encounter(node.encounter, ACT.battle_rules)
			check(first == PUBLIC.describe_encounter(node.encounter, ACT.battle_rules) and node.encounter.battle_buffs == saved, "repeated preview is read-only")
			for id in ids: covered[id] = true
	check(covered.size() == CATALOG.IDS.size(), "official nodes collectively cover pool")
	for pool in [ACT.elite_encounters, ACT.boss_encounters, ACT.regular_encounters]:
		for e: EncounterDefinition in pool: check(e.battle_buffs.is_empty(), "authored reusable template never receives rolled effects")
	return true

func snapshot_and_vitality() -> bool:
	var e := encounter([&"vitality"], 10000)
	e.hp_multiplier = 1.3
	var party := e.create_party()
	check(party[2].get_stats().max_hp == 19500, "vitality multiplies chapter HP, not additive percentage")
	check(e.enemy_characters[0].base_stats.max_hp == 10000 and e.hp_multiplier == 1.3, "vitality does not mutate template")
	e.battle_buffs.clear()
	check(party[2].encounter_buffs == [&"vitality"], "party has independent BUFF snapshot")
	check(e.create_party()[2].get_stats().max_hp == 13000, "another unbuffed party stays at chapter HP")
	var sim := begin([&"vitality"], {}, party)
	check(sim.get_unit(&"enemy", 2).current_hp == 19500, "battle does not double-apply vitality")
	check(sim.get_unit(&"ally", 2).get_stats().max_hp == 1000000, "enemy vitality never applies to player")
	return true

func initiative_and_reset() -> bool:
	var sim := begin([&"initiative"])
	check(sim.get_unit(&"enemy", 2).current_morale == RULES.initial_morale + 25, "initiative adds exactly 25 at entry")
	check(sim.get_unit(&"ally", 2).current_morale == RULES.initial_morale, "initiative is enemy-only")
	finish_bounded(sim)
	check(triggers(sim, &"initiative").size() == 1, "initiative happens once for one enemy")
	check(sim.start({2: recruit(&"ally", 2)}, {2: recruit(&"enemy", 2)}, 1234), "finished simulation can start clean ordinary battle")
	var clean := begin([])
	check(sim.encounter_buff_runtime.ids.is_empty(), "restart clears old IDs")
	finish_bounded(sim)
	finish_bounded(clean)
	check(sim.events == clean.events, "ordinary battle after BUFF battle matches fresh simulation exactly")
	return true

func enemy_attack(sim: BattleSimulation) -> Dictionary:
	for _i in range(20):
		var event := sim.step()
		if event.get("type") == &"attack" and event.get("team") == &"enemy": return event
	return {}

func final_damage() -> bool:
	var plain := begin([])
	var original := enemy_attack(plain)
	var boosted := begin([&"damage", &"last_stand"])
	var changed := enemy_attack(boosted)
	check(changed.resolution.damage == ceili(original.resolution.damage * 1.5 * 1.3), "damage and last survivor multiply once after ordinary rounding")
	check(changed.hp_lost == changed.resolution.damage, "modified final damage actually removes HP")
	var pair := begin([&"last_stand"], {}, {2: recruit(&"enemy", 2), 5: recruit(&"enemy", 5)})
	check(enemy_attack(pair).resolution.damage == original.resolution.damage, "last stand inactive with two enemies")
	pair.get_unit(&"enemy", 5).apply_damage(1000000)
	var second := enemy_attack(pair)
	var rng := RandomNumberGenerator.new()
	var actor := pair.get_unit(&"enemy", 2)
	var payload := actor.prepare_ultimate_attack() if second.ultimate else actor.prepare_basic_attack()
	var raw := DamageResolver.resolve(actor, pair.get_unit(&"ally", 2), payload, pair.rules, rng)
	check(second.resolution.damage == ceili(raw.damage * 1.3), "last stand activates dynamically after ally death")
	var miss_enemy := recruit(&"enemy", 2)
	miss_enemy._base_stats.hit_rate = 0.0
	var miss := enemy_attack(begin([&"damage", &"last_stand"], {}, {2: miss_enemy}))
	check(miss.resolution.outcome == &"MISS" and miss.hp_lost == 0, "final multipliers do not turn MISS into damage")
	var normal_followup := begin([])
	var buffed_followup := begin([&"damage"])
	for battle in [normal_followup, buffed_followup]:
		battle.get_unit(&"enemy", 2).bindings.append(SkillBinding.from_data("buff_test_followup", {"trigger": "damage", "target": {"mode": "recipient"}, "effect": {"kind": "followup", "magic": 0.5}}))
	var baseline_followup := enemy_attack(normal_followup)
	var scaled_followup := enemy_attack(buffed_followup)
	check(baseline_followup.resolution.get("followup_damage", 0) > 0 and scaled_followup.resolution.damage == ceili(baseline_followup.resolution.damage * 1.5), "damage enhancement includes follow-up in final rounded total")
	var immune := begin([&"damage", &"last_stand"])
	var protected := immune.get_unit(&"ally", 2)
	var ward := SkillBinding.from_data("buff_test_ward", {"effect": {"kind": "ward", "amount": 1}})
	immune.effects.apply_effect(ward.effect, protected, protected, ward, {})
	var stopped := enemy_attack(immune)
	check(stopped.resolution.outcome == &"IMMUNE" and stopped.hp_lost == 0, "final multipliers preserve attack immunity")
	var overtime := begin([&"damage", &"bastion", &"last_stand"])
	overtime.rules.max_actions = 1
	var taxed := enemy_attack(overtime)
	check(taxed.direct_hp_lost == ceili(1000000 * overtime.rules.overtime_hp_loss_ratio), "final damage multipliers do not affect overtime direct HP loss")
	return true

func bastion_rounds() -> bool:
	var sim := begin([&"bastion"])
	var seen := {}
	for _i in range(12):
		var event := sim.step()
		if event.get("type") != &"attack" or event.get("team") != &"ally": continue
		var actor := sim.get_unit(&"ally", 2)
		var payload := actor.prepare_ultimate_attack() if event.ultimate else actor.prepare_basic_attack()
		var rng := RandomNumberGenerator.new()
		var raw := DamageResolver.resolve(actor, sim.get_unit(&"enemy", 2), payload, sim.rules, rng)
		var expected := ceili(raw.damage * 0.7) if event.round <= 2 else int(raw.damage)
		check(event.resolution.damage == expected, "bastion reduces only first two rounds with upward rounding")
		seen[event.round] = true
	check(seen.has(1) and seen.has(2) and seen.has(3), "both protected rounds and expiry exercised")
	return true

func rebirth_lifecycle() -> bool:
	var spirit_def := character(7)
	spirit_def.spirit_threshold = 1000
	var spirit := RunUnit.create(spirit_def, &"enemy_spirit")
	var sim := begin([&"rebirth"], {}, {2: recruit(&"enemy", 2, 4, 1000), 5: spirit})
	var target := sim.get_unit(&"enemy", 2)
	var before := target.current_morale
	sim.step()
	check(target.is_alive() and target.current_hp == 300, "lethal actual attack revives once at 30 percent maximum HP")
	check(target.current_morale == before, "revival adds no morale")
	check(target.death_count == 1 and sim.get_unit(&"enemy", 5).spirit_souls == 1, "real first death and first-death spirit souls remain counted")
	check(triggers(sim, &"rebirth").size() == 1, "single revival event")
	var first_deaths := 0
	for event in sim.events:
		if event.type == &"unit_died" and event.get("entity") == target.entity_id: first_deaths += 1
	check(first_deaths == 1, "revived character still emits its death event")
	var next := sim.step()
	check(next.get("source") == &"normal", "revival grants no extra action")
	for _i in range(10):
		if not target.is_alive(): break
		sim.step()
	check(not target.is_alive() and target.death_count == 2, "second lethal hit stays dead")
	check(triggers(sim, &"rebirth").size() == 1, "revival cannot loop")
	var first_souls := 0
	for event in sim.events:
		if event.type == &"spirit_souls_gained" and event.get("reason") == &"first_death": first_souls += int(event.amount)
	check(first_souls == 1, "repeated death gives no second first-death soul")
	return true

func impatience_boundary() -> bool:
	var sim := begin([&"impatience"])
	sim.skip_normal_once(&"ally:2")
	check(sim.step().type == &"action_skipped" and sim.encounter_buff_runtime.ally_actions == 0, "controlled opportunity does not count")
	var completed := 0
	for _i in range(60):
		var event := sim.step()
		if event.get("team") == &"ally" and event.get("type") in [&"attack", &"skill"]: completed += 1
		check(sim.encounter_buff_runtime.ally_actions == completed, "counter records only completed player actions")
		if completed < 7: check(triggers(sim, &"impatience").is_empty(), "no early seventh-action trigger")
		if completed == 7:
			check(triggers(sim, &"impatience").size() == 1, "seventh completed action grants exactly once")
			var response := sim.step()
			check(response.get("team") == &"enemy" and response.get("source") == &"extra", "random survivor takes actual extra action")
			break
	check(completed == 7, "seventh-action boundary reached")
	finish_bounded(sim)
	check(triggers(sim, &"impatience").size() == 1, "later multiples of seven do not retrigger")
	var terminal := begin([&"impatience"])
	for _i in range(50):
		if terminal.encounter_buff_runtime.ally_actions == 6: break
		terminal.step()
	terminal.get_unit(&"enemy", 2).apply_damage(999999)
	for _i in range(5):
		if terminal.phase != &"running": break
		terminal.step()
	check(terminal.result == &"ally" and triggers(terminal, &"impatience").is_empty(), "seventh action defeating last enemy grants no phantom extra")
	return true

func impatience_support_extra_miss() -> bool:
	var sim := begin([&"impatience"], {2: recruit(&"ally", 2, 5)})
	sim.get_unit(&"ally", 2).gain_morale(50)
	var support := sim.step()
	check(support.type == &"skill" and sim.encounter_buff_runtime.ally_actions == 1, "non-damaging support counts")
	var extra := sim.step()
	check(extra.source == &"extra" and sim.encounter_buff_runtime.ally_actions == 2, "player extra counts")
	var no_hit := recruit(&"ally", 2)
	no_hit._base_stats.hit_rate = 0.0
	var miss_sim := begin([&"impatience"], {2: no_hit})
	check(miss_sim.step().resolution.outcome == &"MISS" and miss_sim.encounter_buff_runtime.ally_actions == 1, "MISS still counts as completed action")
	return true

func fervor_normal_only() -> bool:
	var sim := begin([&"fervor"], {}, {2: recruit(&"enemy", 2, 5)})
	sim.get_unit(&"enemy", 2).gain_morale(50)
	sim.step()
	var support := sim.step()
	check(support.type == &"skill" and sim.get_unit(&"enemy", 2).current_morale == 10, "normal support ultimate gets +10 after spending morale")
	var extra := sim.step()
	check(extra.source == &"extra" and sim.get_unit(&"enemy", 2).current_morale == 10 + RULES.basic_attack_morale, "extra does not receive fervor")
	check(triggers(sim, &"fervor").size() == 1, "one fervor from normal action")
	var skip := begin([&"fervor"])
	skip.skip_normal_once(&"enemy:2")
	skip.step()
	check(skip.step().type == &"action_skipped" and triggers(skip, &"fervor").is_empty(), "controlled skip has no fervor")
	return true

func triage_windows() -> bool:
	var sim := begin([&"triage"], {2: recruit(&"ally", 2, 4, 1000000, 0)}, {2: recruit(&"enemy", 2, 4, 10001, 0), 5: recruit(&"enemy", 5, 4, 10001, 0), 8: recruit(&"enemy", 8, 4, 10001, 0)})
	var target := sim.get_unit(&"enemy", 2)
	var blocked := sim.get_unit(&"enemy", 5)
	var dead := sim.get_unit(&"enemy", 8)
	target.apply_damage(6000)
	blocked.apply_damage(6000)
	blocked.add_status(BattleUnit.StatusEffect.HEALING_BLOCKED, &"test")
	dead.apply_damage(10001)
	check(triggers(sim, &"triage").is_empty(), "no round-one healing")
	for _i in range(30):
		if sim.round_number >= 4: break
		sim.step()
	var healed := 0
	var rounds := {}
	for event in triggers(sim, &"triage"):
		check(event.round in [2, 3], "triage only fires rounds two and three")
		if event.get("entity") == target.entity_id:
			healed += int(event.get("amount", 0))
			rounds[event.round] = true
	check(healed == 2402 and rounds.size() == 2, "each eligible round heals ceiling of twelve percent")
	check(blocked.current_hp == 4001, "healing block prevents triage")
	check(not dead.is_alive(), "triage never revives dead unit")
	return true

func all_triples() -> bool:
	for a in range(7):
		for b in range(a + 1, 8):
			for c in range(b + 1, 9):
				var ids: Array[StringName] = [CATALOG.IDS[a], CATALOG.IDS[b], CATALOG.IDS[c]]
				var first := begin(ids, {}, encounter(ids).create_party(), 9000 + combinations)
				var second := begin(ids, {}, encounter(ids).create_party(), 9000 + combinations)
				finish_bounded(first)
				finish_bounded(second)
				check(first.events == second.events and first.result == second.result, "three-BUFF battle replays byte-equivalent event values")
				check(first.action_number < 500, "triple cannot create unbounded action chain")
				combinations += 1
	check(combinations == 84, "original C(9,3) distinct combinations exercised")
	return true


func expanded_interactions() -> bool:
	const RELICS := preload("res://scripts/relics/relic_catalog.gd")
	const ICONS := preload("res://scripts/ui/expedition_symbols.gd")
	for id in ICONS.DESIGNS.keys() + ICONS.SEALS.keys():
		var texture := ICONS.icon(id)
		check(texture != null and texture.get_width() == 192, "Emblem for " + id)
	for i in CATALOG.IDS.size():
		var ids: Array[StringName] = [CATALOG.IDS[i], CATALOG.IDS[(i+7)%30], CATALOG.IDS[(i+13)%30]]
		var relics: Array[StringName] = []
		for j in 4: relics.append(RELICS.RUN[(i*4+j)%RELICS.RUN.size()])
		var squads := {2:recruit(&"enemy",2), 8:recruit(&"enemy",8)}
		for unit: RunUnit in squads.values(): unit.encounter_buffs = ids.duplicate()
		var battle := BattleSimulation.new()
		battle.rules = RULES.duplicate(true)
		battle.formation = FORMATION
		check(battle.start({2:recruit(&"ally",2), 4:recruit(&"ally",4)}, squads, i+465, relics), "Mixed encounter")
		finish_bounded(battle)
	var sim := begin([&"siphon", &"molt", &"surge"])
	var effects = sim.encounter_buff_runtime
	var actor: BattleUnit = sim.relic_runtime.allies()[0]
	var foe: BattleUnit = effects.enemies()[0]
	var cap := foe.get_stats().max_hp
	foe.apply_damage(ceili(cap * 0.7))
	var before := foe.current_hp
	effects.on_hit(foe, 1, 1)
	effects.on_hit(foe, 1, 2)
	check(foe.current_hp == before + ceili(cap * 0.09) and triggers(sim, &"surge").size() == 1 and triggers(sim, &"molt").size() == 1,
		"One cleanse and extra action per threshold %s" % [str([before, foe.current_hp, cap, triggers(sim, &"surge").size()])])
	actor.gain_morale(100)
	var balance := actor.current_morale
	for i in 9: effects.after_action(actor, false, i, [{"hp_lost":12}, {"hp_lost":7}])
	check(actor.current_morale == balance - 48 and effects.siphons == 6, "One drain per action, six maximum")
	return true
