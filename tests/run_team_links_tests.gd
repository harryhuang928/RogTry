extends "res://tests/run_imprint_synergy_tests.gd"
## Isolate the individual handoffs with fixed opponents, then check whole turns.
const PLAN := preload("res://scripts/ui/opening_forecast.gd")
const AID := 13
const SERIN := 10
const SPEAR := 11
const RAIN := 8
const BUILDS := {"E05":["C07","C07"],"R06":["C03","C14"],"E03":["C14","C14"],"R03":["C03","C03"],
	"R15":["C01","C03"],"R16":["C02","C03"],"R12":["C07","C03"]}

func run() -> void:
	for trial in [&"shield_wall",&"shared_cover",&"no_free_pierce",&"healing_window",&"healing_limits",
			&"aid_kit",&"spirit_healing",&"second_target",&"control_lock",&"prediction",&"order_limits",&"gear_sources",&"capped_recovery",&"protect_chain",&"text_checks"]:
		check(call(trial)==true,"Complete "+str(trial))
	print("TEAM_LINKS: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)

func dressed(index: int, ids: Array, marks := {}) -> RunUnit:
	var u := unit(index)
	u.imprints = marks.duplicate()
	var bag := EquipmentInventory.new()
	for i in ids.size():
		var parts: Array = BUILDS[ids[i]]
		var one := bag.acquire(parts[0])
		var two := bag.acquire(parts[1])
		var uid := bag.combine(one,two,bag.revision)
		check(uid > 0 and bag.instances[uid].definition == ids[i],"Recipe "+str(ids[i]))
		check(bag.move(uid,index,i,{index:u},bag.revision),"Wear "+str(ids[i]))
	bag.apply_to(u,index)
	return u

func trial_battle(allies: Dictionary, foes: Dictionary, relics: Array[StringName]=[]) -> BattleSimulation:
	var sim := BattleSimulation.new()
	sim.formation = FORMATION.duplicate(true)
	sim.rules = RULES.duplicate(true)
	check(sim.start(allies,foes,4388,relics),"Live startup "+sim.last_error)
	return sim

func links(sim: BattleSimulation, key: StringName) -> Array:
	return events(sim,&"team_link").filter(func(e):return e.link == key)

func shields(sim: BattleSimulation, receiver: BattleUnit, owner: BattleUnit, count := 1) -> void:
	sim.effects.state(receiver).ward = []
	sim.effects.add_charges(sim.effects.state(receiver).ward,count,3,owner,sim.round_number+1)

func shield_wall() -> bool:
	var front := dressed(GUARD,["E03"])
	var rear := marked(MAGE,"basic","蚀魔")
	var protector := dressed(MUSIC,["R06"],{"basic":"守望"})
	var sim := battle({2:front,4:protector,5:rear})
	var tank := sim.get_unit(&"ally",2)
	var ally := sim.get_unit(&"ally",4)
	var mage := sim.get_unit(&"ally",5)
	var foe := sim.get_unit(&"enemy",2)
	tank.apply_damage(5000)
	act(sim,ally,false)
	check(sim.effects.state(tank).ward[0].imprint=="守望","Wounded front receives actual guard")
	shields(sim,foe,foe)
	effect(sim,foe,foe,"control_guard")
	var attack := act(sim,foe,false)
	check(attack.resolution.outcome==&"IMMUNE","Guard intercepted attack")
	check(links(sim,&"cover").size()==1 and links(sim,&"cover_pierce").size()==1,"One shield powers two different items")
	check(sim.effects.state(foe).armor_down.sources.has(ally.entity_id),"The provider owns the breach")
	check(sim.effects.links.pierce.has(mage.entity_id),"Right behind the defender")
	var cast := act(sim,mage,false)
	check(cast.resolution.get("immunity_pierce",false) and cast.hp_lost>0 and sim.effects.state(foe).ward.size()==1,"Pierce preserves the enemy ward")
	check(links(sim,&"disarm").size()==1 and sim.effects.state(foe).control_guard.is_empty(),"Other contributor removes one control guard")
	check(effect(sim,ally,foe,"stun") and foe.is_controlled,"Opens up control")
	check(act(sim,mage,false).resolution.outcome==&"IMMUNE","Only one attack borrows pierce")
	return true

func shared_cover() -> bool:
	var sim := trial_battle({2:unit(GUARD),5:dressed(SERIN,["R06","R06"])},{2:unit(RAIN)})
	var rain := sim.get_unit(&"enemy",2)
	var aoe := act(sim,rain,false)
	check(aoe.targets.size()==2 and aoe.targets.all(func(h):return h.resolution.outcome==&"IMMUNE"),"Real shared ward protects two targets")
	check(links(sim,&"cover").size()==1,"Shared ward and duplicate badge expose once")
	var serin := sim.get_unit(&"ally",5)
	shields(sim,sim.get_unit(&"ally",2),serin)
	act(sim,rain,false)
	check(links(sim,&"cover").size()==1,"A second shield in this round is not another proc")
	return true

func no_free_pierce() -> bool:
	var sim := trial_battle({2:dressed(GUARD,["E03","R06"]),8:unit(MAGE)},{2:unit(SPEAR)})
	var guard := sim.get_unit(&"ally",2)
	var enemy := sim.get_unit(&"enemy",2)
	shields(sim,guard,guard)
	var hit := act(sim,enemy,false)
	check(hit.hp_lost>0 and sim.effects.state(guard).ward.size()==1,"Pierced shield is not spent")
	check(links(sim,&"cover").is_empty() and links(sim,&"cover_pierce").is_empty(),"Neither item responds to penetration")
	act(sim,enemy,false)
	check(links(sim,&"cover").is_empty() and links(sim,&"cover_pierce").is_empty(),"Self protection and a distant teammate do not qualify")
	var mage := dressed(MAGE,[],{"basic":"蚀魔"})
	mage.item_bindings.append(PATTERNS.imprint("basic","裂甲"))
	sim = battle({2:mage})
	var foe := sim.get_unit(&"enemy",2)
	effect(sim,foe,foe,"control_guard")
	act(sim,sim.get_unit(&"ally",2),false)
	check(links(sim,&"disarm").is_empty(),"One attacker with both effects cannot tear off guard")
	return true

func healing_window() -> bool:
	var sim := battle({2:dressed(MAGE,["R03","R03"]),5:marked(GUARD,"basic","续战")})
	var patient := sim.get_unit(&"ally",2)
	var medic := sim.get_unit(&"ally",5)
	var foe := sim.get_unit(&"enemy",2)
	patient.apply_damage(ceili(patient.get_stats().max_hp*0.55))
	effect(sim,foe,patient,"stun")
	effect(sim,foe,patient,"ultimate_seal")
	check(patient.is_controlled and patient.blocks(&"ultimate"),"Both restrictions active")
	act(sim,medic,false)
	check(links(sim,&"recovery").size()==1 and links(sim,&"rescue").size()==1,"Real recovery gives protection and clears the gemstone bearer")
	check(not patient.is_controlled and not patient.blocks(&"ultimate") and sim.effects.state(patient).control_guard.size()==1,"Can use full skill")
	check(act(sim,patient,true).ultimate,"Normal turn can cast")
	effect(sim,foe,patient,"ultimate_seal")
	check(not patient.blocks(&"ultimate"),"Crossing half protects once")
	effect(sim,foe,patient,"ultimate_seal")
	sim.effects.links.on_heal(medic,patient,patient.current_hp-1,"")
	check(patient.blocks(&"ultimate") and links(sim,&"rescue").size()==1,"Duplicate stones cannot cleanse again")
	return true

func healing_limits() -> bool:
	var sim := battle({2:dressed(MAGE,["R03"]),5:dressed(MUSIC,["R16"])})
	var patient := sim.get_unit(&"ally",2)
	var robe := sim.get_unit(&"ally",5)
	var foe := sim.get_unit(&"enemy",2)
	effect(sim,foe,patient,"ultimate_seal")
	act(sim,robe,true)
	check(links(sim,&"rescue").is_empty() and patient.blocks(&"ultimate"),"Full HP cannot spend rescue")
	patient.apply_damage(14000)
	effect(sim,foe,patient,"healing_block")
	var hp := patient.current_hp
	act(sim,robe,true)
	check(patient.current_hp == hp and patient.blocks(&"ultimate"),"Healing block prevents rescue")
	patient.clear_status(BattleUnit.StatusEffect.HEALING_BLOCKED)
	act(sim,patient,false)
	check(patient.blocks(&"ultimate") and links(sim,&"rescue").is_empty(),"Self regeneration cannot rescue")
	act(sim,robe,true)
	check(not patient.blocks(&"ultimate") and links(sim,&"rescue").size()==1,"Robe's effective treatment enables gemstone")
	return true

func aid_kit() -> bool:
	var sim := trial_battle({2:dressed(MAGE,["R03"])},{2:unit(GUARD)},[&"field_medicine"])
	var patient := sim.get_unit(&"ally",2)
	patient.apply_damage(6000)
	effect(sim,sim.get_unit(&"enemy",2),patient,"ultimate_seal")
	sim._begin_round()
	check(links(sim,&"rescue").size()==1 and not patient.blocks(&"ultimate"),"Medicine chest can rescue on the round boundary")
	return true

func spirit_healing() -> bool:
	for blocked in [false,true]:
		var sim := trial_battle({2:dressed(SERIN,["R03"] if not blocked else []),5:unit(AID)},{2:unit(GUARD)},[&"spirit_chime"])
		var spirit := sim.get_unit(&"ally",2)
		var medic := sim.get_unit(&"ally",5)
		spirit.gain_spirit_souls(spirit.spirit_threshold-2)
		effect(sim,sim.get_unit(&"enemy",2),spirit,"spirit_seal",1,{"rounds":2})
		act(sim,medic,true)
		check(links(sim,&"healing_souls").is_empty(),"Overheal cannot charge spirit")
		spirit.apply_damage(6000)
		act(sim,medic,true)
		check(links(sim,&"healing_souls").size()==1,"A real teammate heal adds two souls")
		check(events(sim,&"spirit_souls_gained").any(func(e):return e.reason==&"spirit_chime" and e.amount==2),"Source appears in the soul ledger")
		check(spirit.is_spirit_form != blocked,"Spirit seal stores souls unless the gemstone breaks it")
		if blocked: check(spirit.spirit_souls == spirit.spirit_threshold and not sim.relic_runtime.chime_used,"No premature transformation reward")
		spirit.apply_damage(4000)
		act(sim,medic,true)
		check(links(sim,&"healing_souls").size()==1,"A second treatment cannot add chime souls")
	return true

func second_target() -> bool:
	var sim := battle({2:dressed(SWORD,["R15"]),4:unit(GUARD),6:unit(MAGE)})
	var f := sim.get_unit(&"ally",2)
	var first := sim.get_unit(&"enemy",2)
	var next := sim.get_unit(&"enemy",5)
	var last := sim.get_unit(&"enemy",8)
	for pair in [[4,"armor_down"],[6,"magic_down"]]:
		var provider := sim.get_unit(&"ally",pair[0])
		effect(sim,provider,first,pair[1],0.25)
		sim.effects.imprints.record_source(first,pair[1],provider,{})
	var old: Dictionary = sim.effects.state(first).armor_down.duplicate(true)
	first.apply_damage(first.current_hp-1)
	check(act(sim,f,true).targets[0].killed,"Finisher lands")
	check(links(sim,&"pursuit").size()==1 and sim.effects.state(next).has("magic_down"),"Both debuffs travel")
	check(sim.effects.state(next).armor_down==old and not is_same(sim.effects.state(next).armor_down,sim.effects.state(first).armor_down),"Original contributors and deadlines retained independently")
	next.apply_damage(next.current_hp-1)
	act(sim,f,true)
	check(not sim.effects.state(last).has("armor_down"),"Cannot cascade the whole lane in one round")
	return true

func control_lock() -> bool:
	var sim := trial_battle({2:marked(GUARD,"basic","震荡"),5:unit(MAGE)},{2:unit(GUARD)},[&"binding_seal"])
	var defender := sim.get_unit(&"enemy",2)
	var source := sim.get_unit(&"ally",2)
	var follow := sim.get_unit(&"ally",5)
	act(sim,source,false)
	check(links(sim,&"bind").size()==1 and not defender.is_healing_blocked,"Control marks a target without blocking healing yet")
	act(sim,source,false)
	check(not defender.is_healing_blocked,"The caster cannot cash in their own control")
	shields(sim,defender,defender)
	act(sim,follow,false)
	check(not defender.is_healing_blocked and sim.effects.links.bound.has(defender.entity_id),"Immunity does not spend the mark")
	act(sim,follow,false)
	check(defender.is_healing_blocked and links(sim,&"bind_follow").size()==1,"A teammate's actual hit applies the ban")
	return true

func prediction() -> bool:
	var allies := {2:marked(GUARD,"basic","震荡"),5:unit(MAGE)}
	var enemies := {2:unit(GUARD)}
	var a := trial_battle(allies,enemies,[&"binding_seal"])
	var b := trial_battle(allies,enemies,[&"binding_seal"])
	var forecast := PLAN.build(a)
	check("缚敌刻印" in forecast.text and "禁疗" in forecast.text,"Plan includes both ends of the control handoff")
	for move in forecast.actions:
		var actual := b.step()
		check(move.actor==actual.actor and move.get("targets")==actual.get("targets"),"Replay target and hit agree")
	check(events(a,&"team_link")==events(b,&"team_link"),"Prediction matches actual link ledger")
	return true

func order_limits() -> bool:
	var sim := trial_battle({2:unit(15),5:marked(GUARD,"basic","震荡")},{2:unit(GUARD)},[&"binding_seal"])
	var first := sim.get_unit(&"ally",2)
	var second := sim.get_unit(&"ally",5)
	var foe := sim.get_unit(&"enemy",2)
	act(sim,first,true)
	act(sim,second,false)
	check(links(sim,&"bind").size()==2 and foe.blocks(&"ultimate") and foe.is_controlled,"Seal then stun both land")
	check(foe.is_healing_blocked and links(sim,&"bind_follow").size()==1,"A new control cannot swallow the previous attacker's follow-up")
	check(sim.effects.links.bound.get(foe.entity_id)==second.entity_id,"Second handoff remains available")
	for i in [2,5]:
		sim = trial_battle({i:dressed(MAGE,["R06"]),7-i:unit(GUARD)},{2:unit(RAIN)})
		var source := sim.get_unit(&"ally",i)
		var patient := sim.get_unit(&"ally",7-i)
		shields(sim,patient,source)
		source.apply_damage(source.current_hp-1)
		var morale := patient.current_morale
		act(sim,sim.get_unit(&"enemy",2),false)
		check(not source.is_alive() and links(sim,&"cover").size()==1,"Shield survives owner falling in the same hit")
		check(patient.current_morale==morale,"Defeated owner cannot issue a reward after group damage")
	return true

func gear_sources() -> bool:
	var sim := trial_battle({2:dressed(GUARD,["R06","R06"]),5:unit(MAGE)},{2:unit(GUARD)},[&"counter_bastion"])
	var front := sim.get_unit(&"ally",2)
	var mage := sim.get_unit(&"ally",5)
	var foe := sim.get_unit(&"enemy",2)
	var before := mage.current_morale
	check(act(sim,foe,false).resolution.outcome==&"IMMUNE" and mage.current_morale==before,"Relic ward is never credited to its recipient")
	shields(sim,front,front)
	act(sim,foe,false)
	check(mage.current_morale==before+20,"Two badges give only one personal ward payout per owner")
	sim = trial_battle({2:dressed(15,["E05"],{"basic":"震荡"}),5:unit(MAGE)},{2:unit(GUARD)},[&"binding_seal"])
	var sealer := sim.get_unit(&"ally",2)
	foe = sim.get_unit(&"enemy",2)
	var hit := act(sim,sealer,true)
	check(foe.blocks(&"ultimate") and not foe.is_controlled and not hit.extra_granted,"A seal alone cannot earn a crown action")
	hit = act(sim,sealer,false)
	check(foe.is_controlled and hit.extra_granted,"Stun still earns the saved crown action")
	return true

func capped_recovery() -> bool:
	var sim := trial_battle({2:unit(MAGE),4:unit(MUSIC),5:marked(GUARD,"basic","续战")},{2:unit(GUARD)})
	var a := sim.get_unit(&"ally",2)
	var b := sim.get_unit(&"ally",4)
	a.apply_damage(ceili(a.get_stats().max_hp*0.55))
	b.apply_damage(ceili(b.get_stats().max_hp*0.53))
	effect(sim,b,a,"control_guard")
	effect(sim,b,a,"control_guard")
	act(sim,sim.get_unit(&"ally",5),false)
	check(a.current_hp*2>a.get_stats().max_hp and b.current_hp*2>b.get_stats().max_hp,"Both have crossed half health")
	check(links(sim,&"recovery").is_empty() and sim.effects.state(a).control_guard.size()==2,"Already full protection cannot transfer the first reward")
	return true

func protect_chain() -> bool:
	var sim := trial_battle({2:dressed(GUARD,["E03"]),5:dressed(16,["R12","R06"])},{2:unit(GUARD)})
	var ally := sim.get_unit(&"ally",2)
	var helper := sim.get_unit(&"ally",5)
	var foe := sim.get_unit(&"enemy",2)
	check(sim.effects.state(ally).control_guard.size()==1,"Escort guards the teammate immediately in front")
	effect(sim,foe,ally,"stun")
	check(not ally.is_controlled and sim.effects.state(ally).ward[0].owner==helper.entity_id,"Real blocked control grants the escort's ward")
	check(act(sim,foe,false).resolution.outcome==&"IMMUNE","Front now blocks an attack")
	check(links(sim,&"protect").size()==1 and links(sim,&"cover").size()==1 and links(sim,&"cover_pierce").size()==1,"Protection leads into cover, breach and rear pierce")
	effect(sim,helper,ally,"control_guard")
	effect(sim,foe,ally,"ultimate_seal")
	check(not ally.blocks(&"ultimate") and sim.effects.state(ally).ward.is_empty(),"A second protection has no extra ward")
	sim = trial_battle({2:unit(GUARD),5:dressed(16,["R12"])},{2:unit(15)})
	ally = sim.get_unit(&"ally",2)
	foe = sim.get_unit(&"enemy",2)
	ally.gain_morale(50)
	act(sim,foe,true)
	check(links(sim,&"protect").size()==1 and not ally.blocks(&"ultimate"),"A real seal also triggers protection")
	sim = trial_battle({2:unit(GUARD),5:dressed(16,["R12"])},{2:unit(GUARD)})
	ally = sim.get_unit(&"ally",2)
	foe = sim.get_unit(&"enemy",2)
	sim.effects.links.strip_guard(foe,ally,"裂甲")
	check(sim.effects.state(ally).control_guard.is_empty() and links(sim,&"protect").is_empty(),"Stripped protection cannot grant a ward")
	return true

func text_checks() -> bool:
	const ADVICE := preload("res://scripts/ui/team_link_advice.gd")
	for item in [["E05","封灵不触发"],["R06","替他人挡下攻击"],["R12","补免疫每战一次"],["E03","正后格"],["R03","解控每战一次"],["R15","不覆盖"]]:
		var line := SHEET.full(dressed(15,[item[0]]))
		check(item[1] in line,"Full effect on skill sheet for "+item[0])
	var flow := RunFlowState.new()
	check(flow.start_campaign([preload("res://data/run/first_act.tres")],"healers"),"Shop preview ready")
	flow.shop.owned = {6:{"grade":2,"tier":2,"route":"B"},9:{"grade":0,"tier":0,"route":""}}
	flow.player_layout = {2:6,5:9}
	check("2 号位" not in ADVICE.wear(flow,"R03",9) and "2 号位" not in ADVICE.relic(flow,&"spirit_chime",""),"An empty front cannot supply healing")
	flow.player_layout = {2:9,5:6}
	check("5 号位" in ADVICE.wear(flow,"R03",9) and "5 号位" in ADVICE.relic(flow,&"spirit_chime",""),"Recognize legal adjacent healing")
	var stage := preload("res://scripts/ui/battle_stage.gd").new()
	root.add_child(stage)
	var captain := unit(GUARD)
	captain.field_order = {"slot":2,"kind":"drum","cover":0,"attack":0}
	var sim := trial_battle({2:unit(GUARD),5:dressed(16,["R12","R06"])},{2:captain})
	sim.effects.trace_enabled = true
	var ally := sim.get_unit(&"ally",2)
	ally.gain_morale(50)
	stage.begin(sim,"test")
	var cursor := sim.events.size()
	var hit := act(sim,sim.get_unit(&"enemy",2),false)
	stage.play(sim,hit,sim.events.slice(cursor))
	check("守护者徽章 · 气势已满" in stage.history[-1] and "回气 20" not in stage.history[-1],"Never report theoretical gains at cap")
	var tank := unit(GUARD)
	tank.encounter_buffs.assign([&"rebirth"])
	sim = trial_battle({2:dressed(SWORD,["R15"]),5:unit(MAGE)},{2:tank,5:unit(MAGE)})
	sim.effects.trace_enabled = true
	var foe := sim.get_unit(&"enemy",2)
	foe.apply_damage(foe.current_hp-1)
	effect(sim,sim.get_unit(&"ally",5),foe,"magic_down",0.25)
	ally = sim.get_unit(&"ally",2)
	ally.apply_damage(5000)
	effect(sim,foe,ally,"healing_block")
	stage.begin(sim,"test")
	cursor = sim.events.size()
	hit = act(sim,ally,true)
	stage.play(sim,hit,sim.events.slice(cursor))
	check("角斗士腰封 · 实际治疗 0" in stage.history[-1],"A blocked self-heal reports zero")
	check(foe.is_alive() and hit.targets[0].killed and links(sim,&"pursuit").size()==1,"An actual knockout before revival still transfers once")
	stage.queue_free()
	return true
