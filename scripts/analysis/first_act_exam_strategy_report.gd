extends RefCounted
## Additive observations only: buying, routing and combat stay in the frozen P1 runner.
const BASE = preload("res://scripts/analysis/first_act_strategy_report.gd")
const INTEGRATION = preload("res://scripts/analysis/first_act_integration_report.gd")
const BUFFS = preload("res://scripts/run/encounter_buff_catalog.gd")

static func fingerprint() -> Dictionary:
	var values := BASE.fingerprint()
	for path in ["res://scripts/analysis/first_act_exam_strategy_report.gd", "res://tests/run_first_act_exam_strategy_tests.gd", "res://project.godot"]:
		values[path] = FileAccess.get_sha256(path)
	return values

static func annotate(sample: Dictionary) -> void:
	var map := ActMapGenerator.generate(BASE.ACT, sample.seed)
	for row: Dictionary in sample.battles:
		var node := map.get_node(StringName(row.at.node))
		row["battle_buffs"] = node.encounter.battle_buffs.duplicate() if node != null and node.encounter != null else []
		row["buff_observation"] = {"started_ids": [], "trigger_events": [], "by_id": {},
			"limit": "Trigger events report discrete operations only. Passive HP/damage multipliers have no per-operation trigger event; absence is not non-activation."}
		for event: Dictionary in row.events:
			if event.type == "encounter_buffs_started": row.buff_observation.started_ids = event.buff_ids.duplicate()
			if event.type != "encounter_buff_triggered": continue
			row.buff_observation.trigger_events.append(event.duplicate(true))
			var id := String(event.buff_id)
			if not row.buff_observation.by_id.has(id): row.buff_observation.by_id[id] = {"events": 0, "positive_amount_events": 0, "amount": 0}
			row.buff_observation.by_id[id].events += 1
			row.buff_observation.by_id[id].positive_amount_events += int(int(event.amount) > 0)
			row.buff_observation.by_id[id].amount += int(event.amount)
		row["exam_analysis"] = {}
		if String(row.encounter).begins_with("exam_"):
			var category := "damage" if row.encounter == "exam_heavy_elite" else "ward" if row.encounter == "exam_ward_elite" else "heal"
			var probe: Dictionary = row.duplicate(false)
			probe.encounter_manifest = {"mechanisms": [{"entity": "enemy:5", "category": category}]}
			row.exam_analysis = INTEGRATION.analyze_battle(probe)
	# Existing lifecycle is retained. Add task progress observation without inventing marginal benefit.
	for item: Dictionary in sample.equipment_lifecycle:
		item["first_progress_at"] = null
		for point: Dictionary in item.progress_timeline:
			if int(point.after.get("progress", 0)) > int(point.before.get("progress", 0)):
				item.first_progress_at = point.at
				break
	var offers := {}
	for shop: Dictionary in sample.shops:
		for decision: Dictionary in shop.decisions:
			for value in decision.supply_before.equipment:
				var id := String(value)
				if not id.begins_with("G") and not id.begins_with("T"): continue
				if not offers.has(id): offers[id] = []
				if shop.at not in offers[id]: offers[id].append(shop.at)
	sample["observed_growth_task_offers"] = offers
	sample["offer_observation_limit"] = "Supply snapshots exist before recorded decisions only; missing IDs do not prove never offered. Zero purchases can establish not acquired, not its cause."

static func summarize(report: Dictionary) -> Dictionary:
	var result := {"battles": 0, "by_type": {}, "exam_encounters": {}, "buffs": {}, "exam_mechanisms": {}, "losses": [], "no_elite_runs": [], "natural_equipment": []}
	for id in BUFFS.IDS: result.buffs[String(id)] = {"battles_assigned": 0, "trigger_events": 0, "positive_amount_events": 0, "amount": 0}
	for sample: Dictionary in report.runs:
		var elite_count := 0
		if sample.phase == "lost": result.losses.append({"seed": sample.seed, "policy": sample.policy, "evidence": sample.loss_evidence})
		for item: Dictionary in sample.equipment_lifecycle:
			result.natural_equipment.append({"seed": sample.seed, "policy": sample.policy, "item": item})
		for row: Dictionary in sample.battles:
			result.battles += 1
			if row.type == "elite": elite_count += 1
			if not result.by_type.has(row.type): result.by_type[row.type] = {"battles": 0, "rounds": 0, "actions": 0, "min_rounds": 999, "max_rounds": 0, "overtime": 0}
			var bucket: Dictionary = result.by_type[row.type]
			bucket.battles += 1
			bucket.rounds += int(row.rounds)
			bucket.actions += int(row.counts.actual_actions)
			bucket.min_rounds = mini(bucket.min_rounds, int(row.rounds))
			bucket.max_rounds = maxi(bucket.max_rounds, int(row.rounds))
			bucket.overtime += int(row.overtime)
			for id in row.battle_buffs: result.buffs[String(id)].battles_assigned += 1
			for id in row.buff_observation.by_id:
				for key in ["events", "positive_amount_events", "amount"]:
					var target: String = "trigger_events" if key == "events" else key
					result.buffs[id][target] += int(row.buff_observation.by_id[id][key])
			if not row.exam_analysis.is_empty():
				result.exam_encounters[row.encounter] = int(result.exam_encounters.get(row.encounter, 0)) + 1
				for mechanism: Dictionary in row.exam_analysis.mechanisms:
					var key := "%s:%s" % [row.encounter, mechanism.activation_status]
					result.exam_mechanisms[key] = int(result.exam_mechanisms.get(key, 0)) + 1
		if elite_count == 0: result.no_elite_runs.append({"seed": sample.seed, "policy": sample.policy})
	return result
