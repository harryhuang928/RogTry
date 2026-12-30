extends "res://tests/run_imprint_synergy_tests.gd"
## First test real crafts and natural turns. Then isolate failed conditions,
## partial gains and the shared per-wearer budget.
const PARTNER := {"B01":"C01", "R08":"C02", "R13":"C14"}
const SPEAR := 11
const SERIN := 10
const FORECAST := preload("res://scripts/ui/opening_forecast.gd")

func run() -> void:
	for probe: StringName in [&"details", &"natural_handoff", &"natural_stun", &"natural_protection", &"denied_grants",
			&"denied_stuns", &"personal_protection", &"budgets"]:
		check(call(probe) == true, String(probe) + " completed")
	print("EQUIPMENT_MORALE_TESTS: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)


func crafted(id: String, index := MAGE, copies := 1) -> RunUnit:
	var recruit := marked(index,"ultimate","蓄势")
	var inventory := EquipmentInventory.new()
	for slot in copies:
		var glove := inventory.acquire("C12" if id == "B01" else "C07")
		var partner := inventory.acquire(PARTNER[id])
		var product := inventory.combine(glove,partner,inventory.revision)
		check(product > 0 and inventory.instances[product].definition == id, "Actual equipment recipe for " + id)
		check(inventory.move(product,index,slot,{index:recruit},inventory.revision), "Wear crafted " + id)
	inventory.apply_to(recruit,index)
	check(PATTERNS.initial_morale(recruit) == mini(100,50+25*copies), "Gear alone never starts a charged ultimate")
	return recruit


func gains(sim: BattleSimulation) -> Array[Dictionary]:
	return events(sim,&"equipment_morale")


func verify_gain(sim: BattleSimulation, id: String, entity: StringName, source: StringName, amount: int) -> void:
	var recorded := gains(sim)
	check(recorded.size() == 1, "Exactly one morale event for " + id)
	if recorded.is_empty(): return
	var gain := recorded[0]
	check(gain.gear == id and gain.entity == entity and gain.source == source and gain.amount == amount,
		"Actor, cause and actual gain for %s, saw %s" % [id,gain])
	check(PATTERNS.MORALE_TRIGGERS[id] in gain.label, "Trigger visible for " + id)
	var detail := FORECAST.gear_text(gain)
	check(("回气 +%d" % amount if amount > 0 else "气势已满") in detail, "Replay shows the actual gain for " + id)


func details() -> bool:
	var tag := RegEx.new()
	tag.compile("\\[[^\\]]+\\]")
	for key: String in PATTERNS.MARKS:
		var recruit := marked(AMY,"ultimate",key)
		var sheet := SHEET.build(recruit,true)
		for section in [sheet.body,sheet.preview]:
			check("【锻印·%s】%s" % [key,PATTERNS.mark_text(key)] in tag.sub(section,"",true), "All imprint conditions and limits in detail sheet " + key)
	for id: String in PARTNER:
		var recruit := crafted(id)
		var fighter := BattleUnit.create_from_run(recruit,&"ally:2",&"ally",&"2")
		for model in [recruit,fighter]:
			var sheet := SHEET.build(model)
			check(PATTERNS.GEAR[id][0] in tag.sub(sheet.body,"",true), "Crafted effect and energy appear together for " + id)
	return true


func natural_handoff() -> bool:
	var lead := marked(SWORD,"ultimate","传令")
	equip_initial(lead)
	var mage := crafted("B01")
	var party := {2:lead,5:mage}
	var opposition := {2:unit(GUARD)}
	var sim := battle(party,opposition)
	var start := sim.step()
	check(start.ultimate and sim.get_unit(&"ally",5).current_morale == 125 and gains(sim).is_empty(),
		"75 + 50 on command, no equipment trigger at grant time")
	var next := sim.step()
	check(next.extra_kind == &"imprint" and next.actor_morale_before == 150 and next.morale_spent == 150 and next.ultimate,
		"Teammate grant pays the final 25 before skill selection")
	verify_gain(sim,"B01",&"ally:5",&"ally:2",25)
	var bonus := gains(sim)[0]
	check(bonus.action == next.action and bonus.sequence < next.sequence and start.sequence < bonus.sequence,
		"Pre-cast equipment event belongs to the recipient's action")
	var prediction := FORECAST.build(battle(party,opposition))
	check(prediction.actions[1].actor_morale_before == 150 and prediction.actions[1].ultimate,
		"First-round simulation takes the same charged action")
	check(FORECAST.gear_text(bonus) in prediction.text, "First-round prediction explains the 25 used by the charged spell")
	return true


func natural_stun() -> bool:
	var front := marked(GUARD,"basic","震荡")
	var lead := marked(SWORD,"ultimate","传令")
	equip_initial(lead)
	var mage := crafted("R08")
	for blocked: bool in [false,true]:
		var sim := battle({2:front,5:lead,8:mage},{2:unit(GUARD),5:unit(MUSIC)})
		var target := sim.get_unit(&"enemy",2)
		if blocked: effect(sim,target,target,"control_guard")
		sim.step()
		check(gains(sim).size() == int(not blocked), "Only an actual friendly stun pays")
		if not blocked: verify_gain(sim,"R08",&"ally:8",&"ally:2",25)
		sim.step()
		var command := sim.step()
		var strike := sim.step()
		check(command.actor == &"ally:5" and strike.actor == &"ally:8" and strike.extra_kind == &"imprint", "Stun line reaches command receiver")
		check(strike.ultimate != blocked and strike.actor_morale_before == (125 if blocked else 150), "Blocking the first stun delays charged magic")
	return true


func natural_protection() -> bool:
	var lead := marked(SWORD,"ultimate","传令")
	equip_initial(lead)
	var wearer := crafted("R13")
	var hostile := unit(WARLOCK)
	equip_initial(hostile)
	var sim := battle({2:lead,5:wearer,8:unit(SERIN)}, {2:hostile,4:unit(GUARD),5:unit(MUSIC),6:unit(SWORD)})
	var attack := sim.step()
	check(attack.actor == &"enemy:2" and attack.targets.size() == 2 and attack.targets[1].resolution.outcome == &"IMMUNE", "Enemy AoE actually strikes the protected wearer")
	verify_gain(sim,"R13",&"ally:5",&"ally:8",25)
	check(sim.get_unit(&"ally",5).current_morale == 100, "Shared immunity gives 25, no hit income")
	sim.step()
	var strike := sim.step()
	check(strike.actor == &"ally:5" and strike.actor_morale_before == 150 and strike.ultimate, "Shared immunity and command reach 150")
	return true


func denied_grants() -> bool:
	var sim := battle({2:unit(GUARD),5:crafted("B01")})
	var wearer := sim.get_unit(&"ally",5)
	var giver := sim.get_unit(&"ally",2)
	var enemy := sim.get_unit(&"enemy",2)
	wearer.gain_morale(50)
	effect(sim,enemy,wearer,"stun")
	sim._grant_extra(giver,wearer,&"test",1)
	check(sim.step().type == &"action_skipped" and wearer.current_morale == 125 and gains(sim).is_empty(), "Skipped opportunity cannot trigger B01")
	for source in [wearer,enemy]:
		sim._grant_extra(source,wearer,&"test",1)
		check(not sim.step().ultimate and gains(sim).is_empty(), "Self and enemy grants never trigger B01")
		wearer.try_spend_morale(25)
	effect(sim,enemy,wearer,"ultimate_seal")
	sim._grant_extra(giver,wearer,&"test",1,false,&"delayed")
	var turn := sim.step()
	check(not turn.ultimate and turn.actor_morale_before == 150 and wearer.current_morale == 150, "Seal still prevents a funded delayed attack")
	verify_gain(sim,"B01",wearer.entity_id,giver.entity_id,25)
	var seal := events(sim,&"ultimate_sealed")[0]
	check(gains(sim)[0].sequence < seal.sequence and seal.action == turn.action, "The funded, sealed and executed skill reports use one action number")
	return true


func denied_stuns() -> bool:
	var sim := battle({2:unit(GUARD),5:crafted("R08")})
	var wearer := sim.get_unit(&"ally",5)
	var ally := sim.get_unit(&"ally",2)
	var enemy := sim.get_unit(&"enemy",2)
	effect(sim,wearer,enemy,"stun")
	effect(sim,ally,enemy,"ultimate_seal")
	effect(sim,enemy,ally,"stun")
	var second := sim.get_unit(&"enemy",4)
	effect(sim,second,second,"control_guard")
	effect(sim,ally,second,"stun")
	check(gains(sim).is_empty() and wearer.current_morale == 75, "Own stun, seals, hostile stuns and protected targets are ineligible")
	effect(sim,ally,second,"stun")
	verify_gain(sim,"R08",wearer.entity_id,ally.entity_id,25)
	check(wearer.current_morale == 100, "Rejected triggers preserve the first valid use")
	sim = battle({2:unit(GUARD),5:crafted("R08"),8:crafted("R08",SWORD)})
	ally = sim.get_unit(&"ally",2)
	effect(sim,ally,sim.get_unit(&"enemy",2),"stun")
	check(gains(sim).size() == 2 and gains(sim)[0].entity != gains(sim)[1].entity, "Different teammates have independent first-use budgets")
	return true


func personal_protection() -> bool:
	var sim := battle({2:crafted("R13",GUARD),5:unit(MAGE)}, {2:unit(SPEAR),5:unit(GUARD)})
	var wearer := sim.get_unit(&"ally",2)
	var caster := sim.get_unit(&"ally",5)
	effect(sim,caster,wearer,"ward")
	var piercing := act(sim,sim.get_unit(&"enemy",2),false)
	check(piercing.resolution.outcome != &"IMMUNE" and gains(sim).is_empty(), "Penetrating a shield does not spend the trigger")
	var hp := wearer.current_hp
	var hit := act(sim,sim.get_unit(&"enemy",5),false)
	check(hit.resolution.outcome == &"IMMUNE" and wearer.current_hp > hp, "Consuming that personal ward heals as before")
	verify_gain(sim,"R13",wearer.entity_id,caster.entity_id,25)
	return true


func provoke(sim: BattleSimulation, id: String, victim_slot := 2) -> void:
	var wearer := sim.get_unit(&"ally",2)
	var giver := sim.get_unit(&"ally",5)
	var victim := sim.get_unit(&"enemy",victim_slot)
	match id:
		"B01":
			sim._grant_extra(giver,wearer,&"test",1)
			sim.step()
		"R08":
			effect(sim,giver,victim,"stun")
		"R13":
			effect(sim,giver,wearer,"ward")
			act(sim,sim.get_unit(&"enemy",2),false)


func budgets() -> bool:
	for id: String in PARTNER:
		var user := crafted(id,GUARD)
		for initial: int in [100,140,150]:
			var sim := battle({2:user,5:unit(MAGE)})
			var wearer := sim.get_unit(&"ally",2)
			wearer.gain_morale(initial - wearer.current_morale)
			provoke(sim,id)
			verify_gain(sim,id,wearer.entity_id,&"ally:5",mini(25,150-initial))
			wearer.try_spend_morale(wearer.current_morale)
			sim._begin_round()
			provoke(sim,id,4)
			check(gains(sim).size() == 1 and wearer.current_morale == (25 if id == "B01" else 0),
				"Consumed trigger, capped gain or new round cannot renew " + id)
	return true
