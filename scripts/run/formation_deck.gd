extends RefCounted
## Deal the wings around the authored core. No RNG consumed by opening a preview.
const LINEUP := preload("res://scripts/run/challenge_lineup.gd")
const WINGS := preload("res://scripts/run/enemy_lineup.gd")
# Preferred anchor, first escort, second escort, difficulty reinforcement.
const CARDS := {
	"锋矢": [1, &"swordsman", &"ranger", &"musician"],
	"双枪": [3, &"spearman", &"swordsman", &"ranger"],
	"铁壁": [2, &"guard", &"warder", &"spearman"],
	"逆鳞": [4, &"hero", &"warlock", &"mage"],
	"穿阵": [6, &"spearman", &"mage", &"swordsman"],
	"鸣镝": [9, &"ranger", &"musician", &"escort"],
	"执旗": [5, &"standardbearer", &"guard", &"mage"],
	"药阵": [7, &"apothecary", &"escort", &"silencer"],
	"逐影": [3, &"swordsman", &"silencer", &"warlock"],
	"弦月": [8, &"musician", &"warder", &"ranger"],
	"星火": [9, &"mage", &"warlock", &"standardbearer"],
	"折戟": [1, &"guard", &"silencer", &"spearman"],
	"反扑": [2, &"hero", &"swordsman", &"musician"],
	"深林": [7, &"ranger", &"apothecary", &"warder"],
	"游骑": [4, &"spearman", &"ranger", &"apothecary"],
	"雾障": [8, &"warder", &"mage", &"escort"],
	"伏兵": [6, &"warlock", &"ranger", &"guard"],
	"禁声": [5, &"silencer", &"musician", &"mage"],
	"归雁": [9, &"apothecary", &"swordsman", &"hero"],
	"寒潮": [3, &"escort", &"mage", &"guard"],
	"护旗": [1, &"guard", &"standardbearer", &"musician"],
	"断流": [7, &"silencer", &"warlock", &"escort"],
	"雷鼓": [8, &"musician", &"spearman", &"standardbearer"],
	"烈日": [2, &"hero", &"mage", &"warder"],
	"孤灯": [5, &"warder", &"swordsman", &"apothecary"],
	"援军": [4, &"escort", &"standardbearer", &"ranger"],
	"暗涌": [6, &"warlock", &"spearman", &"hero"],
	"春风": [7, &"apothecary", &"musician", &"spearman"],
	"轻甲": [1, &"swordsman", &"escort", &"mage"],
	"长弓": [9, &"ranger", &"guard", &"swordsman"],
}
const STARTERS := [&"swordsman", &"ranger", &"spearman", &"mage", &"guard", &"escort"]


static func assign(fight: EncounterDefinition, act_id: StringName, node: RunMapNode, seed_text: String, reserved: Dictionary) -> bool:
	var rng := RunRandom.create_rng(seed_text, act_id, &"formation_deck", node.id)
	var choices := CARDS.keys()
	RunRandom.shuffle(choices, rng)
	var slots: Array[int] = []
	var protected: Array[int] = []
	for i in fight.enemy_slots.size():
		var slot := fight.enemy_slots[i]
		var unit := fight.enemy_characters[i]
		if slot == fight.boss_slot or unit.profession == CharacterDefinition.Profession.SPIRIT_MEDIUM: continue
		if fight.id == &"second_oathbreaker" and slot == 9: continue
		if LINEUP._plain_escort(unit) or not unit.build_path.is_empty():
			slots.append(slot)
		else:
			protected.append(slot)
	var supply := act_id == &"first_act" and node.row <= 2
	var extra := fight.difficulty >= 50 and fight.challenge_chapter >= 2 \
		and fight.enemy_slots.size() < 9 and fight.boss_slot == 0
	# Bosses and the opening patrols keep their original grouping whenever possible.
	if not extra and (supply or fight.boss_slot != 0 or slots.is_empty() or rng.randi_range(0, 4) == 0):
		if _take(fight, reserved, ""): return true
	var original := fight.enemy_characters.duplicate()
	var positions := fight.enemy_slots.duplicate()
	for title: String in choices:
		var card: Array = CARDS[title]
		if supply and (card[1] not in STARTERS or card[2] not in STARTERS): continue
		fight.enemy_characters = original.duplicate()
		fight.enemy_slots = positions.duplicate()
		var ordered := _nearest(slots, int(card[0]))
		for i in mini(ordered.size(), 1 if supply or fight.boss_slot != 0 else 2):
			LINEUP._replace(fight, ordered[i], card[i + 1])
		if extra:
			var free: Array[int] = []
			for slot in range(1, 10):
				if slot not in positions: free.append(slot)
			var wing := _nearest(free, int(card[0]))[0]
			fight.enemy_slots.append(wing)
			fight.enemy_characters.append(WINGS._hero(card[3], act_id))
		if _take(fight, reserved, title):
			if extra:
				fight.enemy_grades[fight.enemy_slots.back()] = 0
				fight.description = fight.description.replace("上阵 %d 人" % positions.size(), "上阵 %d 人" % fight.enemy_slots.size())
			if not supply and not ordered.is_empty() and fight.boss_slot == 0:
				_position_escort(fight, ordered[0], int(card[0]))
			return true
	# Specialist-only patrols can collide when a hidden room draws the same core.
	# Change at most one specialist, never the commander or the spirit medium.
	fight.enemy_slots = positions
	fight.enemy_characters = original.duplicate()
	if _take(fight, reserved, ""): return true
	slots.append_array(protected)
	for slot in slots:
		for title: String in choices:
			var role: StringName = CARDS[title][1]
			if supply and role not in STARTERS: continue
			fight.enemy_characters = original.duplicate()
			LINEUP._replace(fight, slot, role)
			if _take(fight, reserved, title): return true
	return false


static func _position_escort(fight: EncounterDefinition, old_slot: int, anchor: int) -> void:
	if anchor in fight.enemy_slots: return
	if fight.challenge_chapter == 1 and anchor not in [2, 4, 5, 6, 8]: return
	fight.enemy_slots[fight.enemy_slots.find(old_slot)] = anchor
	if fight.rebirth_slot == old_slot: fight.rebirth_slot = anchor
	for entries: Dictionary in [fight.enemy_grades, fight.enemy_routes]:
		if entries.has(old_slot):
			entries[anchor] = entries[old_slot]
			entries.erase(old_slot)


static func _nearest(slots: Array[int], anchor: int) -> Array[int]:
	var ordered := slots.duplicate()
	ordered.sort_custom(func(a: int, b: int) -> bool:
		var da := _distance(a, anchor)
		var db := _distance(b, anchor)
		return a < b if da == db else da < db)
	return ordered


static func _distance(a: int, b: int) -> int:
	return absi((a - 1) % 3 - (b - 1) % 3) + absi(floori((a - 1) / 3.0) - floori((b - 1) / 3.0))


static func _take(fight: EncounterDefinition, reserved: Dictionary, title: String) -> bool:
	var key := fight.group_key()
	if reserved.has(key): return false
	var skills := fight.skill_group_key()
	if reserved.values().has(skills): return false
	reserved[key] = skills
	fight.wing_name = title
	if not title.is_empty():
		fight.display_name += " · " + title
	return true
