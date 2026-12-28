extends SceneTree
## Isolated first-node fixture: real UI/purchases; not a natural chapter traversal.
const SECOND := preload("res://scripts/run/second_act_content.gd")
const THIRD := preload("res://scripts/run/third_act_content.gd")
const SCENE := preload("res://scenes/run/adventure.tscn")
const INFO := preload("res://scripts/run/public_threat_info.gd")
const OUT := "res://.godot/ordinary-expansion-20261217/ui/"
const IDS: Array[StringName] = [&"second_crossbow_patrol", &"second_shock_patrol", &"third_armor_scout", &"third_famine_column"]
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(label)

func settle() -> void:
	for frame in range(4): await process_frame

func run() -> void:
	await process_frame
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	create_timer(90).timeout.connect(func() -> void: push_error("Ordinary UI timed out"); quit(1))
	for id in IDS:
		if await fixture(id) != true: check(false, "Fixture completes: " + String(id))
	print("ORDINARY_EXPANSION_UI_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func capture(label: String) -> void:
	if "--visual" not in OS.get_cmdline_user_args(): return
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(OUT + label + ".png") == OK, "Capture " + label)

func snapshot(flow: RunFlowState, enemy: EncounterDefinition) -> Dictionary:
	return {"gold": flow.shop.gold, "offers": flow.shop.offers.duplicate(true), "stock": flow.shop.stock.duplicate(true),
		"owned": flow.shop.owned.duplicate(true), "visit": flow.visit_id, "node": flow.current_node_id,
		"unknown_rng": flow._unknown_rng.state, "events_rng": flow._events_rng.state, "buffs": enemy.battle_buffs.duplicate()}

func fixture(id: StringName) -> bool:
	var act: ActDefinition = SECOND.create_act() if String(id).begins_with("second_") else THIRD.create_act()
	check(act.regular_encounters.size() == 8 and act.weak_encounters.size() == 8, "Eight ordinary candidates per chapter")
	var matches := act.regular_encounters.filter(func(e: EncounterDefinition): return e.id == id)
	check(matches.size() == 1 and act.weak_encounters.any(func(e: EncounterDefinition): return e.id == id), "New encounter belongs to both official ordinary sources")
	if matches.size() != 1: return false
	var source: EncounterDefinition = matches[0]
	var ui = SCENE.instantiate()
	ui.campaign_enabled = false
	ui.act = act
	root.add_child(ui)
	ui.start_new_run("ordinary-preview-" + String(id))
	var flow: RunFlowState = ui.flow
	check(flow.choose_opening_relic(&"war_banner", flow.run_id), "Select opening relic")
	ui.relic_view.hide()
	# Bind only the reachable first node for deterministic isolated UI coverage.
	var entry := flow.inspect_node(flow.current_node_id)
	var target := flow.inspect_node(entry.children[0])
	check(target.map_type == &"monster" and target.row == 1, "Use an actual reachable first ordinary node")
	target.encounter = act.scaled_encounter(source, target.row, &"monster")
	var enemy := target.encounter
	check(enemy.battle_buffs.is_empty(), "Ordinary node has no elite buffs")
	check(is_equal_approx(enemy.hp_multiplier, act.enemy_hp_start + (target.row - 1) * act.enemy_hp_per_row), "Ordinary chapter scale applied once")
	ui._sync()
	var before := snapshot(flow, enemy)
	ui.shop_view.threat_requested.emit()
	await settle()
	check(ui.threat_view.visible and flow.phase == &"shopping", "Consumption preview opens before spending")
	var target_index: int = ui.threat_view._node_ids.find(target.id)
	check(target_index >= 0, "Preview lists the reachable ordinary node")
	if target_index >= 0: ui.threat_view._select(target_index)
	check(ui.threat_view._detail.text.contains(INFO.escape(source.description)), "Shop explains exact ordinary mechanism")
	check(snapshot(flow, enemy) == before, "Consumption preview leaves assets and RNG unchanged")
	ui.threat_view.dismiss()
	var bought := false
	for slot in range(flow.shop.offers.size()):
		var quote := flow.shop.quote(slot)
		if not quote.is_empty() and int(quote.price) <= flow.shop.gold:
			bought = flow.buy_character(slot, flow.shop.revision, flow.run_id, &"A" if quote.needs_route else &"")
			if bought: break
	check(bought, "Recruit through real opening offers")
	if not bought:
		ui.queue_free()
		await process_frame
		return false
	ui.shop_view.leave_shop()
	await settle()
	check(flow.phase == &"choosing", "Real shop proceeds to map")
	ui.select_node(target.id)
	before = snapshot(flow, enemy)
	ui.map_ui.show_details()
	await settle()
	check(ui.map_ui.detail_popup.visible and ui.get_node("%DetailText").text.contains(INFO.escape(source.description)), "Map details retain ordinary counterplay")
	check(snapshot(flow, enemy) == before, "Map details are read-only")
	var bounds := Rect2(Vector2.ZERO, Vector2(root.size))
	check(bounds.encloses(Rect2(Vector2(ui.map_ui.detail_popup.position), Vector2(ui.map_ui.detail_popup.size))), "Map popup fits viewport")
	await capture(String(id) + "-map")
	ui.map_ui._enter_from_details()
	await settle()
	check(flow.phase == &"preparing_battle" and ui.battle_view != null, "Detail entry opens real formation")
	var battle = ui.battle_view
	if battle == null:
		ui.queue_free()
		await process_frame
		return false
	check(battle.encounter == enemy and battle.encounter.battle_buffs.is_empty(), "Formation keeps exact ordinary encounter")
	before = snapshot(flow, enemy)
	battle.formation_ui.enemy_button.pressed.emit()
	await settle()
	check(battle.formation_ui.enemy_popup.visible and battle.formation_ui.enemy_body.text.contains(source.description), "Pre-battle scouting shows ordinary mechanism")
	check(bounds.encloses(Rect2(Vector2(battle.formation_ui.enemy_popup.position), Vector2(battle.formation_ui.enemy_popup.size))), "Scout popup fits viewport")
	check(snapshot(flow, enemy) == before, "Scouting does not consume assets or reroll state")
	await capture(String(id) + "-formation")
	battle.formation_ui.enemy_popup.hide()
	var owner: int = flow.player_layout.values()[0]
	var data := {"kind": &"formation_character", "owner": battle.get_instance_id(), "index": owner}
	check(battle.formation_ui._can_slot_drop(Vector2.ZERO, data, 8), "Owned recruit accepts formation drop")
	battle.formation_ui._slot_drop(Vector2.ZERO, data, 8)
	check(battle.placements.get(8, -1) == owner and snapshot(flow, enemy) == before, "Drop adjusts placement without changing encounter or assets")
	ui.queue_free()
	await settle()
	return true
