extends RefCounted
## N1 candidate factory only. Never registers itself in the live chapter pool.
const CATALOG = preload("res://scripts/battle/enemy_skill_catalog.gd")
const CONFIG_PATH := "res://data/enemies/first_act_candidates.json"
var _data: Dictionary = {}
var _skills = CATALOG.new()

func _init() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if parsed is Dictionary: _data = parsed

func version() -> String:
	return String(_data.get("version", ""))

func ids() -> Array[StringName]:
	var result: Array[StringName] = []
	for row: Dictionary in _data.get("candidates", []): result.append(StringName(row.id))
	return result

func specification(id: StringName) -> Dictionary:
	for row: Dictionary in _data.get("candidates", []):
		if StringName(row.id) == id: return row.duplicate(true)
	return {}

## Pool integration uses these UNSCALED templates and the existing ActDefinition
## scaling path. Grade II is available only through the explicit isolated flag.
func template(id: StringName, grade: int = 1, isolated: bool = false) -> EncounterDefinition:
	var spec := specification(id)
	if spec.is_empty() or grade not in [1, 2] or (grade == 2 and not isolated): return null
	var result := EncounterDefinition.new()
	result.id = StringName("n1_%s_%d" % [id, grade])
	result.display_name = String(spec.name) + (" I" if grade == 1 else " II（隔离对照）")
	result.tags.assign([StringName(spec.category), &"first_act_candidate"])
	result.description = String(spec.threat) if grade == 1 else "II档隔离对照，不用于正式投放。"
	result.enemy_slots.assign(spec.slots)
	for role: String in spec.roles:
		var source := "%s_%d" % [spec.category, grade] if role == "mechanism" else "neutral_guard" if role == "escort" else "neutral_archer"
		# Catalog creates fresh definitions. Copy the skill module, replace the panel.
		var character: CharacterDefinition = _skills.character(source)
		var stats: Dictionary = spec.stats if role == "mechanism" else _data.escort_stats if role == "escort" else _data.archer_stats
		character.definition_id = StringName("%s_%s" % [result.id, role])
		character.base_stats = _stats(stats)
		if role == "escort":
			character.display_name = "护送卫兵"
			character.profession = CharacterDefinition.Profession.TANK
		elif role == "archer": character.display_name = "巡队射手"
		result.enemy_characters.append(character)
	result.set_meta(&"candidate_id", id)
	result.set_meta(&"candidate_grade", grade)
	result.set_meta(&"candidate_version", version())
	return result

## Convenience for isolated previews/tests. Do not also scale the base panels.
func for_row(act: ActDefinition, id: StringName, row: int, grade: int = 1, isolated: bool = false) -> EncounterDefinition:
	var spec := specification(id)
	if act == null or spec.is_empty() or row < 1 or row > act.rows: return null
	if not isolated and (row < int(spec.row_min) or row > int(spec.row_max)): return null
	var source := template(id, grade, isolated)
	if source == null: return null
	return act.scaled_encounter(source, row, StringName(spec.kind))

func recommended_ids(row: int) -> Array[StringName]:
	var result: Array[StringName] = []
	for id in ids():
		var spec := specification(id)
		if row >= int(spec.row_min) and row <= int(spec.row_max): result.append(id)
	return result

## Read the EXACT encounter already assigned to the node. This never rolls an
## encounter, reads hidden nodes, changes a template or applies chapter scaling.
func threat_summary(encounter: EncounterDefinition) -> Dictionary:
	if encounter == null or not encounter.validation_errors().is_empty(): return {}
	var spec := specification(encounter.get_meta(&"candidate_id", &""))
	if spec.is_empty(): return {}
	var units: Array[Dictionary] = []
	var party := encounter.create_party()
	for index in range(encounter.enemy_slots.size()):
		var recruit: RunUnit = party[encounter.enemy_slots[index]]
		var stats := recruit.get_stats()
		var panel := {}
		for field in UnitStats.NUMERIC_FIELDS: panel[String(field)] = stats.get(field)
		units.append({"slot":encounter.enemy_slots[index], "name":recruit.display_name,
			"stats":panel, "skills":recruit.describe_build()})
	return {"id":String(encounter.id), "name":encounter.display_name,
		"grade":int(encounter.get_meta(&"candidate_grade", 1)), "category":spec.category,
		"text":"主要威胁：\n" + String(units[1].skills),
		"units":units, "counterplay":spec.counterplay.duplicate(), "version":version()}

func recommended_gold(act: ActDefinition, row: int) -> int:
	# Candidates are normal battles; no extra mechanism premium or double reward.
	return act.battle_gold_base + act.battle_gold_per_row * row

func _stats(panel: Dictionary) -> UnitStats:
	var value := UnitStats.new()
	value.max_hp = int(panel.hp)
	value.physical_attack = int(panel.physical)
	value.magic_attack = int(panel.magic)
	value.physical_defense = int(panel.defense)
	value.magic_defense = int(panel.defense)
	value.speed = int(panel.speed)
	value.hit_rate = 1.0
	return value
