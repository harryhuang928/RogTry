extends RefCounted
## Bring real recruits to selected support positions. The six authored boss
## cores and their signature skills never depend on the random field order.
const ROSTER = preload("res://data/characters/starter_roster.tres")
# Commander slot, preferred medium slot, medium identity.
const BOSSES := {
	&"exam_healing_boss": [5, 8, &"amy"],
	&"content_spirit_gate_boss": [4, 6, &"rain"],
	&"second_oathbreaker": [5, 8, &"zhuli"],
	&"second_interdict_commander": [2, 8, &"serin"],
	&"third_final_nexus": [5, 7, &"amy"],
	&"third_relentless_warlord": [4, 9, &"rain"],
}
const MEDIA := [&"amy", &"rain", &"zhuli", &"serin"]
const SUPPORT := [&"mage", &"swordsman", &"ranger", &"warlock", &"spearman"]


static func arrange(fight: EncounterDefinition, row: int, kind: StringName, seed_text: String, node_id: StringName) -> void:
	var chapter := fight.challenge_chapter
	if chapter == 1 and row <= 9 and kind != &"boss": return
	var rng := RunRandom.create_rng(seed_text, fight.id, &"challenge_lineup", node_id)
	var candidates: Array[int] = []
	var medium := 0
	var used := {}
	for i in fight.enemy_slots.size():
		var slot := fight.enemy_slots[i]
		var hero := fight.enemy_characters[i]
		used[hero.definition_id] = true
		if hero.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM: medium = slot
		if slot == fight.boss_slot: continue
		# Keep the captain's banner/adjacency puzzle intact. Custom attacks,
		# passive specialists and fixed exam cores are not replaceable escorts.
		if fight.id == &"second_oathbreaker" and slot == 9: continue
		if not hero.build_path.is_empty() or _plain_escort(hero):
			candidates.append(slot)
	RunRandom.shuffle(candidates, rng)
	var boss: Array = BOSSES.get(fight.id, [])
	var include_medium := kind == &"boss" or chapter >= 2
	if include_medium and medium == 0:
		var preferred := int(boss[1]) if not boss.is_empty() else 0
		if preferred in fight.enemy_slots:
			medium = preferred
		else:
			# Prefer a back wing. Keep front-line tanks and passive heroes where possible.
			for slot in candidates:
				if slot >= 7 and fight.enemy_characters[fight.enemy_slots.find(slot)].hero_skill == null:
					medium = slot
					break
			if medium == 0 and not candidates.is_empty(): medium = candidates[0]
		# Authored formations normally include escorts. A specialist-only party
		# must still have one medium without displacing its commander.
		if medium == 0:
			for slot in fight.enemy_slots:
				if slot != fight.boss_slot and slot > medium: medium = slot
		if medium != 0:
			var role: StringName = boss[2] if not boss.is_empty() else MEDIA[rng.randi_range(0, MEDIA.size()-1)]
			_replace(fight, medium, role)
	if fight.difficulty < 10: return
	# An elite side or boss can have an upgraded medium as a second threat.
	# Adding tiers never changes which slot receives the first promotion.
	var top := 3 if fight.difficulty >= 65 else 2 if fight.difficulty >= 35 else 1
	candidates.erase(medium)
	if medium > 0: candidates.insert(mini(1, candidates.size()), medium)
	var count := 1
	if top >= 2 and (kind != &"monster" or chapter >= 2): count += 1
	if top >= 3 and chapter >= 2 and kind != &"monster": count += 1
	for i in mini(count, candidates.size()):
		var slot := candidates[i]
		var idx := fight.enemy_slots.find(slot)
		if fight.enemy_characters[idx].build_path.is_empty():
			var start := rng.randi_range(0, SUPPORT.size()-1)
			for n in SUPPORT.size():
				var role: StringName = SUPPORT[(start + n) % SUPPORT.size()]
				if used.has(role): continue
				_replace(fight, slot, role)
				used[role] = true
				break
		var hero := fight.enemy_characters[idx]
		if hero.build_path.is_empty(): continue
		fight.enemy_grades[slot] = top - i
		fight.enemy_routes[slot] = &"B" if hero.definition_id in [&"mage", &"swordsman"] or rng.randi_range(0,1) == 1 else &"A"


static func _plain_escort(hero: CharacterDefinition) -> bool:
	if hero.ultimate_skill == null or not hero.passive_skills.is_empty(): return false
	return hero.ultimate_skill.skill_id in [&"neutral_archer_ultimate", &"neutral_guard_ultimate"] \
		and hero.ultimate_skill.bindings.is_empty() and hero.ultimate_skill.target_keyword.count == 1


static func _replace(fight: EncounterDefinition, slot: int, role: StringName) -> void:
	var index := fight.enemy_slots.find(slot)
	var original := fight.enemy_characters[index]
	for candidate: CharacterDefinition in ROSTER.characters:
		if candidate.definition_id != role: continue
		var member := candidate.duplicate(true) as CharacterDefinition
		# Use the slot's existing chapter-calibrated panel once. Swap the
		# physical and magic columns when the new profession scales differently.
		var stats := original.base_stats.copy()
		if stats.higher_attack_stat() != candidate.base_stats.higher_attack_stat():
			var previous := stats.physical_attack
			stats.physical_attack = stats.magic_attack
			stats.magic_attack = previous
		member.base_stats = stats
		fight.enemy_characters[index] = member
		return
