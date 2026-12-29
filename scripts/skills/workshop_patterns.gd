extends RefCounted
## Both imprints and crafted items enter the existing keyword pipeline.
## Keys are stable across promotions, form switches and moving equipment.
const STANDARD_ULTIMATE := 100
const CHARGED_ULTIMATE := 150
const MARKS := {
	"裂甲": ["命中主目标后降低其物防 25%。若队友已对其施加蚀魔，自己回气 25。", "hit","recipient",{"kind":"armor_down","amount":0.25},{"primary":true}],
	"蚀魔": ["命中主目标后降低其魔防 25%。若队友已对其施加破甲，自己回气 25。", "hit","recipient",{"kind":"magic_down","amount":0.25},{"primary":true}],
	"接力": ["出手后让攻击最高的其他队友回气 25。该队友本回合随后开大时，自己在行动链末再动。","after","ally_attack",{"kind":"morale","amount":25},{}],
	"守望": ["出手后给生命比例最低的友方 1 层攻击免疫。这层免疫被打掉时，受保护者回气 25。","after","ally_hp",{"kind":"ward","amount":1},{}],
	"震荡": ["命中时尝试眩晕主目标。若命中前已有破甲或蚀魔且眩晕成功，正后格队友在行动链末再动。","hit","recipient",{"kind":"stun","amount":1},{"primary":true}],
	"续战": ["出手后为生命比例最低的两名友方各回复 12% 生命。实际受疗的通灵形态队员另回气 25。","after","ally_hp",{"kind":"heal","amount":0,"hp":0.12},{}],
	"传令": ["大招后让正后方相邻队友回气 50，立即获得额外出手机会。空格不递补。","after","self",{"kind":"imprint"},{}],
	"蓄势": ["攻击大招改为攒满并消耗 150 气势，倍率增加 65 个百分点。气势不足时普攻蓄气。","power","self",{"kind":"power_bonus","amount":0.65},{}],
	"合击": ["额外出手或通灵形态攻击已有破甲和蚀魔的主目标，倍率增加 40 个百分点。两种削弱分别来自两名其他队友时改为 80，并在行动链末再动。","damage","recipient",{"kind":"imprint"},{"primary":true}]
}

static func ultimate_threshold(unit: RunUnit) -> int:
	return CHARGED_ULTIMATE if unit.imprints.get("ultimate") == "蓄势" and unit.get_ultimate_skill().deals_damage else STANDARD_ULTIMATE

static func initial_morale(unit: RunUnit, base := 50, cap := -1) -> int:
	if cap < 0:
		cap = CHARGED_ULTIMATE if ultimate_threshold(unit) == CHARGED_ULTIMATE else unit.get_resource_profile().morale_capacity
	return clampi(base + clampi(unit.entry_morale_bonus, 0, EquipmentDefinition.MAX_ENTRY_BONUS), 0, cap)

static func imprint(skill: String, mark: String) -> SkillBinding:
	var row: Array = MARKS[mark]
	var limit := {"scope":"round","count":1}
	if mark in ["震荡","守望"]: limit = {"scope":"battle","count":2 if mark == "守望" else 1}
	var binding := SkillBinding.from_data("锻印·" + mark + "/" + skill, {
		"trigger":row[1], "skill":skill, "condition":row[4], "effect":row[3],
		"target":{"mode":row[2], "count":2 if mark == "续战" else 1, "exclude_self":mark == "接力"},
		"limit":{} if mark in ["蓄势","合击"] else limit})
	binding.effect.parameters["imprint"] = mark
	return binding

static func compatible(unit: RunUnit, skill: String, mark: String) -> bool:
	if mark not in MARKS or skill not in ["basic","ultimate"]: return false
	if mark in ["传令","蓄势"] and skill != "ultimate": return false
	var attack := unit.get_basic_skill() if skill=="basic" else unit.get_ultimate_skill()
	return MARKS[mark][1] not in ["hit","power","damage"] or attack.deals_damage

static func mark_text(mark: String) -> String:
	return MARKS[mark][0] + {"震荡":"每战一次。","守望":"每战两次。","蓄势":""}.get(mark,"每回合一次。")

# Upper triangle in PARTS order, including identical pairs.
const PARTS := ["C01","C02","C03","C14","C07"]
const TABLE := [
	["E01","E06","R15","R09","R07"],
	["E02","R16","R10","R08"],
	["R03","R06","R12"],
	["E03","R13"],
	["E05"]
]
const GEAR := {
	"E01":["攻击破甲目标时增伤 25%。","damage","self",{"kind":"damage_bonus","amount":0.25},{"target_status":"armor_down"}],
	"E06":["大招后为攻击最高的其他队友追加一次出手，每战一次。","after","ally_attack",{"kind":"extra","amount":1},{}, "ultimate"],
	"R15":["击杀后回复自身 25% 生命，每回合一次。","after","self",{"kind":"heal","hp":0.25,"amount":0},{"kill":true}],
	"R09":["普攻命中时对目标施加 20% 破甲。","hit","recipient",{"kind":"armor_down","amount":0.2},{}, "basic"],
	"R07":["额外出手时增伤 30%。每战首次执行其他队友授予的额外出手时，判定大招前回气 25。眩晕跳过不消耗。同一人穿多件也只回气一次，满气照计。","damage","self",{"kind":"damage_bonus","amount":0.3},{"extra":true}],
	"E02":["每条行动链首次攻击蚀魔目标时追加 35% 魔攻追伤，未命中或被免疫也消耗本次机会。","damage","self",{"kind":"followup","magic":0.35},{"target_status":"magic_down"}],
	"R16":["大招后治疗生命比例最低的两名友方，各回复施法者魔攻的 60%。","after","ally_hp",{"kind":"heal","magic":0.6,"amount":0},{}, "ultimate"],
	"R10":["普攻命中时对目标施加 20% 蚀魔。","hit","recipient",{"kind":"magic_down","amount":0.2},{}, "basic"],
	"R08":["命中眩晕目标时追加 45% 魔攻追伤。每战首次有其他队友成功眩晕敌人时，自己回气 25。同一人穿多件也只回气一次，满气照计。","damage","self",{"kind":"followup","magic":0.45},{"target_controlled":true}],
	"R03":["每回合首次出手后，回复自身 14% 生命。","after","self",{"kind":"heal","hp":0.14,"amount":0},{}],
	"R06":["自己授予的免疫被消耗时，为攻击最高的其他队友回复 20 气势，每回合一次。","owned_immune","ally_attack",{"kind":"morale","amount":20},{}],
	"R12":["大招后为生命比例最低的两名友方各施加一层控制保护。","after","ally_hp",{"kind":"control_guard","amount":1},{}, "ultimate"],
	"E03":["每回合首次格挡后，为生命比例最低的友方施加 1 层攻击免疫。","block","ally_hp",{"kind":"ward","amount":1},{}],
	"R13":["每回合首次免疫攻击后，自身回复 18% 生命。每战首次免疫攻击时另回气 25，个人免疫和共御均可触发。同一人穿多件也只回气一次，满气照计。","immune","self",{"kind":"heal","hp":0.18,"amount":0},{}],
	"E05":["每战首次成功施加眩晕后，额外出手一次。","control_applied","self",{"kind":"extra","amount":1},{}]
}

const MORALE_TRIGGERS := {"R07":"队友追加出手","R08":"队友眩晕敌人","R13":"免疫攻击"}

static func item(id: String, uid: int, title: String) -> SkillBinding:
	var row: Array = GEAR[id]
	var data := {"trigger":row[1], "condition":row[4], "effect":row[3],
		"target":{"mode":row[2],"count":2 if id in ["R16","R12"] else 1,"exclude_self":row[2]=="ally_attack"}}
	if row.size() > 5: data.skill = row[5]
	if id == "E02": data.limit = {"scope":"chain","count":1}
	elif id in ["E06","E05"]: data.limit = {"scope":"battle","count":1}
	elif id in ["R15","R03","R06","E03","R13"]: data.limit = {"scope":"round","count":1}
	var binding := SkillBinding.from_data("成装·%s/%d" % [title,uid],data)
	if MORALE_TRIGGERS.has(id):
		binding.effect.parameters.morale_gear = id
		binding.effect.parameters.morale_label = title + " · " + MORALE_TRIGGERS[id]
	return binding
