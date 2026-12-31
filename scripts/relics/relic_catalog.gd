extends RefCounted
## Run-owned inventory uses IDs; all mutable effects live in a battle runtime.
const OPENING: Array[StringName] = [&"war_banner", &"counter_bastion", &"soul_lantern"]
const RUN: Array[StringName] = [&"march_drum", &"reserve_ward", &"field_medicine", &"echo_hourglass", &"spirit_chime", &"crit_sigil", &"guard_clasp", &"cleave_mark", &"binding_seal", &"followthrough_badge", &"ward_pact",
	&"dawn_blade", &"ink_bow", &"sun_coin", &"red_thread", &"wave_guard",
	&"glass_dart", &"rift_fang", &"sky_spur", &"lone_lily", &"soul_prism",
	&"iron_leaf", &"river_flask", &"spear_tip", &"dove", &"shell_bell",
	&"star_chart", &"reed_fan", &"snow_pear", &"moon_veil", &"horn",
	&"spirit_key", &"twin_kite", &"road_pay", &"cache_map", &"old_purse",
	&"hunter_permit", &"owl_ticket", &"promotion_pin", &"boss_voucher", &"pilgrim"]
const DATA := {
	&"crit_sigil": ["猎隙徽记", "我方暴击造成伤害后，出手者回 5 气势，攻击最高的其他队友下次出手增伤 20%。同一出手只触发一次，每战共 3 次。", &"common"],
	&"guard_clasp": ["固守扣环", "成功格挡并存活后，回复自身 5% 最大生命，给攻击最高的其他队友 1 层控制保护。全队每战 2 次，禁疗仍消耗次数。", &"common"],
	&"cleave_mark": ["展锋印记", "首位单体普攻、群攻大招的队员入场回 25 气势。全队前两次伤及多名敌人后，出手者回 8 气势，受伤者破甲和蚀魔 20% 至下回合结束。", &"rare"],
	&"binding_seal": ["缚敌刻印", "每次出手首次新增眩晕或封印，最低气势的其他队友回 8 气，下次增伤 25%。本回合其他队友再打伤受控者，附加禁疗至下回合末。每战 2 次，抵消和刷新不触发。", &"rare"],
	&"followthrough_badge": ["接战徽章", "首次额外出手结算后，若出手者存活，自身回 15 气势，攻击最高的其他队友下次出手增伤 30%。每战一次。", &"epic"],
	&"ward_pact": ["守阵契印", "敌方整次出手结算后，若我方成功免疫，则首位成功免疫者以外生命比例最低的存活队友获得1层攻击免疫，至本回合结束；同生命比例优先小阵位。每战全队仅1次，共享免疫不重复触发，后续免疫不再补给；无其他队友不生效。", &"epic"],
	&"war_banner": ["破晓战旗", "每场战斗入场效果结算后，我方全体获得15气势，不超过容量。", &"rare"],
	&"counter_bastion": ["反攻壁垒", "入场后我方阵位编号最小的2名存活角色各获得1层攻击免疫，至第1回合结束。这2名角色本场首次成功免疫攻击后各获得10气势；穿透与未命中不触发。", &"epic"],
	&"soul_lantern": ["引魂明灯", "入场后我方通灵师获得2积魂；仍按原有阈值与封灵规则通灵。没有通灵师时不生效。", &"rare"],
	&"march_drum": ["行军鼓", "每名队员前 3 次普通行动各回 3 气势。完成第三次时，为攻击最高的其他队友下次出手增伤 20%。额外出手不计。", &"common"],
	&"reserve_ward": ["后备护符", "第 2 回合开始时，生命比例最低的队员获得 1 层攻击免疫，当回合有效，且下次出手增伤 30%。", &"rare"],
	&"field_medicine": ["急救药箱", "第 2 回合开始时，生命比例最低的队员回复 15% 最大生命，并获得 1 层控制保护。禁疗只阻止回复。", &"common"],
	&"echo_hourglass": ["回响沙漏", "我方累计完成第8次普通行动后，若出手者仍存活且战斗未结束，则获得1次额外出手。每场仅一次，额外出手与受控跳过不计数。", &"epic"],
	&"spirit_chime": ["唤灵风铃", "首次通灵前，通灵师首次受到其他队友有效治疗时获得 2 魂。首次成功通灵，全队各回 10 气势，通灵者下次出手增伤 30%。封灵时先存魂。", &"rare"],
	&"dawn_blade": ["露刃", "首回合我方普攻伤害提高 18%。", &"common"],
	&"ink_bow": ["远山弓", "我方对其他横排的目标增伤 15%。", &"common"],
	&"sun_coin": ["白昼钱", "我方对满生命的目标增伤 19%。", &"common"],
	&"red_thread": ["朱丝结", "我方生命不高于一半时，受到的伤害降低 12%。", &"common"],
	&"wave_guard": ["潮纹盾", "第 2、4 回合我方受到的伤害降低 14%。", &"common"],
	&"glass_dart": ["琉璃镖", "我方攻击有破甲或蚀魔的目标时，伤害提高 17%。", &"rare"],
	&"rift_fang": ["残月牙", "我方大招对生命不高于一半的目标增伤 27%。", &"rare"],
	&"sky_spur": ["疾风距", "我方额外出手增伤 23%。", &"rare"],
	&"lone_lily": ["孤莲", "我方仅剩一人时，增伤 30%，受到的伤害降低 18%。", &"epic"],
	&"soul_prism": ["灵光棱镜", "我方通灵形态增伤 25%，对敌方通灵形态额外增伤 15%。", &"epic"],
	&"iron_leaf": ["铁叶", "开场我方最小阵位获得 1 层控制保护，持续至第 2 回合末。", &"common"],
	&"river_flask": ["溪水瓶", "第 3 回合开始，我方全体存活者回复 8% 最大生命。", &"common"],
	&"spear_tip": ["銮枪穗", "开场我方双攻最高者下次攻击增伤 25%。", &"common"],
	&"dove": ["白鸽哨", "我方首次额外出手后，出手者回复 12% 最大生命。", &"common"],
	&"shell_bell": ["潮贝铃", "我方前两次格挡并存活时，格挡者各获得 12 气势。", &"common"],
	&"star_chart": ["巡星图", "我方第 4、8 次普通行动后，气势最低的存活队员获得 18 气势。", &"rare"],
	&"reed_fan": ["芦羽扇", "我方首次以一次出手伤及至少两名敌人后，全体存活队员获得 9 气势。", &"rare"],
	&"snow_pear": ["雪梨", "我方首名受伤后存活且生命不高于 35% 的队员，回复 20% 最大生命。每战一次。", &"rare"],
	&"moon_veil": ["弦月纱", "我方前两次大招结算后，为施放者以外双攻最高的队友提供 1 层控制保护，至下回合末。", &"rare"],
	&"horn": ["归队号角", "我方首次击倒敌人后，若出手者仍存活，自身获得 25 气势及 1 层当回合攻击免疫。", &"epic"],
	&"spirit_key": ["回魂钥", "我方首次成功通灵时，其他存活队员各获得 1 层攻击免疫，当回合有效。", &"epic"],
	&"twin_kite": ["双燕纸鸢", "我方第 3 次大招结算后，若施放者仍存活且敌方有人，施放者额外出手 1 次。每战一次。", &"epic"],
	&"road_pay": ["驿路凭单", "每次通过普通战，额外获得 3 金币。问号揭晓的普通战也计入。", &"common"],
	&"cache_map": ["藏匣图", "每次打开宝箱额外获得 9 金币，问号宝箱也有效。", &"common"],
	&"old_purse": ["旧绒钱袋", "战斗过关时，每持有 25 金币额外获得 1 金币，每战最多 4 金币。", &"rare"],
	&"hunter_permit": ["猎手执照", "通过精英关时额外获得 12 金币。", &"rare"],
	&"owl_ticket": ["夜枭票", "同一家商店第 3 次付费刷新成功后返还 3 金币。再次打开同一家店不会重置。", &"common"],
	&"promotion_pin": ["飞羽勋章", "每次在商店成功晋升角色后，返还 6 金币。", &"rare"],
	&"boss_voucher": ["渡关文牒", "通过首领关时额外获得 1 个散件装备箱和 10 金币。", &"epic"],
	&"pilgrim": ["远行木屐", "每通过 4 场战斗，获得 1 个散件装备箱。中途失去时进度清零。", &"epic"],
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

# Shared by the live battle and non-mutating shop previews.
const BANNER_MORALE := 15
const CLEAVE_MORALE := 25

static func cleave_eligible(basic: AttackSkillDefinition, ultimate: AttackSkillDefinition) -> bool:
	return basic.target_keyword.count == 1 and ultimate.deals_damage and ultimate.target_keyword.count != 1
