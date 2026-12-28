class_name UnitResourceProfile
extends Resource
## Capacity and initialization only; skill thresholds/costs are separate.

@export var initial_morale: int = 50
@export var morale_capacity: int = 100


func copy() -> UnitResourceProfile:
	var result := UnitResourceProfile.new()
	result.initial_morale = initial_morale
	result.morale_capacity = morale_capacity
	return result


func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if morale_capacity < 0:
		errors.append("morale_capacity must be >= 0")
	if initial_morale < 0 or initial_morale > morale_capacity:
		errors.append("initial_morale must be within capacity")
	return errors
