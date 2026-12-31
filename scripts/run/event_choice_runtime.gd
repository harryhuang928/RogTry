extends RefCounted
## One visit's frozen offers. Rendering and failed submissions never draw again.
const RELICS := preload("res://scripts/relics/relic_catalog.gd")
const ROSTER := preload("res://data/characters/starter_roster.tres")
const CHAPTER_OFFERS := preload("res://scripts/run/chapter_event_offers.gd")
var proposals: Array[Dictionary] = []
var last_error: String = ""

static func equipment_pool(flow: RefCounted, quality: String) -> Array[String]:
	var result: Array[String] = []
	for id: String in flow.shop.equipment.catalog:
		var definition: EquipmentDefinition = flow.shop.equipment.catalog[id]
		if definition.shop_allowed and definition.kind == "static" and definition.quality == quality:
			result.append(id)
	result.sort()
	return result

static func idle_items(flow: RefCounted, quality: String = "") -> Array[int]:
	var result: Array[int] = []
	for uid: int in flow.shop.equipment.instances:
		if flow.shop.equipment.event_trade_valid(uid, quality): result.append(uid)
	result.sort()
	return result

static func owned_relics(flow: RefCounted, owned: bool) -> Array[StringName]:
	var result: Array[StringName] = []
	for id: StringName in RELICS.run_ids():
		if (id in flow.relic_ids) == owned: result.append(id)
	# StringName ordering depends on interned names in this process. Keep
	# seeded exchanges independent of which UI and scripts loaded first.
	result.sort_custom(func(a: StringName,b: StringName): return String(a) < String(b))
	return result

static func exchangeable_relics(flow: RefCounted) -> Array[StringName]:
	var result: Array[StringName] = []
	for id in owned_relics(flow, true):
		if not RELICS.exchange_candidates(id, flow.relic_ids).is_empty(): result.append(id)
	return result

static func is_eligible(event: NeutralEventDefinition, flow: RefCounted, row: int) -> bool:
	if event.choice_kind == &"": return true
	if flow.shop == null: return false
	if CHAPTER_OFFERS.handles(event.choice_kind): return CHAPTER_OFFERS.is_eligible(event, flow, row)
	match event.choice_kind:
		&"crossroad_supplies": return true
		&"merchant_cache": return row >= 4 and not equipment_pool(flow, "成装").is_empty()
		&"stranded_recruit": return not flow.shop.event_recruit_candidates().is_empty()
		&"equipment_recovery": return not idle_items(flow).is_empty()
		&"field_reforge": return not idle_items(flow, "散件").is_empty() and not equipment_pool(flow, "成装").is_empty()
		&"relic_exchange": return not exchangeable_relics(flow).is_empty()
	return false

func prepare(event: NeutralEventDefinition, flow: RefCounted) -> void:
	proposals.clear()
	var rng := RunRandom.create_rng(flow.root_seed, flow.act.id, &"event_choices", flow.current_node_id)
	if flow.workshop != null and flow.workshop.prepare(event, flow, rng, self): return
	if CHAPTER_OFFERS.handles(event.choice_kind):
		proposals.assign(CHAPTER_OFFERS.prepare(event, flow, rng))
		if proposals.is_empty(): add_leave("离开")
		return
	match event.choice_kind:
		&"crossroad_supplies":
			add_gold(&"gold", "领取路费", event.fallback_gold)
			add_equipment(&"equipment", "带走装备", draw(equipment_pool(flow, "散件"), rng, ""), 0, flow)
		&"merchant_cache":
			var choices := equipment_pool(flow, "成装")
			var first_item: String = draw(choices, rng, "")
			choices.erase(first_item)
			add_equipment(&"rare", "购买成装", first_item, event.offer_price, flow)
			add_equipment(&"epic", "购买成装", draw(choices, rng, ""), event.offer_price, flow)
			add_leave("留钱赶路")
		&"stranded_recruit":
			var card: Dictionary = draw(flow.shop.event_recruit_candidates(), rng, {})
			var details := "当前没有合适的雇员。"
			if not card.is_empty():
				var definition: CharacterDefinition = ROSTER.characters[int(card.index)]
				details = "C阶 %s · %s  ·  悬停查看技能\n从本局牌库消耗1张实体牌，没有合法空位时进入备战。" % [definition.display_name, definition.profession_name()]
			proposals.append({"id": &"recruit", "title": "雇用同行", "description": "支付%d金币。\n%s" % [event.offer_price, details], "kind": &"recruit", "cost": event.offer_price, "card": card})
			add_gold(&"delivery", "帮忙送信", event.fallback_gold)
		&"equipment_recovery":
			var items := idle_items(flow)
			for index in range(mini(2, items.size())):
				var uid: int = draw(items, rng, -1)
				items.erase(uid)
				var definition: EquipmentDefinition = flow.shop.equipment.catalog[String(flow.shop.equipment.instances[uid].definition)]
				var gain := floori(float(definition.price) / 2.0)
				proposals.append({"id": StringName("sell_%d" % uid), "title": "出售 %s #%d" % [definition.display_name, uid], "description": "失去此背包实例，获得%d金币。\n%s" % [gain, definition.describe()], "kind": &"sell", "cost": 0, "gain": gain, "uid": uid, "old_definition": String(definition.id)})
			add_leave("原样保留")
		&"field_reforge":
			var uid: int = draw(idle_items(flow, "散件"), rng, -1)
			var target: String = draw(equipment_pool(flow, "成装"), rng, "")
			var old_id := ""
			var old_text := "缺少合适旧物"
			if uid >= 0:
				old_id = String(flow.shop.equipment.instances[uid].definition)
				old_text = item_text(flow, old_id) + "\n实例 #%d" % uid
			proposals.append({"id": &"reforge", "title": "以旧换新", "description": "支付%d金币并交出：\n%s\n\n获得1件全新装备：\n%s" % [event.offer_price, old_text, item_text(flow, target)], "kind": &"reforge", "cost": event.offer_price, "uid": uid, "old_definition": old_id, "equipment": target})
			add_gold(&"delivery", "领取搬运报酬", event.fallback_gold)
		&"relic_exchange":
			var old_id: StringName = draw(exchangeable_relics(flow), rng, &"")
			var new_id: StringName = draw(RELICS.exchange_candidates(old_id, flow.relic_ids), rng, &"")
			proposals.append({"id": &"exchange", "title": "交换遗物", "description": "交换可获得同品级或更低品级遗物。支付%d金币并交出：\n%s\n\n获得：\n%s\n下一场战斗开始使用新遗物。" % [event.offer_price, relic_text(old_id), relic_text(new_id)], "kind": &"relic", "cost": event.offer_price, "old_relic": old_id, "new_relic": new_id})
			add_leave("保持现有构筑")
	if proposals.is_empty(): add_leave("离开")

func views(flow: RefCounted) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for proposal: Dictionary in proposals:
		var reason := unavailable_reason(proposal, flow)
		var view := {"id": proposal.id, "title": proposal.title, "description": proposal.description, "enabled": reason.is_empty(), "reason": reason}
		view.cost = int(proposal.get("cost", 0))
		view.gain = int(proposal.get("gain", 0))
		# Pass only public, fixed preview data. Never expose the mutable offer or draw again.
		match proposal.kind:
			&"cache": view.relic_id = proposal.new_relic
			&"cache_gear": view.equipment_ids = [proposal.equipment]
			&"scrap": view.equipment_ids = [proposal.old_definition]
			&"equipment": view.equipment_ids = [proposal.equipment]
			&"reforge":
				view.equipment_ids = [proposal.equipment]
				view.old_equipment = proposal.old_definition
				view.old_uid = proposal.uid
			&"equipment_bundle": view.equipment_ids = proposal.equipments.duplicate()
			&"sell": view.equipment_ids = [proposal.old_definition]
			&"relic":
				view.relic_id = proposal.new_relic
				view.old_relic = proposal.old_relic
			&"recruit":
				if not proposal.card.is_empty():
					view.recruit_id = ROSTER.characters[proposal.card.index].definition_id
					view.grade = proposal.card.grade
		result.append(view)
	return result

func unavailable_reason(proposal: Dictionary, flow: RefCounted) -> String:
	var cost := int(proposal.get("cost", 0))
	if flow.shop.gold < cost: return "金币不足，还差%d金币。" % (cost - flow.shop.gold)
	match proposal.kind:
		&"cache_gear":
			if not flow.shop.equipment.catalog.has(proposal.equipment) or not preload("res://scripts/skills/workshop_patterns.gd").GEAR.has(proposal.equipment):
				return "当前无法领取这件成装。"
		&"cache":
			if proposal.new_relic in flow.relic_ids: return "已持有这件遗物。"
		&"sacrifice":
			if proposal.old_relic not in owned_relics(flow,true): return "这件遗物已离队。"
		&"expedition":
			if proposal.id == &"hunt" and not flow.workshop.can_hunt(flow): return "当前无法接取悬赏。"
		&"scrap":
			var bag: EquipmentInventory = flow.shop.equipment
			if proposal.uid not in bag.loose_parts() or bag.instances[proposal.uid].definition != proposal.old_definition: return "这件散件已不在备战栏。"
		&"equipment_bundle":
			var ids: Variant = proposal.get("equipments")
			if not ids is Array or not flow.shop.equipment.event_bundle_valid(ids): return "展示的两件装备已不完整或不可领取。"
		&"equipment", &"reforge":
			var definition: EquipmentDefinition = flow.shop.equipment.catalog.get(String(proposal.equipment))
			if definition == null or not definition.shop_allowed or definition.kind != "static": return "当前没有这件装备。"
		&"recruit":
			if proposal.card.is_empty() or not flow.shop.event_recruit_candidates().any(func(card: Dictionary) -> bool: return card.id == proposal.card.id): return "这名雇员已不可招募。"
		&"relic":
			if proposal.old_relic not in owned_relics(flow, true) or proposal.new_relic not in RELICS.exchange_candidates(proposal.old_relic, flow.relic_ids): return "展示的遗物已不符合交换条件。"
	if proposal.kind in [&"sell", &"reforge"]:
		var quality := String(proposal.get("old_quality", "散件" if proposal.kind == &"reforge" else ""))
		if not flow.shop.equipment.event_trade_valid(int(proposal.uid), quality): return "展示的旧装备已不在背包，或已穿戴。"
		if String(flow.shop.equipment.instances[int(proposal.uid)].definition) != String(proposal.old_definition): return "展示的旧装备已经变化。"
	return ""

func commit(option_id: StringName, flow: RefCounted) -> Dictionary:
	last_error = ""
	var selected: Dictionary = {}
	for proposal: Dictionary in proposals:
		if proposal.id == option_id:
			selected = proposal
			break
	if selected.is_empty():
		last_error = "该选项已失效，请重新查看当前事件。"
		return {}
	last_error = unavailable_reason(selected, flow)
	if not last_error.is_empty(): return {}
	if selected.has("draw"):
		selected = selected.duplicate()
		selected.gain = selected.draw
	var cost := int(selected.get("cost", 0))
	var gain := int(selected.get("gain", 0))
	var result_text := String(selected.title) + "\n"
	match selected.kind:
		&"cache", &"cache_gear", &"expedition", &"scrap", &"sacrifice":
			var receipt: String = flow.workshop.commit(selected, flow)
			if receipt.is_empty(): return {}
			result_text += receipt
		&"equipment_bundle":
			var acquired: Array[int] = flow.shop.equipment.acquire_event_bundle(selected.equipments)
			if acquired.size() != 2: return {}
			flow.shop.gold -= cost
			result_text += "获得 2 件装备，已放入备战栏。\n" if cost == 0 else "支付%d金币，获得以下2件装备，均已放入背包：\n" % cost
			for id: String in selected.equipments: result_text += item_text(flow, id) + "\n"
		&"recruit":
			if not flow.shop.recruit_from_event(int(selected.card.id), cost): return {}
			result_text += "支付%d金币，招募C阶 %s。" % [cost, ROSTER.characters[int(selected.card.index)].display_name]
		&"equipment":
			if flow.shop.equipment.acquire(String(selected.equipment)) < 0: return {}
			flow.shop.gold -= cost
			if flow.workshop != null and cost == 0:
				result_text += "散件【%s】已入装备栏，可在商店或出战准备时穿戴、合成。" % flow.shop.equipment.catalog[selected.equipment].display_name
			else:
				result_text += "支付%d金币，获得1件 %s，已放入背包。" % [cost, item_text(flow, String(selected.equipment))]
		&"sell", &"reforge":
			var replacement := String(selected.get("equipment", ""))
			var quality := String(selected.get("old_quality", "散件" if selected.kind == &"reforge" else ""))
			if flow.shop.equipment.event_trade(int(selected.uid), replacement, quality) < 0: return {}
			flow.shop.gold += gain - cost
			result_text += "已交出 %s #%d。\n" % [flow.shop.equipment.catalog[String(selected.old_definition)].display_name, int(selected.uid)]
			result_text += "获得%d金币。" % gain if replacement.is_empty() else "支付%d金币，获得1件 %s，已放入背包。" % [cost, item_text(flow, replacement)]
		&"relic":
			flow.relic_ids.erase(selected.old_relic)
			flow.relic_ids.append(selected.new_relic)
			flow.shop.gold -= cost
			result_text += "支付%d金币，交出%s，获得%s。\n%s\n新效果从下一场战斗生效。" % [cost, RELICS.display_name_of(selected.old_relic), RELICS.display_name_of(selected.new_relic), RELICS.description_of(selected.new_relic)]
		&"gold":
			flow.shop.gold += gain
			result_text += "获得%d金币。" % gain
		&"leave": result_text += "保留现有金币与资产，继续旅途。"
		_: return {}
	return {"option_id": option_id, "gold_reward": gain, "gold_spent": cost, "text": result_text, "recruited": selected.kind == &"recruit"}

func add_gold(id: StringName, title: String, gain: int) -> void:
	proposals.append({"id": id, "title": title, "description": "获得%d金币。" % gain, "kind": &"gold", "gain": gain, "cost": 0})

func add_leave(title: String) -> void:
	proposals.append({"id": &"leave", "title": title, "description": "不消耗金币或资产，无收益离开。", "kind": &"leave", "cost": 0})

func add_equipment(id: StringName, title: String, equipment_id: String, cost: int, flow: RefCounted) -> void:
	var note := "免费获得1件，放入背包。" if cost == 0 else "支付%d金币，获得1件并放入背包。" % cost
	if flow.workshop != null and cost == 0: note = "获得 1 件散件，直接放入装备栏。"
	proposals.append({"id": id, "title": title, "description": note + "\n" + item_text(flow, equipment_id), "kind": &"equipment", "cost": cost, "equipment": equipment_id})

static func draw(values: Array, rng: RandomNumberGenerator, fallback: Variant) -> Variant:
	return fallback if values.is_empty() else values[rng.randi_range(0, values.size() - 1)]

static func item_text(flow: RefCounted, id: String) -> String:
	var definition: EquipmentDefinition = flow.shop.equipment.catalog.get(id)
	return "当前缺货。" if definition == null else "%s · %s\n%s" % [definition.display_name, definition.quality, definition.describe()]

static func relic_text(id: StringName) -> String:
	return "当前缺货。" if id == &"" else "%s\n%s" % [RELICS.display_name_of(id), RELICS.description_of(id)]
