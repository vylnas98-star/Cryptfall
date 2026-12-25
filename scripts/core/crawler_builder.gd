class_name CrawlerBuilder
extends RefCounted
## Pure static builder for Cryptfall's Fluid 10-Point Pillar Affinity Slider system (data/pillars.json).
## Shared identically by DataLoader preset compilation, CombatManager runtime spawning, Save v1 migration, and MainHUD live preview.


static func preset_to_build_spec(dl: Node, preset_id: String) -> Dictionary:
	var preset: Dictionary = dl.presets_by_id.get(preset_id, {})
	if preset.is_empty():
		return {}
	var full_weights: Dictionary = {}
	for p in dl.pillars_list:
		var pid: String = str(p["id"])
		full_weights[pid] = int(preset.get("pillar_weights", {}).get(pid, 0))
	return {
		"preset_id": preset_id,
		"pillar_weights": full_weights,
		"selected_skills": preset.get("selected_skills", []).duplicate(),
		"selected_passive_pillar": str(preset.get("selected_passive_pillar", ""))
	}


static func _sorted_pillars_by_weight(dl: Node, pillar_weights: Dictionary) -> Array:
	var rows: Array = []
	for idx in range(dl.pillars_list.size()):
		var p: Dictionary = dl.pillars_list[idx]
		var pid: String = str(p["id"])
		rows.append({
			"id": pid,
			"pts": int(pillar_weights.get(pid, 0)),
			"order": idx,
			"pillar": p
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["pts"]) != int(b["pts"]):
			return int(a["pts"]) > int(b["pts"])
		return int(a["order"]) < int(b["order"])
	)
	return rows


static func _raw_skill_quota(dl: Node, pts: int) -> int:
	var rules: Dictionary = dl.pillars_data.get("builder_rules", {})
	var table: Array = rules.get("max_skills_by_points", [])
	var quota: int = 0
	for entry in table:
		if pts >= int(entry.get("min_points", 0)):
			quota = int(entry.get("max_skills", quota))
	return quota


static func get_pillar_skill_quotas(dl: Node, pillar_weights: Dictionary) -> Dictionary:
	var base_chassis: Dictionary = dl.pillars_data.get("base_chassis", {})
	var rules: Dictionary = dl.pillars_data.get("builder_rules", {})
	var need_slots: int = int(base_chassis.get("starting_skill_slots", 3))
	var quotas: Dictionary = {}
	var sum_q: int = 0

	for p in dl.pillars_list:
		var pid: String = str(p["id"])
		var max_avail: int = p.get("starter_skills", []).size()
		var q: int = mini(max_avail, _raw_skill_quota(dl, int(pillar_weights.get(pid, 0))))
		quotas[pid] = q
		sum_q += q

	if bool(rules.get("fallback_allow_top_pillar_fill", true)) and sum_q < need_slots:
		var ranked: Array = _sorted_pillars_by_weight(dl, pillar_weights)
		var guard: int = 0
		while sum_q < need_slots and guard < 20:
			guard += 1
			var bumped: bool = false
			for row in ranked:
				if sum_q >= need_slots:
					break
				var pid: String = str(row["id"])
				var p_dict: Dictionary = row["pillar"]
				var max_avail: int = p_dict.get("starter_skills", []).size()
				if int(quotas[pid]) < max_avail and int(row["pts"]) > 0:
					quotas[pid] = int(quotas[pid]) + 1
					sum_q += 1
					bumped = true
			if not bumped:
				break
	return quotas


static func _find_skill_pillar(dl: Node, skill_id: String) -> String:
	for p in dl.pillars_list:
		if p.get("starter_skills", []).has(skill_id):
			return str(p["id"])
	return ""


static func normalize_and_autofill_build(dl: Node, spec: Dictionary) -> Dictionary:
	var max_per: int = int(dl.pillars_data.get("max_points_per_pillar", 10))
	var min_per: int = int(dl.pillars_data.get("min_points_per_pillar", 0))
	var base_chassis: Dictionary = dl.pillars_data.get("base_chassis", {})
	var rules: Dictionary = dl.pillars_data.get("builder_rules", {})
	var need_skills: int = int(base_chassis.get("starting_skill_slots", 3))
	var passive_min: int = int(rules.get("passive_unlock_points", 4))

	var weights: Dictionary = {}
	var raw_w: Dictionary = spec.get("pillar_weights", {})
	for p in dl.pillars_list:
		var pid: String = str(p["id"])
		weights[pid] = clampi(int(raw_w.get(pid, 0)), min_per, max_per)

	var quotas: Dictionary = get_pillar_skill_quotas(dl, weights)
	var picked_counts: Dictionary = {}
	var cleaned_skills: Array = []

	for raw_sid in spec.get("selected_skills", []):
		var sid: String = str(raw_sid)
		if cleaned_skills.has(sid) or cleaned_skills.size() >= need_skills:
			continue
		var owner_pid: String = _find_skill_pillar(dl, sid)
		if owner_pid == "":
			continue
		var q: int = int(quotas.get(owner_pid, 0))
		var cur_c: int = int(picked_counts.get(owner_pid, 0))
		if cur_c < q:
			cleaned_skills.append(sid)
			picked_counts[owner_pid] = cur_c + 1

	# Auto-fill missing skill picks from highest-weighted eligible pillars
	var ranked: Array = _sorted_pillars_by_weight(dl, weights)
	if cleaned_skills.size() < need_skills:
		for row in ranked:
			if cleaned_skills.size() >= need_skills:
				break
			var pid: String = str(row["id"])
			var q: int = int(quotas.get(pid, 0))
			var starters: Array = row["pillar"].get("starter_skills", [])
			for raw_s in starters:
				var sid: String = str(raw_s)
				if cleaned_skills.size() >= need_skills or int(picked_counts.get(pid, 0)) >= q:
					break
				if not cleaned_skills.has(sid):
					cleaned_skills.append(sid)
					picked_counts[pid] = int(picked_counts.get(pid, 0)) + 1

	var chosen_passive_pid: String = str(spec.get("selected_passive_pillar", ""))
	var has_any_passive_pillar: bool = (not ranked.is_empty() and int(ranked[0]["pts"]) >= passive_min)
	if has_any_passive_pillar:
		if chosen_passive_pid == "" or int(weights.get(chosen_passive_pid, 0)) < passive_min:
			chosen_passive_pid = str(ranked[0]["id"])
	else:
		chosen_passive_pid = ""

	# Clear preset_id if weights no longer match that preset
	var preset_id: String = str(spec.get("preset_id", ""))
	if preset_id != "" and dl.presets_by_id.has(preset_id):
		var pr: Dictionary = dl.presets_by_id[preset_id]
		var pr_w: Dictionary = pr.get("pillar_weights", {})
		for p in dl.pillars_list:
			var pid: String = str(p["id"])
			if int(weights.get(pid, 0)) != int(pr_w.get(pid, 0)):
				preset_id = ""
				break

	return {
		"preset_id": preset_id,
		"pillar_weights": weights,
		"selected_skills": cleaned_skills,
		"selected_passive_pillar": chosen_passive_pid
	}


static func validate_build(dl: Node, spec: Dictionary) -> Dictionary:
	var errors: Array[String] = []
	var budget: int = int(dl.pillars_data.get("point_budget", 10))
	var min_per: int = int(dl.pillars_data.get("min_points_per_pillar", 0))
	var max_per: int = int(dl.pillars_data.get("max_points_per_pillar", 10))
	var base_chassis: Dictionary = dl.pillars_data.get("base_chassis", {})
	var rules: Dictionary = dl.pillars_data.get("builder_rules", {})
	var need_skills: int = int(base_chassis.get("starting_skill_slots", 3))
	var passive_min: int = int(rules.get("passive_unlock_points", 4))

	var weights: Dictionary = spec.get("pillar_weights", {})
	var total_pts: int = 0
	for k in weights.keys():
		var pid: String = str(k)
		if not dl.pillars_by_id.has(pid):
			errors.append("Unknown pillar '%s'" % pid)
			continue
		var v: int = int(weights[k])
		if v < min_per or v > max_per:
			errors.append("Pillar '%s' weight %d out of range [%d..%d]" % [pid, v, min_per, max_per])
		total_pts += v

	if total_pts != budget:
		errors.append("Total pillar points must equal %d (got %d)" % [budget, total_pts])

	var sel_skills: Array = spec.get("selected_skills", [])
	if sel_skills.size() != need_skills:
		errors.append("Must select exactly %d starter skills (got %d)" % [need_skills, sel_skills.size()])

	var quotas: Dictionary = get_pillar_skill_quotas(dl, weights)
	var seen_s: Dictionary = {}
	var per_p: Dictionary = {}
	for raw_sid in sel_skills:
		var sid: String = str(raw_sid)
		if seen_s.has(sid):
			errors.append("Duplicate starter skill '%s'" % sid)
			continue
		seen_s[sid] = true
		var owner_pid: String = _find_skill_pillar(dl, sid)
		if owner_pid == "":
			errors.append("Skill '%s' is not a valid pillar starter skill" % sid)
			continue
		per_p[owner_pid] = int(per_p.get(owner_pid, 0)) + 1
		if int(per_p[owner_pid]) > int(quotas.get(owner_pid, 0)):
			errors.append("Too many skills from pillar '%s' (%d > quota %d)" % [owner_pid, int(per_p[owner_pid]), int(quotas.get(owner_pid, 0))])

	var ranked: Array = _sorted_pillars_by_weight(dl, weights)
	var max_p_pts: int = int(ranked[0]["pts"]) if not ranked.is_empty() else 0
	var passive_pid: String = str(spec.get("selected_passive_pillar", ""))
	if max_p_pts >= passive_min:
		if not dl.pillars_by_id.has(passive_pid) or int(weights.get(passive_pid, 0)) < passive_min:
			errors.append("Must pick a Primary Passive from a pillar with >= %d pts" % passive_min)
	elif passive_pid != "":
		errors.append("No pillar reaches %d pts; selected_passive_pillar must be empty" % passive_min)

	return {"valid": errors.is_empty(), "errors": errors}


static func resolve_archetype_perk(dl: Node, pillar_weights: Dictionary) -> Dictionary:
	var rules: Dictionary = dl.pillars_data.get("builder_rules", {})
	var cap_min: int = int(rules.get("specialist_capstone_points", 8))
	var hyb_min: int = int(rules.get("hybrid_perk_points", 4))
	var passive_min: int = int(rules.get("passive_unlock_points", 4))
	var pure_pts: int = int(rules.get("pure_mastery_points", 10))

	var ranked: Array = _sorted_pillars_by_weight(dl, pillar_weights)
	if ranked.is_empty():
		return {"kind": "none", "perk": {}}

	var top1: Dictionary = ranked[0]
	var top1_pts: int = int(top1["pts"])
	var top2: Dictionary = ranked[1] if ranked.size() > 1 else {"id": "", "pts": 0, "pillar": {}}
	var top2_pts: int = int(top2["pts"])

	# Priority 1: Specialist Capstone (>= 8 pts)
	if top1_pts >= cap_min:
		var cap_raw: Dictionary = top1["pillar"].get("specialist_capstone", {}).duplicate(true)
		var is_pure: bool = top1_pts >= pure_pts
		if is_pure:
			if cap_raw.has("pure_10_effect") and cap_raw["pure_10_effect"] is Dictionary:
				cap_raw["effect"] = cap_raw["pure_10_effect"].duplicate(true)
			if cap_raw.has("pure_10_stat_bonuses") and cap_raw["pure_10_stat_bonuses"] is Dictionary:
				cap_raw["stat_bonuses"] = cap_raw["pure_10_stat_bonuses"].duplicate(true)
		cap_raw["source_kind"] = "specialist_capstone"
		cap_raw["is_pure_10"] = is_pure
		return {"kind": "specialist_capstone", "perk": cap_raw, "primary": top1, "secondary": top2}

	# Priority 2: Hybrid Synergy Perk (4+4 pts)
	if top1_pts >= hyb_min and top2_pts >= hyb_min:
		var pair_ids: Array = [str(top1["id"]), str(top2["id"])]
		for hyb in dl.hybrid_perks:
			var hp: Array = hyb.get("pillars", [])
			if hp.size() == 2 and hp.has(pair_ids[0]) and hp.has(pair_ids[1]):
				var copy: Dictionary = hyb.duplicate(true)
				copy["source_kind"] = "hybrid_perk"
				return {"kind": "hybrid_perk", "perk": copy, "primary": top1, "secondary": top2}
		if not dl.hybrid_fallback_rules.is_empty():
			var fb: Dictionary = dl.hybrid_fallback_rules[0].duplicate(true)
			fb["source_kind"] = "hybrid_perk"
			return {"kind": "hybrid_perk", "perk": fb, "primary": top1, "secondary": top2}

	# Priority 3: Versatile Generalist / Cross-Trained Specialist (any remaining build with max >= 4)
	if top1_pts >= passive_min:
		var gen: Dictionary = dl.pillars_data.get("versatile_generalist_perk", {}).duplicate(true)
		gen["source_kind"] = "versatile_generalist"
		return {"kind": "versatile_generalist", "perk": gen, "primary": top1, "secondary": top2}

	# Priority 4: Jack of All Trades (< 4 in all pillars)
	var joat: Dictionary = dl.pillars_data.get("jack_of_all_trades", {}).get("passive", {}).duplicate(true)
	joat["source_kind"] = "jack_of_all_trades"
	return {"kind": "jack_of_all_trades", "perk": joat, "primary": top1, "secondary": top2}


static func resolve_title(dl: Node, spec: Dictionary, perk_info: Dictionary) -> Dictionary:
	var preset_id: String = str(spec.get("preset_id", ""))
	if preset_id != "" and dl.presets_by_id.has(preset_id):
		var pr: Dictionary = dl.presets_by_id[preset_id]
		return {
			"name": str(pr.get("name", preset_id)),
			"emergent_title": str(pr.get("name", preset_id)),
			"subtitle": str(pr.get("title", ""))
		}

	var weights: Dictionary = spec.get("pillar_weights", {})
	var ranked: Array = _sorted_pillars_by_weight(dl, weights)
	var rules: Dictionary = dl.pillars_data.get("builder_rules", {})
	var cap_min: int = int(rules.get("specialist_capstone_points", 8))

	if ranked.is_empty() or int(ranked[0]["pts"]) < int(rules.get("passive_unlock_points", 4)):
		var joat: Dictionary = dl.pillars_data.get("jack_of_all_trades", {})
		var j_title: String = str(joat.get("title", "Wildcard Freelancer"))
		return {"name": j_title, "emergent_title": j_title, "subtitle": str(joat.get("subtitle", "Unlicensed Generalist"))}

	var top1: Dictionary = ranked[0]
	var top2: Dictionary = ranked[1] if ranked.size() > 1 else {"id": "", "pts": 0, "pillar": {}}
	var p1: Dictionary = top1["pillar"]
	var p2: Dictionary = top2["pillar"]

	if int(top1["pts"]) >= cap_min:
		var mono_name: String = str(p1.get("mono_title", p1.get("name", "Crawler")))
		return {"name": mono_name, "emergent_title": mono_name, "subtitle": str(p1.get("subtitle", ""))}

	if str(perk_info.get("kind", "")) == "hybrid_perk":
		var h_title: String = str(perk_info.get("perk", {}).get("hybrid_title", ""))
		if h_title != "":
			return {"name": h_title, "emergent_title": h_title, "subtitle": "%s + %s" % [str(p1.get("name", "")), str(p2.get("name", ""))]}

	if int(top2["pts"]) >= 2 and not p2.is_empty():
		var combo_name: String = "%s %s" % [str(p2.get("prefix_adjective", "")), str(p1.get("noun", p1.get("name", "Crawler")))]
		return {"name": combo_name.strip_edges(), "emergent_title": combo_name.strip_edges(), "subtitle": "%s / %s" % [str(p1.get("name", "")), str(p2.get("name", ""))]}

	var fallback_name: String = str(p1.get("mono_title", p1.get("name", "Crawler")))
	return {"name": fallback_name, "emergent_title": fallback_name, "subtitle": str(p1.get("subtitle", ""))}


static func _extract_initials(title_str: String) -> String:
	var parts: PackedStringArray = title_str.strip_edges().split(" ", false)
	if parts.size() >= 2:
		return (parts[0].substr(0, 1) + parts[1].substr(0, 1)).to_upper()
	if parts.size() == 1 and parts[0].length() >= 2:
		return parts[0].substr(0, 2).to_upper()
	return title_str.substr(0, 2).to_upper()


static func compute_preview(dl: Node, raw_spec: Dictionary) -> Dictionary:
	var spec: Dictionary = normalize_and_autofill_build(dl, raw_spec)
	var weights: Dictionary = spec["pillar_weights"]
	var base_chassis: Dictionary = dl.pillars_data.get("base_chassis", {})
	var rules: Dictionary = dl.pillars_data.get("builder_rules", {})
	var ranked: Array = _sorted_pillars_by_weight(dl, weights)

	var max_hp_float: float = 0.0
	var move_range: int = int(base_chassis.get("move_range", 3))
	var seed_tags: Dictionary = {}

	for p in dl.pillars_list:
		var pid: String = str(p["id"])
		var pts: int = int(weights.get(pid, 0))
		if pts <= 0:
			continue
		var spp: Dictionary = p.get("stat_per_point", {})
		max_hp_float += float(pts) * float(spp.get("max_hp", 0.0))

		for thresh in p.get("stat_thresholds", []):
			if pts >= int(thresh.get("min_points", 999)):
				move_range += int(thresh.get("move_range", 0))

		var stpp: Dictionary = p.get("seeded_tags_per_point", {})
		for tk in stpp.keys():
			var tag_id: String = str(tk)
			seed_tags[tag_id] = float(seed_tags.get(tag_id, 0.0)) + float(pts) * float(stpp[tk])

	var max_hp: int = int(base_chassis.get("max_hp", 34)) + int(floorf(max_hp_float + 1e-6))
	var start_block_bonus: int = 0

	var perk_info: Dictionary = resolve_archetype_perk(dl, weights)
	var perk_kind: String = str(perk_info.get("kind", "none"))
	var perk_dict: Dictionary = perk_info.get("perk", {})

	var passives: Array = []
	var passive_pid: String = str(spec.get("selected_passive_pillar", ""))
	if perk_kind == "jack_of_all_trades":
		var j_pas: Dictionary = perk_dict.duplicate(true)
		passives.append(j_pas)
		var sb: Dictionary = j_pas.get("stat_bonuses", {})
		start_block_bonus += int(sb.get("start_block_bonus", 0))
		max_hp += int(sb.get("max_hp", 0))
		var seed_b: float = float(j_pas.get("all_active_pillars_seed_bonus", 0.0))
		if seed_b > 0.0:
			for p in dl.pillars_list:
				var pid: String = str(p["id"])
				if int(weights.get(pid, 0)) >= 2:
					var stpp: Dictionary = p.get("seeded_tags_per_point", {})
					for tk in stpp.keys():
						var tag_id: String = str(tk)
						seed_tags[tag_id] = float(seed_tags.get(tag_id, 0.0)) + seed_b
	else:
		var p_owner: Dictionary = dl.pillars_by_id.get(passive_pid, ranked[0]["pillar"] if not ranked.is_empty() else {})
		if p_owner.has("primary_passive"):
			var pp_copy: Dictionary = p_owner["primary_passive"].duplicate(true)
			pp_copy["source_kind"] = "primary_passive"
			passives.append(pp_copy)
		if not perk_dict.is_empty():
			var psb: Dictionary = perk_dict.get("stat_bonuses", {})
			max_hp += int(psb.get("max_hp", 0))
			start_block_bonus += int(psb.get("start_block_bonus", 0))
			if perk_dict.has("effect") and perk_dict.has("trigger"):
				passives.append(perk_dict.duplicate(true))

	var title_info: Dictionary = resolve_title(dl, spec, perk_info)
	var top1_pillar: Dictionary = ranked[0]["pillar"] if not ranked.is_empty() else {}
	var top2_pts: int = int(ranked[1]["pts"]) if ranked.size() > 1 else 0
	var top2_pillar: Dictionary = ranked[1]["pillar"] if ranked.size() > 1 else {}
	var tint_min: int = int(rules.get("secondary_tint_min_points", 3))
	var sprite_id: String = str(top1_pillar.get("sprite_id", "man_at_arms"))
	var secondary_color_override: String = ""
	var badge_override: String = ""
	if top2_pts >= tint_min and not top2_pillar.is_empty():
		secondary_color_override = str(top2_pillar.get("accent_color", ""))
		badge_override = _extract_initials(str(title_info["emergent_title"]))

	return {
		"spec": spec,
		"name": str(title_info["name"]),
		"emergent_title": str(title_info["emergent_title"]),
		"subtitle": str(title_info["subtitle"]),
		"max_hp": max_hp,
		"move_range": move_range,
		"start_block_bonus": start_block_bonus,
		"pillar_weights": weights,
		"pillar_seed_tags": seed_tags,
		"selected_skills": spec["selected_skills"],
		"selected_passive_pillar": passive_pid,
		"passives": passives,
		"archetype_perk_kind": perk_kind,
		"archetype_perk": perk_dict,
		"sprite_id": sprite_id,
		"secondary_color_override": secondary_color_override,
		"badge_override": badge_override,
		"quotas": get_pillar_skill_quotas(dl, weights),
		"primary_pillar_id": str(top1_pillar.get("id", "vanguard"))
	}


static func instantiate_hero(dl: Node, raw_spec: Dictionary, idx: int, pos: Vector2i) -> Dictionary:
	var preview: Dictionary = compute_preview(dl, raw_spec)
	var spec: Dictionary = preview["spec"]
	var skills_copy: Array = preview["selected_skills"].duplicate()
	var cooldowns: Dictionary = {}
	for sid in skills_copy:
		cooldowns[str(sid)] = 0

	var passives_arr: Array = preview["passives"].duplicate(true)
	var primary_pas: Dictionary = passives_arr[0].duplicate(true) if not passives_arr.is_empty() else {}
	var cid: String = str(spec.get("preset_id", ""))
	if cid == "":
		cid = str(preview["primary_pillar_id"])

	return {
		"uid": "hero_%d" % idx,
		"team": "hero",
		"class_id": cid,
		"base_name": str(preview["name"]),
		"name": str(preview["name"]),
		"emergent_title": str(preview["emergent_title"]),
		"title": str(preview["subtitle"]),
		"subtitle": str(preview["subtitle"]),
		"sprite_id": str(preview["sprite_id"]),
		"secondary_color_override": str(preview["secondary_color_override"]),
		"badge_override": str(preview["badge_override"]),
		"level": 1,
		"xp": 0,
		"hp": int(preview["max_hp"]),
		"max_hp": int(preview["max_hp"]),
		"move_range": int(preview["move_range"]),
		"power_bonus": 0,
		"start_block_bonus": int(preview["start_block_bonus"]),
		"free_move_used": false,
		"block": 0,
		"statuses": {},
		"skills": skills_copy,
		"cooldowns": cooldowns,
		"passives": passives_arr,
		"passive": primary_pas,
		"pillar_weights": preview["pillar_weights"].duplicate(true),
		"pillar_seed_tags": preview["pillar_seed_tags"].duplicate(true),
		"build_spec": spec.duplicate(true),
		"archetype_perk_kind": str(preview["archetype_perk_kind"]),
		"archetype_perk": preview["archetype_perk"].duplicate(true),
		"tracker": {
			"tags": {},
			"milestones": {
				"kills": 0,
				"damage_blocked": 0,
				"overheal_converted": 0,
				"burn_detonated": 0,
				"summon_kills": 0,
				"kill_resistant_enemy": 0
			}
		},
		"unlocked_variants": {},
		"active_variants": {},
		"claimed_evolutions": [],
		"skill_modifiers": [],
		"x": pos.x,
		"y": pos.y
	}


static func compile_preset_class_dict(dl: Node, preset: Dictionary) -> Dictionary:
	var pid: String = str(preset["id"])
	var spec: Dictionary = preset_to_build_spec(dl, pid)
	var prev: Dictionary = compute_preview(dl, spec)
	var passives_arr: Array = prev["passives"].duplicate(true)
	return {
		"id": pid,
		"name": str(preset.get("name", prev["name"])),
		"title": str(preset.get("title", prev["subtitle"])),
		"flavor": str(preset.get("flavor", "")),
		"max_hp": int(prev["max_hp"]),
		"move_range": int(prev["move_range"]),
		"start_block_bonus": int(prev["start_block_bonus"]),
		"skills": prev["selected_skills"].duplicate(),
		"passives": passives_arr,
		"passive": passives_arr[0].duplicate(true) if not passives_arr.is_empty() else {},
		"preset_spec": spec
	}
