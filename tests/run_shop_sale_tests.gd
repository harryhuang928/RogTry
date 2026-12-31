extends "res://tests/run_gear_gestures.gd"
## Use actual viewport inputs. A cancelled drag must leave both the bag and the wallet intact.
func _run() -> void:
	create_timer(40).timeout.connect(func():quit(2))
	root.gui_embed_subwindows = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for dims in [Vector2i(1280,720),Vector2i(1920,1080)]:
		root.size = dims
		root.content_scale_size = dims
		var ui = Scene.instantiate()
		root.add_child(ui)
		host = ui
		ui.start_new_run("retry-0")
		await _press("Choose_war_banner")
		var f: RunFlowState = ui.flow
		var shop: RecruitmentShopView = ui.shop_view
		for slot in f.shop.offers.size():
			if f.shop.quote(slot).get("kind")=="招募": _check(f.buy_character(slot,f.shop.revision,f.run_id),"Buy real card")
			if f.shop.owned.size() == 2: break
		var index: int = f.shop.owned.keys()[0]
		var bag := f.shop.equipment
		var uid := bag.acquire("C01")
		_check(f.move_equipment(uid,index,0,bag.revision,f.run_id),"Wear one item")
		f.formation_memory = {"十字阵":{2:index},"燕尾阵":{1:index}}
		shop.sync()
		await create_timer(0.45).timeout
		var face: Button
		for box in shop._team.get_children():
			if box.get_meta("party_owner",-1)==index: face = box.get_child(1)
		_check(face!=null and face.find_child("Sell*",true,false)==null,"Unobstructed portrait")
		var gold := f.shop.gold
		await _down(face)
		await _up()
		var guide = get_first_node_in_group("field_guides")
		_check(guide.pinned and guide.sale_button.is_visible_in_tree(),"Click reveals sale")
		_check(guide.sale_button.global_position.x>guide.card.get_global_rect().get_center().x,"Right side of card")
		guide.dismiss()
		for cancel in [true,false]:
			var start := await _down(face)
			await _motion(start+Vector2(0,-28))
			var destination := shop._store_area.get_global_rect().get_center()
			await _motion(destination)
			await _motion(destination+Vector2.ONE)
			_check(root.gui_is_dragging() and shop._sale_zone.visible,"Portrait starts drag")
			var anchor := root.find_child("DragCenter",true,false) as Control
			if anchor != null:
				var ghost := anchor.get_child(0) as Control
				_check(ghost.get_rect().get_center().length()<1,"Ghost centered on pointer")
			_check(shop._sale_zone.get_global_rect().has_point(destination),"Entire market accepts a sale")
			await _capture("sale-drag")
			await _up()
			_check(shop._sale_dialog.visible and not shop._sale_zone.visible,"Release opens confirmation")
			_check(f.shop.gold==gold and f.shop.owned.has(index),"No payment before confirmation")
			if not shop._sale_dialog.visible: break
			if cancel:
				shop._sale_dialog.get_cancel_button().pressed.emit()
				await _settle()
				_check(f.shop.gold==gold and bag.instances[uid].owner==index,"Cancel preserves inventory")
			else:
				shop._sale_dialog.get_ok_button().pressed.emit()
				await _settle()
				_check(f.shop.gold==gold+10 and not f.shop.owned.has(index) and bag.instances[uid].owner==-1,"One sale, one refund")
				_check(f.formation_memory.values().all(func(layout):return index not in layout.values()),"All formations forget the sold hero")
		ui.queue_free()
		await _settle()
	print("SALE_GESTURES ",checks," checks, ",errors," failures")
	quit(int(errors>0))
