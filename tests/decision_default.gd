extends RefCounted
## Build a playable squad using only visible offers and the caller's independent RNG.
const PATTERNS := preload("res://scripts/skills/workshop_patterns.gd")

func shop(flow: RunFlowState, rng: RandomNumberGenerator) -> bool:
	var store := flow.shop
	for attempt in 18:
		var team := flow.player_layout.values()
		var has_medium := team.any(_is_medium)
		var hires: Array[int] = []
		var upgrades: Array[int] = []
		for slot in store.offers.size():
			var offer := store.quote(slot)
			if offer.is_empty() or offer.price > store.gold: continue
			if offer.index in team:
				if offer.target_grade > store.owned[offer.index].grade: upgrades.append(slot)
			elif team.size() < 5 and not store.owned.has(offer.index):
				if not has_medium or not _is_medium(offer.index): hires.append(slot)
		var choices := hires if not hires.is_empty() else upgrades
		if choices.is_empty():
			# Same refresh ceiling and remaining gold as expedition_route.gd.
			var cost := store.refresh_cost()
			if cost > 4 or store.gold < 15 + cost or not store.has_refresh_candidates(): break
			if not flow.refresh_shop(store.revision,flow.run_id): return false
			continue
		var pos := choices[rng.randi_range(0,choices.size()-1)]
		var path := &""
		if store.quote(pos).needs_route: path = &"A" if rng.randi_range(0,1) == 0 else &"B"
		if not flow.buy_character(pos,store.revision,flow.run_id,path): return false
	var members := flow.player_layout.values()
	if members.is_empty(): return false
	return _equip(flow,members,rng) and _forge(flow,members,rng)

func _is_medium(index: int) -> bool:
	return RunFlowState.STARTER_ROSTER.characters[index].profession == CharacterDefinition.Profession.SPIRIT_MEDIUM

func _work(flow: RunFlowState, action: String, args: Array) -> bool:
	return flow.workshop_action(action,args,flow.run_id,flow.visit_id,flow.shop.revision,flow.shop.equipment.revision)

func _equip(flow: RunFlowState, members: Array, rng: RandomNumberGenerator) -> bool:
	var bag := flow.shop.equipment
	while flow.workshop.supplies > 0:
		var part: String = PATTERNS.PARTS[rng.randi_range(0,PATTERNS.PARTS.size()-1)]
		if not _work(flow,"claim",[part]): return false
	var parts := bag.loose_parts()
	while parts.size() >= 2:
		if not _work(flow,"combine",parts.slice(0,2)): return false
		parts = bag.loose_parts()
	var worn := {}
	for item: Dictionary in bag.instances.values():
		if item.owner >= 0: worn[item.owner] = int(worn.get(item.owner,0)) + 1
	for uid: int in bag.instances:
		if bag.instances[uid].owner >= 0 or bag.is_part(uid): continue
		var owner: int = members[0]
		for member: int in members:
			if worn.get(member,0) < worn.get(owner,0): owner = member
		var slot := bag.quick_slot(uid,owner,false)
		if slot < 0: break
		if not flow.move_equipment(uid,owner,slot,bag.revision,flow.run_id): return false
		worn[owner] = int(worn.get(owner,0)) + 1
	return true

func _forge(flow: RunFlowState, members: Array, rng: RandomNumberGenerator) -> bool:
	var owned := flow.shop.owned
	for skill: String in ["basic","ultimate"]:
		for member: int in members:
			if flow.workshop.stamps == 0: return true
			if owned[member].get("imprints",{}).has(skill): continue
			var unit := RecruitmentShop.make_recruit(RunFlowState.STARTER_ROSTER.characters[member],owned[member],&"default")
			if unit == null: return false
			var legal: Array[String] = []
			for mark: String in PATTERNS.MARKS:
				if not flow.workshop.mark_error(owned,member,skill,mark).is_empty(): continue
				if PATTERNS.compatible(unit,skill,mark): legal.append(mark)
			if legal.is_empty(): continue
			var selected := legal[rng.randi_range(0,legal.size()-1)]
			if not _work(flow,"forge",[member,skill,selected]): return false
	return true
