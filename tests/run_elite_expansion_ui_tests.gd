extends SceneTree
## Isolated generated-map previews, not a naturally traversed campaign.
const SECOND := preload("res://scripts/run/second_act_content.gd")
const THIRD := preload("res://scripts/run/third_act_content.gd")
const SCENE := preload("res://scenes/run/adventure.tscn")
const INFO := preload("res://scripts/run/public_threat_info.gd")
const OUT := "res://.godot/elite-expansion-20261214/ui/"
const IDS: Array[StringName] = [&"second_shield_command", &"second_stun_sentries", &"third_armor_hunt", &"third_famine_ritual"]
var checks := 0
var failures := 0
var visual := false

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(label)

func run() -> void:
	await process_frame
	root.size = Vector2i(1280, 720)
	visual = "--visual" in OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	create_timer(90).timeout.connect(func() -> void: push_error("Elite UI timed out"); quit(1))
	for id in IDS:
		if await fixture(id) != true: check(false, "Fixture completes: " + String(id))
	print("ELITE_EXPANSION_UI_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func capture(ui: Control, filename: String) -> void:
	if not visual: return
	await process_frame
	await RenderingServer.frame_post_draw
	check(ui.get_viewport().get_texture().get_image().save_png(OUT + filename + ".png") == OK, "Capture " + filename)

func snapshot(flow: RunFlowState, enemy: EncounterDefinition) -> Dictionary:
	return {"gold": flow.shop.gold, "offers": flow.shop.offers.duplicate(true), "stock": flow.shop.stock.duplicate(true),
		"visit": flow.visit_id, "node": flow.current_node_id, "buffs": enemy.battle_buffs.duplicate()}

func fixture(id: StringName) -> bool:
	var act: ActDefinition = SECOND.create_act() if String(id).begins_with("second_") else THIRD.create_act()
	check(act.elite_encounters.size() == 4, "Four authored elites per chapter")
	var matches := act.elite_encounters.filter(func(e: EncounterDefinition): return e.id == id)
	check(matches.size() == 1, "New elite is in the official pool")
	if matches.size() != 1: return false
	var source: EncounterDefinition = matches[0]
	# Force this authored candidate for a bounded UI fixture; keep normal map/buff generation.
	act.elite_encounters.assign([source])
	var ui = SCENE.instantiate()
	ui.campaign_enabled = false
	ui.act = act
	root.add_child(ui)
	ui.start_new_run("elite-preview-" + String(id))
	var flow: RunFlowState = ui.flow
	check(flow.choose_opening_relic(&"war_banner", flow.run_id), "Select opening relic")
	ui.relic_view.hide()
	var target: RunMapNode
	for node: RunMapNode in flow.map.nodes.values():
		if node.map_type == &"elite":
			target = node
			break
	check(target != null, "Generated map contains elite node")
	if target == null: return false
	var enemy := target.encounter
	check(enemy.id == id and enemy.battle_buffs.size() == 1, "Generated encounter retains one random buff")
	var expected_hp := (act.enemy_hp_start + (target.row - 1) * act.enemy_hp_per_row) * act.elite_stat_multiplier
	if target.row > act.treasure_row: expected_hp *= act.post_treasure_hp_multiplier
	expected_hp *= 1.0 - 0.057 * (enemy.enemy_slots.size() - 5)
	if act.id == &"second_act": expected_hp *= 0.93
	check(is_equal_approx(enemy.hp_multiplier, expected_hp), "Chapter, elite and lineup modifiers applied once")
	# Skip path only in this preview fixture; actual adventure uses generated connections.
	flow.map.get_node(flow.current_node_id).children.assign([target.id])
	ui._sync()
	var bounds := Rect2(Vector2.ZERO, Vector2(root.size))
	var bought := false
	for slot in range(flow.shop.offers.size()):
		var quote := flow.shop.quote(slot)
		if not quote.is_empty() and int(quote.price) <= flow.shop.gold:
			var route: StringName = &"A" if quote.needs_route else &""
			bought = flow.buy_character(slot, flow.shop.revision, flow.run_id, route)
			if bought: break
	check(bought, "Recruit from actual fixture offers")
	if not bought:
		ui.queue_free()
		await process_frame
		return false
	ui.shop_view.leave_shop()
	var before := snapshot(flow, enemy)
	ui.map_ui.show_formation(target.id)
	await process_frame
	await process_frame
	check(ui.map_ui.formation_popup.visible and ui.map_ui.preview.grid.get_child_count() == 9, "Map previews elite formation")
	check(bounds.encloses(Rect2(Vector2(ui.map_ui.formation_popup.position), Vector2(ui.map_ui.formation_popup.size))), "Preview fits viewport")
	await capture(ui, String(id) + "-map")
	ui.map_ui.formation_popup.hide()
	check(snapshot(flow, enemy) == before, "Preview does not reroll buffs or spend assets")
	ui._activate_map_node(target.id)
	await process_frame
	await process_frame
	check(flow.phase == &"preparing_battle" and ui.battle_view != null and ui.battle_view.encounter == enemy, "Battle keeps previewed encounter")
	var battle = ui.battle_view
	if battle == null:
		ui.queue_free()
		await process_frame
		return false
	check(battle._buff_button != null, "Existing battle threat entry available")
	if battle._buff_button == null: return false
	battle._buff_button.pressed.emit()
	await process_frame
	await process_frame
	check(battle._buff_dialog.visible and battle._buff_detail.text.contains(source.description), "Battle dialog shows enemy mechanism and counterplay")
	check(battle._buff_detail.text.contains(EncounterBuffCatalog.describe(enemy.battle_buffs)), "Battle dialog shows the same fixed buff")
	check(bounds.encloses(battle._buff_close.get_global_rect()) and bounds.encloses(battle._buff_detail.get_global_rect()), "Scrollable battle detail and close fit viewport")
	await capture(ui, String(id) + "-battle")
	battle._buff_close.pressed.emit()
	var owner: int = flow.player_layout.values()[0]
	check(battle.place_character(owner, 8), "Formation can change before battle")
	check(enemy.battle_buffs == before.buffs and battle.encounter == enemy, "Formation does not reroll enemy or buff")
	ui.queue_free()
	await process_frame
	return true
