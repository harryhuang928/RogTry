extends RefCounted
## A disposable copy of the actual battle, stopped at the first round boundary.
## No room callbacks, rewards or writes to the live fight. No second damage formula.
const KIND := {&"spirit":"通灵", &"imprint":"传令", &"delayed":"再动"}
const OUTCOME := {&"MISS":"闪避", &"IMMUNE":"免疫", &"BLOCK":"格挡", &"CRITICAL":"暴击"}
const LIMIT := 64

static func extra(event: Dictionary) -> String:
	if event.get("source") != &"extra": return ""
	return KIND.get(event.get("extra_kind",&""),"额外")

static func caption(sim: BattleSimulation, id: StringName, snapshot := "") -> String:
	var fighter := sim._find_entity(id)
	if fighter == null: return "无目标"
	return "%s%s %s" % ["我" if fighter.team_id == &"ally" else "敌",fighter.slot_id,snapshot if not snapshot.is_empty() else fighter.display_name]

static func imprint_text(sim: BattleSimulation, entry: Dictionary) -> String:
	var receiver := "" if entry.owner == entry.target else " → " + caption(sim,entry.target)
	return caption(sim,entry.owner) + receiver + "  " + entry.label

static func relic_text(event: Dictionary) -> String:
	return "%s · %s +%d" % [preload("res://scripts/relics/relic_catalog.gd").name_of(event.relic_id),event.stat,event.amount]

static func gear_text(event: Dictionary) -> String:
	return event.label + ("  回气 +%d" % event.amount if event.amount > 0 else "  气势已满")

static func build(sim: BattleSimulation) -> Dictionary:
	var result := {"actions":[],"entries":{},"text":"","truncated":false}
	if sim.phase != &"running": return result
	sim.effects.trace_enabled = true
	var lines := PackedStringArray()
	for u: BattleUnit in sim.units:
		result.entries[u.entity_id] = {"morale":u.current_morale,"threshold":u.ultimate_threshold}
		if u.team_id != &"ally": continue
		if u.imprints.get("ultimate") == "传令":
			var slot := int(String(u.slot_id))
			var rear := sim.get_unit(&"ally",slot+3) if slot <= 6 else null
			if rear == null:
				lines.append("[color=#ffae87]%s 传令落空 · 正后格无人[/color]" % u.display_name)
			else:
				lines.append("[color=#ffda91]%s 传令 → %s · 最多回 50 气[/color]" % [u.display_name,rear.display_name])
	while sim.phase == &"running" and sim.round_number == 1:
		if result.actions.size() >= LIMIT:
			result.truncated = true
			lines.append("仅列出前 %d 次行动" % LIMIT)
			break
		var cursor := sim.events.size()
		sim.effects.presentation.clear()
		var action := sim.step()
		if action.is_empty() or action.round != 1: break
		result.actions.append(action.duplicate(true))
		var actor := sim._find_entity(action.actor)
		var ally := actor.team_id == &"ally"
		var style := "a2ebd4" if ally else "ffb293"
		var kind := "受控跳过" if action.type == &"action_skipped" else "大招" if action.ultimate else "普攻"
		var special := extra(action)
		if special != "": kind = special + "·" + kind
		var energy := "" if action.type == &"action_skipped" else "  %d/%d" % [action.actor_morale_before,action.ultimate_threshold]
		var parts := PackedStringArray(["[color=#%s]%02d  %s  %s%s[/color]" % [style,result.actions.size(),caption(sim,actor.entity_id,action.actor_name),kind,energy]])
		for hit: Dictionary in action.get("targets",[]):
			var note: String = OUTCOME.get(hit.resolution.outcome,"")
			if hit.hp_lost > 0: note += " −%d" % hit.hp_lost
			if hit.killed: note += " [color=#ffda91]击倒[/color]"
			elif hit.hp_lost > 0: note += " · 余 %d" % hit.hp_after_hit
			parts.append("  → %s  %s" % [caption(sim,hit.target,hit.target_name),note])
		if action.type == &"skill" and action.target != &"":
			parts.append("  → " + caption(sim,action.target,action.target_name))
		for i in range(cursor,sim.events.size()):
			var event: Dictionary = sim.events[i]
			match event.type:
				&"imprint_triggered":
					var receiver := "" if event.owner == event.target else " → " + caption(sim,event.target)
					var source := "" if event.owner == actor.entity_id else caption(sim,event.owner) + " "
					var label := String(event.label).trim_prefix("锻印·")
					if event.phase == "command": label = "传令 +%d 气" % event.morale if event.morale > 0 else "传令 · 已满气"
					elif event.phase == "delayed": label = event.mark + " · 链末待命"
					elif event.phase == "charge": label = "蓄势 · 消耗 150 气 · 倍率 +65 个百分点"
					elif event.phase == "relay": label = "接力 +%d 气" % event.morale if event.morale > 0 else "接力 · 已满气"
					parts.append("  [color=#ffda91]%s%s%s[/color]" % [source,label,receiver])
				&"equipment_morale": parts.append("  %s %s" % [caption(sim,event.entity),gear_text(event)])
				&"relic_triggered":
					if event.amount > 0: parts.append("  %s %s" % [caption(sim,event.entity,event.actor_name),relic_text(event)])
				&"relic_support": parts.append("  %s %s" % [caption(sim,event.entity),event.label])
				&"encounter_buff_triggered":
					var change: String = {&"rebirth":"复生", &"triage":"治疗", &"impatience":"追加出手", &"fervor":"回气"}.get(event.buff_id,"强化")
					if event.amount > 0:
						parts.append("  %s %s +%d" % [caption(sim,event.entity,event.actor_name),change,event.amount])
				&"field_order": parts.append("  %s %s" % [caption(sim,event.entity),event.label])
				&"ultimate_sealed": parts.append("  大招被封，改用普攻")
				&"spirit_transformed": parts.append("  %s %s" % [event.actor_name,"通灵复生" if event.revived else "通灵变身"])
				&"control_applied": parts.append("  %s %s" % [caption(sim,event.target),KeywordRuntime.control_name(event)])
				&"control_blocked": parts.append("  %s 抵消控制" % caption(sim,event.target))
		for effect: Dictionary in sim.effects.presentation:
			if effect.hp != 0:
				parts.append("  %s %s %d" % [caption(sim,effect.target),"治疗" if effect.hp > 0 else "追伤",absi(effect.hp)])
			elif effect.morale > 0 and not String(effect.label).begins_with("锻印·接力"):
				parts.append("  %s 回气 %d" % [caption(sim,effect.target),effect.morale])
			elif effect.kind in [&"ward",&"armor_down",&"magic_down"]:
				parts.append("  %s %s" % [caption(sim,effect.target),effect.label])
		lines.append("\n".join(parts))
	result.text = "\n".join(lines)
	return result
