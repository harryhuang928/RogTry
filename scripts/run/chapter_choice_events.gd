extends RefCounted
## Chapter event identities are independent from their transaction kind.

static func second_events() -> Array[NeutralEventDefinition]:
	return [
		_event(&"second_breach_supply", &"breach_supply", "破阵军需", "军需官只拨出一份物资：花金币购入攻击装备，或者交出闲置普通装备、补差价换取防具。成交后摊位关闭，也可保留资源离开。", 24, 12),
		_event(&"second_quartermaster_conversion", &"quartermaster_conversion", "军资折兑", "补给队收购闲置稀有装备。可以将展示的旧物变成金币留给后续招募，也可支付改装费换成另一件攻击装备；两种方案消耗同一件旧物。", 6, 0),
		_event(&"second_frontline_loadout", &"frontline_loadout", "前线整备", "军械车只能交付一份配给。集中补强一名输出，或用两件普通防护装备分担承伤；所有物资已展示，也可保留金币离开。", 24, 24),
	]

static func third_events() -> Array[NeutralEventDefinition]:
	return [
		_event(&"third_last_forge", &"last_forge", "终战熔炉", "最后一炉只能完成一次重铸。同一件闲置稀有装备与一笔金币，可以投向史诗武器或承伤防具；结果在交付旧物前已经展示。", 20, 20),
		_event(&"third_relic_repurposing", &"relic_repurposing", "灵枢整备所", "整备师提供两种方案：付费替换一件局内遗物，调整全队配合；或者保留遗物、花更多金币购入一件史诗防具。只能选择一项，也可原样离开。", 8, 40),
		_event(&"third_final_logistics", &"final_logistics", "终战辎重", "终战前最后一车辎重。将预算集中于一件史诗防具，或用稀有攻防两件分别补强。需要自己安排装备位，领取后可在背包调配。", 40, 40),
	]

static func _event(id: StringName, kind: StringName, label: String, text: String, price: int, premium: int) -> NeutralEventDefinition:
	var result := NeutralEventDefinition.new()
	result.id = id
	result.choice_kind = kind
	result.display_name = label
	result.description = text
	result.offer_price = price
	result.premium_price = premium
	return result
