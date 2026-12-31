class_name NeutralEventDefinition
extends Resource

const CHOICE_KINDS: Array[StringName] = [
	&"crossroad_supplies", &"merchant_cache", &"stranded_recruit",
	&"equipment_recovery", &"field_reforge", &"relic_exchange",
	&"breach_supply", &"quartermaster_conversion", &"last_forge", &"relic_repurposing",
	&"frontline_loadout", &"final_logistics", &"expedition_cache", &"journey",
]

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = "流程占位：阅读说明后继续，不提供任何奖励或能力变化。"
@export var gold_reward: int = 0
## Empty keeps the original automatic gold reward event contract.
## Content identity is independent from the transaction recipe (choice_kind).
@export var choice_kind: StringName = &""
@export var offer_price: int = 0
@export var premium_price: int = 0
@export var fallback_gold: int = 0


func is_eligible(_context: Dictionary = {}) -> bool:
	return true


func validation_errors() -> Array[String]:
	var errors: Array[String] = []
	if gold_reward < 0: errors.append("Event gold reward must be nonnegative")
	if offer_price < 0 or premium_price < 0 or fallback_gold < 0:
		errors.append("Event choice prices and rewards must be nonnegative")
	if choice_kind != &"":
		if choice_kind not in CHOICE_KINDS:
			errors.append("Event %s has an unknown choice kind" % id)
		if gold_reward != 0:
			errors.append("Choice events must grant gold through their selected option")
	if String(id).is_empty() or String(id).contains("\n") or String(id).contains("\r"):
		errors.append("Event requires a stable ID without line breaks")
	if display_name.strip_edges().is_empty():
		errors.append("Event %s requires a display name" % id)
	return errors
