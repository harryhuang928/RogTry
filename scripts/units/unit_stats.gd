class_name UnitStats
extends Resource
## Editable base values, or an independent snapshot of effective values.

const NUMERIC_FIELDS: Array[StringName] = [
	&"max_hp", &"physical_attack", &"magic_attack",
	&"physical_defense", &"magic_defense", &"speed",
]
const RATE_FIELDS: Array[StringName] = [
	&"critical_rate", &"anti_critical_rate", &"break_rate",
	&"block_rate", &"hit_rate", &"evasion_rate",
]

@export_group("基础数值")
@export var max_hp: int = 1
@export var physical_attack: int = 0
@export var magic_attack: int = 0
@export var physical_defense: int = 0
@export var magic_defense: int = 0
@export var speed: int = 0

@export_group("概率属性（1.0 = 100%，允许溢出）")
@export var critical_rate: float = 0.0
@export var anti_critical_rate: float = 0.0
@export var break_rate: float = 0.0
@export var block_rate: float = 0.0
## Set explicitly for each character; no implicit +100% hit chance.
@export var hit_rate: float = 0.0
@export var evasion_rate: float = 0.0


static func has_stat(stat: StringName) -> bool:
	return stat in NUMERIC_FIELDS or stat in RATE_FIELDS


func higher_attack_stat() -> StringName:
	# Confirmed tie policy: physical wins when both attacks are equal.
	return &"physical_attack" if physical_attack >= magic_attack else &"magic_attack"


func copy() -> UnitStats:
	var result := UnitStats.new()
	for field: StringName in NUMERIC_FIELDS:
		result.set(field, get(field))
	for field: StringName in RATE_FIELDS:
		result.set(field, get(field))
	return result


func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	for field: StringName in NUMERIC_FIELDS:
		var minimum := 1 if field == &"max_hp" else 0
		if int(get(field)) < minimum:
			errors.append("%s must be >= %d" % [field, minimum])
	for field: StringName in RATE_FIELDS:
		var value := float(get(field))
		if not is_finite(value) or value < 0.0:
			errors.append("%s must be finite and >= 0 in base data" % field)
	return errors
