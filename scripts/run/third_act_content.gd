extends RefCounted
## Third-act authored content. Fresh resources on every factory call.
const CATALOG = preload("res://scripts/battle/enemy_skill_catalog.gd")
const FORMATION = preload("res://data/battle/block_formation.tres")
const RULES = preload("res://data/battle/prototype_battle_rules.tres")

static func create_act() -> ActDefinition:
	var act := ActDefinition.new()
	act.id = &"third_act"
	act.rows = 10
	act.display_name = "终焉灵枢 · 第三幕"
	act.formation = FORMATION
	act.battle_rules = RULES
	act.recruitment_act = true
	act.recruitment_max_grade = 2
	act.rest_enabled = false
	act.standalone_shops = false
	act.shop_target = 0
	act.rest_mean = 0.0
	act.rest_deviation = 0.0
	act.rest_min = 0
	act.rest_max = 0
	act.relics_enabled = true
	act.encounter_buffs_enabled = true
	act.entry_gold = 32
	act.treasure_gold = 30
	act.battle_gold_base = 14
	act.battle_gold_per_row = 1
	act.elite_gold_bonus = 12
	act.boss_gold_bonus = 25
	# The larger formations already gain actions. Keep ordinary growth gradual.
	act.enemy_hp_start = 1.26
	act.enemy_hp_per_row = 0.016
	act.enemy_attack_start = 1.025
	act.enemy_attack_per_row = 0.010
	act.elite_stat_multiplier = 1.08
	act.boss_stat_multiplier = 1.19
	var ordinary := ordinary_pool()
	act.weak_encounters.assign(ordinary)
	act.regular_encounters.assign(ordinary)
	act.elite_encounters.assign(elite_pool())
	act.boss_encounters.assign(boss_pool())
	act.events.assign([
		_event(&"crossroad_supplies", "灵枢前哨", "最后一座前哨将剩余物资交给你。路费能保留下一场的调整空间，眼前的装备则能立刻填补空位。", 0, 0, 12),
		_event(&"field_reforge", "余烬熔炉", "熔炉还在燃烧。匠人愿意收下一件闲置散件和加工费，铸成已展示的成装；也可领取少量补给离开。", 12, 0, 6),
		_event(&"relic_exchange", "遗响祭台", "祭台回应着你携带的局内遗物。付出已展示的旧物与金币，可以换取另一件遗物；幕首遗物不参与置换。", 15, 0, 0),
	])
	act.events.append_array(preload("res://scripts/run/chapter_choice_events.gd").third_events())
	act.expand_enemy_formation()
	return act

static func ordinary_pool() -> Array[EncounterDefinition]:
	return [
		_encounter(&"third_mending_watch", "回生守望", [&"heal"],
			["neutral_guard", "damage_1", "neutral_guard", "neutral_archer", "heal_2"],
			"8号位祭司大招治疗生命比例最低的2名敌人，各恢复150%魔攻生命。优先集火祭司，或用禁疗截断续航；分散伤害容易被回补。"),
		_encounter(&"third_sealed_crossing", "封灵渡口", [&"seal", &"pierce"],
			["neutral_guard", "seal_2", "neutral_archer", "pierce_2", "neutral_guard"],
			"4号位司祭入场封灵2大回合，6号位猎手第1、3、5……次大招穿透攻击免疫。击倒司祭、到期或清除控制可解封；穿透不消耗免疫，仍受闪避／格挡影响。"),
		_encounter(&"third_sunder_hunters", "断幕猎团", [&"pierce", &"damage"],
			["neutral_guard", "pierce_3", "neutral_archer", "damage_2", "neutral_guard"],
			"4号位猎手每次大招穿透攻击免疫，6号位刽子手大招造成200%物攻伤害。调整承伤位并压制一名输出；攻击免疫不能独自覆盖两路威胁。"),
		_encounter(&"third_soul_menders", "镇魂回生阵", [&"seal", &"heal"],
			["neutral_guard", "heal_2", "seal_2", "neutral_archer", "damage_1"],
			"5号位司祭封灵2大回合，4号位祭司治疗生命比例最低的2名敌人，各恢复150%魔攻生命。先解封通灵还是先切断治疗须结合阵容；封灵仍保留积魂，普攻／大招不受影响。"),
		_relentless_vanguard(),
		_flanking_volley(),
		_armor_scouts(),
		_famine_column(),
	]

static func _armor_scouts() -> EncounterDefinition:
	var result := _encounter(&"third_armor_scout", "裂甲斥候", [&"armor_down"],
		["neutral_archer", "neutral_guard", "neutral_archer", "neutral_guard", "neutral_guard"],
		"2号位裂甲斥候暴露在前排，整场首次普攻或大招成功命中存活目标附加20%破甲，降低物防至施加的下一大回合结束；未命中、攻击免疫或击杀目标不消耗次数。斥候与5、8号位优先同横排的2、5、8号位，受嘲讽时改目标。将耐打角色放到2号位承伤，或集中击倒暴露的斥候以阻止施加；免疫可推迟破甲，来源死亡不提前解除已施加破甲。本阵无穿透、群攻或重斩。")
	var scout := result.enemy_characters[0]
	scout.display_name = "裂甲斥候"
	scout.base_stats.max_hp = 55000
	var armor := PassiveSkillDefinition.new()
	armor.skill_id = &"third_scout_armor"
	armor.display_name = "裂甲标记"
	armor.bindings.append(SkillBinding.from_data("third_scout_armor", {
		"trigger": "hit", "target": {"mode": "recipient"},
		"effect": {"kind": "armor_down", "amount": 0.2},
		"limit": {"scope": "battle", "count": 1},
	}))
	scout.passive_skills.append(armor)
	return result

static func _famine_column() -> EncounterDefinition:
	var result := _encounter(&"third_famine_column", "枯息行列", [&"healing_block"],
		["neutral_guard", "neutral_archer", "neutral_guard", "neutral_archer", "neutral_guard"],
		"2号位枯息行祭入场+50气势，首次行动即可施术；整场前1次大招对同横排优先、再按阵位的1名存活目标施加禁疗，至施加的下一大回合结束。施术无伤害，攻击免疫不能阻止禁疗；其余成员仅作单体攻击。把恢复依赖较低的承伤者放到2号位，用防护减少禁疗期间损血，或集中压制祭司阻止施术；来源死亡不提前解除已施加禁疗，须等待到期或用既有通灵变身清除。本阵无治疗、封灵或穿透。")
	var priest := result.enemy_characters[0]
	priest.display_name = "枯息行祭"
	priest.profession = CharacterDefinition.Profession.HERO
	priest.base_stats.max_hp = 40000
	priest.base_stats.physical_attack = 6000
	priest.base_stats.speed = 700
	priest.ultimate_skill.skill_id = &"third_famine_column_cast"
	priest.ultimate_skill.display_name = "枯息咒仪"
	priest.ultimate_skill.deals_damage = false
	priest.ultimate_skill.keyword_support = true
	priest.ultimate_skill.bindings.append(SkillBinding.from_data("third_column_block", {
		"trigger": "after", "target": {"mode": "enemy", "count": 1},
		"effect": {"kind": "healing_block"},
		"limit": {"scope": "battle", "count": 1, "consume": "attempt"},
	}))
	var preparation := PassiveSkillDefinition.new()
	preparation.skill_id = &"third_column_preparation"
	preparation.display_name = "预备枯息"
	preparation.bindings.append(SkillBinding.from_data("third_column_preparation", {
		"trigger": "entry", "target": {"mode": "self"},
		"effect": {"kind": "morale", "amount": 50},
		"limit": {"scope": "battle", "count": 1, "consume": "attempt"},
	}))
	priest.passive_skills.append(preparation)
	return result

static func elite_pool() -> Array[EncounterDefinition]:
	return [
		_encounter(&"third_lingering_choir", "不熄灵歌", [&"seal", &"heal", &"damage"],
			["neutral_guard", "seal_3", "heal_3", "damage_2", "neutral_guard"],
			"4号位司祭封灵3大回合，5号位祭司治疗最低生命比例2人，各恢复200%魔攻生命；6号位重斩为200%物攻。禁疗／集火能截断回补，击倒封灵来源、到期或清除控制可解封。"),
		_encounter(&"third_last_execution", "终末双锋", [&"pierce", &"damage", &"heal"],
			["neutral_guard", "pierce_3", "heal_2", "damage_3", "neutral_archer"],
			"4号位猎手每次大招穿透攻击免疫，6号位刽子手造成250%物攻大招；5号位祭司为最低生命比例2人恢复150%魔攻生命。控制／击倒输出可减轻夹击，禁疗可阻止收割前的续命。"),
		_armor_hunt(),
		_famine_ritual(),
	]

static func _armor_hunt() -> EncounterDefinition:
	var result := _encounter(&"third_armor_hunt", "裂甲猎阵", [&"armor_down", &"damage"],
		["neutral_guard", "neutral_guard", "neutral_archer", "neutral_archer", "damage_1"],
		"5号位猎首入场+50气势，首次行动即可释放100%物攻单体大招；整场前两次普攻或大招成功命中存活目标附加30%破甲，降低物防至施加的下一大回合结束，不叠加超过30%。猎首与8号位150%物攻斩手均优先同横排的2、5、8号位，受嘲讽时会改目标。将耐打角色放到2号位承受接续攻击，或让攻击免疫覆盖猎首出手以推迟破甲；本阵无免疫穿透。")
	var hunter := result.enemy_characters[2]
	hunter.display_name = "裂甲猎首"
	hunter.base_stats.max_hp = 55000
	result.enemy_characters[4].base_stats.max_hp = 55000
	hunter.ultimate_skill.skill_id = &"third_armor_hunt_strike"
	hunter.ultimate_skill.display_name = "裂甲射击"
	hunter.ultimate_skill.multiplier = 1.0
	var armor := PassiveSkillDefinition.new()
	armor.skill_id = &"third_armor_mark"
	armor.display_name = "裂甲猎术"
	armor.bindings.append(SkillBinding.from_data("third_armor_mark", {
		"trigger": "hit", "target": {"mode": "recipient"},
		"effect": {"kind": "armor_down", "amount": 0.3},
		"limit": {"scope": "battle", "count": 2},
	}))
	hunter.passive_skills.append(armor)
	_prepare_elite(hunter)
	return result

static func _famine_ritual() -> EncounterDefinition:
	var result := _encounter(&"third_famine_ritual", "禁疗祭阵", [&"healing_block", &"damage"],
		["neutral_guard", "neutral_archer", "neutral_guard", "damage_1", "neutral_archer"],
		"2号位祭司入场+50气势，前两次大招对同横排优先、再按阵位的2名存活目标施加禁疗，持续至施加的下一大回合结束；施术不造成伤害，攻击免疫不能挡住禁疗。4、8号位射手及6号位150%物攻斩手持续施压。把主要承伤者移出前两个禁疗目标、用攻击免疫减少损血，或集中压制前排祭司阻止续禁疗，再等待到期恢复；禁疗不禁止复生，既有通灵变身仍可清除禁疗。本阵无治疗／封灵。")
	var priest := result.enemy_characters[0]
	priest.display_name = "枯息祭司"
	priest.profession = CharacterDefinition.Profession.HERO
	priest.base_stats.max_hp = 42000
	priest.base_stats.physical_attack = 6000
	priest.base_stats.speed = 700
	priest.ultimate_skill.skill_id = &"third_famine_ritual_cast"
	priest.ultimate_skill.display_name = "枯息祭仪"
	priest.ultimate_skill.deals_damage = false
	priest.ultimate_skill.keyword_support = true
	priest.ultimate_skill.bindings.append(SkillBinding.from_data("third_famine_mark", {
		"trigger": "after", "target": {"mode": "enemy", "count": 2},
		"effect": {"kind": "healing_block"},
		"limit": {"scope": "battle", "count": 2, "consume": "attempt"},
	}))
	_prepare_elite(priest)
	return result

static func _prepare_elite(character: CharacterDefinition) -> void:
	var preparation := PassiveSkillDefinition.new()
	preparation.skill_id = &"third_elite_preparation"
	preparation.display_name = "预备战术"
	preparation.bindings.append(SkillBinding.from_data("third_elite_preparation", {
		"trigger": "entry", "target": {"mode": "self"},
		"effect": {"kind": "morale", "amount": 50},
		"limit": {"scope": "battle", "count": 1, "consume": "attempt"},
	}))
	character.passive_skills.append(preparation)

static func boss_pool() -> Array[EncounterDefinition]:
	var boss := _encounter(&"third_final_nexus", "终焉灵枢", [&"seal", &"heal", &"pierce", &"damage"],
		["neutral_guard", "seal_3", "heal_3", "pierce_3", "damage_3"],
		"4号位枢祭封灵3大回合，5号位枢心治疗最低生命比例2人，各恢复200%魔攻生命；6号位裂幕者每次大招攻击我方2人并穿透攻击免疫，8号位重斩为250%物攻。抢杀枢祭可提前恢复通灵，禁疗／击倒枢心能截断续航；输出分布在两翼，不能只依赖免疫与单核爆发。封灵到期或清除控制也可解除，穿透仍受闪避／格挡影响。")
	boss.enemy_characters[1].display_name = "灵枢枢祭"
	# Keep the full seal duration. Give a team attacking this wing a window before the next heal.
	boss.enemy_characters[1].base_stats.max_hp = 36000
	boss.enemy_characters[2].display_name = "不熄枢心"
	boss.enemy_characters[3].display_name = "终焉裂幕者"
	boss.enemy_characters[3].ultimate_skill.target_keyword = TargetKeyword.from_data({"mode": "enemy", "count": 2})
	boss.enemy_characters[2].base_stats.max_hp = 50000
	var warlord := _encounter(&"third_relentless_warlord", "永战督军", [&"damage", &"extra"],
		["neutral_guard", "damage_2", "neutral_guard", "neutral_archer", "neutral_archer"],
		"4号位督军大招造成200%物攻伤害，每大回合首次大招后自身额外出手1次；同回合不再触发接战，额外出手仍按当时气势决定普攻或大招。6、8号位弩卫大招各攻击2人，每人100%物攻，优先同横排再按阵位。无封灵、治疗或免疫：需要分别承受督军连续攻击和齐射波及，可将耐打角色放到4号位对线督军、控制／抢杀督军，或先拆弩卫减少多人伤害。另有本场3项随机BUFF。")
	warlord.enemy_characters[1].display_name = "永战督军"
	_add_pursuit(warlord.enemy_characters[1])
	for index: int in [3, 4]: _add_volley(warlord.enemy_characters[index])
	return [boss, warlord]

static func _relentless_vanguard() -> EncounterDefinition:
	var result := _encounter(&"third_relentless_vanguard", "接战先锋", [&"damage", &"extra"],
		["neutral_guard", "damage_1", "neutral_guard", "neutral_archer", "neutral_guard"],
		"4号位先锋大招造成150%物攻伤害，每大回合首次大招后自身额外出手1次，同回合不再触发接战；其余角色只作单体攻击。把耐打角色放在同横排承受接战，或用控制／集火提前消灭先锋；单靠首击防护还需面对后续出手。")
	result.enemy_characters[1].display_name = "接战先锋"
	_add_pursuit(result.enemy_characters[1])
	return result

static func _flanking_volley() -> EncounterDefinition:
	var result := _encounter(&"third_flanking_volley", "交错火网", [&"damage"],
		["neutral_archer", "neutral_guard", "neutral_guard", "neutral_archer", "damage_1"],
		"2、6号位弩卫大招各攻击2人，每人100%物攻，优先同横排再按阵位；8号位斩手大招为150%物攻。首位弩卫暴露在前排，可以先拆以减少多目标伤害；侧翼保护好第二承伤人，避免把所有防护堆给一个角色。")
	for index: int in [0, 3]: _add_volley(result.enemy_characters[index])
	return result

static func _add_pursuit(character: CharacterDefinition) -> void:
	character.ultimate_skill.skill_id = &"third_relentless_strike"
	character.ultimate_skill.display_name = "接战重斩"
	character.ultimate_skill.bindings.append(SkillBinding.from_data("relentless_pursuit", {
		"trigger": "after", "target": {"mode": "self"},
		"effect": {"kind": "extra", "amount": 1},
		"limit": {"scope": "round", "count": 1},
	}))

static func _add_volley(character: CharacterDefinition) -> void:
	character.display_name = "灵枢齐射手"
	character.ultimate_skill.skill_id = &"third_split_volley"
	character.ultimate_skill.display_name = "双列齐射"
	character.ultimate_skill.scaling = AttackSkillDefinition.Scaling.PHYSICAL_ATTACK
	character.ultimate_skill.target_keyword = TargetKeyword.from_data({"mode": "enemy", "count": 2})

static func _encounter(id: StringName, title: String, tags: Array[StringName], sources: Array[String], threat: String) -> EncounterDefinition:
	var result := EncounterDefinition.new()
	result.id = id
	result.display_name = title
	result.description = threat
	result.tags.assign(tags)
	result.tags.append(&"third_act_content")
	result.enemy_slots.assign([2, 4, 5, 6, 8])
	result.set_meta(&"content_threat", threat)
	var catalog := CATALOG.new()
	for index in range(sources.size()):
		var source := sources[index]
		var character: CharacterDefinition = catalog.character(source)
		character.definition_id = StringName("%s_slot_%d" % [id, result.enemy_slots[index]])
		var stats := character.base_stats
		stats.physical_defense = 1500
		stats.magic_defense = 1500
		if source == "neutral_guard":
			character.display_name = "灵枢铁卫"
			character.profession = CharacterDefinition.Profession.TANK
			stats.max_hp = 55000
			stats.physical_attack = 8000
			stats.magic_attack = 3000
			stats.speed = 450
		elif source == "neutral_archer":
			character.display_name = "灵枢哨射手"
			stats.max_hp = 34000
			stats.physical_attack = 16000
			stats.magic_attack = 2000
			stats.speed = 650
		else:
			stats.max_hp = 44000 if source.begins_with("seal") else 40000
			var physical := source.begins_with("pierce") or source.begins_with("damage")
			stats.physical_attack = 18000 if physical else 3000
			stats.magic_attack = 3000 if physical else 18000
			stats.speed = 650 if source.begins_with("pierce") else 600
		if source.begins_with("heal"):
			var preparation := PassiveSkillDefinition.new()
			preparation.skill_id = &"third_prepared_prayer"
			preparation.display_name = "预备祷言"
			preparation.bindings.append(SkillBinding.from_data("prepared_prayer", {
				"trigger": "entry", "target": {"mode": "self"},
				"effect": {"kind": "morale", "amount": 50},
				"limit": {"scope": "battle", "count": 1, "consume": "attempt"},
			}))
			character.passive_skills.append(preparation)
		result.enemy_characters.append(character)
	if sources.any(func(source: String) -> bool: return source.begins_with("heal")):
		result.description += " 祭司已备祷：入场自身+50气势，首次行动即可治疗；控制或禁疗可压制这次回补。"
		result.set_meta(&"content_threat", result.description)
	return result

static func _event(kind: StringName, title: String, body: String, price: int, premium: int, fallback: int) -> NeutralEventDefinition:
	var event := NeutralEventDefinition.new()
	event.id = kind
	event.choice_kind = kind
	event.display_name = title
	event.description = body
	event.offer_price = price
	event.premium_price = premium
	event.fallback_gold = fallback
	return event
