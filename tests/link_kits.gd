extends RefCounted
## Spend actual supplies after seeing the second drop. Every attempt uses the
## same recruitment/position policy, including when the desired relic is absent.
const RELICS := {
	"mixed":[&"spirit_chime",&"binding_seal",&"cleave_mark",&"ward_pact",&"field_medicine"],
	"escort":[&"ward_pact",&"guard_clasp",&"reserve_ward"],
	"guard":[&"ward_pact",&"reserve_ward",&"guard_clasp"],
	"care":[&"spirit_chime",&"field_medicine"],
	"pursuit":[&"cleave_mark",&"crit_sigil"],
	"bind":[&"binding_seal",&"echo_hourglass"]
}
const PATTERNS := preload("res://scripts/skills/workshop_patterns.gd")

static func prepare(build: RefCounted, flow: RunFlowState, team: Array, core: int) -> bool:
	if flow.visit_id == 0 or team.size() < 2: return false
	if flow.act_index == 0 and flow.inspect_node(flow.current_node_id).row < 2: return false
	var other := team.duplicate()
	other.erase(core)
	var helper: int = other[0]
	var recipes: Array
	var marks: Array
	match build.link_kit:
		"mixed":
			# Adaptive to the visible core only. No future store or enemy reads.
			match core:
				8: # Rain can apply a breach across multiple targets.
					recipes = [["R15",core],["R10",helper]]
					marks = [["裂甲",helper],["蚀魔",core],["续战",-1]]
				9: # Put the boots on the actual stunner.
					recipes = [["B05",core],["R08",helper]]
					marks = [["蚀魔",core],["续战",helper],["守望",-1]]
				10: # Serin already supplies a shared ward.
					recipes = [["R06",core],["R03",helper]]
					marks = [["蚀魔",helper],["续战",core],["守望",-1]]
				_:
					recipes = [["R03",core],["R16",helper]]
					marks = [["续战",helper],["蚀魔",core],["守望",-1]]
		"escort":
			var protector := 16 if 16 in team else 13 if 13 in team else helper
			recipes = [["R12",protector],["R06",protector]]
			marks = [["续战",protector],["蚀魔",core],["裂甲",-1]]
		"guard":
			var protector := 10 if 10 in team else 14 if 14 in team else helper
			var lead := core if protector != core else helper
			recipes = [["R06",protector],["E03",lead]]
			marks = [["守望",protector],["蚀魔",lead],["震荡",-1]]
		"care":
			recipes = [["R03",core],["R16",helper]]
			marks = [["续战",helper],["蚀魔",core],["守望",-1]]
		"pursuit":
			recipes = [["R15",core],["R09",helper]]
			marks = [["裂甲",helper],["蚀魔",core],["震荡",-1]]
		"bind":
			recipes = [["R08",core],["B05",helper]]
			marks = [["震荡",helper],["蚀魔",core],["裂甲",-1]]
	for recipe: Array in recipes:
		if not _craft(build,flow,recipe[0],recipe[1]): break
	for plan: Array in marks:
		if flow.workshop.stamps <= 0: break
		var mark: String = plan[0]
		var candidates: Array = [plan[1]] if plan[1] >= 0 else team
		if flow.shop.owned.values().any(func(v): return mark in v.get("imprints",{}).values()): continue
		for member: int in candidates:
			if flow.workshop.mark_error(flow.shop.owned,member,"basic",mark): continue
			var unit := RecruitmentShop.make_recruit(flow.STARTER_ROSTER.characters[member],flow.shop.owned[member],&"plan")
			if not PATTERNS.compatible(unit,"basic",mark): continue
			if not build.transact(flow,"forge",[member,"basic",mark]): return false
			break
	return true

static func _craft(build: RefCounted, flow: RunFlowState, id: String, member: int) -> bool:
	var bag := flow.shop.equipment
	for item: Dictionary in bag.instances.values():
		if item.definition == id and item.owner == member: return true
	var available := bag.loose_parts()
	var used := []
	var missing := []
	for part: String in preload("res://scripts/ui/recipe_guide.gd").components(id):
		var pos := available.find_custom(func(uid): return bag.instances[uid].definition == part)
		if pos < 0: missing.append(part)
		else: used.append(available.pop_at(pos))
	if missing.size() > flow.workshop.supplies or bag.at(member,2) >= 0: return false
	for part in missing:
		if not build.transact(flow,"claim",[part]): return false
		build.chosen += 1
		used.append(bag.loose_parts().back())
	var slot := bag.quick_slot(used[0],member,false)
	for uid: int in used:
		if not flow.move_equipment(uid,member,slot,bag.revision,flow.run_id):
			build.errors.append("Failed to craft " + id)
			return false
	return true
