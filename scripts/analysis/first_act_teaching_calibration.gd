extends RefCounted
## Isolated HP-only counterfactuals. Never saves production Resources.
const E2 = preload("res://scripts/analysis/equipment_counterplay_report.gd")
const E1 = preload("res://scripts/analysis/equipment_value_report.gd")
const FACTORY = preload("res://scripts/run/first_act_enemy_candidates.gd")
const CALIBRATED_ACT = preload("res://scripts/analysis/fixtures/first_act_teaching_20261203.tres")
const INPUT := "res://.godot/milestone-20261202/pacing-integration/integrated.json"
const INPUT_SHA256 := "99067a115f644ab70ff88f45eea4573007dec8940c9816905fa2b22decaa6394"
const ALLOWED_HISTORICAL_DIFFERENCES := [
	"res://scripts/run/act_definition.gd", "res://data/run/first_act.tres",
	# Authorized P2 archive/comparison tooling; no battle execution rule changes.
	"res://scripts/analysis/first_act_strategy_report.gd",
	"res://scripts/analysis/first_act_integration_report.gd",
	"res://tests/run_first_act_strategy_tests.gd",
	# Explicit 2026-12-04 additions. Exact no-BUFF historical battle traces below
	# remain the acceptance gate; do not reconstruct old maps from the new pool.
	"res://scripts/battle/battle_simulation.gd", "res://scripts/battle/damage_resolver.gd",
	"res://scripts/battle/minimal_battle.gd", "res://scripts/run/act_map_generator.gd",
	"res://scripts/run/encounter_definition.gd", "res://scripts/run/map_node.gd",
	"res://scripts/run/public_threat_info.gd", "res://scripts/run/run_flow_state.gd",
	"res://scripts/units/battle_unit.gd", "res://scripts/units/run_unit.gd",
]
const OUT := "res://.godot/milestone-20261204/teaching-regression/"
const FACTORS := [1.0, 1.5, 2.0, 3.0]
var restorer = E2.new()
var helper = E1.new()
var errors: Array[String] = []
var checks := 0
var historical_act: ActDefinition
var official_replays: Array = []

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok: errors.append(message)

func fingerprints(paths: Dictionary) -> Dictionary:
	var result := {}
	for path: String in paths: result[path] = FileAccess.get_sha256(path)
	return result

func party_signature(encounter: EncounterDefinition) -> Dictionary:
	var result := {}
	var party := encounter.create_party()
	for slot: int in party:
		result[slot] = {"stats":helper.stats(party[slot]), "build":party[slot].describe_build()}
	return result

func clone_hp(encounter: EncounterDefinition, factor: float) -> EncounterDefinition:
	var before := party_signature(encounter)
	var result := encounter.duplicate(true) as EncounterDefinition
	var mechanism_index := result.enemy_slots.find(5)
	check(mechanism_index >= 0, "Mechanism slot exists")
	if mechanism_index < 0: return result
	check(String(result.enemy_characters[mechanism_index].definition_id).ends_with("_mechanism"), "Only mechanism HP changes")
	result.enemy_characters[mechanism_index].base_stats.max_hp = roundi(result.enemy_characters[mechanism_index].base_stats.max_hp * factor)
	var after := party_signature(result)
	for slot: int in before:
		for field: String in before[slot].stats:
			var expected: float = float(before[slot].stats[field])
			if slot == 5 and field == "max_hp":
				# Scale authored HP, then apply the unchanged chapter modifier once.
				# Do not multiply already-floored effective HP: row 12 yields 27599.
				expected = floori(float(result.enemy_characters[mechanism_index].base_stats.max_hp) * (1.0 + (result.hp_multiplier - 1.0)))
			check(float(after[slot].stats[field]) == expected, "HP-only invariant %s/%s/x%s" % [slot,field,factor])
		check(after[slot].build == before[slot].build, "Skills unchanged %s" % slot)
	check(party_signature(encounter) == before, "Source encounter not mutated")
	return result

func replay(ally: Dictionary, encounter: EncounterDefinition, seed_value: int) -> Dictionary:
	var sim: BattleSimulation = helper.fight(ally,encounter.create_party(),seed_value)
	var result: Dictionary = helper.summarize_battle(sim,int(sim.get_meta(&"advance_steps")))
	result.seed = str(seed_value)
	result.trace = sim.events.duplicate(true)
	result.end_units = []
	result.ally_deaths = 0
	for unit: BattleUnit in sim.units:
		result.end_units.append({"id":String(unit.entity_id),"team":String(unit.team_id),"hp":unit.current_hp,"max_hp":unit.get_stats().max_hp})
		if unit.team_id == &"ally" and not unit.is_alive(): result.ally_deaths += 1
	result.mechanism_ultimates = 0
	result.first_mechanism_ultimate = {}
	result.healing = []
	result.effective_healing = 0
	for event: Dictionary in sim.events:
		if String(event.type) in ["attack","skill"] and String(event.actor) == "enemy:5" and event.ultimate:
			result.mechanism_ultimates += 1
			if result.first_mechanism_ultimate.is_empty(): result.first_mechanism_ultimate = {"round":event.round,"action":event.action}
		if event.type == &"keyword_effect" and event.get("keyword") == &"heal" and String(event.get("owner","")).begins_with("enemy:"):
			result.healing.append(event.duplicate(true))
			result.effective_healing += int(event.get("actual",0))
	return result

func real_snapshots(data: Dictionary) -> Array:
	var results: Array = []
	var count := 0
	for run: Dictionary in data.runs:
		for original: Dictionary in run.battles:
			if not String(original.encounter).contains("healing_patrol"): continue
			count += 1
			# Restore the v1 chapter setting before deriving any candidate templates.
			var map := ActMapGenerator.generate(historical_act,String(run.seed))
			check(map.errors.is_empty(), "Original map valid")
			var node: RunMapNode = map.get_node(StringName(original.at.node))
			check(node != null and node.encounter != null, "Original known encounter bound")
			if node == null or node.encounter == null: continue
			var encounter := node.encounter
			check(String(encounter.id) == String(original.encounter), "Exact original encounter ID")
			var seed_value := RunRandom.derive_seed(String(run.seed),E1.ACT.id,&"battle",node.id)
			for factor: float in FACTORS:
				var ally: Dictionary = restorer.from_snapshot(original.before)
				for row: Dictionary in original.before.roster:
					for field: String in row.stats_with_equipment_before_entry:
						check(float(helper.stats(ally[int(row.slot)])[field]) == float(row.stats_with_equipment_before_entry[field]), "Original ally panel: %s/%s" % [row.id,field])
				var modified := clone_hp(encounter,factor)
				var result := replay(ally,modified,seed_value)
				if factor == 1.0:
					check(restorer.attack_signature(result.trace) == restorer.attack_signature(original.events), "Exact baseline attack replay: "+String(run.policy))
					check(result.result == original.result and result.rounds == int(original.rounds) and result.action_counter == int(original.engine_action_number), "Exact baseline outcome/counters")
					check(JSON.parse_string(JSON.stringify(result.end_units)) == original.survivors, "Exact baseline survivors")
				results.append({"root_seed":run.seed,"policy":run.policy,"node":String(node.id),"row":node.row,"encounter":String(encounter.id),
					"scope":"original_before_snapshot_counterfactual_not_new_natural_run","before":original.before.duplicate(true),"hp_factor":factor,
					"enemy_before":party_signature(modified),"battle":result})
				if factor == CALIBRATED_ACT.teaching_healing_hp_multiplier:
					var official_map := ActMapGenerator.generate(CALIBRATED_ACT,String(run.seed))
					check(official_map.errors.is_empty(), "Calibrated official map valid")
					var official: EncounterDefinition = official_map.get_node(node.id).encounter
					check(party_signature(official) == party_signature(modified), "Official panel equals isolated factor, not factor squared")
					var official_battle := replay(restorer.from_snapshot(original.before),official,seed_value)
					check(restorer.attack_signature(official_battle.trace) == restorer.attack_signature(result.trace), "Official battle equals isolated selected factor")
					check(official_battle.end_units == result.end_units and official_battle.healing == result.healing, "Official survivors and healing equal isolated selected factor")
					official_replays.append({"policy":run.policy,"node":String(node.id),"hp_factor":factor,"battle":official_battle})
	check(count == 3 and results.size() == 12, "All three real battles and four factors")
	return results

func counterplay(factor: float) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 293
	var shop := RecruitmentShop.new()
	shop.initialize(E1.ROSTER,rng)
	check(shop.open_shop(true), "Open actual three-C shop")
	var opening := shop.offers.duplicate(true)
	for index: int in [0,5,6]:
		var found := -1
		for slot in range(shop.offers.size()):
			var quote := shop.quote(slot)
			if not quote.is_empty() and int(quote.index) == index and int(quote.grade) == 0: found = slot
		check(found >= 0, "Actual C offer %d" % index)
		if found >= 0: check(shop.buy(found,shop.revision), "Buy actual C offer")
	check(shop.gold == 5 and shop.transactions.size() == 3, "Actual budget: 45 spent, 5 remaining")
	var encounter: EncounterDefinition = FACTORY.new().for_row(historical_act,&"healing_patrol",12)
	var results: Array = []
	for hp_factor: float in [1.0,factor]:
		for seed_offset in range(3):
			for layout: Dictionary in [{2:0,5:5,6:6},{2:0,4:6,6:5}]:
				var ally := {}
				for slot: int in layout:
					var index: int = layout[slot]
					ally[slot] = RecruitmentShop.make_recruit(E1.ROSTER.characters[index],shop.owned[index],StringName("ally:%d" % index))
				results.append({"hp_factor":hp_factor,"layout":layout,"row":12,"battle":replay(ally,clone_hp(encounter,hp_factor),20261201+seed_offset)})
	return {"scope":"isolated_original_three_C_counterplay_not_natural_run","shop_rng_seed":293,"offers":opening,
		"transactions":shop.transactions.duplicate(true),"gold_spent":45,"gold_left":shop.gold,"refresh_spent":0,"equipment_spent":0,"battles":results}

func run() -> Dictionary:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	check(FileAccess.get_sha256(INPUT) == INPUT_SHA256, "Original P2-v1 historical input SHA remains exact")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(INPUT))
	var sources: Dictionary = data.source_sha256.duplicate(true)
	sources[INPUT] = FileAccess.get_sha256(INPUT)
	sources[CALIBRATED_ACT.resource_path] = FileAccess.get_sha256(CALIBRATED_ACT.resource_path)
	var before := fingerprints(sources)
	var historical_differences := {}
	for path: String in sources:
		if before[path] != sources[path]:
			check(path in ALLOWED_HISTORICAL_DIFFERENCES, "Only explicitly recorded migration files may differ from P2-v1: " + path)
			historical_differences[path] = {"historical":sources[path],"current":before[path]}
	historical_act = CALIBRATED_ACT.duplicate(true) as ActDefinition
	historical_act.teaching_healing_hp_multiplier = 1.0
	check(historical_act != E1.ACT and historical_act.validation_errors().is_empty(), "Independent v1 chapter copy")
	var rows := real_snapshots(data)
	var candidate := 0.0
	for factor: float in FACTORS:
		if factor == 1.0: continue
		if rows.any(func(row: Dictionary) -> bool: return row.hp_factor == factor and row.battle.effective_healing > 0):
			candidate = factor
			break
	var supplemental := counterplay(candidate if candidate > 0 else 3.0)
	check(fingerprints(sources) == before, "Production and input files unchanged during calibration")
	errors.append_array(helper.errors)
	errors.append_array(restorer.errors)
	var report := {"date":"2026-12-04","scope":"Historical P2-v1 snapshots restored using frozen 2026-12-03 chapter; HP factors and historical calibrated replays, not current exam-pool battles","checks":checks,"errors":errors,
		"failures":errors.size(),"completed_battles":helper.battles,"source_sha256":before,"real_snapshot_battles":rows,
		"historical_source_differences":historical_differences,"historical_input_sha256":INPUT_SHA256,
		"allowed_historical_difference_paths":ALLOWED_HISTORICAL_DIFFERENCES,
		"official_hp_factor":CALIBRATED_ACT.teaching_healing_hp_multiplier,"official_snapshot_replays":official_replays,
		"smallest_tested_factor_with_effective_healing":candidate,"counterplay":supplemental,
		"limitations":["Only three real healing snapshots, all from same root seed and node", "Counterfactual replay is not natural full-run progression", "Official adoption still requires separate full-run pacing validation"]}
	var file := FileAccess.open(OUT+"calibrated-20261203-report.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t"))
	file.close()
	return report
