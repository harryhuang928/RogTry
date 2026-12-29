extends SceneTree
## Six isolated encounters using actually purchased mid-second-act assets.
const SECOND = preload("res://scripts/run/second_act_content.gd")
const ROSTER = preload("res://data/characters/starter_roster.tres")
const INPUT := "res://../../.validation/migration-20261217/original-godot-cache/build-relics-20261214/adventure/headless.json"
const OUTPUT := "res://.godot/elite-expansion-20261214/second/"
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
	if not FileAccess.file_exists(INPUT):
		push_error("Actual purchased snapshot missing: " + INPUT)
		quit(1)
		return
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(INPUT))
	var sample: Dictionary = {}
	for row: Dictionary in data.route:
		if row.act == "second_act" and row.row == 8: sample = row
	if sample.is_empty():
		push_error("Second-act row 8 snapshot missing")
		quit(1)
		return
	var act := SECOND.create_act()
	check(act.validation_errors().is_empty(), "Chapter validates")
	check(act.elite_encounters.size() == 4, "Four formal elites")
	var reports: Array[Dictionary] = []
	for index: int in [2, 3]:
		var source := act.elite_encounters[index]
		check(source.validation_errors().is_empty(), "New encounter validates")
		check(source.battle_buffs.is_empty(), "Template does not predraw buffs")
		var base := simulate(act, source, sample, false, &"")
		var changed := simulate(act, source, sample, true, &"")
		var risk := simulate(act, source, sample, false, &"vitality" if index == 2 else &"initiative")
		reports.append_array([base, changed, risk])
		check(base.allied_damage != changed.allied_damage or base.controls != changed.controls, "Same assets formation intervention changes outcome")
		if index == 2:
			check(base.taunt_redirects.size() > 0, "Taunt actually redirects attacks")
			check(changed.group_attacks[0].action < base.group_attacks[0].action and changed.actions < base.actions, "Moving mage forward advances post-taunt group attacks and cleanup")
			check(changed.allied_damage > base.allied_damage, "Faster cleanup exposes the mage to more incoming damage")
		else:
			check(base.controls.size() > 0, "Stun actually lands")
			check(base.skips[0].actor_name != changed.skips[0].actor_name and changed.ally_deaths < base.ally_deaths, "Separating taunt tank from stun pressure preserves allies")
			check(risk.sentry_attacks[0].ultimate and risk.sentry_attacks[0].resolution.outcome == "IMMUNE", "Initiative's earlier shock is blocked by an actually owned entry ward")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var file := FileAccess.open(OUTPUT + "results.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"source": INPUT, "sample_row": 8, "party": sample.party, "relics": sample.relics, "checks": checks, "failures": failures, "battles": reports}, "\t"))
	for row: Dictionary in reports:
		print(JSON.stringify(row))
	print("SECOND_ACT_ELITE_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func int_keys(value: Dictionary) -> Dictionary:
	var result := {}
	for key: Variant in value: result[int(key)] = value[key]
	return result

func make_party(sample: Dictionary, swap_slot: int) -> Dictionary:
	var result := {}
	var owned := int_keys(sample.party.owned)
	var layout := int_keys(sample.party.layout)
	var equipment := int_keys(sample.party.equipment)
	if swap_slot > 0:
		var previous: Variant = layout[2]
		layout[2] = layout[swap_slot]
		layout[swap_slot] = previous
	var catalog := EquipmentDefinition.load_catalog()
	for slot: int in layout:
		var owner := int(layout[slot])
		var recruit := RecruitmentShop.make_recruit(ROSTER.characters[owner], owned[owner], StringName("ally:%s" % ROSTER.characters[owner].definition_id))
		EquipmentInventory.apply_snapshot(recruit, owner, equipment, catalog)
		result[slot] = recruit
	return result

func simulate(act: ActDefinition, source: EncounterDefinition, sample: Dictionary, swap: bool, buff: StringName) -> Dictionary:
	var encounter := act.scaled_encounter(source, 8, &"elite")
	if buff != &"": encounter.battle_buffs.assign([buff])
	var sim := BattleSimulation.new()
	sim.formation = act.formation
	sim.rules = act.battle_rules
	var relics: Array[StringName] = []
	for id: String in sample.relics: relics.append(StringName(id))
	var swap_slot := (6 if source.id == &"second_shield_command" else 8) if swap else 0
	check(sim.start(make_party(sample, swap_slot), encounter.create_party(), int(sample.seed), relics), "Battle starts")
	var redirects: Array[Dictionary] = []
	var steps := 0
	while sim.phase == &"running" and steps < 1500:
		var event := sim.step()
		if event.get("team") == &"ally" and sim.effects.current.get("taunted") == &"enemy:2":
			redirects.append({"action": event.action, "actor": event.actor_name, "target_count": event.target_count, "ultimate": event.ultimate})
		steps += 1
	check(sim.phase == &"finished" and not sim.overtime_active, "Battle finishes without overtime")
	var report := {"id": String(source.id), "swap_2_4": swap, "buff": String(buff), "seed": String(sample.seed), "result": String(sim.result), "rounds": sim.round_number, "actions": sim.action_number, "allied_damage": 0, "ally_deaths": 0, "controls": [], "skips": [], "taunt_redirects": redirects, "taunt_grants": 0, "group_attacks": [], "enemy_deaths": [], "stun_attempts": 0}
	var controlled_rounds := {}
	report.erase("swap_2_4")
	report.swap_slots = [2, swap_slot] if swap else []
	report.sentry_attacks = []
	for key: String in sim.effects.limits:
		if key.contains("second_sentry_stun"): report.stun_attempts += int(sim.effects.limits[key])
	check(report.stun_attempts <= 2, "No more than two stun attempts even with buffs")
	for event: Dictionary in sim.events:
		if event.get("type") == &"keyword_effect" and event.get("binding") == &"second_command_taunt": report.taunt_grants += 1
		if event.get("type") in [&"control_applied", &"control_blocked"] and event.get("owner") == &"enemy:4":
			report.controls.append(event)
			if event.type == &"control_applied":
				var key := "%s:%s" % [event.target, event.round]
				check(not controlled_rounds.has(key), "At most one stun per target per round")
				controlled_rounds[key] = true
		if event.get("type") == &"action_skipped" and String(event.get("actor", "")).begins_with("ally:"): report.skips.append(event)
		if event.get("type") == &"unit_died" and event.get("team") == &"enemy": report.enemy_deaths.append(event)
		if event.get("type") in [&"attack", &"skill"]:
			if event.get("actor") == &"enemy:4": report.sentry_attacks.append(event)
			if event.get("team") == &"ally" and event.get("target_count", 0) > 1:
				report.group_attacks.append({"action": event.action, "actor": event.actor_name, "target_count": event.target_count})
			if event.get("team") == &"enemy":
				for hit: Dictionary in event.get("targets", []): report.allied_damage += int(hit.hp_lost)
	for unit: BattleUnit in sim.units:
		if unit.team_id == &"ally" and not unit.is_alive(): report.ally_deaths += 1
	if source.id == &"second_shield_command":
		check(report.taunt_grants == 1 and redirects.size() <= 3, "Taunt granted only once and no more than three redirects")
	return report
