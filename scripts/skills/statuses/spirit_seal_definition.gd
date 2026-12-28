extends BattleStatusDefinition
func _init() -> void:
	status_id = &"spirit_seal"
	label = "封灵"
	blocked_capability = &"spirit"
	remove_on_source_death = true
	permits_dead_target = true
