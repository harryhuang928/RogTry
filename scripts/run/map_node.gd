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
var encounter: EncounterDefinition
var resolved_type: StringName = &""
var resolved_encounter: EncounterDefinition
var resolved_event: NeutralEventDefinition


func content_signature() -> String:
	if map_type in [&"monster", &"elite", &"boss"]:
		if encounter != null and not encounter.battle_buffs.is_empty():
			var buffs := encounter.battle_buffs.duplicate()
			buffs.sort()
			return "%s:%s:%s" % [map_type, encounter.id, ",".join(buffs)]
		return "%s:%s" % [map_type, encounter.id if encounter != null else &""]
	return String(map_type)
