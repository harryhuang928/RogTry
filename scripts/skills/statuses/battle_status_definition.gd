class_name BattleStatusDefinition
extends Resource
@export var status_id: StringName
@export var label: String
@export var blocked_capability: StringName
@export var control: bool = true
@export var remove_on_source_death: bool = false
@export var permits_dead_target: bool = false
