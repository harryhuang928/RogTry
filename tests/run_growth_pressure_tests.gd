extends SceneTree
## Replays seven authored targets with party snapshots from the real supply route.
## Victory is an observation, never a pass requirement or a balance certification.
const SECOND = preload("res://scripts/run/second_act_content.gd")
const THIRD = preload("res://scripts/run/third_act_content.gd")
const ROSTER = preload("res://data/characters/starter_roster.tres")
const TARGETS := [
	["first_act", "elite", "content_pierce_elite"],
	["first_act", "boss", "exam_healing_boss"],
	["first_act", "boss", "content_spirit_gate_boss"],
	["second_act", "elite", "second_silent_bastion"],
	["second_act", "boss", "second_oathbreaker"],
	["third_act", "elite", "third_lingering_choir"],
	["third_act", "boss", "third_final_nexus"],
]
var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func run() -> void:
	var input := "res://.godot/growth-20261211/adventure/headless.json"
	var output := "res://.godot/growth-20261211/pressure.json"
	var only := ""
	var map_seed := ""
	var carry_forward := false
	var swap_slots := PackedStringArray()
	var override_buffs := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--snapshots="): input = arg.trim_prefix("--snapshots=")
		if arg.begins_with("--output="): output = arg.trim_prefix("--output=")
		if arg.begins_with("--only="): only = arg.trim_prefix("--only=")
		if arg.begins_with("--map-seed="): map_seed = arg.trim_prefix("--map-seed=")
		if arg == "--carry-forward": carry_forward = true
		if arg.begins_with("--swap="): swap_slots = arg.trim_prefix("--swap=").split(",")
		if arg.begins_with("--buffs="): override_buffs = arg.trim_prefix("--buffs=").split(",")
	if not FileAccess.file_exists(input):
		push_error("Actual supply snapshots required: " + input)
		quit(1)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(input))
	var snapshots: Array = parsed if parsed is Array else parsed.get("snapshots", parsed.get("route", []))
	for sample: Dictionary in snapshots:
		if sample.has("party"):
			for key: String in ["owned", "layout", "equipment"]: sample[key] = sample.party[key]
	var acts := {"first_act": load("res://data/run/first_act.tres"), "second_act": SECOND.create_act(), "third_act": THIRD.create_act()}
	var reports: Array[Dictionary] = []
	for target: Array in TARGETS:
		if not only.is_empty() and target[2] != only: continue
		var sample := select_snapshot(snapshots, target[0], target[1])
		var carried := false
		if sample.is_empty() and carry_forward and target[0] == "third_act":
			# This is a deliberately under-supplied point fixture, not a reached act.
			# It preserves all actual second-act assets and makes no new purchases.
			sample = select_snapshot(snapshots, "second_act", "boss")
			carried = not sample.is_empty()
		if sample.is_empty():
			push_error("Missing actual supply sample for " + str(target))
			failures += 1
			continue
		var act: ActDefinition = acts[target[0]]
		var row := 16 if target[1] == "boss" else 10 if carried else int(sample.row)
		var source: EncounterDefinition
		for candidate in act.encounter_pool(StringName(target[1]), row):
			if String(candidate.id) == target[2]: source = candidate
		if source == null:
			push_error("Missing target " + str(target))
			failures += 1
			continue
		var encounter := act.scaled_encounter(source, row, StringName(target[1]))
		# Reuse the actual node's BUFF roll when it has the same role. Otherwise
		# leave it empty and identify the unbuffed point check explicitly.
		if not carried and String(sample.get("kind", "")) == target[1]:
			for id: String in sample.get("buffs", []): encounter.battle_buffs.append(StringName(id))
		if not map_seed.is_empty() and target[1] == "boss" and not sample.has("buffs"):
			var map := ActMapGenerator.generate(act, map_seed)
			encounter.battle_buffs.assign(map.get_node(map.boss_id).encounter.battle_buffs)
		if not override_buffs.is_empty():
			encounter.battle_buffs.clear()
			for id in override_buffs: encounter.battle_buffs.append(StringName(id))
		var report := simulate(act, encounter, sample)
		report["source_row"] = sample.row
		report["target_row"] = row
		report["source_act"] = sample.act
		report["supply_scope"] = "Second-act acquired assets carried unchanged; no third-act purchases and no natural third-act arrival" if carried else "Actual acquired assets from this act"
		report["source_encounter"] = sample.get("encounter", "")
		report["source_kind"] = sample.get("kind", "")
		report["act"] = target[0]
		reports.append(report)
		if swap_slots.size() == 2:
			var alternative := sample.duplicate(true)
			var layout := int_keys(sample.layout)
			var first := int(swap_slots[0])
			var second := int(swap_slots[1])
			if layout.has(first) and layout.has(second):
				var owner: int = int(layout[first])
				layout[first] = layout[second]
				layout[second] = owner
				alternative.layout = layout
				var comparison := simulate(act, encounter, alternative)
				comparison["formation_change"] = "%d <-> %d; same acquired assets" % [first, second]
				reports.append(comparison)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output).get_base_dir())
	var file := FileAccess.open(output, FileAccess.WRITE)
	file.store_string(JSON.stringify({"source": input, "scope": "Seven targeted encounters replay actual acquired assets; no win-rate requirement or player-experience claim.", "failures": failures, "battles": reports}, "\t"))
	print("GROWTH_PRESSURE: " + JSON.stringify(reports))
	print("GROWTH_PRESSURE_TESTS: %d targets, %d failures" % [reports.size(), failures])
	quit(1 if failures else 0)

func select_snapshot(snapshots: Array, act: String, kind: String) -> Dictionary:
	var chosen := {}
	var best := -1000
	for sample: Dictionary in snapshots:
		if String(sample.get("act", "")) != act: continue
		var score := int(sample.get("row", 0))
		if String(sample.get("kind", "")) == kind: score += 100
		# Elite fallback should use a middle-act party rather than post-boss assets.
		if kind == "elite" and String(sample.get("kind", "")) != "elite": score = 20 - absi(score - 10)
		if score > best:
			chosen = sample
			best = score
	return chosen

func int_keys(value: Dictionary) -> Dictionary:
	var result := {}
	for key: Variant in value: result[int(key)] = value[key]
	return result

func party(sample: Dictionary) -> Dictionary:
	var result := {}
	var owned := int_keys(sample.owned)
	var layout := int_keys(sample.layout)
	var equipment := int_keys(sample.equipment)
	var catalog := EquipmentDefinition.load_catalog()
	for slot: int in layout:
		var owner := int(layout[slot])
		var recruit := RecruitmentShop.make_recruit(ROSTER.characters[owner], owned[owner], StringName("ally:%s" % ROSTER.characters[owner].definition_id))
		if recruit == null:
			failures += 1
			return {}
		EquipmentInventory.apply_snapshot(recruit, owner, equipment, catalog)
		result[slot] = recruit
	return result

func simulate(act: ActDefinition, encounter: EncounterDefinition, sample: Dictionary) -> Dictionary:
	var sim := BattleSimulation.new()
	sim.formation = act.formation
	sim.rules = act.battle_rules
	var relics: Array[StringName] = []
	for id: String in sample.relics: relics.append(StringName(id))
	var report := {"id": String(encounter.id), "buffs": encounter.battle_buffs, "relics": relics,
		"result": "not_started", "rounds": 0, "actions": 0, "enemy_ultimates": {}, "first_enemy_ultimate_action": {}, "enemy_healing": 0,
		"seal_applied": 0, "ward_consumed": 0, "allied_ultimate_sealed": 0, "enemy_drain": 0,
		"piercing_hits": 0, "allied_damage": 0, "ally_deaths": 0, "lowest_hp_ratios": {}}
	if not sim.start(party(sample), encounter.create_party(), int(sample.get("seed", 20261211)), relics):
		failures += 1
		return report
	var steps := 0
	while sim.phase == &"running" and steps < 2000:
		sim.step()
		steps += 1
		for unit: BattleUnit in sim.units:
			if unit.team_id == &"ally":
				var id := String(unit.entity_id)
				report.lowest_hp_ratios[id] = minf(float(report.lowest_hp_ratios.get(id, 1.0)), float(unit.current_hp) / unit.get_stats().max_hp)
	if sim.phase != &"finished": failures += 1
	report.result = String(sim.result)
	report.rounds = sim.round_number
	report.actions = sim.action_number
	report["overtime"] = sim.overtime_active
	for event: Dictionary in sim.events:
		var enemy := String(event.get("owner", "")).begins_with("enemy:")
		if event.get("type") == &"keyword_effect" and enemy:
			if event.get("keyword") == &"heal": report.enemy_healing += int(event.get("actual", 0))
			if event.get("keyword") == &"spirit_seal" and event.get("applied", false): report.seal_applied += 1
			if event.get("keyword") == &"drain": report.enemy_drain += int(event.get("actual", 0))
		if event.get("type") == &"ultimate_sealed" and String(event.get("actor", "")).begins_with("ally:"): report.allied_ultimate_sealed += 1
		if event.get("type") == &"immunity_consumed" and bool(event.get("shared", false)):
			for id: String in event.get("protected", []):
				if id.begins_with("enemy:"): report.ward_consumed += 1; break
		if event.get("type") in [&"attack", &"skill"] and event.get("team") == &"enemy":
			if event.get("ultimate", false):
				var id := String(event.skill_id)
				report.enemy_ultimates[id] = int(report.enemy_ultimates.get(id, 0)) + 1
				if not report.first_enemy_ultimate_action.has(id): report.first_enemy_ultimate_action[id] = int(event.get("action", 0))
			for hit: Dictionary in event.get("targets", []):
				report.allied_damage += int(hit.hp_lost)
				if hit.resolution.get("immunity_pierce", false) and int(hit.hp_lost) > 0: report.piercing_hits += 1
	for unit: BattleUnit in sim.units:
		if unit.team_id == &"ally" and not unit.is_alive(): report.ally_deaths += 1
	return report
