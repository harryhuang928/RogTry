extends RefCounted
## Descriptions use the encounter's public values. No decisions, combat rolls or future turns.
const ORDER := preload("res://scripts/run/field_order.gd")
const COMMAND := {
	"iron":"铁甲令 · 敌军受到的物理伤害再降低 85%，将领被破甲时暂停。",
	"mirror":"镜阵令 · 敌军受到的魔法伤害再降低 85%，将领被蚀魔时暂停。",
	"drum":"震鼓令 · 入场眩晕我方同路最前者。消耗控制保护挡住震鼓时，号令暂停至下回合结束。",
	"triage":"回春令 · 第 2、3 回合开始，将领各恢复最大生命的 50%。禁疗时暂停。",
	"ward":"盾卫令 · 入场及第 2 回合开始，将领获 2 层攻击免疫，当回合有效，最多 3 层。穿透将领免疫时，号令暂停至下回合结束。"
}

static func percent(factor: float, signed := true) -> String:
	var value := snappedf(factor * 100.0, 0.0001)
	var label := String.num(value, 4)
	if "." in label: label = label.rstrip("0").trim_suffix(".")
	return ("+" if signed and value > 0.0 else "") + label + "%"

static func order_lines(order: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	if order.is_empty(): return lines
	lines.append("敌军增伤 +%d%% · 减伤 %d%%" % [order.attack,order.cover])
	lines.append("同路攻击将领，减伤降至 %d%%" % floori(order.cover * 0.5))
	lines.append(COMMAND[order.kind])
	var hp := float(order.get("health",1.0))
	if not is_equal_approx(hp,1.0):
		lines.append("将领生命 " + percent(hp-1.0) + "，已计入面板，压制时保留。")
	if order.get("guard",false):
		lines.append("将领首轮有 1 层控制保护。与其同路的敌人穿透主目标攻击免疫。")
	lines.append("眩晕或封技将领也可压制号令。压制期间号令增减伤失效，同路攻击将领伤害翻倍。")
	lines.append("将领首次阵亡后号令永久解除，复生不恢复。")
	return lines

static func guard_for(fight: EncounterDefinition, units: Array[BattleUnit]) -> int:
	if fight == null or fight.difficulty < 60 or fight.challenge_chapter < 2 or fight.boss_slot <= 0:
		return 0
	return EncounterDefinition.guard_slot_for(units, int(fight.order.get("slot", 0)))

static func ranks(fight: EncounterDefinition, slot: int, guard: int, revives := -1) -> String:
	if fight == null: return ""
	var tags := PackedStringArray()
	if fight.boss_slot == slot: tags.append("首领")
	if fight.order.get("slot",0) == slot: tags.append("将领")
	if revives > 0: tags.append("剩余复生 ×%d" % revives)
	elif revives < 0 and fight.rebirth_slot == slot: tags.append("复生 ×%d" % (2 if &"rebirth" in fight.battle_buffs else 1))
	if guard == slot: tags.append("护卫")
	return " · ".join(tags)

static func challenge(fight: EncounterDefinition, guard: int, after_cache := false) -> PackedStringArray:
	var lines := PackedStringArray()
	if fight == null: return lines
	if fight.boss_slot > 0 and fight.difficulty >= 90:
		lines.append("首领战败 −2 心，平局 −1 心")
	if fight.rebirth_slot > 0:
		var count := 2 if &"rebirth" in fight.battle_buffs else 1
		lines.append("敌%d · 复生 ×%d，每次恢复 30%% 生命%s" % [fight.rebirth_slot, count, "（全队与难度各 1 次）" if count == 2 else "（难度）"])
	if guard > 0:
		lines.append("敌%d · 首轮攻击免疫 +1 层（首领护卫，最多 2 层）" % guard)
	if fight.boss_slot > 0 and fight.difficulty >= 80:
		lines.append("首领敌%d · 每个完整回合结束，若存活则让一名随机存活队友额外出手 1 次。首领独存时跳过。" % fight.boss_slot)
	if fight.difficulty >= 10 and (fight.after_cache or after_cache) and not fight.order.is_empty():
		lines.append("开箱后首战 · 第 2 回合开始，号令有效时将领气势 +25，被压制则跳过。")
	return lines

static func modifiers(fight: EncounterDefinition) -> PackedStringArray:
	var lines := PackedStringArray()
	if fight == null: return lines
	if fight.difficulty > 0:
		lines.append("难度 %d · 生命 +%d%%，双攻 %s" % [fight.difficulty, fight.difficulty, percent(fight.difficulty/250.0)])
	if not is_equal_approx(fight.hp_multiplier,1.0) or not is_equal_approx(fight.attack_multiplier,1.0):
		lines.append("敌阵基础 · 生命 ×%s，双攻 ×%s" % [String.num(fight.hp_multiplier,6), String.num(fight.attack_multiplier,6)])
	if &"vitality" in fight.battle_buffs: lines.append("生命强化 · 敌军生命 +50%")
	if &"initiative" in fight.battle_buffs: lines.append("先发制人 · 入场气势 +25，不超过上限")
	if &"damage" in fight.battle_buffs: lines.append("伤害强化 · 敌军最终伤害 +50%")
	if &"bastion" in fight.battle_buffs: lines.append("坚壁 · 前两回合敌军最终减伤 30%")
	if &"last_stand" in fight.battle_buffs: lines.append("孤军奋战 · 仅余一敌时增伤 +30%")
	if &"fervor" in fight.battle_buffs: lines.append("战意昂扬 · 普通行动后气势 +10")
	if &"triage" in fight.battle_buffs: lines.append("战地救护 · 第 2、3 回合开始各回复 12% 生命")
	if &"rebirth" in fight.battle_buffs: lines.append("复生 · 每名敌人可复生一次，恢复 30% 生命")
	if &"impatience" in fight.battle_buffs: lines.append("忍无可忍 · 我方第 7 次出手后，随机一敌额外出手 1 次")
	return lines

static func totals(fight: EncounterDefinition) -> PackedStringArray:
	var lines := PackedStringArray()
	if fight == null: return lines
	var order := fight.order
	var outgoing := 1.0 + float(order.get("attack",0)) / 100.0
	var incoming := 1.0 - float(order.get("cover",0)) / 100.0
	if &"damage" in fight.battle_buffs: outgoing *= 1.5
	if &"bastion" in fight.battle_buffs: incoming *= 0.7
	if order.is_empty() and is_equal_approx(outgoing,1.0) and is_equal_approx(incoming,1.0): return lines
	lines.append("号令与词条按乘法叠加，包含追伤，不影响超限扣血。")
	var condition := "号令生效时，" if not order.is_empty() else ""
	var timing := "前两回合" if &"bastion" in fight.battle_buffs else ""
	lines.append("%s敌军造成原伤害的 %s，%s承受原伤害的 %s。" % [condition,percent(outgoing,false),timing,percent(incoming,false)])
	if not order.is_empty():
		var lane := 1.0 - floori(order.cover * 0.5) / 100.0
		if &"bastion" in fight.battle_buffs: lane *= 0.7
		lines.append("%s同路攻击将领时，将领承受原伤害的 %s。" % [timing,percent(lane,false)])
		if order.kind in ["iron","mirror"]:
			lines.append("以上受伤比例遇%s再乘 15%%。" % ("物理伤害" if order.kind == "iron" else "魔法伤害"))
	if &"last_stand" in fight.battle_buffs: lines.append("仅余一敌时，造成伤害再乘 130%。")
	return lines

static func details(fight: EncounterDefinition, guard: int, after_cache := false) -> String:
	if fight == null: return "本场无额外强化"
	var lines := challenge(fight, guard, after_cache)
	var buffs := modifiers(fight)
	if not fight.order.is_empty():
		var info := order_lines(fight.order)
		lines.append(ORDER.heading(fight.order))
		lines.append(info[0])
		lines.append(info[1])
		lines.append(info[2])
		buffs.append_array(info.slice(3))
	lines.append_array(buffs)
	lines.append_array(totals(fight))
	return "\n".join(lines) if not lines.is_empty() else "本场无额外强化"

static func entry_units(party: Dictionary, initial: int) -> Array[BattleUnit]:
	# Apply only deterministic stat passives. Never step a battle in a map popup.
	var units: Array[BattleUnit] = []
	for slot: int in party:
		units.append(BattleUnit.create_from_run(party[slot], StringName("enemy:%d" % slot), &"enemy", StringName(str(slot)), -1, initial))
	BattleEntrySetup.apply(units)
	return units

static func fighter_caption(fight: EncounterDefinition, slot: int, guard: int, revives := -1) -> String:
	var grade := int(fight.enemy_grades.get(slot,0))
	var tags := ranks(fight,slot,guard,revives)
	return "敌方  ·  %d 号位  ·  %s 级" % [slot, RecruitmentShop.GRADES[grade]] + ("  ·  "+tags if not tags.is_empty() else "")

static func fighter_numbers(unit: BattleUnit) -> String:
	var stats := unit.get_stats()
	return "生命 %d   速度 %d\n物攻 %d   魔攻 %d\n物防 %d   魔防 %d\n暴击 %s   抗暴 %s\n破击 %s   格挡 %s\n命中 %s   闪避 %s" % [
		stats.max_hp,stats.speed,stats.physical_attack,stats.magic_attack,stats.physical_defense,stats.magic_defense,
		percent(stats.critical_rate,false),percent(stats.anti_critical_rate,false),percent(stats.break_rate,false),percent(stats.block_rate,false),
		percent(stats.hit_rate,false),percent(stats.evasion_rate,false)]
