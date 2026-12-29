extends SceneTree
## Acquired second-act assets, reused unchanged as third-act isolated fixtures.
const THIRD = preload("res://scripts/run/third_act_content.gd")
const ROSTER = preload("res://data/characters/starter_roster.tres")
const INPUT := "res://../../.validation/migration-20261217/original-godot-cache/build-relics-20261214/adventure/headless.json"
const OUTPUT := "res://.godot/ordinary-expansion-20261217/third/"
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
		push_error("Actual acquired party snapshot required: " + INPUT)
		quit(1)
		return
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(INPUT))
	var sample: Dictionary = {}
	for row: Dictionary in data.route:
		if row.act == "second_act" and row.kind == "boss": sample = row
	if sample.is_empty():
		push_error("Second-act boss snapshot missing")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var reports: Array[Dictionary] = []
	var act := THIRD.create_act()
	check(act.validation_errors().is_empty(), "Third chapter validates")
	check(act.elite_encounters.size() == 4, "Four existing elite encounters retained")
	check(act.regular_encounters.size() == 8 and act.boss_encounters.size() == 2 and act.events.size() == 6, "Existing content counts retained")
	for index in [6, 7]:
		var source := act.regular_encounters[index]
		check(source.validation_errors().is_empty(), "New ordinary validates: " + String(source.id))
		check(source.battle_buffs.is_empty(), "No authored ordinary buff")
		var encounter := act.scaled_encounter(source, 10, &"monster")
		var baseline := simulate(act, encounter, sample, true, &"")
		var alternative := simulate(act, encounter, sample, false, &"")
		reports.append_array([baseline, alternative])
		check(baseline.applied == 1 and alternative.applied <= 1, "At most one successful application, actually demonstrated: " + String(source.id))
		check(alternative.allied_damage < baseline.allied_damage or alternative.ally_deaths < baseline.ally_deaths or alternative.blocked_healing_needed < baseline.blocked_healing_needed, "Formation offers effective intervention: " + String(source.id))
		if index == 6:
			check(baseline.armor_hits > 0, "Physical attacks actually use reduced armor")
			check(not baseline.source_actions.is_empty() and not alternative.source_actions.is_empty()
				and not baseline.source_actions[0].targets.is_empty() and not alternative.source_actions[0].targets.is_empty()
				and baseline.source_actions[0].targets[0].target == &"ally:5" and alternative.source_actions[0].targets[0].target == &"ally:2"
				and baseline.source_actions[0].targets[0].target_name == alternative.source_actions[0].targets[0].target_name,
				"The scout aims at the same guard in the middle lane of both formations")
			check(alternative.applied == 0 and alternative.source_immune_hits > baseline.source_immune_hits, "Guard immunity delays armor until source is eliminated")
		else:
			check(baseline.blocked_heals > 0 or alternative.blocked_heals > 0, "Healing is actually blocked during window")
			check(baseline.healing_block_expired and alternative.healing_block_expired, "Finite healing block expires in battle")
			check(baseline.blocked_healing_needed > 0 and alternative.blocked_healing_needed == 0, "Swap avoids a real recovery-dependent target")
			check(baseline.recovered_heals > 0 and alternative.recovered_heals > 0, "Actual recovery resumes after expiry")
			check(baseline.persisted_after_source_death and alternative.persisted_after_source_death, "Source death does not clear healing block")
			check(baseline.source_actions[0].ultimate and baseline.source_actions[0].targets.is_empty(), "First healing-block cast deals no attack damage")
			check(baseline.block_applied_before_immune, "Attack immunity remains after healing-block cast")
	var file := FileAccess.open(OUTPUT + "results.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"source": INPUT, "scope": "Actual second-act final assets carried unchanged into third-act row10 point checks. Migrated historical purchase evidence; no natural third-act arrival or balance claim. Same seed, assets and relics; only the listed position changes. Bridge puts former 5,4,2,6,8 in slots 1,4,5,6,9.", "checks": checks, "failures": failures, "battles": reports}, "\t"))
	print("THIRD_ORDINARY_REPORTS: " + OUTPUT + "results.json")
	print("THIRD_ORDINARY_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func int_keys(value: Dictionary) -> Dictionary:
	var result := {}
	for key: Variant in value: result[int(key)] = value[key]
	return result

func make_party(sample: Dictionary, swap: bool, encounter_id: StringName, swap_slot: int = 0) -> Dictionary:
	var result := {}
	var owned := int_keys(sample.party.owned)
	var layout := int_keys(sample.party.layout)
	var equipment := int_keys(sample.party.equipment)
	if swap and encounter_id == &"third_armor_scout" and swap_slot == 0:
		# The first two slots both start immune. Put the same guard outside that pair
		# while keeping them in the scout's lane.
		layout = {1:layout[5], 4:layout[4], 5:layout[2], 6:layout[6], 9:layout[8]}
	elif swap:
		var slot := swap_slot if swap_slot > 0 else 8
		var original: Variant = layout[2]
		layout[2] = layout[slot]
		layout[slot] = original
	var catalog := EquipmentDefinition.load_catalog()
	for slot: int in layout:
		var owner := int(layout[slot])
		var recruit := RecruitmentShop.make_recruit(ROSTER.characters[owner], owned[owner], StringName("ally:%s" % ROSTER.characters[owner].definition_id))
		EquipmentInventory.apply_snapshot(recruit, owner, equipment, catalog)
		result[slot] = recruit
	return result

func simulate(act: ActDefinition, source: EncounterDefinition, sample: Dictionary, swap: bool, buff: StringName, swap_slot: int = 0) -> Dictionary:
	var encounter := source.duplicate(true) as EncounterDefinition
	if buff != &"": encounter.battle_buffs.assign([buff])
	var sim := BattleSimulation.new()
	var bridge := swap and encounter.id == &"third_armor_scout" and swap_slot == 0
	sim.formation = act.formation.with_pattern("斜桥阵") if bridge else act.formation
	sim.rules = act.battle_rules
	var relics: Array[StringName] = []
	for id: String in sample.relics: relics.append(StringName(id))
	check(sim.start(make_party(sample, swap, encounter.id, swap_slot), encounter.create_party(), int(sample.seed), relics), "Starts " + String(encounter.id))
	var steps := 0
	var change := "bridge-guard-5" if bridge else "2/8" if swap else "none"
	var report := {"id": String(encounter.id), "pattern": sim.formation.display_name, "swap": change, "buff": String(buff), "result": "", "rounds": 0, "actions": 0, "allied_damage": 0, "ally_deaths": 0, "applied": 0, "buff_hits": 0, "armor_hits": 0, "source_immune_hits": 0, "blocked_heals": 0, "block_applied_before_immune": false, "blocked_healing_needed": 0, "persisted_after_source_death": false, "recovered_heals": 0, "healing_block_expired": false, "healing_blocked_steps": 0, "armor_steps": 0, "damage_by_name": {}, "status_events": [], "source_actions": [], "heals": []}
	var previously_blocked := {}
	var processed := 0
	if swap_slot > 0: report.swap = "2/%d" % swap_slot
	while sim.phase == &"running" and steps < 1500:
		sim.step()
		steps += 1
		for event: Dictionary in sim.events.slice(processed):
			if event.get("type") == &"keyword_effect" and event.get("keyword") == &"heal" and event.get("actual", -1) == 0:
				var healed := sim._find_entity(event.target)
				if healed != null and healed.is_healing_blocked:
					report.blocked_healing_needed += mini(int(event.get("requested", 0)), healed.get_stats().max_hp - healed.current_hp)
		processed = sim.events.size()
		var source_unit := sim._find_entity(&"enemy:2")
		for unit: BattleUnit in sim.units:
			if unit.team_id != &"ally" or not unit.is_alive(): continue
			if sim.effects.state(unit).has("armor_down"): report.armor_steps += 1
			if source_unit != null and not source_unit.is_alive() and (unit.is_healing_blocked or sim.effects.state(unit).has("armor_down")): report.persisted_after_source_death = true
			if unit.is_healing_blocked:
				report.healing_blocked_steps += 1
				previously_blocked[unit.entity_id] = true
			elif previously_blocked.has(unit.entity_id): report.healing_block_expired = true
	check(sim.phase == &"finished" and not sim.overtime_active, "Normal finish: " + String(encounter.id))
	report.result = String(sim.result)
	report.rounds = sim.round_number
	report.actions = sim.action_number
	var source_id: StringName = &"enemy:2"
	var active_armor := {}
	var active_block := {}
	var immune_actions: Array[int] = []
	for event: Dictionary in sim.events:
		if event.get("type") == &"keyword_effect" and event.get("owner") == source_id and event.get("keyword") in [&"armor_down", &"healing_block"]:
			report.status_events.append(event)
			if event.get("applied", false):
				report.applied += 1
				if event.keyword == &"armor_down": active_armor[event.target] = event.round + 1
				else: active_block[event.target] = event.round + 1
		if event.get("type") == &"keyword_effect" and event.get("keyword") == &"heal":
			report.heals.append(event)
			if active_block.get(event.target, 0) >= int(event.round) and event.actual == 0 and event.requested > 0: report.blocked_heals += 1
			if active_block.get(event.target, 0) > 0 and active_block.get(event.target, 0) < int(event.round) and event.actual > 0: report.recovered_heals += 1
		if event.get("type") == &"relic_triggered" and event.get("relic_id") == &"guard_clasp":
			report.heals.append(event)
			if active_block.get(event.entity, 0) > 0 and active_block[event.entity] < int(event.round) and int(event.get("amount", 0)) > 0: report.recovered_heals += 1
		if event.get("type") == &"immunity_consumed":
			for protected: StringName in event.get("protected", []):
				if active_block.get(protected, 0) >= int(event.round): report.block_applied_before_immune = true
		if event.get("type") not in [&"attack", &"skill"] or event.get("team") != &"enemy": continue
		if event.actor == source_id: report.source_actions.append({"action": event.action, "round": event.round, "ultimate": event.ultimate, "targets": event.targets})
		for hit: Dictionary in event.get("targets", []):
			if event.actor == source_id and hit.resolution.outcome == &"IMMUNE":
				report.source_immune_hits += 1
				immune_actions.append(int(event.action))
			report.allied_damage += int(hit.hp_lost)
			var name := String(hit.get("target_name", "unknown"))
			report.damage_by_name[name] = int(report.damage_by_name.get(name, 0)) + int(hit.hp_lost)
			if hit.resolution.get("encounter_multiplier", 1.0) == 1.5: report.buff_hits += 1
			if active_armor.get(hit.target, 0) >= int(event.round) and hit.resolution.has("defense"):
				var target := sim._find_entity(hit.target)
				if is_equal_approx(float(hit.resolution.defense), target.get_stats().physical_defense * 0.8): report.armor_hits += 1
	for unit: BattleUnit in sim.units:
		if unit.team_id == &"ally" and not unit.is_alive(): report.ally_deaths += 1
	if encounter.id == &"third_armor_scout":
		for event: Dictionary in report.status_events:
			check(int(event.action) not in immune_actions, "Immune hit cannot apply armor reduction")
	var events_file := FileAccess.open(OUTPUT + "%s-%s-%s.json" % [encounter.id, String(report.swap).replace("/", "-"), "none" if buff == &"" else buff], FileAccess.WRITE)
	events_file.store_string(JSON.stringify(sim.events, "\t"))
	return report
