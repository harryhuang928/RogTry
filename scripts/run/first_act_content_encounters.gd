extends RefCounted
## Live content templates: existing catalog skills, fresh resources, no chapter scaling.
const CATALOG = preload("res://scripts/battle/enemy_skill_catalog.gd")

static func ordinary_pool(row: int) -> Array[EncounterDefinition]:
	var result: Array[EncounterDefinition] = []
	if row >= 6:
		result.append(_encounter(&"content_pierce_patrol", "裂幕猎队", [&"pierce"], [2, 5, 8],
			["neutral_guard", "pierce_1", "neutral_archer"],
			"5号位裂幕猎手的第1、4、7……次大招穿透攻击免疫，不消耗免疫次数；仍受闪避、格挡影响。调整承伤位或抢杀猎手，不要只依赖免疫承伤。"))
	if row >= 7:
		result.append(_encounter(&"content_silence_patrol", "缄默哨队", [&"silence"], [4, 5, 8],
			["neutral_guard", "neutral_archer", "silence_1"],
			"8号位审判官大招封锁气势最高的1名我方角色的大招，持续至下一大回合结束；仍可普攻，气势保留。抢杀／控制审判官，或由其他输出接力；清除控制也可解除封技。"))
	if row >= 8:
		result.append(_encounter(&"content_drain_patrol", "夺志伏队", [&"drain"], [2, 4, 6],
			["neutral_guard", "neutral_archer", "drain_1"],
			"6号位术士大招使气势最高的2名我方角色各失去25气势，最低为0。调整集火路线或控制术士，普攻与多名输出仍能推进战斗。"))
	if row >= 10:
		result.append(_encounter(&"content_seal_patrol", "镇魂巡队", [&"seal"], [4, 5, 8],
			["seal_1", "neutral_guard", "neutral_archer"],
			"4号位司祭入场封灵1大回合，阻止我方通灵师化形／通灵复活，积魂仍保留。击倒司祭、到期或清除控制可解除；封灵不禁止普攻／大招，无通灵师时不产生封灵效果。"))
	return result

static func elite_pool() -> Array[EncounterDefinition]:
	return [
		_encounter(&"content_pierce_elite", "裂幕斩锋", [&"pierce", &"damage"], [2, 4, 5, 8],
			["neutral_guard", "damage_1", "pierce_2", "neutral_archer"],
			"5号位猎手第1、3、5……次大招穿透攻击免疫，4号位重斩手大招造成150%物攻伤害。两路输出分担承伤；优先击倒一名输出可拆解夹击，穿透仍受闪避／格挡影响。"),
		_encounter(&"content_suppression_elite", "断气审判", [&"silence", &"drain"], [2, 4, 6, 8],
			["neutral_guard", "silence_1", "drain_1", "neutral_archer"],
			"4号位审判官封锁最高气势1人的大招至下一大回合结束，6号位术士使最高气势2人各失去25气势。优先拆掉一侧辅助，普攻和多核输出仍可推进；封技保留气势，可用清除控制解除。")
	]

static func boss_pool() -> Array[EncounterDefinition]:
	var boss := _encounter(&"content_spirit_gate_boss", "镇魂关隘", [&"seal", &"damage"], [2, 4, 5, 6, 8],
		["neutral_guard", "seal_2", "damage_1", "neutral_archer", "neutral_guard"],
		"4号位司祭入场封灵2大回合，5号位重斩手大招造成150%物攻伤害。封灵阻止化形／通灵复活但保留积魂，来源死亡、到期或清除控制可解除；普通出手不受封灵影响。可抢杀司祭释放通灵，或先承伤／压制重斩手等封灵到期。")
	boss.enemy_characters[1].base_stats.max_hp = 42000
	boss.enemy_characters[1].base_stats.magic_attack = 10500
	boss.enemy_characters[2].base_stats.max_hp = 38000
	return [boss]

static func _encounter(id: StringName, label: String, tags: Array[StringName], slots: Array[int],
		sources: Array[String], threat: String) -> EncounterDefinition:
	var catalog := CATALOG.new()
	var result := EncounterDefinition.new()
	result.id = id
	result.display_name = label
	result.description = threat
	result.tags.assign(tags)
	result.tags.append(&"first_act_content")
	result.enemy_slots.assign(slots)
	result.set_meta(&"content_threat", threat)
	for index in range(sources.size()):
		var character: CharacterDefinition = catalog.character(sources[index])
		character.definition_id = StringName("%s_slot_%d" % [id, slots[index]])
		# Panels follow the existing teaching enemies; chapter multipliers are external.
		var stats := character.base_stats
		if sources[index] == "neutral_guard":
			character.display_name = "护阵卫兵"
			character.profession = CharacterDefinition.Profession.TANK
			stats.max_hp = 40000
			stats.physical_attack = 3000
			stats.magic_attack = 3000
			stats.physical_defense = 1000
			stats.magic_defense = 1000
			stats.speed = 300
		elif sources[index] == "neutral_archer":
			character.display_name = "巡阵射手"
			stats.physical_attack = 9000
			stats.magic_attack = 1500
			stats.speed = 500
		else:
			stats.max_hp = 32000
			stats.physical_attack = 12000 if sources[index].begins_with("pierce") or sources[index].begins_with("damage") else 1500
			stats.magic_attack = 9000 if stats.physical_attack == 1500 else 1500
			stats.physical_defense = 800
			stats.magic_defense = 800
			stats.speed = 550
		result.enemy_characters.append(character)
	return result
