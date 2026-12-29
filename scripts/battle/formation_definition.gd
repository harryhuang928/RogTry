class_name FormationDefinition
extends Resource
## Slot numbers run top-to-bottom, front-to-back in each team's local space.

# Screen columns from left to right are rear (7–9), middle (4–6), front (1–3).
# Patterns only control placement and action order. No stat modifiers.
const PATTERNS := {
	"十字阵": [2,4,5,6,8],
	"阶梯阵": [1,4,5,8,9],
	"燕尾阵": [1,3,4,6,8],
	"丁字阵": [1,2,3,5,8],
	"右弧阵": [2,3,4,6,7],
	"锋矢阵": [2,4,6,7,9],
	"梅花阵": [1,3,5,7,9],
	"斜桥阵": [1,4,5,6,9],
	"人字阵": [3,4,5,7,9],
	"左弧阵": [3,4,6,7,8],
}

func with_pattern(pattern: String) -> FormationDefinition:
	var copy := duplicate(true) as FormationDefinition
	# Pin the chapter's enemy mask before replacing the player mask.
	copy.enemy_slots = slots_for(&"enemy").duplicate()
	copy.display_name = pattern
	copy.ordered_slots = PackedInt32Array(PATTERNS[pattern])
	return copy

@export var display_name: String = "十字阵"
@export var ordered_slots: PackedInt32Array = PackedInt32Array([2, 4, 5, 6, 8])


@export var enemy_slots: PackedInt32Array = PackedInt32Array()

func slots_for(team: StringName) -> PackedInt32Array:
	return enemy_slots if team == &"enemy" and not enemy_slots.is_empty() else ordered_slots

func is_open(slot: int) -> bool:
	return slot in ordered_slots


func action_order(slot: int, team: StringName = &"ally") -> int:
	return slots_for(team).find(slot) + 1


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
	seen.clear()
	for slot in enemy_slots:
		if slot < 1 or slot > 9 or slot in seen: errors.append("Invalid enemy slot: %d" % slot)
		seen.append(slot)
	return errors
