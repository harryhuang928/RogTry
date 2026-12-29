extends "res://tests/run_other_paper_ui_tests.gd"
## Real pointer events. The full relic bag and mixed promotions are display fixtures.
const CATALOG := preload("res://scripts/relics/relic_catalog.gd")

func mouse(point: Vector2, button: MouseButton, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = point
	e.global_position = point
	e.button_index = button
	e.pressed = pressed
	e.button_mask = (1 << (button - 1)) if pressed else 0
	root.push_input(e,true)

func escape() -> void:
	for down in [true,false]:
		var e := InputEventKey.new()
		e.keycode = KEY_ESCAPE
		e.pressed = down
		root.push_input(e,true)
	await settle()

func hover_word(guide) -> bool:
	# A hidden native window has no OS cursor. SubViewport tracks the injected
	# cursor used by RichTextLabel for link hit testing, including text wrapping.
	var view := SubViewport.new()
	view.size = root.size
	root.add_child(view)
	var parent: Node = guide.get_parent()
	guide.reparent(view)
	view.notify_mouse_entered()
	await settle()
	var changed := scan_links(guide,view)
	guide.reparent(parent)
	view.queue_free()
	return changed

func scan_links(guide,view: SubViewport) -> bool:
	var old: String = guide.note.text
	var rect: Rect2 = guide.body.get_global_rect()
	for y in range(6, int(rect.size.y), 12):
		for x in range(6, int(rect.size.x) - 15, 12):
			var move := InputEventMouseMotion.new()
			move.relative = Vector2(12,0)
			move.position = rect.position + Vector2(x,y)
			move.global_position = move.position
			view.push_input(move,true)
			if old != guide.note.text:
				return guide.note.text.get_slice("    ",1) in guide._terms.values()
	return false

func check_skills() -> void:
	const SHEET := preload("res://scripts/ui/skill_sheet.gd")
	for def in RunFlowState.STARTER_ROSTER.characters:
		for route in [&"A",&"B"]:
			var unit := RunUnit.create(def, &"preview")
			for tier in 3:
				if tier > 0: unit.promote(route)
				var sheet := SHEET.build(unit)
				check("普攻" in sheet.preview and "大招" in sheet.preview and "[url=" not in SHEET.full(unit), "Basic skills and inline glossary for " + unit.display_name)
				for key in sheet.terms:
					check(("[url=" + key + "]") in sheet.body, "Only visible terms have explanations")
				if sheet.medium:
					check("通灵普攻" in sheet.body and "通灵普攻" not in sheet.preview and "通灵普攻" in SHEET.build(unit,true).preview, "Current form first")

func check_row(strip: HBoxContainer, header: Control, below: Control, screen: String) -> void:
	var area := strip.get_global_rect()
	check(strip.is_visible_in_tree() and strip.get_child_count() == 12, screen + " shows all owned relics")
	check(area.position.y >= header.get_global_rect().end.y and absf(area.position.x - header.global_position.x) < 1.5, screen + " aligns relics below the title on the left")
	check(area.end.y <= below.global_position.y and root.get_visible_rect().encloses(area), screen + " keeps content clear")
	for icon: Button in strip.get_children():
		check(icon.size.x >= 34 and icon.global_position.y == area.position.y and area.encloses(icon.get_global_rect()), screen + " icons stay on one line at full size")


func run() -> void:
	check_skills()
	root.gui_embed_subwindows = true
	visual = "--visual" in OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	create_timer(80).timeout.connect(func(): push_error("Hover test timeout"); quit(1))
	for width in [1280,1920]:
		root.size = Vector2i(width,width*9/16)
		root.content_scale_size = root.size
		var bounds := Rect2(Vector2.ZERO,Vector2(root.size))
		var ui = SCENE.instantiate()
		ui.campaign_enabled = false
		ui.act = ACT.duplicate()
		root.add_child(ui)
		ui.start_new_run("paper-pages-20261225")
		await settle()
		await click(ui.relic_view.find_child("Choose_war_banner",true,false))
		var guide = ui.get_node("FieldGuide")
		var flow: RunFlowState = ui.flow
		var shop := flow.shop
		var view: RecruitmentShopView = ui.shop_view
		flow.relic_ids.append_array(CATALOG.run_ids())
		for id in [9,16,2]:
			shop.owned[id] = {"grade":2,"tier":2,"route":"A"}
		flow.player_promotions = shop.owned.duplicate(true)
		flow.player_layout = {2:9,4:16,5:2}
		view.sync()
		await settle()
		var strip := view._relics
		check_row(strip, view._heading.get_parent(), view._cards, "Shop")
		check(bounds.encloses(view._leave.get_global_rect()), "Shop actions fit")
		await capture("relics-shop-%d" % width)
		var relic: Button = strip.get_child(9)
		await hover(relic)
		check(guide.card.visible and guide.heading.text == CATALOG.name_of(flow.relic_ids[9]) and not guide.pinned, "Relic under pointer")
		await capture("hover-relic-%d" % width)
		var point := relic.get_global_rect().get_center()
		mouse(point,MOUSE_BUTTON_LEFT,true)
		await create_timer(0.56).timeout
		mouse(point,MOUSE_BUTTON_LEFT,false)
		await settle()
		check(guide.pinned and not ui.relic_view.visible, "Holding inspects without opening inventory on release")
		await escape()
		check(not guide.card.visible, "Escape dismisses without leaving shop")
		await click(relic)
		check(guide.pinned and guide.source == relic and not ui.relic_view.visible, "Short click pins in place")
		await escape()
		await settle()
		var gold := shop.gold
		await hover(view._buttons[1])
		check(guide.card.visible and "普攻" in guide.body.get_parsed_text() and "大招" in guide.body.get_parsed_text(), "Recruit skills before purchase")
		await capture("hover-recruit-%d" % width)
		var face: Button = view._team.get_child(1).get_child(1)
		await hover(face)
		point = face.get_global_rect().get_center()
		mouse(point,MOUSE_BUTTON_RIGHT,true)
		mouse(point,MOUSE_BUTTON_RIGHT,false)
		await settle()
		check(guide.pinned and bounds.encloses(guide.card.get_global_rect()) and guide._terms.size() > 0, "Promoted skills can be pinned on screen")
		check(guide._terms.size() > 1 and await hover_word(guide), "Pointer over a linked word changes the explanation")
		await capture("hover-skills-%d" % width)
		check(shop.gold == gold and shop.transactions.is_empty(), "Inspection never purchases")
		await escape()
		await click(view._leave)
		check_row(ui._relic_button, ui.get_node("MapLayout/Layout/Header"), ui._map_scroll, "Map")
		check(not ui._relic_button.get_global_rect().intersects(ui.get_node("%ProgressLabel").get_global_rect()), "Progress clear of relics")
		await capture("relics-map-%d" % width)
		await hover(ui._relic_button.get_child(0))
		check(guide.card.visible and guide.heading.text == CATALOG.name_of(&"war_banner"), "Map hover")
		await capture("hover-map-%d" % width)
		ui.select_node(flow.get_available_nodes()[0])
		ui.confirm_enter()
		await settle()
		var battle = ui.battle_view
		var lineup: HBoxContainer = battle.get_node("Margin/Layout/RelicStrip")
		check_row(lineup, battle.get_node("Margin/Layout/Header"), battle.get_node("Margin/Layout/Boards"), "Preparation")
		check(bounds.encloses(battle._start_button.get_global_rect()), "Start remains visible")
		await capture("relics-prep-%d" % width)
		var enemy: Control = battle._cells[&"enemy"][battle.enemy_placements.keys()[0]]
		await hover(enemy)
		check(guide.card.visible and guide.source == enemy, "Enemy skill on matchup")
		await capture("hover-enemy-%d" % width)
		battle.formation_ui.open_editor()
		await settle()
		check_row(lineup, battle.get_node("Margin/Layout/Header"), battle.get_node("Margin/Layout/Boards"), "Editor")
		check(bounds.encloses(battle.formation_ui.done_button.get_global_rect()), "Done remains visible")
		await capture("relics-editor-%d" % width)
		await hover(battle._roster_buttons[9])
		check(guide.card.visible and "普攻" in guide.body.get_parsed_text(), "Bench hover")
		battle.formation_ui.finish_editing()
		battle.start_battle()
		await settle()
		var stage = battle.stage
		stage.toggle_pause()
		var status_end: float = stage.origin.y + (35 + 6) * stage.view_scale
		var relic_bounds: Rect2 = stage.relic_strip.get_global_rect()
		check(stage.relic_strip.get_child_count() == 12 and relic_bounds.position.y >= status_end and relic_bounds.end.y <= stage.origin.y + 70 * stage.view_scale, "Relics fit between team status and lower trim")
		await capture("relics-battle-%d" % width)
		var fighter: Dictionary = stage.after.values()[0]
		var motion := InputEventMouseMotion.new()
		motion.position = stage.global_position + stage.origin + stage._pos(fighter)*stage.view_scale
		motion.global_position = motion.position
		root.push_input(motion,true)
		await create_timer(0.36).timeout
		check(guide.card.visible and guide.source == stage and guide.heading.text == fighter.name, "Live fighter hover")
		await capture("hover-battle-%d" % width)
		mouse(motion.position,MOUSE_BUTTON_RIGHT,true)
		mouse(motion.position,MOUSE_BUTTON_RIGHT,false)
		await settle()
		check(guide.pinned and "积魂" in guide.body.get_parsed_text() and "通灵大招" in guide.body.get_parsed_text(), "Pinned medium shows both forms")
		if guide.body.get_v_scroll_bar().visible:
			var inside: Vector2 = guide.body.get_global_rect().get_center()
			mouse(inside,MOUSE_BUTTON_WHEEL_DOWN,true)
			mouse(inside,MOUSE_BUTTON_WHEEL_DOWN,false)
			await settle()
			check(guide.body.get_v_scroll_bar().value > 0, "Pinned panel scrolls")
		await escape()
		await hover(stage.relic_strip.get_child(1))
		check(guide.card.visible and guide.heading.text == CATALOG.name_of(flow.relic_ids[1]), "Battle relic hover")
		ui.queue_free()
		await settle()
	print("HOVER_GUIDE: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)
