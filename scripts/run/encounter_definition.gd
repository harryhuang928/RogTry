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
@export var difficulty: int = 0
@export var challenge_chapter: int = 0
@export var after_cache: bool = false
@export var boss_slot: int = 0
@export var rebirth_slot: int = 0
@export var enemy_grades: Dictionary = {}
@export var enemy_routes: Dictionary = {}
@export_storage var _original_lineup: Array[CharacterDefinition] = []
@export_storage var wing_name: String = ""
@export_storage var _original_slots: Array[int] = []


## Compare the visible team as a multiset, irrespective of level, stats or position.
func group_key() -> String:
	var members := PackedStringArray()
	for unit in enemy_characters:
		members.append(unit.display_name)
	members.sort()
	return "|".join(members)


## A renamed group with the same skills is also a repeat.
func skill_group_key() -> String:
	var skills := PackedStringArray()
	for unit in enemy_characters:
		# Recruits share placeholder attacks. Their actual actions load from a
		# profession build, which stays the same across marks and promotions.
		if not unit.build_path.is_empty():
			skills.append(unit.build_path)
			continue
		var basic := String(unit.basic_skill.skill_id) if unit.basic_skill else "-"
		var ultimate := String(unit.ultimate_skill.skill_id) if unit.ultimate_skill else "-"
		skills.append(basic + "/" + ultimate)
	skills.sort()
	return "|".join(skills)


## Configure a private copy after scaling. Previews and simulation use the same party.
func configure_challenge(level: int, chapter: int, row: int, kind: StringName, seed_text: String, node_id: StringName) -> void:
	difficulty = clampi(level, 0, 100)
	challenge_chapter = chapter
	after_cache = false
	boss_slot = 0
	rebirth_slot = 0
	enemy_grades = {}
	enemy_routes = {}
	if _original_lineup.is_empty():
		_original_lineup = enemy_characters.duplicate()
		_original_slots = enemy_slots.duplicate()
	if not _original_slots.is_empty(): enemy_slots = _original_slots.duplicate()
	enemy_characters = _original_lineup.duplicate()
	for slot in enemy_slots: enemy_grades[slot] = 0
	if enemy_slots.is_empty(): return
	if kind == &"boss":
		boss_slot = int(preload("res://scripts/run/challenge_lineup.gd").BOSSES.get(id, [5])[0])
		if boss_slot not in enemy_slots: boss_slot = enemy_slots[0]
	if difficulty >= 70 and chapter >= 2:
		var rng := RunRandom.create_rng(seed_text, id, &"challenge_rebirth", node_id)
		rebirth_slot = enemy_slots[rng.randi_range(0, enemy_slots.size() - 1)]
	preload("res://scripts/run/challenge_lineup.gd").arrange(self, row, kind, seed_text, node_id)


## Shared by the battle and the public enemy information pane. Units already
## include entry passives and can be iterated in any formation order.
static func guard_slot_for(units: Array[BattleUnit], leader_slot: int) -> int:
	var best := 0
	var attack := -1
	for unit in units:
		if unit.team_id != &"enemy" or not unit.is_alive(): continue
		var slot := int(String(unit.slot_id))
		if slot == leader_slot: continue
		var stats := unit.get_stats()
		var value := maxi(stats.physical_attack, stats.magic_attack)
		if value > attack or (value == attack and slot < best):
			best = slot
			attack = value
	return best


func create_party() -> Dictionary:
	var party: Dictionary = {}
	if not validation_errors().is_empty(): return party
	for index in range(enemy_slots.size()):
		var slot := enemy_slots[index]
		var definition := enemy_characters[index]
		var recruit := RunUnit.create(definition, StringName("enemy:%d:%s" % [slot, definition.definition_id]))
		var grade := int(enemy_grades.get(slot, 0))
		for tier in mini(2, grade):
			if not recruit.promote(enemy_routes.get(slot, &"A")): return {}
		if grade == 3 and not recruit.apply_s_grade(): return {}
		recruit.challenge = {"level":difficulty, "chapter":challenge_chapter, "after_cache":after_cache,
			"boss":boss_slot, "rebirth":rebirth_slot}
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
	if difficulty < 0 or difficulty > 100 or (boss_slot != 0 and boss_slot not in enemy_slots) or (rebirth_slot != 0 and rebirth_slot not in enemy_slots):
		errors.append("Invalid encounter difficulty or challenge target")
	for slot in enemy_grades:
		if slot not in enemy_slots or enemy_grades[slot] not in [0,1,2,3]:
			errors.append("Invalid enemy grade or slot")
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
