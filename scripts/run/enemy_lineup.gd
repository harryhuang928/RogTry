extends RefCounted
## Fill empty slots on a scaled encounter, preserving authored mechanics and map RNG.
const ROSTER = preload("res://data/characters/starter_roster.tres")
const FRONT := [&"swordsman",&"hero",&"spearman",&"guard"]
const BACK := [&"ranger",&"mage",&"musician",&"standardbearer",&"apothecary"]
# Keep the original control, armor and recovery windows readable by formation.
const WINGS := {
	&"second_stun_sentries": {3:&"swordsman",7:&"mage"},
	# The banner only reaches the adjacent sealer. Removing slot 6 cuts off its support.
	&"second_oathbreaker": {1:&"hero",9:&"standardbearer",3:&"guard"},
	&"third_armor_hunt": {3:&"swordsman",7:&"standardbearer",1:&"spearman",9:&"ranger"},
	&"second_shock_patrol": {3:&"swordsman",7:&"musician"},
	&"third_armor_scout": {1:&"hero",9:&"apothecary",3:&"guard",7:&"ranger"},
	&"third_famine_column": {3:&"guard",9:&"ranger"},
}
const CORNERS := [[1,9,3,7],[3,7,1,9],[7,9,1,3],[9,1,7,3]]

static func apply(fight: EncounterDefinition, chapter: StringName, row: int, kind: StringName,
		supply_battle := false, treasure_row := 9) -> void:
	if chapter not in [&"first_act",&"second_act",&"third_act"]: return
	var variant := int(String(fight.id).hash()) + row
	var slots := [2,4,6,5,8] if variant%2 == 0 else [2,6,4,8,5]
	var target := 5
	if chapter == &"first_act":
		if kind not in [&"elite",&"boss"]:
			target = 3 if row <= 2 else 4 if row <= 4 else 5
			# Supplies stay untouched. Build pressure from station 6, then let
			# chapter growth carry the late rows instead of compounding two ramps.
			var pressure := clampf((row - 3) * 0.055, 0.0, 0.11)
			pressure += clampf((row - 5) * 0.12, 0.0, 0.36)
			if row > treasure_row:
				# The original patrols already stack guards or a high-damage
				# back line. Save the extra durability for the skill encounters.
				if not String(fight.id).begins_with("regular_"):
					pressure += 0.11
			fight.hp_multiplier *= 1.0+pressure
			fight.attack_multiplier *= 1.0+pressure*0.8
		elif kind == &"elite" and row > treasure_row:
			# Pre-cache elites remain optional early challenges.
			fight.hp_multiplier *= 1.29
			fight.attack_multiplier *= 1.20
		if fight.id == &"weak_pair": fight.display_name = "交叉巡逻"
	else:
		slots = CORNERS[variant%4]
		if chapter == &"second_act":
			target = 8 if kind == &"boss" else 7 if kind == &"elite" or row >= 8 else 6
		else:
			target = 9 if kind == &"boss" or row >= 12 else 8 if kind == &"elite" or row >= 5 else 7
		if WINGS.has(fight.id): slots = WINGS[fight.id].keys()
		if fight.id == &"third_famine_column":
			# A durable flank gives the short healing block time to expire.
			target = 7
			fight.hp_multiplier *= 1.24
		# Extra actions and total speed already add pressure, especially after a casualty.
		var extra := target - 5
		fight.hp_multiplier *= 1.0 - 0.057*extra
		fight.attack_multiplier *= 1.0 - 0.068*extra
		if chapter == &"second_act" and kind == &"elite":
			fight.attack_multiplier *= 0.88
			fight.hp_multiplier *= 0.93
		if chapter == &"third_act" and kind == &"boss":
			# The nexus can seal and heal while its two wings are attacking.
			var nexus := fight.id == &"third_final_nexus"
			fight.attack_multiplier *= 0.81 if nexus else 0.91
			fight.hp_multiplier *= 0.85 if nexus else 0.96
		elif chapter == &"second_act" and kind == &"boss":
			# The exposed commander starts with drain. Give the slower oathbreaker
			# enough time to use its banner and protection before losing a wing.
			var commander := fight.id == &"second_interdict_commander"
			fight.hp_multiplier *= 0.95 if commander else 1.10
			fight.attack_multiplier *= 0.96 if commander else 1.07
	var used := {}
	for unit in fight.enemy_characters: used[unit.definition_id] = true
	for slot: int in slots:
		if fight.enemy_slots.size() >= target: break
		if slot in fight.enemy_slots: continue
		var pool := FRONT if slot <= 3 or slot in [4,6] and fight.enemy_slots.size() < 3 else BACK
		for index in pool.size():
			var role: StringName = WINGS[fight.id][slot] if WINGS.has(fight.id) else pool[(variant+index+slot)%pool.size()]
			# The hero grants flat party HP after scaling. Keep that spike out of supply fights.
			if supply_battle and role == &"hero": continue
			if used.has(role): continue
			var hero := _hero(role,chapter)
			fight.enemy_characters.append(hero)
			fight.enemy_slots.append(slot)
			used[role] = true
			break

static func _hero(role: StringName, chapter: StringName) -> CharacterDefinition:
	for original in ROSTER.characters:
		if original.definition_id != role: continue
		var hero := original.duplicate(true) as CharacterDefinition
		hero.base_stats = original.base_stats.copy()
		var stats := hero.base_stats
		var vitality := 1.0 if chapter == &"first_act" else 1.45 if chapter == &"second_act" else 1.9
		var power := 1.0 if chapter == &"first_act" else 1.32 if chapter == &"second_act" else 1.62
		stats.max_hp = roundi(stats.max_hp*vitality)
		stats.physical_attack = roundi(stats.physical_attack*power)
		stats.magic_attack = roundi(stats.magic_attack*power)
		stats.speed = roundi(stats.speed*(0.85 if chapter == &"first_act" else 0.52))
		return hero
	assert(false,"Missing hero: "+String(role))
	return null
