extends RefCounted
## Both imprints and crafted items enter the existing keyword pipeline.
## Keys are stable across promotions, form switches and moving equipment.
const STANDARD_ULTIMATE := 100
const CHARGED_ULTIMATE := 150
const MARKS := {
	"裂甲": ["出手前降低命中主目标的物防 25%。若队友已施加蚀魔，自己回气 25，并移除目标 1 层控制保护。", "hit","recipient",{"kind":"armor_down","amount":0.25},{"primary":true}],
	"蚀魔": ["出手前降低命中主目标的魔防 25%。若队友已施加破甲，自己回气 25，并移除目标 1 层控制保护。", "hit","recipient",{"kind":"magic_down","amount":0.25},{"primary":true}],
	"接力": ["出手后让攻击最高的其他队友回气 25。该队友本回合随后开大时，自己在行动链末再动。","after","ally_attack",{"kind":"morale","amount":25},{}],
	"守望": ["出手前给生命比例最低的友方 1 层攻击免疫。这层免疫被打掉时，受保护者回气 25。","after","ally_hp",{"kind":"ward","amount":1},{}],
	"震荡": ["出手前尝试眩晕命中的主目标。若命中前已有破甲或蚀魔且眩晕成功，正后格队友在行动链末再动。","hit","recipient",{"kind":"stun","amount":1},{"primary":true}],
	"续战": ["出手后治疗生命比例最低两人各 12%。首名从半血及以下回到半血以上者获 1 层控制保护。通灵形态实际受疗另回气 25。","after","ally_hp",{"kind":"heal","amount":0,"hp":0.12},{}],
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
const PARTS := ["C01","C02","C03","C14","C07","C12"]
const TABLE := [
	["E01","E06","R15","R09","R07","B01"],
	["E02","R16","R10","R08","B02"],
	["R03","R06","R12","B03"],
	["E03","R13","B04"],
	["E05","B05"],
	["B06"]
]
const GEAR := {
	"E01":["攻击破甲目标时增伤 25%。","damage","self",{"kind":"damage_bonus","amount":0.25},{"target_status":"armor_down"}],
	"E06":["每回合首次释放大招后，给生命比例最低的友方 1 层攻击免疫。","after","ally_hp",{"kind":"ward","amount":1},{}, "ultimate"],
	"R15":["击杀后回复自身 25% 生命。被击倒敌人的破甲、蚀魔可传给同路身后最近存活敌人，不覆盖已有同类效果，不延长。两项各每回合一次。","after","self",{"kind":"heal","hp":0.25,"amount":0},{"kill":true}],
	"R09":["普攻命中时对目标施加 20% 破甲。","hit","recipient",{"kind":"armor_down","amount":0.2},{}, "basic"],
	"R07":["攻击仅选中一个目标时，伤害提升 20%。","damage","self",{"kind":"damage_bonus","amount":0.2},{"targets_exact":1}],
	"E02":["每条行动链首次攻击蚀魔目标时追加 35% 魔攻追伤，未命中或被免疫也消耗本次机会。","damage","self",{"kind":"followup","magic":0.35},{"target_status":"magic_down"}],
	"R16":["大招后治疗生命比例最低的两名友方，各回复施法者魔攻的 60%。","after","ally_hp",{"kind":"heal","magic":0.6,"amount":0},{}, "ultimate"],
	"R10":["普攻命中时对目标施加 20% 蚀魔。","hit","recipient",{"kind":"magic_down","amount":0.2},{}, "basic"],
	"R08":["命中眩晕目标时追加 45% 魔攻追伤。每战首次有其他队友成功眩晕敌人时，自己回气 25。气势已满也消耗机会。","damage","self",{"kind":"followup","magic":0.45},{"target_controlled":true}],
	"R03":["每回合首次出手后回复自身 14% 生命。受到队友或急救药箱的有效治疗时，解除自身眩晕、封技和封灵，解控每战一次。","after","self",{"kind":"heal","hp":0.14,"amount":0},{}],
	"R06":["自己授予的个人免疫消耗时，让攻击最高的其他队友回气 20。替他人挡下攻击时（含共御），对攻击者施加 20% 破甲至下回合末。各每人每回合一次。","owned_immune","ally_attack",{"kind":"morale","amount":20},{}],
	"R12":["大招后给生命比例最低两人各 1 层控制保护。自己授予的保护替队友抵消控制时，再给受保护者 1 层攻击免疫，补免疫每战一次。","after","ally_hp",{"kind":"control_guard","amount":1},{}, "ultimate"],
	"E03":["每回合首次格挡后给生命比例最低者 1 层免疫。每战首次格挡或免疫后，正后格队友的下次攻击穿透主目标免疫，至下回合末。","block","ally_hp",{"kind":"ward","amount":1},{}],
	"R13":["每回合首次免疫攻击后，自身回复 18% 生命。每战首次免疫攻击时另回气 25，个人免疫和共御均可触发。气势已满也消耗机会。","immune","self",{"kind":"heal","hp":0.18,"amount":0},{}],
	"E05":["每回合首次成功眩晕敌人时，自己回气 30。封技、封灵不触发。","control_applied","self",{"kind":"morale","amount":30},{"control_kind":"stun"}],
	"B01":["额外出手时增伤 30%。每战首次执行其他队友授予的额外出手时，判定大招前回气 25。眩晕跳过不消耗，气势已满也消耗机会。","damage","self",{"kind":"damage_bonus","amount":0.3},{"extra":true}],
	"B02":["每战首次释放大招后，攻击最高的其他队友获得 1 次额外出手。","after","ally_attack",{"kind":"extra","amount":1},{},"ultimate"],
	"B03":["每回合首次额外出手后，治疗生命比例最低的友方，回复其最大生命的 18%。","after","ally_hp",{"kind":"heal","hp":0.18,"amount":0},{"extra":true}],
	"B04":["每战首次成功格挡后，自己获得 1 次额外出手。","block","self",{"kind":"extra","amount":1},{}],
	"B05":["每战首次成功眩晕敌人时，自己获得 1 次额外出手。封技、封灵不触发。","control_applied","self",{"kind":"extra","amount":1},{"control_kind":"stun"}],
	"B06":["每战首次普攻后，自己获得 1 次额外出手。","after","self",{"kind":"extra","amount":1},{},"basic"]
}

const MORALE_TRIGGERS := {"B01":"队友追加出手","R08":"队友眩晕敌人","R13":"免疫攻击"}

static func item(id: String, uid: int, title: String) -> SkillBinding:
	var row: Array = GEAR[id]
	var data := {"trigger":row[1], "condition":row[4], "effect":row[3],
		"target":{"mode":row[2],"count":2 if id in ["R16","R12"] else 1,"exclude_self":row[2]=="ally_attack"}}
	if row.size() > 5: data.skill = row[5]
	if id == "E02": data.limit = {"scope":"chain","count":1}
	elif id in ["B02","B04","B05","B06"]: data.limit = {"scope":"battle","count":1}
	elif id in ["R15","R03","R06","E03","R13","E06","E05","B03"]: data.limit = {"scope":"round","count":1}
	var binding := SkillBinding.from_data("成装·%s/%d" % [title,uid],data)
	binding.effect.parameters.gear_id = id
	if id in ["R03","R06","R12","R15","E03"]: binding.effect.parameters.team_gear = id
	if MORALE_TRIGGERS.has(id):
		binding.effect.parameters.morale_gear = id
		binding.effect.parameters.morale_label = title + " · " + MORALE_TRIGGERS[id]
	return binding
