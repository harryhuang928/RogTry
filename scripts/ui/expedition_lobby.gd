extends Control
## The selection is local to this page. An adventure freezes its own copy on departure.
signal departed(level: int)

const P := preload("res://scripts/ui/paper_ui.gd")
const RULE := preload("res://scripts/run/challenge.gd")
const PROFILE := preload("res://scripts/run/adventure_progress.gd")
var _profile: PROFILE
var level := 0
var _heading: Label
var _rank: Label
var _stats: Label
var _unlocked: Label
var _best: Label
var _hint: Label
var _slider: HSlider
var _minus: Button
var _plus: Button
var _highest: Button
var _begin: Button
var _rules: VBoxContainer
var _rule_scroll: ScrollContainer
var _party: Control
var _page: PanelContainer


func _ready() -> void:
	name = "ExpeditionLobby"
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var sky := TextureRect.new()
	sky.texture = P.Journal.image("glade")
	sky.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sky.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	P.full(sky,self)
	var center := CenterContainer.new()
	P.full(center, self)
	var layout := HBoxContainer.new()
	layout.add_theme_constant_override("separation", 38)
	center.add_child(layout)
	_party = Control.new()
	_party.custom_minimum_size = Vector2(610,620)
	layout.add_child(_party)
	# Full figures use profession art and never change with equipped items.
	_figure(&"mage", Rect2(-36,185,300,314))
	_figure(&"ranger", Rect2(350,180,294,317))
	_figure(&"hero", Rect2(118,158,360,398))
	var nameplate := P.label(_party, "RogTry", 44, P.IVORY)
	nameplate.position = Vector2(68,62)
	nameplate.size = Vector2(460,94)
	P.Journal.title(nameplate, 46)
	_best = P.label(_party, "", 20, P.JADE)
	_best.position = Vector2(18,558)
	_best.size = Vector2(570,36)
	_best.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page = PanelContainer.new()
	_page.custom_minimum_size = Vector2(510,620)
	_page.add_theme_stylebox_override("panel",P.extra_style("reward_panel",36))
	layout.add_child(_page)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 9)
	_page.add_child(body)
	_heading = P.label(body, "选择挑战难度", 27, P.JADE)
	_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var select := _row(body)
	_minus = _button(select, "降低难度", "−", 62, func(): set_level(level - 1))
	_rank = P.label(select, "", 30, P.Journal.RUST)
	_rank.name = "SelectedRank"
	_rank.size_flags_horizontal = SIZE_EXPAND_FILL
	_rank.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rank.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_plus = _button(select, "提高难度", "＋", 62, func(): set_level(level + 1))
	_slider = HSlider.new()
	_slider.name = "DifficultySlider"
	_slider.custom_minimum_size.y = 28
	_slider.step = 1
	_slider.value_changed.connect(func(value: float): set_level(roundi(value)))
	for state in ["grabber","grabber_highlight","grabber_disabled"]:
		_slider.add_theme_icon_override(state, P.Journal.image("rank_pick"))
	for key in ["slider","grabber_area","grabber_area_highlight"]:
		var rail := StyleBoxFlat.new()
		rail.bg_color = Color("dac29b") if key == "slider" else P.JADE
		rail.set_content_margin_all(4)
		rail.set_corner_radius_all(4)
		_slider.add_theme_stylebox_override(key, rail)
	body.add_child(_slider)
	var limits := _row(body)
	_unlocked = P.label(limits,"",17,P.MUTED)
	_unlocked.size_flags_horizontal = SIZE_EXPAND_FILL
	_unlocked.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_highest = _button(limits,"选择最高已解锁难度","最高难度",130,func(): set_level(_profile.highest))
	_highest.custom_minimum_size.y = 38
	var slip := PanelContainer.new()
	slip.add_theme_stylebox_override("panel", P.Journal.skin("ink", 13))
	body.add_child(slip)
	_stats = P.label(slip,"",19,P.IVORY)
	_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rule_scroll = ScrollContainer.new()
	_rule_scroll.name = "ChallengeRules"
	_rule_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_rule_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_rule_scroll.follow_focus = true
	body.add_child(_rule_scroll)
	_rules = VBoxContainer.new()
	_rules.size_flags_horizontal = SIZE_EXPAND_FILL
	_rules.add_theme_constant_override("separation", 7)
	_rule_scroll.add_child(_rules)
	_hint = P.label(body,"",16,P.MUTED)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_begin = _button(body,"开始冒险","开始冒险",280, _depart)
	_begin.name = "StartAdventure"
	_begin.custom_minimum_size.y = 58
	P.Journal.action(_begin, "ember", 24)
	hide()


func _figure(role: StringName, bounds: Rect2) -> void:
	var figure := TextureRect.new()
	figure.position = bounds.position
	figure.size = bounds.size
	figure.texture = P.character(role)
	figure.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	figure.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	figure.mouse_filter = MOUSE_FILTER_IGNORE
	_party.add_child(figure)


func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	parent.add_child(row)
	return row


func _button(parent: Control, caption: String, copy: String, pixels: int, callback: Callable) -> Button:
	var button := Button.new()
	button.name = caption
	button.text = copy
	button.accessibility_name = caption
	button.tooltip_text = caption
	button.custom_minimum_size = Vector2(pixels, 46)
	P.Journal.action(button, "jade", 19)
	parent.add_child(button)
	P.Motion.button(button)
	button.pressed.connect(callback)
	return button


func present(profile: PROFILE) -> void:
	_profile = profile
	_slider.max_value = maxi(1, profile.highest)
	_slider.editable = profile.highest > 0
	_slider.accessibility_name = "难度，已开放 0 至 %d 级" % profile.highest
	_slider.tooltip_text = "拖动选择难度" if profile.highest > 0 else "首次通关后解锁更高难度"
	_best.text = "三幕远征    ·    三颗心，一次旅途" if profile.best_clear < 0 else "最高通关    ·    " + RULE.label(profile.best_clear)
	set_level(profile.selected)
	show()
	P.Motion.enter(_page, Vector2(28, 0))
	P.Motion.enter(_party, Vector2(-18, 0))
	_begin.grab_focus()


func set_level(requested: int) -> void:
	level = clampi(requested, 0, _profile.highest)
	_slider.set_value_no_signal(level)
	_minus.disabled = level == 0
	_plus.disabled = level == _profile.highest
	_highest.disabled = _plus.disabled
	_rank.text = RULE.label(level)
	_stats.text = "敌方  ·  " + RULE.stats(level)
	_unlocked.text = "已开放  0 ～ %d 级" % _profile.highest if _profile.highest else "已开放标准难度"
	_hint.text = "三幕通关后，当前等级加剩余爱心数即为可解锁等级。"
	if _profile.highest == RULE.MAX_LEVEL: _hint.text = "全部难度已开放，回选不会降低已解锁上限。"
	if _profile.save_error: _hint.text = "进度暂未写入磁盘，请检查存储空间。"
	for child in _rules.get_children():
		_rules.remove_child(child)
		child.queue_free()
	var tier := mini(floori(level / 10.0), RULE.STEPS.size())
	if tier == 0:
		_note("旅途规则", "三幕共用 3 颗心。战败或平局失去 1 颗，仍有爱心就能调整队伍，重新挑战。", P.JADE)
	if level >= 10:
		var rank_text := "B、A、S" if level >= 65 else "B、A" if level >= 35 else "B"
		_note("敌阵变化", "第一幕宝箱后可遇到 %s 阶敌人。首领战起留意敌方通灵师。" % rank_text, P.JADE)
	for i in range(tier - 1, -1, -1):
		_note("%02d  ·  %s" % [(i+1)*10,RULE.STEPS[i][0]], RULE.STEPS[i][1], P.Journal.RUST if i == tier-1 else P.JADE)
	if tier < RULE.STEPS.size():
		_note("下一档  ·  %d 级  %s" % [(tier+1)*10,RULE.STEPS[tier][0]], RULE.STEPS[tier][1], P.MUTED)
	else:
		_note("难度上限  ·  100 级", "只提升敌方属性，沿用全部九档规则。", P.MUTED)
	_rule_scroll.scroll_vertical = 0


func _note(caption: String, description: String, ink: Color) -> void:
	P.label(_rules, caption, 19, ink)
	var copy := P.label(_rules, description, 17, P.INK)
	copy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	copy.add_theme_constant_override("line_spacing", 3)


func _depart() -> void:
	if not visible or not _profile.select(level): return
	hide()
	departed.emit(level)
