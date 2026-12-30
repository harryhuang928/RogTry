extends RefCounted
## A repeatable build attempt. Uses only visible offers, earned materials and normal actions.
var errors: Array[String] = []
var equipped: Array[int] = []
var planned: Array[String] = ["C02","C02","C01","C02","C02","C14","C03","C14","C14","C14","C03","C03"]
var chosen := 0
var carry := -1
var link_kit := ""
var command_kit := false
var flex_kit := false
var issuer := -1
var striker := -1

func transact(flow: RunFlowState, action: String, data: Array) -> bool:
	var ok := flow.workshop_action(action,data,flow.run_id,flow.visit_id,flow.shop.revision,flow.shop.equipment.revision)
	if not ok: errors.append("Rejected "+action+str(data))
	return ok

# Fill the carry first when requested. Otherwise prefer the least equipped
# eligible teammate. Keep a duplicate in reserve when nobody can wear it.
static func recipient(bag: EquipmentInventory, uid: int, team: Array, preferred := -1) -> int:
	var best := -1
	var least := EquipmentInventory.SLOT_COUNT
	for member: int in team:
		var slot := bag.quick_slot(uid, member, false)
		if slot < 0 or not bag.conflict_for_move(uid, member, slot, true).is_empty(): continue
		if member == preferred: return member
		var count := 0
		for i in EquipmentInventory.SLOT_COUNT:
			if bag.at(member, i) >= 0: count += 1
		if count < least:
			best = member
			least = count
	return best

func shop(flow: RunFlowState, investment_order: Array = []) -> void:
	var store := flow.shop
	var order := [7,9,10,8,2,3,6,0,12,16,5,1,13,14,15,4,11]
	for attempts in 18:
		var best := -1
		var score := -1000
		for pos in store.offers.size():
			var q := store.quote(pos)
			if q.is_empty() or q.price>store.gold: continue
			var member := int(q.index)
			var known := store.owned.has(member)
			if not known and store.owned.size()>=5: continue
			if not known and member in [7,8,9,10] and carry!=-1: continue
			var rank := 25-order.find(member)
			if known: rank += 12 if store.owned.size()>=4 else -20
			if member in [7,8,9,10] and not known: rank += 60
			if member == carry: rank += 15
			if rank > score:
				best = pos
				score = rank
		if best<0 or (store.owned.size()<3 and score<15 and store.refresh_count<2):
			if store.refresh_cost()<=4 and store.gold>=int(store.rules.prices.C)+store.refresh_cost() and flow.refresh_shop(store.revision,flow.run_id): continue
			if best<0: break
		var q := store.quote(best)
		if not flow.buy_character(best,store.revision,flow.run_id,&"A" if q.needs_route else &""):
			errors.append("recruit")
			break
		if q.index in [7,8,9,10]: carry = q.index
	var team := flow.player_layout.values() if investment_order.is_empty() else investment_order.duplicate()
	if team.is_empty(): return
	var core: int = carry if carry in team else team[0]
	var bag := store.equipment
	if link_kit and not preload("res://tests/link_kits.gd").prepare(self,flow,team,core): return
	if command_kit and not _command(flow,team,core): return
	while flow.workshop.supplies>0:
		if not transact(flow,"claim",[planned[chosen%planned.size()]]): break
		chosen += 1
	while bag.loose_parts().size()>=2:
		if not transact(flow,"combine",bag.loose_parts().slice(0,2)): break
	for uid in bag.instances:
		var record: Dictionary = bag.instances[uid]
		if record.owner != -1 or bag.is_part(uid): continue
		var dest := recipient(bag, uid, team, core)
		if dest < 0: continue
		var slot := bag.quick_slot(uid, dest, false)
		if not flow.move_equipment(uid,dest,slot,bag.revision,flow.run_id):
			errors.append("wear " + record.definition)
			return
		equipped.append(uid)
	for key in ["basic","ultimate"]:
		for member in team:
			if flow.workshop.stamps==0: break
			if store.owned[member].get("imprints",{}).has(key): continue
			var unit := RecruitmentShop.make_recruit(flow.STARTER_ROSTER.characters[member],store.owned[member],&"plan")
			var priorities := ["蚀魔","震荡","守望","续战","接力","裂甲"] if member==core else ["守望","接力","震荡","续战","蚀魔","裂甲"]
			for mark: String in priorities:
				if flow.workshop.mark_error(store.owned,member,key,mark): continue
				if not preload("res://scripts/skills/workshop_patterns.gd").compatible(unit,key,mark): continue
				transact(flow,"forge",[member,key,mark])
				break

# Save free choices until the drops are known. Never inspect a future drop,
# enemy roll, or the probe results. All moves go through the player APIs.
func _command(flow: RunFlowState, team: Array, core: int) -> bool:
	if flow.visit_id == 0 or team.size() < 2: return false
	var bag := flow.shop.equipment
	if issuer < 0:
		var order := [core,2,5,1,12,11,9,10,7,8,3,0,15,14,16,4,6,13]
		for member: int in order:
			if member not in team: continue
			var unit := RecruitmentShop.make_recruit(flow.STARTER_ROSTER.characters[member],flow.shop.owned[member],&"cmd")
			if unit.get_ultimate_skill().deals_damage:
				striker = member
				break
		if striker < 0: return false
		# Some supports want an ally in front. Keep them out of the forward
		# command post when another suitable caster is already available.
		var casters := [12,11,15,2,1,5,0,3,14,13,7,8,9,10,4,6,16] if flex_kit else [4,6,11,16,15,12,1,0,3,13,14,2,5,7,8,9,10]
		for member in casters:
			if member != striker and member in team:
				issuer = member
				break
	if issuer < 0: return false
	if flow.workshop.stamps > 0 and not flow.shop.owned[issuer].get("imprints",{}).has("ultimate"):
		if not transact(flow,"forge",[issuer,"ultimate","传令"]): return false
	for member in [issuer,striker]:
		if bag.morale_bonus(member) >= 50: continue
		if flex_kit and member == striker and _relay_ready(bag): continue
		if bag.at(member, 0) >= 0 and bag.at(member, 1) >= 0 and bag.at(member, 2) >= 0: continue
		var available := {"C03":[],"C07":[],"C01":[],"C12":[]}
		for uid in bag.loose_parts():
			var id: String = bag.instances[uid].definition
			if id in available: available[id].append(uid)
		var needed := ["C07","C03" if not available.C03.is_empty() else "C07"]
		if flex_kit and member==striker and (not available.C01.is_empty() or not available.C12.is_empty()):
			needed = ["C01","C12"]
		var used := []
		var missing := []
		for kind in needed:
			if available[kind].is_empty(): missing.append(kind)
			else: used.append(available[kind].pop_front())
		if missing.size() > flow.workshop.supplies:
			if flow.act_index == 0 and flow.inspect_node(flow.current_node_id).row < 2: return false
			break
		for kind in missing:
			if not transact(flow,"claim",[kind]): return false
			chosen += 1
			used.append(bag.loose_parts().back())
		var destination := bag.quick_slot(used[0],member,true)
		if destination < 0: break
		for uid in used:
			if not flow.move_equipment(uid,member,destination,bag.revision,flow.run_id):
				errors.append("Opening item rejected")
				return false
	if flow.workshop.stamps > 0 and (bag.morale_bonus(striker) >= 50 or (flex_kit and _relay_ready(bag))) and not flow.shop.owned[striker].get("imprints",{}).has("ultimate"):
		if not transact(flow,"forge",[striker,"ultimate","蓄势"]): return false
	return true

func _relay_ready(bag: EquipmentInventory) -> bool:
	for item in bag.instances.values():
		if item.owner == striker and item.definition == "B01": return true
	return false
