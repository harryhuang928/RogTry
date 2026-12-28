extends BattleStatusDefinition
func _init() -> void:
	status_id = &"ultimate_seal"
	label = "封技"
	blocked_capability = &"ultimate"
	remove_on_source_death = false
	permits_dead_target = false
