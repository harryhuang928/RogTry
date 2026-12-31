class_name ActDefinition
extends Resource

@export var id: StringName = &"prototype_act"
@export var display_name: String = "试炼之路"
@export var columns: int = 7
## Number of route stops between the unnumbered entry and the final boss.
@export var rows: int = 15
@export var path_count: int = 7
@export var treasure_row: int = 9
@export var elite_target: int = 5
@export var shop_target: int = 3
@export var rest_mean: float = 7.0
@export var rest_deviation: float = 1.0
@export var rest_min: int = 6
@export var rest_max: int = 7
@export var unknown_mean: float = 12.0
@export var unknown_deviation: float = 1.0
@export var unknown_min: int = 10
@export var unknown_max: int = 14
@export var weak_last_row: int = 3
@export var early_safe_rows: int = 5
@export var top_rest_exclusion: int = 3
@export var allowed_enemy_slots: Array[int] = [2, 4, 5, 6, 8]
@export var weak_encounters: Array[EncounterDefinition] = []
@export var regular_encounters: Array[EncounterDefinition] = []
@export var elite_encounters: Array[EncounterDefinition] = []
@export var boss_encounters: Array[EncounterDefinition] = []
@export var events: Array[NeutralEventDefinition] = []
@export var formation: FormationDefinition
@export var battle_rules: BattleRules
@export_group("第一幕流程")
@export var recruitment_act: bool = false
@export_range(0, 2) var recruitment_max_grade: int = 2
@export var rest_enabled: bool = true
@export var standalone_shops: bool = true
@export var treasure_gold: int = 0
@export var entry_gold: int = 0
@export var battle_gold_base: int = 10
@export var battle_gold_per_row: int = 2
@export var elite_gold_bonus: int = 0
@export var boss_gold_bonus: int = 0
@export var enemy_hp_start: float = 1.0
@export var enemy_hp_per_row: float = 0.0
@export var enemy_attack_start: float = 1.0
@export var enemy_attack_per_row: float = 0.0
## Only encounters after the fixed cache receive this additional chapter pressure.
@export var post_treasure_hp_multiplier: float = 1.0
@export var post_treasure_attack_multiplier: float = 1.0
@export var elite_stat_multiplier: float = 1.0
@export var boss_stat_multiplier: float = 1.0
@export_group("教学普通战")
@export var teaching_encounters_enabled: bool = false
## Share of candidate weight in the legal ordinary pool, not a forced quota.
@export_range(0.0, 0.25, 0.01) var teaching_weight_share: float = 0.20
## Chapter-only calibration; N1 factory panels and the layer curve stay independent.
@export_range(1.0, 3.0, 0.1) var teaching_healing_hp_multiplier: float = 1.0
@export_group("精英与首领考核")
@export var exam_encounters_enabled: bool = false
@export var encounter_buffs_enabled: bool = false
@export_group("内容扩充")
@export var content_encounters_enabled: bool = false
@export var relics_enabled: bool = false


func expand_enemy_formation() -> void:
	formation = formation.duplicate(true) as FormationDefinition
	allowed_enemy_slots.assign(range(1,10))
	formation.enemy_slots = PackedInt32Array(allowed_enemy_slots)


func scaled_encounter(source: EncounterDefinition, row: int, kind: StringName, supply_battle := false) -> EncounterDefinition:
	if not recruitment_act or source == null: return source
	var result := source.duplicate(true) as EncounterDefinition
	var rank := elite_stat_multiplier if kind == &"elite" else boss_stat_multiplier if kind == &"boss" else 1.0
	result.hp_multiplier = (enemy_hp_start + maxi(0, row - 1) * enemy_hp_per_row) * rank
	result.attack_multiplier = (enemy_attack_start + maxi(0, row - 1) * enemy_attack_per_row) * rank
	if row > treasure_row:
		result.hp_multiplier *= post_treasure_hp_multiplier
		result.attack_multiplier *= post_treasure_attack_multiplier
	preload("res://scripts/run/enemy_lineup.gd").apply(result,id,row,kind,supply_battle,treasure_row)
	result.description = "%s敌阵。生命 ×%.2f，双攻 ×%.2f；每场满状态开战。" % [display_name, result.hp_multiplier, result.attack_multiplier]
	if String(source.id).begins_with("exam_"): result.description += "\n" + source.description
	if source.has_meta(&"content_threat"): result.description += "\n" + String(source.get_meta(&"content_threat"))
	result.description += "\n敌方上阵 %d 人" % result.enemy_slots.size()
	return result


## Use the authored chapter even when loading a single act for a preview.
func configure_lineup(fight: EncounterDefinition, node: RunMapNode, level: int, seed_text: String, kind: StringName) -> void:
	if not recruitment_act: return
	var chapter := [&"first_act", &"second_act", &"third_act"].find(id) + 1
	if chapter > 0: fight.configure_challenge(level, chapter, node.row, kind, seed_text, node.id)


func event_pool() -> Array[NeutralEventDefinition]:
	var pool := events.duplicate()
	if recruitment_act:
		pool.append_array(preload("res://scripts/run/route_events.gd").for_act(id))
	return pool


func encounter_pool(kind: StringName, row: int) -> Array[EncounterDefinition]:
	match kind:
		&"monster":
			var result: Array[EncounterDefinition] = (weak_encounters if row <= weak_last_row else regular_encounters).duplicate()
			if content_encounters_enabled and row > weak_last_row:
				result.append_array(load("res://scripts/run/first_act_content_encounters.gd").ordinary_pool(row))
			if not teaching_encounters_enabled or teaching_weight_share <= 0 or row <= weak_last_row:
				return result
			var factory = load("res://scripts/run/first_act_enemy_candidates.gd").new()
			var candidates: Array[StringName] = factory.recommended_ids(row)
			if candidates.is_empty(): return result
			var base_weight := 0.0
			for entry in result: base_weight += entry.weight
			for candidate_id in candidates:
				var entry: EncounterDefinition = factory.template(candidate_id)
				if candidate_id == &"healing_patrol" and int(entry.get_meta(&"candidate_grade", 0)) == 1:
					for character in entry.enemy_characters:
						if character.definition_id == &"n1_healing_patrol_1_mechanism":
							character.base_stats.max_hp = roundi(character.base_stats.max_hp * teaching_healing_hp_multiplier)
				entry.weight = base_weight * teaching_weight_share / (1.0 - teaching_weight_share) / candidates.size()
				result.append(entry)
			return result
		&"elite":
			var result: Array[EncounterDefinition] = load("res://scripts/run/first_act_exam_encounters.gd").elite_pool() if exam_encounters_enabled else elite_encounters.duplicate()
			if content_encounters_enabled: result.append_array(load("res://scripts/run/first_act_content_encounters.gd").elite_pool())
			return result
		&"boss":
			var result: Array[EncounterDefinition] = load("res://scripts/run/first_act_exam_encounters.gd").boss_pool() if exam_encounters_enabled else boss_encounters.duplicate()
			if content_encounters_enabled: result.append_array(load("res://scripts/run/first_act_content_encounters.gd").boss_pool())
			return result
	return []


func validation_errors() -> Array[String]:
	var errors: Array[String] = []
	if recruitment_max_grade < 0 or recruitment_max_grade > 2:
		errors.append("Recruitment grade must be C, B or A")
	if not is_finite(teaching_weight_share) or teaching_weight_share < 0 or teaching_weight_share > 0.25:
		errors.append("Teaching encounter weight share must be between 0 and 0.25")
	if not is_finite(teaching_healing_hp_multiplier) or teaching_healing_hp_multiplier < 1.0 or teaching_healing_hp_multiplier > 3.0:
		errors.append("Teaching healing HP multiplier must be finite and between 1 and 3")
	if entry_gold < 0 or treasure_gold < 0 or battle_gold_base < 0 or battle_gold_per_row < 0 or elite_gold_bonus < 0 or boss_gold_bonus < 0:
		errors.append("Act rewards must be nonnegative")
	for value: float in [enemy_hp_start, enemy_attack_start, elite_stat_multiplier, boss_stat_multiplier,
			post_treasure_hp_multiplier, post_treasure_attack_multiplier]:
		if not is_finite(value) or value <= 0: errors.append("Act enemy multipliers must be finite and positive")
	for value: float in [enemy_hp_per_row, enemy_attack_per_row]:
		if not is_finite(value) or value < 0: errors.append("Act enemy growth must be finite and nonnegative")
	if not rest_enabled and (rest_min != 0 or rest_max != 0): errors.append("Disabled rest requires zero targets")
	if not standalone_shops and shop_target != 0: errors.append("Disabled shops require zero target")
	if String(id).is_empty() or String(id).contains("\n") or String(id).contains("\r"):
		errors.append("Act requires an ID without line breaks")
	if columns < 2 or columns > 32 or rows < 6 or rows > 100:
		errors.append("Act dimensions outside supported range")
	if path_count < 2 or path_count > 32 or treasure_row <= 1 or treasure_row >= rows:
		errors.append("Act paths or fixed treasure row are invalid")
	if elite_target < 0 or shop_target < 0 or rest_min < 0 or unknown_min < 0:
		errors.append("Act type targets must be nonnegative")
	if rest_min > rest_max or unknown_min > unknown_max or rest_deviation < 0.0 or unknown_deviation < 0.0:
		errors.append("Act truncated normal settings are invalid")
	for value: float in [rest_mean, rest_deviation, unknown_mean, unknown_deviation]:
		if not is_finite(value):
			errors.append("Act truncated normal parameters must be finite")
	if early_safe_rows < 0 or weak_last_row < 0 or top_rest_exclusion < 0:
		errors.append("Act depth constraints must be nonnegative")
	if allowed_enemy_slots.is_empty():
		errors.append("Act must allow at least one enemy formation slot")
	if formation == null or battle_rules == null:
		errors.append("Act must reference a formation and battle rules")
	else:
		for error in formation.validation_errors():
			errors.append("Act formation: %s" % error)
		for slot in allowed_enemy_slots:
			if slot not in formation.slots_for(&"enemy"):
				errors.append("Act enemy slot %d is not open in formation" % slot)
		for error in battle_rules.validation_errors():
			errors.append("Act battle rules: %s" % error)
	for pool: Array[EncounterDefinition] in [weak_encounters, regular_encounters, elite_encounters, boss_encounters]:
		if pool.is_empty():
			errors.append("Act encounter pool cannot be empty")
		var ids: Array[StringName] = []
		for encounter in pool:
			if encounter == null:
				errors.append("Act encounter pool contains null")
				continue
			if encounter.id in ids:
				errors.append("Duplicate encounter ID %s in pool" % encounter.id)
			ids.append(encounter.id)
			errors.append_array(encounter.validation_errors(allowed_enemy_slots))
	if events.is_empty():
		errors.append("Act event pool cannot be empty")
	var event_ids: Array[StringName] = []
	for event in event_pool():
		if event == null:
			errors.append("Act event pool contains null")
			continue
		if event.id in event_ids:
			errors.append("Duplicate event ID %s" % event.id)
		event_ids.append(event.id)
		errors.append_array(event.validation_errors())
	return errors
