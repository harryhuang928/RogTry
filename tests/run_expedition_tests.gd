extends SceneTree
## Controlled combat comparisons, then reward and route transactions.
const ACT := preload("res://data/run/first_act.tres")
const SECOND := preload("res://scripts/run/second_act_content.gd")
const THIRD := preload("res://scripts/run/third_act_content.gd")
const EVENT := preload("res://scripts/run/event_choice_runtime.gd")
const ROSTER := RunFlowState.STARTER_ROSTER
var checks := 0
var failures := 0

func check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(reason)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	check(combat(),"combat executed")
	check(effects(),"all recipe effects checked")
	check(transactions(),"transactions executed")
	print("EXPEDITION_TESTS: %s checks, %s failures" % [checks, failures])
	quit(int(failures>0))

func fighter(id: String, speed: int, count := 1) -> RunUnit:
	var def: CharacterDefinition = ROSTER.characters[0].duplicate(true)
	def.build_path = ""
	def.entry_passives.clear()
	def.passive_skills.clear()
	def.base_stats.speed = speed
	def.base_stats.max_hp = 500000
	def.base_stats.physical_attack = 4000
	def.base_stats.magic_attack = 4000
	def.base_stats.physical_defense = 1000
	def.base_stats.magic_defense = 1000
	for field in UnitStats.RATE_FIELDS: def.base_stats.set(field,1.0 if field==&"hit_rate" else 0.0)
	for skill: AttackSkillDefinition in [def.basic_skill,def.ultimate_skill]:
		skill.bindings = []
		skill.deals_damage = true
		skill.scaling = AttackSkillDefinition.Scaling.MAGIC_ATTACK
		skill.multiplier = 1.0
		skill.target_keyword = TargetKeyword.from_data({"mode":"enemy","count":count})
	return RunUnit.create(def,id)

func battle(mark: String, gear: String, relics: Array[StringName], multi := false) -> BattleSimulation:
	var first := fighter("source",500,0 if multi else 1)
	var next := fighter("receiver",400)
	if mark: first.imprints["basic"] = mark
	var bag := EquipmentInventory.new()
	if gear:
		var uid := bag.acquire(gear)
		var index := 0 if gear in ["B05","R06"] else 1
		var wearer := first if index == 0 else next
		check(bag.move(uid,index,0,{index:{}},bag.revision),"wear item")
		bag.apply_to(wearer,index)
		bag.apply_to(wearer,index)
		check(wearer.item_bindings.size()==1,"repeated preview does not multiply triggers")
	var sim := BattleSimulation.new()
	sim.formation = ACT.formation
	sim.rules = ACT.battle_rules
	var foes := {2:fighter("foe",100)}
	if multi: foes[4]=fighter("second",90)
	check(sim.start({2:first,4:next},foes,1326,relics),"controlled simulation")
	for step in 8:
		if sim.phase==&"running": sim.step()
	return sim

func second_hit(sim: BattleSimulation) -> Dictionary:
	for e in sim.events:
		if e.type == &"attack" and e.team == &"ally" and e.actor_slot == 4: return e
	return {}

func combat() -> bool:
	var base := second_hit(battle("","E02",[]))
	var tagged := second_hit(battle("蚀魔","E02",[]))
	check(not base.is_empty() and not tagged.is_empty(),"both attacks occur")
	check(tagged.hp_lost > base.hp_lost and tagged.resolution.get("followup_damage",0)>0 and base.resolution.get("followup_damage",0)==0,"teammate imprint unlocks staff damage")
	var spread := battle("","E02",[&"cleave_mark"],true)
	check(second_hit(spread).resolution.get("followup_damage",0)>0,"multi-hit relic enables staff on another role")
	var chained := battle("震荡","B05",[&"binding_seal",&"followthrough_badge"])
	for category in [&"control_applied",&"extra_action_granted",&"relic_support"]:
		check(chained.events.any(func(e): return e.type==category),"stun feeds boots and ally: "+category)
	for id in [&"binding_seal",&"followthrough_badge"]:
		check(chained.events.any(func(e): return e.type==&"relic_triggered" and e.relic_id==id),"chain reaches "+id)
	check(chained.events.filter(func(e):return e.type==&"extra_action_granted").size()==1,"one extra, no recursion")
	var ward := battle("守望","R06",[&"ward_pact"])
	check(ward.events.any(func(e):return e.type==&"keyword_effect" and "守护者徽章" in String(e.binding) and e.applied),"shield used -> ally morale")
	check(ward.events.any(func(e):return e.type==&"relic_triggered" and e.relic_id==&"ward_pact"),"shield used -> relic shields second ally")
	print("Magic ally hit without / with inscription: ",base.hp_lost," / ",tagged.hp_lost)
	return true

func effects() -> bool:
	# Isolate every recipe with its actual event type and inspect the beneficiary.
	const P := preload("res://scripts/skills/workshop_patterns.gd")
	var seen := {}
	for key: String in P.GEAR:
		var sim := BattleSimulation.new()
		sim.formation = ACT.formation
		sim.rules = ACT.battle_rules
		var source := fighter("equipped",500)
		var bag := EquipmentInventory.new()
		var uid := bag.acquire(key)
		check(bag.move(uid,0,0,{0:{}},bag.revision),"equip "+key)
		bag.apply_to(source,0)
		check(sim.start({2:source,4:fighter("friend",400)},{2:fighter("victim",100)},125),"start "+key)
		var a := sim.get_unit(&"ally",2)
		var b := sim.get_unit(&"ally",4)
		var target := sim.get_unit(&"enemy",2)
		a.lose_hp_directly(150000)
		b.lose_hp_directly(180000)
		var ctx := {"target":target,"primary":target,"ultimate":true,"extra":true,"kills":1}
		var runtime := sim.effects
		var hp := a.current_hp
		var hp_b := b.current_hp
		var morale := b.current_morale
		match key:
			"E01","E02":
				var status := "armor_down" if key=="E01" else "magic_down"
				runtime.state(target)[status] = {"amount":0.2,"expires":1}
				runtime.emit(&"damage",a,ctx)
				seen[key] = ctx.get("damage_bonus",0)==0.25 if key=="E01" else ctx.get("followup_damage",0)>0
				if key=="E02":
					var next := {"target":target,"primary":target,"extra":true}
					runtime.emit(&"damage",a,next)
					check(not next.has("followup_damage"),"A second attack in one chain cannot repeat staff damage")
					runtime.begin_chain()
					runtime.emit(&"damage",a,next)
					check(next.get("followup_damage",0)>0,"A new chain refreshes the equipped staff")
			"B01","R08":
				if key=="R08": target.add_status(BattleUnit.StatusEffect.CONTROL,&"fixture")
				runtime.emit(&"damage",a,ctx)
				seen[key] = ctx.get("damage_bonus",0)==0.3 if key=="B01" else ctx.get("followup_damage",0)>0
			"R07":
				ctx.target_count = 1
				runtime.emit(&"damage",a,ctx)
				seen[key] = ctx.get("damage_bonus",0)==0.2
			"B03":
				runtime.emit(&"after",a,ctx)
				seen[key] = b.current_hp>hp_b
			"R09","R10":
				ctx.ultimate = false
				runtime.emit(&"hit",a,ctx)
				seen[key] = runtime.state(target).has("armor_down" if key=="R09" else "magic_down")
			"R03","R15","R16","R13":
				runtime.emit(&"immune" if key=="R13" else &"after",a,ctx)
				seen[key] = a.current_hp>hp and (key!="R16" or b.current_hp>hp_b)
			"B02","B04","B05","B06":
				ctx.ultimate = key!="B06"
				ctx.status_id = &"stun"
				var trigger: StringName = {"B02":&"after","B04":&"block","B05":&"control_applied","B06":&"after"}[key]
				for i in 2: runtime.emit(trigger,a,ctx)
				seen[key] = runtime.pending_extras.size()==1 and runtime.pending_extras[0].target==(b if key=="B02" else a)
			"E06":
				runtime.emit(&"after",a,ctx)
				seen[key] = runtime.state(b).get("ward",[]).size()==1
			"E05":
				a.try_spend_morale(a.current_morale)
				ctx.status_id = &"stun"
				for i in 2: runtime.emit(&"control_applied",a,ctx)
				seen[key] = a.current_morale==30
			"E03":
				runtime.emit(&"block",a,ctx)
				seen[key] = runtime.state(b).get("ward",[]).size()==1
			"R06":
				runtime.emit(&"owned_immune",a,ctx)
				seen[key] = b.current_morale==morale+20
			"R12":
				runtime.emit(&"after",a,ctx)
				seen[key] = runtime.state(a).has("control_guard") and runtime.state(b).has("control_guard")
		check(seen.get(key,false),"observable effect "+key)
		check(bag.move(uid,-1,-1,{0:{}},bag.revision),"unequip "+key)
		bag.apply_to(source,0)
		check(source.item_bindings.is_empty(),"no orphan binding "+key)
	return seen.size()==21

func transactions() -> bool:
	var flow := RunFlowState.new()
	var acts: Array[ActDefinition] = [ACT,SECOND.create_act(),THIRD.create_act()]
	check(flow.start_campaign(acts,"timed-offers"),"campaign")
	check(flow.choose_opening_relic(&"war_banner",flow.run_id,flow.visit_id),"banner")
	var shop := flow.shop
	var rewards := flow.workshop
	check(flow.buy_character(0,shop.revision,flow.run_id),"first recruit")
	var member: int = shop.owned.keys()[0]
	rewards.grant_mark(flow)
	flow._pause_for_imprint()
	var initial: Array = rewards.pending_targets.front().duplicate()
	initial.append(rewards.pending_mark)
	check(flow.workshop_action("forge",initial,flow.run_id,flow.visit_id,shop.revision,shop.equipment.revision),"initial mark")
	for card in shop.stock:
		if card.index==member and card.grade==0:
			shop.offers[0]=card
			break
	check(flow.buy_character(0,shop.revision,flow.run_id,&"A"),"promotion")
	check(shop.owned[member].imprints[initial[1]]==initial[2] and shop.owned==flow.player_promotions,"preserve mark through promotion")
	var uid := shop.equipment.acquire("C03")
	flow.relic_ids.append(&"guard_clasp")
	for chapter in acts:
		if chapter != ACT: rewards.enter_act()
		for template in chapter.events:
			var event: NeutralEventDefinition = template.duplicate()
			var offers := EVENT.new()
			offers.prepare(event,flow)
			var choices := offers.views(flow)
			check(choices.size()>=2 and choices==offers.views(flow),"meaningful fixed offers "+String(event.id))
			check(choices.any(func(c): return c.enabled),"legal way out")
			if event.choice_kind==&"crossroad_supplies" and not rewards.bounty:
				check(not offers.commit(&"hunt",flow).is_empty() and rewards.bounty,"elite contract")
				var before := rewards.supplies
				rewards.victory(&"monster",5)
				check(rewards.bounty and before==rewards.supplies,"ordinary victory cannot cash bounty")
				rewards.victory(&"elite",6)
				rewards.victory(&"elite",11)
				check(not rewards.bounty and rewards.supplies==before+1 and not rewards.first_elite,"bounty paid once and no repeat vouchers")
			if event.choice_kind==&"equipment_recovery":
				check(shop.equipment.move(uid,member,0,shop.owned,shop.equipment.revision),"move after preview")
				check(offers.commit(&"salvage",flow).is_empty(),"worn item cannot be scrapped")
				check(shop.equipment.move(uid,-1,-1,shop.owned,shop.equipment.revision),"return part")
			if event.choice_kind==&"last_forge":
				shop.gold = 24
				var prior := rewards.stamps
				check(offers.commit(&"double",flow).is_empty() and shop.gold==24 and prior==rewards.stamps,"atomic price rejection")
				shop.gold = 25
				var boxes_before := rewards.supplies
				check(not offers.commit(&"double",flow).is_empty() and shop.gold==0 and prior+1==rewards.stamps and rewards.supplies==boxes_before+1,"paid imprint and box")
				flow._pause_for_imprint()
				var pick: Array = rewards.pending_targets.front().duplicate()
				pick.append(rewards.pending_mark)
				check(flow.workshop_action("forge",pick,flow.run_id,flow.visit_id,shop.revision,shop.equipment.revision), "resolve before further offers")
			if event.choice_kind==&"relic_repurposing":
				var prior := rewards.stamps
				var boxes_before := rewards.supplies
				check(not offers.commit(&"sacrifice",flow).is_empty() and rewards.stamps==prior+1 and rewards.supplies==boxes_before+1 and flow.relic_ids==[&"war_banner"],"sacrifice keeps opener, grants one stamp and one box")
	rewards.bounty = true
	rewards.enter_act()
	check(not rewards.bounty and rewards.first_elite,"contracts expire")
	return true
