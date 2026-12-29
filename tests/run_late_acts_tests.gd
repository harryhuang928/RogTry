extends "res://tests/run_rotation_routes.gd"
## Replay the same deployments without asking the campaign bot to choose again.
## --capture=0,16 --tag=sample [--policy=selective] collects completed late fights.
## --replay=sample --tag=report reads those snapshots in the current project.
## --compare=1 adds a second result with just the previous boss panels and wings.
## --swap=4,6 also tests the current roster with two occupied slots exchanged.
## --verify=1 requires the same result, actions and rounds as the recording.
const DIRECTORY := "res://.godot/late-acts/"
var rows: Array[Dictionary] = []
var seed_text := ""
var failures := 0
var checks := 0
var options := {}
var catalog := EquipmentDefinition.load_catalog()

func _check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.contains("="): options[arg.get_slice("=",0).trim_prefix("--")] = arg.get_slice("=",1)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIRECTORY))
	var tag := String(options.get("tag","late")).validate_filename()
	if options.has("capture"):
		var pair := String(options.capture).split(",")
		policy = options.get("policy","selective")
		if policy not in ["selective","anchor","five","flex"] or pair.size()!=2 or int(pair[0]) < 0 or int(pair[1]) <= 0:
			push_error("Expected --capture=start,count and --policy=selective|anchor|five|flex")
			quit(1)
			return
		for index in range(int(pair[0]),int(pair[0])+int(pair[1])):
			seed_text = "act-one-%d" % index
			_check(_campaign(seed_text),seed_text + " completed")
		_check(not rows.is_empty(),"Captured late battles")
		var output := FileAccess.open(DIRECTORY+tag+".bin",FileAccess.WRITE)
		output.store_var(rows)
		output.close()
		print("Captured ",rows.size()," late battles")
	elif options.has("replay"):
		_replay(tag)
	else:
		_smoke()
	print("LATE_ACTS_TESTS: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)


func _medium_record(sim: BattleSimulation, encounter: EncounterDefinition) -> Dictionary:
	if flow.act_index > 0:
		var node := flow.inspect_node(flow.current_node_id)
		rows.append({"seed":seed_text, "act":flow.act_index+1, "row":node.row, "kind":node.resolved_type,
			"enemy":encounter.id, "buffs":encounter.battle_buffs, "order":encounter.order,
			"outcome":sim.result, "actions":sim.action_number, "rounds":sim.round_number,
			"battle_seed":flow.battle_seed(), "relics":flow.relic_ids.duplicate(), "pattern":flow.active_formation().display_name,
			"layout":flow.player_layout.duplicate(), "owned":flow.shop.owned.duplicate(true), "bag":flow.shop.equipment.snapshot()})
	return super._medium_record(sim,encounter)


func _fight(row: Dictionary) -> EncounterDefinition:
	var act := acts[row.act-1]
	var pool := act.encounter_pool(row.kind,row.row)
	for template: EncounterDefinition in pool:
		if template.id != row.enemy: continue
		var encounter := act.scaled_encounter(template,row.row,row.kind)
		encounter.battle_buffs.assign(row.buffs)
		encounter.order = row.order.duplicate()
		return encounter
	return null


func _party(row: Dictionary) -> Dictionary:
	var party := {}
	for slot: int in row.layout:
		var index: int = row.layout[slot]
		var definition: CharacterDefinition = ROSTER.characters[index]
		var member := RecruitmentShop.make_recruit(definition,row.owned[index],StringName("ally:%s" % definition.definition_id))
		EquipmentInventory.apply_snapshot(member,index,row.bag,catalog)
		party[slot] = member
	return party


func _simulate(row: Dictionary, encounter: EncounterDefinition) -> Dictionary:
	var sim := BattleSimulation.new()
	var act := acts[row.act-1]
	sim.formation = act.formation.with_pattern(row.pattern)
	sim.rules = act.battle_rules
	if not sim.start(_party(row),encounter.create_party(),row.battle_seed,row.relics):
		_check(false,sim.last_error)
		return {}
	var outcome := sim.run_to_end()
	_check(outcome in [&"ally",&"enemy"],"Battle resolved "+row.seed)
	var result := {"seed":row.seed,"act":row.act,"row":row.row,"enemy":row.enemy,"buffs":row.buffs,"order":row.order,
		"party":row.layout,"pattern":row.pattern,"first":sim.first_team,"outcome":outcome,"actions":sim.action_number,
		"rounds":sim.round_number,"overtime":sim.overtime_active,"base_result":row.outcome,"base_actions":row.actions,
		"ally_kos":0,"enemy_kos":0,"turns":{},"ults":{},"damage":{},"wards":0,"heals":0,"seals":0,"skips":0,
		"blocked":0,"transforms":0,"opening_kos":0,"opening_ults":[],"removals":{},"first_drop":0}
	result.roles = {}
	for slot in encounter.enemy_slots:
		result.roles[slot] = encounter.enemy_characters[encounter.enemy_slots.find(slot)].display_name
	for event in sim.events:
		match event.type:
			&"attack",&"skill":
				var id: StringName = event.actor
				result.turns[id] = result.turns.get(id,0) + 1
				if event.ultimate:
					result.ults[id] = result.ults.get(id,0) + 1
					if event.round == 1: result.opening_ults.append(id)
				for hit: Dictionary in event.targets:
					result.damage[id] = result.damage.get(id,0) + hit.hp_lost
			&"unit_died":
				var ally := String(event.entity).begins_with("ally:")
				if ally:
					result.ally_kos += 1
					if event.round == 1: result.opening_kos += 1
				else:
					result.enemy_kos += 1
					if not result.first_drop: result.first_drop = event.action
				result.removals[event.entity] = event.action
			&"immunity_consumed":
				if String(event.owner).begins_with("enemy:"): result.wards += event.protected.size()
			&"keyword_effect":
				if event.keyword == &"heal" and String(event.owner).begins_with("enemy:"):
					result.heals += int(event.get("actual",0))
			&"control_applied":
				if event.status_id == &"spirit_seal" and String(event.owner).begins_with("enemy:"): result.seals += 1
			&"ultimate_sealed":
				if String(event.actor).begins_with("ally:"): result.blocked += 1
			&"action_skipped":
				if event.team == &"ally": result.skips += 1
			&"spirit_transformed":
				if event.team == &"ally": result.transforms += 1
	return result


func _unit(fight: EncounterDefinition, slot: int) -> CharacterDefinition:
	return fight.enemy_characters[fight.enemy_slots.find(slot)]


# Keep all current game rules and all choices intact, reversing only these two encounters.
func _prior(fight: EncounterDefinition) -> EncounterDefinition:
	var prior := fight.duplicate(true) as EncounterDefinition
	match prior.id:
		&"second_oathbreaker":
			_unit(prior,4).base_stats.max_hp = 60000
			_unit(prior,6).base_stats.max_hp = 45000
			prior.enemy_characters[prior.enemy_slots.find(9)] = preload("res://scripts/run/enemy_lineup.gd")._hero(&"apothecary",&"second_act")
		&"third_final_nexus":
			_unit(prior,4).base_stats.max_hp = 44000
	return prior


func _replay(tag: String) -> void:
	var report := []
	var swap := PackedInt32Array()
	if options.has("swap"):
		for number in String(options.swap).split(","): swap.append(int(number))
		if swap.size()!=2 or swap[0] == swap[1] or mini(swap[0],swap[1]) < 1 or maxi(swap[0],swap[1]) > 9:
			_check(false,"Expected two distinct formation slots, e.g. --swap=4,6")
			return
	for source in String(options.replay).split(","):
		var input := FileAccess.open(DIRECTORY+source.validate_filename()+".bin",FileAccess.READ)
		if input == null:
			_check(false,"Missing recording "+source)
			continue
		rows.assign(input.get_var())
		input.close()
		for row: Dictionary in rows:
			if options.has("enemies") and String(row.enemy) not in String(options.enemies).split(","): continue
			var encounter := _fight(row)
			if encounter == null:
				_check(false,"Missing encounter "+String(row.enemy))
				continue
			var result := _simulate(row,encounter)
			if result.is_empty(): continue
			result.source = source
			result.variant = 0
			report.append(result)
			if options.has("compare") and row.enemy in [&"second_oathbreaker",&"third_final_nexus"]:
				var before := _simulate(row,_prior(encounter))
				before.source = source
				before.variant = 1
				report.append(before)
			if not swap.is_empty() and row.layout.has(swap[0]) and row.layout.has(swap[1]):
				var changed := row.duplicate()
				changed.layout = row.layout.duplicate()
				changed.layout[swap[0]] = row.layout[swap[1]]
				changed.layout[swap[1]] = row.layout[swap[0]]
				var moved := _simulate(changed,encounter)
				moved.source = source
				moved.variant = 2
				report.append(moved)
			if options.has("verify"):
				_check(result.outcome == row.outcome and result.actions == row.actions and result.rounds == row.rounds,
					source+" "+row.seed+" "+String(row.enemy)+" identical baseline")
	var output := FileAccess.open(DIRECTORY+tag+".json",FileAccess.WRITE)
	output.store_string(JSON.stringify(report))
	output.close()
	_check(not report.is_empty(),"Replay produced battles")
	print("Replayed ",report.size()," late battles")


func _smoke() -> void:
	for act in acts.slice(1):
		for original in act.boss_encounters:
			var fight: EncounterDefinition = act.scaled_encounter(original,16,&"boss")
			_check(fight.validation_errors().is_empty(),"Late boss validates")
			_check(fight.enemy_slots.size() == (8 if act.id == &"second_act" else 9),"Same boss size")
			match fight.id:
				&"second_oathbreaker":
					_check(fight.enemy_slots == [2,4,5,6,8,1,9,3],"Keep slot order for ties and orders")
					_check(_unit(fight,9).definition_id == &"standardbearer","Banner replaces the extra healer")
					_check(_unit(fight,4).base_stats.max_hp == 42000 and _unit(fight,6).base_stats.max_hp == 38000,
						"The two support wings are vulnerable")
					_check(_unit(fight,5).base_stats.max_hp == 62000 and _unit(fight,5).base_stats.physical_attack == 15500,
						"The commander retains its pressure")
					_check_banner(act,fight,true)
					_check_banner(act,fight,false)
				&"third_final_nexus":
					_check(_unit(fight,4).base_stats.max_hp == 36000,"Priest can be focused before the healer")
					_check(_unit(fight,5).base_stats.max_hp == 50000 and _unit(fight,6).base_stats.physical_attack == 18000,
						"Core healing and piercer retain their panels")


func _check_banner(act: ActDefinition, fight: EncounterDefinition, with_sealer: bool) -> void:
	var sim := BattleSimulation.new()
	sim.formation = act.formation
	sim.rules = act.battle_rules
	var party := {}
	var layout := {2:0, 4:1, 5:8, 6:11, 8:2}
	for slot in layout:
		var unit := RunUnit.create(ROSTER.characters[layout[slot]],StringName("ally:%d" % slot))
		for level in 2:
			_check(unit.promote(&"A"),"Battle fixture has two legal promotions")
		party[slot] = unit
	var enemies := fight.create_party()
	if not with_sealer: enemies.erase(6)
	_check(sim.start(party,enemies,20261230),"Start actual banner fight")
	_check(sim.run_to_end() in [&"ally",&"enemy"],"Resolve banner fight")
	var aid := []
	var seal := false
	var boosted := false
	var ward := false
	for event in sim.events:
		if event.type != &"keyword_effect" or not event.applied: continue
		if event.owner == &"enemy:9" and event.keyword in [&"morale",&"damage_buff"]:
			_check(event.target == &"enemy:6","Banner only aids its adjacent ally")
			if event.keyword == &"morale": aid.append(int(event.amount))
			if event.keyword == &"damage_buff": boosted = is_equal_approx(event.amount,0.15)
		if event.owner == &"enemy:6" and event.keyword == &"ultimate_seal": seal = true
		if event.owner == &"enemy:4" and event.keyword == &"shared_ward": ward = true
	if with_sealer:
		_check(aid.size() > 1 and aid[0] == 15 and aid[1] == 25,"Entry and ultimate supply morale to the sealer")
		_check(boosted,"The banner boosts its adjacent sealer's damage")
		_check(seal and ward,"Both wings retain their distinctive mechanics")
	else:
		_check(aid.is_empty() and not seal and not boosted,"No fallback target across a gap")
