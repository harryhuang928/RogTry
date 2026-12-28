extends SceneTree
const FACTORY = preload("res://scripts/run/first_act_enemy_candidates.gd")
const ACT = preload("res://data/run/first_act.tres")
const ROSTER = preload("res://data/characters/starter_roster.tres")
const SCENE = preload("res://scenes/battle/minimal_battle.tscn")
const LAB = preload("res://scripts/battle/enemy_skill_catalog.gd")
const OUTPUT := "res://.godot/milestone-20261201/enemy/"
var factory = FACTORY.new()
var checks := 0
var failures := 0
var battles: Array[Dictionary] = []
var supplies: Array[Dictionary] = []
var comparisons: Array[Dictionary] = []
var previews: Array[Dictionary] = []
var completed_battles := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func run() -> void:
	create_timer(180).timeout.connect(func(): quit(1))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	contracts()
	supply_and_comparisons()
	counter_evidence()
	var report := {"version":factory.version(), "date":"2026-12-01", "checks":checks,"failures":failures,
		"scope":"isolated candidate battles; real opening-shop purchases, no injected offers/gold; not full-adventure win rate",
		"supplies":supplies,"comparisons":comparisons,"previews":previews,"battles":battles,
		"completed_battles":completed_battles,"matrix_battles":battles.size(),"replay_battles":completed_battles-battles.size()}
	var output := FileAccess.open(OUTPUT + "report.json", FileAccess.WRITE)
	output.store_string(JSON.stringify(report,"\t"))
	output.close()
	print("FIRST_ACT_ENEMY_CANDIDATE_TESTS: 3 cases, %d checks, %d matrix battles + %d replay battles, %d failures" % [checks,battles.size(),completed_battles-battles.size(),failures])
	quit(1 if failures else 0)

func enemies(encounter: EncounterDefinition) -> Dictionary:
	# Exercise the existing chapter adapter, not a second enemy execution path.
	var view = SCENE.instantiate()
	view.flow_mode = true
	view.encounter = encounter
	var result: Dictionary = view._create_party({}, &"enemy")
	view.free()
	return result

func stats_of(stats: UnitStats) -> Dictionary:
	var result := {}
	for field in UnitStats.NUMERIC_FIELDS + UnitStats.RATE_FIELDS: result[String(field)] = stats.get(field)
	return result

func fingerprint(encounter: EncounterDefinition) -> String:
	var content: Array = [encounter.id,encounter.hp_multiplier,encounter.attack_multiplier]
	for character in encounter.enemy_characters:
		content.append([character.definition_id,stats_of(character.base_stats),RunUnit.create(character,&"fingerprint").describe_build()])
	return JSON.stringify(content)

func contracts() -> void:
	var lab = LAB.new()
	var lab_before := fingerprint(lab.encounter(1))
	var official_before := fingerprint(ACT.regular_encounters[0])
	check(factory.ids().size() == 3, "Only three first-act candidates")
	check(factory.template(&"bad") == null and factory.for_row(ACT,&"bad",8) == null, "Unknown candidate rejected")
	for id in factory.ids():
		var source: EncounterDefinition = factory.template(id)
		var original := fingerprint(source)
		var spec: Dictionary = factory.specification(id)
		check(source.validation_errors().is_empty(), "Legal candidate " + String(id))
		check(source.enemy_slots == [2,5,6] and source.hp_multiplier == 1 and source.attack_multiplier == 1, "Unscaled legal three-unit template")
		check(factory.template(id,2) == null and factory.template(id,3,true) == null, "II opt-in only; III rejected")
		check(factory.for_row(ACT,id,1) == null, "No early-layer accidental candidate")
		var level_two: EncounterDefinition = factory.template(id,2,true)
		check(level_two.validation_errors().is_empty(), "Isolated II legal")
		for index in range(3): check(stats_of(level_two.enemy_characters[index].base_stats) == stats_of(source.enemy_characters[index].base_stats), "II changes skill not budget")
		for row in [int(spec.row_min),int(spec.row_max)]:
			var scaled: EncounterDefinition = factory.for_row(ACT,id,row)
			var twice := ACT.scaled_encounter(scaled,row,&"monster")
			check(scaled.hp_multiplier == .30+(row-1)*.025 and scaled.attack_multiplier == .60+(row-1)*.025, "Exact chapter multiplier")
			check(fingerprint(scaled) == fingerprint(twice), "Repeated wrapper does not compound base stats")
			var summary: Dictionary = factory.threat_summary(scaled)
			previews.append({"row":row,"candidate":String(id),"summary":summary})
			check(summary.units.size() == 3 and not summary.counterplay.is_empty(), "UI summary and counters")
			check(summary.text.contains(summary.units[1].skills), "Threat text comes from actual skill objects")
			var party := enemies(scaled)
			var ally := {2:RunUnit.create(ROSTER.characters[0],&"guard")}
			var sim := BattleSimulation.new()
			sim.formation = ACT.formation
			sim.rules = ACT.battle_rules
			check(sim.start(ally,party,42), "Candidate starts using chapter adapter")
			for index in range(3):
				var slot := scaled.enemy_slots[index]
				var expected: Dictionary = summary.units[index].stats
				for field in UnitStats.NUMERIC_FIELDS:
					check(expected[String(field)] == sim.get_unit(&"enemy",slot).get_stats().get(field), "Preview equals real battle stat")
				check(summary.units[index].skills == party[slot].describe_build(), "Preview equals actual skill binding")
			check(factory.recommended_gold(ACT,row) == 12+row, "Reward inherits normal chapter formula")
			# Mutation of a generated clone must never leak into later candidates.
			scaled.enemy_characters[1].base_stats.physical_attack = 7
			scaled.enemy_characters[1].ultimate_skill.multiplier = 9
			check(fingerprint(source) == original and fingerprint(factory.template(id)) == original, "Generated resource mutation isolated")
	check(fingerprint(lab.encounter(1)) == lab_before and fingerprint(ACT.regular_encounters[0]) == official_before, "Lab and live templates unmodified")
	for index in range(26): check(lab.encounter(index).validation_errors().is_empty(), "Old lab encounter still valid")

func real_opening(roster_indices: Array) -> Dictionary:
	# Search reproducible shop RNG seeds, not a fabricated inventory. No refresh,
	# reward fixture, forced offer, free promotion or equipment injection is used.
	for seed_value in range(10000):
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var shop := RecruitmentShop.new()
		shop.initialize(ROSTER,rng)
		shop.open_shop(true)
		var found := {}
		for slot in range(shop.offers.size()):
			var quote := shop.quote(slot)
			if not quote.is_empty() and int(quote.grade) == 0 and int(quote.index) in roster_indices: found[int(quote.index)] = slot
		if found.size() != roster_indices.size(): continue
		var offers := shop.offers.duplicate(true)
		for index in roster_indices: check(shop.buy(found[index],shop.revision), "Buy actual C offer")
		check(shop.gold == 5 and shop.transactions.size() == 3, "Equal 45-gold budget from real 50-gold start")
		return {"shop_rng_seed":seed_value,"opening_offers":offers,"owned":shop.owned.duplicate(true),
			"transactions":shop.transactions.duplicate(true),"gold_start":50,"gold_spent":45,"gold_left":shop.gold,
			"refresh_spent":0,"equipment_spent":0,"indices":roster_indices}
	check(false,"Could not find real opening supply")
	return {}

func supply_and_comparisons() -> void:
	var rosters := [[0,1,2],[0,2,9],[0,5,6]]
	for indices in rosters:
		var supply := real_opening(indices)
		if supply.is_empty(): return
		supplies.append(supply)
		var layouts: Array[Dictionary] = [
			{2:indices[0],5:indices[1],6:indices[2]},
			{2:indices[1],5:indices[0],6:indices[2]},
			{2:indices[0],5:indices[1],8:indices[2]},
			{2:indices[0],5:indices[2],8:indices[1]},
			{2:indices[0],4:indices[1],6:indices[2]},
			{2:indices[0],4:indices[2],6:indices[1]}]
		for id in factory.ids():
			var spec: Dictionary = factory.specification(id)
			var row := int(spec.row_max)
			for grade in [1,2]:
				var encounter: EncounterDefinition = factory.for_row(ACT,id,row,grade,true)
				for layout_index in range(layouts.size()):
					for seed_index in range(5):
						var result := simulate(encounter,layouts[layout_index],supply,20261201+seed_index)
						result.merge({"candidate":String(id),"grade":grade,"row":row,"layout_index":layout_index,"roster":indices,"budget":45})
						battles.append(result)
		# Replay one encounter of each type from exactly the same owned snapshot.
		for id in factory.ids():
			var spec: Dictionary = factory.specification(id)
			var encounter: EncounterDefinition = factory.for_row(ACT,id,int(spec.row_max))
			var one := simulate(encounter,layouts[0],supply,20261201)
			var two := simulate(encounter,layouts[0],supply,20261201)
			check(one == two, "Candidate battle deterministic from same purchased roster")

func counter_evidence() -> void:
	for entry in [["heavy_patrol",[0,1,2],1,0],["healing_patrol",[0,5,6],0,5],["ward_patrol",[0,5,6],0,2]]:
		var before := battles.filter(func(b): return b.candidate == entry[0] and b.grade == 1 and b.roster == entry[1] and b.layout_index == entry[2])
		var after := battles.filter(func(b): return b.candidate == entry[0] and b.grade == 1 and b.roster == entry[1] and b.layout_index == entry[3])
		check(before.size() == 5 and after.size() == 5, "Five paired battle seeds per counter")
		for index in range(5):
			check(before[index].seed == after[index].seed and before[index].shop_rng_seed == after[index].shop_rng_seed, "Same RNG and same real purchase supply")
			check(before[index].budget == after[index].budget and before[index].promotions == after[index].promotions, "Same investment; only placement changed")
			if entry[0] == "heavy_patrol": check(after[index].ally_hp_left > before[index].ally_hp_left, "Guard in front improves surviving health")
			elif entry[0] == "healing_patrol": check(after[index].healing < before[index].healing, "Kill order limits effective recovery")
			else: check(after[index].actions < before[index].actions, "Adjacent musician relay reduces fight actions")
		comparisons.append({"candidate":entry[0],"roster":entry[1],"before_layout":entry[2],"after_layout":entry[3],
			"before":before.map(func(b): return {"seed":b.seed,"winner":b.winner,"actions":b.actions,"hp_left":b.ally_hp_left,"healing":b.healing,"wards":b.shared_consumed,"extras":b.extra_actions}),
			"after":after.map(func(b): return {"seed":b.seed,"winner":b.winner,"actions":b.actions,"hp_left":b.ally_hp_left,"healing":b.healing,"wards":b.shared_consumed,"extras":b.extra_actions})})

func simulate(encounter: EncounterDefinition, layout: Dictionary, supply: Dictionary, seed_value: int) -> Dictionary:
	var party := {}
	for slot in layout:
		var index: int = layout[slot]
		party[slot] = RecruitmentShop.make_recruit(ROSTER.characters[index],supply.owned[index],StringName("ally:%d" % index))
	var sim := BattleSimulation.new()
	sim.formation = ACT.formation
	sim.rules = ACT.battle_rules
	check(sim.start(party,enemies(encounter),seed_value), "Comparison starts")
	var turns := 0
	while sim.phase == &"running" and turns < 1500:
		sim.step()
		turns += 1
	check(sim.phase == &"finished", "Comparison terminates")
	if sim.phase == &"finished": completed_battles += 1
	var result := {"seed":seed_value,"winner":String(sim.result),"rounds":sim.round_number,"actions":sim.action_number,
		"advance_calls":turns,"layout":layout.duplicate(),"promotions":supply.owned.duplicate(true),"equipment":[],
		"node":"isolated_candidate","shop_rng_seed":supply.shop_rng_seed,"overtime":sim.overtime_active,
		"enemy_ultimates":0,"mechanism_ultimates":0,"healing":0,"healing_requested":0,"shared_consumed":0,
		"ally_hp_left":0,"ally_damage_taken":0,"extra_actions":0,"spirit_activations":0,"control_skips":0,
		"enemy_damage_ult_hits":[],"events":[],"timeline":[]}
	for unit: BattleUnit in sim.units:
		if unit.team_id == &"ally": result.ally_hp_left += unit.current_hp
	for event in sim.events:
		if event.type in [&"attack",&"skill"]:
			result.timeline.append({"round":event.round,"action":event.action,"actor":event.actor,"target":event.target,
				"skill_id":event.skill_id,"ultimate":event.ultimate,"source":event.source,"hp_lost":event.hp_lost})
			if event.team == &"enemy" and event.ultimate:
				result.enemy_ultimates += 1
				if event.actor == &"enemy:5": result.mechanism_ultimates += 1
				if event.deals_damage: result.enemy_damage_ult_hits.append({"actor":event.actor,"target":event.target,"damage":event.hp_lost})
			if event.source == &"extra": result.extra_actions += 1
			if event.team == &"enemy":
				for hit in event.targets: result.ally_damage_taken += hit.hp_lost
		elif event.type == &"keyword_effect" and event.keyword == &"heal" and String(event.owner).begins_with("enemy"):
			result.healing += int(event.get("actual",0))
			result.healing_requested += int(event.get("requested",0))
		elif event.type == &"immunity_consumed" and event.shared and String(event.owner).begins_with("enemy"):
			result.shared_consumed += 1
		elif event.type == &"spirit_transformed": result.spirit_activations += 1
		elif event.type == &"action_skipped": result.control_skips += 1
		if event.type in [&"keyword_effect",&"immunity_consumed",&"control_applied",&"action_skipped",&"spirit_transformed",&"unit_died"]:
			result.events.append(event)
	return result
