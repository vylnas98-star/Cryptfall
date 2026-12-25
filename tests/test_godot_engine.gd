extends SceneTree
## Headless Godot 4 verification suite for Cryptfall.
## Run via: godot4 --headless --path . -s res://tests/test_godot_engine.gd

var _failures: Array[String] = []
var _ran: bool = false
var _main_node: Node = null
var _cm: Node = null
var _iso: Node = null
var _hud: Node = null


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("ASSERT FAILED: %s" % msg)
	else:
		print("  [PASS] %s" % msg)


func _initialize() -> void:
	print("=== Cryptfall Godot 4 Headless Verification Suite ===")
	var packed: PackedScene = load("res://scenes/main.tscn")
	_assert(packed != null, "Loaded res://scenes/main.tscn")
	if packed == null:
		quit(1)
		return

	_main_node = packed.instantiate()
	_cm = _main_node.get_node_or_null("CombatManager")
	_iso = _main_node.get_node_or_null("IsoDungeonView")
	_hud = _main_node.get_node_or_null("MainHUD")
	_assert(_cm != null and _cm.get_script() != null, "Main scene contains CombatManager")
	_assert(_iso != null and _iso.get_script() != null, "Main scene contains IsoDungeonView")
	_assert(_hud != null and _hud.get_script() != null, "Main scene contains MainHUD")

	if _cm != null:
		_cm.instant_mode = true
	root.add_child(_main_node)


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	_run_suite()
	if _main_node != null:
		_main_node.queue_free()
	if _failures.is_empty():
		print("=== ALL GODOT 4 VERIFICATION CHECKS PASSED ===")
		quit(0)
	else:
		print("=== %d VERIFICATION CHECK(S) FAILED ===" % _failures.size())
		quit(1)
	return true


func _run_suite() -> void:
	var dl := root.get_node_or_null("DataLoader")
	var gs := root.get_node_or_null("GameState")
	var audio := root.get_node_or_null("AudioManager")
	var steam := root.get_node_or_null("SteamBridge")
	_assert(dl != null, "Autoload DataLoader is registered")
	_assert(gs != null, "Autoload GameState is registered")
	_assert(audio != null, "Autoload AudioManager is registered")
	_assert(steam != null, "Autoload SteamBridge is registered")
	if dl == null or gs == null or _cm == null:
		return

	# 1. Verify single-source-of-truth JSON schemas
	_assert(dl.loaded, "DataLoader loaded all res://data/*.json files")
	_assert(dl.classes_list.size() == 5, "Loaded 5 crawler classes (%d)" % dl.classes_list.size())
	_assert(dl.skills_list.size() == 30, "Loaded 30 skills including 10 new abilities (%d)" % dl.skills_list.size())
	_assert(dl.evolutions_list.size() >= 18, "Loaded expanded tag evolutions (%d)" % dl.evolutions_list.size())
	_assert(dl.enemies_list.size() == 3, "Loaded 3 enemy archetypes (%d)" % dl.enemies_list.size())
	_assert(dl.relics_list.size() == 10, "Loaded 10 passive relics (%d)" % dl.relics_list.size())
	_assert(dl.achievements.size() == 12, "Loaded 12 System AI achievements (%d)" % dl.achievements.size())
	_assert(dl.floors.size() == 3, "Loaded 3 dungeon floors (%d)" % dl.floors.size())

	# 2. Verify startup exploration state & 3 starter skills per class
	_assert(gs.mode == "explore", "Run starts in Free Exploration mode")
	_assert(gs.heroes.size() == 3, "Default 3-crawler squad deployed (%d)" % gs.heroes.size())
	_assert(gs.heroes[0]["skills"].size() == 3, "Each base crawler starts with 3 tactical abilities (%d)" % gs.heroes[0]["skills"].size())
	_assert(gs.visible_tiles.size() > 10, "Fog of War reveals tiles around spawn (%d visible)" % gs.visible_tiles.size())

	# 3. Exploration interactables: Waiver Kiosk prop + Sponsor Box
	var leader: Dictionary = gs.get_party_leader()
	var start_viewers: int = gs.viewers
	var prop_item: Dictionary = {}
	var box_item: Dictionary = {}
	for it in gs.interactables:
		if str(it.get("kind", "")) == "prop" and prop_item.is_empty():
			prop_item = it
		elif str(it.get("kind", "")) == "sponsor_box" and box_item.is_empty():
			box_item = it

	_assert(not prop_item.is_empty(), "Floor 1 contains humor prop interactable")
	if not prop_item.is_empty():
		leader["x"] = int(prop_item["x"]) - 1
		leader["y"] = int(prop_item["y"])
		_cm.step_exploration(1, 0)
		_assert(bool(prop_item["used"]), "Stepping on prop marks it inspected")
		_assert(gs.viewers > start_viewers, "Inspecting prop boosts viewer count (%d -> %d)" % [start_viewers, gs.viewers])

	_assert(not box_item.is_empty(), "Floor 1 contains Sponsor Box interactable")
	if not box_item.is_empty():
		leader["x"] = int(box_item["x"]) - 1
		leader["y"] = int(box_item["y"])
		_cm.step_exploration(1, 0)
		_assert(gs.modal_open and gs.reward_choices.size() == 3, "Sponsor Box opens 3-relic reward draft")
		if not gs.reward_choices.is_empty():
			var picked_relic_id: String = str(gs.reward_choices[0]["id"])
			_cm.select_reward_relic(picked_relic_id)
			_assert(gs.has_relic(picked_relic_id), "Selected relic '%s' added to run state" % picked_relic_id)
			_assert(not gs.modal_open, "Reward modal closed after selection")

	# 4. Seamless transition into Room 1 Grid Combat
	var enc1: Dictionary = gs.floor_data["encounters"][0]
	var trig: Dictionary = enc1["trigger_tiles"][0]
	leader["x"] = int(trig["x"]) - 1
	leader["y"] = int(trig["y"])
	_cm.step_exploration(1, 0)
	_assert(gs.mode == "combat", "Stepping on Room 1 trigger enters Grid Combat seamlessly")
	_assert(gs.phase == "PLAYER", "Upkeep finishes and enters PLAYER phase")
	_assert(gs.enemies.size() == enc1["spawns"].size(), "Room 1 spawned %d enemies" % gs.enemies.size())

	# 5. Test Targeted Tile Summon (empty_tile, range 3) for Raise Skeleton
	var bone_caller: Dictionary = gs.heroes[2]
	var mage: Dictionary = gs.heroes[1]
	var tank: Dictionary = gs.heroes[0]
	var target_enemy: Dictionary = gs.enemies[0]

	gs.minions.clear()
	_cm.handle_skill_button_click(str(bone_caller["uid"]), "raise_skeleton")
	_assert(not gs.pending_skill.is_empty() and str(gs.pending_skill["skill_id"]) == "raise_skeleton", "Raise Skeleton arms empty_tile targeting instead of auto-spawning")
	var rs_skill := SkillInterpreter.get_effective_skill(dl, bone_caller, "raise_skeleton")
	var valid_summon_tiles := GridUtils.get_skill_range_tiles(gs, bone_caller, rs_skill)
	_assert(not valid_summon_tiles.is_empty(), "GridUtils finds open summon tiles within range 3 (%d tiles)" % valid_summon_tiles.size())
	var chosen_tile: Vector2i = valid_summon_tiles.keys()[0]
	_cm.handle_tile_click(chosen_tile)
	_assert(gs.minions.size() == 1 and int(gs.minions[0]["x"]) == chosen_tile.x and int(gs.minions[0]["y"]) == chosen_tile.y, "Skeleton spawned on exact targeted tile (%d,%d)" % [chosen_tile.x, chosen_tile.y])
	_assert(int(bone_caller["tracker"]["tags"].get("summon", 0)) >= 1, "Tag tracker recorded 'summon' habit")

	# 6. Test PF2e Non-Split Free Step works at 0 AP (and cannot be split)
	gs.ap = 0
	gs.pending_skill.clear()
	tank["free_move_used"] = false
	gs.active_hero_uid = str(tank["uid"])
	var free_tiles := GridUtils.get_reachable_move_tiles(gs, tank)
	_assert(not free_tiles.is_empty(), "Free Step highlights reachable tiles even at 0 AP (%d tiles)" % free_tiles.size())
	var step_target: Vector2i = free_tiles.keys()[0]
	var moved_ok: bool = _cm.move_active_hero_in_combat(step_target.x, step_target.y)
	_assert(moved_ok and int(tank["x"]) == step_target.x and int(tank["y"]) == step_target.y, "Hero completes Free Step at 0 AP")
	_assert(bool(tank["free_move_used"]), "PF2e Free Step is single non-split move action")
	var post_free_tiles := GridUtils.get_reachable_move_tiles(gs, tank)
	_assert(post_free_tiles.is_empty(), "No split movement or extra stride allowed at 0 AP after Free Step")
	gs.ap = 4

	# 7. Test Firebolt & 4-Phase Turn Loop
	mage["x"] = int(target_enemy["x"]) - 2
	mage["y"] = int(target_enemy["y"])
	var hp_before: int = int(target_enemy["hp"])
	_cm.handle_skill_button_click(str(mage["uid"]), "firebolt")
	_cm.handle_enemy_target_click(str(target_enemy["uid"]))
	_assert(int(target_enemy["hp"]) < hp_before, "Firebolt deals damage to enemy (%d -> %d)" % [hp_before, int(target_enemy["hp"])])
	_assert(int(target_enemy["statuses"].get("burn", 0)) >= 3, "Flash Elementalist passive adds +1 extra Burn (%d stacks)" % int(target_enemy["statuses"].get("burn", 0)))

	_cm.end_player_turn()
	_assert(gs.turn == 2 and gs.phase == "PLAYER", "4-phase combat loop advances cleanly to Turn 2 PLAYER phase")

	# 8. Test Enemy Resistance, Ash-Piercing Lance Variant, and Bypass Block against Crypt Lord
	var boss_enc: Dictionary = gs.floor_data["encounters"][2]
	_cm.enter_grid_combat(boss_enc)
	var crypt_lord: Dictionary = gs.enemies[0]
	_assert(crypt_lord["resistances"].has("fire"), "Crypt Lord has fire resistance from data/enemies.json")

	var base_fb := SkillInterpreter.get_effective_skill(dl, mage, "firebolt")
	var base_calc: Dictionary = _cm.resolver.compute_attack_damage_detailed(mage, crypt_lord, base_fb["effects"][0])
	_assert(bool(base_calc["was_resisted"]) and int(base_calc["damage"]) == 6, "Base Firebolt resisted by Crypt Lord (8 -> %d)" % int(base_calc["damage"]))

	crypt_lord["hp"] = 1
	_cm.resolver.inflict_raw_damage(mage, crypt_lord, 6, {"damage_type": "fire", "was_resisted": true})
	_assert(int(mage["tracker"]["milestones"]["kill_resistant_enemy"]) >= 1, "Killing fire-resistant foe increments kill_resistant_enemy milestone")
	_assert(gs.unlocked_achievements.has("ach_resist_breaker"), "System AI unlocked ach_resist_breaker achievement")
	_assert(mage["unlocked_variants"].has("firebolt"), "Ash-Piercing Lance variant unlocked on Firebolt")

	_cm.start_new_run()
	_cm.enter_grid_combat(boss_enc)
	mage = gs.heroes[1]
	crypt_lord = gs.enemies[0]
	mage["unlocked_variants"]["firebolt"] = "ash_piercing_lance"
	_cm.toggle_skill_variant(str(mage["uid"]), "firebolt")
	var lance := SkillInterpreter.get_effective_skill(dl, mage, "firebolt")
	_assert(str(lance["name"]) == "Ash-Piercing Lance", "SkillInterpreter resolves active variant name")
	crypt_lord["block"] = 15
	var boss_hp_pre: int = int(crypt_lord["hp"])
	var expected_lance_dmg: int = int(lance["effects"][0]["value"])
	_cm.resolver.resolve_effect(mage, crypt_lord, lance["effects"][0])
	_assert(int(crypt_lord["block"]) == 15 and int(crypt_lord["hp"]) == boss_hp_pre - expected_lance_dmg, "Ash-Piercing Lance pierces 100%% fire resist AND bypasses 15 Block (HP %d -> %d)" % [boss_hp_pre, int(crypt_lord["hp"])])

	# 9. Test Option 2 Level-Up Draft & Strict Achievement Lock on Rare/Epic Upgrades
	gs.mode = "explore"
	gs.modal_open = false
	gs.unlocked_achievements.clear()
	mage["tracker"]["tags"]["fire"] = 8
	mage["tracker"]["tags"]["aoe"] = 4
	mage["tracker"]["milestones"]["burn_detonated"] = 15
	mage["tracker"]["milestones"]["kill_resistant_enemy"] = 1
	var locked_choices: Array = _cm.evo.generate_level_up_choices(mage)
	_assert(locked_choices.size() == 3, "Option 2 level-up draft generates 3 choices")
	var upgrade_count_locked: int = 0
	var rare_or_epic_leaked: bool = false
	for ch in locked_choices:
		if bool(ch.get("is_ability_upgrade", false)):
			upgrade_count_locked += 1
		var rar: String = str(ch.get("rarity", "Common"))
		if rar == "Rare" or rar == "Epic":
			rare_or_epic_leaked = true
	_assert(upgrade_count_locked <= 1, "Level-up offers at most 1 ability upgrade (%d offered)" % upgrade_count_locked)
	_assert(not rare_or_epic_leaked, "Rare/Epic upgrades stay HARD-LOCKED without linked achievements")

	# Unlock linked achievement and confirm Rare/Epic becomes eligible (still max 1 ability upgrade!)
	gs.unlocked_achievements["ach_resist_breaker"] = true
	var unlocked_choices: Array = _cm.evo.generate_level_up_choices(mage)
	var upgrade_count_unlocked: int = 0
	for ch in unlocked_choices:
		if bool(ch.get("is_ability_upgrade", false)):
			upgrade_count_unlocked += 1
	_assert(unlocked_choices.size() == 3 and upgrade_count_unlocked == 1, "Unlocked draft offers strictly 1 Ability Upgrade + 2 Universal picks")
	gs.active_level_up_hero_uid = str(mage["uid"])
	gs.active_level_up_choices = unlocked_choices
	var applied: bool = _cm.apply_level_up_choice(str(mage["uid"]), 0)
	_assert(applied, "apply_level_up_choice applies drafted choice cleanly")

	# 10. Test Multi-Floor Descent & JSON Run Save/Load
	var descended: bool = _cm.descend_to_next_floor()
	_assert(descended and gs.floor_index == 1, "Descended cleanly from Floor 1 to Floor 2")
	var test_save_path: String = "user://test_cryptfall_save.json"
	gs.viewers = 1337
	var saved: bool = _cm.save_run(test_save_path)
	_assert(saved and _cm.has_saved_run(test_save_path), "JSON run save created cleanly")
	_cm.start_new_run(["scoundrel"])
	_assert(gs.heroes.size() == 1 and gs.floor_index == 0, "Solo 1-crawler squad deploys cleanly on Floor 1")
	var loaded_ok: bool = _cm.load_saved_run(test_save_path)
	_assert(loaded_ok and gs.floor_index == 1 and gs.viewers == 1337 and gs.heroes.size() == 3, "Loaded saved run restores Floor 2, viewers, and 3-crawler squad")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_save_path))
