extends PanelContainer
const PAPER := preload("res://scripts/ui/paper_ui.gd")
## Only the mandatory chapter opening decision owns a full screen.

signal chosen
const CATALOG := preload("res://scripts/relics/relic_catalog.gd")
var _title: Label
var _hint: Label
var _wallet := Label.new()
var _offered_count := 3
var _hearts := preload("res://scripts/ui/run_hearts.gd").new()
var _items: GridContainer
var _body: VBoxContainer
var _scroll: ScrollContainer

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = PAPER.page_theme(theme)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var backdrop := TextureRect.new()
	backdrop.texture = PAPER.Journal.image("canvas")
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(backdrop)
	var center := CenterContainer.new()
	add_child(center)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 14)
	center.add_child(_body)
	var header := HBoxContainer.new()
	_body.add_child(header)
	_title = PAPER.label(header, "", 34, PAPER.IVORY)
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	_title.custom_minimum_size = Vector2(310,64)
	PAPER.Journal.title(_title,30)
	var corner := Control.new()
	corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(corner)
	corner.add_child(_hearts)
	_hearts.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_hearts.offset_left = -130
	_hearts.offset_right = -28
	_hearts.offset_top = 24
	_hearts.offset_bottom = 58
	var note := HBoxContainer.new()
	note.alignment = BoxContainer.ALIGNMENT_CENTER
	_body.add_child(note)
	_hint = PAPER.label(note, "", 17, Color("ffe3a9"))
	preload("res://scripts/ui/currency.gd").coin(note)
	note.add_child(_wallet)
	PAPER.Journal.heading(_wallet, 20, PAPER.IVORY)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size.x = 300
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_body.add_child(_scroll)
	_items = GridContainer.new()
	_items.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_items.add_theme_constant_override("h_separation", 22)
	_items.add_theme_constant_override("v_separation", 12)
	_scroll.add_child(_items)
	resized.connect(_fit)
	hide()

func _fit() -> void:
	if _scroll == null: return
	_body.custom_minimum_size.x = clampf(size.x - 218, 340, minf(1240.0, _offered_count * 378.0 + 35.0))
	_scroll.custom_minimum_size.y = clampf(size.y - 166, 240, 540)
	_items.columns = _offered_count if size.x >= 1040 else 1

func _offer(id: StringName, flow: RunFlowState, replacing: bool, held: bool) -> Button:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", PAPER.extra_style("offer_jade" if held else "offer_light", 25))
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.custom_minimum_size.y = clampf(size.y - 188, 458, 526)
	var grade := PAPER.Quality.tier(CATALOG.quality_of(id))
	PAPER.Quality.apply(panel, grade, PAPER.Quality.Kind.RELIC)
	panel.tooltip_text = CATALOG.display_name_of(id)
	_items.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	panel.add_child(column)
	var ink := PAPER.IVORY if held else PAPER.INK
	if held:
		PAPER.label(column, "当前持有", 16, Color("ffe19d")).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var emblem := preload("res://scripts/ui/relic_emblem.gd").new()
	emblem.relic = id
	emblem.accent = PAPER.Quality.LIGHTS[grade] if held else PAPER.Quality.EDGES[grade]
	emblem.custom_minimum_size.y = 160
	emblem.size_flags_vertical = SIZE_EXPAND_FILL
	column.add_child(emblem)
	PAPER.label(column, CATALOG.name_of(id), 26, ink).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var description := PAPER.label(column, CATALOG.description_of(id), 16, ink)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.add_theme_constant_override("line_spacing", 3)
	description.custom_minimum_size.y = 122
	var button := Button.new()
	button.name = "Choose_" + String(id)
	button.tooltip_text = CATALOG.display_name_of(id)
	button.accessibility_name = "选择" + CATALOG.display_name_of(id)
	button.text = ("保留这件" if held else "换为这件") if replacing else "选择这件"
	button.custom_minimum_size = Vector2(178, 46)
	button.size_flags_horizontal = SIZE_SHRINK_CENTER
	PAPER.Journal.action(button, "ember" if held else "jade", 19)
	column.add_child(button)
	PAPER.Motion.button(button)
	button.pressed.connect(_choose.bind(flow, id, flow.run_id, flow.visit_id))
	panel.mouse_entered.connect(emblem.highlight.bind(true))
	panel.mouse_exited.connect(emblem.highlight.bind(false))
	button.focus_entered.connect(emblem.highlight.bind(true))
	button.focus_exited.connect(emblem.highlight.bind(false))
	return button

func present(flow: RunFlowState) -> void:
	if flow.phase != &"choosing_relic": return
	var adding := flow.act_index > 0 and flow.difficulty >= 80
	var replacing := flow.act_index > 0 and not adding
	_offered_count = maxi(1,flow.opening_relic_choices.size())
	_hearts.sync(flow.hearts,flow.difficulty)
	_fit()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.text = "额外获得幕首遗物" if adding else "幕首遗物" if replacing else "幕首馈赠"
	_hint.text = "保留或更换幕首遗物，其他遗物不变" if replacing else "选择一件本局生效的遗物，携带军饷进入商店"
	if adding:
		var kept := PackedStringArray()
		for id in CATALOG.opening_ids():
			if id in flow.relic_ids: kept.append(CATALOG.name_of(id))
		_hint.text = "保留 " + "、".join(kept) + "，再取一件"
	_wallet.text = str(flow.shop.gold)
	for child in _items.get_children():
		_items.remove_child(child)
		child.queue_free()
	_scroll.scroll_vertical = 0
	var first_button: Button
	for id in flow.opening_relic_choices:
		var offer := _offer(id, flow, replacing, id in flow.relic_ids)
		if first_button == null: first_button = offer
	show()
	PAPER.Motion.enter(_title, Vector2(0, -12))
	PAPER.Motion.cascade(_items)
	if first_button != null: first_button.grab_focus()

func _choose(flow: RunFlowState, id: StringName, source_run_id: String, source_visit_id: int) -> void:
	if not flow.choose_opening_relic(id, source_run_id, source_visit_id): return
	hide()
	chosen.emit()
