class_name BattleEntrySetup
extends RefCounted
## Entry is assembled once: hero team effects, personal passives, initial HP.


static func apply(units: Array[BattleUnit]) -> bool:
	var ids: Array[StringName] = []
	for unit: BattleUnit in units:
		if unit == null or unit.entry_completed or unit.entity_id in ids:
			return false
		ids.append(unit.entity_id)
	# Hero effects include the caster and only the supplied initial team members.
	for caster: BattleUnit in units:
		var hero := caster.get_hero_skill()
		if hero == null or not caster.is_alive():
			continue
		var source := StringName("entry:%s:%s" % [caster.entity_id, hero.effect_id])
		for target: BattleUnit in units:
			if target.team_id == caster.team_id:
				target.add_entry_modifier(StatModifier.create(
					StringName("%s:max_hp" % source), source, &"max_hp", hero.amount
				))
	for unit: BattleUnit in units:
		if not unit.is_alive():
			continue
		for passive: EntryEffectDefinition in unit.get_entry_passives():
			var stat := unit.get_stats().higher_attack_stat()
			var source := StringName("entry:%s:%s" % [unit.entity_id, passive.effect_id])
			unit.add_entry_modifier(StatModifier.create(
				StringName("%s:%s" % [source, stat]), source, stat,
				passive.amount, StatModifier.Operation.PERCENT
			))
	for unit: BattleUnit in units:
		unit.complete_entry()
	return true
