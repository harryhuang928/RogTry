class_name EffectKeyword
extends Resource
## One reusable effect operation. Character names never enter execution dispatch.

@export var kind: StringName = &"morale"
@export var parameters: Dictionary = {}

static func from_data(data: Dictionary) -> EffectKeyword:
	var effect_kind := String(data.get("kind", "morale"))
	var scripts := {"imprint":"imprint", "heal":"heal", "drain":"drain", "shared_ward":"shared_ward", "ward":"charges", "control_guard":"charges",
		"morale":"morale", "cleanse":"cleanse", "stun":"stun", "healing_block":"healing_block", "taunt":"taunt",
		"extra":"extra", "relay":"relay", "followup":"followup", "damage_buff":"buff", "power_buff":"buff",
		"break_buff":"buff", "armor_down":"buff", "magic_down":"buff", "damage_bonus":"bonus", "power_bonus":"bonus",
		"break_bonus":"bonus", "reduction":"bonus", "immunity_pierce":"pierce", "ultimate_seal":"seal", "spirit_seal":"seal"}
	var value: EffectKeyword = load("res://scripts/skills/effects/" + scripts[effect_kind] + "_keyword.gd").new() if scripts.has(effect_kind) else EffectKeyword.new()
	value.kind = StringName(data.get("kind", "morale"))
	value.parameters = data.duplicate(true)
	return value

func execute(runtime, owner: BattleUnit, target: BattleUnit, binding, context: Dictionary) -> bool:
	var success := perform(runtime, owner, target, binding, context)
	if kind not in [&"damage_bonus", &"power_bonus", &"break_bonus", &"reduction", &"followup", &"immunity_pierce", &"stun"]:
		var event := {"type": &"keyword_effect", "keyword": kind, "owner": owner.entity_id, "target": target.entity_id,
			"amount": float(parameters.get("amount", 1)), "applied": success, "binding": binding.binding_id}
		if context.has("effect_result"): event.merge(context.effect_result, true)
		runtime.sim()._record(event)
	context.erase("effect_result")
	return success

func perform(_runtime, _owner: BattleUnit, _target: BattleUnit, _binding, _context: Dictionary) -> bool:
	return false

func validation_errors() -> PackedStringArray:
	if kind in [&"immunity_pierce", &"ultimate_seal", &"spirit_seal"]:
		return PackedStringArray() if int(parameters.get("rounds", 1)) > 0 else PackedStringArray(["Duration must be positive"])
	if kind == &"followup":
		var coefficient := float(parameters.get("magic", -1))
		return PackedStringArray() if is_finite(coefficient) and coefficient >= 0 else PackedStringArray(["Follow-up requires a nonnegative magic coefficient"])
	if kind not in [&"morale", &"drain", &"heal", &"cleanse", &"stun", &"healing_block", &"ward", &"shared_ward", &"control_guard", &"taunt", &"extra", &"relay", &"damage_buff", &"power_buff", &"break_buff", &"armor_down", &"magic_down", &"damage_bonus", &"power_bonus", &"break_bonus", &"reduction"]:
		return PackedStringArray(["Unknown effect: %s" % kind])
	return PackedStringArray()

func label() -> String:
	if kind == &"immunity_pierce": return "[免疫穿透]"
	if kind == &"ultimate_seal": return "[封技：至下一大回合结束]"
	if kind == &"spirit_seal": return "[封灵：%d回合，施法源死亡解除]" % int(parameters.get("rounds", 1))
	if kind == &"followup": return "[追伤(%d%%魔攻；不另减防，不乘暴击/格挡系数)]" % roundi(float(parameters.get("magic", 0)) * 100)
	var names := {&"morale": "回气", &"drain": "削气", &"heal": "治疗", &"cleanse": "净化", &"stun": "眩晕", &"healing_block": "禁疗", &"ward": "攻击免疫", &"shared_ward": "共御", &"control_guard": "控制保护", &"taunt": "嘲讽", &"extra": "额外出手", &"relay": "接力", &"damage_buff": "下次增伤", &"power_buff": "倍率加值", &"break_buff": "破击强化", &"armor_down": "破甲", &"magic_down": "蚀魔", &"damage_bonus": "增伤", &"power_bonus": "倍率加值", &"break_bonus": "破击强化", &"reduction": "减伤"}
	var amount := float(parameters.get("amount", 1))
	var value := str(amount)
	if kind in [&"damage_buff", &"power_buff", &"break_buff", &"armor_down", &"magic_down", &"damage_bonus", &"power_bonus", &"break_bonus", &"reduction"]: value = "%d%%" % roundi(amount * 100)
	if kind == &"heal":
		value = "%d" % int(amount)
		if parameters.has("magic"): value += "+%d%%魔攻" % roundi(float(parameters.magic)*100)
		if parameters.has("hp"): value += "+%d%%目标生命上限" % roundi(float(parameters.hp)*100)
	if kind == &"cleanse": value = ("控制（眩晕／封技／封灵） " if parameters.get("control",false) else "") + ("禁疗" if parameters.get("healing",false) else "")
	if kind == &"stun": value = "%d%%概率" % roundi(float(parameters.get("chance",1))*100)
	if kind == &"extra":
		if parameters.has("damage_bonus"): value += "，本次增伤%d%%" % roundi(float(parameters.damage_bonus)*100)
		if parameters.get("stun",false): value += "，出手前对命中的主目标附加眩晕，每回合成功1次"
		if parameters.get("precision",false): value += "，普攻改100%物攻/高气未控优先"
	if kind in [&"power_bonus", &"power_buff"]: return "技能倍率增加%s%s" % [value, "（下一次攻击）" if kind == &"power_buff" else ""]
	return "[%s(%s)]" % [names.get(kind, kind), value]

