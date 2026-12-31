extends RefCounted
## Player-facing copy, built from the effective skills and bindings of this unit.
## Reports and replays keep their original machine-readable summaries.
const TERMS := {
	"max_life": ["最大生命", "入场的生命上限包含敌阵、将领、生命强化、难度和固定入场加成。不满血时，实际回复不会超过缺少的生命。"],
	"final_damage": ["最终伤害", "号令和词条按乘法叠加。攻击未命中或被免疫时没有伤害，超限扣血单独计算。"],
	"revive": ["复生", "本次阵亡后立即恢复 30% 最大生命，不回气、不重复入场、不赠送行动。拥有两次时，每次阵亡只消耗一次。"],
	"resolve_morale": ["气势", "达到当前技能的门槛后可释放大招。增减均受角色的气势容量限制。"],
	"overtime": ["超限", "超过常规战斗的回合限制后，行动者会直接失去生命。这项扣除不受增伤、减伤或免疫影响。"],
	"command_lane": ["同路", "阵位在同一横排。上路为 1、4、7 号，中路为 2、5、8 号，下路为 3、6、9 号。"],
	"ward": ["攻击免疫", "抵消命中自己的攻击，未命中或被穿透时不消耗。技能授予的免疫最多 2 层，持续到下一大回合结束。"],
	"shared_ward": ["共御", "全队共用免疫层数，优先于个人攻击免疫结算。"],
	"immunity_pierce": ["免疫穿透", "本次攻击绕过目标的共御和个人攻击免疫，不扣层数。"],
	"control_guard": ["控制保护", "抵消新施加的眩晕、封技或封灵。每次消耗 1 层，最多 2 层，持续到下一大回合结束。"],
	"stun": ["眩晕", "跳过下一次出手。同一目标每大回合最多被眩晕一次，未消耗时持续到下一大回合结束。"],
	"ultimate_seal": ["封技", "不能释放大招，仍能普攻。持续到下一大回合结束。"],
	"spirit_seal": ["封灵", "暂时阻止通灵。施法者阵亡时提前解除。"],
	"taunt": ["嘲讽", "将敌方攻击的主目标引向自己。按吸引的攻击次数消耗。"],
	"healing_block": ["禁疗", "无法回复生命，持续到下一大回合结束。"],
	"cleanse": ["净化", "只解除技能列出的负面效果，不提供后续保护。"],
	"armor_down": ["破甲", "降低物理防御。同类效果取较高值，持续到下一大回合结束。"],
	"magic_down": ["蚀魔", "降低魔法防御。同类效果取较高值，持续到下一大回合结束。"],
	"extra": ["额外出手", "在当前行动链中追加一次行动，不占用正常出手顺序。"],
	"relay": ["接力", "符合条件的队友下一次出手时，追加一次行动。"],
	"followup": ["追伤", "额外伤害不再扣减防御，也不乘暴击或格挡系数。"],
	"morale": ["回气", "增加气势，最多到气势上限。气势充满后可使用大招。"],
	"drain": ["削气", "扣除目标的气势，最低为零。"],
	"damage_buff": ["下次增伤", "提升下一次攻击的伤害，攻击时消耗。"],
	"power_buff": ["倍率强化", "提高下一次攻击的技能倍率，攻击时消耗。"],
	"power_bonus": ["倍率加值", "直接加到本次技能的攻击倍率上。"],
	"break_buff": ["破击强化", "下一次攻击提高破击率，降低被格挡的机会。"],
	"break_bonus": ["破击", "本次攻击降低目标格挡的机会。"],
	"damage_bonus": ["增伤", "在满足条件时提高造成的伤害。"],
	"reduction": ["减伤", "在满足条件时减少受到的伤害。"],
	"heal": ["治疗", "恢复生命，不超过生命上限，受禁疗影响。"]
}
const KINDS := {"basic":"普攻", "ultimate":"大招"}
const PATTERNS := preload("res://scripts/skills/workshop_patterns.gd")

static func title(text: String) -> String:
	return "[color=#276350]" + text + "[/color]"

static func number(text: String) -> String:
	return "[color=#9e4d29]" + text + "[/color]"

static func _word(key: String, terms: Dictionary) -> String:
	if not TERMS.has(key): return key
	terms[key] = TERMS[key][1]
	return "[url=" + key + "][color=#246a78]" + TERMS[key][0] + "[/color][/url]"

static func _target(t: TargetKeyword) -> String:
	var fixed := {&"self":"自身", &"front":"正前方队友", &"recipient":"该目标", &"primary":"主目标", &"attacker":"攻击者"}
	if fixed.has(t.mode): return fixed[t.mode]
	if t.mode == &"enemy_spirit": return "敌方通灵师" + ("（含阵亡）" if t.include_dead else "")
	var side := "敌方" if t.mode in [&"enemy",&"enemy_morale"] else "友方"
	var order := {&"ally_hp":"生命比例最低", &"ally_morale":"气势最低", &"ally_max_hp":"生命上限最低", &"ally_attack":"攻击最高", &"enemy_morale":"气势最高"}
	var text := side + ("全体" if t.count == 0 else "单体" if t.count == 1 else " %d 人" % t.count)
	if order.has(t.mode) and t.count > 0: text = "%s的 %d 名%s" % [order[t.mode],t.count,side]
	if t.exclude_self: text += "（自身除外）"
	if t.uncontrolled_first: text += "（优先未受控者）"
	return text

static func _effect(effect: EffectKeyword, terms: Dictionary) -> String:
	var key := String(effect.kind)
	var p := effect.parameters
	var amount := float(p.get("amount", 1))
	var word := _word(key, terms)
	var count := number(str(int(amount)))
	var percent := number("%d%%" % roundi(amount * 100))
	match key:
		"ward","shared_ward","control_guard": return "获得 " + count + " 层" + word
		"morale","drain": return word + " " + count
		"ultimate_seal","healing_block": return word + "至下一大回合结束"
		"spirit_seal": return word + " " + number(str(int(p.get("rounds",1)))) + " 回合，施法者阵亡时解除"
		"taunt": return word + " " + count + " 次"
		"stun":
			var chance := roundi(float(p.get("chance",1)) * 100)
			var text := ("有 " + number("%d%%" % chance) + " 概率" if chance < 100 else "") + word
			if p.get("fallback_drain",0) > 0: text += "，本回合已眩晕过则改为" + _word("drain",terms) + " " + number(str(p.fallback_drain))
			return text
		"followup": return word + " " + number("%d%%" % roundi(float(p.magic) * 100)) + " 魔攻"
		"extra":
			var text := word + " " + count + " 次"
			if p.has("damage_bonus"): text += "，本次增伤 " + number("%d%%" % roundi(float(p.damage_bonus)*100))
			if p.get("stun",false): text += "，出手前对命中的主目标附加" + _word("stun",terms) + "，每回合成功 1 次"
			if p.get("precision",false): text += "，普攻改为 100% 物攻，优先未受控的高气势目标"
			return text
		"cleanse":
			var effects := PackedStringArray()
			if p.get("control",false): effects.append_array([_word("stun",terms),_word("ultimate_seal",terms),_word("spirit_seal",terms)])
			if p.get("healing",false): effects.append(_word("healing_block",terms))
			return word + " " + "、".join(effects)
		"heal":
			var values := PackedStringArray()
			if amount > 0: values.append(count)
			if p.has("magic"): values.append(number("%d%%" % roundi(float(p.magic)*100)) + " 魔攻")
			if p.has("hp"): values.append(number("%d%%" % roundi(float(p.hp)*100)) + " 目标生命上限")
			return word + " " + " + ".join(values)
		"relay","immunity_pierce": return word
		_: return word + " " + percent

# Merge only adjacent effects with the same trigger, conditions and recipients.
# Limited effects retain their own line to avoid implying a shared allowance.
static func _bindings(bindings: Array, kind: StringName, spirit: bool, terms: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	var previous := ""
	for b: SkillBinding in bindings:
		if b.skill_filter != kind: continue
		if kind != &"" and b.form_filter != &"" and (b.form_filter == &"spirit") != spirit: continue
		var params := b.effect.parameters
		if params.has("imprint") or params.has("gear_id"):
			var text: String = PATTERNS.mark_text(params.imprint) if params.has("imprint") else PATTERNS.GEAR[params.gear_id][0]
			for term: String in ["armor_down","magic_down","ward","shared_ward","stun","extra","morale","followup","damage_bonus"]:
				var name: String = TERMS[term][0]
				if name in text: text = text.replace(name,_word(term,terms))
			lines.append("【%s】%s" % [String(b.binding_id).get_slice("/",0),text])
			previous = ""
			continue
		if b.effect.kind == &"cleanse" and not params.get("control",false) and not params.get("healing",false): continue
		var conditions := b.condition_labels()
		var trigger: String = {&"control_blocked":"施加的控制被抵消时", &"control_applied":"成功施加控制后",
			&"immune":"免疫攻击后", &"owned_immune":"授予的免疫被消耗时", &"defense":"受到伤害时",
			&"damage":"造成伤害时"}.get(b.trigger,b.trigger_label())
		conditions.insert(0, trigger)
		if kind == &"" and b.form_filter != &"":
			conditions.insert(0, "通灵形态" if b.form_filter == &"spirit" else "普通形态")
		var who := _target(b.target)
		if b.target.mode == &"recipient" and b.trigger == &"hit": who = "目标"
		if b.condition.has("primary") and who in ["目标","主目标","该目标"]:
			conditions.remove_at(conditions.find("仅主目标"))
			who = "主目标"
		var prefix := "，".join(conditions) + "，" + who
		var source := String(b.binding_id).get_slice("/",0)
		if source.begins_with("锻印·") or source.begins_with("成装·"):
			prefix = "【%s】" % source + prefix
		for key in ["armor_down","magic_down","stun"]:
			var label: String = TERMS[key][0]
			if label in prefix: prefix = prefix.replace(label,_word(key,terms))
		var text := _effect(b.effect, terms)
		if b.target.mode == &"self" and b.effect.kind == &"heal":
			text = text.replace("目标生命上限","生命上限")
		if params.has("max_targets") and (b.target.count == 0 or params.max_targets < b.target.count):
			text += "（仅前 %d 人）" % int(params.max_targets)
		if b.limit.has("count"):
			var scopes := {"round":"每大回合","action":"每次出手","battle":"每战","chain":"每条行动链"}
			text += "\n[color=#795d43]    %s最多 %d 次%s[/color]" % [scopes.get(b.limit.get("scope","round"),""), int(b.limit.count), "（共享）" if b.limit.has("id") else ""]
		var can_merge := b.limit.is_empty() and not params.has("max_targets")
		if can_merge and previous == prefix:
			lines[lines.size()-1] += "，" + text
		else:
			lines.append(prefix + text)
		previous = prefix if can_merge else ""
	return lines

static func _attack(skill: AttackSkillDefinition, kind: String, spirit: bool, bindings: Array, terms: Dictionary) -> String:
	if skill == null: return ""
	var label: String = ("通灵" if spirit else "") + KINDS[kind]
	if skill.display_name not in ["普通攻击","全力一击",""] and not skill.display_name.ends_with("大招"):
		label += " · " + skill.display_name
	var lines := PackedStringArray()
	var summary := title(label)
	if skill.deals_damage:
		var scale_name := "物攻" if skill.scaling == AttackSkillDefinition.Scaling.PHYSICAL_ATTACK else "魔攻" if skill.scaling == AttackSkillDefinition.Scaling.MAGIC_ATTACK else "双攻较高值"
		summary += "    " + _target(skill.target_keyword) + "  ·  " + number("%d%%" % roundi(skill.multiplier * 100)) + " " + scale_name
		if skill.secondary_multiplier >= 0: summary += "，其余目标 " + number("%d%%" % roundi(skill.secondary_multiplier * 100))
	if skill.extra_action_target != AttackPayload.ExtraActionTarget.NONE:
		summary += ("，" if skill.deals_damage else "    ") + ("自身" if skill.extra_action_target == AttackPayload.ExtraActionTarget.SELF else "正前方队友") + _word("extra", terms) + " 1 次"
	lines.append(summary)
	lines.append_array(_bindings(bindings, StringName(kind), spirit, terms))
	if lines.size() == 1 and summary == title(label): lines.append(_target(skill.target_keyword))
	return "\n".join(lines)

static func build(unit, spirit_first := false) -> Dictionary:
	var live := unit is BattleUnit
	var bindings: Array = unit.bindings if live else unit.get_bindings()
	var terms := {}
	var blocks := PackedStringArray()
	var preview := PackedStringArray()
	var medium: bool = unit.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM
	for spirit: bool in ([spirit_first, not spirit_first] if medium else [false]):
		for kind: String in ["basic","ultimate"]:
			var skill: AttackSkillDefinition
			if live: skill = unit.inspection_skill(kind == "ultimate", spirit)
			elif kind == "basic": skill = unit.get_spirit_basic_skill() if spirit else unit.get_basic_skill()
			else: skill = unit.get_spirit_ultimate_skill() if spirit else unit.get_ultimate_skill()
			var text := _attack(skill,kind,spirit,bindings,terms)
			if text != "": blocks.append(text)
		if preview.is_empty(): preview = blocks.duplicate()
	if medium: blocks.append(title("积魂") + "    " + unit.describe_souls().trim_prefix("通灵积魂：").replace("；","。"))
	var passives := _bindings(bindings, &"", false, terms)
	if not passives.is_empty(): blocks.append(title("被动") + "    " + "\n".join(passives))
	if not passives.is_empty(): preview.append(blocks[-1])
	var hero: EntryEffectDefinition = unit.get_hero_skill()
	if hero != null: blocks.append(title("英雄技") + "    友方全体生命上限 +" + number(str(int(hero.amount))) + "，满血开战")
	if hero != null: preview.append(blocks[-1])
	for entry: EntryEffectDefinition in unit.get_entry_passives():
		var detail := entry.description.replace("；","。")
		if entry.kind == EntryEffectDefinition.Kind.HIGHER_ATTACK_PERCENT:
			detail = "双攻较高的一项 +" + number("%d%%" % roundi(100 * entry.amount)) + "（相同时取物攻）"
		blocks.append(title("入场") + "    " + detail)
	return {"body":"\n\n".join(blocks), "preview":"\n\n".join(preview), "terms":terms, "medium":medium}

static func full(unit: RunUnit) -> String:
	var sheet := build(unit)
	var text: String = sheet.body
	for key in sheet.terms:
		text = text.replace("[url=" + key + "]", "[hint=" + sheet.terms[key] + "][u]")
	return text.replace("[/url]", "[/u][/hint]")
