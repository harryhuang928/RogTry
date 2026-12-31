extends RefCounted
## Frozen chapter choices use the existing atomic equipment/relic transactions.
const RELICS := preload("res://scripts/relics/relic_catalog.gd")
const KINDS: Array[StringName] = [&"breach_supply", &"quartermaster_conversion", &"last_forge", &"relic_repurposing", &"frontline_loadout", &"final_logistics"]
const COMMON_DEFENSE: Array[String] = ["C03", "C04", "C05", "C06"]
const LOADOUT_WEAPONS: Array[String] = ["R01", "R02"]
const SUPPLY_ATTACK: Array[String] = ["R01", "R02", "R07", "R08", "R09", "R10", "R17"]
const SUPPLY_DEFENSE: Array[String] = ["R03", "R04", "R05", "R06", "R12", "R13", "R14"]
const FORGE_ATTACK: Array[String] = ["E01", "E02"]
const FORGE_DEFENSE: Array[String] = ["E03", "E04", "E06"]

static func handles(kind: StringName) -> bool:
	return kind in KINDS

static func is_eligible(event: NeutralEventDefinition, flow: RefCounted, row: int) -> bool:
	if flow.shop == null: return false
	match event.choice_kind:
		&"frontline_loadout":
			return row >= 4 and not _pool(flow, LOADOUT_WEAPONS).is_empty() and _pool(flow, COMMON_DEFENSE).size() >= 2
		&"final_logistics":
			return row >= 4 and not _pool(flow, FORGE_DEFENSE).is_empty() and not _pool(flow, SUPPLY_ATTACK).is_empty() and not _pool(flow, SUPPLY_DEFENSE).is_empty()
		&"breach_supply":
			return not _idle(flow, "散件").is_empty() and not _pool(flow, SUPPLY_ATTACK).is_empty() and not _pool(flow, SUPPLY_DEFENSE).is_empty()
		&"quartermaster_conversion":
			return not _convertible_items(flow).is_empty()
		&"last_forge":
			return not _idle(flow, "成装").is_empty() and not _pool(flow, FORGE_ATTACK).is_empty() and not _pool(flow, FORGE_DEFENSE).is_empty()
		&"relic_repurposing":
			return not _exchangeable(flow).is_empty() and not _pool(flow, FORGE_DEFENSE).is_empty()
	return false

static func prepare(event: NeutralEventDefinition, flow: RefCounted, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	match event.choice_kind:
		&"frontline_loadout":
			var weapon := String(_draw(_pool(flow, LOADOUT_WEAPONS), rng, ""))
			var first := String(_draw(_pool(flow, COMMON_DEFENSE), rng, ""))
			var second := String(_draw(_pool(flow, COMMON_DEFENSE, first), rng, ""))
			result.append(_purchase(&"focus", "集中补强：一件攻击成装", weapon, event.offer_price, flow))
			result.append(_bundle([first, second], "分散防护：两件防护散件", event.premium_price, flow))
		&"final_logistics":
			var armor := String(_draw(_pool(flow, FORGE_DEFENSE), rng, ""))
			var weapon := String(_draw(_pool(flow, SUPPLY_ATTACK), rng, ""))
			var protection := String(_draw(_pool(flow, SUPPLY_DEFENSE), rng, ""))
			result.append(_purchase(&"focus", "集中防护：一件防护成装", armor, event.offer_price, flow))
			result.append(_bundle([weapon, protection], "攻防兼备：两件成装", event.premium_price, flow))
		&"breach_supply":
			var weapon := String(_draw(_pool(flow, SUPPLY_ATTACK), rng, ""))
			var armor := String(_draw(_pool(flow, SUPPLY_DEFENSE), rng, ""))
			var uid := int(_draw(_idle(flow, "散件"), rng, -1))
			result.append(_purchase(&"buy_weapon", "保留旧物，购入攻击装备", weapon, event.offer_price, flow))
			result.append(_reforge(&"trade_armor", "交出旧物，补足防护", uid, armor, "散件", event.premium_price, flow))
		&"quartermaster_conversion":
			var uid := int(_draw(_convertible_items(flow), rng, -1))
			var old_id := _old_id(flow, uid)
			var weapon := String(_draw(_pool(flow, SUPPLY_ATTACK, old_id), rng, ""))
			var old: EquipmentDefinition = flow.shop.equipment.catalog.get(old_id)
			var gain := floori(float(old.price) / 2.0) if old != null else 0
			result.append({"id": &"liquidate", "title": "将旧物变为招募资金", "description": "交出下列闲置装备，获得%d金币；不获得替代装备。\n%s\n实例 #%d" % [gain, _item(flow, old_id), uid], "kind": &"sell", "cost": 0, "gain": gain, "uid": uid, "old_definition": old_id, "old_quality": "成装"})
			result.append(_reforge(&"convert_weapon", "支付改装费，转向进攻", uid, weapon, "成装", event.offer_price, flow))
		&"last_forge":
			var uid := int(_draw(_idle(flow, "成装"), rng, -1))
			var weapon := String(_draw(_pool(flow, FORGE_ATTACK, _old_id(flow,uid)), rng, ""))
			var armor := String(_draw(_pool(flow, FORGE_DEFENSE, _old_id(flow,uid)), rng, ""))
			result.append(_reforge(&"forge_weapon", "将这件旧物铸成武器", uid, weapon, "成装", event.offer_price, flow))
			result.append(_reforge(&"forge_armor", "将这件旧物铸成防具", uid, armor, "成装", event.premium_price, flow))
		&"relic_repurposing":
			var old_id := StringName(_draw(_exchangeable(flow), rng, &""))
			var new_id := StringName(_draw(RELICS.exchange_candidates(old_id, flow.relic_ids), rng, &""))
			result.append({"id": &"retune_relic", "title": "替换遗物，调整全队配合", "description": "支付%d金币并失去：\n%s\n\n获得同品级或更低品级遗物：\n%s\n新效果从下一场战斗生效。" % [event.offer_price, _relic(old_id), _relic(new_id)], "kind": &"relic", "cost": event.offer_price, "old_relic": old_id, "new_relic": new_id})
			var armor := String(_draw(_pool(flow, FORGE_DEFENSE), rng, ""))
			result.append(_purchase(&"retain_and_equip", "保留遗物，补强单人承伤", armor, event.premium_price, flow))
	result.append({"id": &"leave", "title": "保留资源离开", "description": "不消耗金币或资产，无收益离开。", "kind": &"leave", "cost": 0})
	return result

static func _purchase(id: StringName, title: String, target: String, cost: int, flow: RefCounted) -> Dictionary:
	return {"id": id, "title": title, "description": "支付%d金币，获得1件装备放入背包。\n%s" % [cost, _item(flow, target)], "kind": &"equipment", "cost": cost, "equipment": target}

static func _reforge(id: StringName, title: String, uid: int, target: String, quality: String, cost: int, flow: RefCounted) -> Dictionary:
	var old_id := _old_id(flow, uid)
	return {"id": id, "title": title, "description": "支付%d金币并永久交出：\n%s\n实例 #%d\n\n获得1件全新装备放入背包：\n%s" % [cost, _item(flow, old_id), uid, _item(flow, target)], "kind": &"reforge", "cost": cost, "uid": uid, "old_definition": old_id, "old_quality": quality, "equipment": target}

static func _pool(flow: RefCounted, ids: Array[String], excluded: String = "") -> Array[String]:
	var result: Array[String] = []
	for id in ids:
		var item: EquipmentDefinition = flow.shop.equipment.catalog.get(id)
		if item != null and item.shop_allowed and item.kind == "static" and id != excluded: result.append(id)
	return result

static func _idle(flow: RefCounted, quality: String) -> Array[int]:
	var result: Array[int] = []
	for uid: int in flow.shop.equipment.instances:
		if flow.shop.equipment.event_trade_valid(uid, quality): result.append(uid)
	result.sort()
	return result

static func _convertible_items(flow: RefCounted) -> Array[int]:
	var result: Array[int] = []
	for uid in _idle(flow, "成装"):
		if not _pool(flow, SUPPLY_ATTACK, _old_id(flow, uid)).is_empty(): result.append(uid)
	return result

static func _exchangeable(flow: RefCounted) -> Array[StringName]:
	var result: Array[StringName] = []
	for id: StringName in RELICS.run_ids():
		if id in flow.relic_ids and not RELICS.exchange_candidates(id, flow.relic_ids).is_empty(): result.append(id)
	return result

static func _old_id(flow: RefCounted, uid: int) -> String:
	return String(flow.shop.equipment.instances[uid].definition) if flow.shop.equipment.instances.has(uid) else ""

static func _item(flow: RefCounted, id: String) -> String:
	var item: EquipmentDefinition = flow.shop.equipment.catalog.get(id)
	return "当前缺少符合条件的装备。" if item == null else "%s · %s\n%s" % [item.display_name, item.quality, item.describe()]

static func _relic(id: StringName) -> String:
	return "当前缺少符合条件的遗物。" if id == &"" else "%s\n%s" % [RELICS.display_name_of(id), RELICS.description_of(id)]

static func _draw(values: Array, rng: RandomNumberGenerator, fallback: Variant) -> Variant:
	return fallback if values.is_empty() else values[rng.randi_range(0, values.size() - 1)]

static func _bundle(ids: Array, title: String, cost: int, flow: RefCounted) -> Dictionary:
	var descriptions: Array[String] = []
	for id: String in ids: descriptions.append(_item(flow, id))
	return {"id": &"spread", "title": title, "description": "支付%d金币，获得以下2件不同装备放入背包，可分别配给队友；不自动穿戴。\n\n%s" % [cost, "\n\n".join(descriptions)], "kind": &"equipment_bundle", "cost": cost, "equipments": ids}
