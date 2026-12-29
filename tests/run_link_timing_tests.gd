extends "res://tests/run_rotation_routes.gd"
## Inspect the same turn with a single conditional item effect removed. Keep
## the base heal, morale effects, normal cooldowns and equipment stats intact.
var seen := 0
var tests := 0
var bad := 0
var seed_label := ""
var boss_id := ""

func check(ok: bool, label: String) -> void:
	tests += 1
	if not ok:
		bad += 1
		push_error("%s %s: %s" % [link_kit,seed_label,label])

func _initialize() -> void:
	policy = "selective"
	for spec in [["guard",52,"second_oathbreaker"],["guard",58,"third_relentless_warlord"],
		["care",19,"third_final_nexus"],["pursuit",36,"third_final_nexus"]]:
		link_kit = spec[0]
		seed_label = "act-one-%d" % spec[1]
		boss_id = spec[2]
		check(_campaign(seed_label),"Campaign complete")
	check(seen==4,"All selected battles reached through regular shop and map")
	print("LINK_TIMING_TESTS: %d checks, %d failures" % [tests,bad])
	quit(1 if bad else 0)

func _replay(layout: Dictionary, omit := "", relics: Array = []) -> BattleSimulation:
	var sim := BattleSimulation.new()
	sim.formation = flow.active_formation()
	sim.rules = flow.act.battle_rules
	var members := {}
	check(flow.is_player_layout_valid(layout,false,sim.formation.display_name),"Legal positions")
	for slot: int in layout: members[slot] = _recruit(layout[slot])
	var ids: Array[StringName] = []
	ids.assign(flow.relic_ids if relics.is_empty() else relics)
	check(sim.start(members,flow.current_encounter().create_party(),flow.battle_seed(),ids),"Same encounter")
	if omit:
		for u: BattleUnit in sim.units:
			if u.team_id==&"ally": u.team_gear.erase(omit)
	sim.run_to_end()
	return sim

func _medium_record(sim: BattleSimulation, encounter: EncounterDefinition) -> Dictionary:
	if String(encounter.id)==boss_id:
		seen += 1
		var layout := flow.player_layout.duplicate()
		var variant := _replay(layout,{"guard":"R06","care":"R03","pursuit":"R15"}[link_kit])
		var links := sim.events.filter(func(e): return e.type==&"team_link")
		print("LINK_CASE ",seed_label," ",sim.result," ",sim.action_number," vs ",variant.result," ",variant.action_number,
			" ",links.map(func(e):return [e.action,e.link,e.source,e.target]))
		if seed_label=="act-one-52":
			check(sim.result==&"enemy" and variant.result==&"ally","Faster charge is not always advantageous")
			check(links.any(func(e): return e.link==&"cover" and e.action==68),"Shared protection breaches the attacker")
			check(layout[2]==15 and 12 in flow.shop.owned and 12 not in layout.values(),"Available reserve")
			layout[2] = 12
			var swap := _replay(layout)
			check(swap.result==&"ally" and not swap.overtime_active,"A legal reserve breaks the stalemate")
			print("LINK_SWAP ",swap.action_number," actions, survivors ",_survivors(swap))
		elif seed_label=="act-one-58":
			check(sim.result==&"ally","Current deterministic relic offer")
			# Freeze the offer set from the old event ordering, explicitly separate
			# from the current campaign. No actual run inventory is rewritten.
			var prior := [&"counter_bastion",&"cleave_mark",&"ward_pact",&"guard_clasp"]
			var negative := _replay(layout,"",prior)
			var no_cover := _replay(layout,"R06",prior)
			var moved: int = layout[4]
			layout[4] = layout[6]
			layout[6] = moved
			var swap := _replay(layout,"",prior)
			check(negative.result==&"enemy" and no_cover.result==&"ally" and swap.result==&"ally","Historical chest: timing changes the value of cover")
			print("LINK_PRIOR ",negative.action_number," / ",no_cover.action_number," / ",swap.action_number)
		else:
			check(sim.result==&"ally" and variant.result==&"enemy","Removing the conditional effect alone reverses this win")
			if link_kit=="care": check(links.any(func(e): return e.link==&"rescue"),"Genuine ally healing clears control")
			else: check(links.any(func(e): return e.link==&"pursuit"),"Previously earned breach passes deeper into the same lane on a knockout")
	return super._medium_record(sim,encounter)
