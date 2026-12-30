extends RefCounted
## C2: actual opening purchases, isolated candidate timing; never edits supply.
const ROSTER = preload("res://data/characters/starter_roster.tres")
const ACT = preload("res://data/run/first_act.tres")
const SHOP = preload("res://scripts/run/recruitment_shop.gd")
const FACTORY = preload("res://scripts/run/first_act_enemy_candidates.gd")
const C1 = preload("res://scripts/analysis/character_capability_report.gd")
const OUTPUT := "res://.godot/milestone-20261202/character-counterplay/"
const ROWS_20261202 := {&"heavy_patrol":10, &"healing_patrol":12, &"ward_patrol":15}
const SCOPE := "Current battle engine with the three-enemy baseline from the 2026-12-02 placement experiment."

static func buy_opening(wanted: Array) -> Dictionary:
	# Bounded seed search proves existence, not availability frequency in a run.
	for seed_value in range(10000):
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var shop := SHOP.new()
		shop.initialize(ROSTER, rng)
		shop.open_shop(true)
		var slots: Array = []
		for requirement: Dictionary in wanted:
			for slot in range(shop.offers.size()):
				var quote: Dictionary = shop.quote(slot)
				if quote.is_empty() or slot in slots: continue
				if quote.index == requirement.index and quote.grade == requirement.grade and (not requirement.has("route") or quote.route == requirement.route):
					slots.append(slot)
					break
		if slots.size() != wanted.size(): continue
		var initial := shop.offers.duplicate(true)
		var legal := true
		for slot: int in slots:
			if not shop.buy(slot, shop.revision): legal = false; break
		if not legal: continue
		return {"seed": seed_value, "seed_search_attempts": seed_value+1, "wanted": wanted.duplicate(true),
			"offers": initial, "owned": shop.owned.duplicate(true), "transactions": shop.transactions.duplicate(true),
			"gold_start": 50, "gold_end": shop.gold, "character_spend": 50-shop.gold,
			"refresh_spend": 0, "equipment_spend": 0, "route_progression": "opening purchase only; no campaign progression"}
	return {"error": "No legal supply found within 10000 seeds", "wanted": wanted}

static func event_stamp(event: Dictionary, sequence: int) -> Dictionary:
	return {"sequence": sequence, "action": event.action, "round": event.round, "event": event.duplicate(true)}

static func simulate(candidate: StringName, layout: Dictionary, supply: Dictionary, seed_value: int) -> Dictionary:
	var factory := FACTORY.new()
	# for_row() now adds campaign reinforcements and pressure. The original C2
	# comparisons measured the authored trio at these row-specific multipliers.
	var row := int(ROWS_20261202.get(candidate, 0))
	var encounter := factory.template(candidate)
	if row == 0 or encounter == null: return {"error": "Candidate unavailable", "candidate": candidate}
	encounter.hp_multiplier = 0.30 + (row - 1) * 0.025
	encounter.attack_multiplier = 0.60 + (row - 1) * 0.025
	var party := {}
	var acquired: Array = []
	for slot: int in layout:
		var index: int = layout[slot]
		if not supply.owned.has(index): return {"error": "Unpurchased actor"}
		party[slot] = SHOP.make_recruit(ROSTER.characters[index], supply.owned[index], StringName("purchased_%d" % index))
		if party[slot] == null: return {"error": "Illegal purchased record"}
		acquired.append({"slot": slot, "index": index, "name": party[slot].display_name, "id": party[slot].definition_id,
			"purchase_record": supply.owned[index], "stats": C1.stats_of(party[slot].get_stats()), "skills": party[slot].describe_build(), "equipment": []})
	# Same public conversion now used by the integrated preview and battle path.
	var opposition := encounter.create_party()
	var sim := BattleSimulation.new()
	sim.formation = ACT.formation
	sim.rules = ACT.battle_rules
	if not sim.start(party, opposition, seed_value): return {"error": sim.last_error}
	var steps := 0
	while sim.phase == &"running" and steps < 1500:
		sim.step()
		steps += 1
	var key_entity: StringName = &"enemy:5"
	var first_key = null
	var actors := {}
	var counters := {"enemy_heal": 0, "enemy_shared_consumed": 0, "ally_extra": 0,
		"ally_control": 0, "ally_healing_block": 0, "enemy_key_ultimates": 0, "enemy_key_control_skips": 0,
		"ally_hp_left": 0, "ally_deaths": 0}
	var control_first = null
	var extra_first = null
	var ward_first = null
	for unit: BattleUnit in sim.units:
		if unit.team_id != &"ally": continue
		actors[unit.entity_id] = {"id": unit.definition_id, "first_basic": null, "first_ultimate": null, "first_spirit": null,
			"first_death": null, "first_effects": {}, "actions": 0, "alive_end": unit.is_alive()}
		counters.ally_hp_left += unit.current_hp
	for i in range(sim.events.size()):
		var event: Dictionary = sim.events[i]
		var stamp := event_stamp(event, i)
		if event.type in [&"attack", &"skill"]:
			if event.actor == key_entity and event.ultimate:
				counters.enemy_key_ultimates += 1
				if first_key == null: first_key = stamp
			if actors.has(event.actor):
				var a: Dictionary = actors[event.actor]
				a.actions += 1
				var key := "first_ultimate" if event.ultimate else "first_basic"
				if a[key] == null: a[key] = stamp
				if event.source == &"extra":
					counters.ally_extra += 1
					if extra_first == null: extra_first = stamp
		elif event.type == &"keyword_effect":
			if actors.has(event.owner):
				if not actors[event.owner].first_effects.has(event.keyword): actors[event.owner].first_effects[event.keyword] = stamp
				if event.keyword == &"healing_block": counters.ally_healing_block += 1
			elif event.keyword == &"heal": counters.enemy_heal += int(event.get("actual", 0))
			elif event.keyword == &"shared_ward" and ward_first == null: ward_first = stamp
		elif event.type == &"control_applied" and actors.has(event.owner):
			counters.ally_control += 1
			if event.target == key_entity and control_first == null: control_first = stamp
		elif event.type == &"action_skipped" and event.actor == key_entity: counters.enemy_key_control_skips += 1
		elif event.type == &"immunity_consumed" and event.shared and String(event.owner).begins_with("enemy:"):
			counters.enemy_shared_consumed += 1
		elif event.type == &"spirit_transformed" and actors.has(event.entity):
			if actors[event.entity].first_spirit == null: actors[event.entity].first_spirit = stamp
		elif event.type == &"unit_died" and actors.has(event.entity):
			counters.ally_deaths += 1
			if actors[event.entity].first_death == null: actors[event.entity].first_death = stamp
	for entity: StringName in actors:
		var actor: Dictionary = actors[entity]
		actor["ultimate_before_key"] = actor.first_ultimate != null and first_key != null and actor.first_ultimate.action < first_key.action
		actor["key_never_cast"] = first_key == null
	return {"candidate": candidate, "row": row, "seed": seed_value, "scope": SCOPE,
		"shop_seed": supply.seed, "layout": layout.duplicate(), "acquired": acquired, "enemy_preview": factory.threat_summary(encounter),
		"chapter_hp_multiplier": encounter.hp_multiplier, "chapter_attack_multiplier": encounter.attack_multiplier,
		"result": sim.result, "phase": sim.phase, "rounds": sim.round_number, "steps": steps, "actions": sim.action_number,
		"native_seconds": null, "first_enemy_key": first_key, "first_enemy_ward": ward_first,
		"first_control_on_key": control_first, "first_ally_extra": extra_first, "actors": actors, "counters": counters,
		"events": sim.events.duplicate(true)}

static func generate() -> Dictionary:
	var supplies := {
		"damage": buy_opening([{"index":0,"grade":0},{"index":1,"grade":0},{"index":2,"grade":0}]),
		"relay": buy_opening([{"index":0,"grade":0},{"index":5,"grade":0},{"index":6,"grade":0}]),
		"control": buy_opening([{"index":0,"grade":0},{"index":2,"grade":0},{"index":9,"grade":0}]),
		"b_control": buy_opening([{"index":14,"grade":1,"route":"A"},{"index":2,"grade":0}])}
	var errors: Array = []
	for key: String in supplies:
		if supplies[key].has("error"): errors.append(supplies[key])
	if not errors.is_empty(): return {"errors": errors}
	var comparisons: Array = []
	for spec: Array in [["heavy_patrol","damage",{2:1,5:0,6:2},{2:0,5:1,6:2}],
		["healing_patrol","relay",{2:0,5:5,6:6},{2:0,4:6,6:5}],
		["ward_patrol","relay",{2:0,5:5,6:6},{2:0,5:5,8:6}]]:
		for seed_value in range(20261201,20261206):
			comparisons.append({"candidate":spec[0],"supply":spec[1],
				"before":simulate(StringName(spec[0]),spec[2],supplies[spec[1]],seed_value),
				"after":simulate(StringName(spec[0]),spec[3],supplies[spec[1]],seed_value)})
	var alternatives: Array = []
	for candidate: StringName in [&"heavy_patrol", &"healing_patrol", &"ward_patrol"]:
		for seed_value in range(20261201,20261204):
			alternatives.append({"supply":"control", "battle":simulate(candidate,{2:0,5:2,8:9},supplies.control,seed_value)})
	for seed_value in range(20261201,20261204):
		alternatives.append({"supply":"b_control", "battle":simulate(&"ward_patrol",{2:14,5:2},supplies.b_control,seed_value)})
	var sources := {}
	for path: String in ["res://data/run/first_act.tres", "res://data/enemies/first_act_candidates.json", "res://scripts/run/first_act_enemy_candidates.gd",
		"res://scripts/run/recruitment_shop.gd", "res://data/run/recruitment_rules.json", "res://scripts/battle/battle_simulation.gd",
		"res://scripts/run/encounter_definition.gd", "res://scripts/run/act_definition.gd",
		"res://scripts/analysis/character_counterplay_report.gd"]: sources[path] = FileAccess.get_sha256(path)
	for path: String in ["res://data/characters", "res://data/builds", "res://data/skills", "res://data/battle"]: C1.collect_sources(path,sources)
	return {"schema":"character-counterplay-v1", "date":"2026-12-02", "source_sha256":sources,
		"config_version":JSON.stringify(sources,"",true).sha256_text(), "supplies":supplies, "comparisons":comparisons,
		"alternatives":alternatives, "boundary":SCOPE + " Purchases use a seed-searched standalone shop. Campaign supply, reinforcement and difficulty are outside this experiment. No battle rewards, refresh, equipment or free promotions.",
		"s_growth_text":"S 保留 A 阶路线，基础生命提升 15%，双攻提升 12%，伤害与治疗系数提升约 10%。"}

static func save_report(report: Dictionary) -> Error:
	var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	if error != OK: return error
	var file := FileAccess.open(OUTPUT + "counterplay.json",FileAccess.WRITE)
	if file == null: return FileAccess.get_open_error()
	file.store_string(JSON.stringify(report,"\t",true))
	return OK
