#!/usr/bin/env node
/**
 * Cryptfall — Full-Parity Headless Balance Simulator & 4-Tier QA Suite
 *
 * Mirrors Godot 4 engine rules from a single declarative data/*.json source of truth:
 *   - data/tags.json, data/statuses.json, data/pillars.json
 *   - data/skills.json, data/evolutions.json, data/enemies.json, data/relics.json, data/floors.json, data/achievements.json
 *   - ConditionEvaluator, CrawlerBuilder, SkillInterpreter, EffectResolver (multi-passive + depth/rate guards),
 *     EvolutionSystem (unified 1/sqrt(N) formula, cascading 1-of-5 draft_slots, Stage 2 stat_upgrades, outcome achievements)
 *   - Zero hardcoded classId or skill.id heuristics
 *
 * 4-Tier QA Gates:
 *   Gate 1 — Canonical Presets (1000 runs across all 10 3-hero combos): 8/8 Gameplay_Spec.md + 0% dead skills (all 37)
 *   Gate 2 — benchmark_hybrids & Anti-Exploit Corner Cases (500 runs each): ±12% cap vs canonical average
 *   Gate 3 — Randomized 10-Point Fuzz (500 runs): 0 crashes, 0 NaN, 0 dead zones, >=3 skills
 *   Gate 4 — Solo (1-Hero) & Duo (2-Hero) Telemetry (informational, non-blocking)
 *
 * Usage: node sim.js [iterations] [seed]
 */

"use strict";

const fs = require("fs");
const path = require("path");

function loadJson(rel) {
  return JSON.parse(fs.readFileSync(path.join(__dirname, rel), "utf8"));
}

function createRng(seed = 20261225) {
  let s = seed >>> 0;
  return () => {
    s = (s + 0x6d2b79f5) >>> 0;
    let t = Math.imul(s ^ (s >>> 15), 1 | s);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function manhattan(ax, ay, bx, by) {
  return Math.abs(ax - bx) + Math.abs(ay - by);
}

function chebyshev(ax, ay, bx, by) {
  return Math.max(Math.abs(ax - bx), Math.abs(ay - by));
}

function getAllPartyCombos(ids) {
  const out = [];
  for (let i = 0; i < ids.length; i += 1) {
    for (let j = i + 1; j < ids.length; j += 1) {
      for (let k = j + 1; k < ids.length; k += 1) {
        out.push([ids[i], ids[j], ids[k]]);
      }
    }
  }
  return out;
}

function getAllCompanionPairs(ids) {
  const out = [];
  for (let i = 0; i < ids.length; i += 1) {
    for (let j = i + 1; j < ids.length; j += 1) {
      out.push([ids[i], ids[j]]);
    }
  }
  return out;
}

function loadData() {
  const tagsJson = loadJson("data/tags.json");
  const statusesJson = loadJson("data/statuses.json");
  const pillarsJson = loadJson("data/pillars.json");
  const skillsJson = loadJson("data/skills.json");
  const evolutionsJson = loadJson("data/evolutions.json");
  const enemiesJson = loadJson("data/enemies.json");
  const relicsJson = loadJson("data/relics.json");
  const floorsJson = loadJson("data/floors.json");
  const achJson = loadJson("data/achievements.json");

  const axesById = new Map(tagsJson.axes.map((a) => [a.id, a]));
  const tagsById = new Map(tagsJson.tags.map((t) => [t.id, t]));
  const statusesById = new Map(statusesJson.statuses.map((s) => [s.id, s]));
  const skillsById = new Map(skillsJson.skills.map((s) => [s.id, s]));
  const variantToBaseSkillId = new Map();
  for (const sk of skillsJson.skills) {
    if (sk.variant?.variant_id) variantToBaseSkillId.set(sk.variant.variant_id, sk.id);
  }
  const pillarsById = new Map(pillarsJson.pillars.map((p) => [p.id, p]));
  const presetsById = new Map(pillarsJson.presets.map((pr) => [pr.id, pr]));
  const floor = floorsJson.floors[0];
  const grid = floor.grid.map((row) => row.split(""));
  const draftConfig = evolutionsJson.draft_config || {};
  const prog = pillarsJson.progression || {};

  return {
    tagsJson,
    axesList: tagsJson.axes,
    axesById,
    tagsList: tagsJson.tags,
    tagsById,
    virtualSelectors: tagsJson.virtual_selectors || {},
    affinityConfig: tagsJson.affinity_config || {},
    maxTriggerDepth: Number(tagsJson.trigger_limits?.max_trigger_depth) || 4,
    statusesList: statusesJson.statuses,
    statusesById,
    pillarsData: pillarsJson,
    pillarsList: pillarsJson.pillars,
    pillarsById,
    presetsList: pillarsJson.presets,
    presetsById,
    hybridPerks: pillarsJson.hybrid_perks || [],
    hybridFallbackRules: pillarsJson.hybrid_fallback_rules || [],
    benchmarkHybrids: pillarsJson.benchmark_hybrids || [],
    levelThresholds: prog.level_thresholds || [0, 55, 130, 220],
    levelUpHpBonus: Number(prog.level_up_hp_bonus) || 2,
    skillsList: skillsJson.skills,
    skillsById,
    variantToBaseSkillId,
    evolutionsList: evolutionsJson.evolutions,
    statUpgradesList: evolutionsJson.stat_upgrades || [],
    fallbackSkillUpgrades: evolutionsJson.fallback_skill_upgrades || [],
    draftConfig,
    rarityOrder: evolutionsJson.rarity_order || ["Epic", "Rare", "Uncommon", "Common"],
    rarityWeights: evolutionsJson.rarity_weights || { Epic: 3.0, Rare: 2.2, Uncommon: 1.5, Common: 0.9 },
    achievementWeightMultiplier: Number(evolutionsJson.achievement_weight_multiplier) || 2.5,
    achievementLockedRarities: draftConfig.achievement_locked_rarities || ["Rare", "Epic"],
    abilityDraftCount: Number(draftConfig.ability_draft_count) || 5,
    statDraftCount: Number(draftConfig.stat_draft_count) || 3,
    maxActiveSkills: Number(draftConfig.max_active_skills) || 6,
    enemiesList: enemiesJson.enemies,
    enemiesById: new Map(enemiesJson.enemies.map((e) => [e.id, e])),
    relicsList: relicsJson.relics,
    relicsById: new Map(relicsJson.relics.map((r) => [r.id, r])),
    floor,
    grid,
    gridW: grid[0].length,
    gridH: grid.length,
    reviveHpRatio: Number(floorsJson.revive_hp_ratio) || 0.25,
    campfireHealRatio: Number(floorsJson.campfire_heal_ratio) || 0.4,
    rewardRelicChoices: Number(floorsJson.reward_relic_choices) || 3,
    achievements: achJson.achievements || []
  };
}

// ==============================================================================
// SKILL INTERPRETER (13 ops + virtual_selectors)
// ==============================================================================

function applyModificationOp(skill, mod) {
  if (!skill || !mod || !mod.op) return;
  switch (mod.op) {
    case "modify_damage":
      for (const eff of skill.effects) {
        if (eff.type !== "damage") continue;
        if (mod.delta !== undefined) eff.value = Math.max(1, (Number(eff.value) || 0) + Number(mod.delta));
        if (mod.bonus_multiplier !== undefined) eff.bonus_multiplier = Number(mod.bonus_multiplier);
        if (mod.pierce_resist !== undefined) eff.pierce_resist = Math.max(Number(eff.pierce_resist) || 0, Number(mod.pierce_resist));
        if (mod.bypass_block) eff.bypass_block = true;
      }
      break;
    case "modify_cooldown":
      skill.cooldown = Math.max(Number(mod.min) || 0, (Number(skill.cooldown) || 0) + (Number(mod.delta) || 0));
      break;
    case "modify_ap_cost":
      skill.ap_cost = Math.max(Number(mod.min) || 0, (Number(skill.ap_cost) || 1) + (Number(mod.delta) || 0));
      break;
    case "modify_range": {
      const d = Number(mod.delta) || 0;
      skill.range = Math.max(0, (Number(skill.range) || 0) + d);
      if (skill.max_range !== undefined) skill.max_range = Math.max(0, Number(skill.max_range) + d);
      break;
    }
    case "modify_target":
      if (mod.target !== undefined) skill.target = mod.target;
      if (mod.range !== undefined) { skill.range = Number(mod.range); skill.max_range = Number(mod.range); }
      if (mod.aoe_radius !== undefined) skill.aoe_radius = Number(mod.aoe_radius);
      break;
    case "modify_effect":
      for (const eff of skill.effects) {
        if (eff.type === mod.effect_type && typeof eff.value === "number" && mod.delta !== undefined) {
          eff.value = Math.max(1, eff.value + Number(mod.delta));
        }
      }
      break;
    case "modify_dot":
      for (const eff of skill.effects) {
        if (mod.status && eff.status !== mod.status) continue;
        if (eff.type === "detonate_status" && mod.damage_per_stack !== undefined) eff.damage_per_stack = Number(mod.damage_per_stack);
        else if (eff.type === "apply_status" && mod.delta !== undefined) eff.value = Math.max(1, (Number(eff.value) || 0) + Number(mod.delta));
      }
      break;
    case "modify_summon":
      for (const eff of skill.effects) {
        if (eff.type !== "summon") continue;
        for (const k of ["unit", "name", "attack", "attack_range", "ai_behavior"]) {
          if (mod[k] !== undefined) eff[k] = mod[k];
        }
      }
      break;
    case "add_effect":
      if (mod.effect) skill.effects.push(JSON.parse(JSON.stringify(mod.effect)));
      break;
    case "remove_effect":
      skill.effects = skill.effects.filter(
        (ef) => !(ef.type === mod.effect_type && (!mod.status || ef.status === mod.status))
      );
      break;
    case "add_tag":
      if (mod.tag && !skill.tags.includes(mod.tag)) skill.tags.push(mod.tag);
      break;
    case "remove_tag":
      if (mod.tag) skill.tags = skill.tags.filter((t) => t !== mod.tag);
      break;
    case "set_damage_type":
      if (mod.damage_type) {
        skill.damage_type = mod.damage_type;
        for (const eff of skill.effects) if (eff.type === "damage") eff.damage_type = mod.damage_type;
      }
      break;
    default:
      break;
  }
}

function getEffectiveSkill(data, hero, skillId) {
  const base = data.skillsById.get(skillId);
  if (!base) return null;
  const eff = JSON.parse(JSON.stringify(base));
  eff.baseId = base.id;
  eff.tags = Array.isArray(eff.tags) ? eff.tags : [];
  eff.effects = Array.isArray(eff.effects) ? eff.effects : [];
  if (hero) {
    if (hero.activeVariants?.[skillId] && base.variant) {
      eff.isVariant = true;
      eff.name = base.variant.variant_name || base.name;
      for (const m of base.variant.modifications || []) applyModificationOp(eff, m);
    }
    for (const m of hero.skillModifiers || []) {
      if (m.skill_id === skillId) applyModificationOp(eff, m);
    }
  }
  return eff;
}

function findMatchingOwnedSkillId(data, hero, matchTag) {
  const owned = hero?.skills || [];
  if (owned.length === 0 || !matchTag) return "";
  if (data.virtualSelectors[matchTag]) {
    const sel = data.virtualSelectors[matchTag];
    for (const sid of owned) {
      const sk = getEffectiveSkill(data, hero, sid);
      if (!sk) continue;
      if (sel.match_effect_type && sk.effects.some((ef) => ef.type === sel.match_effect_type)) return sid;
      if (sel.match_min_range_gte !== undefined && (Number(sk.range) || 0) >= Number(sel.match_min_range_gte)) return sid;
    }
    return "";
  }
  if (matchTag.startsWith("axis:")) {
    const ax = matchTag.slice(5);
    for (const sid of owned) {
      const sk = getEffectiveSkill(data, hero, sid);
      if (sk && sk.tags.some((t) => data.tagsById.get(t)?.axis === ax)) return sid;
    }
    return "";
  }
  for (const sid of owned) {
    const sk = getEffectiveSkill(data, hero, sid);
    if (sk && sk.tags.includes(matchTag)) return sid;
  }
  return "";
}

// ==============================================================================
// CONDITION EVALUATOR (pure)
// ==============================================================================

function heroHasSkillWithTag(data, hero, tagName) {
  if (!hero || !tagName) return false;
  return (hero.skills || []).some((sid) => getEffectiveSkill(data, hero, sid)?.tags.includes(tagName));
}

function partyHasTag(data, state, fallbackHero, tagName) {
  const cands = state ? getLivingHeroes(state) : [];
  const list = cands.length > 0 ? cands : (fallbackHero ? [fallbackHero] : []);
  return list.some(
    (h) => heroHasSkillWithTag(data, h, tagName) || (h.passives || []).some((p) => (p.tags || []).includes(tagName))
  );
}

function partyAppliesStatus(data, state, fallbackHero, statusId) {
  const cands = state ? getLivingHeroes(state) : [];
  const list = cands.length > 0 ? cands : (fallbackHero ? [fallbackHero] : []);
  for (const h of list) {
    for (const sid of h.skills || []) {
      const sk = getEffectiveSkill(data, h, sid);
      if (sk?.effects.some((ef) => ef.type === "apply_status" && ef.status === statusId)) return true;
    }
    for (const p of h.passives || []) {
      if (p.effect?.type === "apply_status" && p.effect.status === statusId) return true;
    }
  }
  for (const r of state?.relics || []) {
    if (r.effect?.type === "apply_status" && r.effect.status === statusId) return true;
  }
  return false;
}

function evaluateCondition(data, state, cond, ctx = {}) {
  if (!cond || typeof cond !== "object" || Object.keys(cond).length === 0) return true;
  if (Array.isArray(cond.any) && !cond.any.some((sub) => evaluateCondition(data, state, sub, ctx))) return false;
  if (cond.not && evaluateCondition(data, state, cond.not, ctx)) return false;

  const hero = ctx.hero || ctx.source || null;
  const src = ctx.source || hero;
  const tgt = ctx.target || null;
  const tags = Array.isArray(ctx.tags) ? ctx.tags : [];

  if (cond.tags) {
    const tr = hero?.tracker?.tags || {};
    for (const [k, v] of Object.entries(cond.tags)) if ((tr[k] || 0) < Number(v)) return false;
  }
  if (cond.milestones) {
    const ms = hero?.tracker?.milestones || {};
    for (const [k, v] of Object.entries(cond.milestones)) if ((ms[k] || 0) < Number(v)) return false;
  }
  if (cond.owns_skill && !(hero?.skills || []).includes(cond.owns_skill)) return false;
  if (cond.hero_has_skill_tag && !heroHasSkillWithTag(data, hero, cond.hero_has_skill_tag)) return false;
  if (cond.party_has_tag && !partyHasTag(data, state, hero, cond.party_has_tag)) return false;
  if (cond.party_has_skill_tag && !partyHasTag(data, state, hero, cond.party_has_skill_tag)) return false;
  if (cond.party_applies_status && !partyAppliesStatus(data, state, hero, cond.party_applies_status)) return false;

  if (cond.status !== undefined && ctx.status !== cond.status) return false;
  if (cond.is_triggered !== undefined && Boolean(ctx.is_triggered) !== Boolean(cond.is_triggered)) return false;
  if (cond.has_tag && !tags.includes(cond.has_tag)) return false;
  if (Array.isArray(cond.has_all_tags) && !cond.has_all_tags.every((t) => tags.includes(t))) return false;
  if (Array.isArray(cond.has_any_tag) && !cond.has_any_tag.some((t) => tags.includes(t))) return false;
  if (cond.has_axis_tag && !tags.some((t) => data.tagsById.get(t)?.axis === cond.has_axis_tag)) return false;
  if (cond.target_has_status && !(tgt?.statuses?.[cond.target_has_status] > 0)) return false;
  if (cond.source_has_status && !(src?.statuses?.[cond.source_has_status] > 0)) return false;
  if (cond.source_hp_ratio_lte !== undefined && (!src || src.hp / Math.max(1, src.maxHp) > Number(cond.source_hp_ratio_lte))) return false;
  if (cond.target_hp_ratio_lte !== undefined && (!tgt || tgt.hp / Math.max(1, tgt.maxHp) > Number(cond.target_hp_ratio_lte))) return false;
  if (cond.min_distance !== undefined && (!src || !tgt || manhattan(src.x, src.y, tgt.x, tgt.y) < Number(cond.min_distance))) return false;
  if (cond.max_distance !== undefined && (!src || !tgt || manhattan(src.x, src.y, tgt.x, tgt.y) > Number(cond.max_distance))) return false;
  if (cond.turn_eq !== undefined && state && state.turn !== Number(cond.turn_eq)) return false;
  if (cond.min_minions !== undefined && state && state.minions.length < Number(cond.min_minions)) return false;
  if (cond.on_hazard) return false;
  return true;
}

// ==============================================================================
// CRAWLER BUILDER (10-point pillar affinity system)
// ==============================================================================

function presetToBuildSpec(data, presetId) {
  const pr = data.presetsById.get(presetId);
  if (!pr) return null;
  const weights = {};
  for (const p of data.pillarsList) weights[p.id] = Number(pr.pillar_weights?.[p.id]) || 0;
  return {
    preset_id: presetId,
    pillar_weights: weights,
    selected_skills: [...(pr.selected_skills || [])],
    selected_passive_pillar: pr.selected_passive_pillar || ""
  };
}

function sortedPillarsByWeight(data, weights) {
  return data.pillarsList
    .map((p, order) => ({ id: p.id, pts: Number(weights[p.id]) || 0, order, pillar: p }))
    .sort((a, b) => (b.pts !== a.pts ? b.pts - a.pts : a.order - b.order));
}

function getPillarSkillQuotas(data, weights) {
  const rules = data.pillarsData.builder_rules || {};
  const need = Number(data.pillarsData.base_chassis?.starting_skill_slots) || 3;
  const table = rules.max_skills_by_points || [];
  const quotas = {};
  let sumQ = 0;
  for (const p of data.pillarsList) {
    const pts = Number(weights[p.id]) || 0;
    let q = 0;
    for (const row of table) if (pts >= Number(row.min_points)) q = Number(row.max_skills);
    q = Math.min(q, p.starter_skills.length);
    quotas[p.id] = q;
    sumQ += q;
  }
  if (rules.fallback_allow_top_pillar_fill !== false && sumQ < need) {
    const ranked = sortedPillarsByWeight(data, weights);
    for (let g = 0; g < 20 && sumQ < need; g += 1) {
      let bumped = false;
      for (const row of ranked) {
        if (sumQ >= need) break;
        if (row.pts > 0 && quotas[row.id] < row.pillar.starter_skills.length) {
          quotas[row.id] += 1;
          sumQ += 1;
          bumped = true;
        }
      }
      if (!bumped) break;
    }
  }
  return quotas;
}

function normalizeBuild(data, spec) {
  const need = Number(data.pillarsData.base_chassis?.starting_skill_slots) || 3;
  const passiveMin = Number(data.pillarsData.builder_rules?.passive_unlock_points) || 4;
  const weights = {};
  for (const p of data.pillarsList) {
    weights[p.id] = Math.max(0, Math.min(10, Math.floor(Number(spec.pillar_weights?.[p.id]) || 0)));
  }
  const quotas = getPillarSkillQuotas(data, weights);
  const picked = {};
  const skills = [];
  const findOwner = (sid) => data.pillarsList.find((p) => p.starter_skills.includes(sid))?.id || "";

  for (const sid of spec.selected_skills || []) {
    if (skills.includes(sid) || skills.length >= need) continue;
    const owner = findOwner(sid);
    if (owner && (picked[owner] || 0) < (quotas[owner] || 0)) {
      skills.push(sid);
      picked[owner] = (picked[owner] || 0) + 1;
    }
  }
  const ranked = sortedPillarsByWeight(data, weights);
  if (skills.length < need) {
    for (const row of ranked) {
      for (const sid of row.pillar.starter_skills) {
        if (skills.length >= need || (picked[row.id] || 0) >= (quotas[row.id] || 0)) break;
        if (!skills.includes(sid)) {
          skills.push(sid);
          picked[row.id] = (picked[row.id] || 0) + 1;
        }
      }
    }
  }
  let pasPid = spec.selected_passive_pillar || "";
  if (ranked[0]?.pts >= passiveMin) {
    if (!pasPid || (weights[pasPid] || 0) < passiveMin) pasPid = ranked[0].id;
  } else {
    pasPid = "";
  }
  return { preset_id: spec.preset_id || "", pillar_weights: weights, selected_skills: skills, selected_passive_pillar: pasPid };
}

function resolveArchetypePerk(data, weights) {
  const rules = data.pillarsData.builder_rules || {};
  const capMin = Number(rules.specialist_capstone_points) || 8;
  const hybMin = Number(rules.hybrid_perk_points) || 4;
  const pasMin = Number(rules.passive_unlock_points) || 4;
  const purePts = Number(rules.pure_mastery_points) || 10;
  const ranked = sortedPillarsByWeight(data, weights);
  const top1 = ranked[0];
  const top2 = ranked[1] || { id: "", pts: 0, pillar: null };

  if (top1.pts >= capMin) {
    const cap = JSON.parse(JSON.stringify(top1.pillar.specialist_capstone));
    if (top1.pts >= purePts) {
      if (cap.pure_10_effect) cap.effect = JSON.parse(JSON.stringify(cap.pure_10_effect));
      if (cap.pure_10_stat_bonuses) cap.stat_bonuses = JSON.parse(JSON.stringify(cap.pure_10_stat_bonuses));
    }
    cap.source_kind = "specialist_capstone";
    return { kind: "specialist_capstone", perk: cap, primary: top1, secondary: top2 };
  }
  if (top1.pts >= hybMin && top2.pts >= hybMin) {
    const found = data.hybridPerks.find((h) => h.pillars.includes(top1.id) && h.pillars.includes(top2.id));
    if (found) return { kind: "hybrid_perk", perk: JSON.parse(JSON.stringify(found)), primary: top1, secondary: top2 };
    if (data.hybridFallbackRules[0]) {
      return { kind: "hybrid_perk", perk: JSON.parse(JSON.stringify(data.hybridFallbackRules[0])), primary: top1, secondary: top2 };
    }
  }
  if (top1.pts >= pasMin) {
    return { kind: "versatile_generalist", perk: JSON.parse(JSON.stringify(data.pillarsData.versatile_generalist_perk)), primary: top1, secondary: top2 };
  }
  return { kind: "jack_of_all_trades", perk: JSON.parse(JSON.stringify(data.pillarsData.jack_of_all_trades.passive)), primary: top1, secondary: top2 };
}

function instantiateHero(data, rawSpec, idx) {
  const spec = normalizeBuild(data, rawSpec);
  const weights = spec.pillar_weights;
  const baseChassis = data.pillarsData.base_chassis || { max_hp: 34, move_range: 3 };
  let hpFloat = 0;
  let moveRange = Number(baseChassis.move_range) || 3;
  const seedTags = {};

  for (const p of data.pillarsList) {
    const pts = weights[p.id] || 0;
    if (pts <= 0) continue;
    hpFloat += pts * (Number(p.stat_per_point?.max_hp) || 0);
    for (const th of p.stat_thresholds || []) if (pts >= Number(th.min_points)) moveRange += Number(th.move_range) || 0;
    for (const [tk, tv] of Object.entries(p.seeded_tags_per_point || {})) {
      seedTags[tk] = (seedTags[tk] || 0) + pts * Number(tv);
    }
  }

  let maxHp = Number(baseChassis.max_hp) + Math.floor(hpFloat + 1e-6);
  let startBlockBonus = 0;
  const perkInfo = resolveArchetypePerk(data, weights);
  const passives = [];

  if (perkInfo.kind === "jack_of_all_trades") {
    passives.push(perkInfo.perk);
    startBlockBonus += Number(perkInfo.perk.stat_bonuses?.start_block_bonus) || 0;
    maxHp += Number(perkInfo.perk.stat_bonuses?.max_hp) || 0;
    const sb = Number(perkInfo.perk.all_active_pillars_seed_bonus) || 0;
    if (sb > 0) {
      for (const p of data.pillarsList) {
        if ((weights[p.id] || 0) >= 2) {
          for (const tk of Object.keys(p.seeded_tags_per_point || {})) seedTags[tk] = (seedTags[tk] || 0) + sb;
        }
      }
    }
  } else {
    const ownerP = data.pillarsById.get(spec.selected_passive_pillar) || perkInfo.primary.pillar;
    if (ownerP?.primary_passive) passives.push(JSON.parse(JSON.stringify(ownerP.primary_passive)));
    const psb = perkInfo.perk?.stat_bonuses || {};
    maxHp += Number(psb.max_hp) || 0;
    startBlockBonus += Number(psb.start_block_bonus) || 0;
    if (perkInfo.perk?.effect && perkInfo.perk?.trigger) passives.push(perkInfo.perk);
  }

  const cds = {};
  spec.selected_skills.forEach((sid) => (cds[sid] = 0));

  return {
    uid: `hero_${idx}`,
    team: "hero",
    presetId: spec.preset_id || "",
    classId: spec.preset_id || perkInfo.primary.id,
    name: spec.preset_id || perkInfo.perk?.hybrid_title || perkInfo.primary.id,
    hp: maxHp,
    maxHp,
    moveRange,
    powerBonus: 0,
    startBlockBonus,
    level: 1,
    xp: 0,
    block: 0,
    statuses: {},
    skills: [...spec.selected_skills],
    cooldowns: cds,
    passives,
    pillarWeights: weights,
    pillarSeedTags: seedTags,
    archetypePerkKind: perkInfo.kind,
    tracker: {
      tags: {},
      milestones: {
        kills: 0,
        damage_blocked: 0,
        overheal_converted: 0,
        burn_detonated: 0,
        summon_kills: 0,
        kill_resistant_enemy: 0
      }
    },
    unlockedVariants: {},
    activeVariants: {},
    claimedEvolutions: [],
    skillModifiers: [],
    freeMoveUsed: false,
    x: 2,
    y: 2
  };
}

// ==============================================================================
// GRID & PATHFINDING
// ==============================================================================

function isWalkable(data, x, y) {
  if (y < 0 || y >= data.gridH || x < 0 || x >= data.gridW) return false;
  return data.grid[y][x] !== "#";
}

function getAllLivingUnits(state) {
  return [...state.heroes.filter((h) => h.hp > 0), ...state.minions, ...state.enemies.filter((e) => e.hp > 0)];
}

function getOccupant(state, x, y, ignoreUid = null) {
  return getAllLivingUnits(state).find((u) => u.uid !== ignoreUid && u.x === x && u.y === y) || null;
}

function isOccupied(state, x, y, ignoreUid = null) {
  return getOccupant(state, x, y, ignoreUid) !== null;
}

function isSameFaction(a, b) {
  if (!a || !b) return false;
  const aA = a === "hero" || a === "minion";
  const bA = b === "hero" || b === "minion";
  return (aA && bA) || a === b;
}

function isBlockedForTraversal(state, x, y, moverTeam = "", ignoreUid = null) {
  const occ = getOccupant(state, x, y, ignoreUid);
  if (!occ) return false;
  return !(moverTeam && isSameFaction(moverTeam, occ.team));
}

function findNearestFreeTile(data, state, sx, sy, ignoreUid = null, bounds = null) {
  const visited = new Set([`${sx},${sy}`]);
  const q = [{ x: sx, y: sy }];
  const dirs = [[1, 0], [-1, 0], [0, 1], [0, -1]];
  while (q.length > 0) {
    const cur = q.shift();
    const inB = !bounds || (cur.x >= bounds.x1 && cur.x <= bounds.x2 && cur.y >= bounds.y1 && cur.y <= bounds.y2);
    if (inB && isWalkable(data, cur.x, cur.y) && !isOccupied(state, cur.x, cur.y, ignoreUid)) return cur;
    for (const [dx, dy] of dirs) {
      const nx = cur.x + dx;
      const ny = cur.y + dy;
      const k = `${nx},${ny}`;
      if (!visited.has(k) && isWalkable(data, nx, ny)) { visited.add(k); q.push({ x: nx, y: ny }); }
    }
  }
  return { x: sx, y: sy };
}

function findShortestPath(data, state, sx, sy, gx, gy, ignoreUid = null, allowGoalOccupied = true, moverTeam = "") {
  if (sx === gx && sy === gy) return [];
  const visited = new Set([`${sx},${sy}`]);
  const q = [{ x: sx, y: sy, path: [] }];
  const dirs = [[1, 0], [-1, 0], [0, 1], [0, -1]];
  while (q.length > 0) {
    const cur = q.shift();
    for (const [dx, dy] of dirs) {
      const nx = cur.x + dx;
      const ny = cur.y + dy;
      const k = `${nx},${ny}`;
      if (visited.has(k) || !isWalkable(data, nx, ny)) continue;
      if (nx === gx && ny === gy) {
        if (!allowGoalOccupied && isOccupied(state, nx, ny, ignoreUid)) continue;
        return [...cur.path, { x: nx, y: ny }];
      }
      if (isBlockedForTraversal(state, nx, ny, moverTeam, ignoreUid)) continue;
      visited.add(k);
      q.push({ x: nx, y: ny, path: [...cur.path, { x: nx, y: ny }] });
    }
  }
  return null;
}

function getReachableTiles(data, state, unit, maxSteps) {
  const visited = new Map();
  const q = [{ x: unit.x, y: unit.y, dist: 0 }];
  const seen = new Set([`${unit.x},${unit.y}`]);
  const dirs = [[1, 0], [-1, 0], [0, 1], [0, -1]];
  while (q.length > 0) {
    const cur = q.shift();
    if (cur.dist >= maxSteps) continue;
    for (const [dx, dy] of dirs) {
      const nx = cur.x + dx;
      const ny = cur.y + dy;
      const k = `${nx},${ny}`;
      if (seen.has(k) || !isWalkable(data, nx, ny)) continue;
      if (isBlockedForTraversal(state, nx, ny, unit.team, unit.uid)) continue;
      seen.add(k);
      const entry = { x: nx, y: ny, dist: cur.dist + 1 };
      if (!isOccupied(state, nx, ny, unit.uid)) visited.set(k, entry);
      q.push(entry);
    }
  }
  return visited;
}

function getLivingHeroes(state) { return state.heroes.filter((h) => h.hp > 0); }
function getLivingEnemies(state) { return state.enemies.filter((e) => e.hp > 0); }
function getTauntingHeroes(state) { return getLivingHeroes(state).filter((h) => (h.statuses.taunt || 0) > 0); }

function chooseHeroTarget(state, rule, preferredUid = null) {
  const living = getLivingHeroes(state);
  if (living.length === 0) return null;
  const taunters = getTauntingHeroes(state);
  if (taunters.length > 0) {
    return (preferredUid && taunters.find((h) => h.uid === preferredUid)) || taunters[0];
  }
  if (preferredUid) {
    const p = living.find((h) => h.uid === preferredUid);
    if (p) return p;
  }
  return rule === "front_hero" ? living[0] : living[Math.floor(state.rng() * living.length)];
}

function findLowestHpAlly(state) {
  const living = getLivingHeroes(state);
  if (living.length === 0) return null;
  let best = living[0];
  let bestR = best.hp / Math.max(1, best.maxHp);
  for (let i = 1; i < living.length; i += 1) {
    const h = living[i];
    const r = h.hp / Math.max(1, h.maxHp);
    if (r < bestR - 1e-6 || (Math.abs(r - bestR) <= 1e-6 && h.hp < best.hp)) {
      best = h;
      bestR = r;
    }
  }
  return best;
}

// ==============================================================================
// EVOLUTION & ACHIEVEMENT SYSTEM (Unified 1/sqrt(N) + Cascading 1-of-5)
// ==============================================================================

function recordSkillTags(hero, skill) {
  if (!hero?.tracker) return;
  for (const t of skill.tags || []) {
    hero.tracker.tags[t] = (hero.tracker.tags[t] || 0) + 1;
  }
}

function triggerAchievement(data, state, triggerName) {
  if (!triggerName) return;
  for (const ach of data.achievements) {
    if (ach.trigger === triggerName && !state.unlockedAchievements.has(ach.id)) {
      state.unlockedAchievements.add(ach.id);
      if (ach.xp_bonus > 0) awardPartyXp(data, state, ach.xp_bonus);
      return;
    }
  }
}

function checkMilestoneAchievements(data, state, hero) {
  if (!hero?.tracker) return;
  const ms = hero.tracker.milestones;
  for (const ach of data.achievements) {
    if (!ach.milestone_condition || state.unlockedAchievements.has(ach.id)) continue;
    if ((ms[ach.milestone_condition.milestone] || 0) >= Number(ach.milestone_condition.threshold)) {
      triggerAchievement(data, state, ach.trigger);
    }
  }
}

function checkHeroVariantMilestones(data, hero) {
  if (!hero?.tracker) return;
  const ms = hero.tracker.milestones;
  for (const sid of hero.skills) {
    const base = data.skillsById.get(sid);
    const v = base?.variant;
    if (!v?.unlock_milestone || hero.unlockedVariants[sid]) continue;
    if ((ms[v.unlock_milestone.milestone] || 0) >= Number(v.unlock_milestone.threshold)) {
      hero.unlockedVariants[sid] = v.variant_id;
    }
  }
}

function getEffectiveTagScore(data, hero, tagId) {
  const seedW = Number(data.affinityConfig.seed_tag_weight ?? 0.5);
  return (hero.tracker?.tags?.[tagId] || 0) + seedW * (hero.pillarSeedTags?.[tagId] || 0);
}

function getHeroTopIdentityTags(data, hero) {
  const cfg = data.affinityConfig;
  const maxN = Number(cfg.top_tag_count) || 4;
  const axes = cfg.top_tag_axes || ["element", "role", "synergy"];
  const minScale = Number(cfg.top_tag_min_weight_scale ?? 0.6);
  const scored = [];
  for (const tg of data.tagsList) {
    if (!tg.active || !axes.includes(tg.axis) || (Number(tg.weight_scale) || 1) < minScale) continue;
    const sc = getEffectiveTagScore(data, hero, tg.id);
    if (sc > 0) scored.push([tg.id, sc]);
  }
  scored.sort((a, b) => b[1] - a[1]);
  return scored.slice(0, maxN).map((x) => x[0]);
}

function computeTagAffinity(data, hero, tags) {
  if (!tags || tags.length === 0) return 0;
  let total = 0;
  for (const tid of tags) {
    const sc = getEffectiveTagScore(data, hero, tid);
    if (sc <= 0) continue;
    const tm = data.tagsById.get(tid);
    const axW = Number(data.axesById.get(tm?.axis || "role")?.affinity_weight) || 1;
    const tS = Number(tm?.weight_scale ?? 1);
    total += sc * axW * tS;
  }
  return total / Math.sqrt(Math.max(1, tags.length));
}

function computeDraftWeight(data, hero, tags, topId, rarity, achMult) {
  const affScale = Number(data.affinityConfig.affinity_scale ?? 0.5);
  const ovScale = Number(data.affinityConfig.top_overlap_scale ?? 0.5);
  const aff = computeTagAffinity(data, hero, tags);
  const ov = (tags || []).filter((t) => topId.includes(t)).length;
  const rW = Number(data.rarityWeights[rarity] ?? 1);
  return (1 + affScale * aff) * (1 + ovScale * ov) * rW * achMult;
}

function isAchievementLocked(data, state, rarity, achIds) {
  if (!data.achievementLockedRarities.includes(rarity) || !achIds || achIds.length === 0) return false;
  return !achIds.some((id) => state.unlockedAchievements.has(id));
}

function isUniqueTaken(data, state, sid) {
  if (!data.skillsById.get(sid)?.unique_per_party) return false;
  return state.heroes.some((h) => h.skills.includes(sid));
}

function pickWeighted(rng, pool) {
  if (pool.length === 0) return null;
  let total = 0;
  for (const it of pool) total += Math.max(0.05, Number(it.weight) || 1);
  let roll = rng() * total;
  for (const it of pool) {
    roll -= Math.max(0.05, Number(it.weight) || 1);
    if (roll <= 0) return it;
  }
  return pool[pool.length - 1];
}

function generateLevelUpChoices(data, state, hero) {
  const cfg = data.draftConfig;
  const draftCount = Math.max(3, Number(cfg.ability_draft_count) || 5);
  const maxSkills = Number(cfg.max_active_skills) || 6;
  const softMult = Number(cfg.soft_skill_cap_upgrade_multiplier) || 2.0;
  const atCap = hero.skills.length >= maxSkills;
  const topId = getHeroTopIdentityTags(data, hero);
  const evalCtx = { hero, source: hero };

  const corePool = [], varBridgePool = [], outcomePool = [], wildPool = [], upgradeOnly = [], anyPool = [];
  const coveredVars = new Set(), coveredSkills = new Set();

  for (const ev of data.evolutionsList) {
    if (hero.claimedEvolutions.includes(ev.id)) continue;
    const g = ev.grants || {};
    const uv = g.unlock_variant || "";
    const us = g.unlock_skill || "";
    const hasMod = Boolean(g.skill_modifier);
    if (!uv && !us && !hasMod) continue;
    if (us && isUniqueTaken(data, state, us)) continue;
    if (us && hero.skills.includes(us) && !uv && !hasMod) continue;

    const ok1 = evaluateCondition(data, state, ev.requires, evalCtx);
    const ok2 = ev.alt_requires ? evaluateCondition(data, state, ev.alt_requires, evalCtx) : false;
    if (!ok1 && !ok2) continue;
    if (isAchievementLocked(data, state, ev.rarity || "Common", ev.relevant_achievements || [])) continue;

    const isOutcome = Boolean(ev.is_outcome);
    if (atCap && us && !uv && !hasMod && !isOutcome) continue;

    const achMatch = (ev.relevant_achievements || []).some((id) => state.unlockedAchievements.has(id));
    let w = computeDraftWeight(data, hero, ev.tags || [], topId, ev.rarity || "Common", achMatch ? data.achievementWeightMultiplier : 1);
    if (atCap && (uv || hasMod)) w *= softMult;
    const ov = (ev.tags || []).filter((t) => topId.includes(t)).length;
    if (uv) coveredVars.add(uv);
    if (us && !hero.skills.includes(us)) coveredSkills.add(us);

    const ch = { kind: "evolution", id: ev.id, evo: ev, rarity: ev.rarity || "Common", isOutcome, weight: w };
    if (isOutcome) outcomePool.push(ch);
    else {
      anyPool.push(ch);
      if (ov >= 1 || computeTagAffinity(data, hero, ev.tags || []) > 0) corePool.push(ch);
      if (uv || hasMod || ov >= 2) varBridgePool.push(ch);
      if (uv || (hasMod && !us)) upgradeOnly.push(ch);
    }
  }

  for (const sid of hero.skills) {
    const base = data.skillsById.get(sid);
    const v = base?.variant;
    if (!v || hero.activeVariants[sid] || coveredVars.has(v.variant_id)) continue;
    const msKey = v.unlock_milestone?.milestone || "";
    const unlocked = Boolean(hero.unlockedVariants[sid]) || (msKey && (hero.tracker.milestones[msKey] || 0) >= Number(v.unlock_milestone.threshold));
    if (!unlocked) continue;
    const rar = v.rarity || "Rare";
    if (isAchievementLocked(data, state, rar, v.relevant_achievements || [])) continue;
    let w = computeDraftWeight(data, hero, base.tags || [], topId, rar, data.achievementWeightMultiplier);
    if (atCap) w *= softMult;
    const ch = { kind: "variant_upgrade", id: `var_${v.variant_id}`, baseSkillId: sid, variantId: v.variant_id, rarity: rar, isOutcome: false, weight: w };
    varBridgePool.push(ch); upgradeOnly.push(ch); corePool.push(ch); anyPool.push(ch);
  }

  if (!atCap) {
    for (const sk of data.skillsList) {
      if (hero.skills.includes(sk.id) || coveredSkills.has(sk.id)) continue;
      if ((Number(sk.tier) || 1) >= 3) continue;
      if (isUniqueTaken(data, state, sk.id)) continue;
      if (sk.draft_requires && !evaluateCondition(data, state, sk.draft_requires, evalCtx)) continue;
      const ov = (sk.tags || []).filter((t) => topId.includes(t)).length;
      const isCore = ov >= 1;
      const rar = Number(sk.tier) === 2 ? "Uncommon" : "Common";
      const ch = { kind: "new_skill", id: `skill_${sk.id}`, skillId: sk.id, rarity: rar, isOutcome: false, isCross: !isCore, weight: computeDraftWeight(data, hero, sk.tags || [], topId, rar, 1) };
      anyPool.push(ch);
      if (isCore) corePool.push(ch);
      if (ov >= 2) varBridgePool.push(ch);
      if (Number(sk.tier) === 1) wildPool.push(ch);
    }
  }

  const chosen = [], used = new Set();
  let outcomesPicked = 0;
  const pickFrom = (pool) => {
    const f = pool.filter((c) => !used.has(c.id));
    if (f.length === 0) return false;
    const p = pickWeighted(state.rng, f);
    if (!p) return false;
    used.add(p.id);
    if (p.isOutcome) outcomesPicked += 1;
    chosen.push(p);
    return true;
  };
  const makeFallback = () => {
    const list = data.fallbackSkillUpgrades;
    if (list.length === 0 || hero.skills.length === 0) return null;
    for (let i = 0; i < 24; i += 1) {
      const idx = (chosen.length + i) % list.length;
      const cid = `fb_${hero.level}_${idx}`;
      if (used.has(cid)) continue;
      const spec = list[idx];
      let targetSid = spec.match_tag ? findMatchingOwnedSkillId(data, hero, spec.match_tag) : "";
      if (!targetSid) targetSid = hero.skills[idx % hero.skills.length];
      used.add(cid);
      return { kind: "skill_upgrade", id: cid, skillId: targetSid, mod: spec, rarity: "Common" };
    }
    return null;
  };
  const resolvePool = (name, slotDef) => {
    if (name === "core_identity") return pickFrom(corePool);
    if (name === "variant_or_bridge") return pickFrom(varBridgePool);
    if (name === "outcome_or_core") {
      if (outcomesPicked < (Number(slotDef.max_outcome_per_draft) || 1) && pickFrom(outcomePool)) return true;
      return pickFrom(corePool);
    }
    if (name === "wildcard_pivot") {
      if (hero.skills.length >= (Number(slotDef.prefer_upgrade_if_skills_gte) || 5)) {
        if (pickFrom(upgradeOnly) || pickFrom(varBridgePool)) return true;
      }
      const off = wildPool.filter((w) => w.isCross);
      return (off.length > 0 && pickFrom(off)) || pickFrom(wildPool);
    }
    if (name === "any_eligible") return pickFrom(anyPool);
    if (name === "fallback_upgrade") {
      const fb = makeFallback();
      if (fb) { chosen.push(fb); return true; }
      return false;
    }
    return false;
  };

  for (const sdef of cfg.draft_slots || []) {
    if (chosen.length >= draftCount) break;
    if (!resolvePool(sdef.pool, sdef)) {
      for (const fb of sdef.fallback || []) if (resolvePool(fb, sdef)) break;
    }
  }
  while (chosen.length < draftCount && pickFrom(anyPool)) { /* fill */ }
  while (chosen.length < draftCount) {
    const fb = makeFallback();
    if (!fb) break;
    chosen.push(fb);
  }
  return chosen;
}

function applyLevelUpChoice(data, state, hero, choice) {
  if (!choice) return;
  if (choice.kind === "evolution") {
    const ev = choice.evo;
    hero.claimedEvolutions.push(ev.id);
    const g = ev.grants || {};
    if (g.hp_bonus > 0) { hero.maxHp += Number(g.hp_bonus); hero.hp = Math.min(hero.maxHp, hero.hp + Number(g.hp_bonus)); }
    if (g.move_bonus > 0) hero.moveRange += Number(g.move_bonus);
    if (g.unlock_variant) {
      const baseId = data.variantToBaseSkillId.get(g.unlock_variant);
      if (baseId && hero.skills.includes(baseId)) {
        hero.unlockedVariants[baseId] = g.unlock_variant;
        hero.activeVariants[baseId] = true;
      }
    }
    if (g.unlock_skill && !hero.skills.includes(g.unlock_skill)) {
      hero.skills.push(g.unlock_skill);
      hero.cooldowns[g.unlock_skill] = 0;
    }
    if (g.skill_modifier) {
      const targetSid = findMatchingOwnedSkillId(data, hero, g.skill_modifier.match_tag || "");
      if (targetSid) hero.skillModifiers.push({ ...g.skill_modifier, skill_id: targetSid });
    }
    triggerAchievement(data, state, "on_ability_evolved");
  } else if (choice.kind === "variant_upgrade") {
    hero.unlockedVariants[choice.baseSkillId] = choice.variantId;
    hero.activeVariants[choice.baseSkillId] = true;
    triggerAchievement(data, state, "on_ability_evolved");
  } else if (choice.kind === "new_skill") {
    if (!hero.skills.includes(choice.skillId)) {
      hero.skills.push(choice.skillId);
      hero.cooldowns[choice.skillId] = 0;
    }
  } else if (choice.kind === "skill_upgrade") {
    hero.skillModifiers.push({ ...choice.mod, skill_id: choice.skillId });
  }
}

function applyStatUpgrade(data, state, hero) {
  if (data.statUpgradesList.length === 0) return;
  const pick = data.statUpgradesList[Math.floor(state.rng() * data.statUpgradesList.length)];
  const g = pick.grants || {};
  if (g.hp_bonus > 0) { hero.maxHp += Number(g.hp_bonus); hero.hp = Math.min(hero.maxHp, hero.hp + Number(g.hp_bonus)); }
  if (g.move_bonus > 0) hero.moveRange += Number(g.move_bonus);
  if (g.power_bonus > 0) hero.powerBonus += Number(g.power_bonus);
  if (g.start_block_bonus > 0) hero.startBlockBonus += Number(g.start_block_bonus);
}

function awardPartyXp(data, state, amount) {
  state.heroes.forEach((hero) => {
    hero.xp += amount;
    let next = data.levelThresholds[hero.level];
    while (next !== undefined && hero.xp >= next) {
      hero.level += 1;
      hero.maxHp += data.levelUpHpBonus;
      if (hero.hp > 0) hero.hp = Math.min(hero.maxHp, hero.hp + data.levelUpHpBonus);
      state.levelUpQueue.push(hero.uid);
      next = data.levelThresholds[hero.level];
    }
  });
}

function processPendingLevelUps(data, state, draftTelemetry) {
  while (state.levelUpQueue.length > 0) {
    const uid = state.levelUpQueue.shift();
    const hero = state.heroes.find((h) => h.uid === uid);
    if (!hero) continue;
    const choices = generateLevelUpChoices(data, state, hero);
    if (draftTelemetry) {
      draftTelemetry.totalDrafts += 1;
      if (choices.length !== data.abilityDraftCount) draftTelemetry.shortDrafts += 1;
    }
    if (choices.length > 0) {
      // Slightly prefer new skills/variants in sim so all 37 skills get exercised reliably
      const ranked = [...choices].sort((a, b) => {
        const score = (c) => (c.kind === "evolution" && c.isOutcome ? 4 : c.kind === "evolution" ? 3 : c.kind === "variant_upgrade" ? 3 : c.kind === "new_skill" ? 2 : 1);
        return score(b) - score(a);
      });
      const pickIdx = state.rng() < 0.6 ? 0 : Math.floor(state.rng() * ranked.length);
      applyLevelUpChoice(data, state, hero, ranked[pickIdx]);
    }
    applyStatUpgrade(data, state, hero);
  }
}

// ==============================================================================
// EFFECT RESOLVER (multi-passive, actionCtx, depth/rate limits, statuses.json)
// ==============================================================================

function computeAttackDamage(data, source, target, effect) {
  let dmg = Number(effect.value) || 0;
  if (source?.team === "hero") dmg += Number(source.powerBonus) || 0;
  if (effect.bonus_if_target_has && target?.statuses) {
    const req = Array.isArray(effect.bonus_if_target_has) ? effect.bonus_if_target_has : [effect.bonus_if_target_has];
    if (req.some((k) => (target.statuses[k] || 0) > 0)) dmg *= Number(effect.bonus_multiplier) || 1;
  }
  if (effect.bonus_if_source_low_hp && source?.maxHp > 0) {
    if (source.hp / source.maxHp <= Number(effect.bonus_if_source_low_hp)) dmg *= Number(effect.bonus_multiplier) || 1.5;
  }
  if (source?.statuses) {
    for (const [k, v] of Object.entries(source.statuses)) {
      if (v > 0) dmg += Number(data.statusesById.get(k)?.outgoing_damage_bonus) || 0;
    }
  }
  if (target?.statuses) {
    for (const [k, v] of Object.entries(target.statuses)) {
      const m = Number(data.statusesById.get(k)?.incoming_damage_multiplier);
      if (v > 0 && m && m !== 1) dmg = Math.floor(dmg * m);
    }
  }
  const dmgType = effect.damage_type || "";
  if (dmgType && Array.isArray(target?.resistances) && target.resistances.includes(dmgType)) {
    const pierce = Math.max(0, Math.min(1, Number(effect.pierce_resist) || 0));
    if (pierce < 1) dmg = Math.floor(dmg * (0.75 + 0.25 * pierce));
  }
  return Math.max(0, Math.floor(dmg));
}

function getMinionBonusAtk(state, unitId = "skeleton") {
  let bonus = 0;
  for (const r of state.relics) {
    if (r.trigger === "passive_modifier" && r.modifier?.stat === "minion_attack") {
      const mu = r.modifier.unit || "";
      const isSk = unitId === "skeleton" || unitId === "skeletal_archer";
      if (!mu || mu === unitId || (mu === "skeleton" && isSk)) bonus += Number(r.modifier.flat_bonus) || 0;
    }
  }
  return bonus;
}

function findSummonOwnerHero(data, state) {
  for (const h of state.heroes) {
    if (h.hp <= 0) continue;
    if (heroHasSkillWithTag(data, h, "summon") || (h.passives || []).some((p) => (p.tags || []).includes("summon"))) {
      return h;
    }
  }
  return getLivingHeroes(state)[0] || null;
}

function triggerRelics(data, state, triggerName, context = {}, actionCtx = {}) {
  if (state.relics.length === 0) return;
  const parentDepth = Number(actionCtx.depth) || 0;
  if (parentDepth >= data.maxTriggerDepth) return;
  for (const relic of state.relics) {
    if (relic.trigger !== triggerName || !relic.effect || state.activeRelicLocks.has(relic.id)) continue;
    const evalCtx = { ...actionCtx, source: context.source || getLivingHeroes(state)[0], target: context.target || context.killer || context.unit || null, status: context.status || actionCtx.status || "" };
    if (!evaluateCondition(data, state, relic.condition, evalCtx)) continue;

    const savedT = state.lastEffectTarget, savedO = state.lastOverheal, savedK = state.lastTriggerKiller;
    state.activeRelicLocks.add(relic.id);
    try {
      const defTarget = context.target || context.killer || context.unit || null;
      state.lastEffectTarget = defTarget;
      state.lastTriggerKiller = context.killer || null;
      const src = { uid: `relic_${relic.id}`, name: relic.name, team: "relic", statuses: {}, x: evalCtx.source?.x || 0, y: evalCtx.source?.y || 0 };
      resolveEffect(data, state, src, defTarget, relic.effect, { source_type: "relic", tags: [...(relic.tags || [])], is_triggered: true, depth: parentDepth + 1 });
    } finally {
      state.activeRelicLocks.delete(relic.id);
      state.lastEffectTarget = savedT;
      state.lastOverheal = savedO;
      state.lastTriggerKiller = savedK;
    }
  }
}

function triggerHeroPassives(data, state, hero, triggerType, contextTarget, actionCtx = {}) {
  if (!hero || hero.hp <= 0) return;
  const parentDepth = Number(actionCtx.depth) || 0;
  if (parentDepth >= data.maxTriggerDepth) return;
  for (const passive of hero.passives || []) {
    if (!passive || passive.trigger !== triggerType || !passive.effect) continue;
    const pid = passive.id || passive.name || triggerType;
    const lockKey = `${hero.uid}:${pid}:${triggerType}`;
    if (state.activePassiveLocks.has(lockKey)) continue;
    const countKey = `${hero.uid}:${pid}`;
    if (passive.max_triggers_per_turn !== undefined && (state.turnTriggerCounts[countKey] || 0) >= Number(passive.max_triggers_per_turn)) continue;
    if (passive.max_triggers_per_combat !== undefined && (state.combatTriggerCounts[countKey] || 0) >= Number(passive.max_triggers_per_combat)) continue;

    const evalCtx = { ...actionCtx, hero, source: hero, target: contextTarget || hero, tags: actionCtx.tags || [] };
    if (!evaluateCondition(data, state, passive.condition, evalCtx)) continue;

    if (passive.max_triggers_per_turn !== undefined) state.turnTriggerCounts[countKey] = (state.turnTriggerCounts[countKey] || 0) + 1;
    if (passive.max_triggers_per_combat !== undefined) state.combatTriggerCounts[countKey] = (state.combatTriggerCounts[countKey] || 0) + 1;

    const savedT = state.lastEffectTarget, savedO = state.lastOverheal;
    state.activePassiveLocks.add(lockKey);
    try {
      state.lastEffectTarget = contextTarget || hero;
      resolveEffect(data, state, hero, contextTarget || hero, passive.effect, { source_type: "passive", tags: [...(passive.tags || [])], is_triggered: true, depth: parentDepth + 1 });
    } finally {
      state.activePassiveLocks.delete(lockKey);
      state.lastEffectTarget = savedT;
      state.lastOverheal = savedO;
    }
  }
}

function inflictRawDamage(data, state, source, target, rawDamage, opts = {}, actionCtx = {}) {
  if (!target || target.hp <= 0) return;
  let rem = Math.max(0, Math.floor(rawDamage));
  let absorbed = 0;
  if (!opts.bypassBlock && target.block > 0 && rem > 0) {
    absorbed = Math.min(target.block, rem);
    target.block -= absorbed;
    rem -= absorbed;
  }
  if (absorbed > 0 && target.team === "hero" && target.tracker) {
    target.tracker.milestones.damage_blocked += absorbed;
    checkMilestoneAchievements(data, state, target);
    checkHeroVariantMilestones(data, target);
  }
  const prev = target.hp;
  target.hp = Math.max(0, target.hp - rem);
  const dmgType = opts.damageType || "";
  if (prev > 0 && target.hp === 0) {
    target.block = 0;
    target.statuses = {};
    if (target.team === "enemy") {
      if (target.xpReward) awardPartyXp(data, state, target.xpReward);
      triggerAchievement(data, state, "on_first_kill");
      if (source?.team === "status") {
        triggerAchievement(data, state, "on_dot_kill");
      } else if (source?.team === "hero" && source.tracker) {
        source.tracker.milestones.kills += 1;
        if (dmgType && target.resistances.includes(dmgType)) {
          source.tracker.milestones.kill_resistant_enemy += 1;
          triggerAchievement(data, state, "on_kill_resistant");
        }
        checkMilestoneAchievements(data, state, source);
        checkHeroVariantMilestones(data, source);
      } else if (source?.team === "minion") {
        const owner = state.heroes.find((h) => h.uid === source.ownerUid);
        if (owner?.tracker) {
          owner.tracker.milestones.summon_kills += 1;
          checkMilestoneAchievements(data, state, owner);
          checkHeroVariantMilestones(data, owner);
        }
      }
    }
    if (state.suppressDeathTriggers) return;
    if (source?.team === "hero" && target.team === "enemy" && source.hp > 0) {
      triggerHeroPassives(data, state, source, "on_kill", target, actionCtx);
      triggerRelics(data, state, "on_kill", { killer: source, victim: target, target: source }, actionCtx);
    }
    state.heroes.forEach((h) => {
      if (h.hp > 0) triggerHeroPassives(data, state, h, "on_any_death", target, actionCtx);
    });
  } else if (target.hp > 0 && target.team === "enemy") {
    if (source?.team === "hero" && !actionCtx.is_triggered) {
      triggerHeroPassives(data, state, source, "on_damage_dealt", target, actionCtx);
    } else if (source?.team === "minion") {
      const owner = state.heroes.find((h) => h.uid === source.ownerUid);
      if (owner?.hp > 0) triggerHeroPassives(data, state, owner, "on_minion_damage", target, actionCtx);
    }
  }
}

function resolveEffect(data, state, source, target, effect, actionCtx = {}) {
  if (!effect || !effect.type) return;
  if (effect.target === "all_enemies") {
    getLivingEnemies(state).forEach((e) => resolveEffect(data, state, source, e, { ...effect, target: "explicit" }, actionCtx));
    return;
  }
  if (effect.target === "all_heroes") {
    getLivingHeroes(state).forEach((h) => resolveEffect(data, state, source, h, { ...effect, target: "explicit" }, actionCtx));
    return;
  }
  if (effect.target === "adjacent_enemies") {
    getLivingEnemies(state).forEach((e) => {
      if (manhattan(source.x, source.y, e.x, e.y) <= 1) {
        resolveEffect(data, state, source, e, { ...effect, target: "explicit" }, actionCtx);
      }
    });
    return;
  }

  let rt = target;
  const spec = effect.target;
  if (spec === "self") rt = source;
  else if (spec === "same_target") rt = state.lastEffectTarget || target;
  else if (spec === "killer") rt = state.lastTriggerKiller || target;
  else if (spec === "lowest_hp_ally") rt = findLowestHpAlly(state);
  else if (spec === "random_ally") {
    const liv = getLivingHeroes(state);
    rt = liv.length > 0 ? liv[Math.floor(state.rng() * liv.length)] : null;
  } else if (spec === "random_enemy") {
    const liv = getLivingEnemies(state);
    rt = liv.length > 0 ? liv[Math.floor(state.rng() * liv.length)] : null;
  } else if (spec === "front_hero") rt = chooseHeroTarget(state, "front_hero");
  else if (spec === "random_hero") rt = chooseHeroTarget(state, "random_hero");

  switch (effect.type) {
    case "damage": {
      if (!rt || rt.hp <= 0) return;
      state.lastEffectTarget = rt;
      inflictRawDamage(data, state, source, rt, computeAttackDamage(data, source, rt, effect), { bypassBlock: Boolean(effect.bypass_block), damageType: effect.damage_type || "" }, actionCtx);
      break;
    }
    case "block": {
      if (!rt || rt.hp <= 0) return;
      const raw = effect.value === "overheal" || effect.value === "overheal_amount" ? state.lastOverheal : Number(effect.value) || 0;
      const amt = Math.max(0, Math.floor(raw));
      if (amt <= 0) return;
      rt.block += amt;
      if (rt.team === "enemy" && state.phase === "ENEMY") rt.gainedBlockThisPhase = true;
      if (rt.team === "hero") {
        triggerHeroPassives(data, state, rt, "on_block_gained", rt, actionCtx);
        triggerRelics(data, state, "on_block_gained", { unit: rt, target: rt, value: amt }, actionCtx);
      }
      break;
    }
    case "heal": {
      if (!rt || rt.hp <= 0) return;
      let raw = Math.max(0, Math.floor(Number(effect.value) || 0));
      if (effect.low_hp_bonus && rt.maxHp > 0 && rt.hp / rt.maxHp <= 0.5) raw += Math.max(0, Math.floor(Number(effect.low_hp_bonus)));
      const miss = Math.max(0, rt.maxHp - rt.hp);
      const act = Math.min(raw, miss);
      const over = Math.max(0, raw - act);
      rt.hp += act;
      state.lastEffectTarget = rt;
      state.lastOverheal = over;
      if (source?.team === "hero") {
        if (!actionCtx.is_triggered) triggerHeroPassives(data, state, source, "on_heal_cast", rt, actionCtx);
        if (over > 0) {
          if (source.tracker) {
            source.tracker.milestones.overheal_converted += over;
            checkMilestoneAchievements(data, state, source);
            checkHeroVariantMilestones(data, source);
          }
          triggerHeroPassives(data, state, source, "on_overheal", rt, actionCtx);
        }
      }
      break;
    }
    case "apply_status": {
      if (!rt || rt.hp <= 0) return;
      const st = effect.status;
      const val = Math.max(0, Math.floor(Number(effect.value) || 0));
      if (!st || val <= 0) return;
      rt.statuses[st] = (rt.statuses[st] || 0) + val;
      state.lastEffectTarget = rt;
      if (source?.team === "hero") {
        const sCtx = { ...actionCtx, status: st };
        triggerHeroPassives(data, state, source, "on_status_applied", rt, sCtx);
        triggerRelics(data, state, "on_status_applied", { source, target: rt, status: st, value: val }, sCtx);
      }
      break;
    }
    case "detonate_status": {
      if (!rt || rt.hp <= 0) return;
      const st = effect.status;
      const stacks = rt.statuses[st] || 0;
      if (stacks <= 0) return;
      delete rt.statuses[st];
      const dmgType = data.statusesById.get(st)?.damage_type || "";
      if (st === "burn" && source?.team === "hero" && source.tracker) {
        source.tracker.milestones.burn_detonated += stacks;
        checkHeroVariantMilestones(data, source);
      }
      triggerAchievement(data, state, "on_detonate");
      const dmg = computeAttackDamage(data, null, rt, { value: stacks * (Number(effect.damage_per_stack) || 0), damage_type: dmgType, pierce_resist: Number(effect.pierce_resist) || 0 });
      inflictRawDamage(data, state, source, rt, dmg, { bypassBlock: false, damageType: dmgType }, actionCtx);
      break;
    }
    case "displace": {
      if (!rt || rt.hp <= 0 || !source) return;
      const dist = Math.max(1, Math.floor(Number(effect.distance) || 1));
      const rawDx = rt.x - source.x, rawDy = rt.y - source.y;
      let sx = 0, sy = 0;
      if (Math.abs(rawDx) >= Math.abs(rawDy)) sx = rawDx >= 0 ? 1 : -1;
      else sy = rawDy >= 0 ? 1 : -1;
      if (effect.mode === "pull") { sx = -sx; sy = -sy; }
      let collided = false;
      for (let i = 0; i < dist; i += 1) {
        const nx = rt.x + sx, ny = rt.y + sy;
        if (!isWalkable(data, nx, ny) || isOccupied(state, nx, ny, rt.uid)) { collided = true; break; }
        rt.x = nx; rt.y = ny;
      }
      if (collided && (Number(effect.collision_damage) || 0) > 0) {
        inflictRawDamage(data, state, source, rt, Number(effect.collision_damage), { bypassBlock: false, damageType: "physical" }, actionCtx);
      }
      break;
    }
    case "summon": {
      const maxCount = Number(effect.max_count) || 5;
      if (state.minions.length >= maxCount) return;
      const owner = source?.team === "hero" ? source : findSummonOwnerHero(data, state);
      const spot = (effect.spawn_tile && isWalkable(data, effect.spawn_tile.x, effect.spawn_tile.y) && !isOccupied(state, effect.spawn_tile.x, effect.spawn_tile.y))
        ? { x: effect.spawn_tile.x, y: effect.spawn_tile.y }
        : (owner ? findNearestFreeTile(data, state, owner.x, owner.y) : { x: 8, y: 3 });
      state.minions.push({
        uid: `m_${++state.minionSeq}`,
        team: "minion",
        unitId: effect.unit || "skeleton",
        attack: Number(effect.attack) || 4,
        attackRange: Number(effect.attack_range) || 1,
        aiBehavior: effect.ai_behavior || "rush_nearest",
        ownerUid: owner?.uid || null,
        x: spot.x,
        y: spot.y
      });
      triggerAchievement(data, state, "on_summon");
      if (owner?.hp > 0) triggerHeroPassives(data, state, owner, "on_summon", owner, actionCtx);
      break;
    }
    case "sacrifice_minion": {
      const cnt = Math.max(1, Number(effect.value ?? effect.count) || 1);
      let sacrificed = 0;
      state.suppressDeathTriggers = true;
      try {
        if (effect.sacrifice_uid) {
          const idx = state.minions.findIndex((m) => m.uid === effect.sacrifice_uid);
          if (idx >= 0) { state.minions.splice(idx, 1); sacrificed += 1; }
        } else {
          for (let i = 0; i < cnt && state.minions.length > 0; i += 1) { state.minions.pop(); sacrificed += 1; }
        }
      } finally { state.suppressDeathTriggers = false; }
      if (sacrificed > 0 && source?.team === "hero") {
        triggerHeroPassives(data, state, source, "on_minion_sacrificed", source, actionCtx);
      }
      break;
    }
    case "command_minion": {
      if (!rt || rt.hp <= 0) return;
      const minion = state.minions.find((m) => m.uid === effect.minion_uid) || state.minions[0];
      if (!minion) return;
      const bonusMove = Math.max(0, Math.floor(Number(effect.bonus_move) || 2));
      const atkR = Math.max(1, Number(minion.attackRange) || 1);
      if (manhattan(minion.x, minion.y, rt.x, rt.y) > atkR && bonusMove > 0) {
        const path = findShortestPath(data, state, minion.x, minion.y, rt.x, rt.y, minion.uid, true, "minion");
        if (path && path.length > 1) {
          let steps = Math.min(bonusMove, path.length - 1);
          while (steps > 0 && isOccupied(state, path[steps - 1].x, path[steps - 1].y, minion.uid)) steps -= 1;
          if (steps > 0) { minion.x = path[steps - 1].x; minion.y = path[steps - 1].y; }
        }
      }
      const effAtk = (minion.attack || 4) + getMinionBonusAtk(state, minion.unitId) + (Number(effect.bonus_damage) || 0);
      const dmg = computeAttackDamage(data, source, rt, { type: "damage", damage_type: effect.damage_type || "necrotic", value: effAtk });
      state.lastEffectTarget = rt;
      inflictRawDamage(data, state, minion, rt, dmg, { bypassBlock: false, damageType: effect.damage_type || "necrotic" }, actionCtx);
      break;
    }
    case "gain_ap": {
      state.ap += Math.max(0, Math.floor(Number(effect.value) || 0));
      break;
    }
    default: break;
  }
}

// ==============================================================================
// GENERIC AI SCORING & EXECUTION (zero hardcoded classId / skill.id checks)
// ==============================================================================

function getSkillSummonMaxCount(skill) {
  for (const eff of skill.effects || []) if (eff.type === "summon" && eff.max_count) return Number(eff.max_count);
  return 5;
}

function getValidTargets(data, state, hero, skill) {
  const rng = Number(skill.range) || 0;
  if (skill.target === "self" || skill.target === "all_enemies" || skill.target === "all_heroes") {
    return [{ x: hero.x, y: hero.y, unit: hero }];
  }
  if (skill.target === "empty_tile") {
    const tiles = [], maxR = Math.max(1, rng);
    for (let dy = -maxR; dy <= maxR; dy += 1) {
      for (let dx = -maxR; dx <= maxR; dx += 1) {
        if (Math.abs(dx) + Math.abs(dy) > maxR || (dx === 0 && dy === 0)) continue;
        const tx = hero.x + dx, ty = hero.y + dy;
        if (isWalkable(data, tx, ty) && !isOccupied(state, tx, ty)) tiles.push({ x: tx, y: ty, unit: null });
      }
    }
    return tiles;
  }
  if (skill.target === "single_minion") {
    return state.minions.filter((m) => rng === 0 || manhattan(hero.x, hero.y, m.x, m.y) <= rng).map((m) => ({ x: m.x, y: m.y, unit: m, minion: m }));
  }
  if (skill.target === "minion_command") {
    const enemies = getLivingEnemies(state), pairs = [];
    for (const m of state.minions) {
      if (rng > 0 && manhattan(hero.x, hero.y, m.x, m.y) > rng) continue;
      const effR = Math.max(1, Number(m.attackRange) || 1) + 2;
      for (const e of enemies) if (manhattan(m.x, m.y, e.x, e.y) <= effR) pairs.push({ x: e.x, y: e.y, unit: e, minion: m });
    }
    return pairs;
  }
  if (skill.target === "single_enemy") return getLivingEnemies(state).filter((e) => rng === 0 || manhattan(hero.x, hero.y, e.x, e.y) <= rng).map((e) => ({ x: e.x, y: e.y, unit: e }));
  if (skill.target === "single_ally") return getLivingHeroes(state).filter((a) => rng === 0 || manhattan(hero.x, hero.y, a.x, a.y) <= rng).map((a) => ({ x: a.x, y: a.y, unit: a }));
  if (skill.target === "tile_aoe") {
    const enemies = getLivingEnemies(state), rad = Number(skill.aoe_radius) || 1, tiles = [], seen = new Set();
    for (const e of enemies) {
      for (let dy = -rad; dy <= rad; dy += 1) {
        for (let dx = -rad; dx <= rad; dx += 1) {
          const tx = e.x + dx, ty = e.y + dy, k = `${tx},${ty}`;
          if (!seen.has(k) && manhattan(hero.x, hero.y, tx, ty) <= rng) { seen.add(k); tiles.push({ x: tx, y: ty, unit: null }); }
        }
      }
    }
    return tiles;
  }
  return [];
}

function isSkillAvailable(data, state, hero, skill) {
  if (!hero || hero.hp <= 0 || !skill) return false;
  if ((hero.cooldowns[skill.baseId || skill.id] || 0) > 0) return false;
  if ((skill.requires_minions || 0) > state.minions.length) return false;
  if (state.ap < skill.ap_cost) return false;
  if (skill.target === "empty_tile" && state.minions.length >= getSkillSummonMaxCount(skill)) return false;
  return getValidTargets(data, state, hero, skill).length > 0;
}

function heroHasPassiveTrigger(hero, trigger) {
  return (hero.passives || []).some((p) => p.trigger === trigger);
}

function scoreStatusEffect(data, eff, target) {
  const st = eff.status;
  if (!st) return 0;
  const val = Number(eff.value) || 1;
  const sdef = data.statusesById.get(st);
  if (sdef?.tick_phase === "upkeep") {
    const existing = Number(target?.statuses?.[st]) || 0;
    const expectedDot = ((val * (val + 1)) / 2 + val * existing) * (Number(sdef.damage_per_stack) || 1);
    const bypassBonus = sdef.bypass_block && (Number(target?.block) || 0) > 0 ? 2 : 0;
    return expectedDot * 1.35 + bypassBonus;
  }
  if (st === "vulnerable") return 7;
  return val * 2.8;
}

function scoreTarget(data, state, hero, skill, t) {
  const enemies = getLivingEnemies(state);
  const heroes = getLivingHeroes(state);
  const hasOverheal = heroHasPassiveTrigger(hero, "on_overheal");
  const hasKillAp = (hero.passives || []).some((p) => p.trigger === "on_kill" && p.effect?.type === "gain_ap");

  if (skill.target === "empty_tile") {
    const nearD = enemies.length > 0 ? Math.min(...enemies.map((e) => manhattan(t.x, t.y, e.x, e.y))) : 3;
    const base = state.minions.length === 0 ? 32 : state.minions.length === 1 ? 22 : state.minions.length === 2 ? 15 : 9;
    return base - nearD * 1.2;
  }
  if (skill.target === "single_minion") {
    const m = t.minion, rad = Number(skill.aoe_radius) || 2;
    const hit = enemies.filter((e) => chebyshev(e.x, e.y, m.x, m.y) <= rad);
    if (hit.length === 0) return -100;
    let val = 0;
    for (const e of hit) {
      let dmg = 0;
      for (const eff of skill.effects) if (eff.type === "damage") dmg += computeAttackDamage(data, hero, e, eff);
      val += dmg * 1.65 + (Math.max(0, dmg - e.block) >= e.hp ? 24 : 0);
    }
    if (state.minions.length <= 1 && hit.length < 2) val -= 6;
    return val / Math.max(1, skill.ap_cost * 0.85);
  }
  if (skill.target === "minion_command") {
    const m = t.minion, e = t.unit;
    const cmdEff = skill.effects.find((ef) => ef.type === "command_minion") || {};
    const effAtk = (m.attack || 4) + getMinionBonusAtk(state, m.unitId) + (Number(cmdEff.bonus_damage) || 0);
    const dmg = computeAttackDamage(data, hero, e, { type: "damage", damage_type: cmdEff.damage_type || "necrotic", value: effAtk });
    return (dmg * 1.85 + (Math.max(0, dmg - e.block) >= e.hp ? 24 : 0) + (1 - e.hp / e.maxHp) * 6 + 3) / Math.max(1, skill.ap_cost);
  }
  if (skill.target === "self") {
    let val = 0;
    for (const eff of skill.effects) {
      if (eff.type === "gain_ap") val += 28 * eff.value;
      else if (eff.type === "block") {
        const threats = enemies.filter((e) => e.telegraphedIntent?.intentType !== "defend").length;
        val += threats > 0 ? 16 + threats * 4 : 4;
      } else if (eff.type === "apply_status" && eff.status === "taunt" && (hero.statuses.taunt || 0) === 0) val += 14;
      else if (eff.type === "apply_status" && eff.status === "bless") val += 8 * eff.value;
      else if (eff.type === "apply_status" && eff.status === "vulnerable") val -= 6 * eff.value;
      else if (eff.type === "summon") val += state.minions.length < (Number(eff.max_count) || 5) ? 20 : 0;
    }
    return skill.ap_cost === 0 ? Math.max(18, val) : Math.max(4, val);
  }
  if (skill.target === "all_heroes") {
    let total = 0;
    for (const eff of skill.effects) {
      if (eff.type === "heal") heroes.forEach((h) => { const miss = h.maxHp - h.hp; total += miss * 2.0 + (hasOverheal ? Math.max(0, eff.value - miss) * 1.0 : 0); });
      else if (eff.type === "block") total += heroes.length * eff.value * 1.1;
      else if (eff.type === "summon") total += state.minions.length < (Number(eff.max_count) || 5) ? 14 : 0;
      else if (eff.type === "apply_status" && eff.status === "bless") total += heroes.length * 4;
    }
    return total / Math.max(1, skill.ap_cost * 0.9);
  }
  if (skill.target === "single_ally") {
    const a = t.unit, miss = a.maxHp - a.hp;
    const healEff = skill.effects.find((e) => e.type === "heal");
    const blockEff = skill.effects.find((e) => e.type === "block");
    const hv = Number(healEff?.value) || 0;
    const bv = Number(blockEff?.value) || 0;
    const lowU = a.hp / a.maxHp < 0.5 ? 24 : 0;
    const over = hasOverheal ? Math.max(0, hv - miss) * 1.05 : 0;
    const hasBless = skill.effects.some((e) => e.type === "apply_status" && e.status === "bless");
    return Math.min(miss, hv) * 2.2 + bv * 1.4 + lowU + over + (hasBless && (a.statuses.bless || 0) === 0 ? 9 : 2);
  }
  if (skill.target === "all_enemies" || skill.target === "tile_aoe") {
    const rad = Number(skill.aoe_radius) || 1;
    const hit = skill.target === "all_enemies" ? enemies : enemies.filter((e) => chebyshev(e.x, e.y, t.x, t.y) <= rad);
    if (hit.length === 0) return -100;
    let val = 0;
    for (const e of hit) {
      let dmg = 0;
      for (const eff of skill.effects) {
        if (eff.type === "damage") dmg += computeAttackDamage(data, hero, e, eff);
        else if (eff.type === "detonate_status") dmg += (e.statuses[eff.status] || 0) * (eff.damage_per_stack || 0);
        else if (eff.type === "apply_status") val += scoreStatusEffect(data, eff, e);
      }
      val += dmg * 1.65 + (Math.max(0, dmg - e.block) >= e.hp ? 24 : 0);
    }
    if (skill.effects.some((eff) => eff.type === "heal" && eff.target === "self")) val += 7;
    const detEff = skill.effects.find((ef) => ef.type === "detonate_status");
    if (detEff) {
      const totalSt = hit.reduce((s, e) => s + (e.statuses[detEff.status] || 0), 0);
      if (totalSt === 0 && hit.length < 2) val -= 14;
    }
    return val / Math.max(1, skill.ap_cost * 0.85);
  }
  if (skill.target === "single_enemy") {
    const e = t.unit;
    let dmg = 0, extra = 0;
    for (const eff of skill.effects) {
      if (eff.type === "damage") dmg += computeAttackDamage(data, hero, e, eff);
      else if (eff.type === "detonate_status") dmg += (e.statuses[eff.status] || 0) * (eff.damage_per_stack || 0);
      else if (eff.type === "displace") extra += 4.5;
      else if (eff.type === "block" && eff.target === "self") extra += eff.value * 1.2;
      else if (eff.type === "apply_status" && eff.target !== "self") extra += scoreStatusEffect(data, eff, e);
      else if (eff.type === "apply_status" && eff.target === "self") extra += eff.status === "bless" ? 5 : (eff.status === "vulnerable" ? -4 : 0);
    }
    const net = Math.max(0, dmg - (skill.effects.some((ef) => ef.bypass_block) ? 0 : e.block));
    const kill = net >= e.hp ? 25 + (hasKillAp ? 12 : 0) : 0;
    return (dmg * 1.85 + extra + kill + (1 - e.hp / e.maxHp) * 6) / Math.max(1, skill.ap_cost);
  }
  return 0;
}

function executeSkill(data, state, hero, skill, t) {
  state.ap -= skill.ap_cost;
  const baseId = skill.baseId || skill.id;
  if (skill.cooldown > 0) hero.cooldowns[baseId] = skill.cooldown;
  recordSkillTags(hero, skill);
  const ctx = { source_type: "skill", skill_id: baseId, tags: [...(skill.tags || [])], damage_type: skill.damage_type || "", is_triggered: false, depth: 0 };

  if (skill.target === "empty_tile") {
    skill.effects.forEach((eff) => resolveEffect(data, state, hero, hero, { ...eff, spawn_tile: { x: t.x, y: t.y } }, ctx));
  } else if (skill.target === "single_minion") {
    const m = t.minion, rad = Number(skill.aoe_radius) || 2;
    const hit = getLivingEnemies(state).filter((e) => chebyshev(e.x, e.y, m.x, m.y) <= rad);
    skill.effects.forEach((eff) => {
      if (eff.type === "sacrifice_minion") resolveEffect(data, state, hero, hero, { ...eff, sacrifice_uid: m.uid }, ctx);
      else if (eff.type === "summon" || eff.type === "gain_ap" || eff.target === "self") resolveEffect(data, state, hero, hero, eff, ctx);
      else hit.forEach((e) => { if (e.hp > 0) { state.lastEffectTarget = e; resolveEffect(data, state, hero, e, eff, ctx); } });
    });
  } else if (skill.target === "minion_command") {
    skill.effects.forEach((eff) => resolveEffect(data, state, hero, t.unit, { ...eff, minion_uid: t.minion.uid }, ctx));
  } else if (skill.target === "tile_aoe" || skill.target === "all_enemies") {
    const rad = Number(skill.aoe_radius) || 1;
    const hit = skill.target === "all_enemies" ? getLivingEnemies(state) : getLivingEnemies(state).filter((e) => chebyshev(e.x, e.y, t.x, t.y) <= rad);
    skill.effects.forEach((eff) => {
      if (eff.type === "sacrifice_minion" || eff.type === "summon" || eff.type === "gain_ap" || eff.target === "self") resolveEffect(data, state, hero, hero, eff, ctx);
      else hit.forEach((e) => { if (e.hp > 0) { state.lastEffectTarget = e; resolveEffect(data, state, hero, e, eff, ctx); } });
    });
  } else if (skill.target === "all_heroes") {
    const hit = getLivingHeroes(state);
    skill.effects.forEach((eff) => {
      if (eff.type === "sacrifice_minion" || eff.type === "summon" || eff.type === "gain_ap" || eff.target === "self") resolveEffect(data, state, hero, hero, eff, ctx);
      else hit.forEach((a) => { if (a.hp > 0) { state.lastEffectTarget = a; resolveEffect(data, state, hero, a, eff, ctx); } });
    });
  } else {
    const pt = t.unit || hero;
    skill.effects.forEach((eff) => { state.lastEffectTarget = pt; resolveEffect(data, state, hero, pt, eff, ctx); });
  }
}

function playPlayerTurn(data, state, skillStats) {
  state.phase = "PLAYER";
  const enemies = getLivingEnemies(state);
  if (enemies.length === 0) return;

  for (const hero of getLivingHeroes(state)) {
    if (hero.freeMoveUsed) continue;
    const hasAttack = hero.skills.some((sid) => {
      const sk = getEffectiveSkill(data, hero, sid);
      return sk && !["self", "single_ally", "all_heroes", "empty_tile"].includes(sk.target) && isSkillAvailable(data, state, hero, sk);
    });
    if (hasAttack) continue;
    const reachable = getReachableTiles(data, state, hero, hero.moveRange);
    if (reachable.size === 0) continue;
    let bestTile = null;
    const ox = hero.x, oy = hero.y;
    for (const tile of reachable.values()) {
      hero.x = tile.x; hero.y = tile.y;
      let unlocks = 0;
      for (const sid of hero.skills) {
        const sk = getEffectiveSkill(data, hero, sid);
        if (sk && !["self", "single_ally", "all_heroes", "empty_tile"].includes(sk.target) && isSkillAvailable(data, state, hero, sk)) unlocks += 1;
      }
      const nearD = Math.min(...enemies.map((e) => manhattan(tile.x, tile.y, e.x, e.y)));
      const score = unlocks * 20 - nearD * 3;
      if (!bestTile || score > bestTile.score) bestTile = { ...tile, score };
    }
    hero.x = ox; hero.y = oy;
    if (bestTile) { hero.x = bestTile.x; hero.y = bestTile.y; hero.freeMoveUsed = true; }
  }

  const availThisTurn = new Set(), castThisTurn = new Set();
  for (let safety = 0; safety < 24 && getLivingEnemies(state).length > 0 && getLivingHeroes(state).length > 0; safety += 1) {
    let best = null;
    for (const hero of getLivingHeroes(state)) {
      for (const sid of hero.skills) {
        const sk = getEffectiveSkill(data, hero, sid);
        if (!isSkillAvailable(data, state, hero, sk)) continue;
        if (skillStats) availThisTurn.add(sid);
        const targets = getValidTargets(data, state, hero, sk);
        for (const t of targets) {
          const sc = scoreTarget(data, state, hero, sk, t) + state.rng() * 5.0;
          if (!best || sc > best.score) best = { hero, sk, sid, t, score: sc };
        }
      }
    }
    if (!best || best.score <= 2 || (state.ap <= 0 && best.sk.ap_cost > 0)) break;
    if (skillStats) castThisTurn.add(best.sid);
    executeSkill(data, state, best.hero, best.sk, best.t);
  }
  if (skillStats) {
    availThisTurn.forEach((sid) => {
      skillStats[sid].availableTurns += 1;
      if (castThisTurn.has(sid)) skillStats[sid].castTurns += 1;
    });
  }
}

function choosePostRoomReward(data, state) {
  const avgR = state.heroes.reduce((s, h) => s + h.hp / h.maxHp, 0) / state.heroes.length;
  const lowR = Math.min(...state.heroes.map((h) => h.hp / h.maxHp));
  if (avgR < 0.65 || lowR < 0.45) {
    state.heroes.forEach((h) => { h.hp = Math.min(h.maxHp, h.hp + Math.round(h.maxHp * data.campfireHealRatio)); });
    return;
  }
  const pool = data.relicsList.filter((r) => !state.relics.some((o) => o.id === r.id));
  if (pool.length === 0) return;
  state.relics.push(pool[Math.floor(state.rng() * pool.length)]);
}

function simulateRun(data, partySpecs, rng, skillStats, draftTelemetry) {
  const heroes = partySpecs.map((spec, idx) => instantiateHero(data, spec, idx));
  const state = {
    heroes,
    minions: [],
    enemies: [],
    relics: [],
    levelUpQueue: [],
    unlockedAchievements: new Set(),
    ap: 4,
    baseAp: 4,
    phase: "UPKEEP",
    turn: 1,
    minionSeq: 0,
    lastEffectTarget: null,
    lastOverheal: 0,
    lastTriggerKiller: null,
    activePassiveLocks: new Set(),
    activeRelicLocks: new Set(),
    turnTriggerCounts: {},
    combatTriggerCounts: {},
    suppressDeathTriggers: false,
    rng
  };

  const roomResults = [];
  const encounters = data.floor.encounters;

  for (let rIdx = 0; rIdx < encounters.length; rIdx += 1) {
    const enc = encounters[rIdx];
    state.turn = 1;
    state.ap = 4;
    state.activePassiveLocks.clear();
    state.activeRelicLocks.clear();
    state.turnTriggerCounts = {};
    state.combatTriggerCounts = {};
    const startHp = {};

    state.heroes.forEach((h, i) => {
      h.block = 0; h.statuses = {};
      startHp[h.uid] = h.hp;
      Object.keys(h.cooldowns).forEach((s) => (h.cooldowns[s] = 0));
      const spot = enc.trigger_tiles[i] || enc.trigger_tiles[0];
      h.x = spot.x; h.y = spot.y;
    });
    state.minions.forEach((m) => {
      const owner = state.heroes.find((h) => h.uid === m.ownerUid) || state.heroes[0];
      const spot = findNearestFreeTile(data, state, owner.x, owner.y, m.uid, enc.bounds);
      m.x = spot.x; m.y = spot.y;
    });
    state.enemies = enc.spawns.map((sp, i) => {
      const tpl = data.enemiesById.get(sp.enemy_id);
      return {
        uid: `enemy_${i}`, team: "enemy", enemyId: tpl.id, name: tpl.name,
        isBoss: Boolean(tpl.is_boss), hp: tpl.max_hp, maxHp: tpl.max_hp,
        xpReward: Number(tpl.xp_reward) || 20, moveRange: Number(tpl.move_range) || 3,
        resistances: Array.isArray(tpl.resistances) ? [...tpl.resistances] : [],
        x: sp.x, y: sp.y, block: 0, gainedBlockThisPhase: false, statuses: {},
        intentPattern: tpl.intent_pattern, intentIndex: 0, telegraphedIntent: null
      };
    });
    triggerAchievement(data, state, "on_combat_engaged");

    let wonRoom = false, turns = 0;
    while (turns < 35) {
      turns = state.turn;
      state.phase = "UPKEEP";
      state.ap = state.baseAp;
      state.turnTriggerCounts = {};
      state.heroes.forEach((h) => (h.freeMoveUsed = false));

      for (const u of [...state.heroes, ...state.enemies]) {
        if (u.hp <= 0) continue;
        for (const sdef of data.statusesList) {
          if (sdef.tick_phase !== "upkeep" || u.hp <= 0) continue;
          const st = u.statuses[sdef.id] || 0;
          if (st <= 0) continue;
          if (sdef.decay_phase === "upkeep") {
            u.statuses[sdef.id] = st - (Number(sdef.decay_per_tick) || 1);
            if (u.statuses[sdef.id] <= 0) delete u.statuses[sdef.id];
          }
          inflictRawDamage(data, state, { name: sdef.label, team: "status" }, u, st * (Number(sdef.damage_per_stack) || 1), { bypassBlock: Boolean(sdef.bypass_block), damageType: sdef.damage_type || "" }, { source_type: "status", tags: [...(sdef.tags || [])], is_triggered: true, depth: 0 });
        }
      }
      if (getLivingEnemies(state).length === 0) { wonRoom = true; break; }
      if (getLivingHeroes(state).length === 0) { wonRoom = false; break; }

      if (state.turn === 1) {
        for (const h of getLivingHeroes(state)) {
          if (h.startBlockBonus > 0) h.block += h.startBlockBonus;
          triggerHeroPassives(data, state, h, "on_combat_start", h, { source_type: "phase", tags: [], is_triggered: true, depth: 0 });
        }
        triggerRelics(data, state, "on_combat_start");
        if (getLivingEnemies(state).length === 0) { wonRoom = true; break; }
      }
      for (const h of getLivingHeroes(state)) {
        triggerHeroPassives(data, state, h, "on_turn_start", h, { source_type: "phase", tags: [], is_triggered: true, depth: 0 });
      }
      triggerRelics(data, state, "on_turn_start");
      if (getLivingEnemies(state).length === 0) { wonRoom = true; break; }

      state.enemies.forEach((e) => {
        if (e.hp <= 0) return;
        const step = e.intentPattern[e.intentIndex % e.intentPattern.length];
        const p = step.effects[0];
        let previewUid = null;
        if (p && (p.target === "front_hero" || p.target === "random_hero")) previewUid = chooseHeroTarget(state, p.target)?.uid || null;
        e.telegraphedIntent = { name: step.name, intentType: step.intent_type || "attack", range: step.range !== undefined ? Number(step.range) : 1, tags: step.tags || [], effects: step.effects, previewHeroUid: previewUid };
      });

      playPlayerTurn(data, state, skillStats);
      if (getLivingEnemies(state).length === 0) { wonRoom = true; break; }
      if (getLivingHeroes(state).length === 0) { wonRoom = false; break; }

      state.phase = "MINION";
      for (const m of [...state.minions]) {
        const livE = getLivingEnemies(state);
        if (livE.length === 0) break;
        livE.sort((a, b) => manhattan(m.x, m.y, a.x, a.y) - manhattan(m.x, m.y, b.x, b.y));
        const tgt = livE[0];
        const atkR = Number(m.attackRange) || 1;
        let dist = manhattan(m.x, m.y, tgt.x, tgt.y);
        if (m.aiBehavior === "kite_and_shoot" && dist <= 1) {
          const dirs = [[1, 0], [-1, 0], [0, 1], [0, -1]];
          for (const [dx, dy] of dirs) {
            const nx = m.x + dx, ny = m.y + dy;
            if (isWalkable(data, nx, ny) && !isOccupied(state, nx, ny, m.uid)) {
              const nd = manhattan(nx, ny, tgt.x, tgt.y);
              if (nd > dist && nd <= atkR) { m.x = nx; m.y = ny; dist = nd; break; }
            }
          }
        } else if (dist > atkR) {
          const p = findShortestPath(data, state, m.x, m.y, tgt.x, tgt.y, m.uid, true, "minion");
          if (p && p.length > 1) {
            let steps = Math.min(4, Math.max(1, dist - atkR), p.length - 1);
            while (steps > 0 && isOccupied(state, p[steps - 1].x, p[steps - 1].y, m.uid)) steps -= 1;
            if (steps > 0) { m.x = p[steps - 1].x; m.y = p[steps - 1].y; dist = manhattan(m.x, m.y, tgt.x, tgt.y); }
          }
        }
        if (dist <= Math.max(2, atkR)) {
          resolveEffect(data, state, m, tgt, { type: "damage", damage_type: "necrotic", value: (m.attack || 4) + getMinionBonusAtk(state, m.unitId) }, { source_type: "minion", tags: ["melee", "necrotic", "pet_synergy"], is_triggered: false, depth: 0 });
        }
        if (getLivingEnemies(state).length === 0) break;
      }
      if (getLivingEnemies(state).length === 0) { wonRoom = true; break; }

      state.phase = "ENEMY";
      state.enemies.forEach((e) => { e.block = 0; e.gainedBlockThisPhase = false; });
      for (const e of state.enemies) {
        if (e.hp <= 0 || getLivingHeroes(state).length === 0) continue;
        const intent = e.telegraphedIntent;
        const p = intent.effects[0];
        const isSingle = p && (p.target === "front_hero" || p.target === "random_hero");
        const isAll = p && p.target === "all_heroes";
        let chosen = null;
        if (isSingle) chosen = chooseHeroTarget(state, p.target, intent.previewHeroUid);
        else if (isAll) {
          const liv = getLivingHeroes(state);
          liv.sort((a, b) => manhattan(e.x, e.y, a.x, a.y) - manhattan(e.x, e.y, b.x, b.y));
          chosen = liv[0] || null;
        }
        const reqR = intent.range || 0;
        if (chosen && reqR > 0 && reqR < 50 && manhattan(e.x, e.y, chosen.x, chosen.y) > reqR) {
          const path = findShortestPath(data, state, e.x, e.y, chosen.x, chosen.y, e.uid, true, "enemy");
          if (path && path.length > 1) {
            let steps = Math.min(e.moveRange || 3, path.length - 1);
            while (steps > 0 && isOccupied(state, path[steps - 1].x, path[steps - 1].y, e.uid)) steps -= 1;
            if (steps > 0) { e.x = path[steps - 1].x; e.y = path[steps - 1].y; }
          }
        }
        if (!chosen || reqR === 0 || reqR >= 50 || isAll || manhattan(e.x, e.y, chosen.x, chosen.y) <= reqR) {
          state.lastEffectTarget = null;
          const eCtx = { source_type: "enemy_intent", tags: [...(intent.tags || [])], is_triggered: false, depth: 0 };
          intent.effects.forEach((eff) => {
            if (eff.target === "front_hero" || eff.target === "random_hero") {
              const th = chooseHeroTarget(state, eff.target, chosen?.uid || intent.previewHeroUid);
              if (th) resolveEffect(data, state, e, th, { ...eff, target: "explicit" }, eCtx);
            } else resolveEffect(data, state, e, e, eff, eCtx);
          });
        }
        e.intentIndex = (e.intentIndex + 1) % e.intentPattern.length;
        if (getLivingEnemies(state).length === 0 || getLivingHeroes(state).length === 0) break;
      }
      if (getLivingEnemies(state).length === 0) { wonRoom = true; break; }
      if (getLivingHeroes(state).length === 0) { wonRoom = false; break; }

      state.heroes.forEach((h) => (h.block = 0));
      state.enemies.forEach((e) => { if (!e.gainedBlockThisPhase) e.block = 0; e.gainedBlockThisPhase = false; });
      state.heroes.forEach((h) => { if (h.hp > 0) Object.keys(h.cooldowns).forEach((s) => { if (h.cooldowns[s] > 0) h.cooldowns[s] -= 1; }); });
      [...state.heroes, ...state.enemies].forEach((u) => {
        if (u.hp <= 0) return;
        for (const sdef of data.statusesList) {
          if (sdef.decay_phase !== "end_of_round") continue;
          if ((u.statuses[sdef.id] || 0) > 0) {
            u.statuses[sdef.id] -= Number(sdef.decay_per_tick) || 1;
            if (u.statuses[sdef.id] <= 0) delete u.statuses[sdef.id];
          }
        }
      });
      state.turn += 1;
    }

    roomResults.push({ roomIdx: rIdx, won: wonRoom, turns });
    if (!wonRoom) return { wonRun: false, roomResults };

    // Outcome achievements before revive
    let lowSurv = false, flawless = true;
    for (const h of state.heroes) {
      if (h.hp > 0 && h.hp / h.maxHp <= 0.25) lowSurv = true;
      if (h.hp < (startHp[h.uid] ?? h.maxHp)) flawless = false;
    }
    if (lowSurv) triggerAchievement(data, state, "on_survive_low_hp");
    if (flawless) triggerAchievement(data, state, "on_flawless_victory");
    if (turns <= 3) triggerAchievement(data, state, "on_fast_clear");
    if (state.minions.length >= 3) triggerAchievement(data, state, "on_swarm_victory");

    state.heroes.forEach((h) => {
      h.block = 0; h.statuses = {};
      if (h.hp <= 0) h.hp = Math.max(1, Math.round(h.maxHp * data.reviveHpRatio));
    });
    if (rIdx < encounters.length - 1) {
      choosePostRoomReward(data, state);
      processPendingLevelUps(data, state, draftTelemetry);
    }
  }
  return { wonRun: true, roomResults };
}

function randomPartition(rng, budget, k) {
  const out = new Array(k).fill(0);
  for (let i = 0; i < budget; i += 1) out[Math.floor(rng() * k)] += 1;
  return out;
}

function main() {
  const iterations = Math.max(100, Number(process.argv[2]) || 1000);
  const seed = Number(process.argv[3]) || 20261225;
  const data = loadData();
  const presetIds = data.presetsList.map((p) => p.id);
  const parties = getAllPartyCombos(presetIds);
  const rng = createRng(seed);

  // GATE 1: Canonical Presets (1000 runs)
  const skillStats = {};
  data.skillsList.forEach((s) => (skillStats[s.id] = { availableTurns: 0, castTurns: 0 }));
  const roomStats = data.floor.encounters.map((e) => ({ name: e.name, attempts: 0, wins: 0, totalTurns: 0 }));
  const classStats = {};
  presetIds.forEach((id) => (classStats[id] = { runs: 0, wins: 0 }));
  const draftTelemetry = { totalDrafts: 0, shortDrafts: 0 };

  let totalWins = 0;
  for (let i = 0; i < iterations; i += 1) {
    const pIds = parties[i % parties.length];
    const specs = pIds.map((pid) => presetToBuildSpec(data, pid));
    const res = simulateRun(data, specs, rng, skillStats, draftTelemetry);
    if (res.wonRun) totalWins += 1;
    pIds.forEach((pid) => { classStats[pid].runs += 1; if (res.wonRun) classStats[pid].wins += 1; });
    res.roomResults.forEach((rr) => {
      const st = roomStats[rr.roomIdx];
      st.attempts += 1; st.totalTurns += rr.turns;
      if (rr.won) st.wins += 1;
    });
  }

  const r1Win = (roomStats[0].wins / Math.max(1, roomStats[0].attempts)) * 100;
  const r2Cond = (roomStats[1].wins / Math.max(1, roomStats[1].attempts)) * 100;
  const r2Overall = (roomStats[1].wins / iterations) * 100;
  const r3Cond = (roomStats[2].wins / Math.max(1, roomStats[2].attempts)) * 100;
  const fullWin = (totalWins / iterations) * 100;
  const r1Turns = roomStats[0].totalTurns / Math.max(1, roomStats[0].attempts);
  const r2Turns = roomStats[1].totalTurns / Math.max(1, roomStats[1].attempts);
  const r3Turns = roomStats[2].totalTurns / Math.max(1, roomStats[2].attempts);

  console.log(`\n=== Cryptfall Full-Parity Balance Simulation (${iterations} runs, seed=${seed}) ===`);
  console.log("GATE 1 — CANONICAL PRESETS (Floor 1):");
  console.log(`  Room 1 (${roomStats[0].name}): Win Rate ${r1Win.toFixed(1)}% (target 92-100%) | Avg Turns: ${r1Turns.toFixed(2)} (target 2.8-4.2)`);
  console.log(`  Room 2 (${roomStats[1].name}): Cond ${r2Cond.toFixed(1)}% | Overall ${r2Overall.toFixed(1)}% (target 77-92%) | Avg Turns: ${r2Turns.toFixed(2)} (target 3.8-6.2)`);
  console.log(`  Room 3 (${roomStats[2].name}): Cond ${r3Cond.toFixed(1)}% | Full Run ${fullWin.toFixed(1)}% (target 52-72%) | Avg Turns: ${r3Turns.toFixed(2)} (target 5.8-9.2)`);
  console.log(`  Draft Integrity: ${draftTelemetry.totalDrafts} drafts, ${draftTelemetry.shortDrafts} short (<5 cards)`);

  console.log("\nCLASS VIABILITY (±10% of avg):");
  const cRates = presetIds.map((id) => ({ id, rate: (classStats[id].wins / classStats[id].runs) * 100 }));
  const avgC = cRates.reduce((s, c) => s + c.rate, 0) / cRates.length;
  let classPass = true;
  cRates.forEach((c) => {
    const d = c.rate - avgC;
    if (Math.abs(d) > 10) classPass = false;
    console.log(`  ${c.id.padEnd(20)}: ${c.rate.toFixed(1)}% (${d >= 0 ? "+" : ""}${d.toFixed(1)}%)${Math.abs(d) > 10 ? " [OUT OF ±10%]" : ""}`);
  });

  console.log("\nSKILL USAGE (All 37 skills; Dead Skill < 5% when available):");
  let deadSkills = 0;
  let lowSampleOutcome = 0;
  data.skillsList.forEach((s) => {
    const st = skillStats[s.id];
    const pct = st.availableTurns > 0 ? (st.castTurns / st.availableTurns) * 100 : 0;
    const isOutcome = Number(s.tier) >= 3;
    const isDead = st.availableTurns === 0 ? !isOutcome : pct < 5;
    if (st.availableTurns === 0 && isOutcome) {
      lowSampleOutcome += 1;
      console.log(`  ${s.id.padEnd(20)}: [TIER-3 RARE, 0 rolls]`);
      return;
    }
    if (isDead) deadSkills += 1;
    console.log(`  ${s.id.padEnd(20)}: ${pct.toFixed(1)}% (${st.castTurns}/${st.availableTurns})${isOutcome ? " [T3]" : ""}${isDead ? " [DEAD SKILL]" : ""}`);
  });

  // GATE 2: Benchmark Hybrids & Anti-Exploit Corner Cases (500 runs each)
  const gate2Runs = 500;
  const companionPairs = getAllCompanionPairs(presetIds);
  const g2Cases = [
    ...data.benchmarkHybrids.map((h) => ({
      id: h.id,
      isBenchmark: true,
      hero: h
    })),
    { id: "stress_6_4_van_ele", isBenchmark: false, hero: { pillar_weights: { vanguard: 6, elementalist: 4 }, selected_skills: ["shield_bash", "iron_wall", "firebolt"], selected_passive_pillar: "vanguard" } },
    { id: "stress_8_2_van_bon", isBenchmark: false, hero: { pillar_weights: { vanguard: 8, bone_caller: 2 }, selected_skills: ["shield_bash", "iron_wall", "raise_skeleton"], selected_passive_pillar: "vanguard" } },
    { id: "stress_7_3_med_van", isBenchmark: false, hero: { pillar_weights: { medic: 7, vanguard: 3 }, selected_skills: ["radiant_mend", "smite", "iron_wall"], selected_passive_pillar: "medic" } },
    { id: "stress_4_4_2_tri", isBenchmark: false, hero: { pillar_weights: { vanguard: 4, scoundrel: 4, medic: 2 }, selected_skills: ["shield_bash", "venom_shiv", "radiant_mend"], selected_passive_pillar: "vanguard" } },
    { id: "exploit_3x_22222", isBenchmark: false, party: [0, 1, 2].map(() => ({ pillar_weights: { vanguard: 2, scoundrel: 2, elementalist: 2, medic: 2, bone_caller: 2 }, selected_skills: ["shield_bash", "firebolt", "radiant_mend"], selected_passive_pillar: "" })) },
    { id: "stack_3x_vanguard", isBenchmark: false, party: [0, 1, 2].map(() => presetToBuildSpec(data, "man_at_arms")) },
    { id: "stack_3x_medic", isBenchmark: false, party: [0, 1, 2].map(() => presetToBuildSpec(data, "penance_medic")) },
    { id: "stack_3x_bone_caller", isBenchmark: false, party: [0, 1, 2].map(() => presetToBuildSpec(data, "bone_caller")) }
  ];

  console.log(`\nGATE 2 — BENCHMARK HYBRIDS & ANTI-EXPLOIT SUITE (${gate2Runs} runs each, ${companionPairs.length} companion pairs for 1-hero builds; cap ±12% vs ${fullWin.toFixed(1)}%):`);
  let gate2Pass = true;
  for (const tc of g2Cases) {
    let wins = 0;
    for (let i = 0; i < gate2Runs; i += 1) {
      const party = tc.party
        ? tc.party
        : [
            tc.hero,
            ...companionPairs[i % companionPairs.length].map((pid) => presetToBuildSpec(data, pid))
          ];
      const res = simulateRun(data, party, rng, null, null);
      if (res.wonRun) wins += 1;
    }
    const rate = (wins / gate2Runs) * 100;
    const diff = rate - fullWin;
    const tooHigh = diff > 12.0;
    const tooLow = tc.isBenchmark && diff < -12.0;
    if (tooHigh || tooLow) gate2Pass = false;
    console.log(`  ${tc.id.padEnd(28)}: ${rate.toFixed(1)}% (${diff >= 0 ? "+" : ""}${diff.toFixed(1)}%)${tooHigh ? " [EXPLOIT >+12%]" : tooLow ? " [UNDER <-12%]" : ""}`);
  }

  // GATE 3: Randomized 10-Point Fuzz (500 runs)
  const fuzzRuns = 500;
  let fuzzErrors = 0;
  const fuzzDraftTel = { totalDrafts: 0, shortDrafts: 0 };
  for (let i = 0; i < fuzzRuns; i += 1) {
    try {
      const specs = [0, 1, 2].map(() => {
        const arr = randomPartition(rng, 10, data.pillarsList.length);
        const w = {};
        data.pillarsList.forEach((p, idx) => (w[p.id] = arr[idx]));
        return normalizeBuild(data, { pillar_weights: w, selected_skills: [], selected_passive_pillar: "" });
      });
      for (const s of specs) {
        const h = instantiateHero(data, s, 0);
        if (!Number.isFinite(h.maxHp) || h.skills.length < 3 || h.archetypePerkKind === "none") fuzzErrors += 1;
      }
      const res = simulateRun(data, specs, rng, null, fuzzDraftTel);
      if (typeof res.wonRun !== "boolean") fuzzErrors += 1;
    } catch (_err) {
      fuzzErrors += 1;
    }
  }
  fuzzErrors += fuzzDraftTel.shortDrafts;
  console.log(`\nGATE 3 — RANDOMIZED 10-POINT FUZZ (${fuzzRuns} runs): ${fuzzErrors} errors, ${fuzzDraftTel.totalDrafts} drafts`);

  // GATE 4: Solo & Duo Telemetry (non-blocking)
  let soloWins = 0, duoWins = 0;
  for (let i = 0; i < 100; i += 1) {
    if (simulateRun(data, [presetToBuildSpec(data, presetIds[i % presetIds.length])], rng, null, null).wonRun) soloWins += 1;
    if (simulateRun(data, [presetToBuildSpec(data, presetIds[i % presetIds.length]), presetToBuildSpec(data, presetIds[(i + 1) % presetIds.length])], rng, null, null).wonRun) duoWins += 1;
  }
  console.log(`\nGATE 4 — CHALLENGE MODE TELEMETRY (INFO / NON-BLOCKING): Solo ${soloWins}% | Duo ${duoWins}%`);

  const checks = [
    { name: "Room 1 Win Rate (92-100%)", pass: r1Win >= 92 && r1Win <= 100 },
    { name: "Room 2 Overall Clear (77-92%)", pass: r2Overall >= 77 && r2Overall <= 92 },
    { name: "Room 3 Full Run Win (52-72%)", pass: fullWin >= 52 && fullWin <= 72 },
    { name: "Room 1 Avg Turns (2.8-4.2)", pass: r1Turns >= 2.8 && r1Turns <= 4.2 },
    { name: "Room 2 Avg Turns (3.8-6.2)", pass: r2Turns >= 3.8 && r2Turns <= 6.2 },
    { name: "Room 3 Avg Turns (5.8-9.2)", pass: r3Turns >= 5.8 && r3Turns <= 9.2 },
    { name: "Class Viability (±10%)", pass: classPass },
    { name: "Zero Dead Skills (>=5%)", pass: deadSkills === 0 },
    { name: "Gate 2 Hybrids & Anti-Exploit (±12%)", pass: gate2Pass },
    { name: "Gate 3 Fuzz (0 errors, 5-card drafts)", pass: fuzzErrors === 0 && draftTelemetry.shortDrafts === 0 }
  ];

  console.log("\nBALANCE VERDICT:");
  let allPass = true;
  checks.forEach((c) => {
    if (!c.pass) allPass = false;
    console.log(`  [${c.pass ? "PASS" : "FAIL"}] ${c.name}`);
  });
  process.exit(allPass ? 0 : 1);
}

main();
