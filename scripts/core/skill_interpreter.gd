class_name SkillInterpreter
extends RefCounted
## Declarative skill variant & evolution modifier interpreter for data/skills.json and data/evolutions.json.


static func clone_skill(skill: Dictionary) -> Dictionary:
	var copy: Dictionary = skill.duplicate(true)
	if not copy.has("tags") or not (copy["tags"] is Array):
		copy["tags"] = []
	if not copy.has("effects") or not (copy["effects"] is Array):
		copy["effects"] = []
	return copy


static func apply_modification_op(skill: Dictionary, mod: Dictionary) -> void:
	if skill.is_empty() or mod.is_empty():
		return
	var op: String = str(mod.get("op", ""))
	if op.is_empty():
		return

	match op:
		"modify_damage":
			for eff in skill["effects"]:
				if str(eff.get("type", "")) != "damage":
					continue
				if mod.has("delta"):
					eff["value"] = maxi(1, int(eff.get("value", 0)) + int(mod["delta"]))
				if mod.has("bonus_multiplier"):
					eff["bonus_multiplier"] = float(mod["bonus_multiplier"])
				if mod.has("pierce_resist"):
					eff["pierce_resist"] = maxf(float(eff.get("pierce_resist", 0.0)), float(mod["pierce_resist"]))
				if bool(mod.get("bypass_block", false)):
					eff["bypass_block"] = true

		"modify_cooldown":
			var min_val: int = int(mod.get("min", 0))
			skill["cooldown"] = maxi(min_val, int(skill.get("cooldown", 0)) + int(mod.get("delta", 0)))

		"modify_ap_cost":
			var min_val: int = int(mod.get("min", 0))
			skill["ap_cost"] = maxi(min_val, int(skill.get("ap_cost", 1)) + int(mod.get("delta", 0)))

		"modify_range":
			var delta: int = int(mod.get("delta", 0))
			skill["range"] = maxi(0, int(skill.get("range", 0)) + delta)
			if skill.has("max_range"):
				skill["max_range"] = maxi(0, int(skill["max_range"]) + delta)

		"modify_target":
			if mod.has("target"):
				skill["target"] = str(mod["target"])
			if mod.has("range"):
				skill["range"] = int(mod["range"])
				skill["max_range"] = int(mod["range"])
			if mod.has("aoe_radius"):
				skill["aoe_radius"] = int(mod["aoe_radius"])

		"modify_effect":
			var eff_type: String = str(mod.get("effect_type", ""))
			for eff in skill["effects"]:
				if str(eff.get("type", "")) != eff_type:
					continue
				if (eff.get("value") is int or eff.get("value") is float) and mod.has("delta"):
					eff["value"] = maxi(1, int(eff["value"]) + int(mod["delta"]))

		"modify_dot":
			var status_filter: String = str(mod.get("status", ""))
			for eff in skill["effects"]:
				if status_filter != "" and str(eff.get("status", "")) != status_filter:
					continue
				if str(eff.get("type", "")) == "detonate_status" and mod.has("damage_per_stack"):
					eff["damage_per_stack"] = int(mod["damage_per_stack"])
				elif str(eff.get("type", "")) == "apply_status" and mod.has("delta"):
					eff["value"] = maxi(1, int(eff.get("value", 0)) + int(mod["delta"]))

		"modify_summon":
			for eff in skill["effects"]:
				if str(eff.get("type", "")) != "summon":
					continue
				if mod.has("unit"):
					eff["unit"] = str(mod["unit"])
				if mod.has("name"):
					eff["name"] = str(mod["name"])
				if mod.has("attack"):
					eff["attack"] = int(mod["attack"])
				if mod.has("attack_range"):
					eff["attack_range"] = int(mod["attack_range"])
				if mod.has("ai_behavior"):
					eff["ai_behavior"] = str(mod["ai_behavior"])

		"add_effect":
			if mod.has("effect") and mod["effect"] is Dictionary:
				skill["effects"].append(mod["effect"].duplicate(true))

		"remove_effect":
			var target_type: String = str(mod.get("effect_type", ""))
			var status_filter: String = str(mod.get("status", ""))
			var filtered: Array = []
			for eff in skill["effects"]:
				var matches_type: bool = str(eff.get("type", "")) == target_type
				var matches_status: bool = status_filter.is_empty() or str(eff.get("status", "")) == status_filter
				if not (matches_type and matches_status):
					filtered.append(eff)
			skill["effects"] = filtered

		"add_tag":
			var tag_name: String = str(mod.get("tag", ""))
			if tag_name != "" and not skill["tags"].has(tag_name):
				skill["tags"].append(tag_name)

		"remove_tag":
			var rm_tag: String = str(mod.get("tag", ""))
			if rm_tag != "":
				skill["tags"].erase(rm_tag)

		"set_damage_type":
			var new_dt: String = str(mod.get("damage_type", ""))
			if new_dt != "":
				skill["damage_type"] = new_dt
				for eff in skill["effects"]:
					if str(eff.get("type", "")) == "damage":
						eff["damage_type"] = new_dt


static func get_effective_skill(dl: Node, hero: Dictionary, skill_id: String) -> Dictionary:
	if not dl.skills_by_id.has(skill_id):
		return {}
	var base_skill: Dictionary = dl.skills_by_id[skill_id]
	var effective: Dictionary = clone_skill(base_skill)
	effective["base_id"] = base_skill["id"]
	effective["base_name"] = base_skill["name"]
	effective["is_variant"] = false
	effective["modifier_notes"] = []

	if not hero.is_empty():
		var active_variants: Dictionary = hero.get("active_variants", {})
		if bool(active_variants.get(skill_id, false)) and base_skill.has("variant") and base_skill["variant"] is Dictionary:
			var variant: Dictionary = base_skill["variant"]
			effective["is_variant"] = true
			effective["variant_id"] = str(variant.get("variant_id", ""))
			effective["name"] = str(variant.get("variant_name", base_skill["name"]))
			effective["description"] = str(variant.get("tradeoff_summary", base_skill.get("description", "")))
			for mod in variant.get("modifications", []):
				apply_modification_op(effective, mod)

		var modifiers: Array = hero.get("skill_modifiers", [])
		for mod in modifiers:
			if str(mod.get("skill_id", "")) == skill_id:
				apply_modification_op(effective, mod)
				var note: String = str(mod.get("note", ""))
				if note != "":
					effective["modifier_notes"].append(note)

	if not effective["modifier_notes"].is_empty():
		effective["description"] = "%s [%s]" % [
			str(effective.get("description", "")),
			", ".join(effective["modifier_notes"])
		]

	return effective


static func find_matching_owned_skill_id(dl: Node, hero: Dictionary, match_tag: String) -> String:
	var owned: Array = hero.get("skills", [])
	if owned.is_empty() or match_tag == "":
		return ""

	if dl.virtual_selectors.has(match_tag):
		var sel: Dictionary = dl.virtual_selectors[match_tag]
		for sid in owned:
			var sk: Dictionary = get_effective_skill(dl, hero, str(sid))
			if sel.has("match_effect_type"):
				var wanted_type: String = str(sel["match_effect_type"])
				for eff in sk.get("effects", []):
					if str(eff.get("type", "")) == wanted_type:
						return str(sid)
			if sel.has("match_min_range_gte"):
				if int(sk.get("range", 0)) >= int(sel["match_min_range_gte"]):
					return str(sid)
		return ""

	if match_tag.begins_with("axis:"):
		var wanted_axis: String = match_tag.substr(5)
		for sid in owned:
			var sk: Dictionary = get_effective_skill(dl, hero, str(sid))
			for t in sk.get("tags", []):
				var tmeta: Dictionary = dl.get_tag_meta(str(t))
				if str(tmeta.get("axis", "")) == wanted_axis:
					return str(sid)
		return ""

	for sid in owned:
		var sk: Dictionary = get_effective_skill(dl, hero, str(sid))
		if sk.get("tags", []).has(match_tag):
			return str(sid)

	return ""
