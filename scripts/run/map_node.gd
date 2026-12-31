class_name RunMapNode
extends RefCounted
## Published topology and known encounters remain unchanged during a run.

var id: StringName = &""
var row: int = 0
var column: int = 0
var parents: Array[StringName] = []
var children: Array[StringName] = []
var map_type: StringName = &"unassigned"
var is_fixed: bool = false
# A supply battle is still a normal fight for entry, victory and shop handling.
var opening_gold: int = 0
var encounter: EncounterDefinition
var resolved_type: StringName = &""
var resolved_encounter: EncounterDefinition
var resolved_event: NeutralEventDefinition


func opening_reward_text() -> String:
	if opening_gold <= 0: return ""
	return "%d 金币  ·  %s" % [opening_gold, opening_items_text()]

func opening_items_text() -> String:
	if opening_gold <= 0: return ""
	var extra := "随机锻印 ×1 · 立即刻印" if row == 1 else "散件装备箱 ×1"
	return "随机散件 ×1  ·  %s" % extra


func content_signature() -> String:
	if map_type in [&"monster", &"elite", &"boss"]:
		if encounter != null and not encounter.battle_buffs.is_empty():
			var buffs := encounter.battle_buffs.duplicate()
			buffs.sort()
			return "%s:%s:%s" % [map_type, encounter.id, ",".join(buffs)]
		return "%s:%s" % [map_type, encounter.id if encounter != null else &""]
	return String(map_type)
