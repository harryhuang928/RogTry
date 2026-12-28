class_name CharacterRoster
extends Resource

@export var characters: Array[CharacterDefinition] = []


func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	var ids: Array[StringName] = []
	for character: CharacterDefinition in characters:
		if character == null:
			errors.append("Roster contains a null character")
			continue
		for message: String in character.validation_errors():
			errors.append("%s: %s" % [character.definition_id, message])
		if character.definition_id in ids:
			errors.append("Duplicate character ID: %s" % character.definition_id)
		ids.append(character.definition_id)
	return errors
