class_name CombatManager
extends Node
## Orchestrates free exploration, multi-floor descent, JSON autosave/load,
## seamless transition into 4-phase isometric grid combat, targeted tile summoning,
## PF2e non-split Free Step (works at 0 AP), reward/level-up drafts, and keyboard hotkeys.

const SAVE_PATH: String = "user://save_run.json"

@export var instant_mode: bool = false

var evo: EvolutionSystem
var resolver: EffectResolver


func _ready() -> void:
	if not DataLoader.loaded:
		DataLoader.load_all()
	evo = EvolutionSystem.new(DataLoader, GameState)
	resolver = EffectResolver.new(DataLoader, GameState, evo)
	if GameState.selected_party_ids.is_empty():
		GameState.selected_party_ids = DataLoader.default_party.duplicate()
	start_new_run()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_log"):
		GameState.log_toggle_requested.emit()
		get_viewport().set_input_as_handled()
		return

	if GameState.modal_open or GameState.is_busy or GameState.outcome != "":
		return

	if event.is_action_pressed("cancel_action"):
		if not GameState.pending_skill.is_empty():
			cancel_pending_skill()
			get_viewport().set_input_as_handled()
		return

	if GameState.mode == "explore":
		if event.is_action_pressed("move_up"):
			step_exploration(0, -1)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("move_down"):
			step_exploration(0, 1)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("move_left"):
			step_exploration(-1, 0)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("move_right"):
			step_exploration(1, 0)
			get_viewport().set_input_as_handled()
		return

	# Combat hotkeys: Space = End Turn, Tab = Next Living Hero, 1-9 = Cast/Arm Skill
	if GameState.mode == "combat" and GameState.phase == "PLAYER":
		if event.is_action_pressed("end_turn"):
			end_player_turn()
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("next_hero"):
			cycle_active_hero()
			get_viewport().set_input_as_handled()
			return
		if event is InputEventKey:
			var ke := event as InputEventKey
			if ke.pressed and not ke.echo and ke.keycode >= KEY_1 and ke.keycode <= KEY_9:
				var slot_idx: int = int(ke.keycode) - int(KEY_1)
				var hero := GameState.get_hero_by_uid(GameState.active_hero_uid)
				var skills: Array = hero.get("skills", [])
				if slot_idx >= 0 and slot_idx < skills.size():
					handle_skill_button_click(str(hero["uid"]), str(skills[slot_idx]))
					get_viewport().set_input_as_handled()


func cycle_active_hero() -> void:
	var living: Array = GameState.get_living_heroes()
	if living.is_empty():
		return
	var cur_idx: int = -1
	for i in range(living.size()):
		if str(living[i]["uid"]) == GameState.active_hero_uid:
			cur_idx = i
			break
	var next_hero: Dictionary = living[(cur_idx + 1) % living.size()]
	select_active_hero(str(next_hero["uid"]))


func _wait_seconds(sec: float) -> void:
	if instant_mode or sec <= 0.0 or not is_inside_tree():
		return
	await get_tree().create_timer(sec).timeout


# ==============================================================================
# 1. RUN INITIALIZATION, MULTI-FLOOR DESCENT & SAVE/LOAD
# ==============================================================================

func _load_floor(index: int, preserve_party: bool) -> void:
	GameState.floor_index = clampi(index, 0, maxi(0, DataLoader.floors.size() - 1))
	GameState.floor_data = DataLoader.floors[GameState.floor_index] if not DataLoader.floors.is_empty() else {}
	GameState.grid_rows = GameState.floor_data.get("grid", [])
	GameState.grid_h = GameState.grid_rows.size()
	GameState.grid_w = str(GameState.grid_rows[0]).length() if GameState.grid_h > 0 else 0

	GameState.mode = "explore"
	GameState.cleared_encounters.clear()
	GameState.active_encounter = {}
	GameState.boss_defeated = false
	GameState.explored_tiles.clear()
	GameState.visible_tiles.clear()
	GameState.enemies.clear()
	GameState.pending_skill.clear()
	GameState.is_busy = false

	GameState.interactables.clear()
	for raw_item in GameState.floor_data.get("interactables", []):
		var copy: Dictionary = raw_item.duplicate(true)
		copy["used"] = false
		GameState.interactables.append(copy)

	var spawn: Dictionary = GameState.floor_data.get("spawn", {"x": 2, "y": 2})
	var sx: int = int(spawn.get("x", 2))
	var sy: int = int(spawn.get("y", 2))
	var spawn_trail: Array[Vector2i] = [
		Vector2i(sx, sy),
		Vector2i(maxi(1, sx - 1), sy),
		Vector2i(sx, maxi(1, sy - 1))
	]

	if preserve_party:
		for idx in range(GameState.heroes.size()):
			var hero: Dictionary = GameState.heroes[idx]
			var pos: Vector2i = spawn_trail[idx] if idx < spawn_trail.size() else Vector2i(sx, sy)
			if not GridUtils.is_tile_walkable(GameState, pos.x, pos.y):
				pos = Vector2i(sx, sy)
			hero["x"] = pos.x
			hero["y"] = pos.y
			hero["block"] = 0
			hero["statuses"] = {}
			hero["free_move_used"] = false
		for minion in GameState.minions:
			var spot := GridUtils.find_nearest_free_tile(GameState, sx, sy, str(minion["uid"]))
			minion["x"] = spot.x
			minion["y"] = spot.y
	else:
		GameState.heroes.clear()
		for idx in range(GameState.selected_party_builds.size()):
			var spec: Dictionary = GameState.selected_party_builds[idx]
			var pos: Vector2i = spawn_trail[idx] if idx < spawn_trail.size() else Vector2i(sx, sy)
			if not GridUtils.is_tile_walkable(GameState, pos.x, pos.y):
				pos = Vector2i(sx, sy)
			var hero_dict: Dictionary = CrawlerBuilder.instantiate_hero(DataLoader, spec, idx, pos)
			GameState.heroes.append(hero_dict)

	GameState.active_hero_uid = str(GameState.heroes[0]["uid"]) if not GameState.heroes.is_empty() else ""
	GridUtils.update_visibility(GameState)
	GameState.camera_focus_requested.emit(Vector2(float(sx), float(sy)), true)


func _normalize_party_selection(custom_party: Array) -> void:
	var builds: Array = []
	var ids: Array = []
	for entry in custom_party:
		if entry is Dictionary:
			var norm: Dictionary = CrawlerBuilder.normalize_and_autofill_build(DataLoader, entry)
			builds.append(norm)
			var pid: String = str(norm.get("preset_id", ""))
			ids.append(pid if pid != "" else "custom")
		else:
			var preset_id: String = str(entry)
			var spec: Dictionary = CrawlerBuilder.preset_to_build_spec(DataLoader, preset_id)
			if not spec.is_empty():
				builds.append(spec)
				ids.append(preset_id)
	if not builds.is_empty():
		GameState.selected_party_builds = builds
		GameState.selected_party_ids = ids


func start_new_run(custom_party: Array = []) -> void:
	if not custom_party.is_empty():
		_normalize_party_selection(custom_party)
	elif GameState.selected_party_builds.is_empty():
		var src_ids: Array = GameState.selected_party_ids if not GameState.selected_party_ids.is_empty() else DataLoader.default_party
		_normalize_party_selection(src_ids)

	GameState.combat_run_id += 1
	GameState.explore_walk_token += 1

	GameState.viewers = 420
	GameState.unlocked_achievements.clear()
	GameState.relics.clear()
	GameState.total_turns = 0
	GameState.turn = 1
	GameState.phase = "UPKEEP"
	GameState.ap = GameState.base_ap
	GameState.reward_choices.clear()
	GameState.reward_reason = ""
	GameState.last_revived_heroes.clear()
	GameState.level_up_queue.clear()
	GameState.active_level_up_hero_uid = ""
	GameState.active_level_up_choices.clear()
	GameState.modal_open = false
	GameState.minions.clear()
	GameState.outcome = ""
	GameState.last_effect_target = {}
	GameState.last_overheal = 0
	GameState.last_trigger_killer = {}
	GameState.active_passive_locks.clear()
	GameState.active_relic_locks.clear()
	GameState.clear_trigger_counts(true)
	GameState.suppress_death_triggers = false

	_load_floor(0, false)

	GameState.clear_log()
	GameState.append_log(
		"LIVE BROADCAST — %s: %s" % [GameState.floor_data.get("name", "Floor 1"), GameState.floor_data.get("subtitle", "")],
		"system"
	)
	var names: Array[String] = []
	for h in GameState.heroes:
		names.append(str(h["name"]))
	GameState.append_log(
		"Squad deployed (%s). WASD/Click to explore; 1-9 skills, Tab next hero, Space End Turn, L toggle log." % ", ".join(names),
		"normal"
	)
	GameState.notify_state_changed()


func descend_to_next_floor() -> bool:
	if GameState.floor_index + 1 >= DataLoader.floors.size():
		return false
	GameState.explore_walk_token += 1
	GameState.combat_run_id += 1
	_load_floor(GameState.floor_index + 1, true)
	GameState.append_log(
		"=== DESCENDED TO %s — %s ===" % [GameState.floor_data.get("name", "Next Floor"), GameState.floor_data.get("subtitle", "")],
		"system"
	)
	GameState.sfx_requested.emit("achievement")
	save_run()
	GameState.notify_state_changed()
	return true


func has_saved_run(path: String = SAVE_PATH) -> bool:
	return FileAccess.file_exists(path)


func save_run(path: String = SAVE_PATH) -> bool:
	var explored_arr: Array = []
	for pt in GameState.explored_tiles.keys():
		if pt is Vector2i:
			explored_arr.append([pt.x, pt.y])
	var relic_ids: Array[String] = []
	for r in GameState.relics:
		relic_ids.append(str(r["id"]))

	var payload := {
		"version": 2,
		"floor_index": GameState.floor_index,
		"selected_party_ids": GameState.selected_party_ids,
		"selected_party_builds": GameState.selected_party_builds,
		"heroes": GameState.heroes,
		"minions": GameState.minions,
		"relic_ids": relic_ids,
		"cleared_encounters": GameState.cleared_encounters.keys(),
		"boss_defeated": GameState.boss_defeated,
		"interactables": GameState.interactables,
		"explored_tiles": explored_arr,
		"unlocked_achievements": GameState.unlocked_achievements.keys(),
		"viewers": GameState.viewers,
		"total_turns": GameState.total_turns,
		"level_up_queue": GameState.level_up_queue
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(payload))
	f.close()
	return true


func _normalize_hero_after_load(hero: Dictionary, save_version: int) -> void:
	for int_key in ["level", "xp", "hp", "max_hp", "move_range", "power_bonus", "start_block_bonus", "block", "x", "y"]:
		if hero.has(int_key):
			hero[int_key] = int(hero[int_key])
	if hero.has("cooldowns") and hero["cooldowns"] is Dictionary:
		for sk in hero["cooldowns"].keys():
			hero["cooldowns"][sk] = int(hero["cooldowns"][sk])
	if hero.has("statuses") and hero["statuses"] is Dictionary:
		for sk in hero["statuses"].keys():
			hero["statuses"][sk] = int(hero["statuses"][sk])
	if hero.has("tracker") and hero["tracker"] is Dictionary:
		var tr: Dictionary = hero["tracker"]
		if tr.has("tags") and tr["tags"] is Dictionary:
			for tk in tr["tags"].keys():
				tr["tags"][tk] = int(tr["tags"][tk])
		if tr.has("milestones") and tr["milestones"] is Dictionary:
			for mk in tr["milestones"].keys():
				tr["milestones"][mk] = int(tr["milestones"][mk])

	# v1 -> v2 migration: wrap singular passive into passives[] and backfill pillar metadata
	if not hero.has("passives") or not (hero["passives"] is Array) or hero["passives"].is_empty():
		var leg: Dictionary = hero.get("passive", {})
		if not leg.is_empty():
			var wrapped: Dictionary = leg.duplicate(true)
			if not wrapped.has("id"):
				wrapped["id"] = "pas_legacy_%s" % str(hero.get("class_id", "hero"))
			if not wrapped.has("tags"):
				wrapped["tags"] = []
			hero["passives"] = [wrapped]
		else:
			hero["passives"] = []
	if save_version < 2 or not hero.has("pillar_weights"):
		var cid: String = str(hero.get("class_id", ""))
		var spec: Dictionary = CrawlerBuilder.preset_to_build_spec(DataLoader, cid)
		if not spec.is_empty():
			var prev: Dictionary = CrawlerBuilder.compute_preview(DataLoader, spec)
			hero["pillar_weights"] = prev["pillar_weights"]
			hero["pillar_seed_tags"] = prev["pillar_seed_tags"]
			hero["build_spec"] = spec
			if not hero.has("emergent_title"):
				hero["emergent_title"] = str(hero.get("name", prev["emergent_title"]))
			if not hero.has("subtitle"):
				hero["subtitle"] = str(hero.get("title", prev["subtitle"]))
	if not hero.has("emergent_title"):
		hero["emergent_title"] = str(hero.get("name", "Crawler"))
	if not hero.has("subtitle"):
		hero["subtitle"] = str(hero.get("title", ""))


func load_saved_run(path: String = SAVE_PATH) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var raw_text: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		return false
	var data: Dictionary = parsed
	var save_version: int = int(data.get("version", 1))

	GameState.combat_run_id += 1
	GameState.explore_walk_token += 1
	GameState.selected_party_ids = data.get("selected_party_ids", DataLoader.default_party).duplicate()
	if data.has("selected_party_builds") and data["selected_party_builds"] is Array and not data["selected_party_builds"].is_empty():
		_normalize_party_selection(data["selected_party_builds"])
	else:
		_normalize_party_selection(GameState.selected_party_ids)

	_load_floor(int(data.get("floor_index", 0)), false)

	GameState.heroes = data.get("heroes", []).duplicate(true)
	for h in GameState.heroes:
		if h is Dictionary:
			_normalize_hero_after_load(h, save_version)

	GameState.minions = data.get("minions", []).duplicate(true)
	for m in GameState.minions:
		if m is Dictionary:
			for ik in ["attack", "attack_range", "x", "y"]:
				if m.has(ik):
					m[ik] = int(m[ik])

	GameState.interactables = data.get("interactables", GameState.interactables).duplicate(true)
	for it in GameState.interactables:
		if it is Dictionary:
			for ik in ["x", "y", "viewers_bonus", "xp_reward"]:
				if it.has(ik):
					it[ik] = int(it[ik])

	GameState.boss_defeated = bool(data.get("boss_defeated", false))
	GameState.viewers = int(data.get("viewers", 420))
	GameState.total_turns = int(data.get("total_turns", 0))
	GameState.level_up_queue = data.get("level_up_queue", []).duplicate()
	GameState.outcome = ""
	GameState.modal_open = false
	GameState.clear_trigger_counts(true)

	GameState.cleared_encounters.clear()
	for cid in data.get("cleared_encounters", []):
		GameState.cleared_encounters[str(cid)] = true

	GameState.unlocked_achievements.clear()
	for aid in data.get("unlocked_achievements", []):
		GameState.unlocked_achievements[str(aid)] = true

	GameState.relics.clear()
	for rid in data.get("relic_ids", []):
		var r_obj: Dictionary = DataLoader.relics_by_id.get(str(rid), {})
		if not r_obj.is_empty():
			GameState.relics.append(r_obj)

	GameState.explored_tiles.clear()
	for pair in data.get("explored_tiles", []):
		if pair is Array and pair.size() >= 2:
			GameState.explored_tiles[Vector2i(int(pair[0]), int(pair[1]))] = true

	var leader := GameState.get_party_leader()
	GameState.active_hero_uid = str(leader.get("uid", ""))
	GridUtils.update_visibility(GameState)
	if not leader.is_empty():
		GameState.camera_focus_requested.emit(Vector2(float(leader["x"]), float(leader["y"])), true)

	GameState.append_log("Loaded saved run (v%d) on %s." % [save_version, str(GameState.floor_data.get("name", "Floor 1"))], "system")
	GameState.notify_state_changed()
	return true


# ==============================================================================
# 2. FREE EXPLORATION
# ==============================================================================

func _position_followers_and_pets_after_leader_move(prev_leader_x: int, prev_leader_y: int) -> void:
	var living_heroes := GameState.get_living_heroes()
	if living_heroes.is_empty():
		return
	var leader: Dictionary = living_heroes[0]

	var prev_hero_positions: Dictionary = {}
	for h in living_heroes:
		prev_hero_positions[str(h["uid"])] = Vector2i(int(h["x"]), int(h["y"]))
	prev_hero_positions[str(leader["uid"])] = Vector2i(prev_leader_x, prev_leader_y)

	var lead_prev := Vector2i(prev_leader_x, prev_leader_y)
	for i in range(1, living_heroes.size()):
		var comp: Dictionary = living_heroes[i]
		var old_pos := Vector2i(int(comp["x"]), int(comp["y"]))
		if GridUtils.is_tile_walkable(GameState, lead_prev.x, lead_prev.y):
			comp["x"] = lead_prev.x
			comp["y"] = lead_prev.y
		lead_prev = old_pos

	var pets_by_owner: Dictionary = {}
	for m in GameState.minions:
		var okey: String = str(m.get("owner_uid", ""))
		if okey.is_empty():
			okey = str(leader["uid"])
		if not pets_by_owner.has(okey):
			pets_by_owner[okey] = []
		pets_by_owner[okey].append(m)

	for owner_uid in pets_by_owner.keys():
		var owner: Dictionary = GameState.get_hero_by_uid(str(owner_uid))
		if owner.is_empty() or int(owner.get("hp", 0)) <= 0:
			owner = leader
		var anchor: Vector2i = prev_hero_positions.get(str(owner["uid"]), Vector2i(int(owner["x"]), int(owner["y"])))
		for pet in pets_by_owner[owner_uid]:
			var old_pet := Vector2i(int(pet["x"]), int(pet["y"]))
			if GridUtils.manhattan_dist(old_pet, Vector2i(int(owner["x"]), int(owner["y"]))) > 1 and GridUtils.is_tile_walkable(GameState, anchor.x, anchor.y):
				pet["x"] = anchor.x
				pet["y"] = anchor.y
			anchor = old_pet


func step_exploration(dx: int, dy: int) -> bool:
	if GameState.mode != "explore" or GameState.is_busy or GameState.outcome != "" or GameState.modal_open:
		return false
	var leader := GameState.get_party_leader()
	if leader.is_empty():
		return false

	var nx: int = int(leader["x"]) + dx
	var ny: int = int(leader["y"]) + dy
	if not GridUtils.is_tile_walkable(GameState, nx, ny):
		return false

	var prev_x: int = int(leader["x"])
	var prev_y: int = int(leader["y"])
	leader["x"] = nx
	leader["y"] = ny

	_position_followers_and_pets_after_leader_move(prev_x, prev_y)
	GridUtils.update_visibility(GameState)
	GameState.camera_focus_requested.emit(Vector2(float(nx), float(ny)), false)
	GameState.sfx_requested.emit("step")

	for item in GameState.interactables:
		if int(item["x"]) == nx and int(item["y"]) == ny and not bool(item.get("used", false)):
			handle_interactable(item)
			GameState.notify_state_changed()
			return true

	var stairs: Dictionary = GameState.floor_data.get("stairs", {})
	if not stairs.is_empty() and nx == int(stairs["x"]) and ny == int(stairs["y"]):
		if GameState.boss_defeated:
			if GameState.floor_index + 1 < DataLoader.floors.size():
				descend_to_next_floor()
			else:
				GameState.outcome = "victory"
				GameState.modal_open = true
				GameState.outcome_modal_requested.emit("victory")
		else:
			GameState.append_log(
				"The Stairwell Down is sealed by broadcast security! Defeat this floor's Boss first.",
				"status"
			)
			GameState.floater_requested.emit(Vector2i(nx, ny), "Boss Locked!", Color("#e05a47"))
		GameState.notify_state_changed()
		return true

	var triggered := find_triggered_encounter(nx, ny)
	if not triggered.is_empty():
		enter_grid_combat(triggered)
		return true

	GameState.notify_state_changed()
	return true


func auto_walk_exploration_to(target_x: int, target_y: int) -> void:
	if GameState.mode != "explore" or GameState.is_busy or GameState.outcome != "" or GameState.modal_open:
		return
	var leader := GameState.get_party_leader()
	if leader.is_empty():
		return

	var path := GridUtils.find_shortest_path(
		GameState,
		Vector2i(int(leader["x"]), int(leader["y"])),
		Vector2i(target_x, target_y),
		false
	)
	if path.is_empty():
		return

	GameState.explore_walk_token += 1
	var token: int = GameState.explore_walk_token

	for step_pos in path:
		if token != GameState.explore_walk_token or GameState.mode != "explore" or GameState.modal_open:
			break
		var cur_leader := GameState.get_party_leader()
		var dx: int = step_pos.x - int(cur_leader["x"])
		var dy: int = step_pos.y - int(cur_leader["y"])
		step_exploration(dx, dy)
		if GameState.mode != "explore" or GameState.modal_open:
			break
		await _wait_seconds(0.11)


func handle_interactable(item: Dictionary) -> void:
	item["used"] = true
	var v_bonus: int = int(item.get("viewers_bonus", 0))
	if v_bonus > 0:
		evo.add_viewers(v_bonus)
	var xp_rew: int = int(item.get("xp_reward", 0))
	if xp_rew > 0:
		evo.award_party_xp(xp_rew, str(item.get("name", "")))

	var kind: String = str(item.get("kind", ""))
	var pos := Vector2i(int(item["x"]), int(item["y"]))

	if kind == "prop":
		GameState.append_log("[Inspect] %s: %s" % [item.get("name", ""), item.get("text", "")], "broadcast")
		GameState.floater_requested.emit(pos, "+%d XP" % (xp_rew if xp_rew > 0 else 10), Color("#7eb2a8"))
		evo.process_pending_level_up()
		return

	if kind == "campfire":
		var healed: Array[String] = []
		for hero in GameState.heroes:
			if int(hero["hp"]) <= 0:
				hero["hp"] = maxi(1, int(roundf(float(hero["max_hp"]) * DataLoader.revive_hp_ratio)))
			var amt: int = int(roundf(float(hero["max_hp"]) * DataLoader.campfire_heal_ratio))
			var before: int = int(hero["hp"])
			hero["hp"] = mini(int(hero["max_hp"]), before + amt)
			healed.append("%s +%d HP" % [hero["name"], int(hero["hp"]) - before])
		GameState.append_log("[Safe Room] %s: %s (%s)" % [item.get("name", ""), item.get("text", ""), ", ".join(healed)], "heal")
		GameState.floater_requested.emit(pos, "Rested +40% HP", Color("#52b788"))
		GameState.sfx_requested.emit("heal")
		evo.process_pending_level_up()
		return

	if kind == "sponsor_box":
		GameState.append_log("[Sponsor Box] %s: %s" % [item.get("name", ""), item.get("text", "")], "relic")
		evo.trigger_achievement("on_sponsor_box")
		GameState.reward_choices = pick_random_unowned_relics(DataLoader.reward_relic_choices)
		GameState.reward_reason = "%s opened! Draft 1 Relic or Rest at Campfire." % str(item.get("name", "Sponsor Box"))
		GameState.modal_open = true
		GameState.reward_modal_requested.emit()


func find_triggered_encounter(x: int, y: int) -> Dictionary:
	for enc in GameState.floor_data.get("encounters", []):
		if GameState.cleared_encounters.has(str(enc["id"])):
			continue
		for t in enc.get("trigger_tiles", []):
			if int(t["x"]) == x and int(t["y"]) == y:
				return enc
		for sp in enc.get("spawns", []):
			if GridUtils.chebyshev_dist(Vector2i(x, y), Vector2i(int(sp["x"]), int(sp["y"]))) <= 2:
				return enc
	return {}


# ==============================================================================
# 3. SEAMLESS TRANSITION INTO ISOMETRIC GRID COMBAT
# ==============================================================================

func enter_grid_combat(encounter: Dictionary) -> void:
	GameState.explore_walk_token += 1
	GameState.combat_run_id += 1
	var run_id: int = GameState.combat_run_id

	GameState.mode = "combat"
	GameState.active_encounter = encounter
	GameState.turn = 1
	GameState.total_turns += 1
	GameState.phase = "UPKEEP"
	GameState.ap = GameState.base_ap
	GameState.pending_skill.clear()
	GameState.is_busy = false
	GameState.last_effect_target = {}
	GameState.last_overheal = 0
	GameState.last_trigger_killer = {}
	GameState.active_passive_locks.clear()
	GameState.active_relic_locks.clear()
	GameState.clear_trigger_counts(true)
	GameState.suppress_death_triggers = false

	var counts: Dictionary = {}
	var spawns: Array = encounter.get("spawns", [])
	for sp in spawns:
		var eid: String = str(sp["enemy_id"])
		counts[eid] = int(counts.get(eid, 0)) + 1

	var seen: Dictionary = {}
	GameState.enemies.clear()
	for idx in range(spawns.size()):
		var sp: Dictionary = spawns[idx]
		var eid: String = str(sp["enemy_id"])
		var tmpl: Dictionary = DataLoader.enemies_by_id.get(eid, {})
		if tmpl.is_empty():
			continue
		seen[eid] = int(seen.get(eid, 0)) + 1
		var suffix: String = " %s" % char(64 + int(seen[eid])) if int(counts[eid]) > 1 else ""
		GameState.enemies.append({
			"uid": "enemy_%d" % idx,
			"team": "enemy",
			"enemy_id": eid,
			"sprite_id": eid,
			"name": "%s%s" % [tmpl["name"], suffix],
			"is_boss": bool(tmpl.get("is_boss", false)),
			"hp": int(tmpl["max_hp"]),
			"max_hp": int(tmpl["max_hp"]),
			"xp_reward": int(tmpl.get("xp_reward", 20)),
			"move_range": int(tmpl.get("move_range", 3)),
			"resistances": tmpl.get("resistances", []).duplicate(),
			"block": 0,
			"gained_block_this_phase": false,
			"statuses": {},
			"intent_pattern": tmpl.get("intent_pattern", []).duplicate(true),
			"intent_index": 0,
			"telegraphed_intent": {},
			"x": int(sp["x"]),
			"y": int(sp["y"])
		})

	var leader := GameState.get_party_leader()
	var bounds: Dictionary = encounter.get("bounds", {"x1": 2, "y1": 2, "x2": 6, "y2": 6})
	var anchor_x: int = int(leader.get("x", bounds["x1"]))
	var anchor_y: int = int(leader.get("y", bounds["y1"]))

	GameState.combat_start_hp.clear()
	for hero in GameState.heroes:
		hero["block"] = 0
		hero["statuses"] = {}
		hero["free_move_used"] = false
		GameState.combat_start_hp[str(hero["uid"])] = int(hero["hp"])
		for sid in hero["cooldowns"].keys():
			hero["cooldowns"][sid] = 0

	var living_heroes := GameState.get_living_heroes()
	for i in range(living_heroes.size()):
		var h: Dictionary = living_heroes[i]
		if i == 0:
			if GridUtils.is_tile_occupied(GameState, int(h["x"]), int(h["y"]), str(h["uid"])):
				var spot := GridUtils.find_nearest_free_tile(GameState, anchor_x, anchor_y, str(h["uid"]))
				h["x"] = spot.x
				h["y"] = spot.y
		else:
			var spot := GridUtils.find_nearest_free_tile(GameState, anchor_x, anchor_y, str(h["uid"]))
			h["x"] = spot.x
			h["y"] = spot.y

	for minion in GameState.minions:
		var owner := GameState.get_hero_by_uid(str(minion.get("owner_uid", "")))
		if owner.is_empty() or int(owner.get("hp", 0)) <= 0:
			owner = living_heroes[0] if not living_heroes.is_empty() else {}
		if not owner.is_empty():
			var spot := GridUtils.find_nearest_free_tile(GameState, int(owner["x"]), int(owner["y"]), str(minion["uid"]))
			minion["x"] = spot.x
			minion["y"] = spot.y

	GameState.active_hero_uid = str(living_heroes[0]["uid"]) if not living_heroes.is_empty() else ""
	GridUtils.update_visibility(GameState)

	if encounter.has("bounds"):
		var b: Dictionary = encounter["bounds"]
		var cx: float = (float(b["x1"]) + float(b["x2"])) * 0.5
		var cy: float = (float(b["y1"]) + float(b["y2"])) * 0.5
		GameState.camera_focus_requested.emit(Vector2(cx, cy), false)

	var tag: String = str(GameState.ROOM_TYPE_LABELS.get(encounter.get("type", ""), encounter.get("type", "")))
	GameState.append_log("=== COMBAT GRID ENGAGED: %s (%s) ===" % [encounter.get("name", "Room"), tag], "system")
	evo.trigger_achievement("on_combat_engaged")
	GameState.notify_state_changed()

	run_upkeep_phase(run_id)


# ==============================================================================
# 4. STRICT 4-PHASE COMBAT LOOP (UPKEEP -> PLAYER -> MINION -> ENEMY)
# ==============================================================================

func pick_random_unowned_relics(count: int) -> Array:
	var pool: Array = []
	for r in DataLoader.relics_list:
		if not GameState.has_relic(str(r["id"])):
			pool.append(r)
	pool.shuffle()
	if pool.size() > count:
		pool.resize(count)
	return pool


func _revive_fallen_heroes_post_room() -> void:
	var revived: Array[String] = []
	for hero in GameState.heroes:
		hero["block"] = 0
		hero["statuses"] = {}
		if int(hero["hp"]) <= 0:
			var revive_hp: int = maxi(1, int(roundf(float(hero["max_hp"]) * DataLoader.revive_hp_ratio)))
			hero["hp"] = revive_hp
			revived.append("%s (%d HP)" % [hero["name"], revive_hp])
	GameState.last_revived_heroes = revived
	if not revived.is_empty():
		GameState.append_log(
			"Fallen crawlers revived at %d%% Max HP: %s." % [int(roundf(DataLoader.revive_hp_ratio * 100.0)), ", ".join(revived)],
			"heal"
		)


func check_combat_outcome() -> bool:
	if GameState.mode != "combat" or GameState.outcome != "":
		return true

	var heroes_alive: bool = not GameState.get_living_heroes().is_empty()
	var enemies_alive: bool = not GameState.get_living_enemies().is_empty()

	if not enemies_alive:
		var enc: Dictionary = GameState.active_encounter
		GameState.is_busy = false
		GameState.pending_skill.clear()
		if not enc.is_empty():
			GameState.cleared_encounters[str(enc["id"])] = true

		var is_boss: bool = str(enc.get("type", "")) == "boss"
		var is_final_floor: bool = (GameState.floor_index >= DataLoader.floors.size() - 1)
		GameState.append_log("Encounter Cleared: %s on Turn %d!" % [enc.get("name", "Room"), GameState.turn], "system")

		# Outcome-based tag achievements evaluated BEFORE post-room revive!
		var survived_low_hp: bool = false
		var flawless: bool = true
		for h in GameState.heroes:
			var h_hp: int = int(h["hp"])
			var h_max: int = maxi(1, int(h["max_hp"]))
			if h_hp > 0 and (float(h_hp) / float(h_max)) <= 0.25:
				survived_low_hp = true
			var start_hp: int = int(GameState.combat_start_hp.get(str(h["uid"]), h_max))
			if h_hp < start_hp:
				flawless = false
		if survived_low_hp:
			evo.trigger_achievement("on_survive_low_hp")
		if flawless and not GameState.heroes.is_empty():
			evo.trigger_achievement("on_flawless_victory")
		if GameState.turn <= 3:
			evo.trigger_achievement("on_fast_clear")
		if GameState.minions.size() >= 3:
			evo.trigger_achievement("on_swarm_victory")

		_revive_fallen_heroes_post_room()
		GameState.mode = "explore"
		GameState.active_encounter = {}
		GameState.enemies.clear()
		GameState.clear_trigger_counts(true)

		var leader := GameState.get_party_leader()
		if not leader.is_empty():
			GameState.camera_focus_requested.emit(Vector2(float(leader["x"]), float(leader["y"])), false)
		GridUtils.update_visibility(GameState)

		if is_boss:
			GameState.boss_defeated = true
			evo.trigger_achievement("on_boss_defeated")
			if is_final_floor:
				GameState.outcome = "victory"
				GameState.modal_open = true
				GameState.notify_state_changed()
				GameState.outcome_modal_requested.emit("victory")
				return true
			GameState.append_log("Floor Boss defeated! The Stairwell Down (>) is now unlocked — step onto it to descend!", "relic")

		save_run()
		GameState.reward_choices = pick_random_unowned_relics(DataLoader.reward_relic_choices)
		GameState.reward_reason = "%s cleared! Draft 1 Relic or Rest at Campfire before resuming exploration." % str(enc.get("name", "Encounter"))
		GameState.modal_open = true
		GameState.notify_state_changed()
		GameState.reward_modal_requested.emit()
		return true

	if not heroes_alive:
		GameState.outcome = "defeat"
		GameState.is_busy = false
		GameState.pending_skill.clear()
		GameState.modal_open = true
		GameState.append_log("Broadcast Cut: Party defeated in %s." % str(GameState.active_encounter.get("name", "Crypt")), "death")
		GameState.notify_state_changed()
		GameState.outcome_modal_requested.emit("defeat")
		return true

	return false


func _tick_start_of_turn_dots(unit: Dictionary) -> void:
	if unit.is_empty() or int(unit.get("hp", 0)) <= 0:
		return
	var statuses: Dictionary = unit["statuses"]
	for sdef in DataLoader.statuses_list:
		if str(sdef.get("tick_phase", "none")) != "upkeep":
			continue
		if int(unit["hp"]) <= 0:
			break
		var skey: String = str(sdef["id"])
		var stacks: int = int(statuses.get(skey, 0))
		if stacks <= 0:
			continue
		var dmg_per: int = int(sdef.get("damage_per_stack", 1))
		var decay_amt: int = int(sdef.get("decay_per_tick", 1)) if str(sdef.get("decay_phase", "")) == "upkeep" else 0
		if decay_amt > 0:
			statuses[skey] = stacks - decay_amt
			if int(statuses[skey]) <= 0:
				statuses.erase(skey)
		var label: String = str(sdef.get("label", skey))
		var dmg_type: String = str(sdef.get("damage_type", ""))
		var bypass: bool = bool(sdef.get("bypass_block", false))
		var col := Color(str(sdef.get("color", "#e57642")))
		resolver.inflict_raw_damage(
			{"name": label, "team": "status"},
			unit,
			stacks * dmg_per,
			{
				"bypass_block": bypass,
				"damage_type": dmg_type,
				"label": label,
				"color": col
			},
			{"source_type": "status", "tags": sdef.get("tags", []).duplicate(), "is_triggered": true, "depth": 0}
		)


func _lock_enemy_intent(enemy: Dictionary) -> void:
	if enemy.is_empty() or int(enemy.get("hp", 0)) <= 0:
		enemy["telegraphed_intent"] = {}
		return
	var pattern: Array = enemy.get("intent_pattern", [])
	if pattern.is_empty():
		enemy["telegraphed_intent"] = {}
		return
	var step: Dictionary = pattern[int(enemy["intent_index"]) % pattern.size()]
	var preview_hero_uid: String = ""
	var effects: Array = step.get("effects", [])
	if not effects.is_empty():
		var primary_target: String = str(effects[0].get("target", ""))
		if primary_target == "front_hero" or primary_target == "random_hero":
			var chosen := resolver.choose_hero_target(primary_target)
			preview_hero_uid = str(chosen.get("uid", ""))

	enemy["telegraphed_intent"] = {
		"name": str(step.get("name", "Attack")),
		"intent_type": str(step.get("intent_type", "attack")),
		"range": int(step.get("range", 1)),
		"summary": str(step.get("summary", "")),
		"tags": step.get("tags", []).duplicate(),
		"effects": effects,
		"preview_hero_uid": preview_hero_uid
	}


func run_upkeep_phase(run_id: int = -1) -> void:
	if run_id < 0:
		run_id = GameState.combat_run_id
	if run_id != GameState.combat_run_id or GameState.mode != "combat" or check_combat_outcome():
		return

	GameState.is_busy = true
	GameState.pending_skill.clear()
	GameState.phase = "UPKEEP"
	GameState.clear_trigger_counts(false)
	GameState.append_log("— Turn %d: UPKEEP —" % GameState.turn, "phase")

	GameState.ap = GameState.base_ap
	for h in GameState.heroes:
		h["free_move_used"] = false

	var combatants: Array = []
	combatants.append_array(GameState.heroes)
	combatants.append_array(GameState.enemies)
	for unit in combatants:
		if int(unit["hp"]) > 0:
			_tick_start_of_turn_dots(unit)
	if check_combat_outcome():
		return

	if GameState.turn == 1:
		for h in GameState.get_living_heroes():
			var s_blk: int = int(h.get("start_block_bonus", 0))
			if s_blk > 0:
				h["block"] = int(h["block"]) + s_blk
			resolver.trigger_hero_passives(h, "on_combat_start", h, {"source_type": "phase", "tags": [], "is_triggered": true, "depth": 0})
		resolver.trigger_relics("on_combat_start")
		if check_combat_outcome():
			return

	for h in GameState.get_living_heroes():
		resolver.trigger_hero_passives(h, "on_turn_start", h, {"source_type": "phase", "tags": [], "is_triggered": true, "depth": 0})
	resolver.trigger_relics("on_turn_start")
	if check_combat_outcome():
		return

	for enemy in GameState.enemies:
		_lock_enemy_intent(enemy)

	var active := GameState.get_hero_by_uid(GameState.active_hero_uid)
	if active.is_empty() or int(active.get("hp", 0)) <= 0:
		var living := GameState.get_living_heroes()
		GameState.active_hero_uid = str(living[0]["uid"]) if not living.is_empty() else ""

	GameState.notify_state_changed()
	await _wait_seconds(0.24)
	if run_id != GameState.combat_run_id or GameState.mode != "combat" or check_combat_outcome():
		return

	GameState.phase = "PLAYER"
	GameState.is_busy = false
	GameState.notify_state_changed()


## Moves a unit along steps allowing pass-through over allied tiles while guaranteeing
## the unit never stops on an occupied tile!
func _move_unit_along_steps(unit: Dictionary, steps: Array[Vector2i], step_delay: float = 0.085) -> void:
	var uid: String = str(unit.get("uid", ""))
	var team: String = str(unit.get("team", "hero"))
	# Trim trailing steps that are occupied so the final stopping tile is always unoccupied
	var valid_end: int = steps.size() - 1
	while valid_end >= 0:
		var ep: Vector2i = steps[valid_end]
		if GridUtils.is_tile_walkable(GameState, ep.x, ep.y) and not GridUtils.is_tile_occupied(GameState, ep.x, ep.y, uid):
			break
		valid_end -= 1
	if valid_end < 0:
		return

	for idx in range(valid_end + 1):
		var pos: Vector2i = steps[idx]
		if not GridUtils.is_tile_walkable(GameState, pos.x, pos.y):
			break
		if GridUtils.is_tile_blocked_for_traversal(GameState, pos.x, pos.y, team, uid):
			break
		unit["x"] = pos.x
		unit["y"] = pos.y
		GridUtils.update_visibility(GameState)
		GameState.sfx_requested.emit("step")
		GameState.notify_state_changed()
		await _wait_seconds(step_delay)


func end_player_turn() -> void:
	if GameState.mode != "combat" or GameState.phase != "PLAYER" or GameState.is_busy or GameState.outcome != "":
		return
	var run_id: int = GameState.combat_run_id

	cancel_pending_skill(false)
	GameState.is_busy = true

	# PHASE 3: MINION
	GameState.phase = "MINION"
	GameState.notify_state_changed()

	if not GameState.minions.is_empty():
		GameState.append_log("— Turn %d: MINION PHASE —" % GameState.turn, "phase")
		for minion in GameState.minions.duplicate():
			if run_id != GameState.combat_run_id or GameState.mode != "combat" or check_combat_outcome():
				return
			var living_enemies := GameState.get_living_enemies()
			if living_enemies.is_empty():
				break

			var m_pos := Vector2i(int(minion["x"]), int(minion["y"]))
			living_enemies.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return GridUtils.manhattan_dist(m_pos, Vector2i(int(a["x"]), int(a["y"]))) < GridUtils.manhattan_dist(m_pos, Vector2i(int(b["x"]), int(b["y"])))
			)
			var target_enemy: Dictionary = living_enemies[0]
			var t_pos := Vector2i(int(target_enemy["x"]), int(target_enemy["y"]))
			var atk_range: int = int(minion.get("attack_range", 1))
			var behavior: String = str(minion.get("ai_behavior", "rush_nearest"))
			var dist_to_target: int = GridUtils.manhattan_dist(m_pos, t_pos)

			if behavior == "kite_and_shoot" and dist_to_target <= 1:
				var candidates: Array[Vector2i] = []
				for d in GridUtils.CARDINAL_DIRS:
					var cand: Vector2i = m_pos + d
					if GridUtils.is_tile_walkable(GameState, cand.x, cand.y) and not GridUtils.is_tile_occupied(GameState, cand.x, cand.y, str(minion["uid"])):
						var new_d: int = GridUtils.manhattan_dist(cand, t_pos)
						if new_d > dist_to_target and new_d <= atk_range:
							candidates.append(cand)
				if not candidates.is_empty():
					await _move_unit_along_steps(minion, [candidates[0]], 0.065)
					m_pos = Vector2i(int(minion["x"]), int(minion["y"]))
					dist_to_target = GridUtils.manhattan_dist(m_pos, t_pos)
			elif dist_to_target > atk_range:
				var path := GridUtils.find_shortest_path(GameState, m_pos, t_pos, true, str(minion["uid"]), true, "minion")
				if path.size() > 1:
					var max_walk: int = mini(4, path.size() - 1)
					var steps_needed: int = maxi(1, dist_to_target - atk_range)
					var walk_count: int = mini(max_walk, steps_needed)
					var walk_steps: Array[Vector2i] = []
					for i in range(walk_count):
						walk_steps.append(path[i])
					await _move_unit_along_steps(minion, walk_steps, 0.065)
					m_pos = Vector2i(int(minion["x"]), int(minion["y"]))
					dist_to_target = GridUtils.manhattan_dist(m_pos, t_pos)

			if dist_to_target <= maxi(2, atk_range):
				var eff_atk: int = GameState.get_effective_minion_attack(minion)
				GameState.lunge_triggered.emit(str(minion["uid"]), m_pos, t_pos)
				resolver.resolve_effect(minion, target_enemy, {
					"type": "damage",
					"damage_type": "necrotic",
					"value": eff_atk
				}, {"source_type": "minion", "tags": ["melee", "necrotic", "pet_synergy"], "is_triggered": false, "depth": 0})
			else:
				GameState.append_log("%s repositions toward %s." % [minion["name"], target_enemy["name"]], "summon")

			GameState.notify_state_changed()
			if check_combat_outcome():
				return
			await _wait_seconds(0.22)
	else:
		await _wait_seconds(0.10)

	if run_id != GameState.combat_run_id or GameState.mode != "combat" or check_combat_outcome():
		return

	# PHASE 4: ENEMY
	GameState.phase = "ENEMY"
	GameState.append_log("— Turn %d: ENEMY PHASE —" % GameState.turn, "phase")

	for enemy in GameState.enemies:
		enemy["block"] = 0
		enemy["gained_block_this_phase"] = false
	GameState.notify_state_changed()

	for enemy in GameState.enemies:
		if run_id != GameState.combat_run_id or GameState.mode != "combat" or check_combat_outcome():
			return
		if int(enemy["hp"]) <= 0:
			continue

		if enemy.get("telegraphed_intent", {}).is_empty():
			_lock_enemy_intent(enemy)
		var intent: Dictionary = enemy.get("telegraphed_intent", {})
		if intent.is_empty():
			continue

		var effects: Array = intent.get("effects", [])
		var primary_target: String = str(effects[0].get("target", "")) if not effects.is_empty() else ""
		var is_single_hero: bool = (primary_target == "front_hero" or primary_target == "random_hero")
		var is_all_heroes: bool = (primary_target == "all_heroes")

		var chosen_hero: Dictionary = {}
		var e_pos := Vector2i(int(enemy["x"]), int(enemy["y"]))
		if is_single_hero:
			chosen_hero = resolver.choose_hero_target(primary_target, str(intent.get("preview_hero_uid", "")))
		elif is_all_heroes:
			var living := GameState.get_living_heroes()
			living.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return GridUtils.manhattan_dist(e_pos, Vector2i(int(a["x"]), int(a["y"]))) < GridUtils.manhattan_dist(e_pos, Vector2i(int(b["x"]), int(b["y"])))
			)
			if not living.is_empty():
				chosen_hero = living[0]

		var req_range: int = int(intent.get("range", 0))
		if not chosen_hero.is_empty() and req_range > 0 and req_range < 50:
			var c_pos := Vector2i(int(chosen_hero["x"]), int(chosen_hero["y"]))
			if GridUtils.manhattan_dist(e_pos, c_pos) > req_range:
				var path := GridUtils.find_shortest_path(GameState, e_pos, c_pos, true, str(enemy["uid"]), true, "enemy")
				if path.size() > 1:
					var walk_count: int = mini(int(enemy.get("move_range", 3)), path.size() - 1)
					var steps: Array[Vector2i] = []
					for i in range(walk_count):
						steps.append(path[i])
					await _move_unit_along_steps(enemy, steps, 0.08)
					e_pos = Vector2i(int(enemy["x"]), int(enemy["y"]))

		var in_range: bool = (
			chosen_hero.is_empty()
			or req_range == 0
			or req_range >= 50
			or is_all_heroes
			or GridUtils.manhattan_dist(e_pos, Vector2i(int(chosen_hero["x"]), int(chosen_hero["y"]))) <= req_range
		)

		if in_range:
			if not chosen_hero.is_empty():
				GameState.lunge_triggered.emit(str(enemy["uid"]), e_pos, Vector2i(int(chosen_hero["x"]), int(chosen_hero["y"])))
			GameState.append_log("%s executes %s!" % [enemy["name"], intent["name"]], "enemy-hit")
			GameState.last_effect_target = {}
			var enemy_ctx: Dictionary = {
				"source_type": "enemy_intent",
				"tags": intent.get("tags", []).duplicate(),
				"is_triggered": false,
				"depth": 0
			}

			for eff in effects:
				var eff_t: String = str(eff.get("target", ""))
				if eff_t == "front_hero" or eff_t == "random_hero":
					var pref: String = str(chosen_hero.get("uid", intent.get("preview_hero_uid", "")))
					var target_hero := resolver.choose_hero_target(eff_t, pref)
					if not target_hero.is_empty():
						var explicit_eff: Dictionary = eff.duplicate(true)
						explicit_eff["target"] = "explicit"
						resolver.resolve_effect(enemy, target_hero, explicit_eff, enemy_ctx)
				else:
					resolver.resolve_effect(enemy, enemy, eff, enemy_ctx)
		else:
			GameState.append_log(
				"%s advances across the tiles toward %s (out of range for %s)!" % [enemy["name"], chosen_hero["name"], intent["name"]],
				"muted"
			)

		var pat_size: int = maxi(1, enemy.get("intent_pattern", []).size())
		enemy["intent_index"] = (int(enemy["intent_index"]) + 1) % pat_size
		GameState.notify_state_changed()

		if check_combat_outcome():
			return
		await _wait_seconds(0.30)

	if run_id != GameState.combat_run_id or GameState.mode != "combat" or check_combat_outcome():
		return

	# End-of-round cleanup
	for hero in GameState.heroes:
		hero["block"] = 0
	for enemy in GameState.enemies:
		if not bool(enemy.get("gained_block_this_phase", false)):
			enemy["block"] = 0
		enemy["gained_block_this_phase"] = false

	for hero in GameState.heroes:
		if int(hero["hp"]) <= 0:
			continue
		for sid in hero["cooldowns"].keys():
			if int(hero["cooldowns"][sid]) > 0:
				hero["cooldowns"][sid] = int(hero["cooldowns"][sid]) - 1

	var all_units: Array = []
	all_units.append_array(GameState.heroes)
	all_units.append_array(GameState.enemies)
	for u in all_units:
		if int(u["hp"]) <= 0:
			continue
		var st: Dictionary = u["statuses"]
		for sdef in DataLoader.statuses_list:
			if str(sdef.get("decay_phase", "")) != "end_of_round":
				continue
			var skey: String = str(sdef["id"])
			var cur_val: int = int(st.get(skey, 0))
			if cur_val > 0:
				var next_val: int = cur_val - int(sdef.get("decay_per_tick", 1))
				if next_val <= 0:
					st.erase(skey)
				else:
					st[skey] = next_val

	GameState.notify_state_changed()
	await _wait_seconds(0.14)
	if run_id != GameState.combat_run_id or GameState.mode != "combat" or check_combat_outcome():
		return

	GameState.turn += 1
	GameState.total_turns += 1
	run_upkeep_phase(run_id)


# ==============================================================================
# 5. COMBAT GRID TARGETING, PF2E FREE STEP (0 AP SAFE) & SKILL EXECUTION
# ==============================================================================

func get_skill_availability(hero: Dictionary, skill: Dictionary) -> Dictionary:
	if hero.is_empty() or skill.is_empty():
		return {"usable": false, "reason": "Unavailable"}
	if int(hero.get("hp", 0)) <= 0:
		return {"usable": false, "reason": "Fallen"}
	if GameState.mode != "combat":
		return {"usable": false, "reason": "Explore Mode"}
	if GameState.phase != "PLAYER" or GameState.is_busy or GameState.outcome != "":
		return {"usable": false, "reason": "Wait for Player Phase"}

	var sid: String = str(skill.get("base_id", skill.get("id", "")))
	var cd: int = int(hero["cooldowns"].get(sid, 0))
	if cd > 0:
		return {"usable": false, "reason": "CD %dt" % cd}

	var min_minions: int = int(skill.get("requires_minions", 0))
	if min_minions > 0 and GameState.minions.size() < min_minions:
		return {"usable": false, "reason": "Needs %d Pet" % min_minions}

	if str(skill.get("target", "")) == "empty_tile":
		var max_c: int = 3
		for eff in skill.get("effects", []):
			if str(eff.get("type", "")) == "summon":
				max_c = int(eff.get("max_count", 3))
		if GameState.minions.size() >= max_c:
			return {"usable": false, "reason": "Max %d Pets" % max_c}

	var cost: int = int(skill.get("ap_cost", 1))
	if GameState.ap < cost:
		return {"usable": false, "reason": "Need %d AP" % cost}

	return {"usable": true, "reason": "Ready"}


func select_active_hero(hero_uid: String) -> void:
	var hero := GameState.get_hero_by_uid(hero_uid)
	if hero.is_empty() or int(hero["hp"]) <= 0:
		return

	if GameState.mode == "combat" and not GameState.pending_skill.is_empty() and GameState.phase == "PLAYER" and not GameState.is_busy:
		var caster := GameState.get_hero_by_uid(str(GameState.pending_skill["hero_uid"]))
		var pending_sk := SkillInterpreter.get_effective_skill(DataLoader, caster, str(GameState.pending_skill["skill_id"]))
		if not caster.is_empty() and str(pending_sk.get("target", "")) == "single_ally":
			var dist := GridUtils.manhattan_dist(Vector2i(int(caster["x"]), int(caster["y"])), Vector2i(int(hero["x"]), int(hero["y"])))
			if dist <= int(pending_sk.get("range", 4)):
				execute_hero_skill(caster, pending_sk, hero)
				return
			GameState.floater_requested.emit(Vector2i(int(hero["x"]), int(hero["y"])), "Out of Range!", Color("#e05a47"))
			return

	GameState.active_hero_uid = hero_uid
	GameState.pending_skill.clear()
	GameState.sfx_requested.emit("ui_click")
	GameState.notify_state_changed()


func handle_skill_button_click(hero_uid: String, skill_id: String) -> void:
	var hero := GameState.get_hero_by_uid(hero_uid)
	var skill := SkillInterpreter.get_effective_skill(DataLoader, hero, skill_id)
	if hero.is_empty() or skill.is_empty():
		return
	var avail := get_skill_availability(hero, skill)
	if not bool(avail["usable"]):
		return

	if str(GameState.pending_skill.get("hero_uid", "")) == hero_uid and str(GameState.pending_skill.get("skill_id", "")) == skill_id:
		cancel_pending_skill()
		return

	var t_mode: String = str(skill.get("target", ""))
	if t_mode == "self":
		execute_hero_skill(hero, skill, hero)
		return
	if t_mode == "all_enemies" or t_mode == "all_heroes":
		execute_hero_skill(hero, skill, {})
		return

	GameState.pending_skill = {"hero_uid": hero_uid, "skill_id": skill_id}
	GameState.sfx_requested.emit("ui_click")
	GameState.notify_state_changed()


func move_active_hero_in_combat(target_x: int, target_y: int) -> bool:
	var hero := GameState.get_hero_by_uid(GameState.active_hero_uid)
	if hero.is_empty() or int(hero["hp"]) <= 0:
		return false
	if GameState.mode != "combat" or GameState.phase != "PLAYER" or GameState.is_busy:
		return false

	# PF2e-style non-split Free Step: guaranteed usable even when GameState.ap == 0!
	var using_free: bool = not bool(hero.get("free_move_used", false))
	if not using_free and GameState.ap < 1:
		return false

	var reachable := GridUtils.get_reachable_move_tiles(GameState, hero)
	var target_pos := Vector2i(target_x, target_y)
	if not reachable.has(target_pos):
		return false

	var path := GridUtils.find_shortest_path(
		GameState,
		Vector2i(int(hero["x"]), int(hero["y"])),
		target_pos,
		true,
		str(hero["uid"]),
		false,
		"hero"
	)
	if path.is_empty():
		return false

	if using_free:
		hero["free_move_used"] = true
	else:
		GameState.ap -= 1

	GameState.is_busy = true
	GameState.append_log(
		"%s strides %d tile%s (%s)." % [hero["name"], path.size(), "s" if path.size() > 1 else "", "Free Step" if using_free else "1 AP Dash"],
		"muted"
	)
	await _move_unit_along_steps(hero, path, 0.06)
	GameState.is_busy = false
	GameState.notify_state_changed()
	return true


func handle_enemy_target_click(enemy_uid: String) -> void:
	if GameState.mode != "combat" or GameState.pending_skill.is_empty() or GameState.phase != "PLAYER" or GameState.is_busy:
		return
	var caster := GameState.get_hero_by_uid(str(GameState.pending_skill["hero_uid"]))
	var skill := SkillInterpreter.get_effective_skill(DataLoader, caster, str(GameState.pending_skill["skill_id"]))
	var enemy := GameState.get_enemy_by_uid(enemy_uid)
	if caster.is_empty() or skill.is_empty() or enemy.is_empty() or int(enemy["hp"]) <= 0:
		return

	var t_mode: String = str(skill.get("target", ""))
	if t_mode == "single_enemy":
		var max_r: int = int(skill.get("range", 1))
		var dist := GridUtils.manhattan_dist(Vector2i(int(caster["x"]), int(caster["y"])), Vector2i(int(enemy["x"]), int(enemy["y"])))
		if dist > max_r:
			GameState.floater_requested.emit(Vector2i(int(enemy["x"]), int(enemy["y"])), "Need Rng %d!" % max_r, Color("#e05a47"))
			GameState.append_log("%s is outside %s's range (%d). Move closer first!" % [enemy["name"], skill["name"], max_r], "muted")
			return
		execute_hero_skill(caster, skill, enemy)
	elif t_mode == "tile_aoe":
		execute_tile_aoe_skill(caster, skill, int(enemy["x"]), int(enemy["y"]))
	elif t_mode == "minion_command":
		var m_uid: String = str(GameState.pending_skill.get("minion_uid", ""))
		if m_uid.is_empty():
			GameState.floater_requested.emit(Vector2i(int(enemy["x"]), int(enemy["y"])), "Pick a Skeleton first!", Color("#f6cf78"))
			return
		var minion := GameState.get_minion_by_uid(m_uid)
		if not minion.is_empty():
			execute_minion_command_skill(caster, skill, minion, enemy)


func execute_single_minion_skill(hero: Dictionary, skill: Dictionary, minion: Dictionary) -> bool:
	if hero.is_empty() or skill.is_empty() or minion.is_empty():
		return false
	var m_pos := Vector2i(int(minion["x"]), int(minion["y"]))
	var max_r: int = int(skill.get("range", 6))
	if max_r > 0 and GridUtils.manhattan_dist(Vector2i(int(hero["x"]), int(hero["y"])), m_pos) > max_r:
		GameState.floater_requested.emit(m_pos, "Need Rng %d!" % max_r, Color("#e05a47"))
		return false

	var rad: int = int(skill.get("aoe_radius", 2))
	var targets: Array = []
	for e in GameState.get_living_enemies():
		if absi(int(e["x"]) - m_pos.x) <= rad and absi(int(e["y"]) - m_pos.y) <= rad:
			targets.append(e)

	var m_uid: String = str(minion["uid"])
	GameState.pending_skill.clear()
	GameState.ap -= int(skill.get("ap_cost", 1))
	var base_sid: String = str(skill.get("base_id", skill.get("id", "")))
	if int(skill.get("cooldown", 0)) > 0:
		hero["cooldowns"][base_sid] = int(skill["cooldown"])
	evo.record_skill_tags(hero, skill)

	GameState.lunge_triggered.emit(str(hero["uid"]), Vector2i(int(hero["x"]), int(hero["y"])), m_pos)
	GameState.append_log("%s detonates %s at (%d,%d) blasting %d foe(s)!" % [hero["name"], minion["name"], m_pos.x, m_pos.y, targets.size()], "skill")
	var skill_ctx: Dictionary = {
		"source_type": "skill",
		"skill_id": base_sid,
		"tags": skill.get("tags", []).duplicate(),
		"damage_type": str(skill.get("damage_type", "")),
		"is_triggered": false,
		"depth": 0
	}

	for effect in skill.get("effects", []):
		var et: String = str(effect.get("type", ""))
		if et == "sacrifice_minion":
			var sc: Dictionary = effect.duplicate(true)
			sc["sacrifice_uid"] = m_uid
			resolver.resolve_effect(hero, hero, sc, skill_ctx)
		elif et == "summon" or et == "gain_ap" or str(effect.get("target", "")) == "self":
			resolver.resolve_effect(hero, hero, effect, skill_ctx)
		else:
			for enemy in targets:
				if int(enemy["hp"]) > 0:
					GameState.last_effect_target = enemy
					resolver.resolve_effect(hero, enemy, effect, skill_ctx)

	GameState.notify_state_changed()
	check_combat_outcome()
	return true


func execute_minion_command_skill(hero: Dictionary, skill: Dictionary, minion: Dictionary, target_enemy: Dictionary) -> bool:
	if hero.is_empty() or skill.is_empty() or minion.is_empty() or target_enemy.is_empty():
		return false
	var m_pos := Vector2i(int(minion["x"]), int(minion["y"]))
	var e_pos := Vector2i(int(target_enemy["x"]), int(target_enemy["y"]))
	var eff_r: int = maxi(1, int(minion.get("attack_range", 1))) + 2
	if GridUtils.manhattan_dist(m_pos, e_pos) > eff_r:
		GameState.floater_requested.emit(e_pos, "Too Far for Pet!", Color("#e05a47"))
		return false

	GameState.pending_skill.clear()
	GameState.ap -= int(skill.get("ap_cost", 1))
	var base_sid: String = str(skill.get("base_id", skill.get("id", "")))
	if int(skill.get("cooldown", 0)) > 0:
		hero["cooldowns"][base_sid] = int(skill["cooldown"])
	evo.record_skill_tags(hero, skill)
	var skill_ctx: Dictionary = {
		"source_type": "skill",
		"skill_id": base_sid,
		"tags": skill.get("tags", []).duplicate(),
		"damage_type": str(skill.get("damage_type", "")),
		"is_triggered": false,
		"depth": 0
	}

	for effect in skill.get("effects", []):
		var ec: Dictionary = effect.duplicate(true)
		ec["minion_uid"] = str(minion["uid"])
		resolver.resolve_effect(hero, target_enemy, ec, skill_ctx)

	GameState.notify_state_changed()
	check_combat_outcome()
	return true


func execute_tile_summon_skill(hero: Dictionary, skill: Dictionary, target_tile: Vector2i) -> bool:
	var max_r: int = int(skill.get("range", 3))
	var dist := GridUtils.manhattan_dist(Vector2i(int(hero["x"]), int(hero["y"])), target_tile)
	if dist < 1 or dist > max_r:
		GameState.floater_requested.emit(target_tile, "Need Rng 1-%d!" % max_r, Color("#e05a47"))
		return false
	if not GridUtils.is_tile_walkable(GameState, target_tile.x, target_tile.y) or GridUtils.is_tile_occupied(GameState, target_tile.x, target_tile.y):
		GameState.floater_requested.emit(target_tile, "Tile Occupied!", Color("#e05a47"))
		return false

	GameState.pending_skill.clear()
	GameState.ap -= int(skill.get("ap_cost", 1))
	var base_sid: String = str(skill.get("base_id", skill.get("id", "")))
	if int(skill.get("cooldown", 0)) > 0:
		hero["cooldowns"][base_sid] = int(skill["cooldown"])
	evo.record_skill_tags(hero, skill)
	var skill_ctx: Dictionary = {
		"source_type": "skill",
		"skill_id": base_sid,
		"tags": skill.get("tags", []).duplicate(),
		"damage_type": str(skill.get("damage_type", "")),
		"is_triggered": false,
		"depth": 0
	}

	GameState.lunge_triggered.emit(str(hero["uid"]), Vector2i(int(hero["x"]), int(hero["y"])), target_tile)
	GameState.append_log("%s channels %s onto tile (%d,%d)." % [hero["name"], skill["name"], target_tile.x, target_tile.y], "skill")

	for effect in skill.get("effects", []):
		var eff_copy: Dictionary = effect.duplicate(true)
		eff_copy["spawn_tile"] = target_tile
		resolver.resolve_effect(hero, hero, eff_copy, skill_ctx)

	GameState.notify_state_changed()
	check_combat_outcome()
	return true


func execute_tile_aoe_skill(hero: Dictionary, skill: Dictionary, center_x: int, center_y: int) -> bool:
	var max_r: int = int(skill.get("range", 3))
	var dist := GridUtils.manhattan_dist(Vector2i(int(hero["x"]), int(hero["y"])), Vector2i(center_x, center_y))
	if dist > max_r:
		GameState.floater_requested.emit(Vector2i(center_x, center_y), "Need Rng %d!" % max_r, Color("#e05a47"))
		return false

	var rad: int = int(skill.get("aoe_radius", 1))
	var targets: Array = []
	for e in GameState.get_living_enemies():
		if absi(int(e["x"]) - center_x) <= rad and absi(int(e["y"]) - center_y) <= rad:
			targets.append(e)

	GameState.pending_skill.clear()
	GameState.ap -= int(skill.get("ap_cost", 1))
	var base_sid: String = str(skill.get("base_id", skill.get("id", "")))
	if int(skill.get("cooldown", 0)) > 0:
		hero["cooldowns"][base_sid] = int(skill["cooldown"])
	evo.record_skill_tags(hero, skill)
	var skill_ctx: Dictionary = {
		"source_type": "skill",
		"skill_id": base_sid,
		"tags": skill.get("tags", []).duplicate(),
		"damage_type": str(skill.get("damage_type", "")),
		"is_triggered": false,
		"depth": 0
	}

	GameState.lunge_triggered.emit(str(hero["uid"]), Vector2i(int(hero["x"]), int(hero["y"])), Vector2i(center_x, center_y))
	GameState.append_log("%s unleashes %s on tile (%d,%d) hitting %d foe(s)!" % [hero["name"], skill["name"], center_x, center_y, targets.size()], "skill")

	for effect in skill.get("effects", []):
		var et: String = str(effect.get("type", ""))
		if et == "sacrifice_minion" or et == "summon" or et == "gain_ap" or str(effect.get("target", "")) == "self":
			resolver.resolve_effect(hero, hero, effect, skill_ctx)
		else:
			for enemy in targets:
				if int(enemy["hp"]) > 0:
					GameState.last_effect_target = enemy
					resolver.resolve_effect(hero, enemy, effect, skill_ctx)

	GameState.notify_state_changed()
	check_combat_outcome()
	return true


func execute_hero_skill(hero: Dictionary, skill: Dictionary, target_unit: Dictionary) -> void:
	GameState.pending_skill.clear()
	GameState.ap -= int(skill.get("ap_cost", 1))
	var base_sid: String = str(skill.get("base_id", skill.get("id", "")))
	if int(skill.get("cooldown", 0)) > 0:
		hero["cooldowns"][base_sid] = int(skill["cooldown"])
	evo.record_skill_tags(hero, skill)
	var skill_ctx: Dictionary = {
		"source_type": "skill",
		"skill_id": base_sid,
		"tags": skill.get("tags", []).duplicate(),
		"damage_type": str(skill.get("damage_type", "")),
		"is_triggered": false,
		"depth": 0
	}

	if not target_unit.is_empty() and str(target_unit.get("uid", "")) != str(hero["uid"]):
		GameState.lunge_triggered.emit(str(hero["uid"]), Vector2i(int(hero["x"]), int(hero["y"])), Vector2i(int(target_unit["x"]), int(target_unit["y"])))
	GameState.append_log("%s uses %s (%d AP)." % [hero["name"], skill["name"], int(skill.get("ap_cost", 1))], "skill")

	GameState.last_effect_target = target_unit if not target_unit.is_empty() else hero
	GameState.last_overheal = 0

	var t_mode: String = str(skill.get("target", ""))
	if t_mode == "all_enemies":
		var targets := GameState.get_living_enemies()
		for effect in skill.get("effects", []):
			var et: String = str(effect.get("type", ""))
			if et == "sacrifice_minion" or et == "summon" or et == "gain_ap" or str(effect.get("target", "")) == "self":
				resolver.resolve_effect(hero, hero, effect, skill_ctx)
			else:
				for enemy in targets:
					if int(enemy["hp"]) > 0:
						GameState.last_effect_target = enemy
						resolver.resolve_effect(hero, enemy, effect, skill_ctx)
	elif t_mode == "all_heroes":
		var targets := GameState.get_living_heroes()
		for effect in skill.get("effects", []):
			var et: String = str(effect.get("type", ""))
			if et == "sacrifice_minion" or et == "summon" or et == "gain_ap" or str(effect.get("target", "")) == "self":
				resolver.resolve_effect(hero, hero, effect, skill_ctx)
			else:
				for ally in targets:
					if int(ally["hp"]) > 0:
						GameState.last_effect_target = ally
						resolver.resolve_effect(hero, ally, effect, skill_ctx)
	else:
		var primary_target: Dictionary = target_unit if not target_unit.is_empty() else hero
		for effect in skill.get("effects", []):
			GameState.last_effect_target = primary_target
			resolver.resolve_effect(hero, primary_target, effect, skill_ctx)

	GameState.notify_state_changed()
	check_combat_outcome()


func cancel_pending_skill(notify: bool = true) -> void:
	GameState.pending_skill.clear()
	if notify:
		GameState.notify_state_changed()


func handle_tile_click(tile: Vector2i) -> void:
	if GameState.modal_open or GameState.is_busy or GameState.outcome != "":
		return
	if not GridUtils.is_tile_walkable(GameState, tile.x, tile.y):
		return

	if GameState.mode == "explore":
		if not GameState.explored_tiles.has(tile):
			return
		auto_walk_exploration_to(tile.x, tile.y)
		return

	if GameState.phase != "PLAYER":
		return

	if not GameState.pending_skill.is_empty():
		var caster := GameState.get_hero_by_uid(str(GameState.pending_skill["hero_uid"]))
		var skill := SkillInterpreter.get_effective_skill(DataLoader, caster, str(GameState.pending_skill["skill_id"]))
		if caster.is_empty() or skill.is_empty():
			return
		var t_mode: String = str(skill.get("target", ""))
		if t_mode == "empty_tile":
			execute_tile_summon_skill(caster, skill, tile)
			return
		if t_mode == "single_minion":
			for m in GameState.minions:
				if int(m["x"]) == tile.x and int(m["y"]) == tile.y:
					execute_single_minion_skill(caster, skill, m)
					return
			return
		if t_mode == "minion_command":
			var chosen_m_uid: String = str(GameState.pending_skill.get("minion_uid", ""))
			if chosen_m_uid.is_empty():
				for m in GameState.minions:
					if int(m["x"]) == tile.x and int(m["y"]) == tile.y:
						GameState.pending_skill["minion_uid"] = str(m["uid"])
						GameState.sfx_requested.emit("ui_click")
						GameState.floater_requested.emit(tile, "Order Ready!", Color("#a3d4cb"))
						GameState.notify_state_changed()
						return
				return
			else:
				for e in GameState.get_living_enemies():
					if int(e["x"]) == tile.x and int(e["y"]) == tile.y:
						handle_enemy_target_click(str(e["uid"]))
						return
				# Allow switching which skeleton is commanded by clicking another skeleton
				for m in GameState.minions:
					if int(m["x"]) == tile.x and int(m["y"]) == tile.y:
						GameState.pending_skill["minion_uid"] = str(m["uid"])
						GameState.sfx_requested.emit("ui_click")
						GameState.notify_state_changed()
						return
				return
		if t_mode == "tile_aoe":
			execute_tile_aoe_skill(caster, skill, tile.x, tile.y)
			return
		if t_mode == "single_enemy":
			for e in GameState.get_living_enemies():
				if int(e["x"]) == tile.x and int(e["y"]) == tile.y:
					handle_enemy_target_click(str(e["uid"]))
					return
		if t_mode == "single_ally":
			for h in GameState.get_living_heroes():
				if int(h["x"]) == tile.x and int(h["y"]) == tile.y:
					select_active_hero(str(h["uid"]))
					return
		return

	for h in GameState.get_living_heroes():
		if int(h["x"]) == tile.x and int(h["y"]) == tile.y:
			select_active_hero(str(h["uid"]))
			return

	move_active_hero_in_combat(tile.x, tile.y)


# ==============================================================================
# 6. REWARD & 2-STAGE LEVEL-UP DRAFT ACTIONS
# ==============================================================================

func select_reward_relic(relic_id: String) -> void:
	var relic: Dictionary = DataLoader.relics_by_id.get(relic_id, {})
	if not relic.is_empty() and not GameState.has_relic(relic_id):
		GameState.relics.append(relic)
		GameState.append_log("Acquired Relic: %s — %s" % [relic["name"], relic["description"]], "relic")
	GameState.reward_choices.clear()
	GameState.modal_open = false
	save_run()
	GameState.notify_state_changed()
	evo.process_pending_level_up()


func select_reward_campfire() -> void:
	var notes: Array[String] = []
	for hero in GameState.heroes:
		var heal_amt: int = int(roundf(float(hero["max_hp"]) * DataLoader.campfire_heal_ratio))
		var before: int = int(hero["hp"])
		hero["hp"] = mini(int(hero["max_hp"]), before + heal_amt)
		notes.append("%s +%d HP" % [hero["name"], int(hero["hp"]) - before])
	GameState.append_log("Rested at Campfire: %s." % ", ".join(notes), "heal")
	GameState.sfx_requested.emit("heal")
	GameState.reward_choices.clear()
	GameState.modal_open = false
	save_run()
	GameState.notify_state_changed()
	evo.process_pending_level_up()


func apply_level_up_choice(hero_uid: String, choice_index: int) -> bool:
	var ok := evo.apply_level_up_choice(hero_uid, choice_index)
	if ok:
		save_run()
	return ok


func apply_stat_up_choice(hero_uid: String, choice_index: int) -> bool:
	var ok := evo.apply_stat_up_choice(hero_uid, choice_index)
	if ok:
		save_run()
	return ok


func toggle_skill_variant(hero_uid: String, skill_id: String) -> bool:
	return evo.toggle_hero_skill_variant(hero_uid, skill_id)
