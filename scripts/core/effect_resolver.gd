class_name EffectResolver
extends RefCounted
## Atomic effect resolver (`resolve_effect`), hero passive hooks, and passive relic trigger hooks.

var dl: Node
var gs: Node
var evo: EvolutionSystem
var _minion_seq: int = 0


func _init(data_loader: Node, game_state: Node, evolution_system: EvolutionSystem) -> void:
	dl = data_loader
	gs = game_state
	evo = evolution_system


func choose_hero_target(rule: String, preferred_uid: String = "") -> Dictionary:
	var living: Array = gs.get_living_heroes()
	if living.is_empty():
		return {}

	var taunters: Array = gs.get_taunting_heroes()
	if not taunters.is_empty():
		if preferred_uid != "":
			for h in taunters:
				if str(h["uid"]) == preferred_uid:
					return h
		return taunters[0]

	if preferred_uid != "":
		for h in living:
			if str(h["uid"]) == preferred_uid:
				return h

	if rule == "front_hero":
		return living[0]
	return living[randi() % living.size()]


func resolve_target_unit(source: Dictionary, target: Dictionary, effect: Dictionary) -> Dictionary:
	var spec: String = str(effect.get("target", ""))
	if spec.is_empty() or spec == "explicit":
		return target
	if spec == "self":
		return source
	if spec == "same_target":
		return gs.last_effect_target if not gs.last_effect_target.is_empty() else target
	if spec == "killer":
		return gs.last_trigger_killer if not gs.last_trigger_killer.is_empty() else target
	if spec == "random_ally":
		var living: Array = gs.get_living_heroes()
		return living[randi() % living.size()] if not living.is_empty() else {}
	if spec == "random_enemy":
		var living_e: Array = gs.get_living_enemies()
		return living_e[randi() % living_e.size()] if not living_e.is_empty() else {}
	if spec == "front_hero":
		return choose_hero_target("front_hero")
	if spec == "random_hero":
		return choose_hero_target("random_hero")
	return target


func compute_attack_damage_detailed(source: Dictionary, target: Dictionary, effect: Dictionary) -> Dictionary:
	var dmg: float = float(effect.get("value", 0))
	if str(source.get("team", "")) == "hero":
		dmg += float(int(source.get("power_bonus", 0)))

	if effect.has("bonus_if_target_has") and target.has("statuses"):
		var req_raw: Variant = effect["bonus_if_target_has"]
		var required: Array = req_raw if req_raw is Array else [req_raw]
		var has_cond: bool = false
		for status_key in required:
			if int(target["statuses"].get(str(status_key), 0)) > 0:
				has_cond = true
				break
		if has_cond:
			dmg *= float(effect.get("bonus_multiplier", 1.0))

	if effect.has("bonus_if_source_low_hp") and not source.is_empty():
		var max_hp: float = maxf(1.0, float(int(source.get("max_hp", 1))))
		var ratio: float = float(int(source.get("hp", 1))) / max_hp
		if ratio <= float(effect["bonus_if_source_low_hp"]):
			dmg *= float(effect.get("bonus_multiplier", 1.5))

	if source.has("statuses") and int(source["statuses"].get("bless", 0)) > 0:
		dmg += 3.0

	if target.has("statuses") and int(target["statuses"].get("vulnerable", 0)) > 0:
		dmg = floorf(dmg * 1.5)

	var was_resisted: bool = false
	var pierced_resist: bool = false
	var dmg_type: String = str(effect.get("damage_type", ""))
	var resistances: Array = target.get("resistances", [])
	if dmg_type != "" and resistances.has(dmg_type):
		var pierce: float = clampf(float(effect.get("pierce_resist", 0.0)), 0.0, 1.0)
		if pierce >= 1.0:
			pierced_resist = true
		else:
			dmg = floorf(dmg * (0.75 + 0.25 * pierce))
			was_resisted = true

	return {
		"damage": maxi(0, int(floorf(dmg))),
		"was_resisted": was_resisted,
		"pierced_resist": pierced_resist
	}


func inflict_raw_damage(source: Dictionary, target: Dictionary, raw_damage: int, options: Dictionary = {}) -> void:
	if target.is_empty() or int(target.get("hp", 0)) <= 0:
		return
	var amount: int = maxi(0, raw_damage)
	var remaining: int = amount
	var absorbed: int = 0
	var bypass_block: bool = bool(options.get("bypass_block", false))

	if not bypass_block and int(target.get("block", 0)) > 0 and remaining > 0:
		absorbed = mini(int(target["block"]), remaining)
		target["block"] = int(target["block"]) - absorbed
		remaining -= absorbed

	if absorbed > 0 and str(target.get("team", "")) == "hero" and target.has("tracker"):
		var ms: Dictionary = target["tracker"]["milestones"]
		ms["damage_blocked"] = int(ms.get("damage_blocked", 0)) + absorbed
		if int(ms["damage_blocked"]) >= 35:
			evo.trigger_achievement("on_block_milestone")
		evo.check_hero_variant_milestones(target)

	var prev_hp: int = int(target["hp"])
	target["hp"] = maxi(0, prev_hp - remaining)

	gs.hit_triggered.emit(str(target.get("uid", "")))
	var t_pos := Vector2i(int(target.get("x", 0)), int(target.get("y", 0)))
	var pierced_resist: bool = bool(options.get("pierced_resist", false))
	var was_resisted: bool = bool(options.get("was_resisted", false))

	if remaining > 0:
		var tag_text: String = "-%d PIERCE!" % remaining if pierced_resist else ("-%d (Res)" % remaining if was_resisted else "-%d" % remaining)
		var default_col: Color = Color("#f28479") if str(target.get("team", "")) == "hero" else (Color("#f2a65a") if pierced_resist else Color("#f6cf78"))
		var col: Color = options.get("color", default_col)
		gs.floater_requested.emit(t_pos, tag_text, col)
		if remaining >= 10:
			gs.shake_requested.emit(minf(8.0, 2.5 + float(remaining) * 0.22))
			gs.sfx_requested.emit("heavy_hit")
		else:
			gs.sfx_requested.emit("hit")
	elif absorbed > 0:
		gs.floater_requested.emit(t_pos, "Blocked", Color("#7ec4f2"))
		gs.sfx_requested.emit("block")

	var source_label: String = str(options.get("label", source.get("name", "Effect")))
	var notes: Array[String] = []
	if absorbed > 0:
		notes.append("%d blocked" % absorbed)
	if bypass_block and int(target.get("block", 0)) > 0:
		notes.append("bypassed Block")
	if pierced_resist:
		notes.append("pierced resistance!")
	if was_resisted:
		notes.append("resisted")
	var note_suffix: String = " (%s)" % ", ".join(notes) if not notes.is_empty() else ""

	gs.append_log(
		"%s deals %d dmg to %s%s." % [source_label, remaining, target["name"], note_suffix],
		"enemy-hit" if str(target.get("team", "")) == "hero" else "damage"
	)

	if prev_hp > 0 and int(target["hp"]) == 0:
		handle_unit_death(source, target, str(options.get("damage_type", "")))


func handle_unit_death(killer: Dictionary, victim: Dictionary, damage_type: String = "") -> void:
	victim["block"] = 0
	victim["statuses"] = {}
	gs.append_log("%s falls!" % victim["name"], "death")

	if str(victim.get("team", "")) == "hero" and gs.active_hero_uid == str(victim.get("uid", "")):
		var living: Array = gs.get_living_heroes()
		gs.active_hero_uid = str(living[0]["uid"]) if not living.is_empty() else ""

	if str(victim.get("team", "")) == "enemy":
		evo.add_viewers(600 if bool(victim.get("is_boss", false)) else 120)
		var xp_reward: int = int(victim.get("xp_reward", 0))
		if xp_reward > 0:
			evo.award_party_xp(xp_reward, str(victim["name"]))
		evo.trigger_achievement("on_first_kill")

		var killer_team: String = str(killer.get("team", ""))
		if killer_team == "status":
			evo.trigger_achievement("on_dot_kill")
		elif killer_team == "hero" and killer.has("tracker"):
			var ms: Dictionary = killer["tracker"]["milestones"]
			ms["kills"] = int(ms.get("kills", 0)) + 1
			if int(ms["kills"]) >= 4:
				evo.trigger_achievement("on_kills_milestone")
			if damage_type != "" and victim.get("resistances", []).has(damage_type):
				ms["kill_resistant_enemy"] = int(ms.get("kill_resistant_enemy", 0)) + 1
				gs.append_log(
					"%s overcame %s's %s resistance with a killing blow!" % [killer["name"], victim["name"], damage_type.to_upper()],
					"relic"
				)
				evo.trigger_achievement("on_kill_resistant")
			evo.check_hero_variant_milestones(killer)
		elif killer_team == "minion":
			var owner: Dictionary = gs.get_hero_by_uid(str(killer.get("owner_uid", "")))
			if not owner.is_empty() and owner.has("tracker"):
				var oms: Dictionary = owner["tracker"]["milestones"]
				oms["summon_kills"] = int(oms.get("summon_kills", 0)) + 1
				if int(oms["summon_kills"]) >= 3:
					evo.trigger_achievement("on_summon_kills_milestone")
				evo.check_hero_variant_milestones(owner)

	if gs.suppress_death_triggers:
		return

	if not killer.is_empty() and str(killer.get("team", "")) == "hero" and str(victim.get("team", "")) == "enemy" and int(killer.get("hp", 0)) > 0:
		trigger_hero_passive(killer, "on_kill", victim)
		trigger_relics("on_kill", {"killer": killer, "victim": victim, "target": killer})

	for hero in gs.heroes:
		if int(hero["hp"]) > 0 and str(hero.get("passive", {}).get("trigger", "")) == "on_any_death":
			trigger_hero_passive(hero, "on_any_death", victim)


func trigger_hero_passive(hero: Dictionary, trigger_type: String, context_target: Dictionary) -> void:
	if hero.is_empty() or int(hero.get("hp", 0)) <= 0:
		return
	var passive: Dictionary = hero.get("passive", {})
	if passive.is_empty() or str(passive.get("trigger", "")) != trigger_type:
		return

	var lock_key: String = "%s:%s" % [hero["uid"], trigger_type]
	if gs.active_passive_locks.has(lock_key):
		return

	var saved_target: Dictionary = gs.last_effect_target
	var saved_overheal: int = gs.last_overheal
	gs.active_passive_locks[lock_key] = true

	gs.last_effect_target = context_target if not context_target.is_empty() else hero
	gs.append_log("[Passive] %s — %s: %s" % [hero["name"], passive["name"], passive["description"]], "passive")
	resolve_effect(hero, context_target if not context_target.is_empty() else hero, passive["effect"])

	gs.active_passive_locks.erase(lock_key)
	gs.last_effect_target = saved_target
	gs.last_overheal = saved_overheal


func trigger_relics(trigger_name: String, context: Dictionary = {}) -> void:
	if gs.relics.is_empty():
		return

	for relic in gs.relics:
		if str(relic.get("trigger", "")) != trigger_name or not relic.has("effect"):
			continue
		var relic_id: String = str(relic["id"])
		if gs.active_relic_locks.has(relic_id):
			continue
		var cond: Dictionary = relic.get("condition", {})
		if cond.has("status") and str(cond["status"]) != str(context.get("status", "")):
			continue

		var saved_target: Dictionary = gs.last_effect_target
		var saved_overheal: int = gs.last_overheal
		var saved_killer: Dictionary = gs.last_trigger_killer
		gs.active_relic_locks[relic_id] = true

		var default_target: Dictionary = context.get("target", context.get("killer", context.get("unit", {})))
		gs.last_effect_target = default_target
		gs.last_trigger_killer = context.get("killer", {})
		gs.append_log("[Relic] %s: %s" % [relic["name"], relic["description"]], "relic")

		var leader: Dictionary = gs.get_party_leader()
		var relic_source := {
			"uid": "relic_%s" % relic_id,
			"name": str(relic["name"]),
			"team": "relic",
			"statuses": {},
			"x": int(leader.get("x", 0)),
			"y": int(leader.get("y", 0))
		}
		resolve_effect(relic_source, default_target, relic["effect"])

		gs.active_relic_locks.erase(relic_id)
		gs.last_effect_target = saved_target
		gs.last_overheal = saved_overheal
		gs.last_trigger_killer = saved_killer


func resolve_effect(source: Dictionary, target: Dictionary, effect: Dictionary) -> void:
	if effect.is_empty() or not effect.has("type"):
		return

	var target_spec: String = str(effect.get("target", ""))
	if target_spec == "all_enemies":
		var sub_eff: Dictionary = effect.duplicate(true)
		sub_eff["target"] = "explicit"
		for enemy in gs.get_living_enemies():
			resolve_effect(source, enemy, sub_eff)
		return

	if target_spec == "all_heroes":
		var sub_eff: Dictionary = effect.duplicate(true)
		sub_eff["target"] = "explicit"
		for hero in gs.get_living_heroes():
			resolve_effect(source, hero, sub_eff)
		return

	var resolved_target := resolve_target_unit(source, target, effect)
	var eff_type: String = str(effect["type"])

	match eff_type:
		"damage":
			if resolved_target.is_empty() or int(resolved_target.get("hp", 0)) <= 0:
				return
			gs.last_effect_target = resolved_target
			var calc := compute_attack_damage_detailed(source, resolved_target, effect)
			inflict_raw_damage(source, resolved_target, int(calc["damage"]), {
				"bypass_block": bool(effect.get("bypass_block", false)),
				"damage_type": str(effect.get("damage_type", "")),
				"was_resisted": bool(calc["was_resisted"]),
				"pierced_resist": bool(calc["pierced_resist"])
			})

		"block":
			if resolved_target.is_empty() or int(resolved_target.get("hp", 0)) <= 0:
				return
			var raw_val: Variant = effect.get("value", 0)
			var amount: int = 0
			if raw_val is String and (raw_val == "overheal" or raw_val == "overheal_amount"):
				amount = gs.last_overheal
			else:
				amount = int(raw_val)
			amount = maxi(0, amount)
			if amount <= 0:
				return

			resolved_target["block"] = int(resolved_target.get("block", 0)) + amount
			if str(resolved_target.get("team", "")) == "enemy" and gs.phase == "ENEMY":
				resolved_target["gained_block_this_phase"] = true

			gs.floater_requested.emit(Vector2i(int(resolved_target["x"]), int(resolved_target["y"])), "+%d Block" % amount, Color("#7ec4f2"))
			gs.sfx_requested.emit("block")
			gs.append_log("%s gains %d Block." % [resolved_target["name"], amount], "block")

			if str(resolved_target.get("team", "")) == "hero":
				trigger_hero_passive(resolved_target, "on_block_gained", resolved_target)
				trigger_relics("on_block_gained", {
					"unit": resolved_target,
					"target": resolved_target,
					"value": amount
				})

		"heal":
			if resolved_target.is_empty() or int(resolved_target.get("hp", 0)) <= 0:
				return
			var raw_heal: int = maxi(0, int(effect.get("value", 0)))
			var low_bonus: int = int(effect.get("low_hp_bonus", 0))
			if low_bonus > 0 and float(int(resolved_target["hp"])) / maxf(1.0, float(int(resolved_target["max_hp"]))) <= 0.5:
				raw_heal += low_bonus
			var missing_hp: int = maxi(0, int(resolved_target["max_hp"]) - int(resolved_target["hp"]))
			var actual_heal: int = mini(raw_heal, missing_hp)
			var overheal: int = maxi(0, raw_heal - actual_heal)

			resolved_target["hp"] = int(resolved_target["hp"]) + actual_heal
			gs.last_effect_target = resolved_target
			gs.last_overheal = overheal

			var t_pos := Vector2i(int(resolved_target["x"]), int(resolved_target["y"]))
			if actual_heal > 0:
				gs.floater_requested.emit(t_pos, "+%d HP" % actual_heal, Color("#52b788"))
			elif overheal > 0:
				gs.floater_requested.emit(t_pos, "Overheal +%d" % overheal, Color("#52b788"))
			gs.sfx_requested.emit("heal")

			gs.append_log(
				"%s heals %s for %d HP%s." % [
					source["name"],
					resolved_target["name"],
					actual_heal,
					" (%d overheal)" % overheal if overheal > 0 else ""
				],
				"heal"
			)

			if overheal > 0 and str(source.get("team", "")) == "hero":
				if source.has("tracker"):
					var ms: Dictionary = source["tracker"]["milestones"]
					ms["overheal_converted"] = int(ms.get("overheal_converted", 0)) + overheal
					if int(ms["overheal_converted"]) >= 15:
						evo.trigger_achievement("on_overheal_milestone")
					evo.check_hero_variant_milestones(source)
				trigger_hero_passive(source, "on_overheal", resolved_target)

		"apply_status":
			if resolved_target.is_empty() or int(resolved_target.get("hp", 0)) <= 0:
				return
			var status_key: String = str(effect.get("status", ""))
			var stacks: int = maxi(0, int(effect.get("value", 0)))
			if status_key.is_empty() or stacks <= 0:
				return

			resolved_target["statuses"][status_key] = int(resolved_target["statuses"].get(status_key, 0)) + stacks
			gs.last_effect_target = resolved_target

			var label: String = str(gs.STATUS_DEFINITIONS.get(status_key, {}).get("label", status_key))
			gs.floater_requested.emit(Vector2i(int(resolved_target["x"]), int(resolved_target["y"])), "+%d %s" % [stacks, label], Color("#f2a65a"))
			gs.append_log("%s gains %d %s." % [resolved_target["name"], stacks, label], "status")

			if str(source.get("team", "")) == "hero":
				trigger_hero_passive(source, "on_status_applied", resolved_target)
				trigger_relics("on_status_applied", {
					"source": source,
					"target": resolved_target,
					"status": status_key,
					"value": stacks
				})

		"detonate_status":
			if resolved_target.is_empty() or int(resolved_target.get("hp", 0)) <= 0:
				return
			var status_key: String = str(effect.get("status", ""))
			var stacks: int = int(resolved_target["statuses"].get(status_key, 0))
			if stacks <= 0:
				return

			resolved_target["statuses"].erase(status_key)
			var dmg_per_stack: int = int(effect.get("damage_per_stack", 0))
			var detonate_dmg: int = stacks * dmg_per_stack
			var label: String = str(gs.STATUS_DEFINITIONS.get(status_key, {}).get("label", status_key))

			if status_key == "burn" and str(source.get("team", "")) == "hero" and source.has("tracker"):
				var ms: Dictionary = source["tracker"]["milestones"]
				ms["burn_detonated"] = int(ms.get("burn_detonated", 0)) + stacks
				evo.check_hero_variant_milestones(source)

			evo.add_viewers(160)
			evo.trigger_achievement("on_detonate")
			gs.shake_requested.emit(6.5)
			gs.append_log("%s detonates %d %s on %s for %d damage!" % [source["name"], stacks, label, resolved_target["name"], detonate_dmg], "damage")
			inflict_raw_damage(source, resolved_target, detonate_dmg, {
				"label": "%s Detonation" % label,
				"damage_type": "fire" if status_key == "burn" else "",
				"color": Color("#f28444")
			})

		"displace":
			if resolved_target.is_empty() or int(resolved_target.get("hp", 0)) <= 0 or source.is_empty():
				return
			var dist: int = maxi(1, int(effect.get("distance", 1)))
			var raw_dx: int = int(resolved_target["x"]) - int(source["x"])
			var raw_dy: int = int(resolved_target["y"]) - int(source["y"])
			var step_x: int = 0
			var step_y: int = 0
			if absi(raw_dx) >= absi(raw_dy):
				step_x = 1 if raw_dx >= 0 else -1
			else:
				step_y = 1 if raw_dy >= 0 else -1
			var is_pull: bool = str(effect.get("mode", "push")) == "pull"
			if is_pull:
				step_x = -step_x
				step_y = -step_y

			var collided: bool = false
			var uid: String = str(resolved_target["uid"])
			for _i in range(dist):
				var nx: int = int(resolved_target["x"]) + step_x
				var ny: int = int(resolved_target["y"]) + step_y
				if not GridUtils.is_tile_walkable(gs, nx, ny) or GridUtils.is_tile_occupied(gs, nx, ny, uid):
					collided = true
					break
				resolved_target["x"] = nx
				resolved_target["y"] = ny

			var col_dmg: int = int(effect.get("collision_damage", 0))
			var t_pos := Vector2i(int(resolved_target["x"]), int(resolved_target["y"]))
			if collided and col_dmg > 0:
				gs.shake_requested.emit(5.5)
				gs.floater_requested.emit(t_pos, "Slam!", Color("#e58942"))
				inflict_raw_damage(source, resolved_target, col_dmg, {
					"label": "Collision",
					"damage_type": "physical"
				})
			else:
				gs.floater_requested.emit(t_pos, "Pulled!" if is_pull else "Pushed!", Color("#d6a24a"))
				gs.append_log("%s is %s to (%d,%d)." % [resolved_target["name"], "pulled" if is_pull else "pushed", t_pos.x, t_pos.y], "status")

		"summon":
			var max_count: int = int(effect.get("max_count", 3))
			if gs.minions.size() >= max_count:
				gs.append_log("%s cannot summon another minion (max %d active)." % [source["name"], max_count], "muted")
				return

			var owner_hero: Dictionary = {}
			if str(source.get("team", "")) == "hero":
				owner_hero = source
			else:
				for h in gs.heroes:
					if str(h["class_id"]) == "bone_caller" and int(h["hp"]) > 0:
						owner_hero = h
						break
				if owner_hero.is_empty():
					owner_hero = gs.get_party_leader()

			var spawn_spot := Vector2i(2, 2)
			var explicit_tile: Variant = effect.get("spawn_tile", null)
			if explicit_tile is Vector2i and GridUtils.is_tile_walkable(gs, explicit_tile.x, explicit_tile.y) and not GridUtils.is_tile_occupied(gs, explicit_tile.x, explicit_tile.y):
				spawn_spot = explicit_tile
			elif not owner_hero.is_empty():
				spawn_spot = GridUtils.find_nearest_free_tile(gs, int(owner_hero["x"]), int(owner_hero["y"]))

			_minion_seq += 1
			var unit_id: String = str(effect.get("unit", "skeleton"))
			var minion := {
				"uid": "minion_%d" % _minion_seq,
				"team": "minion",
				"unit_id": unit_id,
				"sprite_id": unit_id,
				"name": str(effect.get("name", "Skeleton")),
				"attack": int(effect.get("attack", dl.get_base_skeleton_attack())),
				"attack_range": int(effect.get("attack_range", 1)),
				"ai_behavior": str(effect.get("ai_behavior", "rush_nearest")),
				"owner_uid": str(owner_hero.get("uid", "")),
				"x": spawn_spot.x,
				"y": spawn_spot.y
			}
			gs.minions.append(minion)

			var eff_atk: int = gs.get_effective_minion_attack(minion)
			gs.floater_requested.emit(spawn_spot, "+%s" % minion["name"], Color("#a3d4cb"))
			gs.sfx_requested.emit("summon")
			var rng_str: String = ", Rng %d" % int(minion["attack_range"]) if int(minion["attack_range"]) > 1 else ""
			gs.append_log(
				"%s summons a %s pet (%d ATK%s) at (%d,%d) following %s [%d/%d]." % [
					source["name"],
					minion["name"],
					eff_atk,
					rng_str,
					spawn_spot.x,
					spawn_spot.y,
					owner_hero.get("name", "Party"),
					gs.minions.size(),
					max_count
				],
				"summon"
			)
			evo.trigger_achievement("on_summon")

		"sacrifice_minion":
			var target_uid: String = str(effect.get("sacrifice_uid", ""))
			var count: int = maxi(1, int(effect.get("value", effect.get("count", 1))))
			var sacrificed: int = 0
			gs.suppress_death_triggers = true
			if target_uid != "":
				for i in range(gs.minions.size() - 1, -1, -1):
					if str(gs.minions[i].get("uid", "")) == target_uid:
						var popped: Dictionary = gs.minions[i]
						gs.minions.remove_at(i)
						gs.floater_requested.emit(Vector2i(int(popped["x"]), int(popped["y"])), "DETONATED!", Color("#e57642"))
						gs.shake_requested.emit(6.5)
						sacrificed += 1
						break
			else:
				for _i in range(count):
					if not gs.minions.is_empty():
						var popped: Dictionary = gs.minions.pop_back()
						gs.floater_requested.emit(Vector2i(int(popped["x"]), int(popped["y"])), "Shattered!", Color("#e57642"))
						sacrificed += 1
			gs.suppress_death_triggers = false
			if sacrificed > 0:
				gs.append_log("%s detonates %d Skeleton pet!" % [source["name"], sacrificed], "summon")

		"command_minion":
			var m_uid: String = str(effect.get("minion_uid", ""))
			var minion: Dictionary = gs.get_minion_by_uid(m_uid) if m_uid != "" else (gs.minions[0] if not gs.minions.is_empty() else {})
			if minion.is_empty() or resolved_target.is_empty() or int(resolved_target.get("hp", 0)) <= 0:
				return
			var m_pos := Vector2i(int(minion["x"]), int(minion["y"]))
			var t_pos := Vector2i(int(resolved_target["x"]), int(resolved_target["y"]))
			var atk_rng: int = maxi(1, int(minion.get("attack_range", 1)))
			var bonus_move: int = int(effect.get("bonus_move", 2))
			if GridUtils.manhattan_dist(m_pos, t_pos) > atk_rng and bonus_move > 0:
				var path := GridUtils.find_shortest_path(gs, m_pos, t_pos, true, str(minion["uid"]), true, "minion")
				if path.size() > 1:
					var steps_needed: int = maxi(1, GridUtils.manhattan_dist(m_pos, t_pos) - atk_rng)
					var walk_n: int = mini(mini(bonus_move, path.size() - 1), steps_needed)
					var last_valid := m_pos
					for i in range(walk_n):
						var step_p: Vector2i = path[i]
						if not GridUtils.is_tile_occupied(gs, step_p.x, step_p.y, str(minion["uid"])):
							last_valid = step_p
					minion["x"] = last_valid.x
					minion["y"] = last_valid.y
					m_pos = last_valid
			var eff_atk: int = gs.get_effective_minion_attack(minion) + int(effect.get("bonus_damage", 2))
			gs.lunge_triggered.emit(str(minion["uid"]), m_pos, t_pos)
			gs.append_log("%s commands %s to strike %s!" % [source["name"], minion["name"], resolved_target["name"]], "summon")
			resolve_effect(minion, resolved_target, {
				"type": "damage",
				"damage_type": str(effect.get("damage_type", "necrotic")),
				"value": eff_atk
			})

		"gain_ap":
			var gain: int = maxi(0, int(effect.get("value", 0)))
			if gain <= 0:
				return
			gs.ap += gain
			gs.append_log("Party gains +%d AP (%d AP available)." % [gain, gs.ap], "ap")

		_:
			push_warning("EffectResolver: Unhandled atomic effect type '%s'" % eff_type)
