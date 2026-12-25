class_name EvolutionSystem
extends RefCounted
## Tag-based ability evolution engine, 2-stage Level-Up Draft:
##   Stage 1: Pick 1 of 5 Ability Add/Upgrade choices (class-biased + small cross-class low-tier wildcard chance;
##            Rare & Epic upgrades HARD-LOCKED behind linked achievements).
##   Stage 2: Secondary Stat Increase selection (pick 1 of 3 declarative stat upgrades).

var dl: Node
var gs: Node


func _init(data_loader: Node, game_state: Node) -> void:
	dl = data_loader
	gs = game_state


func add_viewers(delta: int) -> void:
	gs.viewers = maxi(0, gs.viewers + delta)


func record_skill_tags(hero: Dictionary, skill: Dictionary) -> void:
	if hero.is_empty() or not hero.has("tracker"):
		return
	var tags_dict: Dictionary = hero["tracker"]["tags"]
	for tag in skill.get("tags", []):
		var key: String = str(tag)
		tags_dict[key] = int(tags_dict.get(key, 0)) + 1


func check_hero_variant_milestones(hero: Dictionary) -> void:
	if hero.is_empty() or not hero.has("tracker"):
		return
	var milestones: Dictionary = hero["tracker"]["milestones"]
	for sid in hero.get("skills", []):
		var skill_id: String = str(sid)
		var base: Dictionary = dl.skills_by_id.get(skill_id, {})
		if not base.has("variant") or not (base["variant"] is Dictionary):
			continue
		var variant: Dictionary = base["variant"]
		if not variant.has("unlock_milestone") or not (variant["unlock_milestone"] is Dictionary):
			continue
		if hero["unlocked_variants"].has(skill_id):
			continue

		var ms_spec: Dictionary = variant["unlock_milestone"]
		var ms_key: String = str(ms_spec.get("milestone", ""))
		var threshold: int = int(ms_spec.get("threshold", 999))
		var cur_val: int = int(milestones.get(ms_key, 0))
		if cur_val >= threshold:
			hero["unlocked_variants"][skill_id] = str(variant["variant_id"])
			gs.append_log(
				"[Variant Unlocked] %s unlocked %s -> %s (%s: %d/%d)! Toggle on the skill card or evolve on level-up." % [
					hero["name"],
					base["name"],
					variant["variant_name"],
					ms_key,
					cur_val,
					threshold
				],
				"relic"
			)
			gs.floater_requested.emit(Vector2i(int(hero["x"]), int(hero["y"])), "Variant: %s" % variant["variant_name"], Color("#f6cf78"))


func toggle_hero_skill_variant(hero_uid: String, skill_id: String) -> bool:
	var hero: Dictionary = gs.get_hero_by_uid(hero_uid)
	if hero.is_empty() or not hero["unlocked_variants"].has(skill_id):
		return false
	var next_val: bool = not bool(hero["active_variants"].get(skill_id, false))
	hero["active_variants"][skill_id] = next_val
	var eff := SkillInterpreter.get_effective_skill(dl, hero, skill_id)
	gs.append_log(
		"%s switched skill to %s%s." % [
			hero["name"],
			eff.get("name", skill_id),
			" (Evolved Variant)" if next_val else " (Base)"
		],
		"skill"
	)
	gs.pending_skill.clear()
	gs.notify_state_changed()
	return true


func meets_requirement_block(hero: Dictionary, req: Variant) -> bool:
	if req == null or not (req is Dictionary) or req.is_empty():
		return true
	var tracker: Dictionary = hero.get("tracker", {})
	var tags_map: Dictionary = tracker.get("tags", {})
	var ms_map: Dictionary = tracker.get("milestones", {})

	if req.has("tags") and req["tags"] is Dictionary:
		for tag_key in req["tags"].keys():
			if int(tags_map.get(tag_key, 0)) < int(req["tags"][tag_key]):
				return false
	if req.has("milestones") and req["milestones"] is Dictionary:
		for ms_key in req["milestones"].keys():
			if int(ms_map.get(ms_key, 0)) < int(req["milestones"][ms_key]):
				return false
	return true


func get_hero_top_tags(hero: Dictionary, limit: int = 3) -> Array:
	var entries: Array = []
	var tags_map: Dictionary = hero.get("tracker", {}).get("tags", {})
	for k in tags_map.keys():
		var cnt: int = int(tags_map[k])
		if cnt > 0:
			entries.append([str(k), cnt])
	entries.sort_custom(func(a: Array, b: Array) -> bool: return int(a[1]) > int(b[1]))
	if entries.size() > limit:
		entries.resize(limit)
	return entries


func compute_tag_affinity(hero: Dictionary, tags: Array) -> int:
	var total: int = 0
	var tags_map: Dictionary = hero.get("tracker", {}).get("tags", {})
	for t in tags:
		total += int(tags_map.get(str(t), 0))
	return total


func get_matching_achievement_names(achievement_ids: Array) -> Array[String]:
	var names: Array[String] = []
	for aid in achievement_ids:
		var sid: String = str(aid)
		if gs.unlocked_achievements.has(sid):
			var found_title: String = sid
			for ach in dl.achievements:
				if str(ach.get("id", "")) == sid:
					found_title = str(ach.get("title", sid)).replace("NEW ACHIEVEMENT! ", "")
					break
			names.append(found_title)
	return names


func _pick_weighted_choice(pool: Array) -> Dictionary:
	if pool.is_empty():
		return {}
	var total_weight: float = 0.0
	for item in pool:
		total_weight += maxf(0.05, float(item.get("weight", 1.0)))
	var roll: float = randf() * total_weight
	for i in range(pool.size()):
		roll -= maxf(0.05, float(pool[i].get("weight", 1.0)))
		if roll <= 0.0:
			var picked: Dictionary = pool[i]
			pool.remove_at(i)
			return picked
	return pool.pop_back()


func _is_achievement_locked(rarity: String, achievement_ids: Array) -> bool:
	if not dl.achievement_locked_rarities.has(rarity):
		return false
	if achievement_ids.is_empty():
		return false
	return get_matching_achievement_names(achievement_ids).is_empty()


func _variant_milestone_achievements(milestone_key: String) -> Array:
	match milestone_key:
		"kill_resistant_enemy":
			return ["ach_resist_breaker"]
		"damage_blocked":
			return ["ach_iron_bastion"]
		"overheal_converted":
			return ["ach_overheal_shield"]
		"summon_kills":
			return ["ach_unpaid_labor", "ach_skeleton_crew"]
		"kills":
			return ["ach_executioner"]
		"burn_detonated":
			return ["ach_pyromania"]
		_:
			return []


## Stage 1 Level-Up Draft: generates 5 choices (1 of 5) that ALWAYS add a new skill OR upgrade/evolve a skill.
## Own-class evolutions & skills are heavily biased; a small chance can roll cross-class low-tier abilities.
## Rare & Epic evolutions/variants are strictly HARD-LOCKED behind their linked achievements.
func generate_level_up_choices(hero: Dictionary) -> Array:
	var draft_count: int = maxi(3, int(dl.ability_draft_count))
	var own_class_id: String = str(hero.get("class_id", ""))
	var own_class_skills: Dictionary = dl.class_skill_map.get(own_class_id, {})

	var own_evo_pool: Array = []
	var cross_evo_pool: Array = []
	var own_skill_pool: Array = []
	var cross_low_tier_pool: Array = []
	var skill_mod_pool: Array = []
	var covered_variants: Dictionary = {}
	var covered_skills: Dictionary = {}

	# 1. Eligible Ability Evolutions from data/evolutions.json (only entries that add/upgrade a skill!)
	for evo in dl.evolutions_list:
		var evo_id: String = str(evo["id"])
		if hero["claimed_evolutions"].has(evo_id):
			continue
		var allowed_base: String = str(evo.get("allowed_base", "any"))
		if allowed_base != "any" and allowed_base != own_class_id:
			continue

		var grants: Dictionary = evo.get("grants", {})
		var adds_or_upgrades_skill: bool = (
			str(grants.get("unlock_skill", "")) != ""
			or str(grants.get("unlock_variant", "")) != ""
			or (grants.has("skill_modifier") and grants["skill_modifier"] is Dictionary)
		)
		if not adds_or_upgrades_skill:
			continue

		var rarity: String = str(evo.get("rarity", "Common"))
		var primary_met: bool = meets_requirement_block(hero, evo.get("requires", {}))
		var alt_met: bool = false
		if evo.has("alt_requires") and evo["alt_requires"] is Dictionary:
			alt_met = meets_requirement_block(hero, evo["alt_requires"])
		if not primary_met and not alt_met:
			continue

		var rel_achs: Array = evo.get("relevant_achievements", []) if evo.get("relevant_achievements") is Array else []
		if _is_achievement_locked(rarity, rel_achs):
			continue

		var evo_tags: Array = evo.get("tags", [])
		var tag_uses: int = compute_tag_affinity(hero, evo_tags)
		var is_own_class: bool = (allowed_base == own_class_id)
		var class_mult: float = float(dl.own_class_weight_multiplier) if is_own_class else 1.0
		var rarity_mult: float = float(dl.rarity_weights.get(rarity, 1.0))
		var matched_achs := get_matching_achievement_names(rel_achs)
		var ach_mult: float = dl.achievement_weight_multiplier if not matched_achs.is_empty() else 1.0

		var reason_parts: Array[String] = []
		if is_own_class:
			reason_parts.append("Class Evolution")
		if tag_uses > 0:
			var top_used: Array[String] = []
			var hero_tags: Dictionary = hero["tracker"]["tags"]
			for t in evo_tags:
				var cnt: int = int(hero_tags.get(str(t), 0))
				if cnt > 0:
					top_used.append("%s x%d" % [str(t), cnt])
			if not top_used.is_empty():
				reason_parts.append("Tags: %s" % ", ".join(top_used))
		if not matched_achs.is_empty():
			reason_parts.append("Achievement: %s" % matched_achs[0])

		var bonus_chips: Array[String] = []
		var unlock_var: String = str(grants.get("unlock_variant", ""))
		if unlock_var != "":
			covered_variants[unlock_var] = true
			var base_sid: String = str(dl.variant_to_base_skill_id.get(unlock_var, ""))
			if base_sid != "" and dl.skills_by_id.has(base_sid):
				var v_name: String = str(dl.skills_by_id[base_sid].get("variant", {}).get("variant_name", unlock_var))
				bonus_chips.append("Evolves -> %s" % v_name)

		var unlock_sk: String = str(grants.get("unlock_skill", ""))
		if unlock_sk != "" and not hero["skills"].has(unlock_sk) and dl.skills_by_id.has(unlock_sk):
			covered_skills[unlock_sk] = true
			bonus_chips.append("+Skill: %s" % str(dl.skills_by_id[unlock_sk]["name"]))

		if grants.has("skill_modifier") and grants["skill_modifier"] is Dictionary:
			var sm: Dictionary = grants["skill_modifier"]
			var op: String = str(sm.get("op", ""))
			if op == "modify_damage":
				bonus_chips.append("+%d Skill DMG" % int(sm.get("delta", 2)))
			elif op == "modify_cooldown":
				bonus_chips.append("%d Skill CD" % int(sm.get("delta", -1)))
			elif op == "modify_range":
				bonus_chips.append("+%d Skill Rng" % int(sm.get("delta", 1)))

		var is_generic_mod: bool = (unlock_var == "" and unlock_sk == "")
		var choice := {
			"kind": "evolution",
			"id": evo_id,
			"evo": evo,
			"name": str(evo["name"]),
			"rarity": rarity,
			"is_ability_upgrade": true,
			"is_cross_class": not is_own_class and allowed_base == "any",
			"category_label": "Skill Upgrade" if is_generic_mod else ("Class Evolution" if is_own_class else "Outcome Evolution"),
			"tags": evo_tags.duplicate(),
			"description": str(evo.get("description", "")),
			"reason": " • ".join(reason_parts) if not reason_parts.is_empty() else "Ability Upgrade",
			"bonus_chips": bonus_chips,
			"weight": (1.0 + float(tag_uses) * 0.5) * rarity_mult * ach_mult * class_mult
		}
		if is_generic_mod:
			skill_mod_pool.append(choice)
		elif is_own_class:
			own_evo_pool.append(choice)
		else:
			cross_evo_pool.append(choice)

	# 2. Direct achievement-unlocked Skill Variants
	for sid in hero.get("skills", []):
		var skill_id: String = str(sid)
		var base: Dictionary = dl.skills_by_id.get(skill_id, {})
		if not base.has("variant") or not (base["variant"] is Dictionary):
			continue
		if bool(hero["active_variants"].get(skill_id, false)):
			continue
		var variant: Dictionary = base["variant"]
		var vid: String = str(variant.get("variant_id", ""))
		if covered_variants.has(vid):
			continue

		var ms_spec: Dictionary = variant.get("unlock_milestone", {})
		var ms_key: String = str(ms_spec.get("milestone", ""))
		var ms_thresh: int = int(ms_spec.get("threshold", 999))
		var is_unlocked: bool = hero["unlocked_variants"].has(skill_id) or (
			ms_key != "" and int(hero["tracker"]["milestones"].get(ms_key, 0)) >= ms_thresh
		)
		if not is_unlocked:
			continue

		var rarity: String = "Epic" if ms_key == "kill_resistant_enemy" else "Rare"
		var req_achs: Array = _variant_milestone_achievements(ms_key)
		if _is_achievement_locked(rarity, req_achs):
			continue

		var tag_uses: int = compute_tag_affinity(hero, base.get("tags", []))
		own_evo_pool.append({
			"kind": "variant_upgrade",
			"id": "var_%s" % vid,
			"base_skill_id": skill_id,
			"variant_id": vid,
			"name": "%s -> %s" % [base["name"], variant["variant_name"]],
			"rarity": rarity,
			"is_ability_upgrade": true,
			"is_cross_class": false,
			"category_label": "Skill Variant",
			"tags": base.get("tags", []).duplicate(),
			"description": str(variant.get("tradeoff_summary", "")),
			"reason": "Achievement & Milestone (%s)" % ms_key.replace("_", " "),
			"bonus_chips": ["Upgrades %s" % base["name"], str(variant["variant_name"])],
			"weight": (1.0 + float(tag_uses) * 0.5) * float(dl.rarity_weights.get(rarity, 2.2)) * dl.achievement_weight_multiplier * dl.own_class_weight_multiplier
		})

	# 3. Unowned Skills: Own-Class skills (strongly weighted) vs Cross-Class Low-Tier Wildcards (small chance)
	var base_class_ids: Dictionary = {}
	for c in dl.classes_list:
		base_class_ids[str(c["id"])] = true

	for sk in dl.skills_list:
		var sid: String = str(sk["id"])
		if hero["skills"].has(sid) or covered_skills.has(sid):
			continue
		var sk_class: String = str(sk.get("class_id", ""))
		# Achievement-exclusive outcome skills ("any") only unlock through their Rare evolutions above
		if sk_class == "any":
			continue
		# Skip Bone Caller minion-dependent skills for non-Bone Callers
		if int(sk.get("requires_minions", 0)) > 0 and own_class_id != "bone_caller":
			continue

		var is_own: bool = own_class_skills.has(sid)
		var is_low_tier_cross: bool = (not is_own) and base_class_ids.has(sk_class)
		if not is_own and not is_low_tier_cross:
			continue

		var sk_tags: Array = sk.get("tags", [])
		var tag_uses: int = compute_tag_affinity(hero, sk_tags)
		var range_val: int = int(sk.get("range", 0))
		var target_str: String = str(gs.TARGET_LABELS.get(sk.get("target", ""), sk.get("target", "")))

		var sk_choice := {
			"kind": "new_skill",
			"id": "skill_%s" % sid,
			"skill_id": sid,
			"name": str(sk["name"]),
			"rarity": "Uncommon" if is_own else "Common",
			"is_ability_upgrade": true,
			"is_cross_class": is_low_tier_cross,
			"category_label": "Class Ability" if is_own else "Cross-Class Wildcard",
			"tags": sk_tags.duplicate(),
			"description": str(sk.get("description", "")),
			"reason": "Class Synergy" if is_own else "Alternate Low-Tier Technique",
			"bonus_chips": ["%d AP" % int(sk.get("ap_cost", 1)), "Rng %d" % range_val if range_val > 0 else target_str],
			"weight": (1.0 + float(tag_uses) * 0.5) * (dl.own_class_weight_multiplier if is_own else 0.75)
		}
		if is_own:
			own_skill_pool.append(sk_choice)
		else:
			cross_low_tier_pool.append(sk_choice)

	# Compose 5 distinct Skill Add/Upgrade choices with strong own-class bias
	# and a small chance (~25% per slot / max 1 wildcard) for an alternate low-tier cross-class ability!
	var chosen: Array = []
	var used_ids: Dictionary = {}

	var try_pick := func(pool: Array) -> bool:
		var filtered: Array = []
		for c in pool:
			if not used_ids.has(c["id"]):
				filtered.append(c)
		if filtered.is_empty():
			return false
		var pick := _pick_weighted_choice(filtered)
		if pick.is_empty():
			return false
		used_ids[pick["id"]] = true
		chosen.append(pick)
		return true

	# Slot 1: Prioritize own-class evolution / achievement-unlocked outcome evolution
	var primary_evos: Array = []
	primary_evos.append_array(own_evo_pool)
	primary_evos.append_array(cross_evo_pool)
	try_pick.call(primary_evos)

	# Slot 2: Own-class unowned ability or second own-class evolution
	if not try_pick.call(own_skill_pool):
		try_pick.call(primary_evos)

	# Small chance to roll 1 alternate low-tier cross-class ability
	if not cross_low_tier_pool.is_empty() and randf() < float(dl.cross_class_low_tier_chance):
		try_pick.call(cross_low_tier_pool)

	# Fill remaining slots up to draft_count (5) favoring own-class pool -> skill_mod_pool -> cross_low_tier_pool
	var own_combined: Array = []
	own_combined.append_array(own_evo_pool)
	own_combined.append_array(cross_evo_pool)
	own_combined.append_array(own_skill_pool)
	own_combined.append_array(skill_mod_pool)

	while chosen.size() < draft_count:
		if not try_pick.call(own_combined):
			break
	while chosen.size() < draft_count:
		if not try_pick.call(cross_low_tier_pool):
			break

	# Guaranteed Skill Upgrade safety net (always upgrades an owned skill, never a pure stat!)
	var owned_skills: Array = hero.get("skills", [])
	var safety_ops: Array = [
		{"op": "modify_damage", "delta": 2, "label": "Honed Strike", "desc": "Upgrade %s: +2 base damage."},
		{"op": "modify_range", "delta": 1, "label": "Extended Reach", "desc": "Upgrade %s: +1 tile range."},
		{"op": "modify_cooldown", "delta": -1, "min": 0, "label": "Practiced Cadence", "desc": "Upgrade %s: -1 turn cooldown."},
		{"op": "modify_damage", "delta": 3, "label": "Sharpened Mastery", "desc": "Upgrade %s: +3 base damage."},
		{"op": "modify_effect", "effect_type": "block", "delta": 3, "label": "Reinforced Form", "desc": "Upgrade %s: +3 Block gained."}
	]
	var safety_idx: int = 0
	while chosen.size() < draft_count and not owned_skills.is_empty():
		var spec: Dictionary = safety_ops[safety_idx % safety_ops.size()]
		var target_sid: String = str(owned_skills[safety_idx % owned_skills.size()])
		var eff_sk := SkillInterpreter.get_effective_skill(dl, hero, target_sid)
		var sk_name: String = str(eff_sk.get("name", target_sid))
		var cid: String = "skill_refine_%d_%d" % [int(hero["level"]), safety_idx]
		safety_idx += 1
		if used_ids.has(cid):
			continue
		used_ids[cid] = true
		chosen.append({
			"kind": "skill_upgrade",
			"id": cid,
			"skill_id": target_sid,
			"mod": spec,
			"name": "%s: %s" % [spec["label"], sk_name],
			"rarity": "Common",
			"is_ability_upgrade": true,
			"is_cross_class": false,
			"category_label": "Skill Upgrade",
			"tags": eff_sk.get("tags", []).duplicate(),
			"description": str(spec["desc"]) % sk_name,
			"reason": "Direct Ability Refinement",
			"bonus_chips": ["Upgrades %s" % sk_name]
		})

	chosen.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ra: int = dl.rarity_order.find(str(a.get("rarity", "Common")))
		var rb: int = dl.rarity_order.find(str(b.get("rarity", "Common")))
		if ra < 0:
			ra = 99
		if rb < 0:
			rb = 99
		return ra < rb
	)

	return chosen


## Stage 2 Level-Up Draft: Secondary Stat Increase Selection (pick 1 of 3).
func generate_stat_choices(_hero: Dictionary) -> Array:
	var pool: Array = dl.stat_upgrades_list.duplicate(true)
	pool.shuffle()
	var count: int = mini(maxi(1, int(dl.stat_draft_count)), pool.size())
	var out: Array = []
	for i in range(count):
		out.append(pool[i])
	return out


func apply_level_up_choice(hero_uid: String, choice_index: int) -> bool:
	var hero: Dictionary = gs.get_hero_by_uid(hero_uid)
	if hero.is_empty() or choice_index < 0 or choice_index >= gs.active_level_up_choices.size():
		return false

	var choice: Dictionary = gs.active_level_up_choices[choice_index]
	var kind: String = str(choice.get("kind", ""))

	match kind:
		"evolution":
			var evo: Dictionary = choice["evo"]
			hero["claimed_evolutions"].append(str(evo["id"]))
			var grants: Dictionary = evo.get("grants", {})
			var hp_bonus: int = int(grants.get("hp_bonus", 0))
			if hp_bonus > 0:
				hero["max_hp"] = int(hero["max_hp"]) + hp_bonus
				hero["hp"] = mini(int(hero["max_hp"]), int(hero["hp"]) + hp_bonus)
			var move_bonus: int = int(grants.get("move_bonus", 0))
			if move_bonus > 0:
				hero["move_range"] = int(hero["move_range"]) + move_bonus

			var unlock_var: String = str(grants.get("unlock_variant", ""))
			if unlock_var != "":
				var base_id: String = str(dl.variant_to_base_skill_id.get(unlock_var, ""))
				if base_id != "":
					if not hero["skills"].has(base_id):
						hero["skills"].append(base_id)
						hero["cooldowns"][base_id] = 0
					hero["unlocked_variants"][base_id] = unlock_var
					hero["active_variants"][base_id] = true

			var unlock_sk: String = str(grants.get("unlock_skill", ""))
			if unlock_sk != "" and not hero["skills"].has(unlock_sk):
				hero["skills"].append(unlock_sk)
				hero["cooldowns"][unlock_sk] = 0

			if grants.has("skill_modifier") and grants["skill_modifier"] is Dictionary:
				var sm: Dictionary = grants["skill_modifier"]
				var target_sid := SkillInterpreter.find_matching_owned_skill_id(dl, hero, str(sm.get("match_tag", "")))
				if target_sid != "":
					var mod: Dictionary = sm.duplicate(true)
					mod["skill_id"] = target_sid
					var op: String = str(mod.get("op", ""))
					if op == "modify_damage":
						mod["note"] = "+%d dmg" % int(mod.get("delta", 0))
					elif op == "modify_cooldown":
						mod["note"] = "%d CD" % int(mod.get("delta", 0))
					elif op == "modify_range":
						mod["note"] = "+%d Rng" % int(mod.get("delta", 0))
					hero["skill_modifiers"].append(mod)

			gs.append_log(
				"ABILITY EVOLVED [%s]! %s claimed %s — %s" % [evo.get("rarity", "Common"), hero["name"], evo["name"], evo.get("description", "")],
				"relic"
			)
			gs.floater_requested.emit(Vector2i(int(hero["x"]), int(hero["y"])), "EVOLVED: %s" % evo["name"], Color("#f6cf78"))
			trigger_achievement("on_ability_evolved")

		"variant_upgrade":
			var base_sid: String = str(choice["base_skill_id"])
			hero["unlocked_variants"][base_sid] = str(choice["variant_id"])
			hero["active_variants"][base_sid] = true
			var eff := SkillInterpreter.get_effective_skill(dl, hero, base_sid)
			gs.append_log("SKILL VARIANT ACTIVATED! %s evolved %s -> %s!" % [hero["name"], eff["base_name"], eff["name"]], "relic")
			gs.floater_requested.emit(Vector2i(int(hero["x"]), int(hero["y"])), "%s!" % eff["name"], Color("#f6cf78"))
			trigger_achievement("on_ability_evolved")

		"new_skill":
			var sid: String = str(choice["skill_id"])
			if not hero["skills"].has(sid):
				hero["skills"].append(sid)
				hero["cooldowns"][sid] = 0
			gs.append_log("NEW ABILITY LEARNED! %s learned %s (%s)." % [hero["name"], choice["name"], choice["reason"]], "skill")
			gs.floater_requested.emit(Vector2i(int(hero["x"]), int(hero["y"])), "+%s" % choice["name"], Color("#a3d4cb"))

		"skill_upgrade":
			var target_sid: String = str(choice.get("skill_id", ""))
			var spec: Dictionary = choice.get("mod", {}).duplicate(true)
			spec["skill_id"] = target_sid
			var op: String = str(spec.get("op", ""))
			if op == "modify_damage":
				spec["note"] = "+%d dmg" % int(spec.get("delta", 2))
			elif op == "modify_range":
				spec["note"] = "+%d Rng" % int(spec.get("delta", 1))
			elif op == "modify_cooldown":
				spec["note"] = "%d CD" % int(spec.get("delta", -1))
			elif op == "modify_effect":
				spec["note"] = "+%d %s" % [int(spec.get("delta", 2)), str(spec.get("effect_type", "eff"))]
			hero["skill_modifiers"].append(spec)
			gs.append_log("ABILITY UPGRADED! %s refined %s." % [hero["name"], choice["name"]], "ap")
			gs.floater_requested.emit(Vector2i(int(hero["x"]), int(hero["y"])), "UPGRADED!", Color("#f6cf78"))

	# Transition immediately into Stage 2: Secondary Stat Increase Selection!
	gs.active_level_up_choices.clear()
	gs.active_level_up_stage = "stat"
	gs.active_stat_choices = generate_stat_choices(hero)
	gs.modal_open = true
	gs.notify_state_changed()
	gs.stat_up_modal_requested.emit(hero, gs.active_stat_choices)
	return true


func apply_stat_up_choice(hero_uid: String, choice_index: int) -> bool:
	var hero: Dictionary = gs.get_hero_by_uid(hero_uid)
	if hero.is_empty() or choice_index < 0 or choice_index >= gs.active_stat_choices.size():
		return false

	var stat_choice: Dictionary = gs.active_stat_choices[choice_index]
	var grants: Dictionary = stat_choice.get("grants", {})
	var hp_b: int = int(grants.get("hp_bonus", 0))
	if hp_b > 0:
		hero["max_hp"] = int(hero["max_hp"]) + hp_b
		hero["hp"] = mini(int(hero["max_hp"]), int(hero["hp"]) + hp_b)
	var mv_b: int = int(grants.get("move_bonus", 0))
	if mv_b > 0:
		hero["move_range"] = int(hero["move_range"]) + mv_b
	var pow_b: int = int(grants.get("power_bonus", 0))
	if pow_b > 0:
		hero["power_bonus"] = int(hero.get("power_bonus", 0)) + pow_b
	var blk_b: int = int(grants.get("start_block_bonus", 0))
	if blk_b > 0:
		hero["start_block_bonus"] = int(hero.get("start_block_bonus", 0)) + blk_b

	gs.append_log("STAT INCREASE! %s trained %s — %s" % [hero["name"], stat_choice["name"], stat_choice.get("description", "")], "ap")
	gs.floater_requested.emit(Vector2i(int(hero["x"]), int(hero["y"])), "+%s" % stat_choice["name"], Color("#7eb2a8"))

	gs.active_level_up_hero_uid = ""
	gs.active_level_up_stage = "skill"
	gs.active_stat_choices.clear()
	gs.modal_open = false
	gs.notify_state_changed()
	process_pending_level_up()
	return true


func award_party_xp(amount: int, source_label: String = "") -> void:
	var xp_gain: int = maxi(0, amount)
	if xp_gain <= 0:
		return

	for hero in gs.heroes:
		hero["xp"] = int(hero["xp"]) + xp_gain
		var leveled: bool = false

		while true:
			var next_thresh: int = gs.get_next_level_threshold(int(hero["level"]))
			if next_thresh < 0 or int(hero["xp"]) < next_thresh:
				break
			hero["level"] = int(hero["level"]) + 1
			hero["max_hp"] = int(hero["max_hp"]) + dl.level_up_hp_bonus
			if int(hero["hp"]) > 0:
				hero["hp"] = mini(int(hero["max_hp"]), int(hero["hp"]) + dl.level_up_hp_bonus)
			leveled = true

			gs.append_log(
				"LEVEL UP! %s reaches Level %d (+%d Max HP) — 1-of-5 Ability Draft + Stat Pick queued!" % [
					hero["name"],
					int(hero["level"]),
					dl.level_up_hp_bonus
				],
				"ap"
			)
			gs.floater_requested.emit(Vector2i(int(hero["x"]), int(hero["y"])), "LEVEL %d!" % int(hero["level"]), Color("#f6cf78"))
			gs.level_up_queue.append(str(hero["uid"]))

		if not leveled and int(hero["hp"]) > 0 and source_label != "":
			gs.floater_requested.emit(Vector2i(int(hero["x"]), int(hero["y"])), "+%d XP" % xp_gain, Color("#d6a24a"))


func process_pending_level_up() -> void:
	if gs.mode == "combat" or gs.modal_open:
		return
	while not gs.level_up_queue.is_empty():
		var next_uid: String = str(gs.level_up_queue.pop_front())
		var hero: Dictionary = gs.get_hero_by_uid(next_uid)
		if hero.is_empty():
			continue
		gs.active_level_up_hero_uid = next_uid
		gs.active_level_up_stage = "skill"
		gs.active_level_up_choices = generate_level_up_choices(hero)
		gs.modal_open = true
		gs.level_up_modal_requested.emit(hero, gs.active_level_up_choices)
		return


func trigger_achievement(trigger_name: String) -> void:
	for ach in dl.achievements:
		var aid: String = str(ach.get("id", ""))
		if str(ach.get("trigger", "")) == trigger_name and not gs.unlocked_achievements.has(aid):
			gs.unlocked_achievements[aid] = true
			var v_bonus: int = int(ach.get("viewers_bonus", 0))
			if v_bonus > 0:
				add_viewers(v_bonus)
			var xp_b: int = int(ach.get("xp_bonus", 0))
			if xp_b > 0:
				award_party_xp(xp_b)
			gs.append_log("[SYSTEM AI] %s — %s" % [ach.get("title", ""), ach.get("description", "")], "broadcast")
			gs.achievement_unlocked.emit(ach)
			return
