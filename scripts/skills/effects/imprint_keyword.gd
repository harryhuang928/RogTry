extends EffectKeyword
## Positional commands and team setups emit their own events only on success.

func validation_errors() -> PackedStringArray:
	return PackedStringArray() if parameters.get("imprint") in ["传令", "合击"] else PackedStringArray(["Unknown imprint"])

func label() -> String:
	return "锻印·" + String(parameters.imprint)

func execute(runtime, owner: BattleUnit, target: BattleUnit, _binding, context: Dictionary) -> bool:
	if parameters.imprint == "传令":
		return runtime.imprints.command(owner)
	return runtime.imprints.combo(owner, target, context)
