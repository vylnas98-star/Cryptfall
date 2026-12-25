class_name ConditionEvaluator
extends RefCounted
## Pure, side-effect-free condition DSL evaluator shared by EvolutionSystem and EffectResolver.
## Supports action/unit predicates, draft/party predicates, and logical combinators (any, not).


static func evaluate(dl: Node, gs: Node, cond: Variant, ctx: Dictionary = {}) -> bool:
	if cond == null or not (cond is Dictionary):
		return true
	var c: Dictionary = cond
	if c.is_empty():
		return true

	# Logical combinators
	if c.has("any") and c["any"] is Array:
		var matched_any: bool = false
		for sub in c["any"]:
			if evaluate(dl, gs, sub, ctx):
				matched_any = true
				break
		if not matched_any:
			return false

	if c.has("not") and c["not"] is Dictionary:
		if evaluate(dl, gs, c["not"], ctx):
			return false

	var hero: Dictionary = ctx.get("hero", ctx.get("source", {}))
	var src: Dictionary = ctx.get("source", hero)
	var tgt: Dictionary = ctx.get("target", {})
	var ctx_tags: Array = ctx.get("tags", [])

	# Draft / progression predicates (strictly combat-earned tracker.tags, NEVER pillar_seed_tags)
	if c.has("tags") and c["tags"] is Dictionary:
		var tracker_tags: Dictionary = hero.get("tracker", {}).get("tags", {})
		for tag_key in c["tags"].keys():
			if int(tracker_tags.get(str(tag_key), 0)) < int(c["tags"][tag_key]):
				return false

	if c.has("milestones") and c["milestones"] is Dictionary:
		var tracker_ms: Dictionary = hero.get("tracker", {}).get("milestones", {})
		for ms_key in c["milestones"].keys():
			if int(tracker_ms.get(str(ms_key), 0)) < int(c["milestones"][ms_key]):
				return false

	if c.has("owns_skill"):
		var req_sid: String = str(c["owns_skill"])
		if req_sid != "" and not hero.get("skills", []).has(req_sid):
			return false

	if c.has("hero_has_skill_tag"):
		var req_tag: String = str(c["hero_has_skill_tag"])
		if not _hero_has_skill_with_tag(dl, hero, req_tag):
			return false

	if c.has("party_has_tag") or c.has("party_has_skill_tag"):
		var req_ptag: String = str(c.get("party_has_tag", c.get("party_has_skill_tag", "")))
		if not _party_has_tag(dl, gs, hero, req_ptag):
			return false

	if c.has("party_applies_status"):
		var req_st: String = str(c["party_applies_status"])
		if not _party_applies_status(dl, gs, hero, req_st):
			return false

	# Action / unit runtime predicates
	if c.has("status"):
		if str(ctx.get("status", "")) != str(c["status"]):
			return false

	if c.has("is_triggered"):
		if bool(ctx.get("is_triggered", false)) != bool(c["is_triggered"]):
			return false

	if c.has("has_tag"):
		if not ctx_tags.has(str(c["has_tag"])):
			return false

	if c.has("has_all_tags") and c["has_all_tags"] is Array:
		for req_t in c["has_all_tags"]:
			if not ctx_tags.has(str(req_t)):
				return false

	if c.has("has_any_tag") and c["has_any_tag"] is Array:
		var found_t: bool = false
		for req_t in c["has_any_tag"]:
			if ctx_tags.has(str(req_t)):
				found_t = true
				break
		if not found_t:
			return false

	if c.has("has_axis_tag"):
		var req_axis: String = str(c["has_axis_tag"])
		var found_ax: bool = false
		for t in ctx_tags:
			var meta: Dictionary = dl.get_tag_meta(str(t))
			if str(meta.get("axis", "")) == req_axis:
				found_ax = true
				break
		if not found_ax:
			return false

	if c.has("target_has_status"):
		var t_st: String = str(c["target_has_status"])
		if int(tgt.get("statuses", {}).get(t_st, 0)) <= 0:
			return false

	if c.has("source_has_status"):
		var s_st: String = str(c["source_has_status"])
		if int(src.get("statuses", {}).get(s_st, 0)) <= 0:
			return false

	if c.has("source_hp_ratio_lte"):
		if src.is_empty():
			return false
		var s_ratio: float = float(int(src.get("hp", 0))) / maxf(1.0, float(int(src.get("max_hp", 1))))
		if s_ratio > float(c["source_hp_ratio_lte"]):
			return false

	if c.has("target_hp_ratio_lte"):
		if tgt.is_empty():
			return false
		var t_ratio: float = float(int(tgt.get("hp", 0))) / maxf(1.0, float(int(tgt.get("max_hp", 1))))
		if t_ratio > float(c["target_hp_ratio_lte"]):
			return false

	if c.has("min_distance"):
		if src.is_empty() or tgt.is_empty():
			return false
		var d_min: int = GridUtils.manhattan_dist(
			Vector2i(int(src.get("x", 0)), int(src.get("y", 0))),
			Vector2i(int(tgt.get("x", 0)), int(tgt.get("y", 0)))
		)
		if d_min < int(c["min_distance"]):
			return false

	if c.has("max_distance"):
		if src.is_empty() or tgt.is_empty():
			return false
		var d_max: int = GridUtils.manhattan_dist(
			Vector2i(int(src.get("x", 0)), int(src.get("y", 0))),
			Vector2i(int(tgt.get("x", 0)), int(tgt.get("y", 0)))
		)
		if d_max > int(c["max_distance"]):
			return false

	if c.has("turn_eq"):
		if int(gs.turn) != int(c["turn_eq"]):
			return false

	if c.has("min_minions") or c.has("source_has_minion_count_gte"):
		var req_m: int = int(c.get("min_minions", c.get("source_has_minion_count_gte", 0)))
		if gs.minions.size() < req_m:
			return false

	if c.has("on_hazard"):
		# Floor hazards arrive in Phase 3; currently always false.
		if bool(c["on_hazard"]):
			return false

	return true


static func _hero_has_skill_with_tag(dl: Node, hero: Dictionary, tag_name: String) -> bool:
	if hero.is_empty() or tag_name == "":
		return false
	for sid in hero.get("skills", []):
		var eff: Dictionary = SkillInterpreter.get_effective_skill(dl, hero, str(sid))
		if eff.get("tags", []).has(tag_name):
			return true
	return false


static func _hero_has_passive_with_tag(gs: Node, hero: Dictionary, tag_name: String) -> bool:
	if hero.is_empty() or tag_name == "":
		return false
	for pas in gs.get_hero_passives(hero):
		if pas.get("tags", []).has(tag_name):
			return true
	return false


static func _party_has_tag(dl: Node, gs: Node, fallback_hero: Dictionary, tag_name: String) -> bool:
	if tag_name == "":
		return true
	var candidates: Array = []
	for h in gs.heroes:
		if int(h.get("hp", 1)) > 0:
			candidates.append(h)
	if candidates.is_empty() and not fallback_hero.is_empty():
		candidates.append(fallback_hero)
	for h in candidates:
		if _hero_has_skill_with_tag(dl, h, tag_name) or _hero_has_passive_with_tag(gs, h, tag_name):
			return true
	return false


static func _effects_apply_status(effects: Array, status_id: String) -> bool:
	for eff in effects:
		if eff is Dictionary and str(eff.get("type", "")) == "apply_status" and str(eff.get("status", "")) == status_id:
			return true
	return false


static func _party_applies_status(dl: Node, gs: Node, fallback_hero: Dictionary, status_id: String) -> bool:
	if status_id == "":
		return true
	var candidates: Array = []
	for h in gs.heroes:
		if int(h.get("hp", 1)) > 0:
			candidates.append(h)
	if candidates.is_empty() and not fallback_hero.is_empty():
		candidates.append(fallback_hero)
	for h in candidates:
		for sid in h.get("skills", []):
			var sk: Dictionary = SkillInterpreter.get_effective_skill(dl, h, str(sid))
			if _effects_apply_status(sk.get("effects", []), status_id):
				return true
		for pas in gs.get_hero_passives(h):
			if pas.has("effect") and pas["effect"] is Dictionary:
				if _effects_apply_status([pas["effect"]], status_id):
					return true
	for relic in gs.relics:
		if relic.has("effect") and relic["effect"] is Dictionary:
			if _effects_apply_status([relic["effect"]], status_id):
				return true
	return false
