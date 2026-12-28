class_name FormationDefinition
extends Resource
## Slot numbers run top-to-bottom, front-to-back in each team's local space.

@export var display_name: String = "格挡阵"
@export var ordered_slots: PackedInt32Array = PackedInt32Array([2, 4, 5, 6, 8])


func is_open(slot: int) -> bool:
	return slot in ordered_slots


func action_order(slot: int) -> int:
	return ordered_slots.find(slot) + 1


static func row_of(slot: int) -> int:
	return (slot - 1) % 3


static func depth_of(slot: int) -> int:
	return floori(float(slot - 1) / 3.0)


func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	var seen: Array[int] = []
	if ordered_slots.is_empty():
		errors.append("Formation needs at least one slot")
	for slot: int in ordered_slots:
		if slot < 1 or slot > 9 or slot in seen:
			errors.append("Invalid or duplicate formation slot: %d" % slot)
		seen.append(slot)
	return errors
