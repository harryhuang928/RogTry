extends SceneTree
## Paired campaigns including real retries. Never use a combat roll to pick an action.
## --seeds=16 --start=0 --tag=batch [--policy=stable] [--difficulty=0]
## fixed   original buyer and cross with front guard
## blind   random affordable recruits and legal slots, same crafting plan
## adaptive   buy reserves, select team and align with visible enemy skills
## stable   same adaptive buyer and positioning, keep the first five fighters
## five   skip all reserve purchases but still reposition the first five
## anchor / selective   same investment in the original five, selective may
## substitute one matching specialist for the least invested fighter.
## flex   also hire a second medium and switch according to the current enemy
## --control-kit   flex / selective / anchor, use control synergies on Zhuli when available
const FIRST := preload("res://data/run/first_act.tres")
const SECOND := preload("res://scripts/run/second_act_content.gd")
const THIRD := preload("res://scripts/run/third_act_content.gd")
const FIXED := preload("res://tests/expedition_route.gd")
const OUT := "res://.godot/rotation-routes/"
const ROSTER := RunFlowState.STARTER_ROSTER
var acts: Array[ActDefinition] = [FIRST, SECOND.create_act(), THIRD.create_act()]
var policy: String
var build: FIXED
var rng := RandomNumberGenerator.new()
var route: Array[Dictionary]
var flow: RunFlowState
var chapters: Array[Dictionary]
var route_difficulty := 0
# --command-kit reserves two adjacent slots and spends player resources for
# an early ultimate. --paired additionally replays with the stamp disabled.
# --flex-kit pairs C01 with C12 for B01 and lets a support cast from behind
# the lead counter when the current order would punish forcing the combo.
var flex_kit := "--flex-kit" in OS.get_cmdline_user_args()
var respect_order := "--respect-order" in OS.get_cmdline_user_args() or flex_kit
var command_kit := "--command-kit" in OS.get_cmdline_user_args() or flex_kit
var control_kit := false
# --link-kit=guard|care|pursuit|bind|escort|mixed  --paired replays only affected fights.
const KITS := preload("res://tests/link_kits.gd")
var link_kit := ""

class WithoutLinks extends "res://scripts/battle/team_links.gd":
	func protect(_target: BattleUnit, _charge: Dictionary) -> void: pass
	func on_immune(_protected: Array[BattleUnit], _charge: Dictionary, _attacker: BattleUnit) -> void: pass
	func after_hits(_attacker: BattleUnit, _hits: Array[Dictionary]) -> void: pass
	func on_heal(_owner: BattleUnit, _target: BattleUnit, _hp: int, _mark: String) -> void: pass
	func rescue(_patient: BattleUnit, _source: BattleUnit, _provider: String) -> void: pass
	func on_bound(_owner: BattleUnit, _target: BattleUnit) -> void: pass
	func strip_guard(_owner: BattleUnit, _target: BattleUnit, _mark: String) -> void: pass

var audit := "--paired" in OS.get_cmdline_user_args()
const MEDIA := [7,8,9,10]


# Install before the entry phase, including the first enemy drum, in the
# isolated control battle only.
class ControlBattle extends BattleSimulation:
	func _begin_round() -> void:
		if round_number == 0:
			effects.links = WithoutLinks.new()
			effects.links.setup(self)
		super._begin_round()

func _initialize() -> void:
	var count := 5
	var start := 0
	var tag := "results"
	var policies := ["fixed","blind","adaptive"]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="): count = int(arg.get_slice("=",1))
		if arg.begins_with("--start="): start = int(arg.get_slice("=",1))
		if arg.begins_with("--tag="): tag = arg.get_slice("=",1).validate_filename()
		if arg.begins_with("--policy="): policies = [arg.get_slice("=",1)]
		if arg.begins_with("--difficulty="): route_difficulty = int(arg.get_slice("=",1))
		if arg == "--control-kit": control_kit = true
		if arg.begins_with("--link-kit="): link_kit = arg.get_slice("=",1)
	if link_kit and (link_kit not in KITS.RELICS or command_kit or control_kit):
		push_error("Expected one --link-kit=guard|care|pursuit|bind|escort|mixed")
		quit(1)
		return
	if route_difficulty < 0 or route_difficulty > 100 or count <= 0 or start < 0 or policies[0] not in ["fixed","blind","adaptive","stable","flex","anchor","selective","five"] or (control_kit and policies[0] not in ["selective","anchor","flex"]):
		push_error("Expected --seeds=N and optional --policy=fixed|blind|adaptive|stable|flex|anchor|selective|five [--control-kit for flex, anchor or selective]")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var report := {}
	for name in policies:
		policy = name
		var cleared := [0,0,0]
		var runs := []
		var battles := 0
		var swaps := 0
		var bare_swaps := 0
		var reposition := 0
		var shop_totals := []
		for i in range(start,start+count):
			var label := "act-one-%d" % i
			if not _campaign(label):
				push_error("%s %s phase=%s visit=%s %s %s" % [name,label,flow.phase,flow.visit_id,flow.last_error,build.errors])
				quit(1)
				return
			for act in flow.cleared_act_ids.size(): cleared[act] += 1
			battles += route.size()
			for j in range(1,route.size()):
				var prior: Dictionary = route[j-1].party
				if prior.size() < 5 or prior == route[j].party: continue
				var arrivals := []
				for member in route[j].party.values():
					if member not in prior.values(): arrivals.append(member)
				if arrivals.is_empty(): reposition += 1
				else:
					swaps += 1
					for member in arrivals:
						if member in route[j].bare:
							bare_swaps += 1
							break
			for act in chapters.size():
				if act >= shop_totals.size(): shop_totals.append({"runs":0})
				var total: Dictionary = shop_totals[act]
				total.runs += 1
				for key in chapters[act]: total[key] = int(total.get(key,0)) + chapters[act][key]
			runs.append({"seed":label,"cleared":flow.cleared_act_ids.size(),"roster":flow.shop.owned.keys(),
				"shops":chapters,"battles":route,"hearts":flow.hearts,"gold":flow.shop.gold,"relics":flow.relic_ids.duplicate()})
		report[name] = {"difficulty":route_difficulty,"cleared":cleared,"battles":battles,"runs":runs,"swaps":swaps,
			"bare_swaps":bare_swaps,"reposition":reposition,"shop_totals":shop_totals}
		print("ROUTE ",name," difficulty=",route_difficulty," n=",count," cleared=",cleared," battles=",battles,
			" swaps=",swaps," bare=",bare_swaps," reposition=",reposition)
	var file := FileAccess.open(OUT + tag + ".json",FileAccess.WRITE)
	if file == null:
		push_error("Cannot write %s.json" % tag)
		quit(1)
		return
	file.store_string(JSON.stringify(report))
	file.close()
	quit()


func _campaign(label: String) -> bool:
	flow = RunFlowState.new()
	route = []
	chapters = []
	var grades := {}
	var cursor := 0
	build = FIXED.new()
	build.link_kit = link_kit
	build.command_kit = command_kit
	build.flex_kit = flex_kit
	rng.seed = ("policy:" + label).hash()
	if not flow.start_campaign(acts,label,route_difficulty): return false
	for visit in 250:
		match flow.phase:
			&"won", &"lost":
				_record_shop(cursor,grades)
				return true
			&"choosing_relic":
				var relic := &"war_banner" if flow.act_index == 0 else &"counter_bastion"
				if flow.opening_relic_choices.is_empty(): return false
				if relic not in flow.opening_relic_choices: relic = flow.opening_relic_choices[0]
				if not flow.choose_opening_relic(relic,flow.run_id,flow.visit_id): return false
			&"between_acts":
				_record_shop(cursor,grades)
				cursor = flow.shop.transactions.size()
				if not flow.advance_act(flow.run_id,flow.act.id): return false
			&"imprinting":
				var choice: Array = flow.workshop.pending_targets.front().duplicate()
				choice.append(flow.workshop.pending_mark)
				if not flow.workshop_action("forge",choice,flow.run_id,flow.visit_id,flow.shop.revision,flow.shop.equipment.revision): return false
			&"shopping":
				if policy == "blind" and not _buy_blind(): return false
				if control_kit and not _prepare_control_kit(): return false
				var core := flow.shop.owned.keys().slice(0,5)
				build.shop(flow,core if core.size()==5 and policy in ["anchor","selective","five"] else [])
				if policy == "flex" and not _second_medium(): return false
				if policy in ["adaptive","stable","flex","anchor","selective"] and not _buy_reserves(): return false
				if not build.errors.is_empty() or not flow.close_shop(flow.shop.revision,flow.run_id): return false
			&"choosing":
				var available := flow.get_available_nodes()
				var dest := available[0]
				for node in available:
					if flow.inspect_node(node).map_type == &"unknown":
						dest = node
						break
				if not flow.enter_node(dest): return false
			&"in_room":
				var event := flow.current_event()
				if event and event.choice_kind != &"" and flow.event_result_text.is_empty():
					if not _take_event(false): return false
				if flow.phase == &"imprinting": continue
				if not flow.complete_room(flow.make_result(&"completed")): return false
			&"preparing_battle":
				if not _battle(): return false
			_: return false
	return false


# Both replays consume a single enabled option from the displayed trays.
# Keep a build's matching relic when available. Otherwise consider an
# immediate opening/extra-action item, with no information from future rooms.
func _take_event(random_choice: bool) -> bool:
	var options := flow.event_choices().filter(func(option): return option.enabled)
	if options.is_empty(): return false
	var selected: Dictionary = options[0]
	var cache := flow.current_event().choice_kind == &"expedition_cache"
	if random_choice:
		selected = options[rng.randi_range(0, options.size() - 1)]
	else:
		for option: Dictionary in options:
			if link_kit and option.get("relic_id", &"") in KITS.RELICS[link_kit]:
				selected = option
				break
			if option.id == &"equipment": selected = option
			if not cache or not option.has("equipment_ids"): continue
			var item: String = option.equipment_ids[0]
			if item not in ["R12", "E05", "B02", "B01", "B05"]: continue
			var bag := flow.shop.equipment
			var carry := build.carry
			if carry not in flow.player_layout.values(): continue
			var has_space := false
			var already_worn := false
			for slot in EquipmentInventory.SLOT_COUNT:
				var worn := bag.at(carry, slot)
				if worn < 0: has_space = true
				elif bag.instances[worn].definition == item: already_worn = true
			if has_space and not already_worn:
				selected = option
				break
	if not flow.choose_event(selected.id, flow.run_id, flow.visit_id): return false
	if not cache or not selected.has("equipment_ids"): return true
	var reward: Dictionary = flow.visit_history[-1].get(&"finished_reward", {})
	if reward.get("definition", "") != selected.equipment_ids[0]: return false
	var inventory := flow.shop.equipment
	var uid := int(reward.instance)
	var member := FIXED.recipient(inventory, uid, flow.player_layout.values(), -1 if random_choice else build.carry)
	if member < 0: return true
	return flow.move_equipment(uid, member, inventory.quick_slot(uid, member, false), inventory.revision, flow.run_id)


# Count actual transactions since entering this chapter. Grades are cumulative
# at chapter end (or defeat).
func _record_shop(cursor: int, grades: Dictionary) -> void:
	var row := {"hires":0,"events":0,"promotions":0,"replacements":0,"owned":flow.shop.owned.size(),
		"C":0,"B":0,"A":0,"S":0,"A_or_higher":0}
	for tx in flow.shop.transactions.slice(cursor):
		if not tx.has("purchased_grade"): continue
		if tx.get("source","") == "event": row.events += 1
		elif not grades.has(tx.index): row.hires += 1
		elif grades[tx.index] == tx.purchased_grade: row.promotions += 1
		else: row.replacements += 1
		grades[tx.index] = tx.result.grade
	for record in flow.shop.owned.values():
		row[RecruitmentShop.GRADES[record.grade]] += 1
		if record.grade >= 2: row.A_or_higher += 1
	chapters.append(row)


func _formation() -> bool:
	if policy == "blind":
		var masks := FormationDefinition.PATTERNS.keys()
		var pattern: String = masks[rng.randi_range(0,masks.size()-1)]
		var candidates := flow.shop.owned.keys()
		var slots: Array = FormationDefinition.PATTERNS[pattern].duplicate()
		var chosen := {}
		while not candidates.is_empty() and not slots.is_empty():
			var member: int = candidates.pop_at(rng.randi_range(0,candidates.size()-1))
			var slot: int = slots.pop_at(rng.randi_range(0,slots.size()-1))
			chosen[slot] = member
			if not flow.is_player_layout_valid(chosen,false,pattern):
				chosen.erase(slot)
				slots.append(slot)
		return flow.begin_battle(pattern,chosen)
	if policy in ["adaptive","stable","flex","anchor","selective","five"]: return _respond()
	var layout := flow.player_layout.duplicate()
	var guard: Variant = layout.find_key(0)
	if guard != null:
		if layout.has(2): layout[guard] = layout[2]
		else: layout.erase(guard)
		layout[2] = 0
	return flow.begin_battle("十字阵",layout)


# Random among affordable offers, keeping one spirit and five usable recruits.
# Spend before using the same workshop routine, leaving it no recruitment choices.
func _buy_blind() -> bool:
	var shop := flow.shop
	for attempt in 100:
		var positions := []
		for pos in shop.offers.size():
			var q := shop.quote(pos)
			if q.is_empty() or q.price > shop.gold: continue
			if not shop.owned.has(q.index):
				if shop.owned.size() >= 5: continue
				if q.index in [7,8,9,10] and build.carry >= 0: continue
			positions.append(pos)
		if positions.is_empty():
			if shop.refresh_cost() <= 4 and shop.gold >= int(shop.rules.prices.C)+shop.refresh_cost() and flow.refresh_shop(shop.revision,flow.run_id): continue
			return true
		var pos: int = positions[rng.randi_range(0,positions.size()-1)]
		var q := shop.quote(pos)
		var path := (&"A" if rng.randf() < 0.5 else &"B") if q.needs_route else &""
		if not flow.buy_character(pos,shop.revision,flow.run_id,path): return false
		if q.index in [7,8,9,10]: build.carry = q.index
	return false


# The original buyer tops up five first. Invest surplus in counters and backups.
func _buy_reserves() -> bool:
	var shop := flow.shop
	if shop.owned.size() < 5: return true
	for member in [7,9,8,10,12,16,11,2,5,15,3,0,6,4,1,13,14]:
		if member in [7,8,9,10] and build.carry >= 0: continue
		if shop.owned.has(member) or shop.owned.size() >= 9: continue
		for pos in shop.offers.size():
			var q := shop.quote(pos)
			if q.is_empty() or q.index != member or q.price > shop.gold or q.price > int(shop.rules.prices.B): continue
			if not flow.buy_character(pos,shop.revision,flow.run_id): return false
			if member in [7,8,9,10]: build.carry = member
			break
	return true


func _worn(member: int) -> int:
	var count := 0
	for record in flow.shop.equipment.instances.values():
		if record.owner == member: count += 1
	return count


# Buy only a visible affordable card. Never refresh just to force a particular
# second medium. Keep the first five slots, then spend the same reserve budget.
func _second_medium() -> bool:
	var shop := flow.shop
	if flow.player_layout.size() < 5 or shop.owned.size() >= 9: return true
	if shop.owned.keys().filter(func(i: int): return i in MEDIA).size() != 1: return true
	for pos in shop.offers.size():
		var q := shop.quote(pos)
		if q.is_empty() or q.index not in MEDIA or shop.owned.has(q.index): continue
		if q.price <= mini(shop.gold, int(shop.rules.prices.B)): return flow.buy_character(pos,shop.revision,flow.run_id)
	return true


func _prepare_control_kit() -> bool:
	if not flow.shop.owned.has(9): return true
	# The first material is already C02. Pair it with C07 for R08 and then
	# C07 + C12 for B05. Never alter gear already acquired or move it for free.
	if build.chosen == 1 and build.carry == 9:
		for i in [1,2]: build.planned[i] = "C07"
		build.planned[3] = "C12"
	if flow.workshop.stamps == 0 or flow.shop.owned[9].get("imprints",{}).has("basic"): return true
	if not flow.workshop.mark_error(flow.shop.owned,9,"basic","震荡").is_empty(): return true
	return build.transact(flow,"forge",[9,"basic","震荡"])


func _medium_score(member: int, order: String, effects: Array, size: int) -> int:
	var score := int(flow.shop.owned[member].grade)*2 + mini(_worn(member),1)
	match member:
		7: # Amy's action chains can spend wards and pursue revivals.
			score += 9 if order == "ward" or &"ward" in effects else 3
			if &"rebirth" in effects: score += 4
		8: # Rain gains souls per target and deals physical damage.
			score += 9 if order == "mirror" else 0
			if size >= 7: score += 4
		9: # Stun interrupts an exposed commander. Wards can block the hit.
			if order == "ward": return score - 4
			if order in ["iron","triage"]: score += 7
			if &"extra" in effects or &"drain" in effects or &"heal" in effects: score += 4
		10: # Serin's shared wards can cover the opening burst.
			if order == "drum" or &"damage" in effects or &"initiative" in effects: score += 8
			if size >= 6: score += 3
	return score


func _recruit(index: int) -> RunUnit:
	var definition: CharacterDefinition = ROSTER.characters[index]
	var unit := RecruitmentShop.make_recruit(definition,flow.shop.owned[index],StringName("ally:%s" % definition.definition_id))
	flow.shop.equipment.apply_to(unit,index)
	return unit


# Read only previewable stats, skill effects and buffs. Focus on one dangerous row;
# the immediate-back support goes behind a damage dealer whenever available.
func _respond() -> bool:
	var encounter := flow.current_encounter()
	var order: String = encounter.order.get("kind","")
	var enemy := encounter.create_party()
	var effects := encounter.battle_buffs.duplicate()
	var pressure := [0.0,0.0,0.0]
	for slot: int in enemy:
		var unit: RunUnit = enemy[slot]
		var stats := unit.get_stats()
		var lane := FormationDefinition.row_of(slot)
		pressure[lane] += maxi(stats.magic_attack,stats.physical_attack)*unit.get_ultimate_skill().multiplier
		for binding in unit.get_bindings():
			var kind := binding.effect.kind
			if kind not in effects: effects.append(kind)
			if kind in [&"stun",&"drain",&"extra",&"spirit_seal",&"ultimate_seal",&"heal"]: pressure[lane] += 18000
	var control := &"stun" in effects or &"spirit_seal" in effects or &"ultimate_seal" in effects
	var burst := &"extra" in effects or &"damage" in effects or &"initiative" in effects
	var sustain := &"heal" in effects or &"triage" in effects or &"vitality" in effects
	var weight := [3,2,6,7,3,4,6,10,10,10,10,2,6,2,3,2,2]
	if control:
		weight[16] += 8
		weight[13] += 5
	if burst:
		weight[0] += 5
		weight[14] += 3
	if burst or &"drain" in effects or &"fervor" in effects: weight[15] += 7
	if &"drain" in effects: weight[4] += 8
	if sustain:
		weight[12] += 5
		weight[5] += 3
	if &"ward" in effects or &"shared_ward" in effects:
		weight[11] += 8
	match order:
		"mirror","triage": weight[12] += 16
		"drum": weight[16] += 20
		"ward": weight[11] += 20
	var team := flow.shop.owned.keys()
	if policy in ["anchor","selective","five"]:
		team = team.slice(0,5)
		var tool: int = {"ward":11, "drum":16, "triage":12, "mirror":12}.get(order,-1)
		if policy == "selective" and tool not in team and flow.shop.owned.has(tool):
			var candidate := -1
			var least := INF
			for member: int in team:
				if member in MEDIA: continue
				var record: Dictionary = flow.shop.owned[member]
				var investment: int = int(record.grade)*3 + _worn(member)*4 + record.get("imprints",{}).size()*2
				if investment < least:
					candidate = member
					least = investment
			if candidate != -1:
				team.erase(candidate)
				team.append(tool)
	if policy == "stable":
		# RunFlowState auto-fills empty slots in purchase order. As soon as
		# five legal members are deployed it leaves all later recruits benched.
		team = team.filter(func(member: int): return member in flow.player_layout.values())
	var damage := {}
	var spirit := -1
	var spirit_scores := {}
	for member: int in team:
		var unit := _recruit(member)
		var attack := unit.get_basic_skill().prepare(unit.get_stats())
		var physical := attack.damage_type == AttackPayload.DamageType.PHYSICAL
		var matches_order := (physical and order == "mirror") or (not physical and order == "iron")
		var record: Dictionary = flow.shop.owned[member]
		weight[member] += int(record.grade)*3 + _worn(member)*4 + record.get("imprints",{}).size()*2
		if matches_order: weight[member] += 4
		if member in MEDIA:
			spirit_scores[member] = _medium_score(member,order,effects,enemy.size()) if policy == "flex" else weight[member]
			if spirit == -1 or spirit_scores[member] > spirit_scores[spirit]: spirit = member
		damage[member] = attack.base_power*(1.8 if matches_order else 1.0) + 2500*_worn(member)
		if member in [4,6,16]: damage[member] *= 0.35
	if policy == "flex" and spirit >= 0: weight[spirit] += 6
	for member in MEDIA:
		if member != spirit: team.erase(member)
	team.sort_custom(func(a: int,b: int): return weight[a] > weight[b])
	# Each of the chosen patterns can use at least one adjacent support.
	# Leave the next one on the bench when independent units are available.
	var support := -1
	for member in team.duplicate():
		if member not in [4,6,16]: continue
		if support == -1: support = member
		elif team.size() > 5: team.erase(member)
	team = team.slice(0,5)
	var size := team.size()
	var leader: int = team[0]
	for member: int in team:
		if damage[member] > damage[leader]: leader = member
	if policy == "flex" and 9 in team and order in ["iron","triage","mirror"]: leader = 9
	team.erase(leader)
	var focus := pressure.find(pressure.max()) if order.is_empty() else FormationDefinition.row_of(encounter.order.slot)
	var pattern: String = ["燕尾阵","十字阵","右弧阵"][focus]
	var pair := [leader]
	if not team.is_empty():
		var other: int = team[0]
		for member: int in team:
			if damage[member] > damage[other]: other = member
		if order == "drum" and 16 in team: pair.append(16)
		elif order == "ward" and 11 in team: pair.push_front(11)
		elif order == "mirror" and 12 in team: pair.push_front(12)
		elif order == "triage" and 12 in team: pair.append(12)
		elif order in ["drum","ward"] or order.is_empty(): pair.push_front(other)
		else: pair.append(other)
		for member: int in pair: team.erase(member)
	var layout := {}
	for i in pair.size(): layout[focus+1+3*i] = pair[i]
	# Cross can have three units on the focus row. On a wing, use the other
	# aligned pair to prevent a support from standing in front of its ally.
	var rear: int = [6,8,7][focus]
	if support in team and (focus == 1 or team.size() > 1):
		layout[rear] = support
		team.erase(support)
		if focus != 1: layout[rear-3] = team.pop_front()
	elif focus == 1 and not team.is_empty(): layout[8] = team.pop_front()
	for slot in FormationDefinition.PATTERNS[pattern]:
		if not layout.has(slot) and not team.is_empty(): layout[slot] = team.pop_front()
	if layout.size() != size: return false
	var use_pair := not respect_order or order.is_empty() or order=="iron"
	if command_kit and use_pair and build.issuer in layout.values() and build.striker in layout.values():
		for i in 2:
			var member: int = [build.issuer,build.striker][i]
			var destination := focus+1+3*i
			var origin: int = layout.find_key(member)
			layout[origin] = layout[destination]
			layout[destination] = member
	elif command_kit and respect_order and build.issuer in layout.values():
		# Leave the leader's lane intact. If a second lane can link up,
		# let it benefit from the command regardless of its recipient.
		var issuer_slot: int = layout.find_key(build.issuer)
		if FormationDefinition.row_of(issuer_slot) != focus and issuer_slot >= 4 and layout.has(issuer_slot-3):
			layout[issuer_slot] = layout[issuer_slot-3]
			layout[issuer_slot-3] = build.issuer
	return flow.begin_battle(pattern,layout)


func _battle() -> bool:
	if not _formation(): return false
	var party := {}
	for slot in flow.player_layout:
		var index: int = flow.player_layout[slot]
		party[slot] = _recruit(index)
	var sim := BattleSimulation.new()
	sim.formation = flow.active_formation()
	sim.rules = flow.act.battle_rules
	var encounter := flow.current_encounter()
	if not sim.start(party,encounter.create_party(),flow.battle_seed(),flow.relic_ids): return false
	var outcomes := {&"ally": &"victory", &"enemy": &"defeat", &"draw": &"draw"}
	var result := flow.make_result(outcomes.get(sim.run_to_end(),&"error"))
	result.equipment_metrics = EquipmentInventory.battle_metrics(sim,ROSTER)
	var bare := []
	var grades := {}
	for member in flow.player_layout.values():
		if _worn(member) == 0: bare.append(member)
		grades[member] = flow.shop.owned[member].grade
	route.append({"act":flow.act_index+1,"row":flow.inspect_node(flow.current_node_id).row,
		"enemy":encounter.id,"buffs":encounter.battle_buffs,"party":flow.player_layout,
		"order":encounter.order,"bare":bare,"grades":grades,
		"owned":flow.shop.owned.size(),"gold":flow.shop.gold,"outcome":result.outcome,"actions":sim.action_number})
	route[-1].pattern = flow.active_formation().display_name
	route[-1].attempt = flow.battle_attempt
	route[-1].hearts_before = flow.hearts
	route[-1].relics = flow.relic_ids.duplicate()
	var opening := {"full":0,"command":0,"charge":0,"hand_off":0,"first_ko":0}
	var links := {}
	for event: Dictionary in sim.events:
		if event.type == &"team_link": links[event.link] = int(links.get(event.link,0))+1
		if event.round > 1: continue
		if event.type == &"imprint_triggered" and event.phase == "command": opening.command += 1
		if event.type not in [&"attack",&"skill"] or event.team != &"ally": continue
		if event.ultimate:
			opening.full += 1
			if event.morale_spent == 150:
				opening.charge += 1
				if event.extra_kind == &"imprint": opening.hand_off += 1
		for hit in event.targets:
			if hit.killed: opening.first_ko += 1
	route[-1].opening = opening
	if audit and command_kit and build.issuer in flow.player_layout.values() and flow.shop.owned[build.issuer].get("imprints",{}).get("ultimate","") == "传令":
		route[-1].without_command = _probe(flow.player_layout,route[-1].pattern,"command")
		route[-1].without_morale = _probe(flow.player_layout,route[-1].pattern,"energy")
	route[-1].rounds = sim.round_number
	route[-1].overtime = sim.overtime_active
	route[-1].links = links
	if link_kit:
		route[-1].kit = link_kit
		if audit and not links.is_empty():
			route[-1].survivors = _survivors(sim)
			route[-1].without_links = _probe(flow.player_layout,route[-1].pattern,"links")
	if audit and not link_kit and route.size()>1 and route[-2].party.size()==5 and flow.player_layout.size()==5:
		_compare_after_commit(route[-2],route[-1])
	if policy in ["flex","anchor","selective","five"]:
		route[-1].medium = _medium_record(sim,encounter)
	if not flow.await_result(result) or not flow.complete_room(result): return false
	route[-1].hearts_after = flow.hearts
	route[-1].income = flow.last_gold_reward
	return true


# This runs only after recording the real outcome. The decision routine never
# reads these fields. Each control gets an isolated snapshot with today's
# promotions, equipment, relics and battle seed. No room, RNG or shop is advanced.
func _compare_after_commit(prior: Dictionary, actual: Dictionary) -> void:
	var old: Dictionary = prior.party
	var now: Dictionary = actual.party
	var inactive := old.values().filter(func(i): return i not in now.values())
	var arrivals := now.values().filter(func(i): return i not in old.values())
	inactive.sort()
	arrivals.sort()
	var retained := now.duplicate()
	var stationary := old.duplicate()
	for i in arrivals.size():
		retained[now.find_key(arrivals[i])] = inactive[i]
		stationary[old.find_key(inactive[i])] = arrivals[i]
	actual.arrivals = arrivals
	actual.outgoing = inactive
	if retained != now:
		actual.without_rotation = _probe(retained,actual.pattern)
	if stationary != now or prior.pattern != actual.pattern:
		actual.without_position = _probe(stationary,prior.pattern)


func _probe(layout: Dictionary, pattern: String, omit := "") -> String:
	if not flow.is_player_layout_valid(layout,false,pattern):
		push_error("Invalid paired arrangement")
		return "error"
	var party := {}
	for slot in layout:
		var unit := _recruit(layout[slot])
		if omit == "command" and unit.imprints.get("ultimate") == "传令": unit.imprints.erase("ultimate")
		if omit == "energy": unit.entry_morale_bonus = 0
		party[slot] = unit
	var sim: BattleSimulation = ControlBattle.new() if omit == "links" else BattleSimulation.new()
	sim.rules = flow.act.battle_rules
	sim.formation = flow.act.formation.with_pattern(pattern)
	if not sim.start(party,flow.current_encounter().create_party(),flow.battle_seed(),flow.relic_ids):
		push_error(sim.last_error)
		return "error"
	var winner := sim.run_to_end()
	if omit == "links":
		route[-1].prior_actions = sim.action_number
		route[-1].prior_survivors = _survivors(sim)
	return {&"ally":"victory",&"enemy":"defeat",&"draw":"draw"}.get(winner,"error")

func _survivors(sim: BattleSimulation) -> int:
	return sim.units.filter(func(u): return u.team_id==&"ally" and u.is_alive()).size()


func _medium_record(sim: BattleSimulation, encounter: EncounterDefinition) -> Dictionary:
	for slot in flow.player_layout:
		var member: int = flow.player_layout[slot]
		if member not in MEDIA: continue
		var entity := StringName("ally:%d" % slot)
		var leader := StringName("enemy:%d" % encounter.order.get("slot",-1))
		var record := {"index":member,"actions":0,"souls":0,"transform":0,"controls":0,"leader_controls":0,
			"blocked":0,"max_chain_actions":0,"max_chain_transforms":0,"max_round_transforms":0,
			"marks":flow.shop.owned[member].get("imprints",{}).duplicate(),"gear":[]}
		var chain_actions := {}
		var chain_transforms := {}
		var round_transforms := {}
		for item in flow.shop.equipment.instances.values():
			if item.owner == member: record.gear.append(item.definition)
		for event in sim.events:
			match event.type:
				&"skill", &"attack":
					if event.actor != entity: continue
					record.actions += 1
					chain_actions[event.root_action] = int(chain_actions.get(event.root_action,0))+1
					record.max_chain_actions = maxi(record.max_chain_actions,chain_actions[event.root_action])
				&"spirit_souls_gained":
					if event.entity == entity: record.souls += event.amount
				&"spirit_transformed":
					if event.entity != entity: continue
					record.transform += 1
					chain_transforms[event.root_action] = int(chain_transforms.get(event.root_action,0))+1
					round_transforms[event.round] = int(round_transforms.get(event.round,0))+1
					record.max_chain_transforms = maxi(record.max_chain_transforms,chain_transforms[event.root_action])
					record.max_round_transforms = maxi(record.max_round_transforms,round_transforms[event.round])
				&"control_blocked":
					if event.owner == entity: record.blocked += 1
				&"control_applied":
					if event.owner == entity:
						record.controls += 1
						if event.target == leader: record.leader_controls += 1
		return record
	return {}
