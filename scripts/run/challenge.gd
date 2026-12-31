extends RefCounted
## Shared presentation, eligibility and settlement rules. Only completed three-act
## adventures can publish progress. RunFlowState never reads or writes the profile.
const MAX_LEVEL := 100
const STEPS := [
	["号令再起", "每幕开箱后的第一战，第 2 回合开始时若号令有效，将领获得 25 气势。"],
	["补给涨价", "第二、三幕每次到店首刷 2 金，后续刷新费用逐次翻倍。"],
	["精英双增益", "第一幕开箱后及后两幕的精英多一条增益，战前可查两种效果。"],
	["精英压境", "每幕精英节点目标增至 5 个，第一幕新增精英在宝箱后。"],
	["增援与预算", "第二、三幕非首领战有空位时增援 1 人，宝箱基础金币降至 25。"],
	["首领护卫", "第二、三幕首领战，双攻最高的非将领获得 1 层仅首回合有效的攻击免疫。"],
	["随机复生", "第二、三幕每战一名敌人额外复生 1 次，恢复 30% 生命。"],
	["首领增援", "每个完整回合结束，存活的首领让随机队友再动 1 次。第二、三幕幕首遗物改为额外获得。"],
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

static func unlocked(current: int, cleared: int, hearts: int) -> int:
	return maxi(current, mini(MAX_LEVEL, cleared + clampi(hearts, 0, 3)))

static func add_elite_buff(encounter: EncounterDefinition, seed_text := "preview", node_id: StringName = &"elite") -> void:
	if encounter.battle_buffs.size() != 1: return
	var pool := preload("res://scripts/run/encounter_buff_catalog.gd").IDS.duplicate()
	pool.erase(encounter.battle_buffs[0])
	var rng := RunRandom.create_rng(seed_text, encounter.id, &"challenge_affix", node_id)
	encounter.battle_buffs.append(pool[rng.randi_range(0, pool.size() - 1)])
