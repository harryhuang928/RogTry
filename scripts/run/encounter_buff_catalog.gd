class_name EncounterBuffCatalog
extends RefCounted
## Encounter rules, sampled without replacement on a dedicated stream.
const IDS: Array[StringName] = [&"rebirth", &"impatience", &"vitality", &"damage", &"initiative", &"bastion", &"fervor", &"triage", &"last_stand"]
const DATA := {
	&"rebirth": ["复生", "敌方每人获得复生I：首次死亡后立即以30%最大生命复活一次；不恢复气势、不重复入场、不赠送行动。", "留出第二次集火能力；复生不受禁疗阻止。"],
	&"impatience": ["忍无可忍", "我方累计完成第7次出手后，随机一名存活敌人获得额外出手I（1次）。整场只触发一次；额外、支援及未命中出手计数，受控跳过不计。", "关注第7次出手窗口，提前击杀威胁或保护承伤位。"],
	&"vitality": ["生命强化", "敌方最大生命提升50%，满血开战；下方属性已计入。", "准备持续输出与关键技能，避免只依赖一次爆发。"],
	&"damage": ["伤害强化", "敌方造成的最终伤害提升50%，包括追伤；未命中、攻击免疫及超限直接扣血不受影响。", "调整承伤站位、保护与控制，优先处理高伤害敌人。"],
	&"initiative": ["先发制人", "开场敌方全体额外获得25气势（不超过容量），每战仅一次。", "提前保护核心，控制或抢杀将提早施放大招的敌人。"],
	&"bastion": ["坚壁", "第1、2大回合敌方受到的最终伤害降低30%；第3回合失效，超限直接扣血不受影响。", "使用持续输出和防护度过前段，避免只押一次爆发。"],
	&"fervor": ["战意昂扬", "敌方每次普通行动完成后额外获得10气势；额外出手与受控跳过不触发。", "控制以减少普通行动，或集火清除反复开大的核心。"],
	&"triage": ["战地救护", "第2、3大回合开始时，存活敌人回复12%最大生命；受禁疗影响，不复活。", "跨回合前集中击杀；已取得禁疗时可阻止回复。"],
	&"last_stand": ["孤军奋战", "仅剩1名存活敌人时，该敌人造成的最终伤害提升30%；敌人数变化时即时重新判断。", "避免把最强输出留到最后，或为最后阶段保留保护与控制。"],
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
		if DATA.has(id): lines.append("【%s】%s\n应对：%s" % DATA[id])
	return "\n".join(lines)

static func names(ids: Array[StringName]) -> String:
	var result := PackedStringArray()
	for id in ids:
		if DATA.has(id): result.append(DATA[id][0])
	return "／".join(result)
