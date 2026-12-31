extends "res://tests/run_other_paper_ui_tests.gd"
## Mixed grades for rendering and input coverage only. No change to campaign availability.
const QUALITY := preload("res://scripts/ui/quality_frame.gd")

func run() -> void:
	visual = "--visual" in OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	root.gui_embed_subwindows = true
	create_timer(90).timeout.connect(func(): push_error("Quality UI timeout"); quit(1))
	for width in [1280,1920]:
		root.size = Vector2i(width,width*9/16)
		root.content_scale_size = root.size
		var ui = SCENE.instantiate()
		ui.campaign_enabled = false
		ui.act = ACT.duplicate()
		root.add_child(ui)
		ui.start_new_run("paper-pages-20261225")
		await settle()
		var flow: RunFlowState = ui.flow
		for i in 3:
			var card := ui.relic_view._items.get_child(i) as Control
			check(card.get_meta(QUALITY.KEY) == [1,2,1][i], "Opening card uses catalog quality")
		await click(ui.relic_view.find_child("Choose_war_banner",true,false))
		var shop := flow.shop
		var view: RecruitmentShopView = ui.shop_view
		shop.unlock_offer_grade(2)
		shop.gold = 125
		shop.offers.clear()
		for pair in [[6,0],[7,1],[2,2],[9,1],[12,2]]:
			for card in shop.stock:
				if card.index == pair[0] and card.grade == pair[1]:
					shop.offers.append(card.duplicate(true))
					break
		for i in 5:
			var owner: int = [0,1,2,4,5][i]
			var grade: int = [0,1,2,3,1][i]
			shop.owned[owner] = {"grade":grade,"tier":mini(grade,2),"route":"" if grade == 0 else "A"}
		flow.player_promotions = shop.owned.duplicate(true)
		flow.player_layout = {2:0,4:1,5:2,6:4,8:5}
		shop.equipment_offers.assign(["C01","R07","E01"])
		for i in 3:
			var uid := shop.equipment.acquire(shop.equipment_offers[i])
			shop.equipment.move(uid,4,i,shop.owned,shop.equipment.revision)
		view.sync()
		await settle()
		check(view._cards.get_child(2).get_meta(QUALITY.KEY) == 2 and shop.quote(2).target_grade == 3, "A-grade purchase remains distinct from resulting S grade")
		var gold := shop.gold
		var unit_lock := view.find_child("Lock1",true,false) as Button
		check(unit_lock.text.is_empty() and unit_lock.icon == RecruitmentShopView.OPEN_LOCK and not unit_lock.button_pressed, "Open padlock starts unlocked")
		await click(unit_lock)
		await click(view.find_child("EquipmentLock2",true,false))
		unit_lock = view.find_child("Lock1",true,false)
		check(unit_lock.button_pressed and unit_lock.icon == RecruitmentShopView.CLOSED_LOCK and 1 in shop.locked, "Character lock and state agree")
		check(view.find_child("EquipmentLock2",true,false).button_pressed and 2 in shop.equipment_locked, "Equipment lock and state agree")
		check(shop.gold == gold and shop.transactions.is_empty(), "Locking cannot purchase")
		for i in 3:
			var icon := view._equipment_cards.get_child(i).find_child("EquipmentBadge",true,false)
			check(icon.get_meta(QUALITY.KEY) == mini(i,1), "Gear badge matches definition")
		view._inspect_owned(4)
		await capture("quality-market-%d" % width)
		ui.get_node("FieldGuide").dismiss()
		await click(unit_lock)
		await click(view.find_child("EquipmentLock2",true,false))
		check(shop.locked.is_empty() and shop.equipment_locked.is_empty(), "Rebuilt lock controls can unlock")
		check(not ui.has_node("Equipment") and view._team.get_child_count() == 5, "All owners available without secondary inventory")
		await click(view._cards.get_child(2).find_child("Buy2",true,false))
		check(shop.owned[2].grade == 3 and view._overlay.visible, "A plus A displays S promotion")
		await capture("quality-promotion-%d" % width)
		await click(view._overlay.find_child("PromotionBack",true,false))
		view.leave_shop()
		ui.select_node(flow.get_available_nodes()[0])
		ui.confirm_enter()
		await settle()
		var battle = ui.battle_view
		check(is_instance_valid(battle), "Preview battle is available")
		if is_instance_valid(battle):
			await capture("preparation-%d" % width)
			battle.formation_ui.open_editor()
			await capture("quality-formation-%d" % width)
			for slot in battle.placements:
				var owner: int = battle.placements[slot]
				var cell: Button = battle._cells[&"ally"][slot]
				check(cell.get_meta(QUALITY.KEY) == shop.owned[owner].grade, "Formation cell matches its owner")
				check(battle._roster_buttons[owner].get_meta(QUALITY.KEY) == shop.owned[owner].grade, "Bench frame matches field")
				if owner == 4:
					for i in 3: check(cell._items[i].get_meta(QUALITY.KEY) == mini(i,1), "Small equipment frames distinguish parts from completed items")
			var editor = battle.formation_ui
			var owner_cell: Button = battle._cells[&"ally"][6]
			await hover(owner_cell._items[0])
			var guide = ui.get_node("FieldGuide")
			check(guide.card.visible and guide.heading.text == shop.equipment.catalog["C01"].display_name, "Field gear hover reads the equipped instance")
			guide.dismiss()
			await click(owner_cell._items[0])
			check(not editor.equipment_popup.visible and editor.gear.selected >= 0, "Field gear selection stays inline")
			await click(battle._cells[&"ally"][2]._items[0])
			check(editor.gear.at(0,0) >= 0 and editor.gear.at(4,0) < 0, "Field gear moves directly between owners")
			for index in RunFlowState.STARTER_ROSTER.characters.size():
				if not shop.owned.has(index):
					shop.owned[index] = {"grade":0,"tier":0,"route":""}
					battle.available_roster.append(index)
			editor.refresh()
			var blank := InputEventMouseMotion.new()
			blank.position = Vector2(width/2.0,24)
			blank.global_position = blank.position
			root.push_input(blank,true)
			guide.dismiss()
			await capture("full-company-%d" % width)
			var bounds := Rect2(Vector2.ZERO,Vector2(root.size))
			for widget in [editor.gear_rail,editor.back_button,editor.done_button,editor.roster_panel]:
				check(bounds.encloses(widget.get_global_rect()), "No clipped control on full roster: "+str(widget.name))
			for card in battle._roster_buttons:
				check(editor.roster_scroll.get_global_rect().encloses(card.get_global_rect()), "Full party and its gear visible for "+str(card.name))
			battle.formation_ui._choose_pattern("左弧阵")
			await capture("empty-field-%d" % width)
			for cell in battle._cells[&"ally"].values():
				check(cell.get_meta(QUALITY.KEY) == -1, "Cleared cells lose their old quality")
		ui.queue_free()
		await settle()
	print("QUALITY_UI: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
