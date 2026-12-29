extends "res://tests/run_promotion_tests.gd"
const ORDERS := preload("res://scripts/run/field_order.gd")
const FIRST := preload("res://data/run/first_act.tres")
const THIRD := preload("res://scripts/run/third_act_content.gd")

func run() -> void:
	for probe: StringName in [&"map_rules",&"paired_damage",&"piercing_lane",&"limits"]:
		check(call(probe)==true,String(probe)+" completed")
	print("FIELD_ORDER_TESTS: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)

func map_rules() -> bool:
	var standalone := RunFlowState.new()
	check(standalone.start_run(FIRST,"act-one-1"),"Start legacy chapter")
	var campaign := RunFlowState.new()
	check(campaign.start_campaign([FIRST],"act-one-1"),"Start first act")
	var seen := {}
	# The first two campaign rows are supply battles. The standalone generator
	# permits events on row two, so compare each against the same generation mode.
	for fixture in [[FIRST,false],[FIRST,true],[THIRD.create_act(),false]]:
		var chapter: ActDefinition = fixture[0]
		var opening: bool = fixture[1]
		var map := ActMapGenerator.generate(chapter,"act-one-1",opening)
		ORDERS.prepare_map(map,chapter)
		for node in ActMapGenerator.sorted_nodes(map):
			if chapter == FIRST:
				var reference: RunMapNode = (campaign if opening else standalone).inspect_node(node.id)
				check(reference != null and reference.map_type == node.map_type and (reference.encounter == null) == (node.encounter == null),"Identical route and encounter presence")
				if reference == null or reference.encounter == null or node.encounter == null: continue
				check(reference.encounter.id == node.encounter.id and reference.encounter.battle_buffs == node.encounter.battle_buffs,"Group RNG isolated")
				if opening: check(reference.encounter.order == node.encounter.order,"Same order after campaign precomputation")
				else: check(reference.encounter.order.is_empty(),"Standalone has no precomputed orders")
			if node.encounter == null: continue
			var order: Dictionary = node.encounter.order
			if chapter == FIRST:
				check(order.is_empty()==(node.row<6),"Opening grace")
			if order.is_empty(): continue
			seen[order.kind] = true
			var enemy := node.encounter.create_party()
			check(enemy.has(order.slot) and enemy[order.slot].field_order==order,"Leader on field")
			for slot in range(order.slot-3,0,-3): check(not enemy.has(slot),"Leader is exposed")
			enemy[order.slot].field_order.clear()
			check(not node.encounter.order.is_empty(),"Fresh combat state")
			check(order.guard==(chapter!=FIRST and node.map_type!=&"boss"),"Control protection scope")
			var hp := 1.0 if node.map_type==&"boss" else (1.1 if chapter==FIRST else 1.85)
			if order.guard and order.kind in ["triage","drum"]: hp *= 1.5
			check(is_equal_approx(order.health,hp),"Sustain and drum need time for their counters to matter")
	check(seen.size()==5,"All orders produced")
	return true

func paired_damage() -> bool:
	for kind in ["iron","mirror"]:
		var leader := unit(0)
		leader.field_order = {"kind":kind,"slot":2,"attack":40,"cover":60}
		var sim := battle({2:unit(1),4:unit(2)}, {2:leader,5:unit(3)})
		var front := sim.get_unit(&"enemy",2)
		var ally := sim.get_unit(&"ally",2)
		var flank := sim.get_unit(&"ally",4)
		var payload := ally.prepare_basic_attack()
		for damage_type in [AttackPayload.DamageType.PHYSICAL,AttackPayload.DamageType.MAGIC]:
			payload.damage_type = damage_type
			var matching: bool = (kind=="iron")==(damage_type==AttackPayload.DamageType.PHYSICAL)
			for actor in [ally,flank]:
				var opts := {"encounter_multiplier":1.0}
				sim.field_order.adjust(actor,front,payload,opts)
				var expected := (0.7 if actor==ally else 0.4)*(0.15 if matching else 1.0)
				check(is_equal_approx(opts.encounter_multiplier,expected),"Resist and lane apply once")
		var threat := {"encounter_multiplier":1.0}
		sim.field_order.adjust(front,ally,payload,threat)
		check(is_equal_approx(threat.encounter_multiplier,1.4),"Army bonus")
		check(effect(sim,ally,front,"armor_down" if kind=="iron" else "magic_down",0.2),"Apply counter")
		var opts := {"encounter_multiplier":1.0}
		sim.field_order.adjust(ally,front,payload,opts)
		check(not sim.field_order.active() and opts.encounter_multiplier==2.0,"Counter enables follow-up")
		sim._begin_round()
		check(not sim.field_order.active(),"Counter survives following round")
		sim._begin_round()
		check(sim.field_order.active(),"Resumes on expiry")
	return true

func piercing_lane() -> bool:
	for guarded in [false,true]:
		for muted in [false,true]:
			var recruit := unit(0)
			recruit.field_order = {"kind":"mirror","slot":2,"attack":40,"cover":30,"guard":guarded}
			var sim := battle({2:unit(0),4:unit(1),6:unit(3)}, {2:recruit,4:unit(5),5:unit(2,&"A",1)})
			var leader := sim.field_order.leader
			var ally := sim.get_unit(&"ally",2)
			if muted: check(effect(sim,ally,leader,"magic_down",0.2),"Erosion suppresses mirror")
			var penetrates: bool = guarded and not muted
			check(sim.field_order.leads_attack(leader)==penetrates,"Commander pierces while enabled")
			check(not sim.field_order.leads_attack(ally),"Player receives no command bonus")
			check(not sim.field_order.leads_attack(sim.get_unit(&"enemy",4)),"Unaligned enemies still consume wards")
			check(effect(sim,ally,ally,"shared_ward"),"Shield an entire allied action")
			var hit := act(sim,sim.get_unit(&"enemy",5))
			check(hit.target_count==3 and hit.target==ally.entity_id,"Aligned ally of commander targets own lane")
			check((hit.hp_lost>0)==penetrates,"Only the primary can pierce under command")
			check(hit.targets[1].resolution.outcome==&"IMMUNE","The shield still protects secondary targets")
	return true

func limits() -> bool:
	var holder := unit(0)
	holder.imprints = {"basic":"守望"}
	var sim := battle({2:holder})
	var actor := sim.get_unit(&"ally",2)
	for i in 3:
		act(sim,actor,false)
		check(sim.effects.state(actor).ward.size()==int(i<2),"Two real wards per battle")
		sim.effects.state(actor).ward.clear()
		sim._begin_round()
	var caster := battle({2:unit(9,&"A",1)})
	var skill := act(caster,caster.get_unit(&"ally",2))
	check(skill.target_count==2 and events(caster,&"control_applied").size()==2,"Promoted controller can interrupt two")
	var controller := caster.get_unit(&"ally",2)
	check(controller.spirit_souls==4,"Two disruptions give four souls")
	check(controller.first_death_souls==2,"First deaths supplement control souls")
	var emergency := battle({2:unit(9),4:unit(0)})
	var backup := emergency.get_unit(&"ally",2)
	var guard := emergency.get_unit(&"ally",4)
	backup.gain_spirit_souls(5)
	guard.lose_hp_directly(guard.current_hp)
	emergency._settle_spirits(null,false,[guard],1)
	check(backup.is_spirit_form and backup.spirit_souls==0,"An allied death can trigger the seven-soul transformation")
	emergency._settle_spirits(null,false,[guard],2)
	check(backup.spirit_souls==0,"Repeated death cannot grant the bonus twice")
	return true
