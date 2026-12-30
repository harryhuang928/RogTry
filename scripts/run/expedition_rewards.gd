extends RefCounted
## Per-campaign rewards. No references to the owner, UI or RNG are retained.
const RELICS := preload("res://scripts/relics/relic_catalog.gd")
const PARTS := preload("res://scripts/skills/workshop_patterns.gd").PARTS
var _started := false
var supplies := 0
var stamps := 0
var bounty := false
var first_elite := true
var receipt := ""

func mark_error(team: Dictionary, index: int, skill: String, mark: String) -> String:
	var current: Dictionary = team[index].get("imprints",{})
	if current.has(skill): return "这一招已有锻印，请更换技能或角色。"
	if mark in current.values(): return "同一位队员的普攻和大招需要不同锻印。"
	var used := 0
	for member: Dictionary in team.values():
		if mark in member.get("imprints",{}).values(): used += 1
	if used >= 2: return "本局已有两名队员刻下【%s】，请选择其他锻印。" % mark
	return ""

func enter_act() -> void:
	bounty = false
	first_elite = true
	receipt = ""
	if not _started:
		_started = true
		supplies += 1
		receipt = "散件装备箱 ×1  ·  双击备战席箱子可选装备"

func victory(room: StringName, row: int, flow: RefCounted = null) -> void:
	var notes := PackedStringArray()
	var opening: bool = flow != null and flow.inspect_node(flow.current_node_id).opening_gold > 0
	if flow != null and (opening or (room == &"elite" and first_elite)):
		# The drop is tied to this node, independent of purchases, refreshing, and combat rolls.
		var rng := RunRandom.create_rng(flow.root_seed, flow.act.id, &"part_drop", flow.current_node_id)
		# Keep the five legacy outcomes in their original stream. An independent
		# 1/6 replacement gives each part (including boots) equal probability.
		var legacy_count := PARTS.size() - 1
		var part: String = PARTS[rng.randi_range(0, legacy_count - 1)]
		if RunRandom.create_rng(flow.root_seed, flow.act.id, &"part_drop_v2", flow.current_node_id).randi_range(0, legacy_count) == 0:
			part = PARTS.back()
		var bag: EquipmentInventory = flow.shop.equipment
		var uid := bag.acquire(part)
		flow.visit_history[-1][&"part_drop"] = {"definition": part, "instance": uid}
		notes.append("%s 已入装备栏" % bag.catalog[part].display_name)
	if row == 1:
		stamps += 1
		notes.append("锻印 +1")
	if opening and row == 2:
		supplies += 1
		notes.append("散件装备箱 +1")
	if room == &"elite":
		first_elite = false
		if bounty:
			bounty = false
			supplies += 1
			notes.append("悬赏兑现 · 散件装备箱 +1")
	receipt = "   ".join(notes)

func cache_event(gold: int) -> NeutralEventDefinition:
	var event := NeutralEventDefinition.new()
	event.id = &"expedition_cache"
	event.choice_kind = event.id
	event.display_name = "旅途宝藏"
	event.description = "从两组宝物中任选一件。可来回查看，选定后同时获得 %d 金币。" % gold
	return event

func can_hunt(flow: RefCounted) -> bool:
	return not bounty and can_reach_elite(flow)

func can_reach_elite(flow: RefCounted) -> bool:
	if flow.map == null or not flow.map.nodes.has(flow.current_node_id): return false
	var queue: Array = [flow.current_node_id]
	var seen := {}
	while not queue.is_empty():
		var id: StringName = queue.pop_front()
		if seen.has(id): continue
		seen[id] = true
		var node: RunMapNode = flow.map.get_node(id)
		if node.map_type == &"elite" and id not in flow.completed_nodes: return true
		queue.append_array(node.children)
	return false

func prepare(event: NeutralEventDefinition, flow: RefCounted, rng: RandomNumberGenerator, offers: RefCounted) -> bool:
	var kind := event.choice_kind
	if kind in [&"stranded_recruit", &"relic_exchange"]: return false
	if kind == &"expedition_cache":
		# Generate both trays once. Switching tabs never consumes a roll.
		var relics := RELICS.run_ids()
		for held in flow.relic_ids: relics.erase(held)
		RunRandom.shuffle(relics, rng)
		for id: StringName in relics.slice(0, 3):
			offers.proposals.append({"id":id, "title":RELICS.name_of(id), "description":RELICS.description_of(id),
				"kind":&"cache", "gain":flow.treasure_gold(), "new_relic":id})
		const PATTERNS := preload("res://scripts/skills/workshop_patterns.gd")
		var items := PATTERNS.GEAR.keys()
		items.sort()
		RunRandom.shuffle(items, rng)
		for item: String in items.slice(0, 3):
			var def: EquipmentDefinition = flow.shop.equipment.catalog[item]
			offers.proposals.append({"id":StringName("gear_" + item), "title":def.display_name,
				"description":def.describe().trim_prefix(def.display_name+" · "+def.quality).strip_edges(),
				"kind":&"cache_gear", "gain":flow.treasure_gold(), "equipment":item})
		return true
	match kind:
		&"crossroad_supplies":
			event.description = "斥候在路标上钉了一封悬赏。离队去追精英，还是留下来分补给？"
			_add(offers, &"supplies", "收下补给", "获得 1 个散件装备箱，放入备战席。", 1)
			if can_hunt(flow):
				_add(offers, &"hunt", "接下悬赏", "本幕下一次击败精英时，额外获得 1 个散件装备箱。绕过精英将一无所获。")
			else:
				event.description = "斥候留下了两份补给。带走装备箱，或是领取军饷？"
			offers.add_gold(&"gold", "领取军饷", 20)
		&"breach_supply":
			event.description = "破阵队缺一位向导。接下任务要追击精英。留下协防，则能分到一件护具。"
			if can_hunt(flow):
				_add(offers, &"hunt", "带路破阵", "获得轻羽靴。本幕下一次击败精英时，额外获得 1 个散件装备箱。")
				offers.proposals[-1].part_id = "C12"
			else:
				event.description = "守军正在加固城楼。留下协防能分到一件护具，帮忙跑腿则有酬金。"
			offers.add_equipment(&"buckler", "协防城楼", "C03", 0, flow)
			offers.add_gold(&"gold","为守军跑腿",26)
		&"relic_repurposing":
			event.description = "灵枢能把一件随行遗物熔成锻印和散件装备箱。原物会消失，幕首遗物不参与。"
			var relics: Array = offers.owned_relics(flow,true)
			if not relics.is_empty():
				var id: StringName = relics[rng.randi_range(0,relics.size()-1)]
				offers.proposals.append({"id":&"sacrifice","kind":&"sacrifice","old_relic":id,"stamps":1,"parts":1,
					"title":"熔解"+RELICS.name_of(id),"description":"失去这件遗物，获得 1 枚锻印和 1 个散件装备箱。\n原效果  ·  "+RELICS.description_of(id)})
			else:
				event.description = "目前没有可熔解的随行遗物。可以选一件散件，或收集灵枢碎片换取金币。"
			_add(offers,&"keep","领取装备箱" if relics.is_empty() else "保留遗物","获得 1 个散件装备箱。",1)
			offers.add_gold(&"gold","收集灵枢碎片",25)
		&"final_logistics":
			event.description = "最后一批辎重只够武装一处。前排需要接住下一轮冲锋，后排仍在等攻击配件。"
			offers.add_equipment(&"guard", "补强前排", "C14", 0, flow)
			offers.add_equipment(&"weapon", "补强物攻", "C01", 0, flow)
			offers.add_equipment(&"magic", "补强法攻", "C02", 0, flow)
		&"merchant_cache":
			event.description = "行商托你护送车队。作为谢礼，可以从他腰间挑一件工具，或收下这趟的路费。"
			offers.add_equipment(&"weapon","取下兵器","C01" if rng.randi_range(0,1)==0 else "C02",0,flow)
			offers.add_equipment(&"guard","挑选护具","C14" if rng.randi_range(0,1)==0 else "C03",0,flow)
			offers.add_gold(&"gold","拿走路费",20)
		&"frontline_loadout":
			event.description = "辎重车陷在泥里。天黑前只够卸下一件军械，也可以换取路费。"
			var attack := "C01" if rng.randi_range(0, 1) == 0 else "C02"
			var guard := "C03" if attack == "C01" else "C14"
			offers.add_equipment(&"weapon", "卸下兵器", attack, 0, flow)
			offers.add_equipment(&"guard", "卸下护具", guard, 0, flow)
			offers.add_gold(&"gold", "收下路费", 20)
		&"last_forge":
			event.description = "最后一炉铁水还在沸腾。拿一双轻羽靴，还是付费赶制装备？"
			offers.add_equipment(&"boots","取走轻羽靴","C12",0,flow)
			_add(offers,&"double","连夜赶工","支付 25 金币，获得 1 枚锻印和 1 个散件装备箱。",1,1)
			offers.proposals[-1].cost = 25
			offers.add_gold(&"gold","转让炉位",30)
		&"field_reforge":
			event.description = "炉火只够敲最后一次。锻师可以替一招刻下印记，也能把炉里的铁水铸成零件。"
			_add(offers, &"stamp", "为技能留火", "获得 1 枚锻印。在工坊给一名队员的普攻或大招附加效果，晋升后保留。", 0, 1)
			_add(offers, &"supply", "浇铸散件", "获得 1 个散件装备箱。", 1)
		&"equipment_recovery", &"quartermaster_conversion":
			event.description = "拆解师只收尚未穿戴的散件。交出它换一枚锻印，或者卖掉它补充招募资金。"
			var bag: Array = flow.shop.equipment.loose_parts()
			if not bag.is_empty():
				var uid := int(bag[rng.randi_range(0, bag.size()-1)])
				var old: String = flow.shop.equipment.instances[uid].definition
				var item: String = flow.shop.equipment.catalog[old].display_name
				for forge: bool in [true,false]:
					offers.proposals.append({"id":&"salvage" if forge else &"sell", "kind":&"scrap", "uid":uid,
						"old_definition":old, "title":"拆解为锻印" if forge else "卖给商队", "stamps":int(forge),
						"gain":0 if forge else 24, "description":"交出 %s #%d，换取%s。" % [item, uid, "1 枚锻印" if forge else "24 金币"]})
			offers.add_gold(&"gold", "帮忙整理旧货", 7)
		_: return false
	return true

func _add(offers: RefCounted, id: StringName, title: String, note: String, parts := 0, marks := 0, gain := 0) -> void:
	offers.proposals.append({"id":id, "title":title, "description":note, "kind":&"expedition",
		"parts":parts, "stamps":marks, "gain":gain})

func commit(selected: Dictionary, flow: RefCounted) -> String:
	var gain := int(selected.get("gain",0))
	if selected.kind == &"cache_gear":
		var uid: int = flow.shop.equipment.acquire(selected.equipment)
		if uid < 0: return ""
		flow.visit_history[-1][&"finished_reward"] = {"definition":selected.equipment, "instance":uid}
		flow.shop.gold += gain
		return "成装已放入装备栏，同时获得 %d 金币。\n到商店或出战准备中可穿戴。" % gain
	if selected.has("part_id") and flow.shop.equipment.acquire(selected.part_id) < 0: return ""
	if selected.kind == &"cache":
		flow.relic_ids.append(selected.new_relic)
		flow.visit_history[-1][&"relic_reward"] = selected.new_relic
		flow.shop.gold += gain
		return "获得 %s、%d 金币。\n在地图或战前打开商店即可整备。" % [RELICS.name_of(selected.new_relic), gain]
	if selected.kind == &"sacrifice":
		flow.relic_ids.erase(selected.old_relic)
	if selected.kind == &"scrap":
		if flow.shop.equipment.event_trade(selected.uid, "", "普通") < 0: return ""
	if selected.id == &"hunt": bounty = true
	stamps += int(selected.get("stamps",0))
	supplies += int(selected.get("parts",0))
	flow.shop.gold += gain - int(selected.get("cost",0))
	return selected.description + "\n可在地图或出战前打开商店整备。"
