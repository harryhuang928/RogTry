class_name StatModifierCollection
extends RefCounted
## Owns copies; no shared Resource can mutate an installed modifier.

var _items: Array[StatModifier] = []


static func accepts(modifier: StatModifier) -> bool:
	if modifier == null or modifier.modifier_id == &"" or modifier.source_id == &"":
		return false
	if not UnitStats.has_stat(modifier.stat) or not is_finite(modifier.amount):
		return false
	if modifier.operation not in [StatModifier.Operation.FLAT, StatModifier.Operation.PERCENT]:
		return false
	return not (
		modifier.stat in UnitStats.RATE_FIELDS
		and modifier.operation == StatModifier.Operation.PERCENT
	)


func add(modifier: StatModifier) -> bool:
	if not accepts(modifier):
		return false
	for index: int in range(_items.size()):
		if _items[index].modifier_id == modifier.modifier_id:
			_items[index] = modifier.copy()
			return true
	_items.append(modifier.copy())
	return true


func remove_source(source_id: StringName) -> int:
	var removed := 0
	for index: int in range(_items.size() - 1, -1, -1):
		if _items[index].source_id == source_id:
			_items.remove_at(index)
			removed += 1
	return removed


func get_entries() -> Array[StatModifier]:
	var result: Array[StatModifier] = []
	for item: StatModifier in _items:
		result.append(item.copy())
	return result


func evaluate(base: UnitStats) -> UnitStats:
	var result := base.copy()
	for stat: StringName in UnitStats.NUMERIC_FIELDS:
		var flat := 0.0
		var percent := 0.0
		for item: StatModifier in _items:
			if item.stat != stat:
				continue
			if item.operation == StatModifier.Operation.FLAT:
				flat += item.amount
			else:
				percent += item.amount
		var minimum := 1 if stat == &"max_hp" else 0
		result.set(stat, maxi(minimum, floori((float(base.get(stat)) + flat) * (1.0 + percent))))
	for stat: StringName in UnitStats.RATE_FIELDS:
		var value := float(base.get(stat))
		for item: StatModifier in _items:
			if item.stat == stat:
				value += item.amount
		# Preserve overflow and negative debuffs until attacker/defender comparison.
		result.set(stat, value)
	return result
