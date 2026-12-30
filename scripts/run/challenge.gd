extends RefCounted
## Shared presentation, eligibility and settlement rules. Only completed three-act
## adventures can publish progress. RunFlowState never reads or writes the profile.
const MAX_LEVEL := 100
const STEPS := [
	["号令再起", "每幕开箱后的第一战，第 2 回合开始时若号令有效，将领获得 25 气势。"],
	["补给涨价", "第二、三幕同一次到店，从第 2 次主动刷新起每次多付 1 金。"],
	["精英双增益", "第一幕开箱后及后两幕的精英多一条增益，战前可查两种效果。"],
	["精英压境", "每幕精英节点目标增至 5 个，第一幕新增精英在宝箱后。"],
	["宝箱预算", "第二、三幕第九站的宝箱附赠 25 金，减少 5 金。"],
	["首领护卫", "第二、三幕首领战，双攻最高的非将领获得 1 层仅首回合有效的攻击免疫。"],
	["随机复生", "第二、三幕每战一名敌人额外复生 1 次，恢复 30% 生命。重战时目标不变。"],
	["首领增援", "每个完整回合结束，存活的首领让随机队友再动 1 次。第二、三幕幕首遗物改为额外获得。"],
	["背水一战", "首领战败扣 2 颗心。平局和其余战斗失败仍扣 1 颗心。"]
]

static func rank_name(level: int) -> String:
	if level == 0: return "标准"
	@warning_ignore("integer_division")
	var major := mini(level / 10, 8)
	var minor := level - major * 10
	return "A%d" % major if minor == 0 else "A%d-%02d" % [major, minor]

static func label(level: int) -> String:
	return "%s  ·  %d 级" % [rank_name(level), level]

static func stats(level: int) -> String:
	return "生命 +%d%%    物攻、魔攻 +%s%%" % [level, String.num(level * 0.4, 1).trim_suffix(".0")]

static func loss(level: int, is_boss: bool, outcome: StringName) -> int:
	if outcome == &"draw": return 1
	if outcome != &"defeat": return 0
	return 2 if level >= 90 and is_boss else 1

static func unlocked(current: int, cleared: int, hearts: int) -> int:
	return maxi(current, mini(MAX_LEVEL, cleared + clampi(hearts, 0, 3)))

static func add_elite_buff(encounter: EncounterDefinition) -> void:
	if encounter.battle_buffs.size() != 1: return
	encounter.battle_buffs.append(&"triage" if encounter.battle_buffs[0] in [&"damage", &"impatience"] else &"impatience")
