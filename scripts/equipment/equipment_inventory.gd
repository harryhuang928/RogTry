class_name EquipmentInventory
extends RefCounted
## One run's equipment instances. Slot changes are atomic; battle progress commits once.

const PATTERNS := preload("res://scripts/skills/workshop_patterns.gd")
const SLOT_COUNT := 3
var catalog: Dictionary = EquipmentDefinition.load_catalog()
var instances: Dictionary = {}
var revision: int = 0
var _next_id: int = 1
var _committed: Dictionary = {}

func acquire(definition_id: String) -> int:
	if not catalog.has(definition_id): return -1
	var uid := _next_id
	_next_id += 1
	instances[uid] = {"definition": definition_id, "owner": -1, "slot": -1, "layers": 0, "progress": 0, "completed": false}
	revision += 1
	return uid

## Validate the whole event reward before acquiring anything; no yields or signals intervene.
func event_bundle_valid(ids: Array) -> bool:
	if ids.size() != 2 or ids[0] == ids[1]: return false
	for id: Variant in ids:
		if not id is String: return false
		var definition: EquipmentDefinition = catalog.get(id)
		if definition == null or not definition.shop_allowed or definition.kind != "static": return false
	return true

func acquire_event_bundle(ids: Array) -> Array[int]:
	var result: Array[int] = []
	if not event_bundle_valid(ids): return result
	# acquire() has no additional failure path after catalog validation.
	for id: String in ids: result.append(acquire(id))
	return result

func event_trade_valid(uid: int, quality: String = "") -> bool:
	if not instances.has(uid): return false
	var record: Dictionary = instances[uid]
	var definition: EquipmentDefinition = catalog.get(String(record.definition))
	return int(record.owner) == -1 and int(record.slot) == -1 and definition != null \
		and definition.shop_allowed and definition.kind == "static" \
		and (quality.is_empty() or definition.quality == quality)

## An event can consume only an idle static item; replacement is a fresh instance.
## Returns zero for a sale, the new UID for an exchange, or -1 without mutation.
func event_trade(uid: int, replacement_id: String = "", required_quality: String = "") -> int:
	if not event_trade_valid(uid, required_quality): return -1
	if not replacement_id.is_empty():
		var replacement: EquipmentDefinition = catalog.get(replacement_id)
		if replacement == null or not replacement.shop_allowed or replacement.kind != "static": return -1
	instances.erase(uid)
	if not replacement_id.is_empty(): return acquire(replacement_id)
	revision += 1
	return 0

func at(owner: int, slot: int) -> int:
	if owner < 0: return -1
	for uid: int in instances:
		var item: Dictionary = instances[uid]
		if item.owner == owner and item.slot == slot: return uid
	return -1

func is_part(uid: int) -> bool:
	return instances.has(uid) and instances[uid].definition in PATTERNS.PARTS

## A sale returns the same instances, including all growth and quest progress.
func release_owner(owner: int) -> void:
	if owner < 0: return
	var released := false
	for item: Dictionary in instances.values():
		if item.owner != owner: continue
		item.owner = -1
		item.slot = -1
		released = true
	if released: revision += 1

## Check the *result* of a transfer or fusion. Replacing a copy in its own
## slot and combining two idle parts are legal, equipping a second copy isn't.
func conflict_for_move(uid: int, owner: int, slot: int, auto_combine: bool) -> String:
	if owner < 0 or not instances.has(uid): return ""
	var product: String = instances[uid].definition
	var replaced := at(owner,slot)
	if auto_combine and is_part(uid):
		var mate := replaced if is_part(replaced) and replaced != uid else _partner(owner,uid)
		if mate < 0: return ""
		product = recipe(product,instances[mate].definition)
		replaced = mate
	if not catalog.has(product) or catalog[product].quality == "散件": return ""
	for other: int in instances:
		if other in [uid,replaced]: continue
		var worn: Dictionary = instances[other]
		if worn.owner == owner and worn.definition == product:
			return "已穿戴%s，同一角色不能穿两件相同成装" % catalog[product].display_name
	return ""

func _partner(owner: int, uid: int) -> int:
	for slot in SLOT_COUNT:
		var other := at(owner, slot)
		if other != uid and is_part(other): return other
	return -1

## A portrait never silently replaces a finished item, even on a full loadout.
func quick_slot(uid: int, owner: int, auto_combine: bool) -> int:
	if not instances.has(uid) or owner < 0 or instances[uid].owner == owner: return -1
	if auto_combine and is_part(uid):
		var other := _partner(owner, uid)
		if other >= 0: return instances[other].slot
	for slot in SLOT_COUNT:
		if at(owner, slot) < 0: return slot
	return -1

## Shared by hover, drag, click and commit. A specific bag icon is a material
## target when both components match. Otherwise dragging to the tray unequips.
func move_plan(uid: int, owner: int, slot: int, owned: Dictionary, expected: int, auto_combine := false, target := -1) -> Dictionary:
	if expected != revision or not instances.has(uid) or target == uid: return {}
	if owner == -1:
		if slot != -1: return {}
	elif not owned.has(owner) or slot < 0 or slot >= SLOT_COUNT: return {}
	var item: Dictionary = instances[uid]
	if item.owner >= 0 and not owned.has(item.owner): return {}
	var other := at(owner, slot)
	if target >= 0:
		if not instances.has(target) or instances[target].owner != owner or instances[target].slot != slot: return {}
		other = target
	if not conflict_for_move(uid,owner,slot,auto_combine).is_empty(): return {}
	if auto_combine and is_part(uid):
		var partner := other if is_part(other) else _partner(owner, uid) if owner >= 0 else -1
		if partner >= 0 and partner != uid:
			var product := recipe(item.definition, instances[partner].definition)
			if not catalog.has(product) or not PATTERNS.GEAR.has(product): return {}
			return {"uid":uid, "owner":owner, "slot":instances[partner].slot, "partner":partner,
				"definition":product, "result":_next_id, "replaced":-1}
	if owner == -1: other = -1
	if item.owner == owner and item.slot == slot: return {}
	return {"uid":uid, "owner":owner, "slot":slot, "partner":-1, "definition":item.definition,
		"result":uid, "replaced":other}

func move(uid: int, owner: int, slot: int, owned: Dictionary, expected_revision: int, auto_combine := false, target := -1) -> bool:
	var plan := move_plan(uid, owner, slot, owned, expected_revision, auto_combine, target)
	if plan.is_empty(): return false
	if plan.partner >= 0:
		_fuse(uid, plan.partner, plan.definition, owner, plan.slot)
		return true
	if plan.replaced >= 0:
		instances[plan.replaced].owner = -1
		instances[plan.replaced].slot = -1
	instances[uid].owner = owner
	instances[uid].slot = slot
	revision += 1
	return true

static func recipe(a: String, b: String) -> String:
	var i := PATTERNS.PARTS.find(a)
	var j := PATTERNS.PARTS.find(b)
	if mini(i,j) < 0: return ""
	return PATTERNS.TABLE[mini(i,j)][absi(i-j)]

func loose_parts() -> Array[int]:
	var result: Array[int] = []
	for uid: int in instances:
		if instances[uid].definition in PATTERNS.PARTS and event_trade_valid(uid, "散件"):
			result.append(uid)
	return result

func combine(first: int, second: int, expected: int) -> int:
	if first == second or expected != revision: return -1
	var idle := loose_parts()
	if first not in idle or second not in idle: return -1
	var product := recipe(instances[first].definition, instances[second].definition)
	if not catalog.has(product) or not PATTERNS.GEAR.has(product): return -1
	return _fuse(first,second,product,-1,-1)

## Only called with a validated pair. acquire allocates one new UID and
## advances the revision exactly once, including for an equipped product.
func _fuse(first: int, second: int, product: String, owner: int, slot: int) -> int:
	instances.erase(first)
	instances.erase(second)
	var uid := acquire(product)
	instances[uid].owner = owner
	instances[uid].slot = slot
	return uid

func morale_bonus(owner: int, plan: Dictionary = {}) -> int:
	var total := 0
	for uid: int in instances:
		if instances[uid].owner != owner: continue
		if not plan.is_empty() and uid in [plan.uid,plan.partner,plan.replaced]: continue
		total += catalog[instances[uid].definition].entry_morale()
	if not plan.is_empty() and plan.owner == owner: total += catalog[plan.definition].entry_morale()
	return total

func snapshot() -> Dictionary:
	return instances.duplicate(true)

func apply_to(recruit: RunUnit, owner: int) -> void:
	apply_snapshot(recruit, owner, instances, catalog)

static func apply_snapshot(recruit: RunUnit, owner: int, snapshot_value: Dictionary, definitions: Dictionary) -> void:
	recruit.item_bindings.clear()
	recruit.entry_morale_bonus = 0
	for modifier: StatModifier in recruit.get_upgrades():
		if String(modifier.source_id).begins_with("equipment:"): recruit.remove_upgrades_from_source(modifier.source_id)
	for uid: int in snapshot_value:
		var record: Dictionary = snapshot_value[uid]
		if int(record.owner) != owner: continue
		var definition: EquipmentDefinition = definitions.get(String(record.definition))
		if definition == null: continue
		recruit.entry_morale_bonus = mini(EquipmentDefinition.MAX_ENTRY_BONUS, recruit.entry_morale_bonus + definition.entry_morale())
		var item_id := String(definition.id)
		if PATTERNS.GEAR.has(item_id):
			recruit.item_bindings.append(PATTERNS.item(item_id, uid, definition.display_name))
		var source := StringName("equipment:%d" % uid)
		recruit.remove_upgrades_from_source(source)
		var values := definition.values(record)
		for key: String in values:
			var stat := StringName(EquipmentDefinition.STAT_NAMES[key])
			var amount := float(values[key]) / (100.0 if stat in UnitStats.RATE_FIELDS else 1.0)
			recruit.add_upgrade(StatModifier.create(StringName("%s:%s" % [source, key]), source, stat, amount))

func valid_metrics(metrics: Dictionary, layout: Dictionary) -> bool:
	for owner: Variant in metrics:
		if not owner is int or owner not in layout.values() or not metrics[owner] is Dictionary: return false
		var row: Dictionary = metrics[owner]
		if row.size() != 7 or not row.get("alive") is bool: return false
		for key in ["crits", "ultimates", "blocks", "kills", "targets", "taken"]:
			if not row.get(key) is int or int(row[key]) < 0 or int(row[key]) > 100000: return false
	return true

func commit_victory(token: String, metrics: Dictionary) -> bool:
	return commit_battle(token, metrics, true)

func commit_battle(token: String, metrics: Dictionary, won: bool) -> bool:
	if _committed.has(token): return false
	_committed[token] = true
	for uid: int in instances:
		var record: Dictionary = instances[uid]
		if not metrics.has(int(record.owner)): continue
		var row: Dictionary = metrics[int(record.owner)]
		var id := String(record.definition)
		if id in ["G01", "G02", "G03"] and int(record.layers) < 6:
			var count := int(row[{"G01": "crits", "G02": "ultimates", "G03": "blocks"}[id]])
			var threshold := 2 if id == "G02" else 3
			var total := int(record.progress) + count
			var earned := mini(2, mini(6 - int(record.layers), int(total / threshold)))
			record.layers += earned
			# Once the per-battle cap is reached, no excess triggers are banked.
			record.progress = 0 if earned == 2 or int(record.layers) == 6 else total % threshold
		elif id in ["T01", "T02", "T03"] and not record.completed:
			var amount := int(row.kills) if id == "T01" else int(row.targets) if id == "T02" else int(int(row.taken) >= 3 and row.alive and won)
			var goal := 6 if id == "T01" else 12 if id == "T02" else 3
			record.progress = mini(goal, int(record.progress) + amount)
			record.completed = int(record.progress) >= goal
	revision += 1
	return true

static func battle_metrics(simulation: BattleSimulation, roster: CharacterRoster) -> Dictionary:
	var result := {}
	var owners := {}
	var enemy_ids := {}
	for fighter: BattleUnit in simulation.units:
		if fighter.team_id == &"enemy":
			enemy_ids[fighter.entity_id] = true
			continue
		for index in range(roster.characters.size()):
			if fighter.source_run_unit_id == StringName("ally:%s" % roster.characters[index].definition_id):
				owners[fighter.entity_id] = index
				result[index] = {"crits": 0, "ultimates": 0, "blocks": 0, "kills": 0, "targets": 0, "taken": 0, "alive": fighter.is_alive()}
	var seen := {}
	var unique_kills := {}
	var unique_targets := {}
	for event: Dictionary in simulation.events:
		if event.get("type") != &"attack": continue
		var action := int(event.get("action", 0))
		var actor: StringName = event.actor
		var critical := false
		var damaging := false
		for hit: Dictionary in event.get("targets", []):
			var target: StringName = hit.target
			if int(hit.hp_lost) <= 0: continue
			if owners.has(actor) and enemy_ids.has(target):
				damaging = true
				critical = critical or hit.resolution.outcome == &"CRITICAL"
				unique_targets["%s:%s" % [actor, target]] = int(owners[actor])
				if hit.get("killed", false): unique_kills["%s:%s" % [actor, target]] = int(owners[actor])
			if enemy_ids.has(actor) and owners.has(target):
				for kind: String in ["taken", "blocks"]:
					if kind == "blocks" and hit.resolution.outcome != &"BLOCK": continue
					var key := "%d:%s:%s" % [action, target, kind]
					if not seen.has(key):
						result[owners[target]][kind] += 1
						seen[key] = true
		if owners.has(actor):
			for kind: String in ["crits", "ultimates"]:
				var eligible: bool = critical if kind == "crits" else damaging and bool(event.ultimate)
				var key := "%d:%s:%s" % [action, actor, kind]
				if eligible and not seen.has(key):
					result[owners[actor]][kind] += 1
					seen[key] = true
	for owner: int in unique_kills.values(): result[owner].kills += 1
	for owner: int in unique_targets.values(): result[owner].targets += 1
	return result
