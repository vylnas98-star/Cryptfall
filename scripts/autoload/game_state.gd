extends Node
## Autoload singleton (`GameState`) — central mutable run/combat state and event bus.
## Gameplay systems emit signals here so IsoDungeonView, MainHUD, and future Audio/Steam hooks stay decoupled.

signal state_changed
signal log_added(message: String, tone: String)
signal floater_requested(grid_pos: Vector2i, text: String, color: Color)
signal hit_triggered(uid: String)
signal lunge_triggered(uid: String, from_pos: Vector2i, to_pos: Vector2i)
signal camera_focus_requested(grid_pos: Vector2, instant: bool)
signal achievement_unlocked(achievement: Dictionary)
signal reward_modal_requested
signal level_up_modal_requested(hero: Dictionary, choices: Array)
signal stat_up_modal_requested(hero: Dictionary, choices: Array)
signal outcome_modal_requested(kind: String)
signal shake_requested(intensity: float)
signal sfx_requested(sfx_name: String)
signal log_toggle_requested

const BASE_PARTY_AP: int = 4

const STATUS_DEFINITIONS: Dictionary = {
	"poison": {
		"label": "Poison",
		"color": "#52b788",
		"description": "Start of turn: deals damage equal to stacks (bypasses Block), then reduces by 1."
	},
	"burn": {
		"label": "Burn",
		"color": "#e57642",
		"description": "Start of turn: deals damage equal to stacks (absorbed by Block), then reduces by 1."
	},
	"vulnerable": {
		"label": "Vulnerable",
		"color": "#e05a47",
		"description": "Takes 1.5x damage from attacks. Decrements by 1 at end of round."
	},
	"bless": {
		"label": "Bless",
		"color": "#f0c965",
		"description": "Deals +3 damage with attacks. Decrements by 1 at end of round."
	},
	"taunt": {
		"label": "Taunt",
		"color": "#6bb5e8",
		"description": "Forces single-target enemy attacks to target this hero. Decrements by 1 at end of round."
	}
}

const TARGET_LABELS: Dictionary = {
	"self": "Self",
	"single_enemy": "Enemy",
	"tile_aoe": "3x3 Blast",
	"all_enemies": "Room AoE",
	"single_ally": "Ally",
	"all_heroes": "All Allies",
	"empty_tile": "Open Tile",
	"single_minion": "Skeleton",
	"minion_command": "Command Pet"
}

const ROOM_TYPE_LABELS: Dictionary = {
	"skirmish": "Skirmish",
	"elite": "Elite",
	"boss": "Boss"
}

var mode: String = "explore" # "explore" | "combat"
var floor_index: int = 0
var floor_data: Dictionary = {}
var grid_rows: Array = []
var grid_w: int = 0
var grid_h: int = 0

var interactables: Array = []
var cleared_encounters: Dictionary = {} # encounter_id -> true
var active_encounter: Dictionary = {}
var boss_defeated: bool = false

var viewers: int = 420
var unlocked_achievements: Dictionary = {} # ach_id -> true
var explored_tiles: Dictionary = {} # Vector2i -> true
var visible_tiles: Dictionary = {} # Vector2i -> true
var explore_walk_token: int = 0

var relics: Array = []
var total_turns: int = 0
var reward_choices: Array = []
var reward_reason: String = ""
var last_revived_heroes: Array = []
var level_up_queue: Array = []
var active_level_up_hero_uid: String = ""
var active_level_up_stage: String = "skill" # "skill" | "stat"
var active_level_up_choices: Array = []
var active_stat_choices: Array = []
var modal_open: bool = false

var turn: int = 1
var phase: String = "UPKEEP"
var ap: int = BASE_PARTY_AP
var base_ap: int = BASE_PARTY_AP
var selected_party_ids: Array = []

var heroes: Array = []
var minions: Array = []
var enemies: Array = []
var active_hero_uid: String = ""
var pending_skill: Dictionary = {} # {"hero_uid": String, "skill_id": String, optional "minion_uid": String}
var is_busy: bool = false
var outcome: String = "" # "" | "victory" | "defeat"
var combat_run_id: int = 0
var combat_start_hp: Dictionary = {} # hero_uid -> hp at combat entry

# Transient resolution context
var last_effect_target: Dictionary = {}
var last_overheal: int = 0
var last_trigger_killer: Dictionary = {}
var active_passive_locks: Dictionary = {}
var active_relic_locks: Dictionary = {}
var suppress_death_triggers: bool = false
var hovered_tile: Vector2i = Vector2i(-1, -1)
var log_history: Array = []


func _ready() -> void:
	if DataLoader.loaded and selected_party_ids.is_empty():
		selected_party_ids = DataLoader.default_party.duplicate()


func append_log(message: String, tone: String = "normal") -> void:
	log_history.append({"message": message, "tone": tone})
	if log_history.size() > 160:
		log_history.pop_front()
	log_added.emit(message, tone)


func clear_log() -> void:
	log_history.clear()


func notify_state_changed() -> void:
	state_changed.emit()


func get_living_heroes() -> Array:
	var out: Array = []
	for h in heroes:
		if int(h["hp"]) > 0:
			out.append(h)
	return out


func get_living_enemies() -> Array:
	var out: Array = []
	for e in enemies:
		if int(e["hp"]) > 0:
			out.append(e)
	return out


func get_taunting_heroes() -> Array:
	var out: Array = []
	for h in get_living_heroes():
		if int(h["statuses"].get("taunt", 0)) > 0:
			out.append(h)
	return out


func get_hero_by_uid(uid: String) -> Dictionary:
	for h in heroes:
		if h["uid"] == uid:
			return h
	return {}


func get_enemy_by_uid(uid: String) -> Dictionary:
	for e in enemies:
		if e["uid"] == uid:
			return e
	return {}


func get_minion_by_uid(uid: String) -> Dictionary:
	for m in minions:
		if m["uid"] == uid:
			return m
	return {}


func is_same_faction(team_a: String, team_b: String) -> bool:
	var a_ally: bool = (team_a == "hero" or team_a == "minion")
	var b_ally: bool = (team_b == "hero" or team_b == "minion")
	if a_ally and b_ally:
		return true
	return team_a == "enemy" and team_b == "enemy"


func get_party_leader() -> Dictionary:
	var living := get_living_heroes()
	if not living.is_empty():
		return living[0]
	return heroes[0] if not heroes.is_empty() else {}


func get_all_living_grid_units() -> Array:
	var list: Array = []
	for h in heroes:
		if int(h["hp"]) > 0:
			list.append(h)
	for m in minions:
		list.append(m)
	if mode == "combat":
		for e in enemies:
			if int(e["hp"]) > 0:
				list.append(e)
	return list


func has_relic(relic_id: String) -> bool:
	for r in relics:
		if r["id"] == relic_id:
			return true
	return false


func get_minion_bonus_attack(unit_id: String = "skeleton") -> int:
	var bonus: int = 0
	for relic in relics:
		if relic.get("trigger", "") != "passive_modifier":
			continue
		var modifier: Dictionary = relic.get("modifier", {})
		if modifier.get("stat", "") != "minion_attack":
			continue
		var mod_unit: String = str(modifier.get("unit", ""))
		var is_skeletal := (unit_id == "skeleton" or unit_id == "skeletal_archer")
		if mod_unit != "" and mod_unit != unit_id and not (mod_unit == "skeleton" and is_skeletal):
			continue
		bonus += int(modifier.get("flat_bonus", 0))
	return bonus


func get_effective_minion_attack(minion: Dictionary) -> int:
	var base_atk: int = int(minion.get("attack", DataLoader.get_base_skeleton_attack()))
	return base_atk + get_minion_bonus_attack(str(minion.get("unit_id", "skeleton")))


func get_next_level_threshold(level: int) -> int:
	if level < DataLoader.level_thresholds.size():
		return int(DataLoader.level_thresholds[level])
	return -1


func get_ambient_floor_enemies() -> Array:
	var list: Array = []
	for enc in floor_data.get("encounters", []):
		if cleared_encounters.has(enc["id"]):
			continue
		var spawns: Array = enc.get("spawns", [])
		for idx in range(spawns.size()):
			var sp: Dictionary = spawns[idx]
			var tmpl: Dictionary = DataLoader.enemies_by_id.get(sp["enemy_id"], {})
			if tmpl.is_empty():
				continue
			list.append({
				"uid": "preview_%s_%d" % [enc["id"], idx],
				"team": "enemy",
				"enemy_id": tmpl["id"],
				"sprite_id": tmpl["id"],
				"name": tmpl["name"],
				"is_boss": bool(tmpl.get("is_boss", false)),
				"hp": int(tmpl["max_hp"]),
				"max_hp": int(tmpl["max_hp"]),
				"block": 0,
				"statuses": {},
				"resistances": tmpl.get("resistances", []).duplicate(),
				"x": int(sp["x"]),
				"y": int(sp["y"])
			})
	return list
