extends RefCounted
## Per-campaign rewards. No references to the owner, UI or RNG are retained.
const RELICS := preload("res://scripts/relics/relic_catalog.gd")
const PARTS := preload("res://scripts/skills/workshop_patterns.gd").PARTS
var _started := false
var supplies := 0
const PATTERNS := preload("res://scripts/skills/workshop_patterns.gd")
var bounty := false
var first_elite := true
var receipt := ""
var pilgrim_steps := 0
var contracts: Array[Dictionary] = []
var pending_mark := ""
var pending_targets: Array = []
var replacing := false
var stamps: int:
	get: return int(not pending_mark.is_empty())

func accepts(index: int, skill: String) -> bool:
	return [index, skill] in pending_targets

func grant_mark(flow: RefCounted) -> void:
	if not pending_mark.is_empty(): return
	var free := {}
	var occupied := {}
	for index: int in flow.shop.owned:
		var record: Dictionary = flow.shop.owned[index]
		var unit := RecruitmentShop.make_recruit(RunFlowState.STARTER_ROSTER.characters[index],record,&"imprint")
		if unit == null: continue
		for skill: String in ["basic", "ultimate"]:
			var filled: bool = record.get("imprints",{}).has(skill)
			var pool := occupied if filled else free
			for mark: String in PATTERNS.MARKS:
				if not PATTERNS.compatible(unit,skill,mark): continue
				if not mark_error(flow.shop.owned,index,skill,mark,filled).is_empty(): continue
				if not pool.has(mark): pool[mark] = []
				pool[mark].append([index,skill])
	# Sample marks uniformly, without giving extra weight to versatile marks.
	replacing = free.is_empty()
	var eligible := occupied if replacing else free
	if eligible.is_empty(): return
	var rng := RunRandom.create_rng(flow.root_seed,flow.act.id,&"imprint",flow.current_node_id)
	var keys := eligible.keys()
	keys.sort()
	pending_mark = keys[rng.randi_range(0,keys.size()-1)]
	pending_targets = eligible[pending_mark]
	flow.visit_history[-1][&"imprint_offer"] = pending_mark

func mark_error(team: Dictionary, index: int, skill: String, mark: String, replace := false) -> String:
	var current: Dictionary = team[index].get("imprints",{})
	if current.has(skill) and not replace: return "这一招已有锻印。"
	if mark in current.values(): return "同一位队员的普攻和大招需要不同锻印。"
	var used := 0
	for member: Dictionary in team.values():
		if mark in member.get("imprints",{}).values(): used += 1
	if used >= 2: return "本局已有两名队员刻下【%s】。" % mark
	return ""

func enter_act() -> void:
	contracts.clear()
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
	if row == 1 and flow != null: grant_mark(flow)
	if opening and row == 2:
		supplies += 1
		notes.append("散件装备箱 +1")
	if room == &"elite":
		first_elite = false
		if bounty:
			bounty = false
			supplies += 1
			notes.append("悬赏兑现 · 散件装备箱 +1")
	if flow != null and &"boss_voucher" in flow.relic_ids and room == &"boss":
		supplies += 1
		notes.append("渡关文牒 · 装备箱 +1")
	if flow != null and &"pilgrim" in flow.relic_ids:
		pilgrim_steps = (pilgrim_steps+1)%4
		if pilgrim_steps == 0:
			supplies += 1
			notes.append("远行木屐 · 装备箱 +1")
	receipt = "   ".join(notes)

func contract_summary(flow: RefCounted) -> String:
	var totals := {"win": 0, "elite": 0, "boss": 0}
	for deal in contracts:
		totals[deal.target] += int(deal.payment)
	var labels := PackedStringArray()
	if totals.win: labels.append("下战获胜 +%d 金" % totals.win)
	if totals.elite or bounty:
		if can_reach_elite(flow):
			var elite := "精英过关"
			if totals.elite: elite += " +%d 金" % totals.elite
			if bounty: elite += " +1 箱"
			labels.append(elite)
		else:
			labels.append("精英悬赏已错过")
	if totals.boss: labels.append("首领过关 +%d 金" % totals.boss)
	return "   ·   ".join(labels)


func settle_contracts(room: StringName, outcome: StringName, visit: Dictionary) -> int:
	var paid := 0
	for i in range(contracts.size() - 1, -1, -1):
		var deal := contracts[i]
		if deal.target != "win" and deal.target != String(room): continue
		contracts.remove_at(i)
		var earns: bool = deal.target != "win" or outcome == &"victory"
		if earns: paid += int(deal.payment)
		var note := "+%d 金币" % deal.payment if earns else "未达成"
		receipt += ("   " if not receipt.is_empty() else "") + "%s · %s" % [deal.title, note]
	if paid: visit[&"contract_gold"] = paid
	return paid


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
	if kind == &"journey":
		preload("res://scripts/run/route_events.gd").prepare(event.id, flow, rng, offers)
		return true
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
				_add(offers, &"hunt", "接下悬赏", "本幕下一次通过精英关时，额外获得 1 个散件装备箱。绕过精英将一无所获。")
			else:
				event.description = "斥候留下了两份补给。带走装备箱，或是领取军饷？"
			offers.add_gold(&"gold", "领取军饷", 20)
		&"breach_supply":
			event.description = "破阵队缺一位向导。接下任务要追击精英。留下协防，则能分到一件护具。"
			if can_hunt(flow):
				_add(offers, &"hunt", "带路破阵", "获得轻羽靴。本幕下一次通过精英关时，额外获得 1 个散件装备箱。")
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
					"title":"熔解"+RELICS.name_of(id),"description":"失去这件遗物，获得 1 个散件装备箱，立即刻下 1 枚随机锻印。\n原效果  ·  "+RELICS.description_of(id)})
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
			_add(offers,&"double","连夜赶工","支付 25 金币，获得 1 个散件装备箱，立即刻下 1 枚随机锻印。",1,1)
			offers.proposals[-1].cost = 25
			offers.add_gold(&"gold","转让炉位",30)
		&"field_reforge":
			event.description = "炉火只够敲最后一次。锻师可以替一招刻下印记，也能把炉里的铁水铸成零件。"
			_add(offers, &"stamp", "立即刻印", "随机获得 1 枚锻印，立即为一名队员的普攻或大招刻印。晋升后保留。", 0, 1)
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
						"gain":0 if forge else 24, "description":"交出 %s #%d，换取%s。" % [item, uid, "1 枚随机锻印，立即刻印" if forge else "24 金币"]})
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
		var price := int(selected.get("cost", 0))
		flow.shop.gold += gain - price
		if price > 0:
			return "支付 %d 金币，获得%s。" % [price, RELICS.name_of(selected.new_relic)]
		return "获得 %s、%d 金币。\n在地图或战前打开商店即可整备。" % [RELICS.name_of(selected.new_relic), gain]
	if selected.kind == &"sacrifice":
		flow.relic_ids.erase(selected.old_relic)
	if selected.kind == &"scrap":
		if flow.shop.equipment.event_trade(selected.uid, "", "散件") < 0: return ""
	if selected.id == &"hunt": bounty = true
	if selected.has("contract"):
		contracts.append({"title":selected.title, "target":selected.contract, "payment":selected.payment})
	if int(selected.get("stamps",0)) > 0: grant_mark(flow)
	supplies += int(selected.get("parts",0))
	flow.shop.gold += gain - int(selected.get("cost",0))
	if not String(selected.id).begins_with("choice_"): return selected.description
	var price := int(selected.get("cost", 0))
	var payment := "支付 %d 金币。" % price if price else ""
	if selected.has("draw") or gain > 0:
		return payment + "获得 %d 金币。" % gain
	return payment + selected.description
