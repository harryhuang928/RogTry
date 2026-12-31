extends SceneTree

var failures := 0
var visible := 0
var hidden := 0
var wings := {}
var shapes := [{}, {}, {}]

func check(ok: bool, message: String) -> void:
	if ok: return
	failures += 1
	push_error(message)

func audit(fight: EncounterDefinition, chapter: int, boss: bool, seen: Dictionary) -> void:
	var names := PackedStringArray()
	var media := 0
	for hero in fight.enemy_characters:
		names.append(hero.display_name)
		if hero.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM: media += 1
	names.sort()
	var key := "|".join(names)
	check(not seen.has(key), "Repeated group " + key)
	check(media == int(chapter > 0 or boss), "Medium rule " + key)
	check(fight.enemy_slots.size() == names.size() and names.size() <= 9, "Formation size")
	var skills := fight.skill_group_key()
	check(not seen.values().has(skills), "Repeated skill group " + key)
	seen[key] = skills
	check(fight.create_party().size() == names.size(), "All grades and skills deploy " + key)
	if not fight.wing_name.is_empty(): wings[fight.wing_name] = true


func _initialize() -> void:
	var chapters := [preload("res://data/run/first_act.tres"),
		preload("res://scripts/run/second_act_content.gd").create_act(),
		preload("res://scripts/run/third_act_content.gd").create_act()]
	for i in range(40):
		var seed_text := "retry-0" if i == 0 else "route-stress-%d" % i
		var groups := {}
		var seen := {}
		for index in chapters.size():
			var act: ActDefinition = chapters[index]
			var f := RunFlowState.new()
			f.act = act
			f.root_seed = seed_text
			f.difficulty = [90, 0, 40, 50][i % 4]
			f._unknown_rng = RunRandom.create_rng(seed_text, act.id, &"unknown")
			f._events_rng = RunRandom.create_rng(seed_text, act.id, &"events")
			f.map = ActMapGenerator.generate(act, seed_text, index == 0, f.difficulty, groups)
			var map := f.map
			check(map.is_valid(), "%s %s %s" % [seed_text, act.id, map.errors])
			var edges := PackedStringArray()
			for n: RunMapNode in ActMapGenerator.sorted_nodes(map):
				edges.append(String(n.id) + ">" + ",".join(n.children))
				if n.encounter != null:
					visible += 1
					audit(n.encounter, index, n.map_type == &"boss", seen)
				elif n.map_type == &"unknown":
					f.unknown_odds = {&"monster":1.0, &"treasure":0.0, &"shop":0.0}
					var before := map.reserved_groups.size()
					var peek := f._resolve_room(n)
					check(not peek.has(&"error") and before == map.reserved_groups.size(), "Hidden preview is read-only")
					if not f._open_node(n):
						check(false, f.last_error)
						continue
					hidden += 1
					check(n.resolved_encounter.group_key() == peek.encounter.group_key(), "Stable hidden lineup")
					audit(n.resolved_encounter, index, false, seen)
			shapes[index][";".join(edges)] = true
			groups = map.reserved_groups
			check(groups.size() == seen.size(), "Carry all groups, including revealed encounters")
			if i == 0:
				var again := ActMapGenerator.generate(act, seed_text, index == 0, f.difficulty)
				for n: RunMapNode in map.nodes.values():
					check(again.nodes.has(n.id) and again.get_node(n.id).children == n.children, "Deterministic routes")
					if index == 0 and n.encounter != null:
						check(n.encounter.group_key() == again.get_node(n.id).encounter.group_key(), "Deterministic composition")
	var variety := shapes.map(func(variants): return variants.size())
	check(wings.size() == 30 and variety.min() >= 10, "All templates and diverse paths")
	print("ROUTE_AUDIT_TESTS: maps=120 visible=", visible, " hidden=", hidden, " shapes=", variety, " wings=", wings.size(), ", ", failures, " failures")
	quit(int(failures > 0))
