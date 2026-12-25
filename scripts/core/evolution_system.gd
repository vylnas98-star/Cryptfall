class_name EvolutionSystem
extends RefCounted
## Multi-axis tag-based ability evolution engine & 2-stage Level-Up Draft:
##   Stage 1: Priority-cascading 1-of-5 Ability Add/Upgrade choices using normalized 1/sqrt(N)
##            axis-weighted tag affinity + decoupled pillar_seed_tags (0.5x draft weight only).
##            Rare & Epic upgrades HARD-LOCKED behind linked achievements.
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


func check_milestone_achievements(hero: Dictionary) -> void:
	if hero.is_empty() or not hero.has("tracker"):
		return
	var ms: Dictionary = hero["tracker"].get("milestones", {})
	for ach in dl.achievements:
		if not ach.has("milestone_condition") or not (ach["milestone_condition"] is Dictionary):
			continue
		var aid: String = str(ach.get("id", ""))
		if gs.unlocked_achievements.has(aid):
			continue
		var cond: Dictionary = ach["milestone_condition"]
		var ms_key: String = str(cond.get("milestone", ""))
		var thresh: int = int(cond.get("threshold", 9999))
		if ms_key != "" and int(ms.get(ms_key, 0)) >= thresh:
			trigger_achievement(str(ach.get("trigger", "")))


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
	return ConditionEvaluator.evaluate(dl, gs, req, {"hero": hero, "source": hero})


func get_effective_tag_score(hero: Dictionary, tag_id: String) -> float:
	var combat_tags: Dictionary = hero.get("tracker", {}).get("tags", {})
	var seed_tags: Dictionary = hero.get("pillar_seed_tags", {})
	var seed_w: float = float(dl.affinity_config.get("seed_tag_weight", 0.5))
	return float(combat_tags.get(tag_id, 0)) + seed_w * float(seed_tags.get(tag_id, 0.0))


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


func get_hero_top_identity_tags(hero: Dictionary, limit: int = -1) -> Array[String]:
	var cfg: Dictionary = dl.affinity_config
	var max_n: int = limit if limit > 0 else int(cfg.get("top_tag_count", 4))
	var allowed_axes: Array = cfg.get("top_tag_axes", ["element", "role", "synergy"])
	var min_scale: float = float(cfg.get("top_tag_min_weight_scale", 0.6))

	var scored: Array = []
	for tg in dl.tags_list:
		if not bool(tg.get("active", false)):
			continue
		var tid: String = str(tg["id"])
		var ax: String = str(tg.get("axis", ""))
		if not allowed_axes.has(ax):
			continue
		var w_scale: float = float(tg.get("weight_scale", 1.0))
		if w_scale < min_scale:
			continue
		var score: float = get_effective_tag_score(hero, tid)
		if score > 0.0:
			scored.append([tid, score])

	scored.sort_custom(func(a: Array, b: Array) -> bool: return float(a[1]) > float(b[1]))
	var out: Array[String] = []
	for i in range(mini(max_n, scored.size())):
		out.append(str(scored[i][0]))
	return out


func compute_tag_affinity(hero: Dictionary, tags: Array) -> float:
	if tags.is_empty():
		return 0.0
	var total: float = 0.0
	for raw_t in tags:
		var tid: String = str(raw_t)
		var eff_score: float = get_effective_tag_score(hero, tid)
		if eff_score <= 0.0:
			continue
		var tmeta: Dictionary = dl.get_tag_meta(tid)
		var ax_id: String = str(tmeta.get("axis", "role"))
		var ax_meta: Dictionary = dl.get_axis_meta(ax_id)
		var ax_w: float = float(ax_meta.get("affinity_weight", 1.0))
		var t_scale: float = float(tmeta.get("weight_scale", 1.0))
		total += eff_score * ax_w * t_scale
	return total / sqrt(maxf(1.0, float(tags.size())))


func _count_tag_overlap(tags: Array, top_tags: Array[String]) -> int:
	var hits: int = 0
	for t in tags:
		if top_tags.has(str(t)):
			hits += 1
	return hits


func compute_draft_weight(hero: Dictionary, tags: Array, top_identity: Array[String], rarity: String, ach_mult: float) -> float:
	var cfg: Dictionary = dl.affinity_config
	var aff_scale: float = float(cfg.get("affinity_scale", 0.5))
	var overlap_scale: float = float(cfg.get("top_overlap_scale", 0.5))
	var aff: float = compute_tag_affinity(hero, tags)
	var overlap: int = _count_tag_overlap(tags, top_identity)
	var rarity_w: float = float(dl.rarity_weights.get(rarity, 1.0))
	return (1.0 + aff_scale * aff) * (1.0 + overlap_scale * float(overlap)) * rarity_w * ach_mult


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


func _is_unique_skill_taken_by_party(skill_id: String) -> bool:
	if skill_id == "" or not dl.skills_by_id.has(skill_id):
		return false
	var sk: Dictionary = dl.skills_by_id[skill_id]
	if not bool(sk.get("unique_per_party", false)):
		return false
	for h in gs.heroes:
		if h.get("skills", []).has(skill_id):
			return true
	return false


func _build_fallback_upgrades(hero: Dictionary, used_ids: Dictionary, count_needed: int) -> Array:
	var out: Array = []
	var owned_skills: Array = hero.get("skills", [])
	if owned_skills.is_empty():
		return out
	var fb_list: Array = dl.fallback_skill_upgrades
	if fb_list.is_empty():
		return out
	var fb_idx: int = 0
	var attempts: int = 0
	while out.size() < count_needed and attempts < 24:
		attempts += 1
		var spec: Dictionary = fb_list[fb_idx % fb_list.size()]
		var match_tag: String = str(spec.get("match_tag", ""))
		var target_sid: String = ""
		if match_tag != "":
			target_sid = SkillInterpreter.find_matching_owned_skill_id(dl, hero, match_tag)
		if target_sid == "":
			target_sid = str(owned_skills[fb_idx % owned_skills.size()])
		fb_idx += 1
		var cid: String = "skill_refine_%d_%d" % [int(hero["level"]), fb_idx]
		if used_ids.has(cid):
			continue
		var eff_sk: Dictionary = SkillInterpreter.get_effective_skill(dl, hero, target_sid)
		var sk_name: String = str(eff_sk.get("name", target_sid))
		used_ids[cid] = true
		out.append({
			"kind": "skill_upgrade",
			"id": cid,
			"skill_id": target_sid,
			"mod": spec,
			"name": "%s: %s" % [str(spec.get("label", "Refine")), sk_name],
			"rarity": "Common",
			"is_ability_upgrade": true,
			"is_cross_class": false,
			"category_label": "Skill Upgrade",
			"tags": eff_sk.get("tags", []).duplicate(),
			"description": str(spec.get("desc", "Upgrade %s.")) % sk_name,
			"reason": "Direct Ability Refinement",
			"bonus_chips": ["Upgrades %s" % sk_name],
			"weight": 1.0
		})
	return out


## Stage 1 Level-Up Draft: generates 5 choices via declarative priority-cascading draft_slots[].
## Rigid class-lock gates are removed; Rare & Epic remain hard-locked behind linked achievements.
func generate_level_up_choices(hero: Dictionary) -> Array:
	var cfg: Dictionary = dl.draft_config
	var draft_count: int = maxi(3, int(cfg.get("ability_draft_count", dl.ability_draft_count)))
	var max_skills: int = int(cfg.get("max_active_skills", dl.max_active_skills))
	var soft_cap_mult: float = float(cfg.get("soft_skill_cap_upgrade_multiplier", 2.0))
	var hero_skill_count: int = hero.get("skills", []).size()
	var at_skill_cap: bool = hero_skill_count >= max_skills

	var top_identity: Array[String] = get_hero_top_identity_tags(hero, int(dl.affinity_config.get("top_tag_count", 4)))

	var core_identity_pool: Array = []
	var variant_or_bridge_pool: Array = []
	var outcome_pool: Array = []
	var wildcard_pool: Array = []
	var upgrade_only_pool: Array = []
	var any_eligible_pool: Array = []
	var covered_variants: Dictionary = {}
	var covered_skills: Dictionary = {}

	# 1. Eligible Ability Evolutions from data/evolutions.json (tag-gated, no class lock)
	for evo in dl.evolutions_list:
		var evo_id: String = str(evo["id"])
		if hero["claimed_evolutions"].has(evo_id):
			continue

		var grants: Dictionary = evo.get("grants", {})
		var unlock_var: String = str(grants.get("unlock_variant", ""))
		var unlock_sk: String = str(grants.get("unlock_skill", ""))
		var has_mod: bool = grants.has("skill_modifier") and grants["skill_modifier"] is Dictionary
		if unlock_var == "" and unlock_sk == "" and not has_mod:
			continue

		if unlock_sk != "" and _is_unique_skill_taken_by_party(unlock_sk):
			continue
		if unlock_sk != "" and hero["skills"].has(unlock_sk) and unlock_var == "" and not has_mod:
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

		var is_outcome: bool = bool(evo.get("is_outcome", false))
		var is_pure_new_skill: bool = (unlock_sk != "" and unlock_var == "" and not has_mod)
		if at_skill_cap and is_pure_new_skill and not is_outcome:
			continue

		var evo_tags: Array = evo.get("tags", [])
		var matched_achs: Array[String] = get_matching_achievement_names(rel_achs)
		var ach_mult: float = dl.achievement_weight_multiplier if not matched_achs.is_empty() else 1.0
		var w: float = compute_draft_weight(hero, evo_tags, top_identity, rarity, ach_mult)
		if at_skill_cap and (unlock_var != "" or has_mod):
			w *= soft_cap_mult

		var overlap: int = _count_tag_overlap(evo_tags, top_identity)
		var reason_parts: Array[String] = []
		if is_outcome:
			reason_parts.append("Outcome Evolution")
		elif overlap > 0:
			reason_parts.append("Matches %d Identity Tag%s" % [overlap, "s" if overlap > 1 else ""])
		if not matched_achs.is_empty():
			reason_parts.append("Achievement: %s" % matched_achs[0])

		var bonus_chips: Array[String] = []
		if unlock_var != "":
			covered_variants[unlock_var] = true
			var base_sid: String = str(dl.variant_to_base_skill_id.get(unlock_var, ""))
			if base_sid != "" and dl.skills_by_id.has(base_sid):
				var v_name: String = str(dl.skills_by_id[base_sid].get("variant", {}).get("variant_name", unlock_var))
				bonus_chips.append("Evolves -> %s" % v_name)
		if unlock_sk != "" and not hero["skills"].has(unlock_sk) and dl.skills_by_id.has(unlock_sk):
			covered_skills[unlock_sk] = true
			bonus_chips.append("+Skill: %s" % str(dl.skills_by_id[unlock_sk]["name"]))
		if has_mod:
			var sm: Dictionary = grants["skill_modifier"]
			var op: String = str(sm.get("op", ""))
			if op == "modify_damage":
				bonus_chips.append("+%d Skill DMG" % int(sm.get("delta", 2)))
			elif op == "modify_cooldown":
				bonus_chips.append("%d Skill CD" % int(sm.get("delta", -1)))
			elif op == "modify_range":
				bonus_chips.append("+%d Skill Rng" % int(sm.get("delta", 1)))

		var choice := {
			"kind": "evolution",
			"id": evo_id,
			"evo": evo,
			"name": str(evo["name"]),
			"rarity": rarity,
			"is_ability_upgrade": true,
			"is_outcome": is_outcome,
			"is_cross_class": false,
			"category_label": "Outcome Evolution" if is_outcome else ("Variant Evolution" if unlock_var != "" else ("Skill Upgrade" if has_mod and unlock_sk == "" else "Tag Evolution")),
			"tags": evo_tags.duplicate(),
			"description": str(evo.get("description", "")),
			"reason": " • ".join(reason_parts) if not reason_parts.is_empty() else "Ability Evolution",
			"bonus_chips": bonus_chips,
			"weight": w
		}

		if is_outcome:
			outcome_pool.append(choice)
		else:
			any_eligible_pool.append(choice)
			if overlap >= 1 or compute_tag_affinity(hero, evo_tags) > 0.0:
				core_identity_pool.append(choice)
			if unlock_var != "" or has_mod or overlap >= 2:
				variant_or_bridge_pool.append(choice)
			if unlock_var != "" or (has_mod and unlock_sk == ""):
				upgrade_only_pool.append(choice)

	# 2. Direct achievement-unlocked Skill Variants (metadata read from data/skills.json)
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

		var rarity: String = str(variant.get("rarity", "Rare"))
		var req_achs: Array = variant.get("relevant_achievements", []) if variant.get("relevant_achievements") is Array else []
		if _is_achievement_locked(rarity, req_achs):
			continue

		var base_tags: Array = base.get("tags", [])
		var w: float = compute_draft_weight(hero, base_tags, top_identity, rarity, dl.achievement_weight_multiplier)
		if at_skill_cap:
			w *= soft_cap_mult

		var v_choice := {
			"kind": "variant_upgrade",
			"id": "var_%s" % vid,
			"base_skill_id": skill_id,
			"variant_id": vid,
			"name": "%s -> %s" % [base["name"], variant["variant_name"]],
			"rarity": rarity,
			"is_ability_upgrade": true,
			"is_outcome": false,
			"is_cross_class": false,
			"category_label": "Skill Variant",
			"tags": base_tags.duplicate(),
			"description": str(variant.get("tradeoff_summary", "")),
			"reason": "Achievement & Milestone (%s)" % ms_key.replace("_", " "),
			"bonus_chips": ["Upgrades %s" % base["name"], str(variant["variant_name"])],
			"weight": w
		}
		variant_or_bridge_pool.append(v_choice)
		upgrade_only_pool.append(v_choice)
		core_identity_pool.append(v_choice)
		any_eligible_pool.append(v_choice)

	# 3. Unowned Tier 1–2 Skills (no rigid class_id gating; respects draft_requires & unique_per_party)
	if not at_skill_cap:
		for sk in dl.skills_list:
			var sid: String = str(sk["id"])
			if hero["skills"].has(sid) or covered_skills.has(sid):
				continue
			var tier: int = int(sk.get("tier", 1))
			if tier >= 3:
				# Tier 3 outcome skills unlock only through their Rare outcome evolutions above
				continue
			if _is_unique_skill_taken_by_party(sid):
				continue
			if sk.has("draft_requires") and not meets_requirement_block(hero, sk["draft_requires"]):
				continue

			var sk_tags: Array = sk.get("tags", [])
			var overlap: int = _count_tag_overlap(sk_tags, top_identity)
			var is_core: bool = overlap >= 1
			var rarity: String = "Uncommon" if tier == 2 else "Common"
			var w: float = compute_draft_weight(hero, sk_tags, top_identity, rarity, 1.0)
			var range_val: int = int(sk.get("range", 0))
			var target_str: String = str(gs.TARGET_LABELS.get(sk.get("target", ""), sk.get("target", "")))

			var sk_choice := {
				"kind": "new_skill",
				"id": "skill_%s" % sid,
				"skill_id": sid,
				"name": str(sk["name"]),
				"rarity": rarity,
				"is_ability_upgrade": true,
				"is_outcome": false,
				"is_cross_class": not is_core,
				"category_label": "Identity Technique" if is_core else "Wildcard Technique",
				"tags": sk_tags.duplicate(),
				"description": str(sk.get("description", "")),
				"reason": "Matches %d Identity Tag%s" % [overlap, "s" if overlap > 1 else ""] if is_core else "Cross-School Pivot",
				"bonus_chips": ["%d AP" % int(sk.get("ap_cost", 1)), "Rng %d" % range_val if range_val > 0 else target_str],
				"weight": w
			}
			any_eligible_pool.append(sk_choice)
			if is_core:
				core_identity_pool.append(sk_choice)
			if overlap >= 2:
				variant_or_bridge_pool.append(sk_choice)
			if tier == 1 and not is_core:
				wildcard_pool.append(sk_choice)
			elif tier == 1:
				wildcard_pool.append(sk_choice)

	# 4. Priority-cascading slot resolution from data/evolutions.json -> draft_config.draft_slots[]
	var chosen: Array = []
	var used_ids: Dictionary = {}
	var outcomes_picked: int = 0

	var try_pick_from := func(pool: Array) -> bool:
		var filtered: Array = []
		for c in pool:
			if not used_ids.has(c["id"]):
				filtered.append(c)
		if filtered.is_empty():
			return false
		var pick: Dictionary = _pick_weighted_choice(filtered)
		if pick.is_empty():
			return false
		used_ids[pick["id"]] = true
		if bool(pick.get("is_outcome", false)):
			outcomes_picked += 1
		chosen.append(pick)
		return true

	var resolve_pool := func(pool_name: String, slot_spec: Dictionary) -> bool:
		match pool_name:
			"core_identity":
				return try_pick_from.call(core_identity_pool)
			"variant_or_bridge":
				return try_pick_from.call(variant_or_bridge_pool)
			"outcome_or_core":
				var max_out: int = int(slot_spec.get("max_outcome_per_draft", 1))
				if outcomes_picked < max_out and try_pick_from.call(outcome_pool):
					return true
				return try_pick_from.call(core_identity_pool)
			"wildcard_pivot":
				var pref_thresh: int = int(slot_spec.get("prefer_upgrade_if_skills_gte", 5))
				if hero_skill_count >= pref_thresh:
					if try_pick_from.call(upgrade_only_pool):
						return true
					if try_pick_from.call(variant_or_bridge_pool):
						return true
				var off_build: Array = []
				for wc in wildcard_pool:
					if bool(wc.get("is_cross_class", false)):
						off_build.append(wc)
				if not off_build.is_empty() and try_pick_from.call(off_build):
					return true
				return try_pick_from.call(wildcard_pool)
			"any_eligible":
				return try_pick_from.call(any_eligible_pool)
			"fallback_upgrade":
				var fbs: Array = _build_fallback_upgrades(hero, used_ids, 1)
				if not fbs.is_empty():
					chosen.append(fbs[0])
					return true
				return false
			_:
				return false

	var slot_defs: Array = cfg.get("draft_slots", [])
	for slot_def in slot_defs:
		if chosen.size() >= draft_count:
			break
		var picked_ok: bool = resolve_pool.call(str(slot_def.get("pool", "core_identity")), slot_def)
		if not picked_ok:
			for fb_name in slot_def.get("fallback", []):
				if resolve_pool.call(str(fb_name), slot_def):
					picked_ok = true
					break

	# Safety backfill up to draft_count
	while chosen.size() < draft_count:
		if not try_pick_from.call(any_eligible_pool):
			break
	if chosen.size() < draft_count:
		var extra_fbs: Array = _build_fallback_upgrades(hero, used_ids, draft_count - chosen.size())
		for fb in extra_fbs:
			chosen.append(fb)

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

			# No silent 2-for-1 base skill auto-grant: variant evolutions require owns_skill
			var unlock_var: String = str(grants.get("unlock_variant", ""))
			if unlock_var != "":
				var base_id: String = str(dl.variant_to_base_skill_id.get(unlock_var, ""))
				if base_id != "" and hero["skills"].has(base_id):
					hero["unlocked_variants"][base_id] = unlock_var
					hero["active_variants"][base_id] = true

			var unlock_sk: String = str(grants.get("unlock_skill", ""))
			if unlock_sk != "" and not hero["skills"].has(unlock_sk):
				hero["skills"].append(unlock_sk)
				hero["cooldowns"][unlock_sk] = 0

			if grants.has("skill_modifier") and grants["skill_modifier"] is Dictionary:
				var sm: Dictionary = grants["skill_modifier"]
				var target_sid: String = SkillInterpreter.find_matching_owned_skill_id(dl, hero, str(sm.get("match_tag", "")))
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

			var epithet: String = str(evo.get("earned_epithet", ""))
			if epithet != "":
				hero["subtitle"] = epithet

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
	if trigger_name == "":
		return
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
