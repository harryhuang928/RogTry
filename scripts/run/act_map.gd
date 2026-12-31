class_name ActMap
extends RefCounted

var nodes: Dictionary = {}
var entry_id: StringName = &"entry"
var boss_id: StringName = &"boss"
var diagnostics: Array[String] = []
var errors: Array[String] = []
var targets: Dictionary = {}
var actual_counts: Dictionary = {}
var fixed_counts: Dictionary = {}
var missing_counts: Dictionary = {}
var seed: String = ""
var generator_version: String = ""
var pruned_nodes: int = 0
var reserved_groups: Dictionary = {}


func get_node(node_id: StringName) -> RunMapNode:
	return nodes.get(node_id) as RunMapNode


func is_valid() -> bool:
	return errors.is_empty() and not nodes.is_empty()
