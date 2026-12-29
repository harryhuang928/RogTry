extends SceneTree

const Paper := preload("res://scripts/ui/paper_ui.gd")
const Slot := preload("res://scenes/battle/battle_slot.tscn")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var catalog := EquipmentDefinition.load_catalog()
	var slot := Slot.instantiate()
	root.add_child(slot)
	var failures := 0
	for id in catalog:
		var badge := Paper.equipment_badge(catalog[id])
		var icon := badge.get_child(0) as TextureRect
		slot.set_equipment([{"definition": id}], catalog)
		if icon == null or icon.texture == null or icon.texture.resource_path != Paper.DIR + "item_" + id + ".png" or slot._items[0].icon != icon.texture:
			push_error("Missing or mismatched equipment icon " + id)
			failures += 1
		badge.free()
	slot.free()
	print("Equipment icons: %d checked, %d failed" % [catalog.size(), failures])
	quit(1 if catalog.is_empty() or failures else 0)
