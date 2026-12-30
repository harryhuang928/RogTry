class_name EquipmentDefinition
extends Resource
## Immutable catalog template. Progress and ownership live only in EquipmentInventory.

const PATH := "res://data/equipment/catalog.json"
# Activation bonuses apply before the party's opening effects.
const ENTRY_MORALE := {"C07":20, "R07":25, "R08":25, "R13":25, "R12":50, "E05":50, "B01":25, "B05":20}
const MAX_ENTRY_BONUS := 50
const STAT_NAMES := {"hp": "max_hp", "pa": "physical_attack", "ma": "magic_attack", "pd": "physical_defense", "md": "magic_defense", "crit": "critical_rate", "anti": "anti_critical_rate", "break": "break_rate", "block": "block_rate", "hit": "hit_rate", "evasion": "evasion_rate"}
const LABELS := {"hp": "生命", "pa": "物攻", "ma": "魔攻", "pd": "物防", "md": "魔防", "crit": "暴击", "anti": "抗暴", "break": "破击", "block": "格挡", "hit": "命中", "evasion": "闪避"}

@export var id: StringName
@export var display_name: String
@export var quality: String
@export var price: int
@export var stats: Dictionary = {}
@export var reward: Dictionary = {}
@export var kind: String = "static"
@export_multiline var description: String = ""
@export var shop_allowed: bool = true

static func load_catalog() -> Dictionary:
	var result := {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not data is Dictionary: return result
	for row: Dictionary in data.get("items", []):
		var item := EquipmentDefinition.new()
		item.id = StringName(row.id)
		item.display_name = row.name
		item.quality = row.quality
		item.price = int(row.price)
		item.stats = row.stats.duplicate(true)
		item.reward = row.reward.duplicate(true)
		item.kind = row.type
		const PATTERNS := preload("res://scripts/skills/workshop_patterns.gd")
		item.description = PATTERNS.GEAR[row.id][0] if row.id in PATTERNS.GEAR else row.effect
		item.shop_allowed = row.shop_allowed
		if not item.validation_errors().is_empty() or result.has(String(item.id)):
			push_error("Invalid equipment definition: " + String(item.id))
			return {}
		result[String(item.id)] = item
	return result

func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if id == &"" or display_name.is_empty() or price <= 0: errors.append("Missing identity or price")
	if quality not in ["普通", "稀有", "史诗"] or kind not in ["static", "growth", "quest"]: errors.append("Invalid category")
	var dimensions := stats.duplicate()
	for values: Dictionary in [stats, reward]:
		for key: String in values:
			if not STAT_NAMES.has(key) or not (values[key] is float or values[key] is int) or not is_finite(float(values[key])) or float(values[key]) < 0: errors.append("Invalid stat")
			dimensions[key] = true
	if dimensions.size() > 4: errors.append("More than four attributes")
	return errors

func values(record: Dictionary) -> Dictionary:
	var result := stats.duplicate()
	var fraction := float(record.get("layers", 0)) / 6.0 if kind == "growth" else 1.0 if record.get("completed", false) else 0.0
	for key: String in reward: result[key] = float(result.get(key, 0)) + float(reward[key]) * fraction
	return result

func entry_morale() -> int:
	return ENTRY_MORALE.get(String(id), 0)

func describe(record: Dictionary = {}) -> String:
	var parts := PackedStringArray()
	for key: String in values(record):
		var value: float = values(record)[key]
		parts.append("%s +%s%s" % [LABELS[key], str(int(value)) if is_equal_approx(value, roundf(value)) else str(value), "%" if key in ["crit", "anti", "break", "block", "hit", "evasion"] else ""])
	var text := " · ".join(parts)
	if entry_morale() > 0: text += "\n入场气势 +%d（装备合计上限 +%d）" % [entry_morale(), MAX_ENTRY_BONUS]
	if not description.is_empty(): text += "\n" + description
	if kind == "growth": text += "\n成长 %d/6 层 · 当前触发 %d/%d" % [record.get("layers", 0), record.get("progress", 0), 2 if id == &"G02" else 3]
	if kind == "quest": text += "\n任务 %d/%d%s" % [record.get("progress", 0), 6 if id == &"T01" else 12 if id == &"T02" else 3, " · 已完成" if record.get("completed", false) else ""]
	return text
