extends RefCounted
## Run-owned inventory uses IDs; all mutable effects live in a battle runtime.
const OPENING: Array[StringName] = [&"war_banner", &"counter_bastion", &"soul_lantern"]
const RUN: Array[StringName] = [&"march_drum", &"reserve_ward", &"field_medicine", &"echo_hourglass", &"spirit_chime", &"crit_sigil", &"guard_clasp", &"cleave_mark", &"binding_seal", &"followthrough_badge", &"ward_pact"]
const DATA := {
	&"crit_sigil": ["猎隙徽记", "我方出手实际造成暴击伤害后，仍存活的出手者获得5气势。同次出手最多触发1次，每战全队共3次；满气也消耗次数。", &"common"],
	&"guard_clasp": ["固守扣环", "我方成功格挡且未阵亡时，立即回复该角色5%最大生命。每战全队共2次；禁疗或满血仍消耗次数，不复活，攻击免疫不触发。", &"common"],
	&"cleave_mark": ["展锋印记", "我方同次出手实际扣除至少2名不同敌人的生命后，仍存活的出手者获得8气势。每战全队共2次；未命中、完全免疫和重复命中同一敌人不计入，满气也消耗次数。", &"rare"],
	&"binding_seal": ["缚敌刻印", "我方实际对敌人新增控制或封印时，气势最低的其他存活队友获得8气势；同气势优先小阵位。同次出手最多1次，每战全队共2次；控制保护抵消或刷新已有同类状态不触发，满气也消耗次数。", &"rare"],
	&"followthrough_badge": ["接战徽章", "我方本场首次完成额外出手并结算超限代价后，若出手者仍存活，则自身获得15气势。每战全队仅1次；受控跳过不触发，满气也消耗次数，不授予额外出手。", &"epic"],
	&"ward_pact": ["守阵契印", "敌方整次出手结算后，若我方成功免疫，则首位成功免疫者以外生命比例最低的存活队友获得1层攻击免疫，至本回合结束；同生命比例优先小阵位。每战全队仅1次，共享免疫不重复触发，后续免疫不再补给；无其他队友不生效。", &"epic"],
	&"war_banner": ["破晓战旗", "每场战斗入场效果结算后，我方全体获得15气势，不超过容量。", &"rare"],
	&"counter_bastion": ["反攻壁垒", "入场后我方阵位编号最小的2名存活角色各获得1层攻击免疫，至第1回合结束。这2名角色本场首次成功免疫攻击后各获得10气势；穿透与未命中不触发。", &"epic"],
	&"soul_lantern": ["引魂明灯", "入场后我方通灵师获得2积魂；仍按原有阈值与封灵规则通灵。没有通灵师时不生效。", &"rare"],
	&"march_drum": ["行军鼓", "我方每名角色本场前3次普通行动完成后，各额外获得3气势。额外出手、受控跳过及阵亡出手者不触发。", &"common"],
	&"reserve_ward": ["后备护符", "第2回合开始时，我方生命比例最低的1名存活角色获得1层攻击免疫，至本回合结束。同生命比例按阵位编号从小到大选择。", &"rare"],
	&"field_medicine": ["急救药箱", "第2回合开始时，为我方生命比例最低的1名存活角色回复其15%最大生命，每战仅一次；受禁疗影响，不复活。同生命比例按阵位编号从小到大选择。", &"common"],
	&"echo_hourglass": ["回响沙漏", "我方累计完成第8次普通行动后，若出手者仍存活且战斗未结束，则获得1次额外出手。每场仅一次，额外出手与受控跳过不计数。", &"epic"],
	&"spirit_chime": ["唤灵风铃", "我方通灵师本场首次成功通灵时，我方全体存活角色获得10气势。每场仅一次；封灵期间不提前触发。", &"rare"],
}
const QUALITIES: Array[StringName] = [&"common", &"rare", &"epic"]
const QUALITY_NAMES := {&"common": "普通", &"rare": "稀有", &"epic": "史诗"}

static func opening_ids() -> Array[StringName]:
	return OPENING.duplicate()

static func run_ids() -> Array[StringName]:
	return RUN.duplicate()

static func is_valid(id: StringName) -> bool:
	return DATA.has(id)

static func name_of(id: StringName) -> String:
	return str(DATA[id][0]) if DATA.has(id) else str(id)

static func description_of(id: StringName) -> String:
	return str(DATA[id][1]) if DATA.has(id) else ""

static func quality_of(id: StringName) -> StringName:
	return DATA[id][2] if DATA.has(id) else &""

static func quality_name(id: StringName) -> String:
	return QUALITY_NAMES.get(quality_of(id), "未知")

static func display_name_of(id: StringName) -> String:
	return "%s · %s" % [quality_name(id), name_of(id)]

static func reward_weights(source: StringName, chapter: int) -> Dictionary:
	if source == &"treasure":
		if chapter <= 1: return {&"common": 100}
		return {&"common": 70, &"rare": 30} if chapter == 2 else {&"common": 40, &"rare": 60}
	if source == &"elite":
		if chapter <= 1: return {&"rare": 100}
		return {&"rare": 75, &"epic": 25} if chapter == 2 else {&"rare": 50, &"epic": 50}
	return {}

static func reward_pool(source: StringName, chapter: int) -> Array[StringName]:
	var result: Array[StringName] = []
	var weights := reward_weights(source, chapter)
	for id in RUN:
		if weights.has(quality_of(id)): result.append(id)
	return result

static func reward_description(source: StringName, chapter: int) -> String:
	var names: Array[String] = []
	for quality: StringName in reward_weights(source, chapter):
		names.append(QUALITY_NAMES[quality])
	return "遗物奖励：从本幕%s池领取一件未持有遗物；该池已集齐时仅领取金币。" % "／".join(names)

static func draw_reward(source: StringName, chapter: int, owned: Array[StringName], rng: RandomNumberGenerator) -> StringName:
	var weights := reward_weights(source, chapter)
	var groups: Dictionary = {}
	var total := 0
	for quality in QUALITIES:
		var candidates: Array[StringName] = []
		for id in reward_pool(source, chapter):
			if quality_of(id) == quality and id not in owned: candidates.append(id)
		if not candidates.is_empty():
			groups[quality] = candidates
			total += int(weights[quality])
	if total == 0: return &""
	var roll := rng.randi_range(1, total)
	for quality in QUALITIES:
		if not groups.has(quality): continue
		roll -= int(weights[quality])
		if roll <= 0:
			var candidates: Array[StringName] = groups[quality]
			return candidates[rng.randi_range(0, candidates.size() - 1)]
	return &""

static func exchange_candidates(old_id: StringName, owned: Array[StringName]) -> Array[StringName]:
	var result: Array[StringName] = []
	if old_id not in RUN: return result
	for id in RUN:
		if id not in owned and QUALITIES.find(quality_of(id)) <= QUALITIES.find(quality_of(old_id)):
			result.append(id)
	return result

static func describe(ids: Array[StringName]) -> String:
	var lines := PackedStringArray()
	for id in ids:
		if is_valid(id): lines.append("【%s】%s" % [display_name_of(id), description_of(id)])
	return "\n".join(lines)
