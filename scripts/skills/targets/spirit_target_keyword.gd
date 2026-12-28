class_name SpiritTargetKeyword
extends TargetKeyword
func validation_errors() -> PackedStringArray:
	return PackedStringArray() if count == 1 else PackedStringArray(["Spirit target requires count 1"])
func select(actor: BattleUnit, sim, _context: Dictionary = {}) -> Array[BattleUnit]:
	var result: Array[BattleUnit] = []
	for unit: BattleUnit in sim.units:
		if unit.team_id != actor.team_id and unit.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM and (unit.is_alive() or include_dead):
			result.append(unit)
			break
	return result
func label() -> String:
	return "[敌方通灵师%s]" % ("·含阵亡" if include_dead else "")
