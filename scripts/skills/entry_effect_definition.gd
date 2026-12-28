class_name EntryEffectDefinition
extends Resource
## Only the two currently requested entry effects; not a general trigger DSL.

enum Kind { HIGHER_ATTACK_PERCENT, ALLY_MAX_HP_FLAT }

@export var effect_id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var kind: Kind = Kind.HIGHER_ATTACK_PERCENT
@export var amount: float = 0.0


func copy() -> EntryEffectDefinition:
	var result := EntryEffectDefinition.new()
	result.effect_id = effect_id
	result.display_name = display_name
	result.description = description
	result.kind = kind
	result.amount = amount
	return result


func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if effect_id == &"" or display_name.strip_edges().is_empty():
		errors.append("Entry effect requires an ID and name")
	if kind not in [Kind.HIGHER_ATTACK_PERCENT, Kind.ALLY_MAX_HP_FLAT]:
		errors.append("Unsupported entry effect kind")
	if not is_finite(amount) or amount < 0.0:
		errors.append("Entry effect amount must be finite and >= 0")
	return errors
