class_name BattleUnit
extends RefCounted
## Layer 3: independent battle snapshot, with only local temporary modifiers.

enum StatusEffect { CONTROL, HEALING_BLOCKED }

var entity_id: StringName:
	get:
		return _entity_id
var source_run_unit_id: StringName:
	get:
		return _source_run_unit_id
var definition_id: StringName:
	get:
		return _definition_id
var team_id: StringName:
	get:
		return _team_id
var slot_id: StringName:
	get:
		return _slot_id
var current_hp: int:
	get:
		return _current_hp
var current_morale: int:
	get:
		return _current_morale
var morale_capacity: int:
	get:
		return _morale_capacity
var ultimate_threshold := 100
var ultimate_cost := 100
var imprints: Dictionary = {}
# Keyed by item definition, so duplicate copies share this wearer's one use.
var team_gear := {}
var pending_gear_morale: Dictionary = {}
var display_name: String:
	get:
		return _spirit_display_name if _is_spirit_form else _display_name
var profession: CharacterDefinition.Profession:
	get:
		return _profession
var entry_completed: bool:
	get:
		return _entry_completed
var spirit_souls: int:
	get:
		return _spirit_souls
var spirit_threshold: int:
	get:
		return _spirit_threshold
var is_spirit_form: bool:
	get:
		return _is_spirit_form
var spirit_transform_count: int:
	get:
		return _spirit_transform_count
var death_count: int:
	get:
		return _death_count
var is_controlled: bool:
	get:
		return has_status(StatusEffect.CONTROL)
var is_healing_blocked: bool:
	get:
		return has_status(StatusEffect.HEALING_BLOCKED)

var _entity_id: StringName
var _source_run_unit_id: StringName
var _definition_id: StringName
var _team_id: StringName
var _slot_id: StringName
var _entry_stats: UnitStats
var _entry_effects := StatModifierCollection.new()
var _temporary := StatModifierCollection.new()
var _current_hp: int
var _current_morale: int
var _morale_capacity: int
var _display_name: String
var _profession: CharacterDefinition.Profession
var _basic_skill: AttackSkillDefinition
var _ultimate_skill: AttackSkillDefinition
var _entry_passives: Array[EntryEffectDefinition] = []
var _hero_skill: EntryEffectDefinition
var _entry_completed := false
var _uses_full_starting_hp := true
var _spirit_threshold: int
var _spirit_display_name: String
var _spirit_basic_skill: AttackSkillDefinition
var _spirit_ultimate_skill: AttackSkillDefinition
var _spirit_souls := 0
var _is_spirit_form := false
var _spirit_transform_count := 0
var _death_count := 0
var _statuses: Dictionary = {}
var status_instances: Array[BattleStatusInstance] = []
var spirit_release_pending := false

func blocks(capability: StringName) -> bool:
	for status in status_instances:
		if status.definition.blocked_capability == capability: return true
	return false

func expire_statuses(round_value: int) -> void:
	var was_sealed := blocks(&"spirit")
	status_instances = status_instances.filter(func(s): return s.expires >= round_value)
	spirit_release_pending = spirit_release_pending or (was_sealed and not blocks(&"spirit"))

func remove_status_source(source: StringName) -> void:
	var was_sealed := blocks(&"spirit")
	status_instances = status_instances.filter(func(s): return s.source != source or not s.definition.remove_on_source_death)
	spirit_release_pending = spirit_release_pending or (was_sealed and not blocks(&"spirit"))

var bindings: Array[SkillBinding] = []
var soul_mode: StringName = &"action"
var first_death_souls: int = 1
var soul_chain_cap: int = 4


static func create_from_run(
	unit: RunUnit, id: StringName, team: StringName, slot: StringName,
	starting_hp: int = -1, starting_morale: int = -1
) -> BattleUnit:
	if unit == null or id == &"" or team == &"" or slot == &"":
		return null
	if starting_hp < -1 or starting_morale < -1:
		return null
	var result := BattleUnit.new()
	result._entity_id = id
	result._source_run_unit_id = unit.run_unit_id
	result._definition_id = unit.definition_id
	result._team_id = team
	result._slot_id = slot
	result._entry_stats = unit.get_stats()
	result._display_name = unit.display_name
	result._profession = unit.profession
	result._basic_skill = unit.get_basic_skill()
	result._ultimate_skill = unit.get_ultimate_skill()
	result._entry_passives = unit.get_entry_passives()
	result._hero_skill = unit.get_hero_skill()
	result._spirit_threshold = unit.spirit_threshold
	result._spirit_display_name = unit.spirit_display_name
	result._spirit_basic_skill = unit.get_spirit_basic_skill()
	result._spirit_ultimate_skill = unit.get_spirit_ultimate_skill()
	result.bindings = unit.get_bindings()
	result.imprints = unit.imprints.duplicate()
	for binding: SkillBinding in unit.item_bindings:
		var params := binding.effect.parameters
		if params.has("team_gear"): result.team_gear[params.team_gear] = true
		if params.has("morale_gear"):
			result.pending_gear_morale[params.morale_gear] = params.morale_label
	result.soul_mode = unit.get_soul_mode()
	result.first_death_souls = unit.get_first_death_souls()
	result.soul_chain_cap = unit.get_soul_chain_cap()
	result._uses_full_starting_hp = starting_hp == -1
	var profile := unit.get_resource_profile()
	const PATTERNS := preload("res://scripts/skills/workshop_patterns.gd")
	result.ultimate_threshold = PATTERNS.ultimate_threshold(unit)
	result.ultimate_cost = result.ultimate_threshold
	result._morale_capacity = PATTERNS.CHARGED_ULTIMATE if result.ultimate_threshold == PATTERNS.CHARGED_ULTIMATE else profile.morale_capacity
	result._current_hp = result._entry_stats.max_hp if starting_hp == -1 else clampi(
		starting_hp, 0, result._entry_stats.max_hp
	)
	var base := profile.initial_morale if starting_morale == -1 else starting_morale
	result._current_morale = PATTERNS.initial_morale(unit, base, result._morale_capacity)
	return result


func get_stats() -> UnitStats:
	return _temporary.evaluate(_entry_effects.evaluate(_entry_stats))


func skill_title(id: StringName) -> String:
	for skill in [_basic_skill, _ultimate_skill, _spirit_basic_skill, _spirit_ultimate_skill]:
		if skill != null and skill.skill_id == id: return skill.display_name
	return ""

func inspection_skill(ultimate: bool, spirit: bool) -> AttackSkillDefinition:
	var skill := (_spirit_ultimate_skill if ultimate else _spirit_basic_skill) if spirit else (_ultimate_skill if ultimate else _basic_skill)
	return skill.copy() if skill != null else null

func describe_souls() -> String:
	return RunUnit.soul_description(soul_mode, soul_chain_cap, first_death_souls, spirit_threshold)

func prepare_basic_attack() -> AttackPayload:
	var skill := _spirit_basic_skill if _is_spirit_form else _basic_skill
	return skill.prepare(get_stats()) if skill != null else null


func prepare_ultimate_attack() -> AttackPayload:
	var skill := _spirit_ultimate_skill if _is_spirit_form else _ultimate_skill
	return skill.prepare(get_stats()) if skill != null else null


func gain_spirit_souls(amount: int) -> int:
	if profession != CharacterDefinition.Profession.SPIRIT_MEDIUM:
		return 0
	var gained := maxi(0, amount)
	_spirit_souls += gained
	return gained


## Spirit restoration may revive, but never repeats entry or restores morale.
func trigger_spirit() -> bool:
	if profession != CharacterDefinition.Profession.SPIRIT_MEDIUM:
		return false
	if blocks(&"spirit") or _spirit_threshold <= 0 or _spirit_souls < _spirit_threshold:
		return false
	_spirit_souls -= _spirit_threshold
	clear_status(StatusEffect.CONTROL)
	clear_status(StatusEffect.HEALING_BLOCKED)
	_current_hp = get_stats().max_hp
	_is_spirit_form = true
	_spirit_transform_count += 1
	return true


func reset_spirit_state() -> void:
	_spirit_souls = 0
	_is_spirit_form = false
	_spirit_transform_count = 0


## Minimal source-owned status categories; duration/skill authoring can extend these.
func add_status(effect: StatusEffect, source_id: StringName) -> bool:
	if source_id == &"" or effect not in [StatusEffect.CONTROL, StatusEffect.HEALING_BLOCKED]:
		return false
	if not _statuses.has(effect):
		_statuses[effect] = {}
	_statuses[effect][source_id] = true
	return true


func has_status(effect: StatusEffect) -> bool:
	return _statuses.has(effect) and not _statuses[effect].is_empty()


func remove_status(effect: StatusEffect, source_id: StringName) -> bool:
	return _statuses[effect].erase(source_id) if _statuses.has(effect) else false


func clear_status(effect: StatusEffect) -> int:
	var was_sealed := blocks(&"spirit")
	var extra := status_instances.size()
	if effect == StatusEffect.CONTROL:
		status_instances = status_instances.filter(func(s): return not s.definition.control)
	extra -= status_instances.size()
	spirit_release_pending = spirit_release_pending or (was_sealed and not blocks(&"spirit"))
	var removed: int = _statuses[effect].size() if _statuses.has(effect) else 0
	_statuses.erase(effect)
	return removed + extra


func get_entry_passives() -> Array[EntryEffectDefinition]:
	var result: Array[EntryEffectDefinition] = []
	for passive: EntryEffectDefinition in _entry_passives:
		result.append(passive.copy())
	return result


func get_hero_skill() -> EntryEffectDefinition:
	return _hero_skill.copy() if _hero_skill != null else null


func get_entry_modifiers() -> Array[StatModifier]:
	return _entry_effects.get_entries()


## Called during entry assembly, before combat begins.
func add_entry_modifier(modifier: StatModifier) -> bool:
	if _entry_completed:
		return false
	return _entry_effects.add(modifier)


func complete_entry() -> void:
	if _entry_completed:
		return
	_entry_completed = true
	if _uses_full_starting_hp:
		_current_hp = get_stats().max_hp
	else:
		_clamp_hp_to_maximum()


func add_temporary_modifier(modifier: StatModifier) -> bool:
	if not _temporary.add(modifier):
		return false
	_clamp_hp_to_maximum()
	return true


func remove_temporary_from_source(source_id: StringName) -> int:
	var removed := _temporary.remove_source(source_id)
	_clamp_hp_to_maximum()
	return removed


func get_temporary_modifiers() -> Array[StatModifier]:
	return _temporary.get_entries()


## Accept already resolved damage; no attack/defense or shield formula here.
func apply_damage(amount: int) -> int:
	var lost := mini(_current_hp, maxi(amount, 0))
	_current_hp -= lost
	if lost > 0 and _current_hp == 0:
		_death_count += 1
	return lost


## Direct HP removal: no attack resolution, shield, damage or hit events.
func lose_hp_directly(amount: int) -> int:
	var lost := mini(_current_hp, maxi(amount, 0))
	_current_hp -= lost
	if lost > 0 and _current_hp == 0:
		_death_count += 1
	return lost


## Ordinary healing cannot revive or bypass healing block; spirit is explicit restoration.
func heal(amount: int) -> int:
	if not is_alive() or is_healing_blocked:
		return 0
	var restored := mini(get_stats().max_hp - _current_hp, maxi(amount, 0))
	_current_hp += restored
	return restored


func is_alive() -> bool:
	return _current_hp > 0


## Encounter revival restores HP without morale, entry or action resets.
func revive(hp_ratio: float) -> int:
	if is_alive() or hp_ratio <= 0: return 0
	_current_hp = clampi(ceili(get_stats().max_hp * hp_ratio), 1, get_stats().max_hp)
	return _current_hp


func gain_morale(amount: int) -> int:
	var gained := mini(_morale_capacity - _current_morale, maxi(amount, 0))
	_current_morale += gained
	return gained


func try_spend_morale(amount: int) -> bool:
	if amount < 0 or amount > _current_morale:
		return false
	_current_morale -= amount
	return true


func _clamp_hp_to_maximum() -> void:
	# No implicit heal or proportional rescaling when a modifier changes max HP.
	_current_hp = mini(_current_hp, get_stats().max_hp)
