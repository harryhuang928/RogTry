class_name RecruitmentShop
extends RefCounted
## Run-owned inventory and finite stock. Quotes are read-only; purchase is atomic.

const GRADES := ["C", "B", "A", "S"]
const RULES_PATH := "res://data/run/recruitment_rules.json"

var rules: Dictionary = {}
var gold: int = 0
var owned: Dictionary = {}
var stock: Array[Dictionary] = []
var offers: Array[Dictionary] = []
var locked: Array[int] = []
var revision: int = 0
var max_offer_grade: int = 2
var refresh_count: int = 0
var refresh_surcharge := 0
# Paid tickets belong to the current incarnation, not every unit ever bought with that name.
var _tickets: Dictionary = {}
var is_open: bool = false
var last_error: String = ""
var transactions: Array[Dictionary] = []
var _roster: CharacterRoster
var _rng: RandomNumberGenerator
var equipment := EquipmentInventory.new()
var equipment_offers: Array[String] = []
var equipment_locked: Array[int] = []
var equipment_rules: Dictionary = {}
var _equipment_rng: RandomNumberGenerator
var _campaign: bool = false
var _last_fighters: Array[int] = []


func initialize(roster: CharacterRoster, rng: RandomNumberGenerator, equipment_rng: RandomNumberGenerator = null, grade_limit: int = 2) -> void:
	_roster = roster
	_campaign = false
	_last_fighters.clear()
	max_offer_grade = clampi(grade_limit, 0, 2)
	_rng = rng
	_equipment_rng = equipment_rng
	equipment = EquipmentInventory.new()
	equipment_offers.clear()
	equipment_locked.clear()
	equipment_rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/equipment/shop_rules.json"))
	rules = JSON.parse_string(FileAccess.get_file_as_string(RULES_PATH))
	gold = int(rules.starting_gold)
	owned.clear()
	stock.clear()
	offers.clear()
	locked.clear()
	transactions.clear()
	revision = 0
	refresh_count = 0
	refresh_surcharge = 0
	_tickets.clear()
	is_open = false
	last_error = ""
	for index in range(roster.characters.size()):
		for grade in range(3):
			for copy_index in range(int(rules.copies_per_grade)):
				stock.append({"id": stock.size(), "index": index, "grade": grade})


func use_workshop() -> void:
	_campaign = true
	_equipment_rng = null
	equipment_offers.clear()
	equipment_locked.clear()


func open_shop(opening: bool = false, fighters: Array = []) -> bool:
	if is_open: return false
	# Only a settled battle supplies a lineup. Reopening the shop during formation
	# changes, visiting an event or advancing an act cannot change these odds.
	if _campaign and not fighters.is_empty(): _last_fighters.assign(fighters)
	is_open = true
	refresh_count = 0
	_draw(opening)
	return true


func suspend_shop() -> void:
	# Leaving the page invalidates callbacks but keeps this visit's shelves and refresh price.
	is_open = false
	revision += 1


func resume_shop() -> bool:
	if is_open or offers.is_empty(): return false
	is_open = true
	last_error = ""
	revision += 1
	return true


func close_shop() -> void:
	is_open = false
	# Locks belong to the run: keep the exact card (including its route) for the next visit.
	for slot in range(offers.size()):
		if slot not in locked: offers[slot] = {}
	for slot in range(equipment_offers.size()):
		if slot not in equipment_locked: equipment_offers[slot] = ""
	revision += 1


func refresh_cost() -> int:
	# Prices beyond the attainable gold range must never wrap into a credit.
	return (int(rules.refresh_base_cost) + refresh_surcharge) << mini(refresh_count, 60)


func refresh(expected_revision: int) -> bool:
	last_error = ""
	if not is_open or expected_revision != revision: return _reject("商店已更新，请重新选择。")
	if locked.size() == offers.size() and equipment_locked.size() == equipment_offers.size(): return _reject("请先解锁至少一个商品位。")
	if gold < refresh_cost(): return _reject("金币不足。")
	if owned.is_empty() and gold - refresh_cost() < int(rules.prices.C): return _reject("请保留至少 15 金币招募首名角色。")
	if not has_refresh_candidates(): return _reject("没有可补入未锁定槽位的商品。")
	gold -= refresh_cost()
	refresh_count += 1
	_draw(owned.is_empty())
	return true


func has_refresh_candidates() -> bool:
	if _equipment_rng != null and equipment_locked.size() < equipment_offers.size(): return true
	if locked.size() == offers.size(): return false
	var kept_ids: Array[int] = []
	for slot in locked:
		if slot >= 0 and slot < offers.size() and not offers[slot].is_empty(): kept_ids.append(int(offers[slot].id))
	return stock.any(func(card: Dictionary) -> bool: return _eligible(card) and int(card.id) not in kept_ids)


func toggle_lock(slot: int, expected_revision: int) -> bool:
	if not is_open or expected_revision != revision or slot < 0 or slot >= offers.size() or offers[slot].is_empty(): return false
	if slot in locked: locked.erase(slot)
	else: locked.append(slot)
	revision += 1
	return true


func quote(slot: int) -> Dictionary:
	if not is_open or slot < 0 or slot >= offers.size() or offers[slot].is_empty(): return {}
	var card := offers[slot]
	if not _eligible(card) or not _in_stock(int(card.id)): return {}
	var index := int(card.index)
	var before: Dictionary = owned.get(index, {})
	var target_grade := int(card.grade) + (1 if int(before.get("grade", -1)) == int(card.grade) else 0)
	var route := String(before.get("route", ""))
	var has_routes := not _roster.characters[index].build_path.is_empty()
	var needs_route := has_routes and target_grade > 0 and route.is_empty() and int(card.grade) == 0
	if has_routes and target_grade > 0 and route.is_empty() and not needs_route:
		route = String(card.get("route", "A"))
	return {"slot": slot, "card_id": card.id, "index": index, "grade": card.grade,
		"target_grade": target_grade, "price": int(rules.prices[GRADES[int(card.grade)]]),
		"route": route, "needs_route": needs_route, "revision": revision,
		"kind": "招募" if before.is_empty() else "晋升" if int(before.grade) == int(card.grade) else "替换"}


func buy(slot: int, expected_revision: int, chosen_route: StringName = &"") -> bool:
	last_error = ""
	if not is_open or revision != expected_revision: return _reject("商店已更新，请重新选择。")
	var proposal := quote(slot)
	if proposal.is_empty(): return _reject("这张角色牌已不可购买。")
	if gold < int(proposal.price): return _reject("金币不足。")
	var route := String(proposal.route)
	if proposal.needs_route:
		if chosen_route not in [&"A", &"B"]: return _reject("请选择晋升路线。")
		route = String(chosen_route)
	elif chosen_route != &"" and String(chosen_route) != route:
		return _reject("本次购买不能更改既定路线。")
	var record := {"grade": int(proposal.target_grade), "route": route,
		"tier": mini(int(proposal.target_grade), 2) if not route.is_empty() else 0}
	var prior: Dictionary = owned.get(int(proposal.index), {})
	if prior.has("imprints"): record.imprints = prior.imprints.duplicate()
	if make_recruit(_roster.characters[int(proposal.index)], record, &"purchase_check") == null:
		return _reject("角色晋升配置无效。")
	# All validation precedes any deduction, stock removal or ownership change.
	gold -= int(proposal.price)
	owned[int(proposal.index)] = record
	_record_ticket(proposal.index, proposal.card_id, proposal.grade, proposal.price)
	stock = stock.filter(func(card: Dictionary) -> bool:
		return int(card.id) != int(proposal.card_id) and not (int(card.index) == int(proposal.index) and int(card.grade) < int(proposal.grade)))
	for position in range(offers.size()):
		if not offers[position].is_empty() and (not _in_stock(int(offers[position].id)) or not _eligible(offers[position])):
			offers[position] = {}
			locked.erase(position)
	transactions.append({"index": proposal.index, "purchased_grade": proposal.grade,
		"result": record.duplicate(true), "price": proposal.price, "gold_after": gold})
	revision += 1
	return true


func _record_ticket(index: int, card_id: int, grade: int, paid: int) -> void:
	if not _tickets.has(index): _tickets[index] = []
	_tickets[index].append({"id":card_id, "grade":grade, "paid":paid})


func sale_quote(index: int) -> Dictionary:
	if not is_open or not owned.has(index) or not _tickets.has(index): return {}
	var paid := 0
	for ticket: Dictionary in _tickets[index]:
		paid += int(ticket.paid)
	var count := 0
	for item: Dictionary in equipment.instances.values():
		if item.owner == index: count += 1
	return {"paid":paid, "refund":floori(paid * 7 / 10.0), "gear":count,
		"marks":owned[index].get("imprints", {}).size(), "allowed":owned.size() > 1,
		"index":index, "shop_revision":revision, "bag_revision":equipment.revision}


func sell(index: int, expected: int, bag_version: int) -> bool:
	if revision != expected or equipment.revision != bag_version: return _reject("队伍或装备已变化，请重新确认。")
	var offer := sale_quote(index)
	if offer.is_empty(): return _reject("角色已离队。")
	if not offer.allowed: return _reject("队伍至少保留一名角色。")
	# Release only physical tickets actually consumed on this purchase chain.
	for ticket: Dictionary in _tickets[index]:
		if _in_stock(ticket.id): return _reject("招募记录已变化。")
	equipment.release_owner(index)
	for ticket: Dictionary in _tickets[index]:
		stock.append({"id":ticket.id, "index":index, "grade":ticket.grade})
	_tickets.erase(index)
	owned.erase(index)
	_last_fighters.erase(index)
	gold += int(offer.refund)
	transactions.append({"source":"sale", "index":index, "paid":offer.paid, "refund":offer.refund, "gold_after":gold})
	revision += 1
	last_error = ""
	return true


static func make_recruit(definition: CharacterDefinition, record: Dictionary, id: StringName) -> RunUnit:
	var recruit := RunUnit.create(definition, id)
	if recruit == null: return null
	var grade := int(record.get("grade", 0))
	if grade < 0 or grade > 3: return null
	var route := StringName(record.get("route", ""))
	var tier := int(record.get("tier", 0))
	if definition.build_path.is_empty():
		if tier != 0 or route != &"": return null
	else:
		if tier != mini(grade, 2): return null
		if (grade == 0 and route != &"") or (grade > 0 and route not in [&"A", &"B"]): return null
		for stage in range(tier):
			if not recruit.promote(route): return null
	if grade == 3 and not recruit.apply_s_grade(): return null
	recruit.imprints = record.get("imprints",{}).duplicate()
	return recruit


func expanded_supply() -> bool:
	return _campaign and owned.size() >= 5


func _extra_weight(card: Dictionary) -> bool:
	var index := int(card.index)
	var grade := int(card.grade)
	# An inexpensive new hire competes with B/A only after those grades unlock.
	if not owned.has(index): return grade == 0 and max_offer_grade > 0
	# Bench units may now benefit from A+A as well.
	return owned.size() > 5 and not _last_fighters.is_empty() and index not in _last_fighters \
		and grade < 3 and grade == int(owned[index].grade)


func _expanded_choices(choices: Array[Dictionary], shown: Array[int]) -> Array[Dictionary]:
	var distinct := choices.filter(func(card: Dictionary) -> bool: return int(card.index) not in shown)
	if not distinct.is_empty(): choices = distinct
	# Extra tickets change only sampling. The physical card still leaves the pool once.
	return choices + choices.filter(_extra_weight)


func _draw(opening: bool = false) -> void:
	var s_shown := false
	var candidates: Array[Dictionary] = []
	var kept_ids: Array[int] = []
	var shown: Array[int] = []
	for slot in locked:
		kept_ids.append(int(offers[slot].id))
		if int(offers[slot].grade) == 3: s_shown = true
		shown.append(int(offers[slot].index))
	for card in stock:
		if _eligible(card) and int(card.id) not in kept_ids: candidates.append(card)
	var next: Array[Dictionary] = []
	for slot in range(int(rules.offer_slots)):
		if slot in locked:
			next.append(offers[slot])
			continue
		var choices := candidates.filter(func(card: Dictionary) -> bool:
			if s_shown and int(card.grade) == 3: return false
			return not opening or slot >= int(rules.opening_c_slots) or int(card.grade) == 0)
		if choices.is_empty():
			next.append({})
			continue
		if expanded_supply(): choices = _expanded_choices(choices, shown)
		var card: Dictionary = choices[_rng.randi_range(0, choices.size() - 1)].duplicate(true)
		if int(card.grade) == 3: s_shown = true
		shown.append(int(card.index))
		candidates = candidates.filter(func(other: Dictionary) -> bool: return int(other.id) != int(card.id))
		if int(card.grade) > 0 and not _roster.characters[int(card.index)].build_path.is_empty():
			card.route = "A" if _rng.randi_range(0, 1) == 0 else "B"
		next.append(card)
	offers = next
	_draw_equipment()
	revision += 1


func _draw_equipment() -> void:
	if _equipment_rng == null: return
	var next: Array[String] = []
	var weights: Dictionary = equipment_rules.quality_weights
	var total := 0.0
	for value: Variant in weights.values(): total += float(value)
	for slot in range(int(equipment_rules.offer_slots)):
		if slot in equipment_locked and slot < equipment_offers.size():
			next.append(equipment_offers[slot])
			continue
		var roll := _equipment_rng.randf() * total
		var quality := "散件"
		for key: String in weights:
			roll -= float(weights[key])
			if roll < 0:
				quality = key
				break
		var choices: Array[String] = []
		for id: String in equipment.catalog:
			var definition: EquipmentDefinition = equipment.catalog[id]
			if definition.shop_allowed and definition.quality == quality: choices.append(id)
		next.append(choices[_equipment_rng.randi_range(0, choices.size() - 1)] if not choices.is_empty() else "")
	equipment_offers = next


func buy_equipment(slot: int, expected_revision: int) -> bool:
	last_error = ""
	if not is_open or expected_revision != revision: return _reject("商店已更新，请重新选择。")
	if slot < 0 or slot >= equipment_offers.size(): return _reject("无效装备商品。")
	var definition: EquipmentDefinition = equipment.catalog.get(equipment_offers[slot])
	if definition == null or not definition.shop_allowed: return _reject("该装备不在当前商店供给中。")
	if gold < definition.price: return _reject("金币不足。")
	if owned.is_empty() and gold - definition.price < int(rules.prices.C): return _reject("请保留至少 15 金币招募首名角色。")
	var uid := equipment.acquire(String(definition.id))
	if uid < 0: return _reject("装备配置无效。")
	gold -= definition.price
	equipment_offers[slot] = ""
	equipment_locked.erase(slot)
	transactions.append({"equipment": String(definition.id), "instance": uid, "price": definition.price, "gold_after": gold})
	revision += 1
	return true


func toggle_equipment_lock(slot: int, expected_revision: int) -> bool:
	if not is_open or revision != expected_revision or slot < 0 or slot >= equipment_offers.size() or equipment_offers[slot].is_empty(): return false
	if slot in equipment_locked: equipment_locked.erase(slot)
	else: equipment_locked.append(slot)
	revision += 1
	return true


func _eligible(card: Dictionary) -> bool:
	if int(card.grade) > max_offer_grade: return false
	var before: Dictionary = owned.get(int(card.index), {})
	return before.is_empty() or (int(before.grade) < 3 and int(card.grade) >= int(before.grade))


## Chapter supply only expands; changing it never draws cards or resets locks/stock.
func unlock_offer_grade(grade: int) -> void:
	var next := clampi(grade, max_offer_grade, 3)
	if next == max_offer_grade: return
	if next == 3:
		# A single S ticket per hero enters the finite deck only after act III's chest.
		var base := _roster.characters.size() * int(rules.copies_per_grade) * 3
		for index in _roster.characters.size():
			stock.append({"id":base + index,"index":index,"grade":3})
	max_offer_grade = next
	revision += 1

## Event recruits never consume a character the player has reserved in a locked slot.
func event_recruit_candidates() -> Array[Dictionary]:
	var reserved: Array[int] = []
	for slot: int in locked:
		if slot >= 0 and slot < offers.size() and not offers[slot].is_empty():
			reserved.append(int(offers[slot].index))
	var result: Array[Dictionary] = []
	for card: Dictionary in stock:
		if int(card.grade) == 0 and not owned.has(int(card.index)) and int(card.index) not in reserved:
			result.append(card.duplicate(true))
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.id) < int(b.id))
	return result

func recruit_from_event(card_id: int, price: int) -> bool:
	last_error = ""
	if is_open or price < 0 or gold < price: return _reject("当前无法完成事件招募。")
	var selected: Dictionary = {}
	for card: Dictionary in event_recruit_candidates():
		if int(card.id) == card_id:
			selected = card
			break
	if selected.is_empty(): return _reject("这名雇员已不可招募。")
	var record := {"grade": 0, "route": "", "tier": 0}
	if make_recruit(_roster.characters[int(selected.index)], record, &"event_recruit_check") == null:
		return _reject("角色配置无效。")
	gold -= price
	owned[int(selected.index)] = record
	_record_ticket(selected.index, card_id, 0, price)
	stock = stock.filter(func(card: Dictionary) -> bool: return int(card.id) != card_id)
	# An event can sell the exact physical copy left on an unlocked shelf.
	for slot in offers.size():
		if int(offers[slot].get("id", -1)) == card_id:
			offers[slot] = {}
			locked.erase(slot)
	transactions.append({"source": "event", "index": selected.index, "card_id": card_id,
		"purchased_grade": 0, "result": record.duplicate(true), "price": price, "gold_after": gold})
	revision += 1
	return true


func _in_stock(card_id: int) -> bool:
	return stock.any(func(card: Dictionary) -> bool: return int(card.id) == card_id)


func _reject(message: String) -> bool:
	last_error = message
	return false
