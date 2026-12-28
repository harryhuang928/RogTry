class_name ExtraKeyword
extends EffectKeyword

func perform(runtime, owner: BattleUnit, target: BattleUnit, _binding, context: Dictionary) -> bool:
	for index in range(int(parameters.get("amount", 1))):
		runtime.pending_extras.append({"owner":owner,"target":target,"parameters":parameters.duplicate(true)})
	return true
