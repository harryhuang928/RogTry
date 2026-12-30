extends Control
## Render a single resolved action from immutable before/after views.
## The controller advances the simulation only after this timeline completes.
signal completed
signal confirmed
var result := ""
const HEARTS := preload("res://scripts/ui/run_hearts.gd")
var hearts := -1
var heart_lost := false
var hearts_spent := 0
var _reveal := 0.0
var _result_box: StyleBoxTexture
var exit_button: Button
var skip_button: Button
var log_button: Button
const Paper := preload("res://scripts/ui/paper_ui.gd")
const Forecast := preload("res://scripts/ui/opening_forecast.gd")
const GUIDE := preload("res://scripts/ui/field_guide.gd")
const THREAT_INFO := preload("res://scripts/run/threat_breakdown.gd")
var marks := preload("res://scripts/ui/threat_strip.gd").new()
var _encounter: EncounterDefinition
var _guard_slot := 0
@onready var relic_strip := preload("res://scripts/ui/relic_strip.gd").new()
var _pointer := Vector2(-1000, -1000)
const INK := Color("182e30")
const GOLD := Color("ffdc88")
const MINT := Color("83ebd2")
const RED := Color("ff967d")
const WHITE := Color("fff6e0")
const SPEEDS := [1,2,4]
const HIT := {"MISS":"闪避","BLOCK":"格挡","CRITICAL":"暴击","IMMUNE":"免疫","NORMAL":""}
var before := {}
var after := {}
var counts := {&"ally":0,&"enemy":0}
var round_id := 1
var actor: StringName
var targets := {}
var notes := {}
var souls := {}
var transforms := {}
var title := ""
var summary := ""
var history := PackedStringArray()
var time := 0.0
var length := 0.0
var impact := 0.0
var ultimate := false
var skipped := false
var _handoffs: Array[Dictionary] = []
var _chain := 0
var _root := -1
var playing := false
var paused := false
var fast_forward := false
var speed := 0
var effect := ""
var recipients := {}
var cast_label := ""
var buff_names := ""
var order_caption := ""
var buff_detail := ""
var next_detail := ""
var buff_panel := Rect2(447,84,386,30)
var background: Texture2D
var pause_button: Button
var rate_button: Button
var journal: RichTextLabel
var resume_after_log := false
var view_scale := 1.0
var origin := Vector2.ZERO

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	background = Paper.Journal.image("glade")
	_result_box = Paper.style("panel_dark", 10)
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	pause_button = _button("暂停", toggle_pause)
	rate_button = _button("1×", change_speed)
	log_button = _button("记录", toggle_log)
	skip_button = _button("跳过", skip)
	exit_button = _button("返回布阵",confirmed.emit)
	Paper.Journal.action(exit_button,"ember",19)
	exit_button.hide()
	journal = RichTextLabel.new()
	journal.add_theme_stylebox_override("normal",Paper.style("panel_dark",20))
	journal.add_theme_color_override("default_color",WHITE)
	journal.add_theme_font_size_override("normal_font_size",17)
	journal.scroll_following = true
	add_child(journal)
	journal.hide()
	relic_strip.compact = true
	add_child(relic_strip)
	add_child(marks)
	GUIDE.bind_to(self, _inspect_fighter)
	resized.connect(_layout)
	_layout()
	hide()

func _button(caption: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = caption
	Paper.Journal.action(b,"ticket",18)
	b.pressed.connect(action)
	add_child(b)
	Paper.Motion.button(b)
	return b

func _layout() -> void:
	view_scale = minf(size.x/1280.0,size.y/720.0)
	origin = (size-Vector2(1280,720)*view_scale)/2.0
	for i in 4:
		var b: Button = get_child(i)
		b.position = origin + Vector2(862+i*98,642)*view_scale
		b.size = Vector2(90,43)
		b.scale = Vector2.ONE*view_scale
	if result != "": log_button.position = origin + Vector2(954,642)*view_scale
	exit_button.position = origin + Vector2(1058,642)*view_scale
	exit_button.size = Vector2(188,43)
	exit_button.scale = Vector2.ONE*view_scale
	journal.position = origin+Vector2(182,120)*view_scale
	journal.size = Vector2(916,472)
	journal.scale = Vector2.ONE*view_scale
	relic_strip.position = origin + Vector2(30,41)*view_scale
	relic_strip.scale = Vector2.ONE*view_scale
	_fit_marks()
	queue_redraw()

func _fit_marks() -> void:
	if not marks.visible: return
	marks.size = marks.get_combined_minimum_size()
	marks.position = origin + (buff_panel.get_center() - marks.size * 0.5) * view_scale
	marks.scale = Vector2.ONE * view_scale

func toggle_pause() -> void:
	if journal.visible or fast_forward or result != "": return
	paused = not paused
	pause_button.text = "继续" if paused else "暂停"

func change_speed() -> void:
	speed = (speed+1)%SPEEDS.size()
	rate_button.text = str(SPEEDS[speed])+"×"

func toggle_log() -> void:
	if fast_forward: return
	if journal.visible:
		journal.hide()
		log_button.text = "记录"
		paused = not resume_after_log
	else:
		resume_after_log = not paused
		paused = true
		log_button.text = "收起"
		journal.clear()
		for i in history.size():
			var entry := history[i]
			if i == history.size()-1 and time < impact: entry = entry.get_slice("\n",0)+"  ·  行动中"
			if i > 0: journal.add_text("\n\n")
			var heading := entry.get_slice("\n",0)
			journal.push_color(RED if "敌方 " in heading else MINT if "我方 " in heading else GOLD)
			journal.add_text(heading)
			journal.pop()
			for line in entry.substr(heading.length()).split("\n",false):
				journal.add_text("\n")
				journal.push_color(GOLD if line.begins_with("  › ") else WHITE)
				journal.add_text(line)
				journal.pop()
		journal.show()
		Paper.Motion.enter(journal, Vector2(0, 18))

func skip() -> void:
	journal.hide()
	log_button.text = "记录"
	paused = false
	fast_forward = true
	time = length

func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo: return
	if event.keycode == KEY_ESCAPE and journal.visible: toggle_log()
	elif event.keycode == KEY_SPACE: toggle_pause()
	else: return
	get_viewport().set_input_as_handled()

func capture(sim: BattleSimulation) -> Dictionary:
	var snapshot := {}
	for u: BattleUnit in sim.units:
		var stats := u.get_stats()
		var status := sim.effects.describe(u)
		if u.is_controlled: status = "受控\n"+status
		if u.is_healing_blocked: status = "禁疗\n"+status
		var revives := 0
		if u.team_id == &"enemy":
			if &"rebirth" in sim.encounter_buff_runtime.ids and not sim.encounter_buff_runtime.revived.has(u.entity_id): revives += 1
			if sim.challenge.rebirth_slot == int(String(u.slot_id)): revives += 1
		var role := String(Paper.battle_role(u))
		var art := Paper.character(role)
		snapshot[u.entity_id] = {"team":u.team_id,"name":u.display_name,"id":role,"fighter":u,
			"slot":int(String(u.slot_id)),"hp":u.current_hp,"max_hp":stats.max_hp,"revives":revives,
			"energy":u.current_morale,"cap":u.morale_capacity,"souls":u.spirit_souls,
			"threshold":u.spirit_threshold if u.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM else 0,"spirit":u.is_spirit_form,"art":art,
			"status":status.strip_edges(),"magic":stats.magic_attack > stats.physical_attack}
	return snapshot

func begin(sim: BattleSimulation, intro: String, fight: EncounterDefinition = null) -> void:
	_encounter = fight
	_guard_slot = THREAT_INFO.guard_for(fight,sim.units)
	result = ""
	_reveal = 0.0
	_layout()
	var left := 574 if sim.get_unit(&"ally",1) != null else 379
	var right := 706 if sim.get_unit(&"enemy",1) != null else 901
	buff_panel = Rect2(left,84,right-left,30)
	marks.configure(sim.field_order.order,sim.encounter_buff_runtime.ids,true)
	_fit_marks()
	exit_button.hide()
	for b in [pause_button, rate_button, skip_button]: b.show()
	after = capture(sim)
	before = after
	counts = {&"ally":0,&"enemy":0}
	round_id = sim.round_number
	fast_forward = false
	paused = false
	journal.hide()
	log_button.text = "记录"
	pause_button.text = "暂停"
	history.clear()
	_chain = 0
	_root = -1
	_reset()
	title = "我方先手" if sim.first_team == &"ally" else "敌方先手"
	summary = intro
	buff_names = EncounterBuffCatalog.names(sim.encounter_buff_runtime.ids)
	order_caption = ""
	if not sim.field_order.order.is_empty():
		var order := sim.field_order.order
		var orders := preload("res://scripts/run/field_order.gd")
		order_caption = orders.lane_name(order.slot)+orders.NAMES[order.kind]+"令"
		buff_names = (order_caption+"　"+buff_names).strip_edges()
		if not sim.encounter_buff_runtime.ids.is_empty(): order_caption += " +%d" % sim.encounter_buff_runtime.ids.size()
	buff_detail = sim.encounter_buff_runtime.describe()
	next_detail = buff_detail
	marks.update_status(buff_detail)
	var entry_links := PackedStringArray()
	for e in sim.events:
		if e.type == &"team_link" and e.action == 0:
			entry_links.append(Forecast.link_text(sim,e))
			_note(e.target,e.badge)
		if e.type == &"difficulty_triggered": entry_links.append(e.message)
		if e.type == &"field_order": _note(e.entity,e.label)
		if e.type == &"control_blocked": _note(e.target,"挡住"+KeywordRuntime.control_name(e))
		if e.type == &"encounter_buff_triggered": _note(e.entity,_buff_text(e))
		if e.type == &"relic_triggered": _note(e.entity,_relic_text(e))
	for id in after:
		if after[id].status != "": _note(id,after[id].status.get_slice("\n",0))
	history.append(title+"  "+summary)
	for link in entry_links: history[-1] += "\n  › 入场  "+link
	if buff_names != "": history.append(buff_detail)
	if _encounter != null:
		var rules := THREAT_INFO.challenge(_encounter,_guard_slot)
		if _encounter.difficulty > 0:
			rules.append("难度 %d · 敌方生命 +%d%%，双攻 %s" % [_encounter.difficulty,_encounter.difficulty,THREAT_INFO.percent(_encounter.difficulty/250.0)])
		if not rules.is_empty(): history.append("本场规则\n"+"\n".join(rules))
	for id in notes: history.append(_name_of(id)+"  "+" / ".join(notes[id]))
	impact = 0.0
	length = 1.05
	playing = true
	show()
	queue_redraw()

func finish(sim: BattleSimulation, outcome: String, caption: String, log_text: String) -> void:
	playing = false
	paused = false
	fast_forward = false
	journal.hide()
	after = capture(sim)
	before = after
	_reset()
	impact = 0.0
	time = 2.0
	result = outcome
	_reveal = 0.0
	round_id = sim.round_number
	title = "%s    ·    第 %d 回合    ·    共 %d 次出手" % [outcome,round_id,sim.action_number]
	summary = "打开记录可回看每次出手及其效果"
	if heart_lost:
		summary = "可调整布阵、配装或到商店补强，再挑战同一关" if hearts > 0 else "三颗心已耗尽，本次冒险失败"
	if counts.ally + counts.enemy != sim.action_number:
		history = PackedStringArray([log_text])
		counts = {&"ally":0,&"enemy":0}
		for event in sim.events:
			if event.type in [&"attack",&"skill"]: counts[event.team] += 1
	else:
		history.append(title)
		if heart_lost: history.append("失去 %d 颗心，剩余 %d 颗。" % [hearts_spent, hearts])
	for b in [pause_button, rate_button, skip_button]: b.hide()
	exit_button.text = caption
	exit_button.disabled = false
	exit_button.show()
	_layout()
	Paper.Motion.enter(exit_button, Vector2(14, 0))
	queue_redraw()

func _reset() -> void:
	_handoffs.clear()
	notes.clear()
	recipients.clear()
	cast_label = ""
	targets.clear()
	souls.clear()
	transforms.clear()
	actor = &""
	ultimate = false
	skipped = false
	time = 0.0
	summary = ""
	effect = ""

func _buff_text(e: Dictionary) -> String:
	if not String(e.get("blocked_reason","")).is_empty():
		return "%s · %s" % [EncounterBuffCatalog.DATA[e.buff_id][0],e.blocked_reason]
	var stat := "生命" if e.buff_id in [&"rebirth",&"triage"] else "行动" if e.buff_id == &"impatience" else "气势"
	return "%s · %s +%d" % [EncounterBuffCatalog.DATA[e.buff_id][0],stat,e.amount]

func _relic_text(e: Dictionary) -> String:
	return Forecast.relic_text(e)

func _note(id: StringName, text: String) -> void:
	if not notes.has(id): notes[id] = PackedStringArray()
	if not notes[id].has(text): notes[id].append(text)

func _process(delta: float) -> void:
	if visible and marks.visible:
		marks.update_status(buff_detail if time < impact else next_detail)
	if visible and result != "" and _reveal < 1.0:
		_reveal = minf(1.0, _reveal + delta / 0.42)
		queue_redraw()
	if not visible or paused or not playing: return
	time += delta*SPEEDS[speed]
	queue_redraw()
	if time >= length:
		playing = false
		completed.emit()

func play(sim: BattleSimulation, action: Dictionary, events: Array) -> void:
	buff_detail = next_detail
	next_detail = sim.encounter_buff_runtime.describe()
	before = after
	after = capture(sim)
	_reset()
	round_id = sim.round_number
	actor = action.get("actor",&"")
	ultimate = action.get("ultimate",false)
	skipped = action.get("type") == &"action_skipped"
	title = "回合结算"
	var details := PackedStringArray()
	var highlights := PackedStringArray()
	var reported := {}
	var links := PackedStringArray()
	var extra_notes := PackedStringArray()
	if before.has(actor):
		var u: Dictionary = before[actor]
		var side := "我方" if u.team == &"ally" else "敌方"
		var kind := "气势技" if ultimate else "普攻"
		if skipped: kind = "受控 · 跳过"
		else: counts[u.team] += 1
		var extra := ""
		if action.get("source") == &"extra":
			extra = {&"spirit":"通灵追击  ",&"imprint":"传令出手  ",&"delayed":"链末再动  ",&"reinforcement":"首领增援  "}.get(action.extra_kind,"额外出手  ")
		if not skipped:
			var root_action: int = action.get("root_action",action.action)
			_chain = _chain + 1 if action.get("source") == &"extra" and _root == root_action else 1
			_root = root_action
			if _chain > 1: extra = "%d 连动 · " % _chain + extra
		var skill := sim._find_entity(actor).skill_title(action.get("skill_id",&""))
		title = "%s %d号  %s    %s%s" % [side,u.slot,action.actor_name,extra,kind]
		if skill not in ["","普攻","普通攻击","气势技",kind]: title += " · " + skill
		cast_label = skill if skill != "" else kind
		effect = "orb" if u.magic else "slash"
		if u.id in ["ranger","spearman","standardbearer"]: effect = "arrow"
		if u.id in ["mage","amy","rain","zhuli","serin","warlock"]: effect = "orb"
		if not action.get("deals_damage",true):
			effect = "support"
			if before.has(action.target): recipients[action.target] = true
	for hit in action.get("targets",[]):
		targets[hit.target] = hit
		var result: String = HIT.get(String(hit.resolution.outcome),"")
		details.append("%s %s%s" % [_name_of(hit.target),result," -%d" % hit.hp_lost if hit.hp_lost > 0 else ""])
		if hit.resolution.has("field_order"): details[-1] += " · " + String(hit.resolution.field_order)
		if hit.resolution.has("encounter_multiplier"):
			details[-1] += " · 号令与词条合计 ×%s（%d → %d）" % [
				String.num(hit.resolution.encounter_multiplier,6),hit.resolution.damage_before_encounter_buffs,hit.resolution.damage]
		highlights.append(details[-1]+(" 阵亡" if after[hit.target].hp == 0 else ""))
		if hit.hp_lost > 0 and hit.get("hp_after_hit",0) > 0: details[-1] += " · 余 %d" % hit.hp_after_hit
	for e in events:
		match e.type:
			&"ultimate_sealed": title += "（封技改普攻）"
			&"control_applied": _note(e.target,KeywordRuntime.control_name(e))
			&"control_blocked": _note(e.target,"挡住"+KeywordRuntime.control_name(e))
			&"immunity_consumed":
				for id in e.protected: _note(id,"共御" if e.shared else "免疫消耗")
			&"unit_died": _note(e.entity,"阵亡")
			&"extra_action_granted":
				if e.extra_kind not in [&"imprint",&"delayed"]: _note(e.actor,"追加行动")
			&"team_link":
				var info := Forecast.link_text(sim,e)
				links.append(info)
				highlights.append("%s · %s" % [e.title,e.badge])
				_logged(reported,e.target,e.badge)
			&"equipment_morale":
				var line := Forecast.gear_text(e)
				details.append(_name_of(e.entity) + " " + line)
				highlights.append(line)
				_note(e.entity,String(e.label).get_slice(" ",0) + (" +%d气" % e.amount if e.amount else " · 满气"))
			&"imprint_triggered":
				if e.phase in ["command","relay"] and e.owner != e.target:
					_handoffs.append(e)
				var msg := Forecast.imprint_text(sim,e)
				details.append(msg)
				highlights.append("%s +%d气" % [e.mark,e.morale] if e.phase=="refund" else msg)
				var tag: String = {"charge":"蓄势 · 150气","combo":"合击","command":"传令",
					"delayed":"再动待发","relay":"接力待发","limit":"再动上限"}.get(e.phase,e.mark)
				_logged(reported,e.target if e.phase not in ["combo","charge"] else e.owner,tag)
				if e.phase in ["command","delayed","relay"]: recipients[e.target] = true
			&"overtime_hp_lost": _note(e.entity,"超限 -%d" % e.hp_lost)
			&"spirit_souls_gained":
				souls[e.entity] = e.souls_after
				_note(e.entity,"积魂 +%d" % e.amount)
			&"spirit_transformed":
				transforms[e.entity] = e
				_note(e.entity,"通灵复生" if e.revived else "通灵变身")
			&"difficulty_triggered":
				links.append(e.message)
				if e.level == 70 and after.has(e.entity): _note(e.entity,"复生 +%d" % e.hp_after)
			&"field_order":
				_note(e.entity,e.label)
			&"encounter_buff_triggered":
				_note(e.entity,_buff_text(e))
			&"relic_support":
				_logged(reported,e.entity,e.label)
				details.append(_name_of(e.entity) + " " + e.label)
			&"relic_triggered":
				_note(e.entity,_relic_text(e))
	for entry in sim.effects.presentation:
		if entry.hp != 0: _note(entry.target,"治疗 +%d" % entry.hp if entry.hp > 0 else "追伤 %d" % entry.hp)
		elif entry.morale == 0 and entry.kind not in [&"stun",&"extra",&"heal",&"morale"]:
			_logged(reported,entry.target,Forecast.display_effect(entry))
		var change := Forecast.display_effect(entry)
		if entry.hp != 0: change = "生命 %+d" % entry.hp
		elif entry.morale != 0: change = "气势 %+d" % entry.morale
		elif entry.kind==&"heal": change = "实际治疗 0"
		elif entry.kind==&"morale": change = "气势已满"
		if (entry.hp != 0 or entry.morale != 0 or entry.kind in [&"heal",&"morale"]) and (String(entry.label).begins_with("锻印·") or String(entry.label).begins_with("成装·")):
			var name := String(entry.label).get_slice(" ",0).trim_prefix("成装·").trim_prefix("锻印·")
			change = name+" · "+change
		if effect == "support" and entry.source == actor:
			recipients[entry.target] = true
			highlights.append(_name_of(entry.target)+" "+change)
		if entry.hp != 0:
			if not reported.has(entry.target): reported[entry.target] = []
			reported[entry.target].append("治疗 +%d" % entry.hp if entry.hp > 0 else "追伤 %d" % entry.hp)
		details.append("%s → %s %s" % [_name_of(entry.source),_name_of(entry.target),change])
	for id in after:
		var delta_energy: int = after[id].energy-before[id].energy
		if delta_energy != 0: _note(id,"气势 %+d" % delta_energy)
		for line in String(after[id].status).split("\n",false):
			if not String(before[id].status).contains(line):
				# The effect and its resulting stack used to appear twice in the journal.
				var status_name := line.get_slice("：",0).get_slice("(",0).trim_prefix("[")
				if reported.has(id) and reported[id].any(func(v): return status_name in v): continue
				if line == "下次攻击穿透主目标免疫" and "穿透待发" in reported.get(id,[]): continue
				if line.begins_with("缚敌刻印") and "待追击" in reported.get(id,[]): continue
				_note(id,line.trim_prefix("[").trim_suffix("]"))
		if before[id].status != "" and after[id].status == "" and after[id].hp > 0: _note(id,"状态结束")
	for id in notes:
		var remaining := PackedStringArray()
		for note in notes[id]:
			if note not in reported.get(id,[]): remaining.append(note)
		if not remaining.is_empty(): extra_notes.append(_name_of(id)+" "+" / ".join(remaining))
	if skipped: details.insert(0,"本次行动被控制阻止，不计入实际出手")
	if sim.overtime_active: title = "超限  "+title
	var sequence := "" if skipped or actor == &"" else " · 第 %d 手" % sim.action_number
	var report := "第 %d 回合%s    %s" % [round_id,sequence,title]
	if not details.is_empty(): report += "\n" + "    ".join(details)
	for link in links: report += "\n  › " + link
	if not extra_notes.is_empty(): report += "\n" + "    ".join(extra_notes)
	history.append(report)
	if not links.is_empty() or details.size()+extra_notes.size()>3:
		summary = _fit_brief(highlights if not highlights.is_empty() else extra_notes)
	else:
		details.append_array(extra_notes)
		summary = _fit_brief(details)
	if effect == "support" and recipients.is_empty() and before.has(actor):
		summary = "无有效目标"
		history[history.size()-1] += "  无有效目标"
	impact = 0.84 if ultimate else 0.46
	length = impact + (1.06 if ultimate else 0.84)
	if not transforms.is_empty(): length += 1.0
	if skipped: length = 0.95
	for group in notes.values(): length = maxf(length,impact+0.24+group.size()/3.5)
	if sim.phase == &"finished": length += 0.55
	playing = true
	queue_redraw()

func _logged(reported: Dictionary, id: StringName, tag: String) -> void:
	_note(id,tag)
	if not reported.has(id): reported[id] = []
	reported[id].append(tag)

# Break only between complete effects. Keep two lines for visible rewards and
# send longer multi-target lists to the scrollable history.
static func _fit_brief(parts: PackedStringArray) -> String:
	var lines := PackedStringArray()
	var row := ""
	var font := Paper.Journal.font(false)
	for i in parts.size():
		var next := row + ("    " if row else "") + parts[i]
		var more := "    详见记录" if i < parts.size()-1 and lines.size() else ""
		if font.get_string_size(next+more,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x <= 800:
			row = next
		elif row and lines.is_empty():
			lines.append(row)
			row = parts[i]
		else:
			row += "    详见记录"
			break
	if row: lines.append(row)
	return "\n".join(lines)

func _name_of(id: StringName) -> String:
	if not before.has(id): return ""
	return "%s%d·%s" % ["我" if before[id].team == &"ally" else "敌",before[id].slot,before[id].name]

func _pos(u: Dictionary) -> Vector2:
	var pos := Vector2(493-197*int((u.slot-1)/3),173+176*((u.slot-1)%3))
	if u.team == &"enemy": pos.x = 1280-pos.x
	return pos

func _text(value: String, p: Vector2, width: float, pixels: int, tint: Color = WHITE) -> void:
	var font := Paper.Journal.font(pixels >= 24)
	var line := font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x
	if line > width:
		var lo := 0
		var hi := value.length()
		while hi-lo > 1:
			var mid := (lo+hi)/2
			if font.get_string_size(value.left(mid)+"…",HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x <= width: lo = mid
			else: hi = mid
		value = value.left(lo)+"…"
	var at := p + Vector2(-width/2,pixels*0.34)
	draw_string_outline(font,at,value,HORIZONTAL_ALIGNMENT_CENTER,width,pixels,4,Color(0.04,0.11,0.12,tint.a))
	draw_string(font,at,value,HORIZONTAL_ALIGNMENT_CENTER,width,pixels,tint)

func _panel(rect: Rect2, color: Color, corner: int = 8) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(corner)
	draw_style_box(box,rect)

func _bar(p: Vector2, width: float, height: float, ratio: float, color: Color) -> void:
	draw_rect(Rect2(p-Vector2.ONE,Vector2(width+2,height+2)),INK)
	draw_rect(Rect2(p,Vector2(width*clampf(ratio,0,1),height)),color)

func _header() -> void:
	draw_style_box(_result_box,Rect2(16,8,1248,72))
	draw_texture_rect(Paper.Journal.image("title"),Rect2(540,5,200,81),false)
	_text("第 %d 回合"%round_id,Vector2(640,42),160,21,WHITE)
	for team in [&"ally",&"enemy"]:
		var left: bool = team == &"ally"
		var color := MINT if left else RED
		var stacked := left and relic_strip.visible
		_text("我方" if left else "敌方",Vector2(62 if left else 1218,28 if stacked else 42),80,18 if stacked else 20,color)
		var show_hearts := left and hearts >= 0 and not heart_lost
		_text("出手  %d"%counts[team],Vector2(490 if left else 780,28 if show_hearts else 43),110,18)
		if show_hearts: HEARTS.paint(self, Vector2(490, 55), hearts, 0.86)
		var has_medium := false
		var alive := 0
		var deployed := 0
		for id in before:
			if before[id].team != team: continue
			deployed += 1
			if _frame_unit(id).hp > 0: alive += 1
			if before[id].threshold > 0: has_medium = true
		var center := 265 if left else 1015
		if not has_medium or result != "":
			_text("在场  %d / %d" % [alive,deployed],Vector2(center,28 if stacked else 42),300,17,color)
			continue
		for id in before:
			var u: Dictionary = _frame_unit(id)
			if u.team != team or u.threshold <= 0: continue
			var total: int = u.souls
			if time >= impact:
				total = souls.get(id,after[id].souls)
				if transforms.has(id) and time >= impact+0.65: total = transforms[id].souls_after
			var x := 112 if left else 862
			_text("%s   通灵 %d / %d" % [u.name,total,u.threshold],Vector2(x+153,23 if stacked else 30),306,15,color)
			var stride: float = 306.0/u.threshold
			for j in u.threshold:
				var cell: int = j if left else int(u.threshold)-1-j
				draw_rect(Rect2(x+stride*cell,35 if stacked else 49,stride-2,6 if stacked else 10),GOLD if total >= u.threshold else color if j < total else Color("47605f"))
			break

func _draw() -> void:
	if after.is_empty() or view_scale <= 0: return
	draw_texture_rect(background,Rect2(Vector2.ZERO,size),false)
	draw_set_transform(origin,0,Vector2.ONE*view_scale)
	for x in [295,985]:
		draw_set_transform(origin+Vector2(x,393)*view_scale,0,Vector2(1,0.72)*view_scale)
		draw_circle(Vector2.ZERO,271,Color("1c393326"))
		for radius in [255,268]:
			draw_arc(Vector2.ZERO,radius,0,TAU,96,Color("fff3cb72"),2,true)
	draw_set_transform(origin,0,Vector2.ONE*view_scale)
	var fade := sin(PI*clampf(time/(impact+0.63),0,1)) if ultimate else 0.0
	if fade > 0: draw_rect(Rect2(-origin/view_scale,size/view_scale),Color(0.03,0.06,0.14,fade*0.68))
	for id in before:
		if id != actor: _fighter(id,fade)
	if before.has(actor): _fighter(actor,fade)
	if before.has(actor) and not skipped: _cast()
	if not _handoffs.is_empty() and time >= impact: _draw_handoffs()
	_header()
	if ultimate and time < impact and not paused:
		_panel(Rect2(buff_panel.get_center().x-155,120,310,54),Color("152e30e8"),16)
		_text(cast_label,Vector2(buff_panel.get_center().x,147),298,26,GOLD)
		for direction in [-1,1]:
			draw_line(Vector2(buff_panel.get_center().x+direction*55,171),Vector2(buff_panel.get_center().x+direction*(55+105*time/impact),171),GOLD,2,true)
	if result != "": _draw_result()
	draw_style_box(_result_box,Rect2(16,616,1248,94))
	if result.is_empty():
		_text(title,Vector2(440,645),804,22,GOLD if ultimate else WHITE)
		if playing and length > 0.0:
			_bar(Vector2(48, 692), 780, 3, clampf(time / length, 0, 1), GOLD if ultimate else MINT)
	else:
		_text("我方出手  %d     ·     敌方出手  %d" % [counts.ally, counts.enemy],Vector2(460,645),804,21,WHITE)
	var line := summary
	if time < impact:
		var names := PackedStringArray()
		for id in (recipients if effect == "support" else targets): names.append(_name_of(id))
		line = "受控，无法行动" if skipped else ("目标   " + "、".join(names)) if not names.is_empty() else "准备释放气势技" if ultimate else "行动中"
	if transforms.size() > 0 and time > impact+0.65:
		var e: Dictionary = transforms.values()[0]
		line = "%s  ·  通灵%s   消耗 %d 魂   剩余 %d 魂%s" % [e.actor_name,"复生" if e.revived else "变身",e.souls_spent,e.souls_after,"   立即行动" if e.immediate_granted else ""]
	if "\n" in line:
		_text(line.get_slice("\n",0),Vector2(440,665),804,16,MINT)
		_text(line.get_slice("\n",1),Vector2(440,683),804,16,MINT)
	else:
		_text(line,Vector2(440,678),804,16,MINT)
	if buff_names != "":
		var frame := Rect2(buff_panel.get_center() - marks.size * 0.5 - Vector2(4,1),marks.size + Vector2(8,2))
		_panel(frame,Color("152e30ed"),12)
	if paused and pause_button.text == "继续": _text("已暂停",Vector2(640,144),170,19,GOLD)

func _draw_result() -> void:
	var eased := 1.0 - pow(1.0 - _reveal, 3)
	var center := Vector2(640, 350 + 26 * (1 - eased))
	var accent := GOLD if result == "胜利" else WHITE
	draw_rect(Rect2(0, 78, 1280, 538), Color(INK, 0.23 * eased))
	draw_style_box(_result_box, Rect2(center - Vector2(270, 93), Vector2(540, 186)))
	draw_texture_rect(Paper.Journal.scene(4 if result == "胜利" else 5), Rect2(center-Vector2(259,107),Vector2(196,196)),false)
	center.x += 90
	for side in [-1, 1]:
		var end := center + Vector2(side * (65 + 82 * eased), -14)
		draw_line(center + Vector2(side * 62, -14), end, accent, 1.0, true)
		draw_colored_polygon(PackedVector2Array([end + Vector2.UP * 5, end + Vector2.RIGHT * 4, end + Vector2.DOWN * 5, end + Vector2.LEFT * 4]), accent)
	_text(result, center - Vector2(0, 15), 220, 42, accent)
	if heart_lost:
		HEARTS.paint(self, center + Vector2(0, 31), hearts, 1.14, _reveal, hearts_spent)
		_text("失去 %d 颗心" % hearts_spent if hearts > 0 else "失去 %d 颗心  ·  爱心耗尽" % hearts_spent, center + Vector2(0, 63), 280, 17, RED)
	else:
		_text("第 %d 回合    ·    共 %d 次出手" % [round_id, counts.ally + counts.enemy], center + Vector2(0, 32), 340, 17, WHITE)

func _frame_unit(id: StringName) -> Dictionary:
	var elapsed := time-impact
	if elapsed < 0: return before[id]
	if transforms.has(id) and elapsed < 0.65:
		var intermediate: Dictionary = before[id].duplicate()
		intermediate.hp = transforms[id].hp_before
		return intermediate
	return after[id]

func _fighter(id: StringName, fade: float) -> void:
	var old: Dictionary = before[id]
	var next: Dictionary = after[id]
	var elapsed := time-impact
	var u: Dictionary = _frame_unit(id)
	var p := _pos(u)
	var left: bool = u.team == &"ally"
	var color := MINT if left else RED
	var direct := targets.has(id)
	var active := actor == id
	var focus := active or direct or recipients.has(id)
	var alpha := 1.0 if focus else 1.0-fade*0.87
	var reborn := transforms.has(id) and elapsed >= 0.65
	if old.hp <= 0 and next.hp <= 0 and old.threshold <= 0: return
	if u.hp <= 0: alpha *= 0.28 if old.threshold > 0 else 1.0-clampf(elapsed/0.48,0,1)
	var shift := Vector2.ZERO
	if active and not skipped:
		var step := sin(PI*clampf((elapsed+0.30)/0.62,0,1))
		shift = Vector2((45 if effect == "slash" else 14)*(1 if left else -1),-6)*step
	if direct and targets[id].hp_lost > 0 and elapsed > 0 and elapsed < 0.34:
		shift.x += sin(elapsed*54)*9*(1-elapsed/0.34)
	var feet := p+Vector2(0,57)
	draw_set_transform(origin+feet*view_scale,0,Vector2(1,0.25)*view_scale)
	draw_circle(Vector2.ZERO,64,Color(0,0.08,0.08,0.33*alpha))
	if active or u.spirit or reborn:
		draw_arc(Vector2.ZERO,69,0,TAU,64,GOLD if active else MINT,6,true)
	draw_set_transform(origin,0,Vector2.ONE*view_scale)
	var sprite := p+shift+Vector2(0,12)
	var radius := 56.0 if not active else 61.0
	draw_set_transform(origin+sprite*view_scale,0,Vector2(-1 if left else 1,1)*view_scale)
	draw_texture_rect(u.art,Rect2(-radius,-radius,2*radius,2*radius),false,Color(1,1,1,alpha))
	draw_set_transform(origin,0,Vector2.ONE*view_scale)
	if alpha > 0.24:
		draw_set_transform(origin+p*view_scale,0,Vector2.ONE*view_scale)
		_panel(Rect2(-73,-82,146,40),Color(0.04,0.14,0.16,alpha*0.9))
		_text("%s  %d" % [u.name,u.hp],Vector2(0,-71),142,14,Color(color,alpha))
		var fraction := clampf(elapsed/0.26,0,1)
		var hp := lerpf(old.hp,u.hp,fraction)
		if reborn: hp = lerpf(transforms[id].hp_before,u.hp,clampf((elapsed-0.65)/0.26,0,1))
		_bar(Vector2(-65,-60),130,7,hp/maxf(1,u.max_hp),Color(color,alpha))
		_bar(Vector2(-65,-50),130,4,float(u.energy)/maxf(1,u.cap),Color(GOLD,alpha))
		if u.status != "":
			var status: PackedStringArray = u.status.split("\n",false)
			_text(status[0].trim_prefix("[").trim_suffix("]")+(" +%d" % (status.size()-1) if status.size()>1 else ""),Vector2(0,73),180,14,Color(GOLD,alpha))
		draw_set_transform(origin,0,Vector2.ONE*view_scale)
	if elapsed < 0: return
	if direct and elapsed < 0.82:
		var hit: Dictionary = targets[id]
		var result: String = hit.resolution.outcome
		var amount := "-"+str(hit.hp_lost) if hit.hp_lost > 0 else "0" if result in ["NORMAL","CRITICAL"] else ""
		var tint := Color("ffcb66") if result == "NORMAL" else Color("ff7955") if result == "CRITICAL" else Color("99dcff")
		if result in ["BLOCK","IMMUNE"]:
			draw_arc(p,56,0,TAU,48,Color(tint,1-elapsed),4,true)
		_text(HIT.get(result,"")+" "+amount,p-Vector2(0,10+elapsed*44),196,32 if result=="CRITICAL" else 24,tint)
	if notes.has(id) and elapsed > 0.18:
		var note_index := mini(notes[id].size()-1,int((elapsed-0.18)*3.5))
		var note: String = notes[id][note_index]
		if note.begins_with("成装·") or note.begins_with("锻印·"):
			note = note.trim_prefix("成装·").trim_prefix("锻印·").replace("[","").replace("]","")
		_text(note,p+Vector2(0,37),192,15 if note.length() > 10 else 17,GOLD)
	if reborn and elapsed < 1.65:
		var t := elapsed-0.65
		for j in 3:
			draw_arc(p,30+t*58+j*8,t*6+j*2,t*6+j*2+PI,36,Color(GOLD,1-t),4,true)
		_text("通灵",p,140,29,GOLD)

func _draw_handoffs() -> void:
	var t := clampf((time-impact)/0.76,0,1)
	for event in _handoffs:
		if not before.has(event.owner) or not before.has(event.target): continue
		var start := _pos(before[event.owner])
		var finish := _pos(before[event.target])
		var rise := Vector2.ZERO if absf(start.y-finish.y) < 1 else Vector2(0,-24)
		var line := (finish-start).normalized()
		start += line*43
		finish -= line*43
		var middle := (start+finish)*0.5 + rise
		var tint := GOLD if event.phase == "command" else MINT
		var path := PackedVector2Array()
		for i in 19:
			var p := float(i)/18.0
			path.append(start.lerp(finish,p) + rise*sin(p*PI))
		draw_polyline(path,Color("163b38"),6,true)
		draw_polyline(path,tint,3,true)
		var pointer := start.lerp(finish,t) + rise*sin(t*PI)
		draw_circle(pointer,7,Color(tint,0.45))
		draw_circle(pointer,4,WHITE)
		draw_colored_polygon(PackedVector2Array([finish+line*8,finish-line.rotated(0.52)*9,finish-line.rotated(-0.52)*9]),tint)
		var message: String = event.mark + (" +%d气" % event.morale if event.morale else " · 满气")
		_panel(Rect2(middle-Vector2(51,37),Vector2(102,28)),Color("163b38f0"),9)
		_text(message,middle-Vector2(0,23),97,16,tint)

func _cast() -> void:
	var a := _pos(before[actor])
	var t := time-impact
	var tint := GOLD if ultimate else MINT
	if t < 0:
		var charge := time/impact
		draw_arc(a,62,-PI/2,-PI/2+charge*TAU,56,tint,4,true)
		if ultimate:
			for i in 14:
				draw_circle(a+Vector2.from_angle(i*TAU/14+time)*lerpf(100,30,charge),3,tint)
	var destinations := targets.keys()
	if effect == "support": destinations = recipients.keys()
	for id in destinations:
		if not before.has(id): continue
		var b := _pos(before[id])
		var travel := clampf(1+t/0.32,0,1)
		if t < 0 and travel > 0:
			var head := a.lerp(b,travel)
			if effect == "arrow":
				head.y -= 224*travel*(1-travel)
				var dir := (b-a+Vector2(0,224*(2*travel-1))).normalized()
				draw_line(head-dir*78,head,GOLD,3,true)
				draw_line(head-dir.rotated(0.48)*17,head,GOLD,4,true)
				draw_line(head-dir.rotated(-0.48)*17,head,GOLD,4,true)
			elif effect == "support":
				for i in 7:
					var f := maxf(0,travel-i*0.04)
					draw_circle(a.lerp(b,f)-Vector2(0,140*f*(1-f)),6-i*0.6,Color(MINT,1-i*0.12))
			elif effect == "orb":
				for i in 9:
					draw_circle(a.lerp(b,maxf(0,travel-i*0.025)),14-i,Color(tint,0.75-i*0.08))
				draw_circle(head,7,WHITE)
			elif effect == "slash":
				draw_line(a.lerp(b,maxf(0,travel-0.22)),head,Color(GOLD,0.8),4,true)
		if t < 0 or t > 0.4: continue
		if targets.has(id) and targets[id].resolution.outcome in [&"MISS",&"IMMUNE"]: continue
		var k := t/0.4
		var flash := Color(tint,1-k)
		if ultimate and effect == "orb":
			for i in 6:
				var v := Vector2.from_angle(TAU*i/6+k*0.45)
				draw_line(b+v*(36+k*22),b+v*(54+k*36),Color(MINT,1-k),5,true)
		if effect == "slash":
			if ultimate: draw_arc(b,60,PI-0.5-k*3,PI+2-k*3,32,flash,6,true)
			draw_arc(b,56,-2+k*3,0.5+k*3,32,flash,7,true)
		elif effect == "support":
			draw_line(b-Vector2(0,24),b+Vector2(0,24),flash,9)
			draw_line(b-Vector2(24,0),b+Vector2(24,0),flash,9)
		else:
			draw_arc(b,14+57*k,0,TAU,42,flash,4,true)
		for i in 10:
			var dir := Vector2.from_angle(i*TAU/10)
			draw_line(b+dir*48*k,b+dir*(48*k+14),flash,3,true)

func _get_tooltip(at_position: Vector2) -> String:
	var point := (at_position-origin)/view_scale
	if buff_names != "" and buff_panel.has_point(point): return buff_detail if time < impact else next_detail
	return ""

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouse: _pointer = event.position

func inspection_key() -> String:
	if journal.visible or view_scale <= 0: return ""
	var point := (_pointer-origin)/view_scale
	if buff_names != "" and buff_panel.has_point(point): return ""
	var frame := before if time < impact else after
	for id in frame:
		var u: Dictionary = _frame_unit(id)
		if u.hp <= 0 and u.threshold == 0: continue
		if _pos(u).distance_to(point) < 86:
			return String(id)
	return ""

func inspection_frame(id: StringName) -> Dictionary:
	return before[id] if time < impact or (transforms.has(id) and time - impact < 0.65) else after[id]

func _inspect_fighter() -> Dictionary:
	var id := StringName(inspection_key())
	if id == &"": return {}
	var u := _frame_unit(id)
	var data := GUIDE.unit_data(u.fighter, "%s  ·  %d 号位" % ["我方" if u.team == &"ally" else "敌方",u.slot],u.id,u)
	if u.team == &"enemy" and _encounter != null:
		data.caption = THREAT_INFO.fighter_caption(_encounter,u.slot,_guard_slot,u.revives)
	data.frame = inspection_frame(id)
	data.anchor = Rect2(global_position + origin + (_pos(u)-Vector2(76,70))*view_scale, Vector2(152,140)*view_scale)
	return data

