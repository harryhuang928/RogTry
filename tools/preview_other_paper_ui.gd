extends SceneTree
## Resource-only preview. Does not open or change a run/save.
const OUT := "res://art/ui/paper/other-screens-v1/"
var stage: Control
var font := SystemFont.new()

func _initialize() -> void:
	call_deferred("_preview")

func _preview() -> void:
	root.size = Vector2i(1280, 960)
	root.content_scale_size = Vector2i(1280, 960)
	font.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC"])
	stage = Control.new()
	root.add_child(stage)
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var background := ColorRect.new()
	background.color = Color("879b99")
	background.size = Vector2(1280, 960)
	stage.add_child(background)
	_label("轻纸艺 UI · 其他界面切图", Vector2(32, 18), 29)
	_label("切片资源台 · 正式页面截图见 runtime 文件", Vector2(32, 57), 17)
	var keys := ["monster", "elite", "boss", "treasure", "shop", "unknown", "ancient", "rest"]
	var titles := ["普通战斗", "精英", "首领", "宝箱", "商店", "未知事件", "古代节点", "休憩"]
	for i in keys.size():
		var x := 48 + i * 152
		_image("map_" + keys[i], Vector2(x, 112), Vector2(64, 64))
		_label(titles[i], Vector2(x - 5, 182), 17)
	var contrast := ColorRect.new()
	contrast.color = Color("303936")
	contrast.position = Vector2(32, 222)
	contrast.size = Vector2(1216, 82)
	stage.add_child(contrast)
	for i in keys.size():
		_image("map_" + keys[i], Vector2(56 + i * 152, 239), Vector2(48, 48))
	_label("商店／遗物卡片 · 九宫格", Vector2(32, 326), 21)
	_label("奖励／事件弹窗 · 九宫格", Vector2(610, 326), 21)
	_panel("offer_light", Vector2(32, 370), Vector2(240, 280))
	_panel("offer_jade", Vector2(302, 370), Vector2(240, 280))
	_panel("reward_panel", Vector2(610, 370), Vector2(638, 280))
	_label("普通／稀有／史诗装备槽", Vector2(32, 679), 21)
	_label("事件选项条 · 宽度拉伸示例", Vector2(610, 679), 21)
	for i in 3:
		_image(["inventory_common", "inventory_rare", "inventory_epic"][i], Vector2(32 + i * 164, 724), Vector2(96, 96))
		_label(["普通", "稀有", "史诗"][i], Vector2(60 + i * 164, 830), 17)
	_panel("choice_strip", Vector2(610, 724), Vector2(638, 64))
	_panel("choice_strip", Vector2(610, 806), Vector2(320, 64))
	_label("8 类节点  ·  7 类底板  ·  PNG 透明边角  ·  保留现有按钮和角色素材", Vector2(32, 909), 18)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var shot := root.get_texture().get_image()
	var result := shot.save_png(ProjectSettings.globalize_path(OUT + "preview.png"))
	print("OTHER_UI_PREVIEW: %sx%s, saved=%s" % [shot.get_width(), shot.get_height(), result == OK])
	quit(0 if result == OK else 1)

func _image(key: String, at: Vector2, dimensions: Vector2) -> void:
	var rect := TextureRect.new()
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.texture = load(OUT + key + ".png")
	assert(rect.texture != null)
	rect.position = at
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.size = dimensions
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	stage.add_child(rect)
	rect.set_deferred("size", dimensions)

func _panel(key: String, at: Vector2, dimensions: Vector2) -> void:
	var panel := Panel.new()
	var style := load(OUT + key + ".tres") as StyleBoxTexture
	assert(style != null and style.texture != null)
	panel.add_theme_stylebox_override("panel", style)
	panel.position = at
	panel.size = dimensions
	stage.add_child(panel)

func _label(value: String, at: Vector2, font_size: int) -> void:
	var label := Label.new()
	label.text = value
	label.position = at
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("203b32"))
	stage.add_child(label)
