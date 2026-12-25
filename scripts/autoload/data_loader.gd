extends Node
## Autoload singleton (`DataLoader`) — loads all declarative game data from res://data/*.json.
## Strictly preserves the data-driven architecture shared with sim.js.
## Load order: tags.json -> statuses.json -> pillars.json -> skills/evolutions/enemies/relics/floors/sprites/achievements.

var loaded: bool = false

# Phase 1: Multi-axis tag registry & statuses
var tags_data: Dictionary = {}
var axes_list: Array = []
var axes_by_id: Dictionary = {}
var tags_list: Array = []
var tags_by_id: Dictionary = {}
var virtual_selectors: Dictionary = {}
var affinity_config: Dictionary = {}
var max_trigger_depth: int = 4

var statuses_list: Array = []
var statuses_by_id: Dictionary = {}

# Phase 2: Fluid Archetype Pillars & Presets (also compiled into classes_list/classes_by_id for compatibility)
var pillars_data: Dictionary = {}
var pillars_list: Array = []
var pillars_by_id: Dictionary = {}
var presets_list: Array = []
var presets_by_id: Dictionary = {}
var hybrid_perks: Array = []
var hybrid_fallback_rules: Array = []
var benchmark_hybrids: Array = []
var party_size_labels: Dictionary = {}
var allow_duplicate_builds: bool = true

var classes_list: Array = []
var classes_by_id: Dictionary = {}
var default_party: Array = ["man_at_arms", "flash_elementalist", "bone_caller"]
var min_party_size: int = 1
var max_party_size: int = 3
var level_thresholds: Array = [0, 55, 130, 220]
var evolution_level: int = 2
var level_up_hp_bonus: int = 2

var skills_list: Array = []
var skills_by_id: Dictionary = {}
var variant_to_base_skill_id: Dictionary = {}

var evolutions_list: Array = []
var evolutions_by_id: Dictionary = {}
var stat_upgrades_list: Array = []
var draft_config: Dictionary = {}
var fallback_skill_upgrades: Array = []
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
var max_active_skills: int = 6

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
	# 1. Load tags.json FIRST
	tags_data = _load_json("res://data/tags.json")
	if tags_data.is_empty():
		push_error("DataLoader: Failed to load res://data/tags.json.")
		return false

	axes_list = tags_data.get("axes", [])
	axes_by_id.clear()
	for ax in axes_list:
		if ax is Dictionary:
			axes_by_id[str(ax["id"])] = ax

	tags_list = tags_data.get("tags", [])
	tags_by_id.clear()
	for tg in tags_list:
		if tg is Dictionary:
			tags_by_id[str(tg["id"])] = tg

	virtual_selectors = tags_data.get("virtual_selectors", {})
	affinity_config = tags_data.get("affinity_config", {})
	var trig_limits: Dictionary = tags_data.get("trigger_limits", {})
	max_trigger_depth = int(trig_limits.get("max_trigger_depth", 4))

	# 2. Load statuses.json SECOND
	var statuses_json: Dictionary = _load_json("res://data/statuses.json")
	statuses_list = statuses_json.get("statuses", [])
	statuses_by_id.clear()
	for st in statuses_list:
		if st is Dictionary:
			statuses_by_id[str(st["id"])] = st

	# 3. Load remaining schemas
	var pillars_json: Dictionary = _load_json("res://data/pillars.json")
	var classes_json: Dictionary = _load_json("res://data/classes.json")
	var skills_json: Dictionary = _load_json("res://data/skills.json")
	var enemies_json: Dictionary = _load_json("res://data/enemies.json")
	var relics_json: Dictionary = _load_json("res://data/relics.json")
	var floors_json: Dictionary = _load_json("res://data/floors.json")
	var sprites_json: Dictionary = _load_json("res://data/sprites.json")
	var achievements_json: Dictionary = _load_json("res://data/achievements.json")
	var evolutions_json: Dictionary = _load_json("res://data/evolutions.json")

	if skills_json.is_empty() or enemies_json.is_empty() or floors_json.is_empty():
		push_error("DataLoader: Failed to load core JSON schemas from res://data/.")
		return false

	skills_list = skills_json.get("skills", [])
	skills_by_id.clear()
	variant_to_base_skill_id.clear()
	for sk in skills_list:
		skills_by_id[str(sk["id"])] = sk
		if sk.has("variant") and sk["variant"] is Dictionary:
			var vid: String = str(sk["variant"].get("variant_id", ""))
			if vid != "":
				variant_to_base_skill_id[vid] = str(sk["id"])

	evolutions_list = evolutions_json.get("evolutions", [])
	evolutions_by_id.clear()
	for evo in evolutions_list:
		evolutions_by_id[str(evo["id"])] = evo
	stat_upgrades_list = evolutions_json.get("stat_upgrades", [])
	fallback_skill_upgrades = evolutions_json.get("fallback_skill_upgrades", [])
	draft_config = evolutions_json.get("draft_config", {})
	rarity_order = evolutions_json.get("rarity_order", ["Epic", "Rare", "Uncommon", "Common"])
	rarity_weights = evolutions_json.get("rarity_weights", rarity_weights)
	achievement_weight_multiplier = float(evolutions_json.get("achievement_weight_multiplier", 2.5))
	achievement_locked_rarities = draft_config.get("achievement_locked_rarities", evolutions_json.get("achievement_locked_rarities", ["Rare", "Epic"]))
	ability_draft_count = int(draft_config.get("ability_draft_count", 5))
	stat_draft_count = int(draft_config.get("stat_draft_count", 3))
	max_active_skills = int(draft_config.get("max_active_skills", 6))

	enemies_list = enemies_json.get("enemies", [])
	enemies_by_id.clear()
	for enemy in enemies_list:
		enemies_by_id[str(enemy["id"])] = enemy

	relics_list = relics_json.get("relics", [])
	relics_by_id.clear()
	for relic in relics_list:
		relics_by_id[str(relic["id"])] = relic

	floors = floors_json.get("floors", [])
	revive_hp_ratio = float(floors_json.get("revive_hp_ratio", 0.25))
	campfire_heal_ratio = float(floors_json.get("campfire_heal_ratio", 0.4))
	reward_relic_choices = int(floors_json.get("reward_relic_choices", 3))

	sprites = sprites_json
	_preload_optional_textures()
	achievements = achievements_json.get("achievements", [])

	# 4. Load pillars.json and compile presets into classes_list/classes_by_id
	pillars_data = pillars_json
	pillars_list = pillars_json.get("pillars", [])
	pillars_by_id.clear()
	for p in pillars_list:
		if p is Dictionary:
			pillars_by_id[str(p["id"])] = p

	presets_list = pillars_json.get("presets", [])
	presets_by_id.clear()
	for pr in presets_list:
		if pr is Dictionary:
			presets_by_id[str(pr["id"])] = pr

	hybrid_perks = pillars_json.get("hybrid_perks", [])
	hybrid_fallback_rules = pillars_json.get("hybrid_fallback_rules", [])
	benchmark_hybrids = pillars_json.get("benchmark_hybrids", [])

	var squad_rules: Dictionary = pillars_json.get("squad_rules", {})
	party_size_labels = squad_rules.get("party_size_labels", {})
	allow_duplicate_builds = bool(squad_rules.get("allow_duplicate_builds", true))
	default_party = squad_rules.get("default_party", classes_json.get("default_party", ["man_at_arms", "flash_elementalist", "bone_caller"]))
	min_party_size = int(squad_rules.get("min_party_size", classes_json.get("min_party_size", 1)))
	max_party_size = int(squad_rules.get("max_party_size", classes_json.get("max_party_size", 3)))

	var prog: Dictionary = pillars_json.get("progression", {})
	level_thresholds = prog.get("level_thresholds", classes_json.get("level_thresholds", [0, 55, 130, 220]))
	evolution_level = int(prog.get("evolution_level", classes_json.get("evolution_level", 2)))
	level_up_hp_bonus = int(prog.get("level_up_hp_bonus", classes_json.get("level_up_hp_bonus", 2)))

	classes_list.clear()
	classes_by_id.clear()
	if not presets_list.is_empty():
		for pr in presets_list:
			var compiled: Dictionary = CrawlerBuilder.compile_preset_class_dict(self, pr)
			classes_list.append(compiled)
			classes_by_id[str(compiled["id"])] = compiled
	else:
		classes_list = classes_json.get("classes", [])
		for cls in classes_list:
			classes_by_id[str(cls["id"])] = cls

	loaded = true
	var schema_errors: Array[String] = validate_all_schemas()
	for err in schema_errors:
		push_error("DataLoader Schema Validation: %s" % err)
	return true


func get_tag_meta(tag_id: String) -> Dictionary:
	if tags_by_id.has(tag_id):
		return tags_by_id[tag_id]
	return {}


func get_axis_meta(axis_id: String) -> Dictionary:
	if axes_by_id.has(axis_id):
		return axes_by_id[axis_id]
	return {}


func is_active_tag(tag_id: String) -> bool:
	if not tags_by_id.has(tag_id):
		return false
	return bool(tags_by_id[tag_id].get("active", false))


func get_status_def(status_id: String) -> Dictionary:
	if statuses_by_id.has(status_id):
		return statuses_by_id[status_id]
	return {}


func get_damage_type_for_status(status_id: String) -> String:
	var st: Dictionary = get_status_def(status_id)
	return str(st.get("damage_type", ""))


func _check_tag_list(errors: Array[String], label: String, arr: Array) -> void:
	for raw_t in arr:
		var t: String = str(raw_t)
		if not tags_by_id.has(t):
			errors.append("%s references unknown tag '%s'" % [label, t])
		elif not bool(tags_by_id[t].get("active", false)):
			errors.append("%s references inactive tag '%s'" % [label, t])


func _check_element_type(errors: Array[String], label: String, dmg_type: String) -> void:
	if dmg_type == "" or dmg_type == "none":
		return
	if not tags_by_id.has(dmg_type):
		errors.append("%s references unknown damage_type '%s'" % [label, dmg_type])
	elif not bool(tags_by_id[dmg_type].get("active", false)):
		errors.append("%s references inactive damage_type '%s'" % [label, dmg_type])
	elif str(tags_by_id[dmg_type].get("axis", "")) != "element":
		errors.append("%s damage_type '%s' is not on the 'element' axis" % [label, dmg_type])


func _check_status_id(errors: Array[String], label: String, st_id: String) -> void:
	if st_id == "":
		return
	if not statuses_by_id.has(st_id):
		errors.append("%s references unknown status '%s'" % [label, st_id])


func validate_all_schemas() -> Array[String]:
	var errors: Array[String] = []

	for st in statuses_list:
		var sid: String = str(st.get("id", ""))
		_check_tag_list(errors, "status:%s" % sid, st.get("tags", []))
		_check_element_type(errors, "status:%s" % sid, str(st.get("damage_type", "")))

	for sk in skills_list:
		var skid: String = str(sk.get("id", ""))
		_check_tag_list(errors, "skill:%s" % skid, sk.get("tags", []))
		_check_element_type(errors, "skill:%s" % skid, str(sk.get("damage_type", "")))
		for eff in sk.get("effects", []):
			if eff is Dictionary:
				_check_element_type(errors, "skill:%s.effect" % skid, str(eff.get("damage_type", "")))
				if str(eff.get("type", "")) == "apply_status" or str(eff.get("type", "")) == "detonate_status":
					_check_status_id(errors, "skill:%s.effect" % skid, str(eff.get("status", "")))
		if sk.has("draft_requires") and sk["draft_requires"] is Dictionary:
			var dr: Dictionary = sk["draft_requires"]
			if dr.has("party_applies_status"):
				_check_status_id(errors, "skill:%s.draft_requires" % skid, str(dr["party_applies_status"]))
			if dr.has("party_has_tag"):
				_check_tag_list(errors, "skill:%s.draft_requires" % skid, [dr["party_has_tag"]])
			if dr.has("hero_has_skill_tag"):
				_check_tag_list(errors, "skill:%s.draft_requires" % skid, [dr["hero_has_skill_tag"]])
		if sk.has("variant") and sk["variant"] is Dictionary:
			for mod in sk["variant"].get("modifications", []):
				if mod is Dictionary and str(mod.get("op", "")) == "add_tag":
					_check_tag_list(errors, "skill:%s.variant" % skid, [mod.get("tag", "")])

	for ev in evolutions_list:
		var evid: String = str(ev.get("id", ""))
		_check_tag_list(errors, "evolution:%s" % evid, ev.get("tags", []))
		for rk in ["requires", "alt_requires"]:
			if ev.has(rk) and ev[rk] is Dictionary:
				var req: Dictionary = ev[rk]
				if req.has("tags") and req["tags"] is Dictionary:
					_check_tag_list(errors, "evolution:%s.%s" % [evid, rk], req["tags"].keys())
				if req.has("party_applies_status"):
					_check_status_id(errors, "evolution:%s.%s" % [evid, rk], str(req["party_applies_status"]))

	for r in relics_list:
		var rid: String = str(r.get("id", ""))
		_check_tag_list(errors, "relic:%s" % rid, r.get("tags", []))
		if r.has("condition") and r["condition"] is Dictionary and r["condition"].has("status"):
			_check_status_id(errors, "relic:%s.condition" % rid, str(r["condition"]["status"]))
		if r.has("effect") and r["effect"] is Dictionary:
			var reff: Dictionary = r["effect"]
			_check_element_type(errors, "relic:%s.effect" % rid, str(reff.get("damage_type", "")))
			if str(reff.get("type", "")) == "apply_status":
				_check_status_id(errors, "relic:%s.effect" % rid, str(reff.get("status", "")))

	for en in enemies_list:
		var eid: String = str(en.get("id", ""))
		for res_t in en.get("resistances", []):
			_check_element_type(errors, "enemy:%s.resistances" % eid, str(res_t))
		for step in en.get("intent_pattern", []):
			_check_tag_list(errors, "enemy:%s.intent.%s" % [eid, str(step.get("name", ""))], step.get("tags", []))
			_check_element_type(errors, "enemy:%s.intent.%s" % [eid, str(step.get("name", ""))], str(step.get("damage_type", "")))
			for eff in step.get("effects", []):
				if eff is Dictionary:
					_check_element_type(errors, "enemy:%s.intent.effect" % eid, str(eff.get("damage_type", "")))
					if str(eff.get("type", "")) == "apply_status":
						_check_status_id(errors, "enemy:%s.intent.effect" % eid, str(eff.get("status", "")))

	for ach in achievements:
		var aid: String = str(ach.get("id", ""))
		_check_tag_list(errors, "achievement:%s" % aid, ach.get("tags", []))

	for p in pillars_list:
		var pid: String = str(p.get("id", ""))
		_check_tag_list(errors, "pillar:%s.dominant_tag" % pid, [p.get("dominant_tag", "")])
		var seeds: Dictionary = p.get("seeded_tags_per_point", {})
		_check_tag_list(errors, "pillar:%s.seeded_tags" % pid, seeds.keys())
		var pp: Dictionary = p.get("primary_passive", {})
		_check_tag_list(errors, "pillar:%s.primary_passive" % pid, pp.get("tags", []))
		var cap: Dictionary = p.get("specialist_capstone", {})
		_check_tag_list(errors, "pillar:%s.capstone" % pid, cap.get("tags", []))
		for sid in p.get("starter_skills", []):
			if not skills_by_id.has(str(sid)):
				errors.append("pillar:%s references unknown starter skill '%s'" % [pid, str(sid)])

	for hyb in hybrid_perks:
		var hid: String = str(hyb.get("id", ""))
		_check_tag_list(errors, "hybrid:%s" % hid, hyb.get("tags", []))
		if hyb.has("condition") and hyb["condition"] is Dictionary and hyb["condition"].has("status"):
			_check_status_id(errors, "hybrid:%s.condition" % hid, str(hyb["condition"]["status"]))

	return errors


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
