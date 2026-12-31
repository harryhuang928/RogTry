extends RefCounted
## E2 targeted paired replays. Production data and E1/P1 evidence remain read-only.
const E1 = preload("res://scripts/analysis/equipment_value_report.gd")
const FACTORY = preload("res://scripts/run/first_act_enemy_candidates.gd")
const LIVE_ACT = preload("res://data/run/first_act.tres")
const OUT := "res://.godot/equipment-counterplay/current/"
const LEGACY_OUT := "res://.godot/equipment-counterplay/legacy/"
const SERIES := [["T01",1,0],["T01",6,0],["T01",10,3],["T02",1,0],["T02",6,0],["T02",10,0],
	["T03",1,0],["T03",6,0],["T03",10,0],["G01",1,1],["G02",1,0],["G03",1,0],["G03",10,0]]
## A one-time reconstruction, never an output of either regression suite.
const E1_PATH := "res://.godot/milestone-20261203/equipment-history/e1-selected-reconstructed.json"
const E1_SHA := "31eeff9e9baed2ce17c5acab22534fae84e107d6aed9fc073c53c355c0e1a2ab"
const HISTORY_MANIFEST := "res://.godot/milestone-20261203/equipment-history/manifest.json"
const HISTORY_MANIFEST_SHA := "8a03097c72609ba01d3bd73523502ea940e587bc2654fa1ac23009b6721ca139"
const PROOF_PATH := "res://.godot/milestone-20261203/precalibration/equipment-counterplay.json"
const PROOF_SHA := "1e0ae25fdf432cf4e1c97c1f07107cdee72b7e6eb6c3706e16eaca6a1500bd16"
const ORIGINAL_E1_SHA := "0119cdc44d05c84736275f4a8b5ca2461017f4517cea3c1120ee1bae39329061"
const CHAPTER_SHA := "e6e4d115c517bab96d27b75b86cb9f5a7eb7abc17a7304591c6270b2e26b39c8"
const P1_PATH := "res://.godot/milestone-20261201/pacing/baseline.json"
const P1_SHA := "7e7f7fa2cff692e7b49984a608673aeab7242fe2cf09ca96ef986f802611e10a"
var helper = E1.new()
var factory = FACTORY.new()
var errors: Array[String] = []
var legacy: bool

func _init(legacy_mode := false) -> void:
	legacy = legacy_mode

func require(ok: bool, message: String) -> void:
	if not ok: errors.append(message)

func verified_json(path: String, expected_sha: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		require(false,"Missing historical input (do not regenerate over its path): "+path)
		return {}
	if FileAccess.get_sha256(path) != expected_sha:
		require(false,"Historical input SHA-256 mismatch: "+path)
		return {}
	var decoded: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not decoded is Dictionary:
		require(false,"Historical input must contain a JSON object: "+path)
		return {}
	return decoded

## Compare every field, including complete event traces and both ablation arms.
## Normalize only the JSON representation (StringName/int keys, int/float tags);
## no fields are dropped and numeric values are compared without tolerance.
func compare_fields(actual: Variant, expected: Variant, path: String, counts: Dictionary) -> void:
	if actual is Dictionary and expected is Dictionary:
		if actual.size() != expected.size():
			require(false,"Historical snapshot key count differs at "+path)
		for key: String in expected:
			if not actual.has(key):
				require(false,"Historical snapshot field missing: "+path+"/"+key)
			else: compare_fields(actual[key],expected[key],path+"/"+key,counts)
	elif actual is Array and expected is Array:
		require(actual.size() == expected.size(),"Historical snapshot array size differs at "+path)
		for i in range(mini(actual.size(),expected.size())):
			compare_fields(actual[i],expected[i],path+"/"+str(i),counts)
	else:
		counts.scalar_fields += 1
		require(typeof(actual) == typeof(expected) and actual == expected,"Historical snapshot value differs at "+path)

func audit_preserved_growth(growth: Array, proof: Dictionary) -> Dictionary:
	var before := errors.size()
	var counts := {"scalar_fields":0}
	var normalized: Array = JSON.parse_string(JSON.stringify(growth))
	compare_fields(normalized,proof.growth,"growth",counts)
	return {"proof":PROOF_PATH,"proof_sha256":PROOF_SHA,"series":growth.size(),
		"paired_future_battles":growth.reduce(func(n: int,s: Dictionary) -> int: return n+s.paired_future_battles.size(),0),
		"scalar_fields":counts.scalar_fields,"differences":errors.size()-before,
		"scope":"all selected series metadata, equipment states, both full battle traces and marginal results; no original E1 byte-equivalence claim"}

func int_keys(source: Dictionary) -> Dictionary:
	var result := {}
	for key: Variant in source: result[int(key)] = source[key].duplicate(true)
	return result

func attack_signature(events: Array) -> Array:
	var result: Array = []
	for e: Dictionary in events:
		if String(e.type) not in ["attack","skill"]: continue
		var targets: Array = []
		for hit: Dictionary in e.get("targets",[]):
			targets.append([String(hit.target),int(hit.hp_lost),String(hit.resolution.outcome),int(hit.resolution.damage)])
		result.append([int(e.action),String(e.actor),bool(e.ultimate),String(e.source),String(e.skill_id),targets])
	return result

func run_battle(ally: Dictionary, encounter: EncounterDefinition, seed_value: int,
		relics: Array[StringName] = [], formation: FormationDefinition = LIVE_ACT.formation) -> Dictionary:
	var sim: BattleSimulation
	if legacy:
		sim = helper.fight(ally,helper.encounter_party(encounter),seed_value)
	else:
		sim = helper.fight(ally,encounter.create_party(),seed_value,relics,formation,LIVE_ACT.battle_rules)
	var result: Dictionary = helper.summarize_battle(sim,int(sim.get_meta(&"advance_steps")))
	# Persist 64-bit seeds as text; JSON's floating-point parser cannot preserve all bits.
	result.seed = str(seed_value)
	result.encounter = {"id":String(encounter.id),"hp_multiplier":encounter.hp_multiplier,"attack_multiplier":encounter.attack_multiplier}
	if not legacy:
		result.encounter.slots = encounter.enemy_slots.duplicate()
		result.encounter.characters = encounter.enemy_characters.map(func(c):return c.definition_id)
		result.encounter.buffs = encounter.battle_buffs.duplicate()
		result.encounter.order = encounter.order.duplicate()
	result.trace = sim.events.duplicate(true)
	result.start_units = []
	result.end_units = []
	for slot: int in ally:
		result.start_units.append({"slot":slot,"id":String(ally[slot].definition_id),"stats_before_entry":helper.stats(ally[slot])})
	for unit: BattleUnit in sim.units:
		result.end_units.append({"id":String(unit.entity_id),"hp":unit.current_hp,"max_hp":unit.get_stats().max_hp,"alive":unit.is_alive()})
	var effects := {"ally_healed":0,"enemy_healed":0,"ally_ward_consumed":0,"enemy_shared_consumed":0,"enemy_mechanism_ults":0}
	var first_ultimate := {}
	var hits_by_actor := {}
	for e: Dictionary in sim.events:
		if String(e.type) in ["attack","skill"]:
			var actor := String(e.actor)
			if e.ultimate and not first_ultimate.has(actor): first_ultimate[actor] = {"action":e.action,"round":e.round,"targets":e.get("target_count",0),"skill":e.skill_id}
			if actor == "enemy:5" and e.ultimate: effects.enemy_mechanism_ults += 1
			hits_by_actor[actor] = int(hits_by_actor.get(actor,0))+e.get("targets",[]).size()
		if e.type == &"keyword_effect" and e.keyword == &"heal":
			effects["ally_healed" if String(e.owner).begins_with("ally:") else "enemy_healed"] += int(e.get("actual",0))
		if e.type == &"immunity_consumed":
			if String(e.owner).begins_with("ally:"): effects.ally_ward_consumed += 1
			elif bool(e.get("shared",false)): effects.enemy_shared_consumed += 1
	result.effect_totals = effects
	result.first_ultimate = first_ultimate
	result.hit_targets_by_actor = hits_by_actor
	return result

func live_encounter(id: String, row: int, kind: StringName) -> EncounterDefinition:
	for candidate in LIVE_ACT.encounter_pool(kind,row):
		if candidate.id == StringName(id):
			return LIVE_ACT.scaled_encounter(candidate,row,kind)
	require(false,"Current chapter no longer offers %s at row %d (%s)" % [id,row,kind])
	return null

func controlled_options() -> Array:
	var result: Array = []
	var cases := [
		{"id":"mage_healing","focus":2,"layout":{2:0,4:2},"enemy":"healing_patrol","row":12},
		{"id":"mage_ward","focus":2,"layout":{2:2},"enemy":"ward_patrol","row":15},
		{"id":"guard_heavy","focus":0,"layout":{2:0,4:6},"enemy":"heavy_patrol","row":10},
		{"id":"sword_heavy","focus":1,"layout":{2:1,5:0},"enemy":"heavy_patrol","row":10}]
	for spec: Dictionary in cases:
		var encounter: EncounterDefinition = factory.for_row(E1.ACT,StringName(spec.enemy),int(spec.row)) if legacy else live_encounter("n1_%s_1" % spec.enemy,int(spec.row),&"monster")
		if encounter == null:
			require(false,"N1 supported candidate: "+spec.enemy)
			continue
		for option: String in ["hold_B","promote_A","panel_only","skill_only","rare_attack","rare_defense","two_common_attack"]:
			var diagnostic := option in ["panel_only","skill_only"]
			var cost := 30 if option == "promote_A" else 24 if option in ["rare_attack","rare_defense","two_common_attack"] else 0
			var items: Array = []
			if option == "rare_attack": items = ["R02" if spec.focus == 2 else "R01"]
			if option == "rare_defense": items = ["R04"]
			if option == "two_common_attack": items = ["C02","C02"] if spec.focus == 2 else ["C01","C01"]
			for seed_offset in range(5):
				var focus: RunUnit = helper.recruit(int(spec.focus),2 if option in ["promote_A","skill_only"] else 1,"A",items)
				if diagnostic:
					var desired: RunUnit = helper.recruit(int(spec.focus),2 if option == "panel_only" else 1)
					for field: StringName in UnitStats.NUMERIC_FIELDS + UnitStats.RATE_FIELDS:
						focus.add_upgrade(StatModifier.create(StringName("ablation_"+String(field)),&"ablation",field,float(desired.get_stats().get(field))-float(focus.get_stats().get(field))))
				var ally := {}
				for slot: int in spec.layout:
					var index: int = spec.layout[slot]
					ally[slot] = focus if index == spec.focus else helper.recruit(index,0)
				result.append({"case":spec.id,"scope":"conditional_fixture_not_natural_acquisition","focus":spec.focus,
					"layout":spec.layout,"candidate":spec.enemy,"row":spec.row,"option":option,"diagnostic_not_purchasable":diagnostic,
					"budget":30,"cost":null if diagnostic else cost,"remaining":null if diagnostic else 30-cost,
					"equipment":items,"refresh_cost":0,"supply_assumption":"listed card/items already available; no supply claim" if legacy else "catalog price comparison only; campaign uses workshop parts, not direct sales",
					"battle":run_battle(ally,encounter,202612020+seed_offset)})
	return result

func legacy_encounter(id: String, row: int, kind: StringName) -> EncounterDefinition:
	var path := "res://data/run/%s.tres" % id
	require(ResourceLoader.exists(path),"Historical encounter still exists: "+id)
	if not ResourceLoader.exists(path): return null
	# Recompute with the original expression: JSON-rounded 0.66125 differs from
	# the native float just below it, and floor(40000 * factor) can change by 1 HP.
	return E1.ACT.scaled_encounter(load(path),row,kind)

func from_snapshot(snapshot: Dictionary) -> Dictionary:
	var result := {}
	var equipment := int_keys(snapshot.equipment)
	for row: Dictionary in snapshot.roster:
		var index := int(row.index)
		var owned: Dictionary = snapshot.owned[index] if snapshot.owned.has(index) else snapshot.owned[str(index)]
		var unit := RecruitmentShop.make_recruit(E1.ROSTER.characters[index],owned,StringName("ally:%s" % E1.ROSTER.characters[index].definition_id))
		EquipmentInventory.apply_snapshot(unit,index,equipment,helper.catalog)
		result[int(row.slot)] = unit
	return result

func snapshot_encounter(battle: Dictionary) -> EncounterDefinition:
	var row := int(battle.at.row)
	var kind := StringName(battle.type)
	return legacy_encounter(battle.encounter,row,kind)

## Compare the same-prefix, same actor/target/outcome hits. Whole-battle differences
## are also retained, but never silently re-labelled as direct marginal damage.
func marginal_hits(with_reward: Dictionary, without_reward: Dictionary, entity: String) -> Dictionary:
	var a: Array = with_reward.trace.filter(func(e: Dictionary) -> bool: return e.type in [&"attack",&"skill"])
	var b: Array = without_reward.trace.filter(func(e: Dictionary) -> bool: return e.type in [&"attack",&"skill"])
	var result := {"outgoing_hp_gain":0,"outgoing_resolved_gain":0,"incoming_hp_saved":0,"same_prefix_actions":0,"first_hit_benefit":null,"diverged":false,
		"holder_max_hp_gain":0,"holder_end_hp_gain":0,"holder_death_prevented":false}
	for unit: Dictionary in with_reward.end_units:
		if unit.id != entity: continue
		for old: Dictionary in without_reward.end_units:
			if old.id != entity: continue
			result.holder_max_hp_gain = int(unit.max_hp)-int(old.max_hp)
			result.holder_end_hp_gain = int(unit.hp)-int(old.hp)
			result.holder_death_prevented = bool(unit.alive) and not bool(old.alive)
	for i in range(mini(a.size(),b.size())):
		var x: Dictionary = a[i]
		var y: Dictionary = b[i]
		if x.actor != y.actor or x.ultimate != y.ultimate or x.skill_id != y.skill_id or x.source != y.source or x.get("targets",[]).size() != y.get("targets",[]).size():
			result.diverged = true
			break
		var compatible := true
		for j in range(x.get("targets",[]).size()):
			var hit: Dictionary = x.targets[j]
			var old: Dictionary = y.targets[j]
			if hit.target != old.target or hit.resolution.outcome != old.resolution.outcome: compatible = false
		if not compatible:
			result.diverged = true
			break
		result.same_prefix_actions += 1
		for j in range(x.get("targets",[]).size()):
			var hit: Dictionary = x.targets[j]
			var old: Dictionary = y.targets[j]
			var gain := int(hit.hp_lost)-int(old.hp_lost) if String(x.actor) == entity else int(old.hp_lost)-int(hit.hp_lost) if String(hit.target) == entity else 0
			if String(x.actor) == entity:
				result.outgoing_hp_gain += gain
				result.outgoing_resolved_gain += int(hit.resolution.damage)-int(old.resolution.damage)
			elif String(hit.target) == entity: result.incoming_hp_saved += gain
			if gain > 0 and result.first_hit_benefit == null:
				result.first_hit_benefit = {"action":x.action,"round":x.round,"actor":x.actor,"target":hit.target,"hp_delta":gain,"kind":"damage" if String(x.actor) == entity else "protection"}
	return result

func same_team_totals(actual: Dictionary, historical: Dictionary) -> bool:
	# JSON.parse_string produces floats. Compare counters numerically, not typed Dictionary equality.
	for team: String in actual:
		for field: String in actual[team]:
			if int(actual[team][field]) != int(historical[team][field]): return false
	return true

func replay_growth(e1: Dictionary) -> Array:
	var result: Array = []
	for selection: Array in SERIES:
		var matches: Array = e1.growth.filter(func(s: Dictionary) -> bool: return s.item == selection[0] and int(s.acquired_at) == selection[1] and int(s.seed_offset) == selection[2])
		require(matches.size() == 1,"Selected E1 evidence exists")
		if matches.size() != 1: continue
		var series: Dictionary = matches[0]
		var samples: Array = []
		var first_use: Variant = null
		var owner := int(series.owner)
		var replays := 0
		for record: Dictionary in series.records:
			var inventory := int_keys(record.equipment_before)
			var reward_uid := -1
			for uid: int in inventory:
				if inventory[uid].definition == series.item and (int(inventory[uid].layers) > 0 or bool(inventory[uid].completed)): reward_uid = uid
			if legacy and reward_uid < 0: continue
			var snapshots := [inventory]
			if reward_uid >= 0:
				var inert := inventory.duplicate(true)
				inert[reward_uid].layers = 0
				inert[reward_uid].completed = false
				snapshots.append(inert)
			var parties: Array[Dictionary] = []
			for state: Dictionary in snapshots:
				var ally := {}
				for pair in [[2,0],[4,1],[5,2]]:
					var unit: RunUnit = helper.recruit(pair[1],int(record.grade),"A",[] if pair[1] == owner else [["C04"],["C01"],["C02"]][pair[1]])
					if pair[1] == owner: EquipmentInventory.apply_snapshot(unit,owner,state,helper.catalog)
					ally[pair[0]] = unit
				parties.append(ally)
			var encounter := legacy_encounter(record.encounter,int(record.row),StringName(record.kind)) if legacy else live_encounter(record.encounter,int(record.row),StringName(record.kind))
			if encounter == null: continue
			var seed_value := 1201000+int(series.seed_offset)*100+int(record.fight)-1
			var actual := run_battle(parties[0],encounter,seed_value)
			var label := "%s/acquire%d/seed%d/fight%d/%s" % [series.item,series.acquired_at,series.seed_offset,record.fight,record.encounter]
			require(actual.result == record.battle.result and int(actual.action_counter) == int(record.battle.action_counter) and same_team_totals(actual.teams,record.battle.teams),"Reproduce selected E1 battle: "+label)
			if not legacy:
				require(actual.trace == record.battle.trace,"Current E1 event replay differs: "+label)
				replays += 1
			if reward_uid < 0: continue
			var without := run_battle(parties[1],encounter,seed_value)
			var entity := "ally:%d" % [2,4,5][owner]
			var marginal := marginal_hits(actual,without,entity)
			if first_use == null and marginal.first_hit_benefit != null: first_use = {"fight":record.fight,"evidence":marginal.first_hit_benefit}
			samples.append({"fight":record.fight,"state_before":inventory[reward_uid],"equipment_base_retained":true,
				"with_reward":actual,"reward_disabled_only":without,"marginal":marginal})
		result.append({"item":series.item,"acquired_at":series.acquired_at,"seed_offset":series.seed_offset,"owner":owner,
			"scope":"replay_of_E1_conditional_fixture_not_natural_supply","purchase_cost":40,"support_fixture_cost":48,
			"support_gear":series.support_gear,"first_reward_after_fight":series.first_reward_after_fight,
			"completed_after_fight":series.mature_after_fight,"final_state":series.final_state,"first_direct_hit_benefit":first_use,"paired_future_battles":samples})
		if not legacy:
			result[-1].verified_battles = replays
			result[-1].fights_using_reward = series.fights_using_reward
			result[-1].terminal_result = series.records[-1].battle.result if not series.records.is_empty() else "missing"
	return result

func natural_evidence(p1: Dictionary) -> Dictionary:
	var found: Array = []
	for run: Dictionary in p1.runs:
		for shop: Dictionary in run.shops:
			for decision: Dictionary in shop.decisions:
				if decision.get("kind") == "equipment" and (String(decision.definition).begins_with("G") or String(decision.definition).begins_with("T")):
					found.append({"seed":run.seed,"policy":run.policy,"at":shop.at,"decision":decision})
	var selected: Dictionary = p1.runs.filter(func(r: Dictionary) -> bool: return r.seed == "act-one-2" and r.policy == "equipment")[0]
	var samples: Array = []
	for battle: Dictionary in selected.battles:
		var snapshot: Dictionary = battle.before.duplicate(true)
		var uid := ""
		for key: String in snapshot.equipment:
			if snapshot.equipment[key].definition == "G03": uid = key
		if uid.is_empty(): continue
		var no_item := snapshot.duplicate(true)
		no_item.equipment.erase(uid)
		var encounter := snapshot_encounter(battle)
		var seed_value := RunRandom.derive_seed(selected.seed,E1.ACT.id,&"battle",StringName(battle.at.node))
		var actual := run_battle(from_snapshot(snapshot),encounter,seed_value)
		var removed := run_battle(from_snapshot(no_item),encounter,seed_value)
		require(attack_signature(actual.trace) == attack_signature(battle.events),"Natural G03 replay matches original attack sequence")
		samples.append({"at":battle.at,"before":snapshot,"after":battle.after,"metric":battle.equipment_metrics.get("7",{}),
			"scope":"actual_P1_acquisition_replay; item-removal is a counterfactual, no refund", "with_item":actual,"without_item":removed,
			"marginal_base_stats":marginal_hits(actual,removed,"ally:2")})
	return {"baseline_runs":p1.runs.size(),"baseline_battles":p1.runs.reduce(func(n: int,r: Dictionary) -> int: return n+r.battles.size(),0),
		"special_purchases":found,"G03_replays":samples,"no_natural_task_completion_claim":true}

func natural_promotion(p1: Dictionary) -> Array:
	# A real shop offered both the B Amy card (30) and R02 (24), with 37 gold.
	var run: Dictionary = p1.runs.filter(func(r: Dictionary) -> bool: return r.seed == "act-one-2" and r.policy == "recruitment")[0]
	var receipt: Dictionary = {}
	for shop: Dictionary in run.shops:
		for decision: Dictionary in shop.decisions:
			var quote: Dictionary = decision.get("quote",{})
			if int(quote.get("index",-1)) == 7 and int(quote.get("grade",-1)) == 1 and int(quote.get("target_grade",-1)) == 2: receipt = decision
	require(not receipt.is_empty() and "R02" in receipt.supply_before.equipment and int(receipt.supply_before.gold) == 37,"Real same-shop alternatives")
	var original: Dictionary = run.battles[-1]
	var result: Array = []
	for option: String in ["hold_B","actual_promote_A","R02_slot0","R02_slot1","R02_slot2"]:
		var snapshot: Dictionary = original.before.duplicate(true)
		if option != "actual_promote_A": snapshot.owned["7"] = {"grade":1,"tier":1,"route":"A"}
		var spend := 30 if option == "actual_promote_A" else 24 if option.begins_with("R02") else 0
		snapshot.gold = 37-spend
		var displaced := ""
		if option.begins_with("R02"):
			var slot := int(option.right(1))
			for key: String in snapshot.equipment:
				if int(snapshot.equipment[key].owner) == 7 and int(snapshot.equipment[key].slot) == slot:
					displaced = snapshot.equipment[key].definition
					snapshot.equipment[key].owner = -1
					snapshot.equipment[key].slot = -1
			snapshot.equipment["999"] = {"definition":"R02","owner":7,"slot":slot,"layers":0,"progress":0,"completed":false}
		var seed_value := RunRandom.derive_seed(run.seed,E1.ACT.id,&"battle",StringName(original.at.node))
		var party := from_snapshot(snapshot)
		snapshot.grades = {"C":0,"B":0,"A":0,"S":0}
		for row: Dictionary in snapshot.roster:
			var owned: Dictionary = snapshot.owned[str(int(row.index))]
			row.grade = RecruitmentShop.GRADES[int(owned.grade)]
			row.tier = owned.tier
			row.route = owned.route
			row.name = party[int(row.slot)].display_name
			snapshot.grades[row.grade] += 1
			for field: StringName in UnitStats.NUMERIC_FIELDS: row.stats_with_equipment_before_entry[String(field)] = party[int(row.slot)].get_stats().get(field)
		var battle := run_battle(party,snapshot_encounter(original),seed_value)
		if option == "actual_promote_A": require(attack_signature(battle.trace) == attack_signature(original.events),"Natural promotion factual replay")
		result.append({"scope":"real_acquired_party_and_same_shop_supply; only actual_promote_A was purchased; others counterfactual",
			"seed":run.seed,"policy":run.policy,"receipt":receipt,"option":option,"budget":37,"spent":spend,"remaining":37-spend,
			"refresh_additional":0,"displaced":displaced,"old_item_retained_in_inventory":true,"snapshot":snapshot,"battle":battle})
	return result

func hashes() -> Dictionary:
	var result := {}
	for path in ["res://data/equipment/catalog.json","res://data/equipment/shop_rules.json","res://data/run/recruitment_rules.json",
		"res://data/enemies/first_act_candidates.json","res://scripts/run/first_act_enemy_candidates.gd",E1_PATH,P1_PATH,HISTORY_MANIFEST,PROOF_PATH,E1.ACT.resource_path,
		"res://scripts/analysis/equipment_value_report.gd","res://scripts/analysis/equipment_counterplay_report.gd"]:
		result[path] = FileAccess.get_sha256(path)
	return result

## Take the first legal recruits in shelf order. Commit only actual battles.
## Rebuild a second copy from the recorded inventory after settlement, then
## return the item to the bench for a third, isolated comparison.
func current_opening(seed_text: String) -> Array:
	var flow := RunFlowState.new()
	var rows := []
	if not flow.start_campaign([LIVE_ACT],seed_text): return rows
	if not flow.choose_opening_relic(&"war_banner",flow.run_id,flow.visit_id): return rows
	var shop := flow.shop
	var bag := shop.equipment
	for slot in shop.offers.size():
		var quote := shop.quote(slot)
		if quote.is_empty() or shop.owned.has(quote.index) or quote.price > shop.gold: continue
		if not flow.buy_character(slot,shop.revision,flow.run_id): return rows
	if flow.player_layout.is_empty(): return rows
	var owner: int = flow.player_layout.values()[0]
	var holder_slot: int = flow.player_layout.find_key(owner)
	if not flow.workshop_action("claim",["C07"],flow.run_id,flow.visit_id,shop.revision,bag.revision): return rows
	if not flow.move_equipment(bag.loose_parts()[0],owner,0,bag.revision,flow.run_id): return rows
	for station in [1,2]:
		if not flow.close_shop(shop.revision,flow.run_id): return rows
		var paths := flow.get_available_nodes()
		if paths.is_empty() or not flow.enter_node(paths[0]) or not flow.begin_battle(): return rows
		var node := flow.inspect_node(flow.current_node_id)
		if node.row != station: return rows
		var encounter := flow.current_encounter()
		var formation := flow.active_formation()
		var seed_value := flow.battle_seed()
		var relics := flow.relic_ids.duplicate()
		var uid := bag.at(owner,0)
		if uid < 0: return rows
		var snapshot := {"owned":shop.owned.duplicate(true),"roster":[],"equipment":bag.snapshot(),
			"gold":shop.gold,"transactions":shop.transactions.duplicate(true),"relics":relics}
		var party := {}
		for slot: int in flow.player_layout:
			var index: int = flow.player_layout[slot]
			var definition: CharacterDefinition = E1.ROSTER.characters[index]
			var fighter := RecruitmentShop.make_recruit(definition,shop.owned[index],StringName("ally:%s" % definition.definition_id))
			bag.apply_to(fighter,index)
			party[slot] = fighter
			snapshot.roster.append({"index":index,"slot":slot})
		var actual := run_battle(party,encounter,seed_value,relics,formation)
		var outcome: StringName = {"ally":&"victory","enemy":&"defeat","draw":&"draw"}.get(actual.result,&"error")
		var receipt := flow.make_result(outcome)
		receipt.equipment_metrics = actual.equipment_metrics
		if not flow.await_result(receipt) or not flow.complete_room(receipt): return rows
		var replay := run_battle(from_snapshot(snapshot),encounter,seed_value,relics,formation)
		var matched := actual == replay
		require(matched,"Campaign snapshot replay differs: %s/%s" % [seed_text,node.row])
		var idle := snapshot.duplicate(true)
		idle.equipment[uid].owner = -1
		idle.equipment[uid].slot = -1
		var without := run_battle(from_snapshot(idle),encounter,seed_value,relics,formation)
		var drop: Dictionary = flow.visit_history[-1].get(&"part_drop",{})
		rows.append({"root_seed":seed_text,"node":node.id,"station":station,"snapshot":snapshot,
			"item":snapshot.equipment[uid].definition,"holder":owner,"item_uid":uid,"drop":drop,
			"replay_equal":matched,"with_item":actual,"unequipped":without,
			"marginal":marginal_hits(actual,without,"ally:%d" % holder_slot)})
		if outcome != &"victory" or station == 2: break
		if flow.phase == &"imprinting":
			var choice: Array = flow.workshop.pending_targets.front().duplicate()
			choice.append(flow.workshop.pending_mark)
			if not flow.workshop_action("forge",choice,flow.run_id,flow.visit_id,flow.shop.revision,bag.revision): return rows
		if drop.is_empty() or not flow.move_equipment(drop.instance,owner,0,bag.revision,flow.run_id): return rows
	return rows

func live_hashes() -> Dictionary:
	var files: Dictionary = helper.fingerprints()
	for file in ["scripts/run/run_flow_state.gd","scripts/run/expedition_rewards.gd","scripts/run/enemy_lineup.gd",
			"scripts/run/act_map_generator.gd","scripts/run/encounter_definition.gd","scripts/run/first_act_enemy_candidates.gd",
			"scripts/relics/relic_battle_runtime.gd","scripts/analysis/equipment_counterplay_report.gd"]:
		files["res://"+file] = FileAccess.get_sha256("res://"+file)
	return files

func current_report() -> Dictionary:
	var sources := live_hashes()
	var report := {"schema":"equipment-counterplay-live-v1","mode":"current","chapter":LIVE_ACT.resource_path,
		"engine":Engine.get_version_info().string,"source_sha256":sources,"controlled":controlled_options(),
		"scope":"conditional catalog and growth probes, plus real workshop openings; no reconstruction of 2026-12-03"}
	var original := {"growth":[]}
	for key in SERIES:
		original.growth.append(helper.growth_series(key[0],key[1],key[2],LIVE_ACT))
	var source_battles: int = helper.battles-report.controlled.size()
	report.growth = replay_growth(original)
	var comparisons := 0
	for series in report.growth: comparisons += series.paired_future_battles.size()
	report.current_validation = {"source_battles":source_battles,"paired_future_battles":comparisons}
	report.opening = []
	for i in 5:
		var label := "equipment-current-%d" % i
		var visits := current_opening(label)
		require(not visits.is_empty() and (visits.size()==2 or visits[-1].with_item.result != "ally"),"Opening did not settle: "+label)
		report.opening.append_array(visits)
	require(sources == live_hashes(),"Current input changed during replay")
	errors.append_array(helper.errors)
	report.errors = errors.duplicate()
	report.battles = helper.battles
	print("E2 current: %d controlled, %d source + exact replays, %d reward pairs, %d campaign visits" %
		[report.controlled.size(),source_battles,comparisons,report.opening.size()])
	return report

func generate() -> Dictionary:
	if not legacy: return current_report()
	var historical_before := helper.historical_hashes()
	var e1 := verified_json(E1_PATH,E1_SHA)
	var p1 := verified_json(P1_PATH,P1_SHA)
	var proof := verified_json(PROOF_PATH,PROOF_SHA)
	var manifest := verified_json(HISTORY_MANIFEST,HISTORY_MANIFEST_SHA)
	require(FileAccess.get_sha256(E1.ACT.resource_path) == CHAPTER_SHA,"Historical chapter configuration is pinned")
	if not errors.is_empty(): return {"errors":errors.duplicate(),"battles":0}
	require(e1.provenance.original_e1_sha256 == ORIGINAL_E1_SHA and manifest.sha256 == E1_SHA,"Reconstruction records original identity without claiming original bytes")
	require(proof.battles == 219 and proof.errors.is_empty(),"Preserved proof is the valid 219-battle E2 run")
	if not errors.is_empty(): return {"errors":errors.duplicate(),"battles":0}
	var before := hashes()
	var result := {"schema":"equipment-counterplay-v2","date":"2026-12-03","checkpoint":"a368cd7 historical fixtures / current implementation","engine":Engine.get_version_info().string,
		"historical_input_provenance":e1.provenance,
		"source_sha256":before,"candidate_version":factory.version(),"controlled":controlled_options()}
	print("E2 conditional B-A and equipment: %d battles" % helper.battles)
	result.growth = replay_growth(e1)
	if not errors.is_empty():
		errors.push_front("Legacy E1 replay incompatible: enemy rosters and battle rules have changed since 2026-12-03. Use the matching archived version and evidence. Run without --legacy for current mechanics.")
		return {"errors":errors.duplicate(),"battles":helper.battles}
	result.historical_validation = audit_preserved_growth(result.growth,proof)
	print("E2 selected reward replays: %d cumulative battles" % helper.battles)
	result.natural = natural_evidence(p1)
	result.natural_promotion = natural_promotion(p1)
	require(before == hashes(),"Dedicated inputs unchanged during report")
	require(historical_before == helper.historical_hashes(),"All historical inputs remain byte-identical")
	errors.append_array(helper.errors)
	result.errors = errors.duplicate()
	result.battles = helper.battles
	return result

func save(report: Dictionary, file_name: String = "report.json") -> bool:
	var directory := LEGACY_OUT if legacy else OUT
	if file_name != file_name.get_file(): return false
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory)) != OK: return false
	var file := FileAccess.open(directory+file_name,FileAccess.WRITE)
	if file == null: return false
	file.store_string(JSON.stringify(report,"\t" if legacy else "",true))
	return true
