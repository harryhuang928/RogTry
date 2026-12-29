extends RefCounted
## A public order belongs to the encounter. No player data or shop RNG is consulted.
const TYPES := ["iron", "mirror", "drum", "triage", "ward"]
const NAMES := {"iron":"铁甲", "mirror":"镜阵", "drum":"震鼓", "triage":"回春", "ward":"盾卫"}
const COUNTERS := {
	"iron":"敌军抗物伤 85% · 法攻或破甲",
	"mirror":"敌军抗法伤 85% · 物攻或蚀魔",
	"drum":"震鼓眩晕同路最前者 · 用控制保护",
	"triage":"将领第 2、3 回合回血一半 · 可禁疗",
	"ward":"将领前两回合各加两层免疫 · 用穿透",
}

static func prepare_map(map: ActMap, act: ActDefinition) -> void:
	for node: RunMapNode in map.nodes.values():
		if node.encounter != null: assign(node.encounter, map.seed, act.id, node)

static func assign(fight: EncounterDefinition, seed_text: String, chapter: StringName, node: RunMapNode) -> void:
	var depth := [&"first_act",&"second_act",&"third_act"].find(chapter)
	if depth < 0 or (depth == 0 and node.row < 6): return
	var rng := RunRandom.create_rng(seed_text, chapter, &"field_order", node.id)
	var lanes := {}
	for slot in fight.enemy_slots:
		var lane := FormationDefinition.row_of(slot)
		lanes[lane] = mini(slot, int(lanes.get(lane,10)))
	if lanes.is_empty(): return
	var leader: int = lanes.values()[rng.randi_range(0,lanes.size()-1)]
	var kind: String = TYPES[rng.randi_range(0,TYPES.size()-1)]
	var attack: int = [40,105,135][depth]
	var cover: int = [30,66,80][depth]
	if node.map_type == &"boss":
		attack = roundi(attack*0.45)
		cover = roundi(cover*0.60)
	# Avoid multiplying the strongest random encounter buffs by another full bonus.
	if &"damage" in fight.battle_buffs: attack = roundi(attack*0.5)
	if &"bastion" in fight.battle_buffs or &"vitality" in fight.battle_buffs: cover -= 10
	var health: float = 1.0 if node.map_type == &"boss" else [1.1,1.45,1.85][depth]
	# Give the two orders with a support counter enough time to matter.
	if depth > 0 and node.map_type != &"boss" and kind in ["drum","triage"]:
		health *= 1.5
	fight.order = {"guard":depth > 0 and node.map_type != &"boss","health":health,"slot":leader,"kind":kind,"attack":attack,"cover":cover}

static func lane_name(slot: int) -> String:
	return ["上路","中路","下路"][FormationDefinition.row_of(slot)]

static func heading(order: Dictionary) -> String:
	return "%s %d 号 · %s令" % [lane_name(order.slot),order.slot,NAMES[order.kind]]

static func brief(order: Dictionary) -> String:
	return heading(order) + "　" + COUNTERS[order.kind]

static func overview(order: Dictionary) -> String:
	var text := "敌军增伤 %d%%，减伤 %d%%" % [order.attack,order.cover]
	if order.get("guard",false): text += "\n将领同路敌人穿透主目标的攻击免疫"
	return text + "\n同路打将领，减伤降至 %d%%" % floori(order.cover*0.5)

static func suppression(order: Dictionary) -> String:
	var counter: String = {"iron":"破甲","mirror":"蚀魔","triage":"禁疗","drum":"挡住震鼓","ward":"穿透将领免疫"}[order.kind]
	return "眩晕、封技或%s可压制号令" % counter

static func describe(order: Dictionary) -> String:
	if order.is_empty(): return ""
	var guard: bool = order.get("guard",false)
	var lines := PackedStringArray([
		heading(order) + (" · 首轮免控×1" if guard else ""),
		COUNTERS[order.kind],
		overview(order)
	])
	lines.append(suppression(order) + ("。后者持续到下回合结束。" if order.kind in ["ward","drum"] else "。"))
	lines.append("压制期间同路打将领伤害翻倍。击倒将领解除号令。")
	return "\n".join(lines)
