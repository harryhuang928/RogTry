extends SceneTree

const ROSTER := preload("res://data/characters/starter_roster.tres")
const FORMATION := preload("res://data/battle/block_formation.tres")
const RULES := preload("res://data/battle/prototype_battle_rules.tres")
const SCENE := preload("res://scenes/battle/minimal_battle.tscn")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred(&"_run")


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(message)


func _run() -> void:
	var cases: Array[StringName] = [
		&"test_character_data", &"test_utility_damage", &"test_ranger",
		&"test_musician_adjacent_only", &"test_chain_preserves_normal",
		&"test_dead_recipient", &"test_enemy_local_front", &"test_overtime",
		&"test_terminal_and_reset", &"test_reproducibility",
	]
	for case: StringName in cases:
		if call(case) != true:
			_failures += 1
			push_error("%s did not complete" % case)
	if await test_scene() != true:
		_failures += 1
		push_error("Scene test did not complete")
	print("EXTRA_ACTION_TESTS: %d cases, %d checks, %d failures" % [cases.size() + 1, _checks, _failures])
	quit(1 if _failures > 0 else 0)


func recruit(index: int, team: StringName, slot: int) -> RunUnit:
	var definition := ROSTER.characters[index].duplicate(true) as CharacterDefinition
	definition.base_stats = ROSTER.characters[index].base_stats.copy()
	definition.base_stats.max_hp = 1000000
	definition.base_stats.speed = 10000 if team == &"ally" else 100
	definition.base_stats.hit_rate = 1.0
	definition.base_stats.evasion_rate = 0.0
	definition.base_stats.critical_rate = 0.0
	definition.base_stats.block_rate = 0.0
	definition.entry_passives = []
	definition.hero_skill = null
	return RunUnit.create(definition, StringName("%s_%d" % [team, slot]))


func start(ally: Dictionary, enemy: Dictionary = {2: 1}, order: PackedInt32Array = PackedInt32Array([2, 4, 5, 6, 8])) -> BattleSimulation:
	var sim := BattleSimulation.new()
	sim.formation = FORMATION.duplicate(true) as FormationDefinition
	sim.formation.ordered_slots = order
	sim.rules = RULES.duplicate(true) as BattleRules
	var parties: Array[Dictionary] = []
	for side: int in range(2):
		var layout: Dictionary = ally if side == 0 else enemy
		var team: StringName = &"ally" if side == 0 else &"enemy"
		var party: Dictionary = {}
		for slot: int in layout:
			party[slot] = recruit(int(layout[slot]), team, slot)
		parties.append(party)
	check(sim.start(parties[0], parties[1], 42), "Extra-action scenario starts")
	return sim


func test_character_data() -> bool:
	var fields: Array[StringName] = [
		&"max_hp", &"physical_attack", &"magic_attack", &"physical_defense", &"magic_defense",
		&"speed", &"hit_rate", &"critical_rate", &"break_rate", &"evasion_rate",
		&"anti_critical_rate", &"block_rate",
	]
	for pair: Array in [[5, 1], [6, 2]]:
		var added: CharacterDefinition = ROSTER.characters[pair[0]]
		var original: CharacterDefinition = ROSTER.characters[pair[1]]
		check(added.validation_errors().is_empty(), "New character validates")
		check(added.profession == original.profession, "New character inherits profession")
		for field: StringName in fields:
			check(added.base_stats.get(field) == original.base_stats.get(field), "New character matches source stat: %s" % field)
		check(added.basic_skill == original.basic_skill, "New character uses shared default basic")
		check(added.entry_passives == original.entry_passives, "New character uses shared entry passive")
		var fighter := BattleUnit.create_from_run(RunUnit.create(added, &"new"), &"new", &"ally", &"5")
		var party: Array[BattleUnit] = [fighter]
		check(BattleEntrySetup.apply(party), "New character entry completes")
		check(fighter.get_stats().get(&"physical_attack" if pair[0] == 5 else &"magic_attack") == 16500, "Entry raises higher attack 10 percent")
		var payload := fighter.prepare_ultimate_attack()
		check(not payload.deals_damage and payload.base_power == 0.0, "Utility ultimate survives model snapshots")
		check(payload.extra_action_target == (AttackPayload.ExtraActionTarget.SELF if pair[0] == 5 else AttackPayload.ExtraActionTarget.ADJACENT_FRONT), "Effect survives model snapshots")
	return true


func test_utility_damage() -> bool:
	var sim := start({2: 5})
	var actor := sim.get_unit(&"ally", 2)
	var target := sim.get_unit(&"enemy", 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var before := rng.state
	var damage := DamageResolver.resolve(actor, target, actor.prepare_ultimate_attack(), sim.rules, rng)
	check(damage.damage == 0 and damage.outcome == &"SUPPORT", "Utility bypasses minimum damage")
	check(damage.hit == &"not_checked" and damage.block == &"not_checked" and damage.critical == &"not_checked", "Utility skips probability gates")
	check(rng.state == before and target.current_hp == 1000000, "Utility consumes no RNG and causes no damage")
	return true


func test_ranger() -> bool:
	var sim := start({2: 5})
	sim.get_unit(&"ally", 2).gain_morale(50)
	var skill := sim.step()
	check(skill.type == &"skill" and skill.extra_granted and skill.source == &"normal", "Ranger grants itself an extra action")
	check(skill.actor_morale_after == 0 and skill.hp_lost == 0, "Ranger ultimate pays morale and deals no damage")
	check(sim.get_unit(&"enemy", 2).current_hp == 1000000 and sim.get_unit(&"enemy", 2).current_morale == 50, "Utility does not affect enemy HP or morale")
	var extra := sim.step()
	check(extra.actor == &"ally:2" and extra.source == &"extra" and not extra.consumes_normal, "Extra acts immediately without consuming normal")
	check(not extra.ultimate and extra.actor_morale_after == 25, "Extra chooses basic from current morale")
	check(extra.root_action == 1 and extra.cause_action == 1 and extra.granted_by == &"ally:2", "Extra keeps its cause")
	check(sim.step().actor == &"enemy:2", "Enemy normal resumes after ranger extra")
	return true


func test_musician_adjacent_only() -> bool:
	var sim := start({2: 1, 5: 1, 8: 6})
	var musician := sim.get_unit(&"ally", 8)
	check(sim.select_adjacent_front(musician) == sim.get_unit(&"ally", 5), "Musician selects adjacent slot 5 from slot 8")
	sim.get_unit(&"ally", 5).apply_damage(1000000)
	check(sim.select_adjacent_front(musician) == null, "Dead adjacent character does not fall back to slot 2")
	var gap := start({2: 1, 8: 6}, {2: 1}, PackedInt32Array([8, 2, 4, 5, 6]))
	gap.get_unit(&"ally", 8).gain_morale(50)
	var empty := gap.step()
	check(empty.type == &"skill" and not empty.extra_granted and empty.target_slot == -1, "Empty adjacent slot grants nothing despite live character farther ahead")
	check(empty.actor_morale_after == 0 and gap.action_number == 1, "Empty-target ultimate still completes and spends morale")
	check(gap.step().actor == &"enemy:2", "No phantom extra action on empty target")
	var front := start({2: 6})
	front.get_unit(&"ally", 2).gain_morale(50)
	check(not front.step().extra_granted, "Frontmost musician has no front recipient")
	return true


func test_chain_preserves_normal() -> bool:
	var sim := start({5: 6, 2: 5}, {2: 1}, PackedInt32Array([5, 2, 4, 6, 8]))
	sim.get_unit(&"ally", 5).gain_morale(50)
	sim.get_unit(&"ally", 2).gain_morale(50)
	var pull := sim.step()
	var ranger_ultimate := sim.step()
	var ranger_basic := sim.step()
	check(pull.extra_granted and pull.target == &"ally:2", "Musician pulls adjacent ranger")
	check(ranger_ultimate.source == &"extra" and ranger_ultimate.ultimate and ranger_ultimate.extra_granted, "Pulled ranger rechecks morale and casts ultimate")
	check(ranger_basic.source == &"extra" and not ranger_basic.ultimate, "Chained ranger extra casts basic")
	check(ranger_basic.root_action == 1 and ranger_basic.cause_action == 2, "Chained event records immediate and root causes")
	check(sim.step().actor == &"enemy:2", "Chain resumes saved normal side")
	var normal := sim.step()
	check(normal.actor == &"ally:2" and normal.source == &"normal" and normal.round == 1, "Pulled ranger retains unspent normal opportunity")
	# A recipient that already spent its normal opportunity still receives the extra.
	var spent := start({2: 1, 5: 6})
	spent.get_unit(&"ally", 5).gain_morale(50)
	spent.step()
	spent.step()
	check(spent.step().extra_granted, "Musician can pull an ally that already acted normally")
	var again := spent.step()
	check(again.actor == &"ally:2" and again.source == &"extra" and again.round == 1, "Spent ally acts extra within same round")
	return true


func test_dead_recipient() -> bool:
	var sim := start({5: 6, 2: 1}, {2: 1}, PackedInt32Array([5, 2, 4, 6, 8]))
	sim.get_unit(&"ally", 5).gain_morale(50)
	sim.step()
	sim.get_unit(&"ally", 2).apply_damage(1000000)
	var next := sim.step()
	check(next.actor == &"enemy:2" and next.action == 2, "Dead queued recipient is skipped without spending an action")
	var cancelled := false
	for event: Dictionary in sim.events:
		cancelled = cancelled or event.type == &"extra_action_cancelled"
	check(cancelled, "Dead queued recipient is recorded as cancelled")
	return true


func test_enemy_local_front() -> bool:
	var sim := start({2: 1}, {2: 1, 5: 6}, PackedInt32Array([5, 2, 4, 6, 8]))
	sim.get_unit(&"enemy", 5).gain_morale(50)
	sim.step()
	var skill := sim.step()
	check(skill.target == &"enemy:2" and skill.extra_granted, "Enemy musician uses its own local front slot")
	check(sim.step().actor == &"enemy:2", "Enemy recipient takes immediate extra action")
	return true


func test_overtime() -> bool:
	var sim := start({2: 5, 4: 1})
	sim.rules.max_actions = 1
	sim.get_unit(&"ally", 2).gain_morale(50)
	check(sim.step().direct_hp_lost == 0, "Threshold action has no overtime cost")
	var extra := sim.step()
	check(extra.overtime and extra.direct_hp_lost == 200000, "Extra action counts toward overtime and pays cost")
	var death := start({5: 6, 2: 1}, {2: 1}, PackedInt32Array([5, 2, 4, 6, 8]))
	death.rules.max_actions = 1
	death.step()
	death.step()
	death.step()
	var musician := death.get_unit(&"ally", 5)
	musician.gain_morale(100)
	musician.apply_damage(musician.current_hp - 1)
	var support := death.step()
	check(support.type == &"skill" and support.direct_hp_lost == 1 and support.extra_granted, "Utility also pays cost; surviving recipient retains granted effect when musician dies")
	check(death.step().source == &"extra", "Recipient acts after musician dies from overtime")
	var self_death := start({2: 5, 4: 1})
	self_death.rules.max_actions = 1
	self_death.step()
	self_death.step()
	self_death.step()
	var ranger := self_death.get_unit(&"ally", 2)
	ranger.gain_morale(100)
	ranger.apply_damage(ranger.current_hp - 1)
	var final_skill := self_death.step()
	check(final_skill.actor == &"ally:2" and not final_skill.extra_granted and final_skill.actor_hp_after_cost == 0, "Dead ranger receives no self extra")
	return true


func test_terminal_and_reset() -> bool:
	var sim := start({2: 5})
	sim.get_unit(&"ally", 2).gain_morale(50)
	sim.step()
	sim.get_unit(&"enemy", 2).apply_damage(999900)
	check(sim.step().source == &"extra" and sim.phase == &"finished", "Extra action can finish battle")
	check(sim.step().is_empty(), "Finished battle executes no further actions")
	check(sim.start({2: recruit(5, &"ally", 2)}, {2: recruit(1, &"enemy", 2)}, 42), "Same simulation restarts")
	var first := sim.step()
	check(first.source == &"normal" and first.action == 1 and first.grant_id == 0, "Restart clears extra queue and counters")
	return true


func test_reproducibility() -> bool:
	var a := start({2: 5, 5: 6})
	var b := start({2: 5, 5: 6})
	check(a.run_to_end() == b.run_to_end() and a.events == b.events, "Extra-action battle is deterministic for a fixed seed")
	check(a.action_number < 500 and a.phase == &"finished", "Extra chains terminate under overtime rules")
	return true


func test_scene() -> bool:
	var ui := SCENE.instantiate()
	root.add_child(ui)
	await process_frame
	ui.formation_ui.open_editor()
	var cards := ui.get_node("%Roster")
	check(ROSTER.characters.size() == 17 and cards.get_child_count() == ROSTER.characters.size(), "Formation has a card for each of the 17 recruits")
	for index: int in [5, 6]:
		var card = cards.get_child(index)
		check(card.is_visible_in_tree() and not card.disabled and card.title.text == ROSTER.characters[index].display_name, "Extra-action recruit has a selectable named card")
	check(ui.place_character(5, 2) and ui.place_character(6, 5), "New characters can replace initial roster occupants")
	check(ui.placements.size() == 5, "Character library expansion keeps five active slots")
	ui.formation_ui.finish_editing()
	ui.start_battle()
	ui.get_node("ActionTimer").stop()
	ui.simulation.get_unit(&"ally", 2).gain_morale(50)
	ui._advance_battle(true)
	check(ui.stage.visible and ui.stage.effect == "support" and "游侠" in ui.stage.title, "Playback shows the ranger's support skill")
	ui._advance_battle(true)
	check("额外出手" in ui.stage.title and "游侠" in ui.stage.title, "Playback identifies the ranger's extra action")
	var log_text: String = ui.get_node("%BattleLog").get_parsed_text()
	check("额外出手 +1" in log_text and "额外·游侠" in log_text, "UI distinguishes utility and extra actions")
	ui.free()
	return true
