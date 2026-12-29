class_name EncounterDefinition
extends Resource
## Authored enemy templates, deliberately independent of player roster indices.

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = "测试遭遇：只使用现有角色与战斗规则。"
@export var tags: Array[StringName] = []
@export var weight: float = 1.0
@export var enemy_slots: Array[int] = []
@export var enemy_characters: Array[CharacterDefinition] = []
@export var hp_multiplier: float = 1.0
@export var attack_multiplier: float = 1.0
@export var battle_buffs: Array[StringName] = []
@export var order: Dictionary = {}


func create_party() -> Dictionary:
	var party: Dictionary = {}
	if not validation_errors().is_empty(): return party
	for index in range(enemy_slots.size()):
		var slot := enemy_slots[index]
		var definition := enemy_characters[index]
		var recruit := RunUnit.create(definition, StringName("enemy:%d:%s" % [slot, definition.definition_id]))
		recruit.encounter_buffs = battle_buffs.duplicate()
		recruit.field_order = order.duplicate()
		var hp_scale := hp_multiplier * (1.5 if &"vitality" in battle_buffs else 1.0)
		if order.get("slot",-1) == slot: hp_scale *= float(order.get("health",1.0))
		recruit.add_upgrade(StatModifier.create(&"encounter_hp", &"encounter", &"max_hp", hp_scale - 1.0, StatModifier.Operation.PERCENT))
		for stat: StringName in [&"physical_attack", &"magic_attack"]:
			recruit.add_upgrade(StatModifier.create(StringName("encounter_" + String(stat)), &"encounter", stat, attack_multiplier - 1.0, StatModifier.Operation.PERCENT))
		party[slot] = recruit
	return party


func validation_errors(allowed_slots: Array[int] = [1, 2, 3, 4, 5, 6, 7, 8, 9]) -> Array[String]:
	var errors: Array[String] = []
	if not order.is_empty():
		if order.get("slot", -1) not in enemy_slots or order.get("kind", "") not in preload("res://scripts/run/field_order.gd").TYPES:
			errors.append("Field order needs a known kind and an occupied slot")
		if not order.has_all(["attack","cover"]) or order.attack < 0 or order.cover < 0 or order.cover > 100 or order.get("health",1.0) <= 0:
			errors.append("Field order has invalid combat modifiers")
	var seen_buffs: Array[StringName] = []
	for buff in battle_buffs:
		if buff not in preload("res://scripts/run/encounter_buff_catalog.gd").IDS or buff in seen_buffs:
			errors.append("Unknown or duplicate encounter buff: %s" % buff)
		seen_buffs.append(buff)
	for value: float in [hp_multiplier, attack_multiplier]:
		if not is_finite(value) or value <= 0: errors.append("Encounter stat multiplier must be finite and positive")
	if String(id).is_empty() or String(id).contains("\n") or String(id).contains("\r"):
		errors.append("Encounter requires a stable ID without line breaks")
	if display_name.strip_edges().is_empty():
		errors.append("Encounter %s requires a display name" % id)
	if not is_finite(weight) or weight <= 0.0:
		errors.append("Encounter %s weight must be positive" % id)
	if enemy_slots.is_empty() or enemy_slots.size() != enemy_characters.size():
		errors.append("Encounter %s slots and characters must have equal nonzero length" % id)
	var used: Array[int] = []
	var spirit_media := 0
	for index in range(enemy_slots.size()):
		var slot := enemy_slots[index]
		if slot not in allowed_slots or slot in used:
			errors.append("Encounter %s has illegal/duplicate slot %d" % [id, slot])
		used.append(slot)
		if index < enemy_characters.size():
			var character := enemy_characters[index]
			if character == null:
				errors.append("Encounter %s contains a null character" % id)
			else:
				if character.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM:
					spirit_media += 1
				for error in character.validation_errors():
					errors.append("Encounter %s: %s" % [id, error])
	if spirit_media > 1:
		errors.append("Encounter %s can field at most one spirit medium" % id)
	return errors
