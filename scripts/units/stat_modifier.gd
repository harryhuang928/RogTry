class_name StatModifier
extends Resource
## Flat rate modifiers are percentage points: 0.2 means +20 points.

enum Operation { FLAT, PERCENT }

@export var modifier_id: StringName = &""
@export var source_id: StringName = &""
@export var stat: StringName = &"physical_attack"
@export var operation: Operation = Operation.FLAT
@export var amount: float = 0.0


static func create(
	id: StringName, source: StringName, target_stat: StringName,
	value: float, op: Operation = Operation.FLAT
) -> StatModifier:
	var result := StatModifier.new()
	result.modifier_id = id
	result.source_id = source
	result.stat = target_stat
	result.operation = op
	result.amount = value
	return result


func copy() -> StatModifier:
	return StatModifier.create(modifier_id, source_id, stat, amount, operation)
