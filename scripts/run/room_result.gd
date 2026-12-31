class_name RoomResult
extends RefCounted
## A value object crossing the room/flow boundary. No battle entities are retained.

var run_id: String = ""
var visit_id: int = 0
var node_id: StringName = &""
var outcome: StringName = &"completed"
var diagnostic: String = ""
var player_layout: Dictionary = {}
var player_promotions: Dictionary = {}
var available_roster: Array[int] = []
var equipment_snapshot: Dictionary = {}
var equipment_metrics: Dictionary = {}
var relic_ids: Array[StringName] = []


func costs_heart() -> bool:
	return outcome in [&"defeat", &"draw"]

## Both the animated result and the accepted visit use this one rule.
func hearts_after(remaining: int) -> int:
	return maxi(0,remaining - int(costs_heart()))


func copy() -> RoomResult:
	var result := RoomResult.new()
	result.run_id = run_id
	result.visit_id = visit_id
	result.node_id = node_id
	result.outcome = outcome
	result.diagnostic = diagnostic
	result.player_layout = player_layout.duplicate(true)
	result.player_promotions = player_promotions.duplicate(true)
	result.available_roster = available_roster.duplicate()
	result.equipment_snapshot = equipment_snapshot.duplicate(true)
	result.equipment_metrics = equipment_metrics.duplicate(true)
	result.relic_ids = relic_ids.duplicate()
	return result


func same_value(other: RoomResult) -> bool:
	return other != null and run_id == other.run_id and visit_id == other.visit_id \
		and node_id == other.node_id and outcome == other.outcome \
		and diagnostic == other.diagnostic and player_layout == other.player_layout \
		and player_promotions == other.player_promotions \
		and available_roster == other.available_roster \
		and relic_ids == other.relic_ids \
		and equipment_snapshot == other.equipment_snapshot and equipment_metrics == other.equipment_metrics
