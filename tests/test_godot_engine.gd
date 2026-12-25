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
	_assert(dl.skills_list.size() == 37, "Loaded 37 skills including command_skeleton & outcome abilities (%d)" % dl.skills_list.size())
	_assert(dl.evolutions_list.size() >= 24, "Loaded expanded tag & outcome evolutions (%d)" % dl.evolutions_list.size())
	_assert(dl.stat_upgrades_list.size() >= 4, "Loaded declarative stat_upgrades (%d)" % dl.stat_upgrades_list.size())
	_assert(dl.enemies_list.size() == 7, "Loaded 7 contrasting creature archetypes (%d)" % dl.enemies_list.size())
	_assert(dl.relics_list.size() == 10, "Loaded 10 passive relics (%d)" % dl.relics_list.size())
	_assert(dl.achievements.size() == 17, "Loaded 17 System AI achievements including outcome triggers (%d)" % dl.achievements.size())
	_assert(dl.floors.size() == 3, "Loaded 3 dungeon floors (%d)" % dl.floors.size())

	# 2. Verify startup exploration state & Bone Caller kit
	_assert(gs.mode == "explore", "Run starts in Free Exploration mode")
	_assert(gs.heroes.size() == 3, "Default 3-crawler squad deployed (%d)" % gs.heroes.size())
	_assert(gs.heroes[0]["skills"].size() == 3, "Man-at-Arms starts with 3 tactical abilities (%d)" % gs.heroes[0]["skills"].size())
	_assert(gs.heroes[2]["skills"].has("command_skeleton"), "Bone Caller starts with Command Strike (command_skeleton)")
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
	_assert(gs.enemies.size() == enc1["spawns"].size(), "Room 1 spawned %d enemies (including Ash Wisp)" % gs.enemies.size())

	# 5. Test Bone Caller: Targeted Tile Summon up to 5 Skeletons + Ability Description Panel
	var bone_caller: Dictionary = gs.heroes[2]
	var mage: Dictionary = gs.heroes[1]
	var tank: Dictionary = gs.heroes[0]
	var target_enemy: Dictionary = gs.enemies[0]

	gs.minions.clear()
	gs.ap = 6
	gs.active_hero_uid = str(bone_caller["uid"])
	_cm.handle_skill_button_click(str(bone_caller["uid"]), "raise_skeleton")
	_assert(not gs.pending_skill.is_empty() and str(gs.pending_skill["skill_id"]) == "raise_skeleton", "Raise Skeleton arms empty_tile targeting")
	_assert(_hud.ability_desc_panel != null and _hud.ability_desc_panel.visible and _hud.ability_desc_body.text.find("Skeleton") >= 0, "Selected Ability Description Panel appears above hotbar with skill description")

	var rs_skill := SkillInterpreter.get_effective_skill(dl, bone_caller, "raise_skeleton")
	var valid_summon_tiles := GridUtils.get_skill_range_tiles(gs, bone_caller, rs_skill)
	_assert(not valid_summon_tiles.is_empty(), "GridUtils finds open summon tiles within range 3 (%d tiles)" % valid_summon_tiles.size())
	var chosen_tile: Vector2i = valid_summon_tiles.keys()[0]
	_cm.handle_tile_click(chosen_tile)
	_assert(gs.minions.size() == 1 and int(gs.minions[0]["x"]) == chosen_tile.x and int(gs.minions[0]["y"]) == chosen_tile.y, "Skeleton spawned on exact targeted tile (%d,%d)" % [chosen_tile.x, chosen_tile.y])

	# Verify increased base max_count == 5
	for _i in range(4):
		_cm.resolver.resolve_effect(bone_caller, bone_caller, rs_skill["effects"][0])
	_assert(gs.minions.size() == 5, "Bone Caller supports up to 5 active Skeleton pets (%d)" % gs.minions.size())
	_cm.resolver.resolve_effect(bone_caller, bone_caller, rs_skill["effects"][0])
	_assert(gs.minions.size() == 5, "Summon cap enforces max_count == 5")

	# 6. Test Command Strike (minion_command 2-step click) & Targeted Bone Shatter (single_minion)
	gs.minions.resize(2)
	var skel_a: Dictionary = gs.minions[0]
	var skel_b: Dictionary = gs.minions[1]
	skel_a["x"] = int(target_enemy["x"]) - 1
	skel_a["y"] = int(target_enemy["y"])
	skel_b["x"] = int(bone_caller["x"])
	skel_b["y"] = int(bone_caller["y"]) + 1
	bone_caller["x"] = int(target_enemy["x"]) - 2
	bone_caller["y"] = int(target_enemy["y"])
	gs.ap = 6

	var foe_hp_cmd: int = int(target_enemy["hp"])
	_cm.handle_skill_button_click(str(bone_caller["uid"]), "command_skeleton")
	_cm.handle_tile_click(Vector2i(int(skel_a["x"]), int(skel_a["y"])))
	_assert(str(gs.pending_skill.get("minion_uid", "")) == str(skel_a["uid"]), "Command Strike Step 1 selects specific Skeleton")
	_cm.handle_tile_click(Vector2i(int(target_enemy["x"]), int(target_enemy["y"])))
	_assert(int(target_enemy["hp"]) < foe_hp_cmd and gs.minions.size() == 2, "Command Strike Step 2 commands that Skeleton to strike without sacrificing it (%d -> %d HP)" % [foe_hp_cmd, int(target_enemy["hp"])])

	var skel_a_uid: String = str(skel_a["uid"])
	var skel_b_uid: String = str(skel_b["uid"])
	var foe_hp_burst: int = int(target_enemy["hp"])
	_cm.handle_skill_button_click(str(bone_caller["uid"]), "bone_shatter")
	_cm.handle_tile_click(Vector2i(int(skel_a["x"]), int(skel_a["y"])))
	_assert(gs.minions.size() == 1 and str(gs.minions[0]["uid"]) == skel_b_uid and gs.get_minion_by_uid(skel_a_uid).is_empty(), "Bone Shatter detonates ONLY the targeted Skeleton (%s)" % skel_a_uid)
	_assert(int(target_enemy["hp"]) < foe_hp_burst, "Bone Shatter blasts enemies around the exploded Skeleton (%d -> %d HP)" % [foe_hp_burst, int(target_enemy["hp"])])

	# 7. Test Allied Pass-Through Movement (pass through allies, cannot stop on occupied tiles) + PF2e Free Step at 0 AP
	gs.minions.clear()
	gs.pending_skill.clear()
	tank["x"] = 8
	tank["y"] = 3
	mage["x"] = 9
	mage["y"] = 3
	bone_caller["x"] = 8
	bone_caller["y"] = 4
	# Ensure (10,3) is unoccupied so tank must pass through mage at (9,3) or route cleanly
	for e in gs.enemies:
		if int(e["x"]) == 10 and int(e["y"]) == 3:
			e["x"] = 13
			e["y"] = 3
	gs.ap = 0
	tank["free_move_used"] = false
	gs.active_hero_uid = str(tank["uid"])
	var free_tiles := GridUtils.get_reachable_move_tiles(gs, tank)
	_assert(not free_tiles.has(Vector2i(9, 3)), "Allied Pass-Through: hero CANNOT end movement on ally tile (9,3)")
	_assert(free_tiles.has(Vector2i(10, 3)), "Allied Pass-Through: hero CAN pass through ally (9,3) to reach (10,3) in 2 steps")
	var direct_path := GridUtils.find_shortest_path(gs, Vector2i(8, 3), Vector2i(10, 3), true, str(tank["uid"]), false, "hero")
	_assert(direct_path.size() == 2 and direct_path[0] == Vector2i(9, 3) and direct_path[1] == Vector2i(10, 3), "Shortest path steps directly through ally (9,3) -> (10,3)")
	var moved_ok: bool = _cm.move_active_hero_in_combat(10, 3)
	_assert(moved_ok and int(tank["x"]) == 10 and int(tank["y"]) == 3, "Hero completes PF2e Free Step through ally at 0 AP")
	_assert(bool(tank["free_move_used"]) and GridUtils.get_reachable_move_tiles(gs, tank).is_empty(), "PF2e Free Step is non-split and disallows extra movement at 0 AP")
	gs.ap = 4

	# 8. Test Firebolt & 4-Phase Turn Loop
	target_enemy = gs.get_living_enemies()[0]
	mage["x"] = int(target_enemy["x"]) - 2
	mage["y"] = int(target_enemy["y"])
	var hp_before: int = int(target_enemy["hp"])
	_cm.handle_skill_button_click(str(mage["uid"]), "firebolt")
	_cm.handle_enemy_target_click(str(target_enemy["uid"]))
	_assert(int(target_enemy["hp"]) < hp_before, "Firebolt deals damage to enemy (%d -> %d)" % [hp_before, int(target_enemy["hp"])])
	_assert(int(target_enemy["statuses"].get("burn", 0)) >= 3, "Flash Elementalist passive adds +1 extra Burn (%d stacks)" % int(target_enemy["statuses"].get("burn", 0)))

	_cm.end_player_turn()
	_assert(gs.turn == 2 and gs.phase == "PLAYER", "4-phase combat loop advances cleanly to Turn 2 PLAYER phase")

	# 9. Test Enemy Resistance, Ash-Piercing Lance Variant, and Outcome Achievements (Low-HP Scrape By + DoT Kill)
	var boss_enc: Dictionary = gs.floor_data["encounters"][2]
	_cm.enter_grid_combat(boss_enc)
	var crypt_lord: Dictionary = gs.enemies[0]
	_assert(crypt_lord["resistances"].has("fire"), "Crypt Lord has fire resistance from data/enemies.json")

	var base_fb := SkillInterpreter.get_effective_skill(dl, mage, "firebolt")
	var expected_res_dmg: int = int(floor(float(base_fb["effects"][0]["value"]) * 0.75))
	var base_calc: Dictionary = _cm.resolver.compute_attack_damage_detailed(mage, crypt_lord, base_fb["effects"][0])
	_assert(bool(base_calc["was_resisted"]) and int(base_calc["damage"]) == expected_res_dmg, "Base Firebolt resisted by Crypt Lord (%d -> %d)" % [int(base_fb["effects"][0]["value"]), int(base_calc["damage"])])

	crypt_lord["hp"] = 1
	_cm.resolver.inflict_raw_damage(mage, crypt_lord, 6, {"damage_type": "fire", "was_resisted": true})
	_assert(int(mage["tracker"]["milestones"]["kill_resistant_enemy"]) >= 1, "Killing fire-resistant foe increments kill_resistant_enemy milestone")
	_assert(gs.unlocked_achievements.has("ach_resist_breaker"), "System AI unlocked ach_resist_breaker achievement")
	_assert(mage["unlocked_variants"].has("firebolt"), "Ash-Piercing Lance variant unlocked on Firebolt")

	# Test DoT kill outcome achievement (ach_status_melt) + Low-HP survival outcome achievement (ach_scraping_by)
	var hex_foe: Dictionary = gs.enemies[1]
	hex_foe["hp"] = 2
	_cm.resolver.inflict_raw_damage({"uid": "status_burn", "name": "Burn", "team": "status"}, hex_foe, 3, {"is_dot": true, "damage_type": "fire"})
	_assert(gs.unlocked_achievements.has("ach_status_melt"), "Killing a foe via DoT unlocks outcome achievement ach_status_melt")

	# Put mage at <=25% HP and complete combat victory to verify ach_scraping_by
	mage["hp"] = 4
	_cm.check_combat_outcome()
	_assert(gs.unlocked_achievements.has("ach_scraping_by"), "Surviving combat at <=25% HP unlocks outcome achievement ach_scraping_by (Running on Fumes)")

	# Verify Ash-Piercing Lance pierces resistance & bypasses Block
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

	# 10. Test 2-Stage 1-of-5 Skill Draft + Secondary Stat Selection & Achievement Locks
	gs.mode = "explore"
	gs.modal_open = false
	gs.unlocked_achievements.clear()
	mage["tracker"]["tags"]["fire"] = 8
	mage["tracker"]["tags"]["aoe"] = 4
	mage["tracker"]["milestones"]["burn_detonated"] = 15
	mage["tracker"]["milestones"]["kill_resistant_enemy"] = 1
	var locked_choices: Array = _cm.evo.generate_level_up_choices(mage)
	_assert(locked_choices.size() == 5, "Stage 1 Level-Up Draft generates 5 choices (%d)" % locked_choices.size())
	var non_skill_found: bool = false
	var rare_or_epic_leaked: bool = false
	for ch in locked_choices:
		if not bool(ch.get("is_ability_upgrade", false)):
			non_skill_found = true
		var rar: String = str(ch.get("rarity", "Common"))
		if rar == "Rare" or rar == "Epic":
			rare_or_epic_leaked = true
	_assert(not non_skill_found, "All 5 Stage 1 choices add or upgrade a skill (never pure stats)")
	_assert(not rare_or_epic_leaked, "Rare/Epic evolutions stay HARD-LOCKED without linked achievements")

	# Unlock ach_scraping_by and confirm Stage 1 -> Stage 2 Stat Conditioning flow
	gs.unlocked_achievements["ach_scraping_by"] = true
	gs.unlocked_achievements["ach_resist_breaker"] = true
	var unlocked_choices: Array = _cm.evo.generate_level_up_choices(mage)
	_assert(unlocked_choices.size() == 5, "Unlocked Stage 1 Draft generates 5 skill choices")
	gs.active_level_up_hero_uid = str(mage["uid"])
	gs.active_level_up_stage = "skill"
	gs.active_level_up_choices = unlocked_choices
	var applied_stage1: bool = _cm.apply_level_up_choice(str(mage["uid"]), 0)
	_assert(applied_stage1 and gs.active_level_up_stage == "stat" and gs.active_stat_choices.size() == 3, "Applying Stage 1 transitions immediately into Stage 2 Stat Conditioning (3 choices)")
	var pre_hp: int = int(mage["max_hp"])
	var pre_pow: int = int(mage.get("power_bonus", 0))
	var pre_mv: int = int(mage["move_range"])
	var pre_blk: int = int(mage.get("start_block_bonus", 0))
	var applied_stage2: bool = _cm.apply_stat_up_choice(str(mage["uid"]), 0)
	var stat_changed: bool = (
		int(mage["max_hp"]) > pre_hp
		or int(mage.get("power_bonus", 0)) > pre_pow
		or int(mage["move_range"]) > pre_mv
		or int(mage.get("start_block_bonus", 0)) > pre_blk
	)
	_assert(applied_stage2 and stat_changed and not gs.modal_open, "Stage 2 Stat Conditioning applies permanent stat boost and completes level-up cleanly")

	# 11. Test Multi-Floor Descent & JSON Run Save/Load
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

	# 12. Phase 1 Checks: Schema Validation, ConditionEvaluator, statuses.json & Trigger Safety
	var schema_errs: Array[String] = dl.validate_all_schemas()
	_assert(schema_errs.is_empty(), "DataLoader.validate_all_schemas() reports 0 errors (%s)" % "; ".join(schema_errs))

	_cm.start_new_run()
	_cm.enter_grid_combat(boss_enc)
	var p1_hero: Dictionary = gs.heroes[0]
	var p1_enemy: Dictionary = gs.enemies[0]
	p1_enemy["statuses"]["burn"] = 2
	p1_hero["hp"] = 10
	p1_hero["max_hp"] = 40
	_assert(ConditionEvaluator.evaluate(dl, gs, {"has_tag": "fire"}, {"tags": ["fire", "ranged"]}), "ConditionEvaluator: has_tag matches")
	_assert(ConditionEvaluator.evaluate(dl, gs, {"has_all_tags": ["fire", "ranged"]}, {"tags": ["fire", "ranged"]}), "ConditionEvaluator: has_all_tags matches")
	_assert(ConditionEvaluator.evaluate(dl, gs, {"has_any_tag": ["poison", "fire"]}, {"tags": ["fire"]}), "ConditionEvaluator: has_any_tag matches")
	_assert(ConditionEvaluator.evaluate(dl, gs, {"has_axis_tag": "element"}, {"tags": ["fire"]}), "ConditionEvaluator: has_axis_tag matches")
	_assert(ConditionEvaluator.evaluate(dl, gs, {"target_has_status": "burn"}, {"target": p1_enemy}), "ConditionEvaluator: target_has_status matches")
	_assert(ConditionEvaluator.evaluate(dl, gs, {"source_hp_ratio_lte": 0.25}, {"source": p1_hero}), "ConditionEvaluator: source_hp_ratio_lte matches")
	_assert(ConditionEvaluator.evaluate(dl, gs, {"any": [{"has_tag": "poison"}, {"has_tag": "fire"}]}, {"tags": ["fire"]}), "ConditionEvaluator: any combinator matches")
	_assert(ConditionEvaluator.evaluate(dl, gs, {"not": {"has_tag": "poison"}}, {"tags": ["fire"]}), "ConditionEvaluator: not combinator matches")
	_assert(not ConditionEvaluator.evaluate(dl, gs, {"on_hazard": true}, {}), "ConditionEvaluator: on_hazard is false until Phase 3")
	_assert(ConditionEvaluator.evaluate(dl, gs, {"owns_skill": "shield_bash"}, {"hero": p1_hero}), "ConditionEvaluator: owns_skill matches")
	_assert(ConditionEvaluator.evaluate(dl, gs, {"party_has_tag": "summon"}, {"hero": p1_hero}), "ConditionEvaluator: party_has_tag matches")
	_assert(ConditionEvaluator.evaluate(dl, gs, {"party_applies_status": "burn"}, {"hero": p1_hero}), "ConditionEvaluator: party_applies_status matches")

	# Verify toxic_catalyst detonate_status uses "poison" damage type from data/statuses.json
	var poison_foe: Dictionary = {
		"uid": "pf_1", "team": "enemy", "name": "Plague Leech", "hp": 3, "max_hp": 50,
		"block": 0, "statuses": {"poison": 2}, "resistances": ["poison"], "xp_reward": 0, "x": 10, "y": 4
	}
	gs.enemies.append(poison_foe)
	var pre_res_kills: int = int(p1_hero["tracker"]["milestones"]["kill_resistant_enemy"])
	_cm.resolver.resolve_effect(p1_hero, poison_foe, {"type": "detonate_status", "status": "poison", "damage_per_stack": 4})
	_assert(int(poison_foe["hp"]) == 0 and int(p1_hero["tracker"]["milestones"]["kill_resistant_enemy"]) == pre_res_kills + 1, "Poison detonation uses statuses.json damage_type='poison' and credits kill_resistant_enemy")

	# Verify max_trigger_depth == 4 blocks runaway passive recursion
	p1_hero["passives"] = [{
		"id": "pas_loop_test", "name": "Loop Test", "trigger": "on_block_gained",
		"tags": ["block"], "description": "Loop guard test",
		"effect": {"type": "block", "target": "self", "value": 1}
	}]
	p1_hero["block"] = 0
	_cm.resolver.resolve_effect(p1_hero, p1_hero, {"type": "block", "target": "self", "value": 1}, {"is_triggered": false, "depth": dl.max_trigger_depth})
	_assert(int(p1_hero["block"]) == 1, "Trigger depth guard blocks dispatch at depth >= max_trigger_depth (%d)" % dl.max_trigger_depth)

	# Verify adjacent_enemies & lowest_hp_ally targets
	var adj_foe: Dictionary = gs.enemies[0]
	adj_foe["hp"] = 50
	adj_foe["x"] = int(p1_hero["x"]) + 1
	adj_foe["y"] = int(p1_hero["y"])
	var far_foe: Dictionary = gs.enemies[1]
	far_foe["hp"] = 50
	far_foe["x"] = int(p1_hero["x"]) + 5
	far_foe["y"] = int(p1_hero["y"])
	adj_foe["statuses"] = {}
	far_foe["statuses"] = {}
	_cm.resolver.resolve_effect(p1_hero, p1_hero, {"type": "apply_status", "target": "adjacent_enemies", "status": "burn", "value": 1})
	_assert(int(adj_foe["statuses"].get("burn", 0)) == 1 and int(far_foe["statuses"].get("burn", 0)) == 0, "adjacent_enemies hits Manhattan dist 1 only")
	gs.heroes[0]["hp"] = 30
	gs.heroes[1]["hp"] = 5
	gs.heroes[2]["hp"] = 25
	var low_ally: Dictionary = _cm.resolver.resolve_target_unit(p1_hero, p1_hero, {"target": "lowest_hp_ally"})
	_assert(str(low_ally.get("uid", "")) == str(gs.heroes[1]["uid"]), "lowest_hp_ally resolves to lowest HP ratio living hero")

	# Verify no 2-for-1 free base skill grant on variant evolution + unique_per_party + earned_epithet
	gs.unlocked_achievements["ach_resist_breaker"] = true
	gs.unlocked_achievements["ach_untouchable"] = true
	var tank_no_fb: Dictionary = gs.heroes[0]
	tank_no_fb["tracker"]["tags"]["fire"] = 5
	tank_no_fb["tracker"]["milestones"]["kill_resistant_enemy"] = 1
	var ash_evo: Dictionary = dl.evolutions_by_id["evo_epic_ash_piercer"]
	_assert(not _cm.evo.meets_requirement_block(tank_no_fb, ash_evo["requires"]), "Variant evolution requires owns_skill (blocks 2-for-1 exploit on Tank)")
	_assert(not _cm.evo.meets_requirement_block(tank_no_fb, ash_evo["alt_requires"]), "Variant evolution alt_requires enforces owns_skill")
	tank_no_fb["skills"].append("tempo_surge")
	_assert(_cm.evo._is_unique_skill_taken_by_party("tempo_surge"), "unique_per_party blocks duplicate tempo_surge across squad")
	gs.active_level_up_choices = [{"kind": "evolution", "evo": dl.evolutions_by_id["evo_rare_flawless_tempo"]}]
	var orig_em_title: String = str(gs.heroes[1]["emergent_title"])
	_cm.evo.apply_level_up_choice(str(gs.heroes[1]["uid"]), 0)
	_assert(str(gs.heroes[1]["emergent_title"]) == orig_em_title and str(gs.heroes[1]["subtitle"]) == "Tempo Sovereign", "earned_epithet updates subtitle while keeping emergent_title locked")
	gs.active_stat_choices.clear()
	gs.modal_open = false

	# 13. Phase 2 Checks: Presets, 1001-Partition Sweep, Hybrid Perks, Jack-of-All-Trades, Save v2/v1 & UI Smoke Test
	var expected_hp: Dictionary = {"man_at_arms": 49, "scoundrel": 41, "flash_elementalist": 38, "penance_medic": 37, "bone_caller": 38}
	for pid in expected_hp.keys():
		var spec: Dictionary = CrawlerBuilder.preset_to_build_spec(dl, str(pid))
		var vres: Dictionary = CrawlerBuilder.validate_build(dl, spec)
		var prev: Dictionary = CrawlerBuilder.compute_preview(dl, spec)
		_assert(bool(vres["valid"]) and int(prev["max_hp"]) == int(expected_hp[pid]), "Preset '%s' valid with exact HP %d" % [pid, int(prev["max_hp"])])
		if pid == "scoundrel":
			_assert(int(prev["move_range"]) == 4, "Scoundrel 10-pt preset has Move 4")
		if pid == "bone_caller":
			_assert(prev["selected_skills"].size() == 3 and not prev["selected_skills"].has("grave_tether"), "Bone Caller preset standardized to 3 starters (grave_tether in Tier-2)")

	# Scoundrel move threshold: 4 pts = Move 3, 6 pts = Move 4
	var sco4: Dictionary = CrawlerBuilder.compute_preview(dl, {"pillar_weights": {"vanguard": 6, "scoundrel": 4}})
	var sco6: Dictionary = CrawlerBuilder.compute_preview(dl, {"pillar_weights": {"scoundrel": 6, "vanguard": 4}})
	_assert(int(sco4["move_range"]) == 3 and int(sco6["move_range"]) == 4, "Scoundrel +1 Move triggers strictly at >= 6 pts")

	# Exhaustive 1,001-partition check across 5 pillars (sum == 10)
	var dead_zones: int = 0
	var short_quotas: int = 0
	var part_count: int = 0
	for a in range(11):
		for b in range(11 - a):
			for c in range(11 - a - b):
				for d in range(11 - a - b - c):
					var e: int = 10 - a - b - c - d
					part_count += 1
					var w := {"vanguard": a, "scoundrel": b, "elementalist": c, "medic": d, "bone_caller": e}
					var pk: Dictionary = CrawlerBuilder.resolve_archetype_perk(dl, w)
					if str(pk.get("kind", "none")) == "none":
						dead_zones += 1
					var qs: Dictionary = CrawlerBuilder.get_pillar_skill_quotas(dl, w)
					var qsum: int = 0
					for qk in qs.keys():
						qsum += int(qs[qk])
					if qsum < 3:
						short_quotas += 1
	_assert(part_count == 1001 and dead_zones == 0 and short_quotas == 0, "All 1,001 5-pillar partitions have 0 dead-zone perks & >=3 starter skill quotas")

	# Invalid build rejection
	var bad_sum: Dictionary = CrawlerBuilder.validate_build(dl, {"pillar_weights": {"vanguard": 9}, "selected_skills": ["shield_bash", "iron_wall", "pommel_shove"], "selected_passive_pillar": "vanguard"})
	var bad_over: Dictionary = CrawlerBuilder.validate_build(dl, {"pillar_weights": {"vanguard": 11}, "selected_skills": ["shield_bash", "iron_wall", "pommel_shove"], "selected_passive_pillar": "vanguard"})
	var bad_sk: Dictionary = CrawlerBuilder.validate_build(dl, {"pillar_weights": {"vanguard": 10}, "selected_skills": ["shield_bash"], "selected_passive_pillar": "vanguard"})
	_assert(not bool(bad_sum["valid"]) and not bool(bad_over["valid"]) and not bool(bad_sk["valid"]), "CrawlerBuilder rejects invalid sums (9, 11) and <3 starter skills")

	# Jack of All Trades 2/2/2/2/2 non-AP check
	var joat_prev: Dictionary = CrawlerBuilder.compute_preview(dl, {"pillar_weights": {"vanguard": 2, "scoundrel": 2, "elementalist": 2, "medic": 2, "bone_caller": 2}})
	_assert(str(joat_prev["archetype_perk_kind"]) == "jack_of_all_trades" and int(joat_prev["start_block_bonus"]) == 4, "2/2/2/2/2 Jack of All Trades grants non-AP Improvised Specialist (+4 Start Block)")

	# Decoupled pillar_seed_tags vs tracker.tags
	var van_hero: Dictionary = CrawlerBuilder.instantiate_hero(dl, CrawlerBuilder.preset_to_build_spec(dl, "man_at_arms"), 0, Vector2i(2, 2))
	_assert(van_hero["tracker"]["tags"].is_empty() and float(van_hero["pillar_seed_tags"].get("block", 0.0)) > 0.0, "pillar_seed_tags populated independently while tracker.tags starts empty")
	_assert(not _cm.evo.meets_requirement_block(van_hero, {"tags": {"block": 1}}), "pillar_seed_tags does NOT satisfy requires.tags at Turn 0")

	# Mutual exclusivity & co-firing hybrid perk (5/5 Crucible Brawler)
	var hyb_spec := {"pillar_weights": {"vanguard": 5, "elementalist": 5}, "selected_skills": ["shield_bash", "iron_wall", "firebolt"], "selected_passive_pillar": "vanguard"}
	var hyb_hero: Dictionary = CrawlerBuilder.instantiate_hero(dl, hyb_spec, 0, Vector2i(5, 5))
	_assert(str(hyb_hero["archetype_perk_kind"]) == "hybrid_perk" and hyb_hero["passives"].size() == 2, "5/5 Crucible Brawler equips Primary Passive + Hybrid Perk (max 2)")
	_cm.start_new_run([hyb_spec])
	_cm.enter_grid_combat(enc1)
	var ch_h: Dictionary = gs.heroes[0]
	var ch_e: Dictionary = gs.enemies[0]
	ch_e["x"] = int(ch_h["x"]) + 1
	ch_e["y"] = int(ch_h["y"])
	var total_hp_pre_blk: int = 0
	for fe in gs.enemies:
		total_hp_pre_blk += int(fe["hp"])
	_cm.resolver.resolve_effect(ch_h, ch_h, {"type": "block", "target": "self", "value": 5}, {"is_triggered": false, "depth": 0})
	var total_hp_post_blk: int = 0
	for fe in gs.enemies:
		total_hp_post_blk += int(fe["hp"])
	_assert(int(ch_e["statuses"].get("burn", 0)) == 1 and total_hp_post_blk < total_hp_pre_blk, "Crucible Brawler co-fires Spiked Bulwark + Molten Guard on active Block")
	# Second active block on same turn should NOT add a second Burn (max_triggers_per_turn == 1)
	_cm.resolver.resolve_effect(ch_h, ch_h, {"type": "block", "target": "self", "value": 5}, {"is_triggered": false, "depth": 0})
	_assert(int(ch_e["statuses"].get("burn", 0)) == 1, "Molten Guard enforces max_triggers_per_turn == 1")

	# Verify all 10 hybrid_perks exist and resolve cleanly
	_assert(dl.hybrid_perks.size() == 10, "Loaded all 10 pairwise hybrid perks (%d)" % dl.hybrid_perks.size())

	# End-to-end trigger tests for all 6 new Phase 1-2 hooks
	# 1. on_heal_cast (Templar Bulwark: active heal grants +2 Block, triggered heal ignored)
	_cm.start_new_run([{"pillar_weights": {"vanguard": 5, "medic": 5}, "selected_skills": ["shield_bash", "radiant_mend", "smite"], "selected_passive_pillar": "medic"}])
	_cm.enter_grid_combat(enc1)
	var tb_h: Dictionary = gs.heroes[0]
	tb_h["hp"] = 20
	tb_h["block"] = 0
	_cm.resolver.resolve_effect(tb_h, tb_h, {"type": "heal", "target": "self", "value": 4}, {"is_triggered": true, "depth": 1})
	_assert(int(tb_h["block"]) == 0, "on_heal_cast (Sanctified Plate) ignores triggered heals")
	_cm.resolver.resolve_effect(tb_h, tb_h, {"type": "heal", "target": "self", "value": 4}, {"is_triggered": false, "depth": 0})
	_assert(int(tb_h["block"]) == 2, "on_heal_cast (Sanctified Plate) grants +2 Block on active heal")

	# 2. on_summon (Ossuary Knight / Bone Phalanx: active summon grants +3 Block)
	_cm.start_new_run([{"pillar_weights": {"vanguard": 5, "bone_caller": 5}, "selected_skills": ["shield_bash", "raise_skeleton", "bone_shatter"], "selected_passive_pillar": "bone_caller"}])
	_cm.enter_grid_combat(enc1)
	var ok_h: Dictionary = gs.heroes[0]
	ok_h["block"] = 0
	_cm.resolver.resolve_effect(ok_h, ok_h, {"type": "summon", "unit": "skeleton", "name": "Skeleton", "attack": 4, "max_count": 5}, {"is_triggered": false, "depth": 0})
	_assert(int(ok_h["block"]) == 3, "on_summon (Bone Phalanx) grants +3 Block on active summon")

	# 3. on_status_applied (Arson Saboteur / Volatile Fuse: active Poison adds 1 Burn to same_target)
	_cm.start_new_run([{"pillar_weights": {"scoundrel": 5, "elementalist": 5}, "selected_skills": ["venom_shiv", "backstab", "firebolt"], "selected_passive_pillar": "scoundrel"}])
	_cm.enter_grid_combat(enc1)
	var as_h: Dictionary = gs.heroes[0]
	var as_e: Dictionary = gs.enemies[0]
	as_e["statuses"] = {}
	_cm.resolver.resolve_effect(as_h, as_e, {"type": "apply_status", "status": "poison", "value": 1}, {"is_triggered": false, "depth": 0})
	_assert(int(as_e["statuses"].get("poison", 0)) == 1 and int(as_e["statuses"].get("burn", 0)) == 1, "on_status_applied (Volatile Fuse) adds 1 Burn when Poison is actively applied")

	# 4. on_minion_damage (Plague Shepherd / Blight Handler: Skeleton hit applies 1 Poison once/turn)
	_cm.start_new_run([{"pillar_weights": {"scoundrel": 5, "bone_caller": 5}, "selected_skills": ["venom_shiv", "raise_skeleton", "bone_shatter"], "selected_passive_pillar": "bone_caller"}])
	_cm.enter_grid_combat(enc1)
	var ps_h: Dictionary = gs.heroes[0]
	var ps_e: Dictionary = gs.enemies[0]
	ps_e["hp"] = 50
	ps_e["statuses"] = {}
	_cm.resolver.resolve_effect(ps_h, ps_h, {"type": "summon", "unit": "skeleton", "name": "Skeleton", "attack": 4, "max_count": 5}, {"is_triggered": false, "depth": 0})
	var ps_m: Dictionary = gs.minions[0]
	_cm.resolver.inflict_raw_damage(ps_m, ps_e, 4, {"damage_type": "necrotic"})
	_cm.resolver.inflict_raw_damage(ps_m, ps_e, 4, {"damage_type": "necrotic"})
	_assert(int(ps_e["statuses"].get("poison", 0)) == 1, "on_minion_damage (Blight Handler) applies 1 Poison once per turn")

	# 5. on_minion_sacrificed (Ash Necromancer / Cinder Corpse: active sacrifice applies 1 Burn to all enemies)
	_cm.start_new_run([{"pillar_weights": {"elementalist": 5, "bone_caller": 5}, "selected_skills": ["firebolt", "raise_skeleton", "bone_shatter"], "selected_passive_pillar": "elementalist"}])
	_cm.enter_grid_combat(enc1)
	var an_h: Dictionary = gs.heroes[0]
	_cm.resolver.resolve_effect(an_h, an_h, {"type": "summon", "unit": "skeleton", "name": "Skeleton", "attack": 4, "max_count": 5}, {"is_triggered": false, "depth": 0})
	for ae in gs.enemies:
		ae["statuses"] = {}
	_cm.resolver.resolve_effect(an_h, an_h, {"type": "sacrifice_minion", "value": 1}, {"is_triggered": false, "depth": 0})
	var all_burned: bool = true
	for ae in gs.enemies:
		if int(ae["statuses"].get("burn", 0)) < 1:
			all_burned = false
	_assert(all_burned, "on_minion_sacrificed (Cinder Corpse) burns all living enemies on active sacrifice")

	# 6. on_damage_dealt (10 Elementalist Pilot Light: +2 Burn once/combat, ignores triggered & killing blows)
	_cm.start_new_run(["flash_elementalist"])
	_cm.enter_grid_combat(enc1)
	var el_h: Dictionary = gs.heroes[0]
	var el_e: Dictionary = gs.enemies[0]
	el_e["hp"] = 50
	el_e["statuses"] = {}
	_cm.resolver.inflict_raw_damage(el_h, el_e, 5, {"damage_type": "fire"}, {"is_triggered": true, "depth": 1})
	_assert(int(el_e["statuses"].get("burn", 0)) == 0, "on_damage_dealt (Pilot Light) ignores triggered hits")
	var el_e_kill: Dictionary = gs.enemies[1]
	el_e_kill["hp"] = 2
	el_e_kill["statuses"] = {}
	_cm.resolver.inflict_raw_damage(el_h, el_e_kill, 5, {"damage_type": "fire"}, {"is_triggered": false, "depth": 0})
	_cm.resolver.inflict_raw_damage(el_h, el_e, 5, {"damage_type": "fire"}, {"is_triggered": false, "depth": 0})
	_assert(int(el_e["statuses"].get("burn", 0)) == 2, "on_damage_dealt (Pilot Light) applies +2 Burn on first surviving active hit (pure 10)")
	_cm.resolver.inflict_raw_damage(el_h, el_e, 5, {"damage_type": "fire"}, {"is_triggered": false, "depth": 0})
	_assert(int(el_e["statuses"].get("burn", 0)) == 2, "on_damage_dealt (Pilot Light) enforces max_triggers_per_combat == 1")

	# Re-deploy Crucible Brawler for Save v2 round-trip check
	_cm.start_new_run([hyb_spec])
	_cm.enter_grid_combat(enc1)

	# Save v2 custom hybrid round-trip + v1 legacy migration
	var v2_path: String = "user://test_cryptfall_v2.json"
	_cm.save_run(v2_path)
	var v2_ok: bool = _cm.load_saved_run(v2_path)
	_assert(v2_ok and gs.heroes.size() == 1 and str(gs.heroes[0]["archetype_perk_kind"]) == "hybrid_perk", "Save v2 round-trip preserves custom hybrid build")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(v2_path))

	var v1_path: String = "user://test_cryptfall_v1.json"
	var f1 := FileAccess.open(v1_path, FileAccess.WRITE)
	if f1 != null:
		f1.store_string(JSON.stringify({
			"version": 1, "floor_index": 0, "selected_party_ids": ["man_at_arms"],
			"heroes": [{
				"uid": "hero_0", "team": "hero", "class_id": "man_at_arms", "name": "Man-at-Arms",
				"level": 1, "xp": 0, "hp": 49, "max_hp": 49, "move_range": 3, "block": 0,
				"statuses": {}, "skills": ["shield_bash", "iron_wall", "pommel_shove"],
				"cooldowns": {"shield_bash": 0, "iron_wall": 0, "pommel_shove": 0},
				"passive": {"name": "Spiked Bulwark", "trigger": "on_block_gained", "description": "Old passive", "effect": {"type": "damage", "damage_type": "physical", "target": "random_enemy", "value": 2}},
				"tracker": {"tags": {}, "milestones": {}}, "unlocked_variants": {}, "active_variants": {},
				"claimed_evolutions": [], "skill_modifiers": [], "x": 2, "y": 2
			}]
		}))
		f1.close()
	var v1_ok: bool = _cm.load_saved_run(v1_path)
	_assert(v1_ok and gs.heroes[0].has("passives") and gs.heroes[0]["passives"].size() == 1 and gs.heroes[0].has("pillar_weights"), "Save v1 migrates legacy passive -> passives[] and backfills pillar_weights")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(v1_path))

	# Headless UI smoke test for 10-Point Pillar Affinity Slider Modal
	_hud._open_squad_modal()
	_assert(gs.modal_open and _hud.modal_backdrop.visible and _hud.modal_card.custom_minimum_size.x >= 1000.0, "10-Point Pillar Slider Builder modal opens cleanly at 1040x590")
	_hud._close_modal()
	_assert(not gs.modal_open and not _hud.modal_backdrop.visible, "10-Point Pillar Slider Builder modal closes cleanly")

