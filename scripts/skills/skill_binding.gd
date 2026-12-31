class_name SkillBinding
extends Resource
## Trigger, condition, target keyword and effect are independent binding objects.

@export var binding_id: StringName
@export var trigger: StringName = &"after"
@export var skill_filter: StringName = &""
@export var form_filter: StringName = &""
@export var target: TargetKeyword = TargetKeyword.new()
@export var effect: EffectKeyword = EffectKeyword.new()
@export var condition: Dictionary = {}
@export var limit: Dictionary = {}
@export var group: StringName = &""

static func from_data(id: String, data: Dictionary) -> SkillBinding:
	var value := SkillBinding.new()
	value.binding_id = StringName(id)
	value.trigger = StringName(data.get("trigger", "after"))
	value.skill_filter = StringName(data.get("skill", ""))
	value.form_filter = StringName(data.get("form", ""))
	value.target = TargetKeyword.from_data(data.get("target", {"mode": "self"}))
	value.effect = EffectKeyword.from_data(data.get("effect", {}))
	value.condition = data.get("condition", {}).duplicate(true)
	value.limit = data.get("limit", {}).duplicate(true)
	value.group = StringName(data.get("group", ""))
	return value

func copy() -> SkillBinding:
	return from_data(String(binding_id), {"trigger": trigger, "skill": skill_filter, "form": form_filter,
		"target": {"mode": target.mode, "count": target.count, "exclude_self": target.exclude_self, "uncontrolled_first": target.uncontrolled_first, "fallback_default": target.fallback_default, "include_dead": target.include_dead},
		"effect": effect.parameters, "condition": condition, "limit": limit, "group": group})

func validation_errors() -> PackedStringArray:
	var errors := target.validation_errors()
	errors.append_array(effect.validation_errors())
	if trigger not in [&"entry", &"pre_immunity", &"after", &"hit", &"power", &"damage", &"defense", &"block", &"control_blocked", &"control_applied", &"immune", &"owned_immune", &"spirit", &"grant_completed"]:
		errors.append("Unknown trigger: %s" % trigger)
	if condition.has("ultimate_period") and int(condition.ultimate_period) < 1: errors.append("Period must be positive")
	if binding_id == &"": errors.append("Binding requires stable ID")
	if limit.has("count") and (int(limit.count) < 1 or limit.get("scope", "round") not in ["round", "action", "battle", "chain"]):
		errors.append("Limit requires a positive count and a supported scope")
	return errors

func before_damage() -> bool:
	if trigger not in [&"hit", &"after"] or effect.parameters.has("gear_id"): return false
	return effect.kind in [&"stun", &"armor_down", &"magic_down", &"healing_block", &"ultimate_seal",
		&"spirit_seal", &"ward", &"shared_ward", &"control_guard", &"taunt", &"damage_buff", &"break_buff", &"power_buff"]

func trigger_label() -> String:
	if before_damage(): return "出手前"
	var trigger_names := {&"entry":"入场", &"pre_immunity":"本次攻击免疫判定前", &"after":"出手后", &"hit":"命中后", &"power":"本次攻击", &"damage":"造成伤害", &"defense":"受到伤害", &"block":"格挡后", &"control_blocked":"自身控制被保护抵消", &"control_applied":"自身眩晕落地后", &"immune":"自身受免疫保护", &"owned_immune":"自身授予的个人免疫被消耗", &"spirit":"通灵后", &"grant_completed":"所授予的出手完成后"}
	return trigger_names.get(trigger, String(trigger))

func condition_labels() -> PackedStringArray:
	var parts := PackedStringArray()
	if condition.has("ultimate_period"): parts.append("第1次及之后每%d次大招" % int(condition.ultimate_period))
	if condition.has("targets_min"): parts.append("至少攻击%d人" % int(condition.targets_min))
	if condition.has("targets_exact"): parts.append("只攻击%d人" % int(condition.targets_exact))
	if condition.has("extra"): parts.append("额外出手")
	if condition.has("kill"): parts.append("本次击杀敌人")
	if condition.has("first_spirit"): parts.append("本战首次")
	if condition.has("outnumbered"): parts.append("恢复后己方存活人数少于敌方")
	if condition.has("self_taunt"): parts.append("自身处于嘲讽")
	if condition.has("primary"): parts.append("仅主目标")
	if condition.has("target_status"): parts.append("目标已有破甲" if condition.target_status == "armor_down" else "目标已有蚀魔")
	if condition.has("target_controlled"): parts.append("目标处于【眩晕】" if condition.target_controlled else "目标未眩晕")
	if condition.has("previous_success"): parts.append("确实新增免疫层后")
	return parts

func describe() -> String:
	var parts := PackedStringArray()
	if form_filter != &"": parts.append("通灵形态" if form_filter == &"spirit" else "普通形态")
	if skill_filter != &"": parts.append("大招" if skill_filter == &"ultimate" else "普攻")
	parts.append(trigger_label())
	parts.append_array(condition_labels())
	var text := "·".join(parts) + "：" + target.label() + " → " + effect.label()
	if effect.kind == &"cleanse" and not effect.parameters.get("control",false) and not effect.parameters.get("healing",false): return ""
	if effect.parameters.has("max_targets"): text += "（仅前%d位接收者）" % int(effect.parameters.max_targets)
	if limit.has("count"):
		var scopes := {"round": "每大回合", "action": "每次出手", "battle": "本战", "chain": "每条完整行动链"}
		text += "；%s最多%d次" % [scopes.get(limit.get("scope", "round"), ""), int(limit.count)]
		if limit.has("id"): text += "（共用连击额度）"
	return text

