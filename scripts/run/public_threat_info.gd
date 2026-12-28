extends RefCounted
## Read-only public information. Never resolves rooms or touches any RNG.

static func next_nodes(flow: RunFlowState) -> Array[StringName]:
	var result: Array[StringName] = []
	if flow == null or flow.map == null: return result
	if flow.phase == &"choosing": return flow.get_available_nodes()
	if flow.phase != &"shopping": return result
	var current := flow.inspect_node(flow.current_node_id)
	if current != null:
		result.assign(current.children)
		result.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return result


static func encounter_for(node: RunMapNode) -> EncounterDefinition:
	if node == null: return null
	if node.map_type == &"unknown":
		return node.resolved_encounter if node.resolved_type in RunFlowState.COMBAT_TYPES else null
	return node.encounter if node.map_type in RunFlowState.COMBAT_TYPES else null


static func describe_node(flow: RunFlowState, node_id: StringName) -> String:
	var node := flow.inspect_node(node_id) if flow != null else null
	if node == null: return "路线尚未就绪。"
	if node.map_type == &"unknown" and node.resolved_type == &"":
		return "[color=#e1bd78]未知房间[/color]\n进入时才揭示内容。现在无法判断敌阵或机制；查看不会提前揭示，也不会锁定路线。"
	var encounter := encounter_for(node)
	if encounter == null:
		var kind := node.resolved_type if node.map_type == &"unknown" else node.map_type
		return "[color=#e1bd78]%s[/color]\n此节点没有已公开的战斗威胁。" % escape(String(RunMapView.NAMES.get(kind, "旅途节点")))
	return describe_encounter(encounter, flow.act.battle_rules)


static func describe_encounter(encounter: EncounterDefinition, rules: BattleRules = null) -> String:
	if encounter == null: return "没有已公开的敌阵。"
	var party := encounter.create_party()
	if party.is_empty(): return "敌阵配置无效，暂时无法查看。"
	var current_rules := rules if rules != null else BattleRules.new()
	var lines := PackedStringArray([
		"[color=#e1bd78]%s[/color]" % escape(encounter.display_name), escape(encounter.description),
		"[color=#e1bd78]格挡阵 · 已知技能与战前属性[/color]",
		"属性已包含本层敌阵倍率，入场被动另见技能说明。初始气势 %d，大招门槛 %d；敌阵预览不代表技能一定来得及启动。" % [current_rules.initial_morale, current_rules.ultimate_threshold],
	])
	var mechanics := PackedStringArray()
	if not encounter.battle_buffs.is_empty():
		lines.insert(2, "\n[color=#e1bd78]本场特殊 BUFF · 仅当前战斗有效[/color]\n" + escape(preload("res://scripts/run/encounter_buff_catalog.gd").describe(encounter.battle_buffs)) + "\n")
	for slot: int in party:
		var recruit: RunUnit = party[slot]
		for binding: SkillBinding in recruit.get_bindings():
			if binding.effect.kind == &"shared_ward":
				var detail := "共御：补充 %d 次，上限 %d 次，至下一大回合结束。%s；追伤不增加独立消耗次数。" % [int(binding.effect.parameters.get("amount", 1)), current_rules.shared_ward_capacity,
					"命中且未穿透免疫时，本次攻击消耗 1 次，群攻也只消耗 1 次；全未命中或全部穿透时不消耗" if current_rules.shared_ward_scope == "action" else "按命中且未穿透免疫的目标分别消耗；未命中或已穿透的目标不消耗"]
				if detail not in mechanics: mechanics.append(detail)
	if not mechanics.is_empty(): lines.append("\n[color=#e1bd78]关键机制[/color]\n" + "\n".join(mechanics))
	for index in range(encounter.enemy_slots.size()):
		var slot := encounter.enemy_slots[index]
		var recruit: RunUnit = party[slot]
		var stats := recruit.get_stats()
		lines.append("\n[color=#e1bd78]格位 %d · %s · %s[/color]" % [slot, escape(recruit.display_name), escape(encounter.enemy_characters[index].profession_name())])
		lines.append("生命 %d · 物攻 %d / 魔攻 %d · 双防 %d / %d · 速度 %d" % [stats.max_hp, stats.physical_attack, stats.magic_attack, stats.physical_defense, stats.magic_defense, stats.speed])
		lines.append(escape(recruit.describe_build()))
	return "\n".join(lines)


static func growth_boundary(definition: CharacterDefinition, grade: int) -> String:
	if definition.build_path.is_empty(): return ""
	if grade == 3:
		return "S阶：当前沿用A阶的角色属性与技能，暂无额外晋升增幅。"
	return ""


static func escape(value: String) -> String:
	return value.replace("[", "[lb]")
