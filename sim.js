#!/usr/bin/env node
/**
 * Cryptfall — Headless Balance Simulator for PR #3 (Isometric Crawler + Grid Combat)
 * Faithfully mirrors engine.js combat rules:
 *   - 4-phase loop: UPKEEP (4 AP + 1 Free Step per hero + DoTs + Relics) -> PLAYER -> MINION -> ENEMY
 *   - Exact Floor 1 ASCII map, room bounds, encounter spawns, and BFS pathfinding
 *   - XP leveling, Level 2 Evolution skill/HP unlocks, post-room Relic/Campfire drafts
 *   - Runs 600+ iterations across all 10 unique 3-hero combinations of the 5 base classes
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

function loadData() {
  const classesJson = loadJson("data/classes.json");
  const skillsJson = loadJson("data/skills.json");
  const enemiesJson = loadJson("data/enemies.json");
  const relicsJson = loadJson("data/relics.json");
  const floorsJson = loadJson("data/floors.json");

  const floor = floorsJson.floors[0];
  const grid = floor.grid.map((row) => row.split(""));

  return {
    classesList: classesJson.classes,
    classesById: new Map(classesJson.classes.map((c) => [c.id, c])),
    levelThresholds: classesJson.level_thresholds || [0, 35, 90, 165],
    evolutionLevel: Number(classesJson.evolution_level) || 2,
    levelUpHpBonus: Number(classesJson.level_up_hp_bonus) || 4,
    skillsList: skillsJson.skills,
    skillsById: new Map(skillsJson.skills.map((s) => [s.id, s])),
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
    rewardRelicChoices: Number(floorsJson.reward_relic_choices) || 3
  };
}

function isWalkable(data, x, y) {
  if (y < 0 || y >= data.gridH || x < 0 || x >= data.gridW) return false;
  return data.grid[y][x] !== "#";
}

function getAllLivingUnits(state) {
  return [
    ...state.heroes.filter((h) => h.hp > 0),
    ...state.minions,
    ...state.enemies.filter((e) => e.hp > 0)
  ];
}

function getOccupant(state, x, y, ignoreUid = null) {
  return getAllLivingUnits(state).find((u) => u.uid !== ignoreUid && u.x === x && u.y === y) || null;
}

function isOccupied(state, x, y, ignoreUid = null) {
  return getOccupant(state, x, y, ignoreUid) !== null;
}

function isSameFaction(teamA, teamB) {
  if (!teamA || !teamB) return false;
  const aAlly = teamA === "hero" || teamA === "minion";
  const bAlly = teamB === "hero" || teamB === "minion";
  if (aAlly && bAlly) return true;
  return teamA === teamB;
}

function isBlockedForTraversal(state, x, y, moverTeam = "", ignoreUid = null) {
  const occ = getOccupant(state, x, y, ignoreUid);
  if (!occ) return false;
  if (moverTeam && isSameFaction(moverTeam, occ.team)) return false;
  return true;
}

function findNearestFreeTile(data, state, sx, sy, ignoreUid = null, bounds = null) {
  const visited = new Set([`${sx},${sy}`]);
  const q = [{ x: sx, y: sy }];
  const dirs = [
    [1, 0],
    [-1, 0],
    [0, 1],
    [0, -1]
  ];
  while (q.length > 0) {
    const cur = q.shift();
    const inBounds =
      !bounds ||
      (cur.x >= bounds.x1 && cur.x <= bounds.x2 && cur.y >= bounds.y1 && cur.y <= bounds.y2);
    if (inBounds && isWalkable(data, cur.x, cur.y) && !isOccupied(state, cur.x, cur.y, ignoreUid)) {
      return cur;
    }
    for (const [dx, dy] of dirs) {
      const nx = cur.x + dx;
      const ny = cur.y + dy;
      const k = `${nx},${ny}`;
      if (!visited.has(k) && isWalkable(data, nx, ny)) {
        visited.add(k);
        q.push({ x: nx, y: ny });
      }
    }
  }
  return { x: sx, y: sy };
}

function findShortestPath(data, state, sx, sy, gx, gy, ignoreUid = null, allowGoalOccupied = true, moverTeam = "") {
  if (sx === gx && sy === gy) return [];
  const visited = new Set([`${sx},${sy}`]);
  const q = [{ x: sx, y: sy, path: [] }];
  const dirs = [
    [1, 0],
    [-1, 0],
    [0, 1],
    [0, -1]
  ];
  while (q.length > 0) {
    const cur = q.shift();
    for (const [dx, dy] of dirs) {
      const nx = cur.x + dx;
      const ny = cur.y + dy;
      const k = `${nx},${ny}`;
      if (visited.has(k) || !isWalkable(data, nx, ny)) continue;
      const isGoal = nx === gx && ny === gy;
      if (isGoal) {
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
  const dirs = [
    [1, 0],
    [-1, 0],
    [0, 1],
    [0, -1]
  ];
  while (q.length > 0) {
    const cur = q.shift();
    if (cur.dist >= maxSteps) continue;
    for (const [dx, dy] of dirs) {
      const nx = cur.x + dx;
      const ny = cur.y + dy;
      const k = `${nx},${ny}`;
      if (seen.has(k) || !isWalkable(data, nx, ny)) continue;
      // Allied units may be passed through, enemy units block traversal
      if (isBlockedForTraversal(state, nx, ny, unit.team, unit.uid)) continue;
      seen.add(k);
      const entry = { x: nx, y: ny, dist: cur.dist + 1 };
      // Cannot end movement on any occupied tile (even an ally's tile)
      if (!isOccupied(state, nx, ny, unit.uid)) {
        visited.set(k, entry);
      }
      q.push(entry);
    }
  }
  return visited;
}

function getLivingHeroes(state) {
  return state.heroes.filter((h) => h.hp > 0);
}

function getLivingEnemies(state) {
  return state.enemies.filter((e) => e.hp > 0);
}

function getTauntingHeroes(state) {
  return getLivingHeroes(state).filter((h) => (h.statuses.taunt || 0) > 0);
}

function chooseHeroTarget(state, rule, preferredUid = null) {
  const living = getLivingHeroes(state);
  if (living.length === 0) return null;
  const taunters = getTauntingHeroes(state);
  if (taunters.length > 0) {
    if (preferredUid) {
      const p = taunters.find((h) => h.uid === preferredUid);
      if (p) return p;
    }
    return taunters[0];
  }
  if (preferredUid) {
    const p = living.find((h) => h.uid === preferredUid);
    if (p) return p;
  }
  if (rule === "front_hero") return living[0];
  return living[Math.floor(state.rng() * living.length)];
}

function computeAttackDamage(source, target, effect) {
  let dmg = Number(effect.value) || 0;
  if (effect.bonus_if_target_has && target?.statuses) {
    const req = Array.isArray(effect.bonus_if_target_has)
      ? effect.bonus_if_target_has
      : [effect.bonus_if_target_has];
    if (req.some((k) => (target.statuses[k] || 0) > 0)) {
      dmg *= Number(effect.bonus_multiplier) || 1;
    }
  }
  if (effect.bonus_if_source_low_hp && source && source.maxHp > 0) {
    if (source.hp / source.maxHp <= Number(effect.bonus_if_source_low_hp)) {
      dmg *= Number(effect.bonus_multiplier) || 1.5;
    }
  }
  if (source?.statuses && (source.statuses.bless || 0) > 0) dmg += 3;
  if (target?.statuses && (target.statuses.vulnerable || 0) > 0) dmg = Math.floor(dmg * 1.5);
  const dmgType = effect.damage_type || "";
  if (dmgType && Array.isArray(target?.resistances) && target.resistances.includes(dmgType)) {
    const pierce = Math.max(0, Math.min(1, Number(effect.pierce_resist) || 0));
    dmg = Math.floor(dmg * (0.75 + 0.25 * pierce));
  }
  return Math.max(0, Math.floor(dmg));
}

function getMinionBonusAtk(state, unitId = "skeleton") {
  let bonus = 0;
  for (const r of state.relics) {
    if (r.trigger === "passive_modifier" && r.modifier?.stat === "minion_attack") {
      if (!r.modifier.unit || r.modifier.unit === unitId) {
        bonus += Number(r.modifier.flat_bonus) || 0;
      }
    }
  }
  return bonus;
}

function awardPartyXp(data, state, amount) {
  state.heroes.forEach((hero) => {
    hero.xp += amount;
    let next = data.levelThresholds[hero.level];
    while (next !== undefined && hero.xp >= next) {
      hero.level += 1;
      hero.maxHp += data.levelUpHpBonus;
      if (hero.hp > 0) hero.hp = Math.min(hero.maxHp, hero.hp + data.levelUpHpBonus);
      if (hero.level >= data.evolutionLevel && !hero.evolutionId) {
        if (!state.pendingEvolutions.includes(hero.uid)) {
          state.pendingEvolutions.push(hero.uid);
        }
      }
      next = data.levelThresholds[hero.level];
    }
  });
}

function triggerRelics(data, state, triggerName, context = {}) {
  if (state.relics.length === 0) return;
  for (const relic of state.relics) {
    if (relic.trigger !== triggerName || !relic.effect) continue;
    if (state.activeRelicLocks.has(relic.id)) continue;
    if (relic.condition?.status && relic.condition.status !== context.status) continue;

    const savedT = state.lastEffectTarget;
    const savedO = state.lastOverheal;
    const savedK = state.lastTriggerKiller;
    state.activeRelicLocks.add(relic.id);
    try {
      const defTarget = context.target || context.killer || context.unit || null;
      state.lastEffectTarget = defTarget;
      state.lastTriggerKiller = context.killer || null;
      const src = { uid: `relic_${relic.id}`, name: relic.name, team: "relic", statuses: {} };
      resolveEffect(data, state, src, defTarget, relic.effect);
    } finally {
      state.activeRelicLocks.delete(relic.id);
      state.lastEffectTarget = savedT;
      state.lastOverheal = savedO;
      state.lastTriggerKiller = savedK;
    }
  }
}

function triggerHeroPassive(data, state, hero, triggerType, contextTarget) {
  if (!hero || hero.hp <= 0 || !hero.passive || hero.passive.trigger !== triggerType) return;
  const lockKey = `${hero.uid}:${triggerType}`;
  if (state.activePassiveLocks.has(lockKey)) return;
  const savedT = state.lastEffectTarget;
  const savedO = state.lastOverheal;
  state.activePassiveLocks.add(lockKey);
  try {
    state.lastEffectTarget = contextTarget || hero;
    resolveEffect(data, state, hero, contextTarget || hero, hero.passive.effect);
  } finally {
    state.activePassiveLocks.delete(lockKey);
    state.lastEffectTarget = savedT;
    state.lastOverheal = savedO;
  }
}

function inflictRawDamage(data, state, source, target, rawDamage, bypassBlock = false) {
  if (!target || target.hp <= 0) return;
  let rem = Math.max(0, Math.floor(rawDamage));
  if (!bypassBlock && target.block > 0 && rem > 0) {
    const abs = Math.min(target.block, rem);
    target.block -= abs;
    rem -= abs;
  }
  const prev = target.hp;
  target.hp = Math.max(0, target.hp - rem);
  if (prev > 0 && target.hp === 0) {
    target.block = 0;
    target.statuses = {};
    if (target.team === "enemy" && target.xpReward) {
      awardPartyXp(data, state, target.xpReward);
    }
    if (state.suppressDeathTriggers) return;
    if (source?.team === "hero" && target.team === "enemy" && source.hp > 0) {
      triggerHeroPassive(data, state, source, "on_kill", target);
      triggerRelics(data, state, "on_kill", { killer: source, victim: target, target: source });
    }
    state.heroes.forEach((h) => {
      if (h.hp > 0 && h.passive?.trigger === "on_any_death") {
        triggerHeroPassive(data, state, h, "on_any_death", target);
      }
    });
  }
}

function resolveEffect(data, state, source, target, effect) {
  if (!effect || !effect.type) return;
  if (effect.target === "all_enemies") {
    getLivingEnemies(state).forEach((e) => resolveEffect(data, state, source, e, { ...effect, target: "explicit" }));
    return;
  }
  if (effect.target === "all_heroes") {
    getLivingHeroes(state).forEach((h) => resolveEffect(data, state, source, h, { ...effect, target: "explicit" }));
    return;
  }

  let rt = target;
  const spec = effect.target;
  if (spec === "self") rt = source;
  else if (spec === "same_target") rt = state.lastEffectTarget || target;
  else if (spec === "killer") rt = state.lastTriggerKiller || target;
  else if (spec === "random_ally") {
    const living = getLivingHeroes(state);
    rt = living.length > 0 ? living[Math.floor(state.rng() * living.length)] : null;
  } else if (spec === "random_enemy") {
    const living = getLivingEnemies(state);
    rt = living.length > 0 ? living[Math.floor(state.rng() * living.length)] : null;
  } else if (spec === "front_hero") rt = chooseHeroTarget(state, "front_hero");
  else if (spec === "random_hero") rt = chooseHeroTarget(state, "random_hero");

  switch (effect.type) {
    case "damage": {
      if (!rt || rt.hp <= 0) return;
      state.lastEffectTarget = rt;
      inflictRawDamage(data, state, source, rt, computeAttackDamage(source, rt, effect), Boolean(effect.bypass_block));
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
        triggerHeroPassive(data, state, rt, "on_block_gained", rt);
        triggerRelics(data, state, "on_block_gained", { unit: rt, target: rt, value: amt });
      }
      break;
    }
    case "heal": {
      if (!rt || rt.hp <= 0) return;
      let raw = Math.max(0, Math.floor(Number(effect.value) || 0));
      if (effect.low_hp_bonus && rt.maxHp > 0 && rt.hp / rt.maxHp <= 0.5) {
        raw += Math.max(0, Math.floor(Number(effect.low_hp_bonus)));
      }
      const miss = Math.max(0, rt.maxHp - rt.hp);
      const act = Math.min(raw, miss);
      const over = Math.max(0, raw - act);
      rt.hp += act;
      state.lastEffectTarget = rt;
      state.lastOverheal = over;
      if (over > 0 && source?.team === "hero") {
        triggerHeroPassive(data, state, source, "on_overheal", rt);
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
        triggerHeroPassive(data, state, source, "on_status_applied", rt);
        triggerRelics(data, state, "on_status_applied", { source, target: rt, status: st, value: val });
      }
      break;
    }
    case "detonate_status": {
      if (!rt || rt.hp <= 0) return;
      const st = effect.status;
      const stacks = rt.statuses[st] || 0;
      if (stacks <= 0) return;
      delete rt.statuses[st];
      inflictRawDamage(data, state, source, rt, stacks * (Number(effect.damage_per_stack) || 0), false);
      break;
    }
    case "displace": {
      if (!rt || rt.hp <= 0 || !source) return;
      const dist = Math.max(1, Math.floor(Number(effect.distance) || 1));
      const rawDx = rt.x - source.x;
      const rawDy = rt.y - source.y;
      let stepX = 0;
      let stepY = 0;
      if (Math.abs(rawDx) >= Math.abs(rawDy)) stepX = rawDx >= 0 ? 1 : -1;
      else stepY = rawDy >= 0 ? 1 : -1;
      if (effect.mode === "pull") {
        stepX = -stepX;
        stepY = -stepY;
      }
      let collided = false;
      for (let i = 0; i < dist; i += 1) {
        const nx = rt.x + stepX;
        const ny = rt.y + stepY;
        if (!isWalkable(data, nx, ny) || isOccupied(state, nx, ny, rt.uid)) {
          collided = true;
          break;
        }
        rt.x = nx;
        rt.y = ny;
      }
      if (collided && (Number(effect.collision_damage) || 0) > 0) {
        inflictRawDamage(data, state, source, rt, Number(effect.collision_damage), false);
      }
      break;
    }
    case "summon": {
      const maxCount = Number(effect.max_count) || 5;
      if (state.minions.length >= maxCount) return;
      const owner =
        source?.team === "hero"
          ? source
          : state.heroes.find((h) => h.classId === "bone_caller" && h.hp > 0) || getLivingHeroes(state)[0];
      let spot = null;
      if (effect.spawn_tile && isWalkable(data, effect.spawn_tile.x, effect.spawn_tile.y) && !isOccupied(state, effect.spawn_tile.x, effect.spawn_tile.y)) {
        spot = { x: effect.spawn_tile.x, y: effect.spawn_tile.y };
      } else {
        spot = owner ? findNearestFreeTile(data, state, owner.x, owner.y) : { x: 8, y: 3 };
      }
      state.minions.push({
        uid: `m_${++state.minionSeq}`,
        team: "minion",
        unitId: effect.unit || "skeleton",
        attack: Number(effect.attack) || 4,
        attackRange: Number(effect.attack_range) || 1,
        ownerUid: owner?.uid || null,
        x: spot.x,
        y: spot.y
      });
      break;
    }
    case "sacrifice_minion": {
      const cnt = Math.max(1, Number(effect.value ?? effect.count) || 1);
      state.suppressDeathTriggers = true;
      try {
        if (effect.sacrifice_uid) {
          const idx = state.minions.findIndex((m) => m.uid === effect.sacrifice_uid);
          if (idx >= 0) state.minions.splice(idx, 1);
        } else {
          for (let i = 0; i < cnt && state.minions.length > 0; i += 1) {
            state.minions.pop();
          }
        }
      } finally {
        state.suppressDeathTriggers = false;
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
          while (steps > 0 && isOccupied(state, path[steps - 1].x, path[steps - 1].y, minion.uid)) {
            steps -= 1;
          }
          if (steps > 0) {
            minion.x = path[steps - 1].x;
            minion.y = path[steps - 1].y;
          }
        }
      }
      const effAtk = (minion.attack || 4) + getMinionBonusAtk(state, minion.unitId) + (Number(effect.bonus_damage) || 0);
      const dmg = computeAttackDamage(source, rt, {
        type: "damage",
        damage_type: effect.damage_type || "necrotic",
        value: effAtk
      });
      state.lastEffectTarget = rt;
      inflictRawDamage(data, state, minion, rt, dmg, false);
      break;
    }
    case "gain_ap": {
      const g = Math.max(0, Math.floor(Number(effect.value) || 0));
      state.ap += g;
      break;
    }
    default:
      break;
  }
}

function getSkillSummonMaxCount(skill) {
  for (const eff of skill.effects || []) {
    if (eff.type === "summon" && eff.max_count) return Number(eff.max_count);
  }
  return 5;
}

function getValidTargets(data, state, hero, skill) {
  const rng = Number(skill.range) || 0;
  if (skill.target === "self" || skill.target === "all_enemies" || skill.target === "all_heroes") {
    return [{ x: hero.x, y: hero.y, unit: hero }];
  }
  if (skill.target === "empty_tile") {
    const tiles = [];
    const maxR = Math.max(1, rng);
    for (let dy = -maxR; dy <= maxR; dy += 1) {
      for (let dx = -maxR; dx <= maxR; dx += 1) {
        if (Math.abs(dx) + Math.abs(dy) > maxR || (dx === 0 && dy === 0)) continue;
        const tx = hero.x + dx;
        const ty = hero.y + dy;
        if (isWalkable(data, tx, ty) && !isOccupied(state, tx, ty)) {
          tiles.push({ x: tx, y: ty, unit: null });
        }
      }
    }
    return tiles;
  }
  if (skill.target === "single_minion") {
    return state.minions
      .filter((m) => rng === 0 || manhattan(hero.x, hero.y, m.x, m.y) <= rng)
      .map((m) => ({ x: m.x, y: m.y, unit: m, minion: m }));
  }
  if (skill.target === "minion_command") {
    const enemies = getLivingEnemies(state);
    const pairs = [];
    for (const m of state.minions) {
      if (rng > 0 && manhattan(hero.x, hero.y, m.x, m.y) > rng) continue;
      const effR = Math.max(1, Number(m.attackRange) || 1) + 2;
      for (const e of enemies) {
        if (manhattan(m.x, m.y, e.x, e.y) <= effR) {
          pairs.push({ x: e.x, y: e.y, unit: e, minion: m });
        }
      }
    }
    return pairs;
  }
  if (skill.target === "single_enemy") {
    return getLivingEnemies(state)
      .filter((e) => rng === 0 || manhattan(hero.x, hero.y, e.x, e.y) <= rng)
      .map((e) => ({ x: e.x, y: e.y, unit: e }));
  }
  if (skill.target === "single_ally") {
    return getLivingHeroes(state)
      .filter((a) => rng === 0 || manhattan(hero.x, hero.y, a.x, a.y) <= rng)
      .map((a) => ({ x: a.x, y: a.y, unit: a }));
  }
  if (skill.target === "tile_aoe") {
    const enemies = getLivingEnemies(state);
    const rad = Number(skill.aoe_radius) || 1;
    const tiles = [];
    const seen = new Set();
    for (const e of enemies) {
      for (let dy = -rad; dy <= rad; dy += 1) {
        for (let dx = -rad; dx <= rad; dx += 1) {
          const tx = e.x + dx;
          const ty = e.y + dy;
          const k = `${tx},${ty}`;
          if (seen.has(k)) continue;
          if (manhattan(hero.x, hero.y, tx, ty) <= rng) {
            seen.add(k);
            tiles.push({ x: tx, y: ty, unit: null });
          }
        }
      }
    }
    return tiles;
  }
  return [];
}

function isSkillAvailable(data, state, hero, skill) {
  if (!hero || hero.hp <= 0 || !skill) return false;
  if ((hero.cooldowns[skill.id] || 0) > 0) return false;
  if ((skill.requires_minions || 0) > state.minions.length) return false;
  if (state.ap < skill.ap_cost) return false;
  if (skill.target === "empty_tile" && state.minions.length >= getSkillSummonMaxCount(skill)) return false;
  return getValidTargets(data, state, hero, skill).length > 0;
}

function scoreTarget(state, hero, skill, t) {
  const enemies = getLivingEnemies(state);
  const heroes = getLivingHeroes(state);

  if (skill.target === "empty_tile") {
    const nearEnemyDist = enemies.length > 0 ? Math.min(...enemies.map((e) => manhattan(t.x, t.y, e.x, e.y))) : 3;
    const baseScore = state.minions.length === 0 ? 32 : state.minions.length === 1 ? 22 : state.minions.length === 2 ? 15 : 9;
    return baseScore - nearEnemyDist * 1.2;
  }

  if (skill.target === "single_minion") {
    const m = t.minion;
    const rad = Number(skill.aoe_radius) || 2;
    const hit = enemies.filter((e) => chebyshev(e.x, e.y, m.x, m.y) <= rad);
    if (hit.length === 0) return -100;
    let val = 0;
    for (const e of hit) {
      let dmg = 0;
      for (const eff of skill.effects) {
        if (eff.type === "damage") dmg += computeAttackDamage(hero, e, eff);
      }
      const net = Math.max(0, dmg - e.block);
      val += dmg * 1.65 + (net >= e.hp ? 24 : 0);
    }
    // Slightly penalize blowing up the very last skeleton unless it kills or hits 2+ foes
    if (state.minions.length <= 1 && hit.length < 2) val -= 6;
    return val / Math.max(1, skill.ap_cost * 0.85);
  }

  if (skill.target === "minion_command") {
    const m = t.minion;
    const e = t.unit;
    const cmdEff = skill.effects.find((ef) => ef.type === "command_minion") || {};
    const effAtk = (m.attack || 4) + getMinionBonusAtk(state, m.unitId) + (Number(cmdEff.bonus_damage) || 0);
    const dmg = computeAttackDamage(hero, e, { type: "damage", damage_type: cmdEff.damage_type || "necrotic", value: effAtk });
    const net = Math.max(0, dmg - e.block);
    const kill = net >= e.hp ? 24 : 0;
    return (dmg * 1.85 + kill + (1 - e.hp / e.maxHp) * 6 + 3) / Math.max(1, skill.ap_cost);
  }

  if (skill.target === "self") {
    if (skill.id === "iron_wall") {
      const threats = enemies.filter((e) => e.telegraphedIntent?.intentType !== "defend").length;
      return threats > 0 && (hero.statuses.taunt || 0) === 0 ? 26 + threats * 5 : 5;
    }
    return 12;
  }

  if (skill.target === "all_heroes") {
    let total = 0;
    for (const eff of skill.effects) {
      if (eff.type === "heal") {
        heroes.forEach((h) => {
          const miss = h.maxHp - h.hp;
          total += miss * 2.0 + (hero.classId === "penance_medic" ? Math.max(0, eff.value - miss) * 1.0 : 0);
        });
      } else if (eff.type === "block") {
        total += heroes.length * eff.value * 1.1;
      } else if (eff.type === "summon") {
        total += state.minions.length < (Number(eff.max_count) || 5) ? 12 : 0;
      } else if (eff.type === "apply_status" && eff.status === "bless") {
        total += heroes.length * 4;
      }
    }
    return total / Math.max(1, skill.ap_cost * 0.9);
  }

  if (skill.target === "single_ally") {
    const a = t.unit;
    const miss = a.maxHp - a.hp;
    const healEff = skill.effects.find((e) => e.type === "heal");
    const blockEff = skill.effects.find((e) => e.type === "block");
    const healVal = Number(healEff?.value) || 0;
    const blockVal = Number(blockEff?.value) || 0;
    const lowUrgency = a.hp / a.maxHp < 0.5 ? 24 : 0;
    const over = hero.classId === "penance_medic" ? Math.max(0, healVal - miss) * 1.05 : 0;
    const bless = (a.statuses.bless || 0) === 0 ? 9 : 2;
    return Math.min(miss, healVal) * 2.2 + blockVal * 1.4 + lowUrgency + over + bless;
  }

  if (skill.target === "all_enemies" || skill.target === "tile_aoe") {
    const rad = Number(skill.aoe_radius) || 1;
    const hit =
      skill.target === "all_enemies"
        ? enemies
        : enemies.filter((e) => chebyshev(e.x, e.y, t.x, t.y) <= rad);
    if (hit.length === 0) return -100;
    let val = 0;
    for (const e of hit) {
      let dmg = 0;
      for (const eff of skill.effects) {
        if (eff.type === "damage") dmg += computeAttackDamage(hero, e, eff);
        else if (eff.type === "detonate_status") dmg += (e.statuses[eff.status] || 0) * (eff.damage_per_stack || 0);
        else if (eff.type === "apply_status") {
          val += eff.status === "vulnerable" ? 7 : (eff.value || 1) * 2.8;
        }
      }
      const net = Math.max(0, dmg - e.block);
      val += dmg * 1.65 + (net >= e.hp ? 24 : 0);
    }
    if (skill.effects.some((eff) => eff.type === "heal" && eff.target === "self")) {
      val += 7;
    }
    if (skill.id === "arcane_detonation") {
      const totalBurn = hit.reduce((s, e) => s + (e.statuses.burn || 0), 0);
      if (totalBurn === 0 && hit.length < 2) val -= 14;
    }
    return val / Math.max(1, skill.ap_cost * 0.85);
  }

  if (skill.target === "single_enemy") {
    const e = t.unit;
    let dmg = 0;
    let extra = 0;
    for (const eff of skill.effects) {
      if (eff.type === "damage") dmg += computeAttackDamage(hero, e, eff);
      else if (eff.type === "detonate_status") dmg += (e.statuses[eff.status] || 0) * (eff.damage_per_stack || 0);
      else if (eff.type === "displace") extra += 4.5;
      else if (eff.type === "block" && eff.target === "self") extra += eff.value * 1.2;
      else if (eff.type === "apply_status") {
        extra += eff.status === "vulnerable" ? 7 : (eff.value || 1) * 2.8;
      }
    }
    const net = Math.max(0, dmg - (skill.effects.some((ef) => ef.bypass_block) ? 0 : e.block));
    const kill = net >= e.hp ? 25 + (hero.classId === "scoundrel" ? 12 : 0) : 0;
    return (dmg * 1.85 + extra + kill + (1 - e.hp / e.maxHp) * 6) / Math.max(1, skill.ap_cost);
  }
  return 0;
}

function executeSkill(data, state, hero, skill, t) {
  state.ap -= skill.ap_cost;
  if (skill.cooldown > 0) hero.cooldowns[skill.id] = skill.cooldown;

  if (skill.target === "empty_tile") {
    skill.effects.forEach((eff) => {
      resolveEffect(data, state, hero, hero, { ...eff, spawn_tile: { x: t.x, y: t.y } });
    });
    return;
  }

  if (skill.target === "single_minion") {
    const m = t.minion;
    const rad = Number(skill.aoe_radius) || 2;
    const hit = getLivingEnemies(state).filter((e) => chebyshev(e.x, e.y, m.x, m.y) <= rad);
    skill.effects.forEach((eff) => {
      if (eff.type === "sacrifice_minion") {
        resolveEffect(data, state, hero, hero, { ...eff, sacrifice_uid: m.uid });
      } else if (eff.type === "summon" || eff.type === "gain_ap" || eff.target === "self") {
        resolveEffect(data, state, hero, hero, eff);
      } else {
        hit.forEach((e) => {
          if (e.hp > 0) {
            state.lastEffectTarget = e;
            resolveEffect(data, state, hero, e, eff);
          }
        });
      }
    });
    return;
  }

  if (skill.target === "minion_command") {
    const m = t.minion;
    const e = t.unit;
    skill.effects.forEach((eff) => {
      resolveEffect(data, state, hero, e, { ...eff, minion_uid: m.uid });
    });
    return;
  }

  if (skill.target === "tile_aoe") {
    const rad = Number(skill.aoe_radius) || 1;
    const hit = getLivingEnemies(state).filter((e) => chebyshev(e.x, e.y, t.x, t.y) <= rad);
    skill.effects.forEach((eff) => {
      if (eff.type === "sacrifice_minion" || eff.type === "summon" || eff.type === "gain_ap" || eff.target === "self") {
        resolveEffect(data, state, hero, hero, eff);
      } else {
        hit.forEach((e) => {
          if (e.hp > 0) {
            state.lastEffectTarget = e;
            resolveEffect(data, state, hero, e, eff);
          }
        });
      }
    });
  } else if (skill.target === "all_enemies") {
    const hit = getLivingEnemies(state);
    skill.effects.forEach((eff) => {
      if (eff.type === "sacrifice_minion" || eff.type === "summon" || eff.type === "gain_ap" || eff.target === "self") {
        resolveEffect(data, state, hero, hero, eff);
      } else {
        hit.forEach((e) => {
          if (e.hp > 0) {
            state.lastEffectTarget = e;
            resolveEffect(data, state, hero, e, eff);
          }
        });
      }
    });
  } else if (skill.target === "all_heroes") {
    const hit = getLivingHeroes(state);
    skill.effects.forEach((eff) => {
      if (eff.type === "sacrifice_minion" || eff.type === "summon" || eff.type === "gain_ap" || eff.target === "self") {
        resolveEffect(data, state, hero, hero, eff);
      } else {
        hit.forEach((a) => {
          if (a.hp > 0) {
            state.lastEffectTarget = a;
            resolveEffect(data, state, hero, a, eff);
          }
        });
      }
    });
  } else {
    const pt = t.unit || hero;
    skill.effects.forEach((eff) => {
      state.lastEffectTarget = pt;
      resolveEffect(data, state, hero, pt, eff);
    });
  }
}

function playPlayerTurn(data, state, skillStats) {
  state.phase = "PLAYER";
  const enemies = getLivingEnemies(state);
  if (enemies.length === 0) return;

  // Step 1: Use each hero's 1 Free Tactical Move to get into attack range if needed
  for (const hero of getLivingHeroes(state)) {
    if (hero.freeMoveUsed) continue;
    const hasAttackReady = hero.skills.some((sid) => {
      const sk = data.skillsById.get(sid);
      return sk && sk.target !== "self" && sk.target !== "single_ally" && sk.target !== "all_heroes" && sk.target !== "empty_tile" && isSkillAvailable(data, state, hero, sk);
    });
    if (hasAttackReady) continue;

    const reachable = getReachableTiles(data, state, hero, hero.moveRange);
    if (reachable.size === 0) continue;

    let bestTile = null;
    const origX = hero.x;
    const origY = hero.y;
    for (const tile of reachable.values()) {
      hero.x = tile.x;
      hero.y = tile.y;
      let unlocks = 0;
      for (const sid of hero.skills) {
        const sk = data.skillsById.get(sid);
        if (sk && sk.target !== "self" && sk.target !== "single_ally" && sk.target !== "empty_tile" && isSkillAvailable(data, state, hero, sk)) {
          unlocks += 1;
        }
      }
      const nearD = Math.min(...enemies.map((e) => manhattan(tile.x, tile.y, e.x, e.y)));
      const score = unlocks * 20 - nearD * 3;
      if (!bestTile || score > bestTile.score) bestTile = { ...tile, score };
    }
    hero.x = origX;
    hero.y = origY;
    if (bestTile) {
      hero.x = bestTile.x;
      hero.y = bestTile.y;
      hero.freeMoveUsed = true;
    }
  }

  // Step 2: Spend shared AP on best skills
  const availThisTurn = new Set();
  const castThisTurn = new Set();

  let safety = 0;
  while (state.ap > 0 && getLivingEnemies(state).length > 0 && getLivingHeroes(state).length > 0 && safety < 20) {
    safety += 1;
    let best = null;
    for (const hero of getLivingHeroes(state)) {
      for (const sid of hero.skills) {
        const sk = data.skillsById.get(sid);
        if (!isSkillAvailable(data, state, hero, sk)) continue;
        availThisTurn.add(sid);
        const targets = getValidTargets(data, state, hero, sk);
        for (const t of targets) {
          const sc = scoreTarget(state, hero, sk, t) + state.rng() * 5.0;
          if (!best || sc > best.score) best = { hero, sk, t, score: sc };
        }
      }
    }
    if (!best || best.score <= 2) break;
    castThisTurn.add(best.sk.id);
    executeSkill(data, state, best.hero, best.sk, best.t);
  }

  availThisTurn.forEach((sid) => {
    skillStats[sid].availableTurns += 1;
    if (castThisTurn.has(sid)) skillStats[sid].castTurns += 1;
  });
}

function applyEvolutions(data, state) {
  while (state.pendingEvolutions.length > 0) {
    const uid = state.pendingEvolutions.shift();
    const hero = state.heroes.find((h) => h.uid === uid);
    if (!hero || hero.evolutionId) continue;
    const cls = data.classesById.get(hero.classId);
    if (!cls?.evolutions || cls.evolutions.length === 0) continue;
    // Randomly choose between the 2 branches so both Tier-2 skills get playtested evenly
    const evo = cls.evolutions[Math.floor(state.rng() * cls.evolutions.length)];
    hero.evolutionId = evo.id;
    hero.maxHp += Number(evo.hp_bonus) || 0;
    if (hero.hp > 0) hero.hp = Math.min(hero.maxHp, hero.hp + (Number(evo.hp_bonus) || 0));
    hero.moveRange += Number(evo.move_bonus) || 0;
    if (evo.unlock_skill && !hero.skills.includes(evo.unlock_skill)) {
      hero.skills.push(evo.unlock_skill);
      hero.cooldowns[evo.unlock_skill] = 0;
    }
  }
}

function choosePostRoomReward(data, state) {
  const avgRatio = state.heroes.reduce((s, h) => s + h.hp / h.maxHp, 0) / state.heroes.length;
  const lowRatio = Math.min(...state.heroes.map((h) => h.hp / h.maxHp));
  if (avgRatio < 0.65 || lowRatio < 0.45) {
    state.heroes.forEach((h) => {
      h.hp = Math.min(h.maxHp, h.hp + Math.round(h.maxHp * data.campfireHealRatio));
    });
    return;
  }
  const pool = data.relicsList.filter((r) => !state.relics.some((o) => o.id === r.id));
  if (pool.length === 0) return;
  const copy = [...pool];
  for (let i = copy.length - 1; i > 0; i -= 1) {
    const j = Math.floor(state.rng() * (i + 1));
    [copy[i], copy[j]] = [copy[j], copy[i]];
  }
  state.relics.push(copy[0]);
}

function simulateRun(data, partyIds, rng, skillStats) {
  const heroes = partyIds.map((cid, idx) => {
    const cls = data.classesById.get(cid);
    const cds = {};
    cls.skills.forEach((s) => (cds[s] = 0));
    return {
      uid: `hero_${idx}`,
      team: "hero",
      classId: cls.id,
      name: cls.name,
      hp: cls.max_hp,
      maxHp: cls.max_hp,
      moveRange: Number(cls.move_range) || 3,
      level: 1,
      xp: 0,
      evolutionId: null,
      block: 0,
      statuses: {},
      skills: [...cls.skills],
      cooldowns: cds,
      passive: cls.passive,
      freeMoveUsed: false,
      x: 2,
      y: 2
    };
  });

  const state = {
    heroes,
    minions: [],
    enemies: [],
    relics: [],
    pendingEvolutions: [],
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

    // Place heroes on encounter trigger tiles
    state.heroes.forEach((h, i) => {
      h.block = 0;
      h.statuses = {};
      Object.keys(h.cooldowns).forEach((s) => (h.cooldowns[s] = 0));
      const spot = enc.trigger_tiles[i] || enc.trigger_tiles[0];
      h.x = spot.x;
      h.y = spot.y;
    });

    // Place persistent pets near owner
    state.minions.forEach((m) => {
      const owner = state.heroes.find((h) => h.uid === m.ownerUid) || state.heroes[0];
      const spot = findNearestFreeTile(data, state, owner.x, owner.y, m.uid, enc.bounds);
      m.x = spot.x;
      m.y = spot.y;
    });

    // Spawn encounter enemies
    state.enemies = enc.spawns.map((sp, i) => {
      const tpl = data.enemiesById.get(sp.enemy_id);
      return {
        uid: `enemy_${i}`,
        team: "enemy",
        enemyId: tpl.id,
        name: tpl.name,
        isBoss: Boolean(tpl.is_boss),
        hp: tpl.max_hp,
        maxHp: tpl.max_hp,
        xpReward: Number(tpl.xp_reward) || 20,
        moveRange: Number(tpl.move_range) || 3,
        resistances: Array.isArray(tpl.resistances) ? [...tpl.resistances] : [],
        x: sp.x,
        y: sp.y,
        block: 0,
        gainedBlockThisPhase: false,
        statuses: {},
        intentPattern: tpl.intent_pattern,
        intentIndex: 0,
        telegraphedIntent: null
      };
    });

    let wonRoom = false;
    let turns = 0;
    while (turns < 35) {
      turns = state.turn;
      // UPKEEP
      state.phase = "UPKEEP";
      state.ap = state.baseAp;
      state.heroes.forEach((h) => (h.freeMoveUsed = false));

      for (const u of [...state.heroes, ...state.enemies]) {
        if (u.hp <= 0) continue;
        if ((u.statuses.poison || 0) > 0 && u.hp > 0) {
          const st = u.statuses.poison;
          u.statuses.poison -= 1;
          if (u.statuses.poison <= 0) delete u.statuses.poison;
          inflictRawDamage(data, state, { name: "Poison", team: "status" }, u, st, true);
        }
        if ((u.statuses.burn || 0) > 0 && u.hp > 0) {
          const st = u.statuses.burn;
          u.statuses.burn -= 1;
          if (u.statuses.burn <= 0) delete u.statuses.burn;
          inflictRawDamage(data, state, { name: "Burn", team: "status" }, u, st, false);
        }
      }
      if (getLivingEnemies(state).length === 0) { wonRoom = true; break; }
      if (getLivingHeroes(state).length === 0) { wonRoom = false; break; }

      if (state.turn === 1) {
        triggerRelics(data, state, "on_combat_start");
        if (getLivingEnemies(state).length === 0) { wonRoom = true; break; }
      }
      triggerRelics(data, state, "on_turn_start");
      if (getLivingEnemies(state).length === 0) { wonRoom = true; break; }

      state.enemies.forEach((e) => {
        if (e.hp <= 0) return;
        const step = e.intentPattern[e.intentIndex % e.intentPattern.length];
        const p = step.effects[0];
        let previewUid = null;
        if (p && (p.target === "front_hero" || p.target === "random_hero")) {
          previewUid = chooseHeroTarget(state, p.target)?.uid || null;
        }
        e.telegraphedIntent = {
          name: step.name,
          intentType: step.intent_type || "attack",
          range: step.range !== undefined ? Number(step.range) : 1,
          effects: step.effects,
          previewHeroUid: previewUid
        };
      });

      // PLAYER
      playPlayerTurn(data, state, skillStats);
      if (getLivingEnemies(state).length === 0) { wonRoom = true; break; }
      if (getLivingHeroes(state).length === 0) { wonRoom = false; break; }

      // MINION
      state.phase = "MINION";
      for (const m of [...state.minions]) {
        const livingE = getLivingEnemies(state);
        if (livingE.length === 0) break;
        livingE.sort((a, b) => manhattan(m.x, m.y, a.x, a.y) - manhattan(m.x, m.y, b.x, b.y));
        const tgt = livingE[0];
        if (manhattan(m.x, m.y, tgt.x, tgt.y) > 1) {
          const p = findShortestPath(data, state, m.x, m.y, tgt.x, tgt.y, m.uid, true, "minion");
          if (p && p.length > 1) {
            let steps = Math.min(4, p.length - 1);
            while (steps > 0 && isOccupied(state, p[steps - 1].x, p[steps - 1].y, m.uid)) {
              steps -= 1;
            }
            if (steps > 0) {
              m.x = p[steps - 1].x;
              m.y = p[steps - 1].y;
            }
          }
        }
        if (manhattan(m.x, m.y, tgt.x, tgt.y) <= 2) {
          resolveEffect(data, state, m, tgt, {
            type: "damage",
            damage_type: "necrotic",
            value: (m.attack || 4) + getMinionBonusAtk(state, m.unitId)
          });
        }
        if (getLivingEnemies(state).length === 0) break;
      }
      if (getLivingEnemies(state).length === 0) { wonRoom = true; break; }

      // ENEMY
      state.phase = "ENEMY";
      state.enemies.forEach((e) => {
        e.block = 0;
        e.gainedBlockThisPhase = false;
      });
      for (const e of state.enemies) {
        if (e.hp <= 0) continue;
        if (getLivingHeroes(state).length === 0) break;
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
            while (steps > 0 && isOccupied(state, path[steps - 1].x, path[steps - 1].y, e.uid)) {
              steps -= 1;
            }
            if (steps > 0) {
              e.x = path[steps - 1].x;
              e.y = path[steps - 1].y;
            }
          }
        }
        const inR = !chosen || reqR === 0 || reqR >= 50 || isAll || manhattan(e.x, e.y, chosen.x, chosen.y) <= reqR;
        if (inR) {
          state.lastEffectTarget = null;
          intent.effects.forEach((eff) => {
            if (eff.target === "front_hero" || eff.target === "random_hero") {
              const th = chooseHeroTarget(state, eff.target, chosen?.uid || intent.previewHeroUid);
              if (th) resolveEffect(data, state, e, th, { ...eff, target: "explicit" });
            } else {
              resolveEffect(data, state, e, e, eff);
            }
          });
        }
        e.intentIndex = (e.intentIndex + 1) % e.intentPattern.length;
        if (getLivingEnemies(state).length === 0 || getLivingHeroes(state).length === 0) break;
      }

      if (getLivingEnemies(state).length === 0) { wonRoom = true; break; }
      if (getLivingHeroes(state).length === 0) { wonRoom = false; break; }

      // Cleanup
      state.heroes.forEach((h) => (h.block = 0));
      state.enemies.forEach((e) => {
        if (!e.gainedBlockThisPhase) e.block = 0;
        e.gainedBlockThisPhase = false;
      });
      state.heroes.forEach((h) => {
        if (h.hp <= 0) return;
        Object.keys(h.cooldowns).forEach((s) => {
          if (h.cooldowns[s] > 0) h.cooldowns[s] -= 1;
        });
      });
      [...state.heroes, ...state.enemies].forEach((u) => {
        if (u.hp <= 0) return;
        ["vulnerable", "bless", "taunt"].forEach((k) => {
          if ((u.statuses[k] || 0) > 0) {
            u.statuses[k] -= 1;
            if (u.statuses[k] <= 0) delete u.statuses[k];
          }
        });
      });
      state.turn += 1;
    }

    roomResults.push({ roomIdx: rIdx, won: wonRoom, turns });
    if (!wonRoom) return { wonRun: false, roomResults };

    // Post-room revive + reward + evolution
    state.heroes.forEach((h) => {
      h.block = 0;
      h.statuses = {};
      if (h.hp <= 0) h.hp = Math.max(1, Math.round(h.maxHp * data.reviveHpRatio));
    });
    if (rIdx < encounters.length - 1) {
      choosePostRoomReward(data, state);
      applyEvolutions(data, state);
    }
  }

  return { wonRun: true, roomResults };
}

function main() {
  const iterations = Math.max(100, Number(process.argv[2]) || 600);
  const seed = Number(process.argv[3]) || 20261225;
  const data = loadData();
  const classIds = data.classesList.map((c) => c.id);
  const parties = getAllPartyCombos(classIds);

  const skillStats = {};
  data.skillsList.forEach((s) => (skillStats[s.id] = { availableTurns: 0, castTurns: 0 }));

  const roomStats = data.floor.encounters.map((e) => ({ name: e.name, attempts: 0, wins: 0, totalTurns: 0 }));
  const classStats = {};
  classIds.forEach((c) => (classStats[c] = { runs: 0, wins: 0 }));

  const rng = createRng(seed);
  let totalWins = 0;

  for (let i = 0; i < iterations; i += 1) {
    const party = parties[i % parties.length];
    const res = simulateRun(data, party, rng, skillStats);
    if (res.wonRun) totalWins += 1;
    party.forEach((cid) => {
      classStats[cid].runs += 1;
      if (res.wonRun) classStats[cid].wins += 1;
    });
    res.roomResults.forEach((rr) => {
      const st = roomStats[rr.roomIdx];
      st.attempts += 1;
      st.totalTurns += rr.turns;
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

  console.log(`\n=== Cryptfall Balance Simulation (${iterations} runs, seed=${seed}) ===`);
  console.log("ROOM METRICS:");
  console.log(`  Room 1 (${roomStats[0].name}): Win Rate ${r1Win.toFixed(1)}% (target 92-100%) | Avg Turns: ${r1Turns.toFixed(2)} (target 3-4)`);
  console.log(`  Room 2 (${roomStats[1].name}): Cond ${r2Cond.toFixed(1)}% | Overall ${r2Overall.toFixed(1)}% (target 77-92%) | Avg Turns: ${r2Turns.toFixed(2)} (target 4-6)`);
  console.log(`  Room 3 (${roomStats[2].name}): Cond ${r3Cond.toFixed(1)}% | Full Run ${fullWin.toFixed(1)}% (target 52-72%) | Avg Turns: ${r3Turns.toFixed(2)} (target 6-9)`);

  console.log("\nCLASS VIABILITY (±10% of avg):");
  const cRates = classIds.map((id) => ({ id, rate: (classStats[id].wins / classStats[id].runs) * 100 }));
  const avgC = cRates.reduce((s, c) => s + c.rate, 0) / cRates.length;
  let classPass = true;
  cRates.forEach((c) => {
    const d = c.rate - avgC;
    if (Math.abs(d) > 10) classPass = false;
    console.log(`  ${c.id.padEnd(20)}: ${c.rate.toFixed(1)}% (${d >= 0 ? "+" : ""}${d.toFixed(1)}%)${Math.abs(d) > 10 ? " [OUT OF ±10%]" : ""}`);
  });

  // Declaratively derive standard class/evolution skills vs achievement-gated outcome skills
  const standardSkillIds = new Set();
  data.classesList.forEach((cls) => {
    (cls.skills || []).forEach((sid) => standardSkillIds.add(sid));
    (cls.evolutions || []).forEach((ev) => {
      if (ev.unlock_skill) standardSkillIds.add(ev.unlock_skill);
    });
  });

  console.log("\nSKILL USAGE (Dead Skill < 5% when available):");
  let deadSkills = 0;
  data.skillsList.forEach((s) => {
    const st = skillStats[s.id];
    const pct = st.availableTurns > 0 ? (st.castTurns / st.availableTurns) * 100 : 0;
    const isStandard = standardSkillIds.has(s.id);
    if (!isStandard) {
      console.log(`  ${s.id.padEnd(20)}: [ACHIEVEMENT-GATED]`);
      return;
    }
    const isDead = st.availableTurns === 0 || pct < 5;
    if (isDead) deadSkills += 1;
    console.log(`  ${s.id.padEnd(20)}: ${pct.toFixed(1)}% (${st.castTurns}/${st.availableTurns})${isDead ? " [DEAD SKILL]" : ""}`);
  });

  const checks = [
    { name: "Room 1 Win Rate (92-100%)", pass: r1Win >= 92 && r1Win <= 100 },
    { name: "Room 2 Overall Clear (77-92%)", pass: r2Overall >= 77 && r2Overall <= 92 },
    { name: "Room 3 Full Run Win (52-72%)", pass: fullWin >= 52 && fullWin <= 72 },
    { name: "Room 1 Avg Turns (2.8-4.2)", pass: r1Turns >= 2.8 && r1Turns <= 4.2 },
    { name: "Room 2 Avg Turns (3.8-6.2)", pass: r2Turns >= 3.8 && r2Turns <= 6.2 },
    { name: "Room 3 Avg Turns (5.8-9.2)", pass: r3Turns >= 5.8 && r3Turns <= 9.2 },
    { name: "Class Viability (±10%)", pass: classPass },
    { name: "Zero Dead Skills (>=5%)", pass: deadSkills === 0 }
  ];

  console.log("\nBALANCE VERDICT:");
  checks.forEach((c) => console.log(`  [${c.pass ? "PASS" : "FAIL"}] ${c.name}`));
}

main();
