extends RefCounted
## Suggestions are conditional. In particular, a shield granted to yourself
## never counts as protecting someone else. Inspecting a build never rolls it.
const ROSTER := RunFlowState.STARTER_ROSTER

static func _party(flow: RunFlowState) -> Array:
	var result := flow.player_layout.values()
	for i in flow.shop.owned:
		if i not in result: result.append(i)
	return result

static func _who(flow: RunFlowState, i: int) -> String:
	var slot: Variant = flow.player_layout.find_key(i)
	return ("%d 号位" % slot if slot != null else "备战席的") + ROSTER.characters[i].display_name

static func _has(flow: RunFlowState, i: int, gear: String) -> bool:
	for item: Dictionary in flow.shop.equipment.instances.values():
		if item.owner == i and item.definition == gear: return true
	return false

static func _offers(flow: RunFlowState, i: int, kinds: Array, patient := -1) -> bool:
	if not flow.shop.owned.has(i): return false
	var unit := RecruitmentShop.make_recruit(ROSTER.characters[i],flow.shop.owned[i],&"advice")
	flow.shop.equipment.apply_to(unit,i)
	for binding: SkillBinding in unit.get_bindings():
		var kind: String = binding.effect.parameters.get("kind","")
		if kind not in kinds: continue
		if kind in ["ward","heal"]:
			if binding.target.mode == &"self": continue
			if binding.target.mode == &"front":
				var slot: Variant = flow.player_layout.find_key(i)
				if slot == null or not flow.player_layout.has(slot-3): continue
				if patient >= 0 and flow.player_layout[slot-3] != patient: continue
		return true
	return false

static func _partner(flow: RunFlowState, kinds: Array, except := -1) -> int:
	for index: int in _party(flow):
		if index != except and _offers(flow,index,kinds,except): return index
	return -1

static func _medium(flow: RunFlowState, except := -1) -> int:
	for index: int in _party(flow):
		if index != except and ROSTER.characters[index].profession == CharacterDefinition.Profession.SPIRIT_MEDIUM: return index
	return -1

static func recipe(flow: RunFlowState, id: String) -> String:
	if flow == null: return ""
	var source := -1
	match id:
		"R06":
			source = _partner(flow,["ward","shared_ward"])
			if source >= 0: return "%s能替同伴挡招，穿上可反制破甲。" % _who(flow,source)
			return "可配【守望】，免疫要替队友挡招才会破甲。"
		"E03":
			for slot: int in flow.player_layout:
				if flow.player_layout.has(slot+3):
					return "%d 号位穿戴，%s可接穿透。" % [slot,_who(flow,flow.player_layout[slot+3])]
			return "穿在前面，正后方紧挨一名攻击手。"
		"R03":
			source = _partner(flow,["heal"])
			if source >= 0: return "%s可治疗佩戴者，自己的回血不能解控。" % _who(flow,source)
			if &"field_medicine" in flow.relic_ids: return "急救药箱也能解控，要在第 2 回合实际回血。"
			return "给队友刻【续战】。宝石自身回血不能解控。"
		"R12":
			source = _partner(flow,["control_guard"])
			if source >= 0: return "%s能给队友控制保护，抵消控制后还能补盾。" % _who(flow,source)
			return "【续战】帮同伴脱离半血后，也能挡控补盾。"
		"R15","E01","E02":
			var kinds := ["armor_down","magic_down"] if id == "R15" else ["armor_down" if id == "E01" else "magic_down"]
			source = _partner(flow,kinds)
			if source >= 0:
				return "可让%s先减防，再由佩戴者收尾。" % _who(flow,source)
			if &"cleave_mark" in flow.relic_ids: return "展锋印记可先削弱多个目标，再接攻击。"
		"R08","E05":
			source = _partner(flow,["stun"])
			if source >= 0:
				return "%s能眩晕敌人，可给队友配这件。" % _who(flow,source) if id=="R08" else "%s能眩晕敌人，可穿这件争取再动。" % _who(flow,source)
		"R16":
			for i: int in _party(flow):
				if _has(flow,i,"R03"): return "%s已穿生命宝石，给另一人穿法袍可帮忙解控。" % _who(flow,i)
	return ""

static func wear(flow: RunFlowState, id: String, i: int) -> String:
	if i < 0: return ""
	match id:
		"E03":
			var slot: Variant = flow.player_layout.find_key(i)
			if slot == null: return "上阵后在正后格安排攻击手"
			if not flow.player_layout.has(slot+3): return "正后格无人，无法传递穿透"
			return "穿透可交给" + _who(flow,flow.player_layout[slot+3])
		"R06":
			if _offers(flow,i,["ward","shared_ward"]): return "替队友挡招可反制破甲"
			return "建议配守望，替同伴挡招"
		"R03":
			var giver := _partner(flow,["heal"],i)
			if giver >= 0: return _who(flow,giver)+"可治疗解控"
			if &"field_medicine" in flow.relic_ids: return "急救药箱有效回血也能解控"
			return "需队友治疗才能解控"
		"R12":
			if _offers(flow,i,["control_guard"]): return "自身技能的控制保护也可补盾"
			return "大招保护队友，挡控时再补盾"
		"R15":
			if &"cleave_mark" in flow.relic_ids: return "可接续展锋印记的减防"
			return "击倒前排，减防可传到后排"
	return ""

static func mark(flow: RunFlowState, i: int, stamp: String) -> String:
	match stamp:
		"守望":
			if _has(flow,i,"R06"): return "已穿守护者徽章  ·  这层免疫替队友挡招时，攻击者还会被破甲。"
			for other: int in _party(flow):
				if other != i and _has(flow,other,"E03"):
					return "%s穿了不落壁垒  ·  若免疫落到这位队友身上，可帮正后格穿透。" % _who(flow,other)
		"续战":
			if _has(flow,i,"R12"): return "已穿安魂坠  ·  治疗让队友脱离半血后，获得的保护还可在挡控时补盾。"
			for other: int in _party(flow):
				if other != i and _has(flow,other,"R03"):
					return "%s有生命宝石  ·  若这次治疗为其回血，还能解除控制。" % _who(flow,other)
			var medium := _medium(flow,i)
			if medium >= 0 and &"spirit_chime" in flow.relic_ids:
				return "唤灵风铃  ·  %s首次通灵前，队友首次为其回血可积魂 +2。" % _who(flow,medium)
	return ""

static func relic(flow: RunFlowState, id: StringName, text: String) -> String:
	if flow == null: return text
	var partner := -1
	match id:
		&"binding_seal":
			partner = _partner(flow,["stun","ultimate_seal","spirit_seal"])
			if partner >= 0: return text + "\n可让%s先控，另一人同回合追击。" % _who(flow,partner)
		&"spirit_chime":
			var medium := _medium(flow)
			if medium < 0: return text + "\n目前队伍里没有通灵师。"
			partner = _partner(flow,["heal"],medium)
			if partner >= 0: return text + "\n%s可为%s治疗引魂。" % [_who(flow,partner),_who(flow,medium)]
			return text + "\n可给其他队员刻【续战】，为%s治疗。" % _who(flow,medium)
		&"field_medicine",&"counter_bastion",&"cleave_mark":
			var gear: String = {&"field_medicine":"R03",&"counter_bastion":"E03",&"cleave_mark":"R15"}[id]
			for other: int in _party(flow):
				if not _has(flow,other,gear): continue
				var hero := _who(flow,other)
				if gear == "R03": return text + "\n若药箱为%s回血，可触发生命宝石解控。" % hero
				if gear == "E03": return text + "\n%s穿了不落壁垒。让其站在头两位，后面紧跟攻击手。" % hero
				return text + "\n%s的角斗士腰封可在击倒后接续减防。" % hero
	return text

# Inspect the current loadout including reserves. A suggestion is conditional:
# the prediction, not the suggestion, resolves taunt, immunity and target choice.
static func counter(battle, order: Dictionary, entry: String) -> String:
	if not battle.flow_mode or order.is_empty(): return ""
	var kind: String = order.kind
	var lane := FormationDefinition.row_of(order.slot)
	var candidates: Array = battle.placements.values()
	for i in battle.available_roster:
		if i not in candidates: candidates.append(i)
	var tools := {"ward":"immunity_pierce","iron":"armor_down","mirror":"magic_down","triage":"healing_block","drum":"control_guard"}
	var tags := {"ward":"穿透","iron":"破甲","mirror":"蚀魔","triage":"禁疗","drum":"控制保护"}
	var fallback := ""
	if kind=="drum" and "已挡住" in entry: return ""
	for i: int in candidates:
		var unit: RunUnit = battle.preview_recruit(i)
		var slot: Variant = battle.placements.find_key(i)
		var aligned := slot != null and FormationDefinition.row_of(int(slot)) == lane
		var name := ("备战席" if slot == null else "我%d " % slot) + unit.display_name
		for skill: SkillBinding in unit.get_bindings():
			var params := skill.effect.parameters
			if kind=="ward" and params.get("team_gear")=="E03":
				fallback = name + "有不落壁垒，后格可接穿透"
			if String(skill.effect.kind) != tools[kind]: continue
			if kind == "drum":
				if skill.trigger != &"entry": continue
				if skill.target.mode == &"front":
					if aligned and int(slot)>3 and battle.placements.has(slot-3) and (int(slot)<=6 or not battle.placements.has(slot-6)):
						return "保护可能先挡封印，检查首轮推演"
					return _front_pair(battle.formation,lane,unit.display_name)
				fallback = name+"能在入场时提供控制保护"
				continue
			var source := String(skill.binding_id).get_slice("/",0)
			var method: String = tags[kind]
			if source.begins_with("锻印·") or source.begins_with("成装·"):
				method = source.trim_prefix("锻印·").trim_prefix("成装·")
			if aligned:
				return "同路%s可用%s，查看首轮目标" % [name,method]
			return "%s可换到%s，用%s攻将" % [name,preload("res://scripts/run/field_order.gd").lane_name(order.slot),method]
	if fallback: return fallback
	if kind == "triage" and &"binding_seal" in battle._room_context.relic_ids:
		return "缚敌刻印可接追击禁疗，留意将领免控"
	return ""

static func _front_pair(formation: FormationDefinition, lane: int, hero: String) -> String:
	for pattern: String in [formation.display_name] + FormationDefinition.PATTERNS.keys():
		var enabled: Array = FormationDefinition.PATTERNS.get(pattern,[])
		for front in [lane+1,lane+4]:
			if front not in enabled or front+3 not in enabled: continue
			var where := "本阵" if pattern == formation.display_name else "可换"+pattern
			return "%s · 我%d放前排，我%d放%s" % [where,front,front+3,hero]
	return ""
