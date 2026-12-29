extends SceneTree

const AMY := preload("res://data/characters/amy.tres")
const MAGE := preload("res://data/characters/mage.tres")
const GUARD := preload("res://data/characters/guard.tres")
const FORMATION := preload("res://data/battle/block_formation.tres")
const RULES := preload("res://data/battle/prototype_battle_rules.tres")
const RANGER := preload("res://data/characters/ranger.tres")
const MUSICIAN := preload("res://data/characters/musician.tres")
const SCENE := preload("res://scenes/battle/minimal_battle.tscn")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	var cases: Array[StringName] = [
		&"test_definition", &"test_fixed_magic", &"test_team_limit",
		&"test_model_isolation", &"test_action_gains", &"test_extra_and_overflow",
		&"test_death_gains", &"test_overtime_gains", &"test_dead_medium",
		&"test_transform_before_extra", &"test_repeat_and_preserved_state",
		&"test_skip_miss_and_support", &"test_battle_end_and_restart", &"test_reproducibility",
		&"test_status_cleansing", &"test_controlled_extra", &"test_first_death_only",
		&"test_last_unit_spirit", &"test_terminal_spirit_restoration",
	]
	for case: StringName in cases:
		if call(case) != true:
			_failures += 1
			push_error("%s did not complete" % case)
	if await test_scene() != true:
		_failures += 1
		push_error("Spirit scene test did not complete")
	print("SPIRIT_TESTS: %d cases, %d checks, %d failures" % [cases.size() + 1, _checks, _failures])
	quit(1 if _failures > 0 else 0)


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(message)


func test_definition() -> bool:
	check(AMY.validation_errors().is_empty(), "Amy resource validates")
	check(AMY.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM and AMY.profession_name() == "通灵师", "Amy has new profession")
	for field: StringName in UnitStats.NUMERIC_FIELDS + UnitStats.RATE_FIELDS:
		check(AMY.base_stats.get(field) == MAGE.base_stats.get(field), "Amy matches mage stat: %s" % field)
	check(AMY.basic_skill == MAGE.basic_skill and AMY.entry_passives == MAGE.entry_passives, "Amy inherits shared basic and entry passive")
	var invalid := AMY.duplicate(true) as CharacterDefinition
	invalid.spirit_basic_skill = null
	check(not invalid.validation_errors().is_empty(), "Missing spirit skill is rejected")
	invalid = AMY.duplicate(true) as CharacterDefinition
	invalid.spirit_threshold = 0
	check(not invalid.validation_errors().is_empty(), "Invalid spirit threshold is rejected")
	return true


func test_fixed_magic() -> bool:
	var stats := AMY.base_stats.copy()
	stats.physical_attack = 100000
	stats.magic_attack = 5500
	for skill: AttackSkillDefinition in [AMY.ultimate_skill, AMY.spirit_basic_skill, AMY.spirit_ultimate_skill]:
		var payload := skill.copy().prepare(stats)
		check(payload.scaling_stat == &"magic_attack" and payload.damage_type == AttackPayload.DamageType.MAGIC, "Amy special skills always scale with magic")
		check(payload.base_power == 5500 * skill.multiplier, "Fixed magic multiplier preserves fractional power")
	check(AMY.ultimate_skill.multiplier == 1.0 and AMY.spirit_basic_skill.multiplier == 1.0 and AMY.spirit_ultimate_skill.multiplier == 1.5, "Confirmed magic multipliers")
	check(AMY.basic_skill.prepare(stats).scaling_stat == &"physical_attack", "Ordinary Amy basic still uses default higher attack")
	check(AMY.ultimate_skill.extra_action_target == AttackPayload.ExtraActionTarget.SELF and AMY.spirit_ultimate_skill.extra_action_target == AttackPayload.ExtraActionTarget.SELF, "Both ultimates grant self extra")
	check(AMY.spirit_basic_skill.extra_action_target == AttackPayload.ExtraActionTarget.NONE, "Spirit basic grants no extra")
	return true


func test_team_limit() -> bool:
	var sim := BattleSimulation.new()
	sim.formation = FORMATION
	sim.rules = RULES
	var a := RunUnit.create(AMY, &"amy_a")
	var b := RunUnit.create(AMY, &"amy_b")
	var guard := RunUnit.create(GUARD, &"guard")
	check(not sim.start({2: a, 5: b}, {2: guard}, 3) and sim.units.is_empty(), "Two allied spirit media are rejected atomically")
	check(not sim.start({2: guard}, {2: a, 5: b}, 3) and sim.units.is_empty(), "Two enemy spirit media are rejected atomically")
	check(sim.start({2: a}, {2: b}, 3), "Each opposing side can field one spirit medium")
	var encounter := EncounterDefinition.new()
	encounter.id = &"two_spirit_media"
	encounter.display_name = "Invalid encounter"
	encounter.enemy_slots = [2, 5]
	encounter.enemy_characters = [AMY, AMY]
	check(not encounter.validation_errors().is_empty(), "Authored enemy encounter rejects multiple spirit media")
	return true


func recruit(definition: CharacterDefinition, team: StringName, slot: int) -> RunUnit:
	var copy := definition.duplicate(true) as CharacterDefinition
	copy.base_stats = definition.base_stats.copy()
	copy.base_stats.max_hp = 1000000
	copy.base_stats.speed = 10000 if team == &"ally" else 100
	copy.base_stats.hit_rate = 1.0
	copy.base_stats.critical_rate = 0.0
	copy.base_stats.block_rate = 0.0
	copy.base_stats.evasion_rate = 0.0
	copy.entry_passives = []
	copy.hero_skill = null
	return RunUnit.create(copy, StringName("%s_%d" % [team, slot]))


func battle(ally: Dictionary = {2: AMY}, enemy: Dictionary = {2: GUARD}) -> BattleSimulation:
	var sim := BattleSimulation.new()
	sim.formation = FORMATION.duplicate(true) as FormationDefinition
	sim.rules = RULES.duplicate(true) as BattleRules
	var parties: Array[Dictionary] = []
	for team: StringName in [&"ally", &"enemy"]:
		var layout: Dictionary = ally if team == &"ally" else enemy
		var party: Dictionary = {}
		for slot: int in layout:
			party[slot] = recruit(layout[slot], team, slot)
		parties.append(party)
	check(sim.start(parties[0], parties[1], 20261103), "Spirit scenario starts")
	return sim


func events_of(sim: BattleSimulation, kind: StringName) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for event: Dictionary in sim.events:
		if event.type == kind:
			found.append(event)
	return found


func test_model_isolation() -> bool:
	var definition := AMY.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as CharacterDefinition
	var run := RunUnit.create(definition, &"snapshot")
	definition.spirit_basic_skill.multiplier = 99.0
	definition.spirit_display_name = "changed"
	var returned := run.get_spirit_basic_skill()
	returned.multiplier = 88.0
	var fighter := BattleUnit.create_from_run(run, &"battle", &"ally", &"2")
	var party: Array[BattleUnit] = [fighter]
	check(BattleEntrySetup.apply(party), "Amy entry setup succeeds")
	fighter.apply_damage(3500)
	var morale := fighter.current_morale
	fighter.gain_spirit_souls(10)
	check(fighter.trigger_spirit() and fighter.display_name == "通灵艾米", "Spirit configuration is snapshotted")
	check(fighter.prepare_basic_attack().base_power == 16500, "Spirit skill snapshots are defensive")
	check(fighter.current_hp == 20000 and fighter.current_morale == morale and fighter.get_stats().magic_attack == 16500, "Transformation restores full HP while preserving morale and entry modifier")
	check(run.display_name == "艾米" and run.get_basic_skill().multiplier == 0.5, "Transformation does not mutate run unit")
	check(AMY.spirit_basic_skill.multiplier == 1.0, "Authored resource remains isolated")
	return true


func test_action_gains() -> bool:
	var sim := battle({2: AMY, 5: GUARD}, {2: AMY})
	var ally := sim.get_unit(&"ally", 2)
	var enemy := sim.get_unit(&"enemy", 2)
	sim.step()
	check(ally.spirit_souls == 1 and enemy.spirit_souls == 0, "Own ordinary action grants one only to own medium")
	sim.step()
	check(ally.spirit_souls == 1 and enemy.spirit_souls == 1, "Opposing souls are independent")
	sim.step()
	check(ally.spirit_souls == 2, "Ally ordinary action grants one")
	check(events_of(sim, &"spirit_souls_gained").size() == 3, "Each eligible action creates one soul gain record")
	return true


func test_extra_and_overflow() -> bool:
	var sim := battle({2: RANGER, 5: AMY})
	var amy := sim.get_unit(&"ally", 5)
	amy.gain_spirit_souls(8)
	sim.get_unit(&"ally", 2).gain_morale(50)
	var normal := sim.step()
	check(normal.type == &"skill" and amy.spirit_souls == 9 and not amy.is_spirit_form, "Ranger utility normal gives one soul")
	var extra := sim.step()
	check(extra.source == &"extra" and amy.spirit_souls == 1 and amy.is_spirit_form, "Extra gives two; consumes ten and retains overflow")
	var gains := events_of(sim, &"spirit_souls_gained")
	check(gains[-1].amount == 2 and gains[-1].souls_before == 9 and gains[-1].souls_after == 11, "Soul trace preserves full extra-action gain")
	var transforms := events_of(sim, &"spirit_transformed")
	check(transforms.size() == 1 and transforms[0].souls_after == 1 and transforms[0].cause_action == 2, "Threshold transforms at completed extra action")
	return true


func test_death_gains() -> bool:
	var sim := battle({2: GUARD, 5: AMY})
	var amy := sim.get_unit(&"ally", 5)
	var front := sim.get_unit(&"ally", 2)
	sim.step()
	front.apply_damage(front.current_hp - 1)
	sim.step()
	check(not front.is_alive() and amy.spirit_souls == 2, "Ally death grants one independently of its earlier action")
	check(events_of(sim, &"unit_died").size() == 1, "Death is recorded once")
	sim.step()
	check(amy.spirit_souls == 3 and events_of(sim, &"unit_died").size() == 1, "Dead ally is not repeatedly counted")
	var external := battle({2: GUARD, 5: AMY})
	external.get_unit(&"ally", 2).apply_damage(1000000)
	external.step()
	check(external.get_unit(&"ally", 5).spirit_souls == 2, "Direct between-step death is reconciled once, plus current Amy action")
	return true


func test_overtime_gains() -> bool:
	var sim := battle({2: GUARD, 5: AMY})
	sim.rules.max_actions = 1
	var front := sim.get_unit(&"ally", 2)
	var amy := sim.get_unit(&"ally", 5)
	sim.step()
	sim.step()
	sim.step()
	front.apply_damage(front.current_hp - 1)
	var final_action := sim.step()
	check(final_action.actor == &"ally:2" and final_action.direct_hp_lost == 1, "Ordinary ally dies from overtime after acting")
	check(amy.spirit_souls == 4, "Same action contributes one action soul and one death soul")
	var gains := events_of(sim, &"spirit_souls_gained")
	check(gains[-1].cause_action == final_action.action and gains[-2].cause_action == final_action.action, "Both gains have the same completed-action cause")
	return true


func test_dead_medium() -> bool:
	var sim := battle({2: AMY, 5: GUARD})
	var amy := sim.get_unit(&"ally", 2)
	sim.step()
	amy.apply_damage(amy.current_hp - 1)
	sim.step()
	check(not amy.is_alive() and amy.spirit_souls == 2, "Dead Amy receives its first death soul")
	sim.step()
	check(amy.spirit_souls == 3, "Dead Amy keeps collecting ally action souls")
	amy.gain_spirit_souls(6)
	sim.step()
	check(amy.is_alive() and amy.is_spirit_form and amy.current_hp == 1000000, "Ally action can trigger dead Amy full restoration")
	check(sim.step().extra_kind == &"spirit", "Revived Amy immediately acts through spirit source")
	var overtime := battle({2: AMY, 5: GUARD})
	overtime.rules.max_actions = 1
	overtime.step()
	overtime.step()
	overtime.step()
	var doomed := overtime.get_unit(&"ally", 2)
	doomed.gain_spirit_souls(8)
	doomed.apply_damage(doomed.current_hp - 1)
	var death := overtime.step()
	check(death.actor_hp_after_cost == 0 and doomed.is_spirit_form and doomed.current_hp == 1000000,
		"Overtime death resolves first, then spirit restores Amy before victory")
	return true


func test_transform_before_extra() -> bool:
	var sim := battle()
	var amy := sim.get_unit(&"ally", 2)
	amy.gain_spirit_souls(9)
	amy.gain_morale(50)
	var ultimate := sim.step()
	check(ultimate.skill_id == &"amy_ultimate" and ultimate.resolution.base_power == 15000 and ultimate.hp_lost == 13000, "Threshold-causing ordinary ultimate retains original magic multiplier")
	check(ultimate.extra_granted and amy.is_spirit_form and amy.spirit_souls == 0, "Transformation completes before queued extra action")
	var extra := sim.step()
	check(extra.extra_kind == &"spirit" and extra.skill_id == &"spirit_amy_basic" and extra.resolution.base_power == 15000 and extra.hp_lost == 13000, "Independent spirit action takes priority and uses new basic")
	check(amy.spirit_souls == 2 and amy.current_morale == 25, "Spirit form keeps collecting extra souls and normal basic morale")
	var skill_extra := sim.step()
	check(skill_extra.extra_kind == &"skill" and skill_extra.actor == &"ally:2" and amy.spirit_souls == 4,
		"Original ultimate extra remains separate from spirit action")
	check(extra.grant_id != skill_extra.grant_id and extra.root_action == 1 and skill_extra.root_action == 1,
		"Spirit and skill extras have distinct grants with same root action")
	check(sim.step().actor == &"enemy:2", "Amy extra resumes normal side rotation")
	amy.gain_morale(100)
	var spirit_ultimate := sim.step()
	check(spirit_ultimate.skill_id == &"spirit_amy_ultimate" and spirit_ultimate.resolution.base_power == 22500 and spirit_ultimate.hp_lost == 20500 and spirit_ultimate.extra_granted, "Spirit ultimate deals 150 percent magic damage and grants extra")
	return true


func test_repeat_and_preserved_state() -> bool:
	var sim := battle({2: RANGER, 5: AMY})
	var amy := sim.get_unit(&"ally", 5)
	amy.gain_spirit_souls(8)
	sim.get_unit(&"ally", 2).gain_morale(50)
	sim.step()
	sim.step()
	check(amy.spirit_transform_count == 1 and amy.spirit_souls == 1, "First transformation leaves overflow")
	check(sim.step().extra_kind == &"spirit" and amy.spirit_souls == 3, "First spirit action collects two more souls")
	sim.step()
	amy.gain_spirit_souls(6)
	amy.apply_damage(12300)
	var cast := sim.step()
	check(amy.spirit_transform_count == 2 and amy.spirit_souls == 0 and amy.display_name == "通灵艾米", "Next ten souls trigger again without reverting form")
	check(amy.current_hp == 1000000 and amy.current_morale == cast.actor_morale_after and amy.prepare_basic_attack().base_power == 15000, "Repeated transformation restores HP without adding morale or stacking multiplier")
	check(cast.source == &"normal" and cast.round == 1, "Previously pulled actions never consume Amy normal opportunity")
	check(sim.step().extra_kind == &"spirit", "Every repeat activation grants a new immediate action")
	return true


func test_skip_miss_and_support() -> bool:
	var skipped := battle()
	skipped.skip_normal_once(&"ally:2")
	check(skipped.step().type == &"action_skipped" and skipped.get_unit(&"ally", 2).spirit_souls == 0, "Controlled skip is not an action and grants no soul")
	var missed := battle()
	var modifier := StatModifier.new()
	modifier.modifier_id = &"zero_hit"
	modifier.source_id = &"test"
	modifier.stat = &"hit_rate"
	modifier.amount = -1.0
	missed.get_unit(&"ally", 2).add_temporary_modifier(modifier)
	check(missed.step().resolution.outcome == &"MISS" and missed.get_unit(&"ally", 2).spirit_souls == 1, "Miss still counts as an action")
	var support := battle({2: MUSICIAN, 5: AMY})
	support.get_unit(&"ally", 2).gain_morale(50)
	check(not support.step().extra_granted and support.get_unit(&"ally", 5).spirit_souls == 1, "Completed utility without recipient grants one action soul")
	return true


func test_battle_end_and_restart() -> bool:
	var sim := battle()
	var amy := sim.get_unit(&"ally", 2)
	amy.gain_spirit_souls(9)
	amy.gain_morale(50)
	sim.step()
	sim.get_unit(&"enemy", 2).apply_damage(999900)
	sim.step()
	check(sim.phase == &"finished" and not amy.is_spirit_form and amy.display_name == "艾米" and amy.spirit_souls == 0 and amy.spirit_transform_count == 0, "Battle end resets form and soul state")
	check(events_of(sim, &"spirit_transformed").size() == 1 and events_of(sim, &"spirit_state_reset").size() == 1, "Battle log preserves transformation history after reset")
	check(sim.step().is_empty(), "Finished battle grants no more souls")
	check(sim.start({2: recruit(AMY, &"ally", 2)}, {2: recruit(GUARD, &"enemy", 2)}, 4), "Spirit simulation can restart")
	var fresh := sim.get_unit(&"ally", 2)
	check(fresh.spirit_souls == 0 and not fresh.is_spirit_form and fresh.current_morale == 50 and fresh.current_hp == 1000000, "New battle initializes fresh ordinary Amy")
	return true


func test_reproducibility() -> bool:
	var a := battle({2: RANGER, 5: AMY}, {2: GUARD, 5: AMY})
	var b := battle({2: RANGER, 5: AMY}, {2: GUARD, 5: AMY})
	check(a.run_to_end() == b.run_to_end() and a.events == b.events, "Spirit battle preserves seeded reproducibility")
	check(not events_of(a, &"spirit_transformed").is_empty(), "Full battle exercises natural transformations")
	check(a.action_number < 500, "Extra-action spirit battle terminates under overtime rules")
	return true


func test_scene() -> bool:
	var ui := SCENE.instantiate()
	root.add_child(ui)
	await process_frame
	ui.formation_ui.open_editor()
	var cards := ui.get_node("%Roster")
	var card = cards.get_child(7)
	check(cards.get_child_count() == ui.roster.characters.size() and card.is_visible_in_tree() and not card.disabled and card.title.text == "艾米", "Amy remains selectable as eighth character")
	card.pressed.emit()
	check(ui.selected_character == 7 and ui.formation_ui.inspect_popup.visible and "通灵" in ui.formation_ui.inspect_body.get_parsed_text(), "Amy's card opens the spirit rules")
	check(ui.place_character(7, 2), "Amy can enter formation")
	ui.formation_ui.finish_editing()
	ui.start_battle()
	ui.get_node("ActionTimer").stop()
	var amy: BattleUnit = ui.simulation.get_unit(&"ally", 2)
	amy.gain_spirit_souls(9)
	amy.gain_morale(50)
	var stage = ui.stage
	stage.paused = true
	ui._advance_battle(true)
	check(stage.is_visible_in_tree() and stage.transforms.has(amy.entity_id) and stage.transforms[amy.entity_id].transform_count == 1, "Playback records Amy's first transformation")
	stage.time = stage.length
	var frame: Dictionary = stage.inspection_frame(amy.entity_id)
	check(frame.name == "通灵艾米" and frame.spirit and frame.souls == 0 and frame.threshold == 10, "Post-transformation frame has the spirit name and empty soul gauge")
	check("第1次" in ui.get_node("%BattleLog").get_parsed_text() and "额外出手 +1" in ui.get_node("%BattleLog").get_parsed_text(), "Log shows spirit activation and damaging ultimate extra grant")
	ui._advance_battle(true)
	stage.time = stage.length
	frame = stage.inspection_frame(amy.entity_id)
	check("通灵追击" in stage.title and frame.souls == 2 and frame.threshold == 10, "Immediate spirit action refills two soul segments")
	var motion := InputEventMouseMotion.new()
	motion.position = stage.global_position + stage.origin + stage._pos(frame) * stage.view_scale
	motion.global_position = motion.position
	root.push_input(motion, true)
	await create_timer(0.36).timeout
	var guide = ui.get_node("FieldGuide")
	check(guide.card.visible and guide.source == stage and guide.heading.text == "通灵艾米" and "积魂 2 / 10" in guide.body.get_parsed_text(), "Live fighter hover displays the transformed name and updated soul gauge")
	check("立刻出手 +1" in ui.get_node("%BattleLog").get_parsed_text() and "通灵·通灵艾米" in ui.get_node("%BattleLog").get_parsed_text(), "UI distinguishes spirit action from skill extra")
	ui.free()
	var limited := SCENE.instantiate()
	var roster := CharacterRoster.new()
	var alternate := AMY.duplicate(true) as CharacterDefinition
	alternate.definition_id = &"alternate_medium"
	roster.characters = [GUARD, AMY, alternate]
	limited.roster = roster
	limited.placements = {2: 1, 5: 0}
	limited.enemy_placements = {2: 0}
	root.add_child(limited)
	await process_frame
	var before: Dictionary = limited.placements.duplicate()
	check(not limited.place_character(2, 4) and limited.placements == before, "UI rejects a second distinct spirit medium without changing formation")
	check(limited.place_character(1, 5), "Existing medium can move and swap normally")
	check(limited.place_character(2, 5), "One medium can replace the current medium")
	limited.free()
	return true


func test_status_cleansing() -> bool:
	var sim := battle({2: GUARD, 5: AMY})
	var amy := sim.get_unit(&"ally", 5)
	amy.add_status(BattleUnit.StatusEffect.CONTROL, &"stun_a")
	amy.add_status(BattleUnit.StatusEffect.CONTROL, &"stun_b")
	amy.add_status(BattleUnit.StatusEffect.HEALING_BLOCKED, &"seal_a")
	amy.add_status(BattleUnit.StatusEffect.HEALING_BLOCKED, &"seal_b")
	amy.apply_damage(50000)
	check(amy.heal(10000) == 0 and amy.current_hp == 950000, "Healing block actually prevents ordinary healing")
	check(amy.remove_status(BattleUnit.StatusEffect.CONTROL, &"stun_a") and amy.is_controlled,
		"Removing one status source preserves other control sources")
	sim.skip_normal_once(amy.entity_id)
	var modifier := StatModifier.new()
	modifier.modifier_id = &"retained_debuff"
	modifier.source_id = &"debuff"
	modifier.stat = &"magic_attack"
	modifier.amount = -500
	amy.add_temporary_modifier(modifier)
	amy.gain_spirit_souls(9)
	sim.step()
	check(not amy.is_controlled and not amy.is_healing_blocked and amy.current_hp == 1000000,
		"Spirit removes all control and healing block sources before restoring full HP")
	check(amy.get_stats().magic_attack == 14500 and amy.current_morale == 50,
		"Spirit does not remove unrelated modifiers or refill morale")
	var spirit := sim.step()
	check(spirit.actor == amy.entity_id and spirit.extra_kind == &"spirit" and spirit.skill_id == &"spirit_amy_basic",
		"Cleansed Amy immediately acts even though her normal slot has not arrived")
	sim.step()
	check(sim.step().actor == amy.entity_id, "Spirit action preserves normal opportunity and clears pending legacy control")
	check(amy.heal(1) == 0, "Healing at full HP cannot overflow")
	amy.apply_damage(1000)
	check(amy.heal(1000) == 1000, "Ordinary healing works after healing block is removed")
	return true


func test_controlled_extra() -> bool:
	var sim := battle({2: RANGER, 5: AMY})
	var ranger := sim.get_unit(&"ally", 2)
	ranger.gain_morale(50)
	sim.step()
	ranger.add_status(BattleUnit.StatusEffect.CONTROL, &"stun")
	var skipped := sim.step()
	check(skipped.type == &"action_skipped" and skipped.source == &"extra" and not skipped.consumes_normal,
		"Control blocks queued extra actions without consuming another normal opportunity")
	check(sim.action_number == 1 and sim.get_unit(&"ally", 5).spirit_souls == 1,
		"Controlled extra grants no soul and counts no completed skill")
	check(sim.step().actor == &"enemy:2", "Controlled extra resumes saved normal side")
	return true


func test_first_death_only() -> bool:
	var sim := battle({2: AMY, 5: GUARD})
	var amy := sim.get_unit(&"ally", 2)
	amy.gain_spirit_souls(9)
	amy.apply_damage(1000000)
	var revived_action := sim.step()
	check(revived_action.extra_kind == &"spirit" and amy.death_count == 1 and amy.spirit_souls == 2,
		"First death soul can activate restoration and its immediate action")
	amy.apply_damage(1000000)
	var ally_action := sim.step()
	check(ally_action.actor == &"ally:5" and amy.death_count == 2 and amy.spirit_souls == 3,
		"Second death is recorded but grants no second death soul; ally action still grants one")
	var deaths := events_of(sim, &"unit_died")
	var gains := events_of(sim, &"spirit_souls_gained")
	var death_gains := 0
	for gain: Dictionary in gains:
		if gain.reason == &"first_death":
			death_gains += 1
	check(deaths.size() == 2 and deaths[1].death_count == 2 and death_gains == 1,
		"Death lifecycle records and first-death soul ledger are independent")
	return true


func test_last_unit_spirit() -> bool:
	var sim := battle()
	var amy := sim.get_unit(&"ally", 2)
	amy.gain_spirit_souls(9)
	amy.apply_damage(1000000)
	var action := sim.step()
	check(sim.phase == &"running" and action.extra_kind == &"spirit" and amy.is_alive(),
		"Last ally reaching ten on first death restores and acts before defeat is declared")
	var insufficient := battle()
	var dead := insufficient.get_unit(&"ally", 2)
	dead.gain_spirit_souls(8)
	dead.apply_damage(1000000)
	check(insufficient.step().is_empty() and insufficient.result == &"enemy",
		"Last ally below threshold cannot keep finished battle alive")
	return true


func test_terminal_spirit_restoration() -> bool:
	var sim := battle()
	var amy := sim.get_unit(&"ally", 2)
	amy.gain_spirit_souls(9)
	amy.apply_damage(999900)
	sim.get_unit(&"enemy", 2).apply_damage(999900)
	sim.overtime_active = true
	var last := sim.step()
	check(last.actor_hp_after_cost == 0 and sim.result == &"ally" and amy.current_hp == 1000000,
		"Spirit restores last actor after overtime death before checking both teams for victory")
	check(events_of(sim, &"spirit_transformed").size() == 1 and events_of(sim, &"extra_action_granted").is_empty(),
		"Finished battle records activation but grants no unexecutable spirit action")
	check(not amy.is_spirit_form and amy.spirit_souls == 0, "Terminal restoration still resets spirit form and resource")
	check(sim.start({2: recruit(AMY, &"ally", 2)}, {2: recruit(GUARD, &"enemy", 2)}, 4), "Restoration battle can restart")
	amy = sim.get_unit(&"ally", 2)
	amy.gain_spirit_souls(9)
	amy.apply_damage(1000000)
	check(sim.step().extra_kind == &"spirit" and amy.is_alive(), "New battle clears first-death soul ledger")
	return true
