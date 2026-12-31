class_name EncounterBuffCatalog
extends RefCounted
## Encounter rules, sampled without replacement on a dedicated stream.
const IDS: Array[StringName] = [&"rebirth", &"impatience", &"vitality", &"damage", &"initiative", &"bastion", &"fervor", &"triage", &"last_stand",
	&"revenge", &"pursuit", &"sunder", &"crescendo", &"noon", &"rampart", &"veil", &"overreach", &"full_moon", &"hush", &"focus_fire", &"outnumber", &"redoubt", &"surge", &"siphon", &"molt", &"rally", &"calm", &"toll", &"blood_price", &"tailwind"]
const DATA := {
	&"rebirth": ["复生", "敌方每人获得复生I：首次死亡后立即以30%最大生命复活一次；不恢复气势、不重复入场、不赠送行动。"],
	&"impatience": ["忍无可忍", "我方累计完成第7次出手后，随机一名存活敌人获得额外出手I（1次）。整场只触发一次；额外、支援及未命中出手计数，受控跳过不计。"],
	&"vitality": ["生命强化", "敌方最大生命提升50%，满血开战；下方属性已计入。"],
	&"damage": ["伤害强化", "敌方造成的最终伤害提升50%，包括追伤；未命中、攻击免疫及超限直接扣血不受影响。"],
	&"initiative": ["先发制人", "开场敌方全体额外获得25气势（不超过容量），每战仅一次。"],
	&"bastion": ["坚壁", "第1、2大回合敌方受到的最终伤害降低30%；第3回合失效，超限直接扣血不受影响。"],
	&"fervor": ["战意昂扬", "敌方每次普通行动完成后额外获得10气势；额外出手与受控跳过不触发。"],
	&"triage": ["战地救护", "第2、3大回合开始时，存活敌人回复12%最大生命；受禁疗影响，不复活。"],
	&"last_stand": ["孤军奋战", "仅剩1名存活敌人时，该敌人造成的最终伤害提升30%；敌人数变化时即时重新判断。"],
	&"revenge": ["同袍余怒", "每有一名敌人阵亡，敌方本回合伤害提高 8%，最多叠 3 层。复生不撤销层数。"],
	&"pursuit": ["逐血", "敌人攻击生命不高于 40% 的目标时，伤害提高 28%。"],
	&"sunder": ["开阵斧", "敌人攻击满生命的目标时，伤害提高 25%。"],
	&"crescendo": ["涨潮", "从第 2 回合起，敌方每回合增伤 7%，最多 28%。"],
	&"noon": ["正午决斗", "第 2 回合双方伤害提高 35%。"],
	&"rampart": ["铁门", "敌方每名成员首次受到实际伤害时，伤害降低 40%。"],
	&"veil": ["隔雾", "我方攻击不在同一横排的敌人时，伤害降低 23%。"],
	&"overreach": ["反制追击", "我方额外出手的伤害降低 35%。每次额外出手结束时，存活敌人各回 4 气势。"],
	&"full_moon": ["月相", "奇数回合敌人受到的物理伤害降低 22%，偶数回合改为魔法伤害。"],
	&"hush": ["截流", "我方大招造成的伤害降低 20%，普攻造成的伤害提高 10%。"],
	&"focus_fire": ["破绽", "敌人攻击受控或被禁疗的角色时，伤害提高 35%。"],
	&"outnumber": ["围猎", "敌方存活人数多于我方时，敌人伤害提高 15%。"],
	&"redoubt": ["背城", "敌人生命不高于 35% 时，受到的伤害降低 27%。"],
	&"surge": ["应急军令", "首名受伤后存活且生命降至一半或以下的敌人立刻获得 1 次额外出手。每战一次。"],
	&"siphon": ["夺气荆棘", "我方出手造成实际伤害后，出手者损失至多 8 气势。同次群攻只扣一次，每战前 6 次。"],
	&"molt": ["蜕壳", "每名敌人首次受伤后存活且生命不高于一半时，清除控制和禁疗，再回复 9% 最大生命。"],
	&"rally": ["换防", "第 2 回合开始，生命比例最低的两名存活敌人各获 1 层攻击免疫，当回合有效。"],
	&"calm": ["定心", "入场时阵位编号最小的两名敌人各获得 1 层控制保护，持续至第 2 回合末。"],
	&"toll": ["暮钟", "第 3 回合开始，存活敌人各获得 35 气势。"],
	&"blood_price": ["饮锋", "每名敌人本场首次出手造成实际伤害后，回复实际伤害的 20%，最多回复自身最大生命的 12%。"],
	&"tailwind": ["破风", "敌方首名完成普通行动的存活成员再动一次。每战一次。"],
}

static func roll(count: int, rng: RandomNumberGenerator) -> Array[StringName]:
	var remaining: Array[StringName] = IDS.duplicate()
	var result: Array[StringName] = []
	for index in range(clampi(count, 0, remaining.size())):
		var selected := rng.randi_range(0, remaining.size() - 1)
		result.append(remaining[selected])
		remaining.remove_at(selected)
	return result

static func describe(ids: Array[StringName]) -> String:
	var lines := PackedStringArray()
	for id in ids:
		if DATA.has(id): lines.append("【%s】%s" % DATA[id])
	return "\n".join(lines)

static func names(ids: Array[StringName]) -> String:
	var result := PackedStringArray()
	for id in ids:
		if DATA.has(id): result.append(DATA[id][0])
	return "／".join(result)
