extends RefCounted
## Formatting for battle events that have already occurred.
## build() is an isolated replay helper for regression tests. Gameplay never calls it.
const KIND := {&"spirit":"通灵", &"imprint":"传令", &"delayed":"再动", &"reinforcement":"首领增援"}
const OUTCOME := {&"MISS":"闪避", &"IMMUNE":"免疫", &"BLOCK":"格挡", &"CRITICAL":"暴击"}
const LIMIT := 64

static func extra(event: Dictionary) -> String:
	if event.get("source") != &"extra": return ""
	return KIND.get(event.get("extra_kind",&""),"额外")

static func caption(sim: BattleSimulation, id: StringName, snapshot := "") -> String:
	var fighter := sim._find_entity(id)
	if fighter == null: return "无目标"
	return "%s%s %s" % ["我" if fighter.team_id == &"ally" else "敌",fighter.slot_id,snapshot if not snapshot.is_empty() else fighter.display_name]

static func link_text(sim: BattleSimulation, event: Dictionary) -> String:
	var who := caption(sim,event.source,event.source_name)
	if event.target != event.source: who += " → " + caption(sim,event.target,event.target_name)
	return "%s  %s · %s" % [who,event.title,event.detail]

static func imprint_text(sim: BattleSimulation, entry: Dictionary) -> String:
	var receiver := "" if entry.owner == entry.target else " → " + caption(sim,entry.target)
	return caption(sim,entry.owner) + receiver + "  " + entry.label

static func relic_text(event: Dictionary) -> String:
	return "%s · %s +%d" % [preload("res://scripts/relics/relic_catalog.gd").name_of(event.relic_id),event.stat,event.amount]

static func gear_text(event: Dictionary) -> String:
	return event.label + ("  回气 +%d" % event.amount if event.amount > 0 else "  气势已满")

# Keep interface details readable without exposing internal quantity labels
# such as [攻击免疫(1.0)] or treating them as RichTextLabel markup.
static func display_effect(entry: Dictionary) -> String:
	var raw := String(entry.label)
	var base := raw.get_slice(" ",0) if raw.begins_with("锻印·") or raw.begins_with("成装·") else ""
	var value := raw.trim_prefix(base).strip_edges().trim_prefix("[").trim_suffix("]")
	value = value.replace(".0)",")").replace("("," ").replace(")","")
	if entry.kind in [&"ward",&"control_guard",&"shared_ward"]: value += " 层"
	return (base.trim_prefix("锻印·").trim_prefix("成装·")+" · " if base else "") + value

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
	for event: Dictionary in sim.events:
		if event.type == &"team_link" and event.action == 0:
			lines.append("[color=#ffda91]入场  " + link_text(sim,event) + "[/color]")
	var entry_lines := lines.size()
	var leader: BattleUnit = sim.field_order.leader
	var first_break := ""
	var stopped := 0
	if leader != null and not sim.field_order.active(): first_break = "号令入场时已受制"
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
		if leader != null:
			if not first_break and not sim.field_order.active():
				var cause := "击倒将领" if leader.death_count else "压制号令"
				first_break = "第 %d 手 %s%s" % [result.actions.size(),caption(sim,actor.entity_id,action.actor_name),cause] if ally else "第 %d 手后号令受制" % result.actions.size()
			if ally:
				for hit in action.get("targets",[]):
					if hit.target == leader.entity_id and hit.resolution.outcome == &"IMMUNE": stopped += 1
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
				&"team_link": parts.append("  [color=#ffda91]" + link_text(sim,event) + "[/color]")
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
				var title := String(effect.label).get_slice(" ",0)
				var source := title.trim_prefix("成装·") + " · " if title.begins_with("成装·") else ""
				parts.append("  %s%s 回气 %d" % [source,caption(sim,effect.target),effect.morale])
			elif effect.kind in [&"ward",&"shared_ward",&"control_guard",&"armor_down",&"magic_down"]:
				parts.append("  %s %s" % [caption(sim,effect.target),display_effect(effect)])
		lines.append("\n".join(parts))
	if leader != null:
		var lead := "敌%d 号令  ·  " % int(String(leader.slot_id)) if not first_break else "敌%d  ·  " % int(String(leader.slot_id))
		var status := first_break if first_break else "首轮未压制" if not result.truncated else "暂未压制"
		var blocked := (("\n" if first_break else " · ")+"将领免疫 %d 次" % stopped) if stopped else ""
		var tint := "a2ebd4" if first_break else "ffb293"
		result.order_summary = lead+status+blocked
		lines.insert(entry_lines,"[color=#%s]%s[/color]" % [tint,result.order_summary])
	result.text = "\n".join(lines)
	return result
