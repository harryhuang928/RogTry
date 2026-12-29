extends SceneTree
## Rendered UI fixture. Never used by the main game; captures the real shop/loadout controls.
const ADVENTURE := preload("res://scenes/run/adventure.tscn")

func _initialize() -> void:
	call_deferred(&"run")

func run() -> void:
	create_timer(30).timeout.connect(func() -> void: quit(1))
	for dimensions in [Vector2i(1280,720), Vector2i(1920,1080)]:
		root.size = dimensions
		root.content_scale_size = dimensions
		var ui := ADVENTURE.instantiate()
		root.add_child(ui)
		await process_frame
		ui.relic_view._choose(ui.flow, ui.flow.opening_relic_choices[0], ui.flow.run_id, ui.flow.visit_id)
		ui.flow.shop.owned = {0:{"grade":0,"tier":0,"route":""},1:{"grade":1,"tier":1,"route":"A"},2:{"grade":0,"tier":0,"route":""}}
		ui.flow.player_promotions = ui.flow.shop.owned.duplicate(true)
		ui.flow.shop.equipment_offers.assign(["C04","R07","G03"])
		ui.shop_view.sync()
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/equipment-shop-%d.png" % dimensions.x)
		# Equipment and recruitment now share the same viewport.
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/equipment-shop-items-%d.png" % dimensions.x)
		var inv: EquipmentInventory = ui.flow.shop.equipment
		for id in ["C04","R07","G03","T03"]:
			var uid := inv.acquire(id)
			if uid < 4: inv.move(uid,1,uid-1,ui.flow.shop.owned,inv.revision)
		inv.instances[3].layers = 2
		inv.instances[4].progress = 2
		ui.shop_view.sync()
		ui.shop_view._inspect_owned(1)
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/equipment-inline-%d.png" % dimensions.x)
		ui.free()
	print("EQUIPMENT_VISUAL_SMOKE: rendered shop, offers and inline equipment at 1280x720 and 1920x1080")
	quit(0)
