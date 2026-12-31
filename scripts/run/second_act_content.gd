extends RefCounted
## Independent chapter resources. Every call returns fresh enemies and events.
const CATALOG = preload("res://scripts/battle/enemy_skill_catalog.gd")

static func create_act() -> ActDefinition:
	var act := ActDefinition.new()
	act.id = &"second_act"
	act.rows = 11
	act.display_name = "断誓关城 · 第二幕"
	act.recruitment_act = true
	act.recruitment_max_grade = 1
	act.rest_enabled = false
	act.standalone_shops = false
	act.shop_target = 0
	act.rest_mean = 0
	act.rest_deviation = 0
	act.rest_min = 0
	act.rest_max = 0
	act.relics_enabled = true
	act.encounter_buffs_enabled = true
	act.formation = load("res://data/battle/block_formation.tres")
	act.battle_rules = load("res://data/battle/prototype_battle_rules.tres")
	act.battle_gold_base = 13
	act.entry_gold = 25
	act.battle_gold_per_row = 1
	act.elite_gold_bonus = 10
	act.boss_gold_bonus = 25
	act.treasure_gold = 30
	act.enemy_hp_start = 1.14
	act.enemy_hp_per_row = 0.025
	act.enemy_attack_start = 1.07
	act.enemy_attack_per_row = 0.02
	act.post_treasure_hp_multiplier = 1.05
	act.post_treasure_attack_multiplier = 1.03
	act.elite_stat_multiplier = 1.05
	act.boss_stat_multiplier = 1.14
	act.regular_encounters = ordinary_pool()
	# A convergence can forbid all direct-parent IDs; four options keep it legal.
	act.weak_encounters.assign(act.regular_encounters)
	act.elite_encounters = elite_pool()
	act.boss_encounters = boss_pool()
	act.events = event_pool()
	act.events.append_array(preload("res://scripts/run/chapter_choice_events.gd").second_events())
	act.expand_enemy_formation()
	return act

static func ordinary_pool() -> Array[EncounterDefinition]:
	return [
		_encounter(&"second_ward_watch", "重幕哨线", [&"ward"],
			["ward_2", "neutral_archer", "neutral_guard", "neutral_archer", "neutral_guard"],
			"2号位重幕司务在前排受击蓄气，大招为敌方共享池补2次攻击免疫，上限3次；为整次出手共用，不是每人2次。先以低伤出手消耗保护，或集中火力在它成幕前击倒；穿透免疫也可拆幕，共享保护至下一大回合结束。"),
		_encounter(&"second_silent_watch", "缄默巡队", [&"silence"],
			["neutral_archer", "neutral_guard", "silence_2", "neutral_guard", "neutral_archer"],
			"5号位缄默书记的大招封锁我方气势最高2人的大招，持续至下一大回合结束；气势保留、普攻仍可用。清除控制可提前解除；调整集火路线抢杀书记，或多核接力。"),
		_encounter(&"second_drain_checkpoint", "夺志关卡", [&"drain", &"damage"],
			["neutral_guard", "drain_2", "neutral_archer", "damage_1", "neutral_guard"],
			"4号位夺志官大招使我方气势最高2人各失去50气势，最低为0；6号位斩手用150%物攻大招施压。两侧职责分开，可先拆夺志官恢复大招节奏，或先减输出保住承伤位。"),
		_encounter(&"second_crossfire", "裂幕交叉", [&"pierce", &"ward"],
			["neutral_archer", "pierce_2", "neutral_guard", "ward_1", "neutral_archer"],
			"4号位猎手第1、3、5……次大招穿透攻击免疫且不消耗免疫次数，仍受闪避／格挡影响；6号位司务大招补1次共享免疫。根据阵位先拆输出或保护，单靠免疫承伤会被猎手穿透。"),
		_drain_vanguard(),
		_split_volley(),
		_crossbow_patrol(),
		_shock_patrol(),
	]

static func _crossbow_patrol() -> EncounterDefinition:
	var result := _encounter(&"second_crossbow_patrol", "护弩哨队", [&"taunt"],
		["neutral_guard", "neutral_archer", "neutral_guard", "neutral_archer", "neutral_guard"],
		"2号位护弩卫入场获得2次嘲讽：我方接下来2次攻击各只选它为目标，包括群攻；最晚至第2大回合结束，本战不再补充。其余成员仅单体输出。可让普攻先消耗嘲讽，再展开群攻；或集中击倒护弩卫，来源死亡即不再吸引攻击。")
	var shield := result.enemy_characters[0]
	shield.display_name = "护弩卫"
	var passive := PassiveSkillDefinition.new()
	passive.skill_id = &"second_patrol_taunt"
	passive.display_name = "护弩"
	passive.bindings.append(SkillBinding.from_data("second_patrol_taunt", {
		"trigger": "entry", "target": {"mode": "self"},
		"effect": {"kind": "taunt", "amount": 2},
		"limit": {"scope": "battle", "count": 1, "consume": "attempt"},
	}))
	shield.passive_skills.append(passive)
	return result

static func _shock_patrol() -> EncounterDefinition:
	var result := _encounter(&"second_shock_patrol", "震击巡卫", [&"stun"],
		["neutral_guard", "neutral_archer", "neutral_archer", "neutral_guard", "neutral_archer"],
		"4号位震击巡卫正常蓄气，大招命中存活单体后尝试眩晕，使目标跳过下一次行动，最长至下一大回合结束；本战最多尝试1次。目标优先同横排，再按阵位，我方嘲讽会改写目标；控制保护抵消仍消耗尝试。可布阵分开承伤与吃晕角色，或提前击倒巡卫；攻击免疫覆盖大招可阻止命中后眩晕，来源死亡不提前解除已施加眩晕。其余成员仅单体输出。")
	var sentry := result.enemy_characters[1]
	sentry.display_name = "震击巡卫"
	sentry.ultimate_skill.skill_id = &"second_patrol_shock"
	sentry.ultimate_skill.display_name = "震击"
	sentry.ultimate_skill.bindings.append(SkillBinding.from_data("second_patrol_stun", {
		"trigger": "hit", "skill": "ultimate", "target": {"mode": "primary"},
		"condition": {"primary": true}, "effect": {"kind": "stun"},
		"limit": {"scope": "battle", "count": 1, "consume": "attempt"},
	}))
	return result

static func elite_pool() -> Array[EncounterDefinition]:
	return [
		_encounter(&"second_silent_bastion", "双幕封阵", [&"ward", &"silence"],
			["neutral_guard", "ward_2", "neutral_archer", "silence_2", "neutral_archer"],
			"4号位司务大招补2次共享免疫，6号位书记封锁最高气势2人的大招至下一大回合结束。保护与压制分居两翼，优先拆掉一侧；封技可清除控制，免疫可消耗／穿透或等待到期。"),
		_encounter(&"second_will_execution", "夺志处决", [&"drain", &"damage", &"pierce"],
			["neutral_guard", "drain_2", "damage_2", "pierce_2", "neutral_guard"],
			"4号位夺志官削最高气势2人各50气势，5号位处决者大招造成200%物攻伤害，6号位猎手奇数次大招穿透免疫。先拆削气或一名输出均可削弱组合；分担承伤，避免只用一名大招核心。"),
		_shield_command(),
		_stun_sentries(),
	]

static func _shield_command() -> EncounterDefinition:
	var result := _encounter(&"second_shield_command", "盾卫督阵", [&"taunt"],
		["neutral_guard", "neutral_archer", "neutral_guard", "neutral_archer", "neutral_guard"],
		"2号位督阵盾卫入场获得3次嘲讽：我方接下来的3次攻击各只选它为目标，包括群攻；至第2大回合结束，且本战不再补充。4、6号位弩卫持续输出。可用普攻消耗3次后展开群攻，或集中击倒盾卫；把群攻核心提前可加快耗尽后的清场，但需兼顾它承担的伤害。另有1项本场随机BUFF。")
	var shield := result.enemy_characters[0]
	shield.display_name = "督阵盾卫"
	shield.base_stats.max_hp = 60000
	shield.base_stats.physical_defense = 2500
	var passive := PassiveSkillDefinition.new()
	passive.skill_id = &"second_command_taunt"
	passive.display_name = "限次督阵"
	passive.bindings.append(SkillBinding.from_data("second_command_taunt", {
		"trigger": "entry", "target": {"mode": "self"},
		"effect": {"kind": "taunt", "amount": 3},
		"limit": {"scope": "battle", "count": 1, "consume": "attempt"},
	}))
	shield.passive_skills.append(passive)
	return result

static func _stun_sentries() -> EncounterDefinition:
	var result := _encounter(&"second_stun_sentries", "震击哨团", [&"stun"],
		["neutral_guard", "neutral_archer", "neutral_archer", "neutral_guard", "neutral_archer"],
		"4号位震击哨长正常蓄气，大招命中存活单体后尝试眩晕，使目标跳过下一次行动，最长至下一大回合结束；本战最多尝试2次。目标优先同横排，再按阵位，我方嘲讽会改写目标；每目标每大回合最多实际眩晕1次，控制保护抵消仍消耗尝试。可通过布阵分开承伤与吃晕角色，避免承伤者同时跳过行动；也可用已有攻击免疫覆盖大招，使眩晕不触发。另有1项本场随机BUFF。")
	var sentry := result.enemy_characters[1]
	sentry.display_name = "震击哨长"
	sentry.ultimate_skill.skill_id = &"second_sentry_shock"
	sentry.ultimate_skill.display_name = "震击"
	sentry.ultimate_skill.bindings.append(SkillBinding.from_data("second_sentry_stun", {
		"trigger": "hit", "skill": "ultimate", "target": {"mode": "primary"},
		"condition": {"primary": true}, "effect": {"kind": "stun"},
		"limit": {"scope": "battle", "count": 2, "consume": "attempt"},
	}))
	return result

static func boss_pool() -> Array[EncounterDefinition]:
	var boss := _encounter(&"second_oathbreaker", "断誓城主", [&"ward", &"silence", &"damage"],
		["neutral_guard", "ward_2", "damage_2", "silence_2", "neutral_archer"],
		"4号位护誓官大招补2次共享免疫。6号位书记封锁最高气势2人的大招至下一大回合结束，9号位战旗手只支援紧邻前方的书记，入场送15气势，大招再送25气势并增伤。5号位城主大招造成200%物攻伤害。怕封技可先拆6号位或清除控制，缺穿透可先拆4号位。另有本场3项随机BUFF。")
	boss.enemy_characters[1].display_name = "护誓官"
	boss.enemy_characters[1].base_stats.max_hp = 42000
	boss.enemy_characters[3].display_name = "断誓书记"
	boss.enemy_characters[3].base_stats.max_hp = 38000
	boss.enemy_characters[2].display_name = "断誓城主"
	boss.enemy_characters[2].base_stats.max_hp = 62000
	boss.enemy_characters[2].base_stats.physical_attack = 15500
	var commander := _encounter(&"second_interdict_commander", "截令统领", [&"drain", &"damage"],
		["drain_2", "damage_2", "neutral_guard", "damage_1", "neutral_archer"],
		"2号位统领入场自身+50气势，首次行动即可削去我方最高气势2人各50气势；之后正常蓄气施放。4号位重斩为200%物攻，6号位斩手为150%物攻。先削气、再两翼压血：可把关键输出放在更早行动的位置，或用控制／集火压住暴露在前排的统领；两翼需要各自承伤。削气不能靠清除控制返还。另有本场3项随机BUFF。")
	commander.enemy_characters[0].display_name = "截令统领"
	_prepare_drain(commander.enemy_characters[0])
	return [boss, commander]

static func _drain_vanguard() -> EncounterDefinition:
	var result := _encounter(&"second_drain_vanguard", "夺令前哨", [&"drain", &"damage"],
		["drain_1", "neutral_guard", "neutral_archer", "damage_1", "neutral_guard"],
		"2号位夺令先锋入场自身+50气势，首次行动即可削我方最高气势2人各25气势；此后正常蓄气。6号位斩手大招为150%物攻。先锋暴露在前排，提前行动的输出／控制可抢在削气前干预；也可先拆侧翼，保住持续普攻输出。削气不属于可清除的控制。")
	result.enemy_characters[0].display_name = "夺令先锋"
	_prepare_drain(result.enemy_characters[0])
	return result

static func _prepare_drain(character: CharacterDefinition) -> void:
	var preparation := PassiveSkillDefinition.new()
	preparation.skill_id = &"second_prepared_order"
	preparation.display_name = "预发军令"
	preparation.bindings.append(SkillBinding.from_data("prepared_order", {
		"trigger": "entry", "target": {"mode": "self"},
		"effect": {"kind": "morale", "amount": 50},
		"limit": {"scope": "battle", "count": 1, "consume": "attempt"},
	}))
	character.passive_skills.append(preparation)

static func _split_volley() -> EncounterDefinition:
	var result := _encounter(&"second_split_volley", "移防弩阵", [&"damage"],
		["neutral_guard", "neutral_archer", "neutral_guard", "neutral_archer", "neutral_guard"],
		"4、6号位弩卫普攻仍为单体，大招各攻击2人，每人100%物攻，优先同横排再按阵位。侧翼齐射会越过单一承伤位波及第二目标；可集中拆一侧，或将耐打角色分居两翼。没有削气或保护，先手爆发可直接减少齐射次数。")
	for index: int in [1, 3]:
		var skill := result.enemy_characters[index].ultimate_skill
		skill.display_name = "双列齐射"
		skill.scaling = AttackSkillDefinition.Scaling.PHYSICAL_ATTACK
		skill.target_keyword = TargetKeyword.from_data({"mode": "enemy", "count": 2})
	return result

static func event_pool() -> Array[NeutralEventDefinition]:
	return [
		_event(&"crossroad_supplies", "关城补给站", "城门外的护送队留下一车物资。守站人允许你领取一份路费或带走一件装备，为穿越关城做准备。", 0, 0, 16),
		_event(&"merchant_cache", "城墙暗市", "行商在墙根下摊开两件珍藏。他只交易其中一件，成交后便会撤离；也可以保留金币等待下一家商店。", 22, 34, 0),
		_event(&"field_reforge", "守誓旧炉", "锻师正在拆解城卫旧甲。交出一件闲置散件并补差价，可以换走一件已展示的成装；不换也可帮忙搬运材料领取报酬。", 10, 0, 8)
	]

static func _event(kind: StringName, label: String, text: String, price: int, premium: int, gold: int) -> NeutralEventDefinition:
	var result := NeutralEventDefinition.new()
	result.id = kind
	result.choice_kind = kind
	result.display_name = label
	result.description = text
	result.offer_price = price
	result.premium_price = premium
	result.fallback_gold = gold
	return result

static func _encounter(id: StringName, label: String, tags: Array[StringName], sources: Array[String], threat: String) -> EncounterDefinition:
	var catalog := CATALOG.new()
	var result := EncounterDefinition.new()
	result.id = id
	result.display_name = label
	result.description = threat
	result.tags.assign(tags)
	result.tags.append(&"second_act_content")
	result.enemy_slots.assign([2, 4, 5, 6, 8])
	result.set_meta(&"content_threat", threat)
	for index in range(sources.size()):
		var character: CharacterDefinition = catalog.character(sources[index])
		character.definition_id = StringName("%s_slot_%d" % [id, result.enemy_slots[index]])
		var stats := character.base_stats
		if sources[index] == "neutral_guard":
			character.display_name = "关城重卫"
			character.profession = CharacterDefinition.Profession.TANK
			stats.max_hp = 52000
			stats.physical_attack = 7500
			stats.magic_attack = 3000
			stats.physical_defense = 2200
			stats.magic_defense = 1800
			stats.speed = 440
		elif sources[index] == "neutral_archer":
			character.display_name = "城墙弩卫"
			stats.max_hp = 34000
			stats.physical_attack = 13000
			stats.physical_defense = 1200
			stats.magic_defense = 1000
			stats.speed = 620
		else:
			stats.max_hp = 60000 if sources[index].begins_with("ward") else 45000
			stats.physical_attack = 14500 if sources[index].begins_with("damage") or sources[index].begins_with("pierce") else 3500
			stats.magic_attack = 12000 if stats.physical_attack == 3500 else 3000
			stats.physical_defense = 1500
			stats.magic_defense = 1500
			stats.speed = 600
		result.enemy_characters.append(character)
	return result
