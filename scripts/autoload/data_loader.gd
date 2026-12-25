extends Node
## Autoload singleton (`DataLoader`) — loads all declarative game data from res://data/*.json.
## Strictly preserves the data-driven architecture shared with sim.js.

var loaded: bool = false

var classes_list: Array = []
var classes_by_id: Dictionary = {}
var default_party: Array = ["man_at_arms", "flash_elementalist", "bone_caller"]
var min_party_size: int = 1
var max_party_size: int = 3
var level_thresholds: Array = [0, 55, 130, 220]
var evolution_level: int = 2
var level_up_hp_bonus: int = 3

var skills_list: Array = []
var skills_by_id: Dictionary = {}
var variant_to_base_skill_id: Dictionary = {}

var evolutions_list: Array = []
var evolutions_by_id: Dictionary = {}
var stat_upgrades_list: Array = []
var rarity_order: Array = ["Epic", "Rare", "Uncommon", "Common"]
var rarity_weights: Dictionary = {
	"Epic": 3.0,
	"Rare": 2.2,
	"Uncommon": 1.5,
	"Common": 0.9
}
var achievement_weight_multiplier: float = 2.5
var achievement_locked_rarities: Array = ["Rare", "Epic"]
var ability_draft_count: int = 5
var stat_draft_count: int = 3
var own_class_weight_multiplier: float = 3.2
var cross_class_low_tier_chance: float = 0.25
var class_skill_map: Dictionary = {} # class_id -> Dictionary{skill_id: true}

var enemies_list: Array = []
var enemies_by_id: Dictionary = {}

var relics_list: Array = []
var relics_by_id: Dictionary = {}

var floors: Array = []
var revive_hp_ratio: float = 0.25
var campfire_heal_ratio: float = 0.4
var reward_relic_choices: int = 3

var sprites: Dictionary = {}
var texture_cache: Dictionary = {}
var achievements: Array = []


func _ready() -> void:
	load_all()


func load_all() -> bool:
	var classes_json: Dictionary = _load_json("res://data/classes.json")
	var skills_json: Dictionary = _load_json("res://data/skills.json")
	var enemies_json: Dictionary = _load_json("res://data/enemies.json")
	var relics_json: Dictionary = _load_json("res://data/relics.json")
	var floors_json: Dictionary = _load_json("res://data/floors.json")
	var sprites_json: Dictionary = _load_json("res://data/sprites.json")
	var achievements_json: Dictionary = _load_json("res://data/achievements.json")
	var evolutions_json: Dictionary = _load_json("res://data/evolutions.json")

	if classes_json.is_empty() or skills_json.is_empty() or enemies_json.is_empty() or floors_json.is_empty():
		push_error("DataLoader: Failed to load core JSON schemas from res://data/.")
		return false

	classes_list = classes_json.get("classes", [])
	classes_by_id.clear()
	class_skill_map.clear()
	for cls in classes_list:
		var cid: String = str(cls["id"])
		classes_by_id[cid] = cls
		var sk_set: Dictionary = {}
		for sid in cls.get("skills", []):
			sk_set[str(sid)] = true
		for evo_b in cls.get("evolutions", []):
			var usk: String = str(evo_b.get("unlock_skill", ""))
			if usk != "":
				sk_set[usk] = true
		class_skill_map[cid] = sk_set
	default_party = classes_json.get("default_party", ["man_at_arms", "flash_elementalist", "bone_caller"])
	min_party_size = int(classes_json.get("min_party_size", 1))
	max_party_size = int(classes_json.get("max_party_size", 3))
	level_thresholds = classes_json.get("level_thresholds", [0, 55, 130, 220])
	evolution_level = int(classes_json.get("evolution_level", 2))
	level_up_hp_bonus = int(classes_json.get("level_up_hp_bonus", 2))

	skills_list = skills_json.get("skills", [])
	skills_by_id.clear()
	variant_to_base_skill_id.clear()
	for sk in skills_list:
		skills_by_id[sk["id"]] = sk
		if sk.has("variant") and sk["variant"] is Dictionary:
			var vid: String = str(sk["variant"].get("variant_id", ""))
			if vid != "":
				variant_to_base_skill_id[vid] = sk["id"]

	evolutions_list = evolutions_json.get("evolutions", [])
	evolutions_by_id.clear()
	for evo in evolutions_list:
		evolutions_by_id[evo["id"]] = evo
	stat_upgrades_list = evolutions_json.get("stat_upgrades", [])
	rarity_order = evolutions_json.get("rarity_order", ["Epic", "Rare", "Uncommon", "Common"])
	rarity_weights = evolutions_json.get("rarity_weights", rarity_weights)
	achievement_weight_multiplier = float(evolutions_json.get("achievement_weight_multiplier", 2.5))
	achievement_locked_rarities = evolutions_json.get("achievement_locked_rarities", ["Rare", "Epic"])
	ability_draft_count = int(evolutions_json.get("ability_draft_count", 5))
	stat_draft_count = int(evolutions_json.get("stat_draft_count", 3))
	own_class_weight_multiplier = float(evolutions_json.get("own_class_weight_multiplier", 3.2))
	cross_class_low_tier_chance = float(evolutions_json.get("cross_class_low_tier_chance", 0.25))

	enemies_list = enemies_json.get("enemies", [])
	enemies_by_id.clear()
	for enemy in enemies_list:
		enemies_by_id[enemy["id"]] = enemy

	relics_list = relics_json.get("relics", [])
	relics_by_id.clear()
	for relic in relics_list:
		relics_by_id[relic["id"]] = relic

	floors = floors_json.get("floors", [])
	revive_hp_ratio = float(floors_json.get("revive_hp_ratio", 0.25))
	campfire_heal_ratio = float(floors_json.get("campfire_heal_ratio", 0.4))
	reward_relic_choices = int(floors_json.get("reward_relic_choices", 3))

	sprites = sprites_json
	_preload_optional_textures()
	achievements = achievements_json.get("achievements", [])

	loaded = true
	return true


func get_base_skeleton_attack() -> int:
	var sk: Dictionary = skills_by_id.get("raise_skeleton", {})
	for eff in sk.get("effects", []):
		if eff.get("type", "") == "summon":
			return int(eff.get("attack", 5))
	return 5


func get_unit_sprite_meta(sprite_id: String) -> Dictionary:
	var units: Dictionary = sprites.get("units", {})
	if units.has(sprite_id):
		return units[sprite_id]
	return {"image": "", "shape": "shield", "primary": "#d6a24a", "secondary": "#755220", "badge": "?"}


func get_optional_texture(sprite_id: String) -> Texture2D:
	return texture_cache.get(sprite_id, null)


func _preload_optional_textures() -> void:
	texture_cache.clear()
	for group_key in ["tiles", "units"]:
		var group: Dictionary = sprites.get(group_key, {})
		for id_key in group.keys():
			var entry: Dictionary = group[id_key]
			var raw_path: String = str(entry.get("image", "")).strip_edges()
			if raw_path.is_empty():
				continue
			var res_path := raw_path
			if res_path.begins_with("./"):
				res_path = "res://" + res_path.substr(2)
			elif not res_path.begins_with("res://"):
				res_path = "res://" + res_path
			if ResourceLoader.exists(res_path):
				var tex := ResourceLoader.load(res_path)
				if tex is Texture2D:
					texture_cache[id_key] = tex


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("DataLoader: Missing JSON file at %s" % path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed
	push_error("DataLoader: Failed to parse JSON object from %s" % path)
	return {}
