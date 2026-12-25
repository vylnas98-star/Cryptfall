/**
 * Cryptfall — Data-Driven Isometric Dungeon Crawler & 4-Phase Grid Combat Engine
 * Pure vanilla ES2022 JavaScript. Zero frameworks, zero build step.
 * All classes, evolutions, skills, enemies, relics, floors, sprites, and System AI
 * achievements are loaded dynamically from ./data/*.json.
 */

const BASE_PARTY_AP = 4;

const STATUS_DEFINITIONS = {
  poison: {
    label: "Poison",
    tone: "poison",
    description: "Start of turn: deals damage equal to stacks (bypasses Block), then reduces by 1."
  },
  burn: {
    label: "Burn",
    tone: "burn",
    description: "Start of turn: deals damage equal to stacks (absorbed by Block), then reduces by 1."
  },
  vulnerable: {
    label: "Vulnerable",
    tone: "vulnerable",
    description: "Takes 1.5x damage from attacks. Decrements by 1 at end of round."
  },
  bless: {
    label: "Bless",
    tone: "bless",
    description: "Deals +3 damage with attacks. Decrements by 1 at end of round."
  },
  taunt: {
    label: "Taunt",
    tone: "taunt",
    description: "Forces single-target enemy attacks to target this hero. Decrements by 1 at end of round."
  }
};

const TARGET_LABELS = {
  self: "Self",
  single_enemy: "Enemy",
  tile_aoe: "3x3 Blast",
  all_enemies: "Room AoE",
  single_ally: "Ally",
  all_heroes: "All Allies"
};

const ROOM_TYPE_LABELS = {
  skirmish: "Skirmish",
  elite: "Elite",
  boss: "Boss"
};

const RELIC_ICONS = {
  on_combat_start: `<svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M12 3L19 7V13C19 17.4 16 20.6 12 22C8 20.6 5 17.4 5 13V7L12 3Z"/><path d="M12 8V16M9 11H15" stroke-linecap="round"/></svg>`,
  on_turn_start: `<svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.9"><circle cx="12" cy="12" r="7"/><path d="M12 2V4M12 20V22M2 12H4M20 12H22M12 9V12L14.5 13.5" stroke-linecap="round"/></svg>`,
  on_status_applied: `<svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M10 3H14M11 3V8L6.5 16.2C5.8 17.5 6.7 19.2 8.2 19.2H15.8C17.3 19.2 18.2 17.5 17.5 16.2L13 8V3"/><path d="M8 14.5H16" stroke-linecap="round"/></svg>`,
  on_block_gained: `<svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M12 3L20 7V12.5C20 17 16.6 20.3 12 21.8C7.4 20.3 4 17 4 12.5V7L12 3Z"/><path d="M8.5 12L12 8.5L15.5 12L12 15.5Z"/></svg>`,
  on_kill: `<svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M7 4H17V9C17 12.2 14.8 14.5 12 14.5C9.2 14.5 7 12.2 7 9V4Z"/><path d="M12 14.5V20M8.5 20H15.5" stroke-linecap="round"/></svg>`,
  passive_modifier: `<svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.9"><path d="M12 3L14.6 8.5L20.5 9.3L16.2 13.5L17.3 19.5L12 16.6L6.7 19.5L7.8 13.5L3.5 9.3L9.4 8.5L12 3Z"/></svg>`
};

const gameData = {
  classesById: new Map(),
  classesList: [],
  defaultParty: [],
  minPartySize: 1,
  maxPartySize: 3,
  levelThresholds: [0, 35, 90, 165],
  evolutionLevel: 2,
  levelUpHpBonus: 4,
  skillsById: new Map(),
  enemiesById: new Map(),
  relicsById: new Map(),
  relicsList: [],
  floors: [],
  reviveHpRatio: 0.25,
  campfireHealRatio: 0.4,
  rewardRelicChoices: 3,
  sprites: null,
  achievements: []
};

const state = {
  loaded: false,
  mode: "explore", // "explore" | "combat"
  floorIndex: 0,
  floor: null,
  interactables: [],
  clearedEncounters: new Set(),
  activeEncounter: null,
  bossDefeated: false,
  // Broadcast / DCC Meta State
  viewers: 420,
  unlockedAchievements: new Set(),
  toastTimer: null,
  // Fog of War & Exploration Auto-Walk
  exploredTiles: new Set(),
  visibleTiles: new Set(),
  exploreWalkToken: 0,
  leaderTrail: [],
  // Run State
  relics: [],
  totalTurns: 0,
  rewardChoices: [],
  rewardReason: "",
  lastRevivedHeroes: [],
  inspectedRelicId: null,
  evolutionQueue: [],
  activeEvolutionHeroUid: null,
  // Combat State
  turn: 1,
  phase: "UPKEEP",
  ap: BASE_PARTY_AP,
  baseAp: BASE_PARTY_AP,
  selectedPartyIds: [],
  modalPartyDraft: [],
  heroes: [],
  minions: [],
  enemies: [], // active combat enemies (in explore mode, ambient room previews are computed)
  activeHeroUid: null,
  pendingSkill: null, // { heroUid, skillId }
  isBusy: false,
  outcome: null, // null | "victory" | "defeat"
  combatRunId: 0,
  // Transient resolution context
  lastEffectTarget: null,
  lastOverheal: 0,
  lastTriggerKiller: null,
  activePassiveLocks: new Set(),
  activeRelicLocks: new Set(),
  suppressDeathTriggers: false
};

const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function getRelicIcon(relic) {
  return RELIC_ICONS[relic?.trigger] || RELIC_ICONS.passive_modifier;
}

function manhattanDist(ax, ay, bx, by) {
  return Math.abs(ax - bx) + Math.abs(ay - by);
}

function chebyshevDist(ax, ay, bx, by) {
  return Math.max(Math.abs(ax - bx), Math.abs(ay - by));
}

/* ============================================================================
   1. DATA LOADING VIA RELATIVE FETCH
   ============================================================================ */

async function loadGameData() {
  const urls = [
    "./data/classes.json",
    "./data/skills.json",
    "./data/enemies.json",
    "./data/relics.json",
    "./data/floors.json",
    "./data/sprites.json",
    "./data/achievements.json"
  ];

  const responses = await Promise.all(urls.map((u) => fetch(u)));
  const failed = responses.find((res) => !res.ok);
  if (failed) {
    throw new Error(`Failed to load ${failed.url} (HTTP ${failed.status}).`);
  }

  const [
    classesJson,
    skillsJson,
    enemiesJson,
    relicsJson,
    floorsJson,
    spritesJson,
    achievementsJson
  ] = await Promise.all(responses.map((res) => res.json()));

  gameData.classesList = classesJson.classes || [];
  gameData.classesById = new Map(gameData.classesList.map((c) => [c.id, c]));
  gameData.defaultParty = classesJson.default_party || [
    "man_at_arms",
    "flash_elementalist",
    "bone_caller"
  ];
  gameData.minPartySize = Number(classesJson.min_party_size) || 1;
  gameData.maxPartySize = Number(classesJson.max_party_size) || 3;
  gameData.levelThresholds = classesJson.level_thresholds || [0, 35, 90, 165];
  gameData.evolutionLevel = Number(classesJson.evolution_level) || 2;
  gameData.levelUpHpBonus = Number(classesJson.level_up_hp_bonus) || 4;

  gameData.skillsById = new Map((skillsJson.skills || []).map((s) => [s.id, s]));
  gameData.enemiesById = new Map((enemiesJson.enemies || []).map((e) => [e.id, e]));
  gameData.relicsList = relicsJson.relics || [];
  gameData.relicsById = new Map(gameData.relicsList.map((r) => [r.id, r]));

  gameData.floors = floorsJson.floors || [];
  gameData.reviveHpRatio = Number(floorsJson.revive_hp_ratio) || 0.25;
  gameData.campfireHealRatio = Number(floorsJson.campfire_heal_ratio) || 0.4;
  gameData.rewardRelicChoices = Number(floorsJson.reward_relic_choices) || 3;

  gameData.sprites = spritesJson;
  gameData.achievements = achievementsJson.achievements || [];

  state.selectedPartyIds = [...gameData.defaultParty];
  state.loaded = true;
}

/* ============================================================================
   2. GRID GEOMETRY, PATHFINDING & FOG OF WAR
   ============================================================================ */

function isTileWalkable(x, y) {
  if (!state.floor) return false;
  const grid = state.floor.grid;
  if (y < 0 || y >= grid.length || x < 0 || x >= grid[0].length) return false;
  return grid[y][x] !== "#";
}

function getAllLivingGridUnits() {
  const list = [];
  state.heroes.forEach((h) => {
    if (h.hp > 0) list.push(h);
  });
  state.minions.forEach((m) => list.push(m));
  if (state.mode === "combat") {
    state.enemies.forEach((e) => {
      if (e.hp > 0) list.push(e);
    });
  }
  return list;
}

function isTileOccupied(x, y, ignoreUid = null) {
  return getAllLivingGridUnits().some(
    (u) => u.uid !== ignoreUid && u.x === x && u.y === y
  );
}

function findNearestFreeTile(startX, startY, ignoreUid = null, bounds = null) {
  const queue = [{ x: startX, y: startY }];
  const visited = new Set([`${startX},${startY}`]);

  while (queue.length > 0) {
    const cur = queue.shift();
    const withinBounds =
      !bounds ||
      (cur.x >= bounds.x1 && cur.x <= bounds.x2 && cur.y >= bounds.y1 && cur.y <= bounds.y2);

    if (withinBounds && isTileWalkable(cur.x, cur.y) && !isTileOccupied(cur.x, cur.y, ignoreUid)) {
      return cur;
    }

    const dirs = [
      [1, 0],
      [-1, 0],
      [0, 1],
      [0, -1]
    ];
    for (const [dx, dy] of dirs) {
      const nx = cur.x + dx;
      const ny = cur.y + dy;
      const key = `${nx},${ny}`;
      if (!visited.has(key) && isTileWalkable(nx, ny)) {
        visited.add(key);
        queue.push({ x: nx, y: ny });
      }
    }
  }
  return { x: startX, y: startY };
}

function findShortestPath(startX, startY, goalX, goalY, options = {}) {
  const { blockOccupied = false, ignoreUid = null, allowGoalOccupied = false } = options;
  const startKey = `${startX},${startY}`;
  const goalKey = `${goalX},${goalY}`;
  if (startKey === goalKey) return [];

  const queue = [{ x: startX, y: startY }];
  const parent = new Map([[startKey, null]]);

  while (queue.length > 0) {
    const cur = queue.shift();
    const dirs = [
      [1, 0],
      [-1, 0],
      [0, 1],
      [0, -1]
    ];

    for (const [dx, dy] of dirs) {
      const nx = cur.x + dx;
      const ny = cur.y + dy;
      const key = `${nx},${ny}`;
      if (parent.has(key)) continue;
      if (!isTileWalkable(nx, ny)) continue;

      const isGoal = key === goalKey;
      if (blockOccupied && !(isGoal && allowGoalOccupied) && isTileOccupied(nx, ny, ignoreUid)) {
        continue;
      }

      parent.set(key, cur);
      if (isGoal) {
        const path = [];
        let node = { x: nx, y: ny };
        while (node && `${node.x},${node.y}` !== startKey) {
          path.unshift(node);
          node = parent.get(`${node.x},${node.y}`);
        }
        return path;
      }
      queue.push({ x: nx, y: ny });
    }
  }
  return null;
}

function getReachableMoveTiles(unit) {
  const result = new Set();
  if (!unit || unit.hp <= 0 || state.mode !== "combat" || state.phase !== "PLAYER") return result;

  const canMove = !unit.freeMoveUsed || state.ap >= 1;
  if (!canMove) return result;

  const maxSteps = Math.max(1, Number(unit.moveRange) || 3);
  const startKey = `${unit.x},${unit.y}`;
  const dist = new Map([[startKey, 0]]);
  const queue = [{ x: unit.x, y: unit.y, d: 0 }];

  while (queue.length > 0) {
    const cur = queue.shift();
    if (cur.d >= maxSteps) continue;

    const dirs = [
      [1, 0],
      [-1, 0],
      [0, 1],
      [0, -1]
    ];
    for (const [dx, dy] of dirs) {
      const nx = cur.x + dx;
      const ny = cur.y + dy;
      const key = `${nx},${ny}`;
      if (dist.has(key)) continue;
      if (!isTileWalkable(nx, ny)) continue;
      if (isTileOccupied(nx, ny, unit.uid)) continue;

      dist.set(key, cur.d + 1);
      result.add(key);
      queue.push({ x: nx, y: ny, d: cur.d + 1 });
    }
  }
  return result;
}

function updateVisibility() {
  if (!state.floor) return;
  const grid = state.floor.grid;
  const rows = grid.length;
  const cols = grid[0].length;
  const radius = Number(state.floor.vision_radius) || 5;

  state.visibleTiles = new Set();

  const revealAround = (cx, cy, r) => {
    for (let gy = Math.max(0, cy - r); gy <= Math.min(rows - 1, cy + r); gy += 1) {
      for (let gx = Math.max(0, cx - r); gx <= Math.min(cols - 1, cx + r); gx += 1) {
        if (Math.hypot(gx - cx, gy - cy) <= r + 0.45) {
          const key = `${gx},${gy}`;
          state.visibleTiles.add(key);
          state.exploredTiles.add(key);
        }
      }
    }
  };

  getLivingHeroes().forEach((hero) => revealAround(hero.x, hero.y, radius));

  // Keep the entire active encounter room and its framing walls visible during combat
  if (state.mode === "combat" && state.activeEncounter?.bounds) {
    const b = state.activeEncounter.bounds;
    for (let gy = Math.max(0, b.y1 - 1); gy <= Math.min(rows - 1, b.y2 + 1); gy += 1) {
      for (let gx = Math.max(0, b.x1 - 1); gx <= Math.min(cols - 1, b.x2 + 1); gx += 1) {
        const key = `${gx},${gy}`;
        state.visibleTiles.add(key);
        state.exploredTiles.add(key);
      }
    }
  }
}

/* ============================================================================
   3. RUN INITIALIZATION & FREE EXPLORATION
   ============================================================================ */

function startNewRun() {
  state.combatRunId += 1;
  state.exploreWalkToken += 1;

  state.mode = "explore";
  state.floorIndex = 0;
  state.floor = gameData.floors[0];
  state.clearedEncounters = new Set();
  state.activeEncounter = null;
  state.bossDefeated = false;

  state.viewers = 420;
  state.unlockedAchievements = new Set();
  state.exploredTiles = new Set();
  state.visibleTiles = new Set();

  state.relics = [];
  state.totalTurns = 0;
  state.turn = 1;
  state.phase = "UPKEEP";
  state.ap = state.baseAp;
  state.rewardChoices = [];
  state.rewardReason = "";
  state.lastRevivedHeroes = [];
  state.inspectedRelicId = null;
  state.evolutionQueue = [];
  state.activeEvolutionHeroUid = null;
  state.minions = [];
  state.enemies = [];
  state.pendingSkill = null;
  state.isBusy = false;
  state.outcome = null;

  state.interactables = (state.floor.interactables || []).map((item) => ({
    ...item,
    used: false
  }));

  const spawn = state.floor.spawn || { x: 2, y: 2 };
  state.leaderTrail = [
    { x: spawn.x, y: spawn.y },
    { x: Math.max(1, spawn.x - 1), y: spawn.y },
    { x: spawn.x, y: Math.max(1, spawn.y - 1) }
  ];

  state.heroes = state.selectedPartyIds.map((classId, index) => {
    const cls = gameData.classesById.get(classId);
    if (!cls) throw new Error(`Unknown class id "${classId}".`);

    const cooldowns = {};
    cls.skills.forEach((skillId) => {
      cooldowns[skillId] = 0;
    });

    const pos = state.leaderTrail[index] || spawn;

    return {
      uid: `hero_${index}`,
      team: "hero",
      classId: cls.id,
      baseName: cls.name,
      name: cls.name,
      title: cls.title || "",
      evolutionId: null,
      spriteId: cls.id,
      level: 1,
      xp: 0,
      hp: cls.max_hp,
      maxHp: cls.max_hp,
      moveRange: Number(cls.move_range) || 3,
      freeMoveUsed: false,
      block: 0,
      statuses: {},
      skills: [...cls.skills],
      cooldowns,
      passive: cls.passive,
      x: pos.x,
      y: pos.y
    };
  });

  state.activeHeroUid = state.heroes[0]?.uid || null;

  updateVisibility();
  if (window.IsoRenderer) {
    window.IsoRenderer.focusOnTile(spawn.x, spawn.y, true);
  }

  closeRewardModal();
  closeEvolutionModal();
  closeOutcomeModal();
  clearCombatLog();

  appendLog(
    `LIVE BROADCAST — ${state.floor.name}: ${state.floor.subtitle}`,
    "system"
  );
  appendLog(
    `Party deployed (${state.heroes.map((h) => h.name).join(", ")}). Explore freely with WASD / Arrows / Tap — combat shifts seamlessly to the isometric grid!`,
    "normal"
  );

  renderAll();
}

function getPartyLeader() {
  return getLivingHeroes()[0] || state.heroes[0] || null;
}

function positionFollowersAndPetsAfterLeaderMove(prevLeaderX, prevLeaderY) {
  const livingHeroes = getLivingHeroes();
  const leader = livingHeroes[0];
  if (!leader) return;

  // Record previous positions so companions and assigned pets trail naturally
  const prevHeroPositions = new Map();
  livingHeroes.forEach((h) => prevHeroPositions.set(h.uid, { x: h.x, y: h.y }));
  prevHeroPositions.set(leader.uid, { x: prevLeaderX, y: prevLeaderY });

  let leadPrev = { x: prevLeaderX, y: prevLeaderY };
  for (let i = 1; i < livingHeroes.length; i += 1) {
    const companion = livingHeroes[i];
    const oldPos = { x: companion.x, y: companion.y };
    if (isTileWalkable(leadPrev.x, leadPrev.y)) {
      companion.x = leadPrev.x;
      companion.y = leadPrev.y;
    }
    leadPrev = oldPos;
  }

  // Pets / Summons follow right behind their assigned owner hero
  const petsByOwner = new Map();
  state.minions.forEach((minion) => {
    const ownerKey = minion.ownerUid || leader.uid;
    if (!petsByOwner.has(ownerKey)) petsByOwner.set(ownerKey, []);
    petsByOwner.get(ownerKey).push(minion);
  });

  petsByOwner.forEach((pets, ownerUid) => {
    const owner = state.heroes.find((h) => h.uid === ownerUid && h.hp > 0) || leader;
    let anchor = prevHeroPositions.get(owner.uid) || { x: owner.x, y: owner.y };
    pets.forEach((pet) => {
      const oldPetPos = { x: pet.x, y: pet.y };
      if (manhattanDist(pet.x, pet.y, owner.x, owner.y) > 1 && isTileWalkable(anchor.x, anchor.y)) {
        pet.x = anchor.x;
        pet.y = anchor.y;
      }
      anchor = oldPetPos;
    });
  });
}

function stepExploration(dx, dy) {
  if (state.mode !== "explore" || state.isBusy || state.outcome || isAnyModalOpen()) return false;
  const leader = getPartyLeader();
  if (!leader) return false;

  const nx = leader.x + dx;
  const ny = leader.y + dy;
  if (!isTileWalkable(nx, ny)) return false;

  const prevX = leader.x;
  const prevY = leader.y;
  leader.x = nx;
  leader.y = ny;

  positionFollowersAndPetsAfterLeaderMove(prevX, prevY);
  updateVisibility();

  if (window.IsoRenderer) {
    window.IsoRenderer.focusOnTile(leader.x, leader.y, false);
  }

  // Check interactables (Sponsor Box, Safe Room Campfire, World Humor Prop)
  const hitItem = state.interactables.find((it) => it.x === nx && it.y === ny && !it.used);
  if (hitItem) {
    handleInteractable(hitItem);
    renderAll();
    return true;
  }

  // Check Stairwell Down to Floor 2
  if (state.floor.stairs && nx === state.floor.stairs.x && ny === state.floor.stairs.y) {
    if (state.bossDefeated) {
      state.outcome = "victory";
      openOutcomeModal("victory");
    } else {
      appendLog(
        "The Stairwell Down is sealed by broadcast security! Defeat the Crypt Lord in the Sanctum of Ash first.",
        "status"
      );
      window.IsoRenderer?.spawnFloater(nx, ny, "Boss Locked!", "#e05a47");
    }
    renderAll();
    return true;
  }

  // Check Encounter Zone Triggers
  const triggered = findTriggeredEncounter(nx, ny);
  if (triggered) {
    enterGridCombat(triggered);
    return true;
  }

  renderAll();
  return true;
}

async function autoWalkExplorationTo(targetX, targetY) {
  if (state.mode !== "explore" || state.isBusy || state.outcome || isAnyModalOpen()) return;
  const leader = getPartyLeader();
  if (!leader) return;

  const path = findShortestPath(leader.x, leader.y, targetX, targetY, {
    blockOccupied: false
  });
  if (!path || path.length === 0) return;

  state.exploreWalkToken += 1;
  const token = state.exploreWalkToken;

  for (const step of path) {
    if (token !== state.exploreWalkToken || state.mode !== "explore" || isAnyModalOpen()) break;
    const dx = step.x - leader.x;
    const dy = step.y - leader.y;
    stepExploration(dx, dy);
    if (state.mode !== "explore" || isAnyModalOpen()) break;
    await delay(115);
  }
}

function handleInteractable(item) {
  item.used = true;
  if (item.viewers_bonus) {
    addViewers(item.viewers_bonus);
  }
  if (item.xp_reward) {
    awardPartyXp(item.xp_reward, item.name);
  }

  if (item.kind === "prop") {
    appendLog(`[Inspect] ${item.name}: ${item.text}`, "broadcast");
    window.IsoRenderer?.spawnFloater(item.x, item.y, `+${item.xp_reward || 10} XP`, "#7eb2a8");
    processPendingEvolutionModal();
    return;
  }

  if (item.kind === "campfire") {
    const healed = [];
    state.heroes.forEach((hero) => {
      if (hero.hp <= 0) {
        hero.hp = Math.max(1, Math.round(hero.maxHp * gameData.reviveHpRatio));
      }
      const amt = Math.round(hero.maxHp * gameData.campfireHealRatio);
      const before = hero.hp;
      hero.hp = Math.min(hero.maxHp, hero.hp + amt);
      healed.push(`${hero.name} +${hero.hp - before} HP`);
    });
    appendLog(`[Safe Room] ${item.name}: ${item.text} (${healed.join(", ")})`, "heal");
    window.IsoRenderer?.spawnFloater(item.x, item.y, "Rested +40% HP", "#52b788");
    processPendingEvolutionModal();
    return;
  }

  if (item.kind === "sponsor_box") {
    appendLog(`[Sponsor Box] ${item.name}: ${item.text}`, "relic");
    triggerAchievement("on_sponsor_box");
    state.rewardChoices = pickRandomUnownedRelics(gameData.rewardRelicChoices);
    state.rewardReason = `${item.name} opened! Draft 1 Relic or Rest at Campfire.`;
    openRewardModal();
  }
}

function findTriggeredEncounter(x, y) {
  if (!state.floor?.encounters) return null;
  for (const enc of state.floor.encounters) {
    if (state.clearedEncounters.has(enc.id)) continue;
    const hitTrigger = (enc.trigger_tiles || []).some((t) => t.x === x && t.y === y);
    const nearSpawn = (enc.spawns || []).some((sp) => chebyshevDist(x, y, sp.x, sp.y) <= 2);
    if (hitTrigger || nearSpawn) return enc;
  }
  return null;
}

function getAmbientFloorEnemies() {
  if (!state.floor?.encounters) return [];
  const list = [];
  state.floor.encounters.forEach((enc) => {
    if (state.clearedEncounters.has(enc.id)) return;
    enc.spawns.forEach((sp, idx) => {
      const tmpl = gameData.enemiesById.get(sp.enemy_id);
      if (!tmpl) return;
      list.push({
        uid: `preview_${enc.id}_${idx}`,
        team: "enemy",
        enemyId: tmpl.id,
        spriteId: tmpl.id,
        name: tmpl.name,
        isBoss: Boolean(tmpl.is_boss),
        hp: tmpl.max_hp,
        maxHp: tmpl.max_hp,
        block: 0,
        statuses: {},
        x: sp.x,
        y: sp.y
      });
    });
  });
  return list;
}

/* ============================================================================
   4. TRANSITION INTO ISOMETRIC GRID COMBAT
   ============================================================================ */

function enterGridCombat(encounter) {
  state.exploreWalkToken += 1;
  state.combatRunId += 1;
  const runId = state.combatRunId;

  state.mode = "combat";
  state.activeEncounter = encounter;
  state.turn = 1;
  state.totalTurns += 1;
  state.phase = "UPKEEP";
  state.ap = state.baseAp;
  state.pendingSkill = null;
  state.isBusy = false;
  state.lastEffectTarget = null;
  state.lastOverheal = 0;
  state.lastTriggerKiller = null;
  state.activePassiveLocks.clear();
  state.activeRelicLocks.clear();
  state.suppressDeathTriggers = false;

  // Build encounter enemies on their exact floor tiles
  const counts = {};
  encounter.spawns.forEach((s) => {
    counts[s.enemy_id] = (counts[s.enemy_id] || 0) + 1;
  });
  const seen = {};

  state.enemies = encounter.spawns.map((sp, idx) => {
    const tmpl = gameData.enemiesById.get(sp.enemy_id);
    seen[sp.enemy_id] = (seen[sp.enemy_id] || 0) + 1;
    const suffix = counts[sp.enemy_id] > 1 ? ` ${String.fromCharCode(64 + seen[sp.enemy_id])}` : "";
    return {
      uid: `enemy_${idx}`,
      team: "enemy",
      enemyId: tmpl.id,
      spriteId: tmpl.id,
      name: `${tmpl.name}${suffix}`,
      isBoss: Boolean(tmpl.is_boss),
      hp: tmpl.max_hp,
      maxHp: tmpl.max_hp,
      xpReward: Number(tmpl.xp_reward) || 20,
      moveRange: Number(tmpl.move_range) || 3,
      block: 0,
      gainedBlockThisPhase: false,
      statuses: {},
      intentPattern: tmpl.intent_pattern,
      intentIndex: 0,
      telegraphedIntent: null,
      x: sp.x,
      y: sp.y
    };
  });

  // Deploy all living heroes & their pets onto distinct walkable tiles near the leader
  const leader = getPartyLeader();
  const anchorX = leader ? leader.x : encounter.bounds.x1;
  const anchorY = leader ? leader.y : encounter.bounds.y1;

  state.heroes.forEach((hero) => {
    hero.block = 0;
    hero.statuses = {};
    hero.freeMoveUsed = false;
    Object.keys(hero.cooldowns).forEach((sid) => {
      hero.cooldowns[sid] = 0;
    });
  });

  // Ensure every living hero & minion sits on an unoccupied walkable tile
  const livingHeroes = getLivingHeroes();
  livingHeroes.forEach((hero, i) => {
    if (i === 0) {
      if (isTileOccupied(hero.x, hero.y, hero.uid)) {
        const spot = findNearestFreeTile(anchorX, anchorY, hero.uid);
        hero.x = spot.x;
        hero.y = spot.y;
      }
    } else {
      const spot = findNearestFreeTile(anchorX, anchorY, hero.uid);
      hero.x = spot.x;
      hero.y = spot.y;
    }
  });

  state.minions.forEach((minion) => {
    const owner = state.heroes.find((h) => h.uid === minion.ownerUid && h.hp > 0) || livingHeroes[0];
    const spot = findNearestFreeTile(owner.x, owner.y, minion.uid);
    minion.x = spot.x;
    minion.y = spot.y;
  });

  state.activeHeroUid = livingHeroes[0]?.uid || null;
  updateVisibility();

  // Frame the center of the encounter room smoothly on camera
  if (window.IsoRenderer && encounter.bounds) {
    const cx = (encounter.bounds.x1 + encounter.bounds.x2) / 2;
    const cy = (encounter.bounds.y1 + encounter.bounds.y2) / 2;
    window.IsoRenderer.focusOnTile(cx, cy, false);
  }

  const tag = ROOM_TYPE_LABELS[encounter.type] || encounter.type;
  appendLog(`=== COMBAT GRID ENGAGED: ${encounter.name} (${tag}) ===`, "system");
  triggerAchievement("on_combat_engaged");

  renderAll();
  runUpkeepPhase(runId);
}

/* ============================================================================
   5. XP, LEVELING, BRANCHING CLASS EVOLUTION & SYSTEM AI ACHIEVEMENTS
   ============================================================================ */

function addViewers(delta) {
  state.viewers = Math.max(0, state.viewers + Math.floor(delta));
}

function getNextLevelThreshold(level) {
  return gameData.levelThresholds[level] || null;
}

function awardPartyXp(amount, sourceLabel = "") {
  const xpGain = Math.max(0, Math.floor(amount));
  if (xpGain <= 0) return;

  state.heroes.forEach((hero) => {
    hero.xp += xpGain;
    let leveled = false;

    while (true) {
      const nextThreshold = getNextLevelThreshold(hero.level);
      if (nextThreshold === null || hero.xp < nextThreshold) break;

      hero.level += 1;
      hero.maxHp += gameData.levelUpHpBonus;
      if (hero.hp > 0) {
        hero.hp = Math.min(hero.maxHp, hero.hp + gameData.levelUpHpBonus);
      }
      leveled = true;

      appendLog(
        `LEVEL UP! ${hero.name} reaches Level ${hero.level} (+${gameData.levelUpHpBonus} Max HP)!`,
        "ap"
      );
      window.IsoRenderer?.spawnFloater(hero.x, hero.y, `LEVEL ${hero.level}!`, "#f6cf78");

      if (
        hero.level >= gameData.evolutionLevel &&
        !hero.evolutionId &&
        !state.evolutionQueue.includes(hero.uid)
      ) {
        const cls = gameData.classesById.get(hero.classId);
        if (cls?.evolutions && cls.evolutions.length > 0) {
          state.evolutionQueue.push(hero.uid);
        }
      }
    }

    if (!leveled && hero.hp > 0 && sourceLabel) {
      window.IsoRenderer?.spawnFloater(hero.x, hero.y, `+${xpGain} XP`, "#d6a24a");
    }
  });
}

function processPendingEvolutionModal() {
  if (state.mode === "combat" || isAnyModalOpen()) return;
  if (state.evolutionQueue.length === 0) return;
  const nextUid = state.evolutionQueue.shift();
  const hero = state.heroes.find((h) => h.uid === nextUid);
  if (!hero || hero.evolutionId) {
    processPendingEvolutionModal();
    return;
  }
  openEvolutionModal(hero);
}

function applyHeroEvolution(heroUid, evolutionId) {
  const hero = state.heroes.find((h) => h.uid === heroUid);
  if (!hero || hero.evolutionId) return;
  const cls = gameData.classesById.get(hero.classId);
  const evo = (cls?.evolutions || []).find((e) => e.id === evolutionId);
  if (!evo) return;

  hero.evolutionId = evo.id;
  hero.spriteId = evo.id;
  hero.name = evo.name;
  hero.title = evo.title || hero.title;
  hero.maxHp += Number(evo.hp_bonus) || 0;
  hero.hp = Math.min(hero.maxHp, hero.hp + (Number(evo.hp_bonus) || 0));
  hero.moveRange += Number(evo.move_bonus) || 0;

  if (evo.unlock_skill && !hero.skills.includes(evo.unlock_skill)) {
    hero.skills.push(evo.unlock_skill);
    hero.cooldowns[evo.unlock_skill] = 0;
  }

  const newSkill = gameData.skillsById.get(evo.unlock_skill);
  appendLog(
    `CLASS EVOLVED! ${cls.name} promoted to ${evo.name} (+${evo.hp_bonus} HP, unlocked ${
      newSkill ? newSkill.name : evo.unlock_skill
    })!`,
    "relic"
  );
  window.IsoRenderer?.spawnFloater(hero.x, hero.y, `EVOLVED: ${evo.name}`, "#f6cf78");

  closeEvolutionModal();
  triggerAchievement("on_class_evolved");
  renderAll();

  // Check if another party member also leveled up and awaits branching evolution
  processPendingEvolutionModal();
}

function triggerAchievement(triggerName) {
  const match = gameData.achievements.find(
    (ach) => ach.trigger === triggerName && !state.unlockedAchievements.has(ach.id)
  );
  if (!match) return;

  state.unlockedAchievements.add(match.id);
  if (match.viewers_bonus) addViewers(match.viewers_bonus);
  if (match.xp_bonus) awardPartyXp(match.xp_bonus);

  appendLog(`[SYSTEM AI] ${match.title} — ${match.description}`, "broadcast");
  showAchievementToast(match);
}

function showAchievementToast(ach) {
  const toast = document.getElementById("ai-toast");
  const titleEl = document.getElementById("ai-toast-title");
  const descEl = document.getElementById("ai-toast-desc");
  const bonusEl = document.getElementById("ai-toast-bonus");
  if (!toast || !titleEl || !descEl) return;

  titleEl.textContent = ach.title;
  descEl.textContent = ach.description;
  if (bonusEl) {
    bonusEl.textContent = `+${ach.xp_bonus || 0} XP  •  +${ach.viewers_bonus || 0} Viewers`;
  }

  toast.hidden = false;
  toast.classList.remove("is-visible");
  void toast.offsetWidth;
  toast.classList.add("is-visible");

  if (state.toastTimer) clearTimeout(state.toastTimer);
  state.toastTimer = setTimeout(() => {
    toast.classList.remove("is-visible");
    setTimeout(() => {
      toast.hidden = true;
    }, 260);
  }, 4600);
}

/* ============================================================================
   6. RELIC ENGINE & PASSIVE MODIFIERS
   ============================================================================ */

function hasRelic(relicId) {
  return state.relics.some((r) => r.id === relicId);
}

function getMinionBonusAttack(unitId = "skeleton") {
  let bonus = 0;
  for (const relic of state.relics) {
    if (relic.trigger !== "passive_modifier" || !relic.modifier) continue;
    if (relic.modifier.stat !== "minion_attack") continue;
    if (relic.modifier.unit && relic.modifier.unit !== unitId) continue;
    bonus += Number(relic.modifier.flat_bonus) || 0;
  }
  return bonus;
}

function getEffectiveMinionAttack(minion) {
  return (Number(minion.attack) || 4) + getMinionBonusAttack(minion.unitId);
}

function triggerRelics(triggerName, context = {}) {
  if (state.relics.length === 0) return;

  for (const relic of state.relics) {
    if (relic.trigger !== triggerName || !relic.effect) continue;
    if (state.activeRelicLocks.has(relic.id)) continue;

    if (relic.condition?.status && relic.condition.status !== context.status) {
      continue;
    }

    const savedTarget = state.lastEffectTarget;
    const savedOverheal = state.lastOverheal;
    const savedKiller = state.lastTriggerKiller;

    state.activeRelicLocks.add(relic.id);
    try {
      const defaultTarget = context.target || context.killer || context.unit || null;
      state.lastEffectTarget = defaultTarget;
      state.lastTriggerKiller = context.killer || null;

      appendLog(`[Relic] ${relic.name}: ${relic.description}`, "relic");
      pulseRelicChip(relic.id);

      const relicSource = {
        uid: `relic_${relic.id}`,
        name: relic.name,
        team: "relic",
        statuses: {},
        x: getPartyLeader()?.x ?? 0,
        y: getPartyLeader()?.y ?? 0
      };
      resolveEffect(relicSource, defaultTarget, relic.effect);
    } finally {
      state.activeRelicLocks.delete(relic.id);
      state.lastEffectTarget = savedTarget;
      state.lastOverheal = savedOverheal;
      state.lastTriggerKiller = savedKiller;
    }
  }
}

function pickRandomUnownedRelics(count) {
  const pool = gameData.relicsList.filter((relic) => !hasRelic(relic.id));
  const copy = [...pool];
  for (let i = copy.length - 1; i > 0; i -= 1) {
    const j = Math.floor(Math.random() * (i + 1));
    [copy[i], copy[j]] = [copy[j], copy[i]];
  }
  return copy.slice(0, count);
}

function reviveFallenHeroesPostRoom() {
  const revived = [];
  state.heroes.forEach((hero) => {
    hero.block = 0;
    hero.statuses = {};
    if (hero.hp <= 0) {
      const reviveHp = Math.max(1, Math.round(hero.maxHp * gameData.reviveHpRatio));
      hero.hp = reviveHp;
      revived.push(`${hero.name} (${reviveHp} HP)`);
    }
  });
  state.lastRevivedHeroes = revived;
  if (revived.length > 0) {
    appendLog(
      `Fallen crawlers revived at ${Math.round(gameData.reviveHpRatio * 100)}% Max HP: ${revived.join(", ")}.`,
      "heal"
    );
  }
}

/* ============================================================================
   7. ATOMIC EFFECT RESOLVER — resolveEffect(source, target, effect)
   ============================================================================ */

function getLivingHeroes() {
  return state.heroes.filter((h) => h.hp > 0);
}

function getLivingEnemies() {
  return state.enemies.filter((e) => e.hp > 0);
}

function getTauntingHeroes() {
  return getLivingHeroes().filter((h) => (h.statuses.taunt || 0) > 0);
}

function chooseHeroTarget(rule, preferredUid = null) {
  const living = getLivingHeroes();
  if (living.length === 0) return null;

  const taunters = getTauntingHeroes();
  if (taunters.length > 0) {
    if (preferredUid) {
      const preferredTaunter = taunters.find((h) => h.uid === preferredUid);
      if (preferredTaunter) return preferredTaunter;
    }
    return taunters[0];
  }

  if (preferredUid) {
    const preferred = living.find((h) => h.uid === preferredUid);
    if (preferred) return preferred;
  }

  if (rule === "front_hero") return living[0];
  return living[Math.floor(Math.random() * living.length)];
}

function resolveTargetUnit(source, target, effect) {
  const spec = effect.target;
  if (!spec || spec === "explicit") return target;
  if (spec === "self") return source;
  if (spec === "same_target") return state.lastEffectTarget || target;
  if (spec === "killer") return state.lastTriggerKiller || target;
  if (spec === "random_ally") {
    const living = getLivingHeroes();
    return living.length > 0 ? living[Math.floor(Math.random() * living.length)] : null;
  }
  if (spec === "random_enemy") {
    const living = getLivingEnemies();
    return living.length > 0 ? living[Math.floor(Math.random() * living.length)] : null;
  }
  if (spec === "front_hero") return chooseHeroTarget("front_hero");
  if (spec === "random_hero") return chooseHeroTarget("random_hero");
  return target;
}

function computeAttackDamage(source, target, effect) {
  let dmg = Number(effect.value) || 0;

  if (effect.bonus_if_target_has && target?.statuses) {
    const required = Array.isArray(effect.bonus_if_target_has)
      ? effect.bonus_if_target_has
      : [effect.bonus_if_target_has];
    const hasCondition = required.some((statusKey) => (target.statuses[statusKey] || 0) > 0);
    if (hasCondition) {
      dmg *= Number(effect.bonus_multiplier) || 1;
    }
  }

  if (source?.statuses && (source.statuses.bless || 0) > 0) {
    dmg += 3;
  }

  if (target?.statuses && (target.statuses.vulnerable || 0) > 0) {
    dmg = Math.floor(dmg * 1.5);
  }

  return Math.max(0, Math.floor(dmg));
}

function inflictRawDamage(source, target, rawDamage, options = {}) {
  if (!target || target.hp <= 0) return;
  const amount = Math.max(0, Math.floor(rawDamage));

  let remaining = amount;
  let absorbed = 0;

  if (!options.bypassBlock && target.block > 0 && remaining > 0) {
    absorbed = Math.min(target.block, remaining);
    target.block -= absorbed;
    remaining -= absorbed;
  }

  const prevHp = target.hp;
  target.hp = Math.max(0, target.hp - remaining);

  window.IsoRenderer?.triggerHit(target.uid);
  if (remaining > 0) {
    window.IsoRenderer?.spawnFloater(
      target.x,
      target.y,
      `-${remaining}`,
      options.color || (target.team === "hero" ? "#f28479" : "#f6cf78")
    );
  } else if (absorbed > 0) {
    window.IsoRenderer?.spawnFloater(target.x, target.y, "Blocked", "#7ec4f2");
  }

  const sourceLabel = options.label || source?.name || "Effect";
  const blockSuffix = absorbed > 0 ? ` (${absorbed} blocked)` : "";
  appendLog(
    `${sourceLabel} deals ${remaining} dmg to ${target.name}${blockSuffix}.`,
    target.team === "hero" ? "enemy-hit" : "damage"
  );

  if (prevHp > 0 && target.hp === 0) {
    handleUnitDeath(source, target);
  }
}

function handleUnitDeath(killer, victim) {
  victim.block = 0;
  victim.statuses = {};
  appendLog(`${victim.name} falls!`, "death");

  if (victim.team === "hero" && state.activeHeroUid === victim.uid) {
    const nextLiving = getLivingHeroes()[0];
    state.activeHeroUid = nextLiving ? nextLiving.uid : null;
  }

  if (victim.team === "enemy") {
    addViewers(victim.isBoss ? 600 : 120);
    if (victim.xpReward) {
      awardPartyXp(victim.xpReward, victim.name);
    }
    triggerAchievement("on_first_kill");
  }

  if (state.suppressDeathTriggers) return;

  if (killer && killer.team === "hero" && victim.team === "enemy" && killer.hp > 0) {
    triggerHeroPassive(killer, "on_kill", victim);
    triggerRelics("on_kill", { killer, victim, target: killer });
  }

  state.heroes.forEach((hero) => {
    if (hero.hp > 0 && hero.passive?.trigger === "on_any_death") {
      triggerHeroPassive(hero, "on_any_death", victim);
    }
  });
}

function triggerHeroPassive(hero, triggerType, contextTarget) {
  if (!hero || hero.hp <= 0 || !hero.passive) return;
  if (hero.passive.trigger !== triggerType) return;

  const lockKey = `${hero.uid}:${triggerType}`;
  if (state.activePassiveLocks.has(lockKey)) return;

  const savedTarget = state.lastEffectTarget;
  const savedOverheal = state.lastOverheal;

  state.activePassiveLocks.add(lockKey);
  try {
    state.lastEffectTarget = contextTarget || hero;
    appendLog(`[Passive] ${hero.name} — ${hero.passive.name}: ${hero.passive.description}`, "passive");
    resolveEffect(hero, contextTarget || hero, hero.passive.effect);
  } finally {
    state.activePassiveLocks.delete(lockKey);
    state.lastEffectTarget = savedTarget;
    state.lastOverheal = savedOverheal;
  }
}

function resolveEffect(source, target, effect) {
  if (!effect || !effect.type) return;

  if (effect.target === "all_enemies") {
    getLivingEnemies().forEach((enemy) => {
      resolveEffect(source, enemy, { ...effect, target: "explicit" });
    });
    return;
  }

  if (effect.target === "all_heroes") {
    getLivingHeroes().forEach((hero) => {
      resolveEffect(source, hero, { ...effect, target: "explicit" });
    });
    return;
  }

  const resolvedTarget = resolveTargetUnit(source, target, effect);

  switch (effect.type) {
    case "damage": {
      if (!resolvedTarget || resolvedTarget.hp <= 0) return;
      state.lastEffectTarget = resolvedTarget;
      const finalDamage = computeAttackDamage(source, resolvedTarget, effect);
      inflictRawDamage(source, resolvedTarget, finalDamage);
      break;
    }

    case "block": {
      if (!resolvedTarget || resolvedTarget.hp <= 0) return;
      const rawAmount =
        effect.value === "overheal" || effect.value === "overheal_amount"
          ? state.lastOverheal
          : Number(effect.value) || 0;
      const amount = Math.max(0, Math.floor(rawAmount));
      if (amount <= 0) return;

      resolvedTarget.block += amount;
      if (resolvedTarget.team === "enemy" && state.phase === "ENEMY") {
        resolvedTarget.gainedBlockThisPhase = true;
      }

      window.IsoRenderer?.spawnFloater(resolvedTarget.x, resolvedTarget.y, `+${amount} Block`, "#7ec4f2");
      appendLog(`${resolvedTarget.name} gains ${amount} Block.`, "block");

      if (resolvedTarget.team === "hero") {
        triggerHeroPassive(resolvedTarget, "on_block_gained", resolvedTarget);
        triggerRelics("on_block_gained", {
          unit: resolvedTarget,
          target: resolvedTarget,
          value: amount
        });
      }
      break;
    }

    case "heal": {
      if (!resolvedTarget || resolvedTarget.hp <= 0) return;
      const rawHeal = Math.max(0, Math.floor(Number(effect.value) || 0));
      const missingHp = Math.max(0, resolvedTarget.maxHp - resolvedTarget.hp);
      const actualHeal = Math.min(rawHeal, missingHp);
      const overheal = Math.max(0, rawHeal - actualHeal);

      resolvedTarget.hp += actualHeal;
      state.lastEffectTarget = resolvedTarget;
      state.lastOverheal = overheal;

      if (actualHeal > 0) {
        window.IsoRenderer?.spawnFloater(resolvedTarget.x, resolvedTarget.y, `+${actualHeal} HP`, "#52b788");
      } else if (overheal > 0) {
        window.IsoRenderer?.spawnFloater(resolvedTarget.x, resolvedTarget.y, `Overheal +${overheal}`, "#52b788");
      }

      appendLog(
        `${source.name} heals ${resolvedTarget.name} for ${actualHeal} HP${
          overheal > 0 ? ` (${overheal} overheal)` : ""
        }.`,
        "heal"
      );

      if (overheal > 0 && source?.team === "hero") {
        triggerHeroPassive(source, "on_overheal", resolvedTarget);
      }
      break;
    }

    case "apply_status": {
      if (!resolvedTarget || resolvedTarget.hp <= 0) return;
      const statusKey = effect.status;
      const stacks = Math.max(0, Math.floor(Number(effect.value) || 0));
      if (!statusKey || stacks <= 0) return;

      resolvedTarget.statuses[statusKey] = (resolvedTarget.statuses[statusKey] || 0) + stacks;
      state.lastEffectTarget = resolvedTarget;

      const meta = STATUS_DEFINITIONS[statusKey];
      const label = meta ? meta.label : statusKey;
      window.IsoRenderer?.spawnFloater(resolvedTarget.x, resolvedTarget.y, `+${stacks} ${label}`, "#f2a65a");
      appendLog(`${resolvedTarget.name} gains ${stacks} ${label}.`, "status");

      if (source?.team === "hero") {
        triggerHeroPassive(source, "on_status_applied", resolvedTarget);
        triggerRelics("on_status_applied", {
          source,
          target: resolvedTarget,
          status: statusKey,
          value: stacks
        });
      }
      break;
    }

    case "detonate_status": {
      if (!resolvedTarget || resolvedTarget.hp <= 0) return;
      const statusKey = effect.status;
      const stacks = resolvedTarget.statuses[statusKey] || 0;
      if (stacks <= 0) return;

      delete resolvedTarget.statuses[statusKey];
      const dmgPerStack = Number(effect.damage_per_stack) || 0;
      const detonateDamage = stacks * dmgPerStack;
      const meta = STATUS_DEFINITIONS[statusKey];
      const label = meta ? meta.label : statusKey;

      addViewers(160);
      triggerAchievement("on_detonate");

      appendLog(
        `${source.name} detonates ${stacks} ${label} on ${resolvedTarget.name} for ${detonateDamage} damage!`,
        "damage"
      );
      inflictRawDamage(source, resolvedTarget, detonateDamage, {
        label: `${label} Detonation`,
        color: "#f28444"
      });
      break;
    }

    case "summon": {
      const maxCount = Number(effect.max_count) || 3;
      if (state.minions.length >= maxCount) {
        appendLog(`${source.name} cannot summon another Skeleton (max ${maxCount} active).`, "muted");
        return;
      }

      const ownerHero =
        source?.team === "hero"
          ? source
          : state.heroes.find((h) => h.classId === "bone_caller" && h.hp > 0) || getPartyLeader();

      const spawnSpot = ownerHero
        ? findNearestFreeTile(ownerHero.x, ownerHero.y)
        : { x: 2, y: 2 };

      const minion = {
        uid: `minion_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
        team: "minion",
        unitId: effect.unit || "skeleton",
        spriteId: effect.unit || "skeleton",
        name: effect.name || "Skeleton",
        attack: Number(effect.attack) || 4,
        ownerUid: ownerHero ? ownerHero.uid : null,
        x: spawnSpot.x,
        y: spawnSpot.y
      };
      state.minions.push(minion);

      const effectiveAtk = getEffectiveMinionAttack(minion);
      window.IsoRenderer?.spawnFloater(minion.x, minion.y, `+${minion.name}`, "#a3d4cb");
      appendLog(
        `${source.name} summons a ${minion.name} pet (${effectiveAtk} ATK) following ${
          ownerHero ? ownerHero.name : "Party"
        } [${state.minions.length}/${maxCount}].`,
        "summon"
      );
      triggerAchievement("on_summon");
      break;
    }

    case "sacrifice_minion": {
      const count = Math.max(1, Math.floor(Number(effect.value ?? effect.count) || 1));
      let sacrificed = 0;
      state.suppressDeathTriggers = true;
      try {
        for (let i = 0; i < count; i += 1) {
          if (state.minions.length > 0) {
            const popped = state.minions.pop();
            window.IsoRenderer?.spawnFloater(popped.x, popped.y, "Shattered!", "#e57642");
            sacrificed += 1;
          }
        }
      } finally {
        state.suppressDeathTriggers = false;
      }
      if (sacrificed > 0) {
        appendLog(`${source.name} sacrifices ${sacrificed} Skeleton pet!`, "summon");
      }
      break;
    }

    case "gain_ap": {
      const gain = Math.max(0, Math.floor(Number(effect.value) || 0));
      if (gain <= 0) return;
      state.ap += gain;
      appendLog(`Party gains +${gain} AP (${state.ap} AP available).`, "ap");
      break;
    }

    default:
      console.warn(`Unhandled atomic effect type: "${effect.type}"`, effect);
  }
}

/* ============================================================================
   8. STRICT 4-PHASE GRID COMBAT LOOP
   1. UPKEEP -> 2. PLAYER -> 3. MINION -> 4. ENEMY
   ============================================================================ */

function checkCombatOutcome() {
  if (state.mode !== "combat" || state.outcome) return true;

  const heroesAlive = getLivingHeroes().length > 0;
  const enemiesAlive = getLivingEnemies().length > 0;

  if (!enemiesAlive) {
    const enc = state.activeEncounter;
    state.isBusy = false;
    state.pendingSkill = null;
    if (enc) {
      state.clearedEncounters.add(enc.id);
    }

    const isBoss = enc?.type === "boss";
    appendLog(`Encounter Cleared: ${enc?.name || "Room"} on Turn ${state.turn}!`, "system");

    reviveFallenHeroesPostRoom();
    state.mode = "explore";
    state.activeEncounter = null;
    state.enemies = [];

    const leader = getPartyLeader();
    if (leader && window.IsoRenderer) {
      window.IsoRenderer.focusOnTile(leader.x, leader.y, false);
    }
    updateVisibility();

    if (isBoss) {
      state.bossDefeated = true;
      triggerAchievement("on_boss_defeated");
      state.outcome = "victory";
      renderAll();
      openOutcomeModal("victory");
      return true;
    }

    // Open Post-Combat Sponsor Box Draft (then any pending Class Evolution!)
    state.rewardChoices = pickRandomUnownedRelics(gameData.rewardRelicChoices);
    state.rewardReason = `${enc?.name || "Encounter"} cleared! Draft 1 Relic or Rest at Campfire before resuming exploration.`;
    renderAll();
    openRewardModal();
    return true;
  }

  if (!heroesAlive) {
    state.outcome = "defeat";
    state.isBusy = false;
    state.pendingSkill = null;
    appendLog(`Broadcast Cut: Party defeated in ${state.activeEncounter?.name || "Crypt"}.`, "death");
    renderAll();
    openOutcomeModal("defeat");
    return true;
  }

  return false;
}

function tickStartOfTurnDots(unit) {
  if (!unit || unit.hp <= 0) return;

  if ((unit.statuses.poison || 0) > 0 && unit.hp > 0) {
    const stacks = unit.statuses.poison;
    unit.statuses.poison -= 1;
    if (unit.statuses.poison <= 0) delete unit.statuses.poison;
    inflictRawDamage({ name: "Poison", team: "status" }, unit, stacks, {
      bypassBlock: true,
      label: "Poison",
      color: "#52b788"
    });
  }

  if ((unit.statuses.burn || 0) > 0 && unit.hp > 0) {
    const stacks = unit.statuses.burn;
    unit.statuses.burn -= 1;
    if (unit.statuses.burn <= 0) delete unit.statuses.burn;
    inflictRawDamage({ name: "Burn", team: "status" }, unit, stacks, {
      bypassBlock: false,
      label: "Burn",
      color: "#e57642"
    });
  }
}

function lockEnemyIntent(enemy) {
  if (!enemy || enemy.hp <= 0) {
    enemy.telegraphedIntent = null;
    return;
  }
  const step = enemy.intentPattern[enemy.intentIndex % enemy.intentPattern.length];
  let previewHeroUid = null;
  const primaryEffect = step.effects[0];
  if (primaryEffect && (primaryEffect.target === "front_hero" || primaryEffect.target === "random_hero")) {
    const chosen = chooseHeroTarget(primaryEffect.target);
    previewHeroUid = chosen ? chosen.uid : null;
  }

  enemy.telegraphedIntent = {
    name: step.name,
    intentType: step.intent_type || "attack",
    range: step.range !== undefined ? Number(step.range) : 1,
    summary: step.summary || "",
    effects: step.effects,
    previewHeroUid
  };
}

async function runUpkeepPhase(runId = state.combatRunId) {
  if (runId !== state.combatRunId || state.mode !== "combat" || checkCombatOutcome()) return;

  state.isBusy = true;
  state.pendingSkill = null;
  state.phase = "UPKEEP";
  appendLog(`— Turn ${state.turn}: UPKEEP —`, "phase");

  // Refresh party AP and each hero's 1 Free Tactical Move
  state.ap = state.baseAp;
  state.heroes.forEach((h) => {
    h.freeMoveUsed = false;
  });

  // Tick Poison & Burn
  const allCombatants = [...state.heroes, ...state.enemies];
  for (const unit of allCombatants) {
    if (unit.hp > 0) tickStartOfTurnDots(unit);
  }
  if (checkCombatOutcome()) return;

  if (state.turn === 1) {
    triggerRelics("on_combat_start");
    if (checkCombatOutcome()) return;
  }

  triggerRelics("on_turn_start");
  if (checkCombatOutcome()) return;

  state.enemies.forEach((enemy) => lockEnemyIntent(enemy));

  if (!state.activeHeroUid || !getLivingHeroes().some((h) => h.uid === state.activeHeroUid)) {
    state.activeHeroUid = getLivingHeroes()[0]?.uid || null;
  }

  renderAll();
  await delay(300);
  if (runId !== state.combatRunId || state.mode !== "combat" || checkCombatOutcome()) return;

  state.phase = "PLAYER";
  state.isBusy = false;
  renderAll();
}

async function moveUnitAlongSteps(unit, steps, stepDelay = 95) {
  for (const pos of steps) {
    if (!isTileWalkable(pos.x, pos.y) || isTileOccupied(pos.x, pos.y, unit.uid)) break;
    unit.x = pos.x;
    unit.y = pos.y;
    updateVisibility();
    await delay(stepDelay);
  }
}

async function endPlayerTurn() {
  if (state.mode !== "combat" || state.phase !== "PLAYER" || state.isBusy || state.outcome) return;
  const runId = state.combatRunId;

  cancelPendingSkill(false);
  state.isBusy = true;

  // PHASE 3: MINION (Skeleton pets scurry toward nearest living enemy and strike)
  state.phase = "MINION";
  renderAll();

  if (state.minions.length > 0) {
    appendLog(`— Turn ${state.turn}: MINION PHASE —`, "phase");
    for (const minion of [...state.minions]) {
      if (runId !== state.combatRunId || state.mode !== "combat" || checkCombatOutcome()) return;
      const livingEnemies = getLivingEnemies();
      if (livingEnemies.length === 0) break;

      // Pick nearest living enemy on the isometric grid
      livingEnemies.sort(
        (a, b) => manhattanDist(minion.x, minion.y, a.x, a.y) - manhattanDist(minion.x, minion.y, b.x, b.y)
      );
      const targetEnemy = livingEnemies[0];

      // Move up to 4 tiles closer if not yet adjacent
      if (manhattanDist(minion.x, minion.y, targetEnemy.x, targetEnemy.y) > 1) {
        const path = findShortestPath(minion.x, minion.y, targetEnemy.x, targetEnemy.y, {
          blockOccupied: true,
          ignoreUid: minion.uid,
          allowGoalOccupied: true
        });
        if (path && path.length > 1) {
          const walkSteps = path.slice(0, Math.min(4, path.length - 1));
          await moveUnitAlongSteps(minion, walkSteps, 70);
        }
      }

      if (manhattanDist(minion.x, minion.y, targetEnemy.x, targetEnemy.y) <= 2) {
        const effectiveAtk = getEffectiveMinionAttack(minion);
        window.IsoRenderer?.triggerLunge(minion.uid, minion.x, minion.y, targetEnemy.x, targetEnemy.y);
        resolveEffect(minion, targetEnemy, { type: "damage", value: effectiveAtk });
      } else {
        appendLog(`${minion.name} dashes closer toward ${targetEnemy.name}.`, "summon");
      }

      renderAll();
      if (checkCombatOutcome()) return;
      await delay(260);
    }
  } else {
    await delay(140);
  }

  if (runId !== state.combatRunId || state.mode !== "combat" || checkCombatOutcome()) return;

  // PHASE 4: ENEMY (Move toward target hero on the grid + execute telegraphed intent)
  state.phase = "ENEMY";
  appendLog(`— Turn ${state.turn}: ENEMY PHASE —`, "phase");

  state.enemies.forEach((enemy) => {
    enemy.block = 0;
    enemy.gainedBlockThisPhase = false;
  });
  renderAll();

  for (const enemy of state.enemies) {
    if (runId !== state.combatRunId || state.mode !== "combat" || checkCombatOutcome()) return;
    if (enemy.hp <= 0) continue;

    const intent =
      enemy.telegraphedIntent ||
      (() => {
        lockEnemyIntent(enemy);
        return enemy.telegraphedIntent;
      })();
    if (!intent) continue;

    const primary = intent.effects[0];
    const isSingleTargetHero =
      primary && (primary.target === "front_hero" || primary.target === "random_hero");
    const isAllHeroes = primary && primary.target === "all_heroes";

    let chosenHero = null;
    if (isSingleTargetHero) {
      chosenHero = chooseHeroTarget(primary.target, intent.previewHeroUid);
    } else if (isAllHeroes) {
      const living = getLivingHeroes();
      living.sort(
        (a, b) => manhattanDist(enemy.x, enemy.y, a.x, a.y) - manhattanDist(enemy.x, enemy.y, b.x, b.y)
      );
      chosenHero = living[0] || null;
    }

    // Move enemy closer on the isometric grid if target is beyond intent range
    const reqRange = intent.range || 0;
    if (chosenHero && reqRange > 0 && reqRange < 50) {
      const distNow = manhattanDist(enemy.x, enemy.y, chosenHero.x, chosenHero.y);
      if (distNow > reqRange) {
        const path = findShortestPath(enemy.x, enemy.y, chosenHero.x, chosenHero.y, {
          blockOccupied: true,
          ignoreUid: enemy.uid,
          allowGoalOccupied: true
        });
        if (path && path.length > 1) {
          const steps = path.slice(0, Math.min(enemy.moveRange || 3, path.length - 1));
          await moveUnitAlongSteps(enemy, steps, 85);
        }
      }
    }

    const inRange =
      !chosenHero ||
      reqRange === 0 ||
      reqRange >= 50 ||
      isAllHeroes ||
      manhattanDist(enemy.x, enemy.y, chosenHero.x, chosenHero.y) <= reqRange;

    if (inRange) {
      if (chosenHero) {
        window.IsoRenderer?.triggerLunge(enemy.uid, enemy.x, enemy.y, chosenHero.x, chosenHero.y);
      }
      appendLog(`${enemy.name} executes ${intent.name}!`, "enemy-hit");
      state.lastEffectTarget = null;

      intent.effects.forEach((eff) => {
        if (eff.target === "front_hero" || eff.target === "random_hero") {
          const targetHero = chooseHeroTarget(eff.target, chosenHero?.uid || intent.previewHeroUid);
          if (targetHero) {
            resolveEffect(enemy, targetHero, { ...eff, target: "explicit" });
          }
        } else {
          resolveEffect(enemy, enemy, eff);
        }
      });
    } else {
      appendLog(
        `${enemy.name} advances across the tiles toward ${chosenHero.name} (out of range for ${intent.name})!`,
        "muted"
      );
    }

    enemy.intentIndex = (enemy.intentIndex + 1) % enemy.intentPattern.length;
    renderAll();

    if (checkCombatOutcome()) return;
    await delay(340);
  }

  if (runId !== state.combatRunId || state.mode !== "combat" || checkCombatOutcome()) return;

  // End-of-round cleanup
  state.heroes.forEach((hero) => {
    hero.block = 0;
  });
  state.enemies.forEach((enemy) => {
    if (!enemy.gainedBlockThisPhase) enemy.block = 0;
    enemy.gainedBlockThisPhase = false;
  });

  state.heroes.forEach((hero) => {
    if (hero.hp <= 0) return;
    Object.keys(hero.cooldowns).forEach((skillId) => {
      if (hero.cooldowns[skillId] > 0) hero.cooldowns[skillId] -= 1;
    });
  });

  [...state.heroes, ...state.enemies].forEach((unit) => {
    if (unit.hp <= 0) return;
    ["vulnerable", "bless", "taunt"].forEach((statusKey) => {
      if ((unit.statuses[statusKey] || 0) > 0) {
        unit.statuses[statusKey] -= 1;
        if (unit.statuses[statusKey] <= 0) delete unit.statuses[statusKey];
      }
    });
  });

  renderAll();
  await delay(160);
  if (runId !== state.combatRunId || state.mode !== "combat" || checkCombatOutcome()) return;

  state.turn += 1;
  state.totalTurns += 1;
  runUpkeepPhase(runId);
}

/* ============================================================================
   9. COMBAT GRID TARGETING, MOVEMENT & SKILL EXECUTION
   ============================================================================ */

function getSkillAvailability(hero, skill) {
  if (!hero || !skill) return { usable: false, reason: "Unavailable" };
  if (hero.hp <= 0) return { usable: false, reason: "Fallen" };
  if (state.mode !== "combat") return { usable: false, reason: "Explore Mode" };
  if (state.phase !== "PLAYER" || state.isBusy || state.outcome) {
    return { usable: false, reason: "Wait for Player Phase" };
  }
  const cd = hero.cooldowns[skill.id] || 0;
  if (cd > 0) return { usable: false, reason: `Cooldown (${cd}t)` };

  const minMinions = skill.requires_minions || 0;
  if (minMinions > 0 && state.minions.length < minMinions) {
    return { usable: false, reason: `Needs ${minMinions} Skeleton` };
  }
  if (state.ap < skill.ap_cost) {
    return { usable: false, reason: `Need ${skill.ap_cost} AP` };
  }
  return { usable: true, reason: "Ready" };
}

function getSkillRangeTiles(hero, skill) {
  const tiles = new Set();
  if (!hero || !skill || !state.floor) return tiles;
  const maxR = Number(skill.range) || 0;
  if (maxR <= 0) return tiles;

  const grid = state.floor.grid;
  const rows = grid.length;
  const cols = grid[0].length;
  for (let gy = Math.max(0, hero.y - maxR); gy <= Math.min(rows - 1, hero.y + maxR); gy += 1) {
    for (let gx = Math.max(0, hero.x - maxR); gx <= Math.min(cols - 1, hero.x + maxR); gx += 1) {
      if (manhattanDist(hero.x, hero.y, gx, gy) <= maxR && isTileWalkable(gx, gy)) {
        tiles.add(`${gx},${gy}`);
      }
    }
  }
  return tiles;
}

function getAoePreviewTiles(hoveredTile, hero, skill) {
  const tiles = new Set();
  if (!hoveredTile || !hero || !skill) return tiles;

  if (skill.target === "tile_aoe") {
    const maxR = Number(skill.range) || 3;
    if (manhattanDist(hero.x, hero.y, hoveredTile.x, hoveredTile.y) > maxR) return tiles;
    const rad = Number(skill.aoe_radius) || 1;
    for (let dy = -rad; dy <= rad; dy += 1) {
      for (let dx = -rad; dx <= rad; dx += 1) {
        const tx = hoveredTile.x + dx;
        const ty = hoveredTile.y + dy;
        if (isTileWalkable(tx, ty)) tiles.add(`${tx},${ty}`);
      }
    }
  } else if (skill.target === "single_enemy" || skill.target === "single_ally") {
    const maxR = Number(skill.range) || 1;
    if (manhattanDist(hero.x, hero.y, hoveredTile.x, hoveredTile.y) <= maxR) {
      tiles.add(`${hoveredTile.x},${hoveredTile.y}`);
    }
  }
  return tiles;
}

function selectActiveHero(heroUid) {
  const hero = state.heroes.find((h) => h.uid === heroUid);
  if (!hero || hero.hp <= 0) return;

  // If targeting a single_ally skill, clicking a hero casts it if in range
  if (state.mode === "combat" && state.pendingSkill && state.phase === "PLAYER" && !state.isBusy) {
    const caster = state.heroes.find((h) => h.uid === state.pendingSkill.heroUid);
    const pendingSkillObj = gameData.skillsById.get(state.pendingSkill.skillId);
    if (caster && pendingSkillObj?.target === "single_ally") {
      const dist = manhattanDist(caster.x, caster.y, hero.x, hero.y);
      if (dist <= (Number(pendingSkillObj.range) || 4)) {
        executeHeroSkill(caster, pendingSkillObj, hero);
        return;
      }
      window.IsoRenderer?.spawnFloater(hero.x, hero.y, "Out of Range!", "#e05a47");
      return;
    }
  }

  state.activeHeroUid = heroUid;
  state.pendingSkill = null;
  renderAll();
}

function handleSkillButtonClick(heroUid, skillId) {
  const hero = state.heroes.find((h) => h.uid === heroUid);
  const skill = gameData.skillsById.get(skillId);
  if (!hero || !skill) return;

  const { usable } = getSkillAvailability(hero, skill);
  if (!usable) return;

  if (
    state.pendingSkill &&
    state.pendingSkill.heroUid === heroUid &&
    state.pendingSkill.skillId === skillId
  ) {
    cancelPendingSkill();
    return;
  }

  if (skill.target === "self") {
    executeHeroSkill(hero, skill, hero);
    return;
  }
  if (skill.target === "all_enemies" || skill.target === "all_heroes") {
    executeHeroSkill(hero, skill, null);
    return;
  }

  state.pendingSkill = { heroUid, skillId };
  renderAll();
}

async function moveActiveHeroInCombat(targetX, targetY) {
  const hero = state.heroes.find((h) => h.uid === state.activeHeroUid && h.hp > 0);
  if (!hero || state.mode !== "combat" || state.phase !== "PLAYER" || state.isBusy) return;

  const reachable = getReachableMoveTiles(hero);
  if (!reachable.has(`${targetX},${targetY}`)) return;

  const path = findShortestPath(hero.x, hero.y, targetX, targetY, {
    blockOccupied: true,
    ignoreUid: hero.uid
  });
  if (!path || path.length === 0) return;

  const usingFreeMove = !hero.freeMoveUsed;
  if (usingFreeMove) {
    hero.freeMoveUsed = true;
  } else {
    if (state.ap < 1) return;
    state.ap -= 1;
  }

  state.isBusy = true;
  appendLog(
    `${hero.name} moves ${path.length} tile${path.length > 1 ? "s" : ""} (${
      usingFreeMove ? "Free Step" : "1 AP Dash"
    }).`,
    "muted"
  );
  await moveUnitAlongSteps(hero, path, 65);
  state.isBusy = false;
  renderAll();
}

function handleEnemyTargetClick(enemyUid) {
  if (state.mode !== "combat" || !state.pendingSkill || state.phase !== "PLAYER" || state.isBusy) {
    return;
  }
  const caster = state.heroes.find((h) => h.uid === state.pendingSkill.heroUid);
  const skill = gameData.skillsById.get(state.pendingSkill.skillId);
  const enemy = state.enemies.find((e) => e.uid === enemyUid && e.hp > 0);
  if (!caster || !skill || !enemy) return;

  if (skill.target === "single_enemy") {
    const maxR = Number(skill.range) || 1;
    if (manhattanDist(caster.x, caster.y, enemy.x, enemy.y) > maxR) {
      window.IsoRenderer?.spawnFloater(enemy.x, enemy.y, `Need Rng ${maxR}!`, "#e05a47");
      appendLog(`${enemy.name} is outside ${skill.name}'s range (${maxR}). Move closer first!`, "muted");
      return;
    }
    executeHeroSkill(caster, skill, enemy);
  } else if (skill.target === "tile_aoe") {
    executeTileAoeSkill(caster, skill, enemy.x, enemy.y);
  }
}

function executeTileAoeSkill(hero, skill, centerX, centerY) {
  const maxR = Number(skill.range) || 3;
  if (manhattanDist(hero.x, hero.y, centerX, centerY) > maxR) {
    window.IsoRenderer?.spawnFloater(centerX, centerY, `Need Rng ${maxR}!`, "#e05a47");
    return;
  }

  const rad = Number(skill.aoe_radius) || 1;
  const targets = getLivingEnemies().filter(
    (e) => Math.abs(e.x - centerX) <= rad && Math.abs(e.y - centerY) <= rad
  );

  state.pendingSkill = null;
  state.ap -= skill.ap_cost;
  if (skill.cooldown > 0) hero.cooldowns[skill.id] = skill.cooldown;

  window.IsoRenderer?.triggerLunge(hero.uid, hero.x, hero.y, centerX, centerY);
  appendLog(
    `${hero.name} unleashes ${skill.name} on tile (${centerX},${centerY}) hitting ${targets.length} foe(s)!`,
    "skill"
  );

  skill.effects.forEach((effect) => {
    if (
      effect.type === "sacrifice_minion" ||
      effect.type === "summon" ||
      effect.type === "gain_ap" ||
      effect.target === "self"
    ) {
      resolveEffect(hero, hero, effect);
    } else {
      targets.forEach((enemy) => {
        if (enemy.hp > 0) {
          state.lastEffectTarget = enemy;
          resolveEffect(hero, enemy, effect);
        }
      });
    }
  });

  renderAll();
  checkCombatOutcome();
}

function executeHeroSkill(hero, skill, targetUnit) {
  state.pendingSkill = null;
  state.ap -= skill.ap_cost;
  if (skill.cooldown > 0) {
    hero.cooldowns[skill.id] = skill.cooldown;
  }

  if (targetUnit && targetUnit.uid !== hero.uid) {
    window.IsoRenderer?.triggerLunge(hero.uid, hero.x, hero.y, targetUnit.x, targetUnit.y);
  }
  appendLog(`${hero.name} uses ${skill.name} (${skill.ap_cost} AP).`, "skill");

  state.lastEffectTarget = targetUnit || hero;
  state.lastOverheal = 0;

  if (skill.target === "all_enemies") {
    const targets = getLivingEnemies();
    skill.effects.forEach((effect) => {
      if (
        effect.type === "sacrifice_minion" ||
        effect.type === "summon" ||
        effect.type === "gain_ap" ||
        effect.target === "self"
      ) {
        resolveEffect(hero, hero, effect);
      } else {
        targets.forEach((enemy) => {
          if (enemy.hp > 0) {
            state.lastEffectTarget = enemy;
            resolveEffect(hero, enemy, effect);
          }
        });
      }
    });
  } else if (skill.target === "all_heroes") {
    const targets = getLivingHeroes();
    skill.effects.forEach((effect) => {
      if (
        effect.type === "sacrifice_minion" ||
        effect.type === "summon" ||
        effect.type === "gain_ap" ||
        effect.target === "self"
      ) {
        resolveEffect(hero, hero, effect);
      } else {
        targets.forEach((ally) => {
          if (ally.hp > 0) {
            state.lastEffectTarget = ally;
            resolveEffect(hero, ally, effect);
          }
        });
      }
    });
  } else {
    const primaryTarget = targetUnit || hero;
    skill.effects.forEach((effect) => {
      state.lastEffectTarget = primaryTarget;
      resolveEffect(hero, primaryTarget, effect);
    });
  }

  renderAll();
  checkCombatOutcome();
}

function cancelPendingSkill(shouldRender = true) {
  state.pendingSkill = null;
  if (shouldRender) renderAll();
}

/* ============================================================================
   10. CANVAS POINTER INTERACTION
   ============================================================================ */

function handleCanvasClick(event) {
  if (!window.IsoRenderer || isAnyModalOpen() || state.isBusy || state.outcome) return;
  const canvas = event.currentTarget;
  const rect = canvas.getBoundingClientRect();
  const tile = window.IsoRenderer.screenToGrid(event.clientX - rect.left, event.clientY - rect.top);
  if (!tile || !isTileWalkable(tile.x, tile.y)) return;

  if (state.mode === "explore") {
    if (!state.exploredTiles.has(`${tile.x},${tile.y}`)) return;
    autoWalkExplorationTo(tile.x, tile.y);
    return;
  }

  // Combat Grid Interaction
  if (state.phase !== "PLAYER") return;

  if (state.pendingSkill) {
    const caster = state.heroes.find((h) => h.uid === state.pendingSkill.heroUid);
    const skill = gameData.skillsById.get(state.pendingSkill.skillId);
    if (!caster || !skill) return;

    if (skill.target === "tile_aoe") {
      executeTileAoeSkill(caster, skill, tile.x, tile.y);
      return;
    }

    if (skill.target === "single_enemy") {
      const clickedEnemy = state.enemies.find(
        (e) => e.hp > 0 && e.x === tile.x && e.y === tile.y
      );
      if (clickedEnemy) {
        handleEnemyTargetClick(clickedEnemy.uid);
        return;
      }
    }

    if (skill.target === "single_ally") {
      const clickedHero = state.heroes.find(
        (h) => h.hp > 0 && h.x === tile.x && h.y === tile.y
      );
      if (clickedHero) {
        selectActiveHero(clickedHero.uid);
        return;
      }
    }
    return;
  }

  // No skill armed: clicking a hero selects them; clicking a reachable tile moves active hero!
  const clickedHero = state.heroes.find((h) => h.hp > 0 && h.x === tile.x && h.y === tile.y);
  if (clickedHero) {
    selectActiveHero(clickedHero.uid);
    return;
  }

  moveActiveHeroInCombat(tile.x, tile.y);
}

function handleCanvasMouseMove(event) {
  if (!window.IsoRenderer) return;
  const canvas = event.currentTarget;
  const rect = canvas.getBoundingClientRect();
  const tile = window.IsoRenderer.screenToGrid(event.clientX - rect.left, event.clientY - rect.top);
  window.IsoRenderer.setHoveredTile(tile);
}

function getIsoRenderState() {
  const activeHero = state.heroes.find((h) => h.uid === state.activeHeroUid && h.hp > 0);
  const pendingSkillObj = state.pendingSkill
    ? gameData.skillsById.get(state.pendingSkill.skillId)
    : null;
  const caster = state.pendingSkill
    ? state.heroes.find((h) => h.uid === state.pendingSkill.heroUid)
    : activeHero;

  const reachableMoveTiles =
    state.mode === "combat" && !state.pendingSkill && state.phase === "PLAYER" && !state.isBusy
      ? getReachableMoveTiles(activeHero)
      : new Set();

  const skillRangeTiles =
    state.mode === "combat" && pendingSkillObj && caster
      ? getSkillRangeTiles(caster, pendingSkillObj)
      : new Set();

  const aoePreviewTiles =
    state.mode === "combat" && pendingSkillObj && caster
      ? getAoePreviewTiles(window.IsoRenderer?.getHoveredTile(), caster, pendingSkillObj)
      : new Set();

  return {
    mode: state.mode,
    floor: state.floor,
    interactables: state.interactables,
    bossDefeated: state.bossDefeated,
    activeEncounter: state.activeEncounter,
    heroes: state.heroes,
    minions: state.minions,
    enemies: state.mode === "combat" ? state.enemies : getAmbientFloorEnemies(),
    activeHeroUid: state.activeHeroUid,
    visibleTiles: state.visibleTiles,
    exploredTiles: state.exploredTiles,
    reachableMoveTiles,
    moveIsFree: Boolean(activeHero && !activeHero.freeMoveUsed),
    skillRangeTiles,
    aoePreviewTiles
  };
}

/* ============================================================================
   11. UI RENDERING (HUD, PARTY ROSTER, ENEMY INTENTS, ACTION BAR)
   ============================================================================ */

function renderAll() {
  renderTopBar();
  renderDungeonProgressBar();
  renderRelicTray();
  renderPartySidebar();
  renderEnemySidebar();
  renderActionBar();
}

function renderTopBar() {
  const modeBadge = document.getElementById("mode-badge");
  if (modeBadge) {
    if (state.mode === "combat") {
      modeBadge.textContent = `GRID COMBAT • Turn ${state.turn}`;
      modeBadge.className = "mode-badge is-combat";
    } else {
      modeBadge.textContent = `FREE EXPLORE • ${state.floor?.name || "Floor 1"}`;
      modeBadge.className = "mode-badge is-explore";
    }
  }

  const viewersEl = document.getElementById("viewer-count");
  if (viewersEl) {
    viewersEl.textContent = state.viewers.toLocaleString();
  }

  const phases = ["UPKEEP", "PLAYER", "MINION", "ENEMY"];
  phases.forEach((phaseId) => {
    const pill = document.getElementById(`phase-pill-${phaseId.toLowerCase()}`);
    if (!pill) return;
    pill.classList.toggle("is-active", state.mode === "combat" && state.phase === phaseId);
  });
}

function renderDungeonProgressBar() {
  const container = document.getElementById("dungeon-map-nodes");
  if (!container || !state.floor?.encounters) return;

  container.innerHTML = state.floor.encounters
    .map((enc, idx) => {
      const isCompleted = state.clearedEncounters.has(enc.id);
      const isActive = state.activeEncounter?.id === enc.id;
      const isBoss = enc.type === "boss";

      const cls = [
        "map-node",
        isCompleted ? "is-completed" : "",
        isActive ? "is-active" : "",
        isBoss ? "is-boss" : ""
      ]
        .filter(Boolean)
        .join(" ");

      const marker = isCompleted ? "&#10003;" : isBoss ? "&#9760;" : `${idx + 1}`;
      const connector =
        idx < state.floor.encounters.length - 1
          ? `<span class="map-connector ${isCompleted ? "is-completed" : ""}" aria-hidden="true">&rarr;</span>`
          : "";

      return `
        <div class="${cls}">
          <span class="map-node-index">${marker}</span>
          <div class="map-node-text">
            <span class="map-node-name">${idx + 1}. ${escapeHtml(enc.name)}</span>
            <span class="map-node-type">${escapeHtml(ROOM_TYPE_LABELS[enc.type] || enc.type)}</span>
          </div>
        </div>
        ${connector}
      `;
    })
    .join("");
}

function renderRelicTray() {
  const countEl = document.getElementById("relic-tray-count");
  const listEl = document.getElementById("relic-tray-list");
  const detailEl = document.getElementById("relic-inspected-tip");

  if (countEl) countEl.textContent = `${state.relics.length}`;
  if (!listEl) return;

  if (state.relics.length === 0) {
    listEl.innerHTML = `<span class="relic-empty-hint">Find Sponsor Boxes or clear rooms for Relics</span>`;
    if (detailEl) detailEl.hidden = true;
    return;
  }

  listEl.innerHTML = state.relics
    .map((relic) => {
      const isInspected = state.inspectedRelicId === relic.id;
      return `
        <button
          type="button"
          id="relic-chip-${relic.id}"
          class="relic-chip ${isInspected ? "is-inspected" : ""}"
          data-relic-chip="${relic.id}"
          title="${escapeHtml(relic.name)} — ${escapeHtml(relic.description)}"
        >
          <span class="relic-chip-icon">${getRelicIcon(relic)}</span>
          <span class="relic-chip-name">${escapeHtml(relic.name)}</span>
          <span class="relic-chip-tooltip" role="tooltip">
            <strong>${escapeHtml(relic.name)}</strong>
            <span>${escapeHtml(relic.description)}</span>
          </span>
        </button>
      `;
    })
    .join("");

  listEl.querySelectorAll("[data-relic-chip]").forEach((chip) => {
    chip.addEventListener("click", () => {
      const id = chip.getAttribute("data-relic-chip");
      state.inspectedRelicId = state.inspectedRelicId === id ? null : id;
      renderRelicTray();
    });
  });

  if (detailEl) {
    const inspected = state.relics.find((r) => r.id === state.inspectedRelicId);
    if (inspected) {
      detailEl.hidden = false;
      detailEl.innerHTML = `<strong>${escapeHtml(inspected.name)}:</strong> ${escapeHtml(inspected.description)}`;
    } else {
      detailEl.hidden = true;
    }
  }
}

function renderStatusTags(statuses) {
  const activeEntries = Object.entries(statuses || {}).filter(([, val]) => val > 0);
  if (activeEntries.length === 0) return `<span class="status-empty">No statuses</span>`;
  return activeEntries
    .map(([key, count]) => {
      const def = STATUS_DEFINITIONS[key] || { label: key, tone: "neutral", description: key };
      return `<span class="status-tag status-${def.tone}" title="${escapeHtml(def.description)}">${escapeHtml(def.label)} <strong>${count}</strong></span>`;
    })
    .join("");
}

function renderPartySidebar() {
  const apValueEl = document.getElementById("ap-badge-value");
  if (apValueEl) {
    apValueEl.textContent = state.mode === "combat" ? `${state.ap} / ${state.baseAp} AP` : "FREE ROAM";
  }

  const pipsEl = document.getElementById("ap-pips");
  if (pipsEl) {
    const totalPips = Math.max(state.baseAp, state.ap);
    let html = "";
    for (let i = 0; i < totalPips; i += 1) {
      let cls = "is-spent";
      if (state.mode === "explore" || i < state.ap) {
        cls = i >= state.baseAp ? "is-bonus" : "is-filled";
      }
      html += `<span class="ap-pip ${cls}" aria-hidden="true"></span>`;
    }
    pipsEl.innerHTML = html;
  }

  const container = document.getElementById("heroes-list");
  if (!container) return;

  const pendingSkillObj = state.pendingSkill
    ? gameData.skillsById.get(state.pendingSkill.skillId)
    : null;
  const isTargetingAlly = state.mode === "combat" && pendingSkillObj?.target === "single_ally";

  container.innerHTML = state.heroes
    .map((hero, idx) => {
      const isDead = hero.hp <= 0;
      const isActive = hero.uid === state.activeHeroUid && !isDead;
      const hpPct = Math.max(0, Math.min(100, Math.round((hero.hp / hero.maxHp) * 100)));
      const nextXp = getNextLevelThreshold(hero.level);
      const prevXp = gameData.levelThresholds[hero.level - 1] || 0;
      const xpPct = nextXp
        ? Math.max(0, Math.min(100, Math.round(((hero.xp - prevXp) / (nextXp - prevXp)) * 100)))
        : 100;
      const petCount = state.minions.filter((m) => m.ownerUid === hero.uid).length;
      const spriteMeta = gameData.sprites?.units?.[hero.spriteId] || { primary: "#d6a24a", badge: "??" };

      const classes = [
        "unit-card",
        "hero-card",
        isActive ? "is-selected" : "",
        isDead ? "is-dead" : "",
        isTargetingAlly && !isDead ? "is-targetable-ally" : ""
      ]
        .filter(Boolean)
        .join(" ");

      return `
        <article
          id="card-${hero.uid}"
          class="${classes}"
          role="button"
          tabindex="${isDead ? -1 : 0}"
          data-hero-uid="${hero.uid}"
        >
          <div class="unit-card-main">
            <div class="unit-token-pill" style="--token-color: ${spriteMeta.primary}">
              <span>${escapeHtml(spriteMeta.badge)}</span>
            </div>
            <div class="unit-info">
              <div class="unit-header-row">
                <div class="unit-title-group">
                  <h3 class="unit-name">${escapeHtml(hero.name)}</h3>
                  <span class="level-pill">Lv.${hero.level}</span>
                  ${idx === 0 ? `<span class="unit-role-badge">Lead</span>` : ""}
                  ${petCount > 0 ? `<span class="pet-pill">${petCount} Pet${petCount > 1 ? "s" : ""}</span>` : ""}
                </div>
                <div class="unit-defenses">
                  ${hero.block > 0 ? `<span class="block-badge">&#128737; ${hero.block}</span>` : ""}
                  <span class="hp-readout ${hpPct <= 35 && !isDead ? "is-critical" : ""}">${hero.hp}/${hero.maxHp}</span>
                </div>
              </div>

              <div class="hp-track">
                <div class="hp-fill hero-hp-fill ${hpPct <= 35 && !isDead ? "is-critical" : ""}" style="width: ${hpPct}%"></div>
              </div>

              <div class="xp-row">
                <div class="xp-track"><div class="xp-fill" style="width: ${xpPct}%"></div></div>
                <span class="xp-label">${nextXp ? `${hero.xp}/${nextXp} XP` : "MAX LV"}</span>
              </div>

              <div class="status-row">
                ${renderStatusTags(hero.statuses)}
              </div>
            </div>
          </div>
        </article>
      `;
    })
    .join("");

  container.querySelectorAll("[data-hero-uid]").forEach((el) => {
    const uid = el.getAttribute("data-hero-uid");
    el.addEventListener("click", () => selectActiveHero(uid));
  });

  // Minion / Pet count summary
  const minionCountEl = document.getElementById("minion-count");
  if (minionCountEl) {
    const atk = 4 + getMinionBonusAttack("skeleton");
    minionCountEl.textContent = `${state.minions.length} / 3 Skeletons (${atk} ATK)`;
  }
}

function describeTelegraphedIntent(enemy) {
  if (enemy.hp <= 0 || !enemy.telegraphedIntent) {
    return { tone: "slain", label: "Defeated", detail: "" };
  }
  const intent = enemy.telegraphedIntent;
  const primary = intent.effects[0];
  if (!primary) return { tone: "neutral", label: intent.name, detail: intent.summary };

  const statusEffects = intent.effects
    .filter((e) => e.type === "apply_status")
    .map((e) => `+${e.value} ${STATUS_DEFINITIONS[e.status]?.label || e.status}`);
  const extra = statusEffects.length ? ` (${statusEffects.join(", ")})` : "";

  if (primary.type === "block") {
    return {
      tone: "defend",
      label: intent.name,
      detail: `+${primary.value} Block${statusEffects.length ? `, ${statusEffects.join(", ")}` : ""}`
    };
  }
  if (primary.target === "all_heroes") {
    const dmg = computeAttackDamage(enemy, null, primary);
    return { tone: "aoe", label: intent.name, detail: `${dmg} dmg${extra} → ALL` };
  }
  const targetHero = chooseHeroTarget(primary.target, intent.previewHeroUid);
  const dmg = computeAttackDamage(enemy, targetHero, primary);
  return {
    tone: "attack",
    label: intent.name,
    detail: `${dmg} dmg${extra} → ${targetHero ? targetHero.name : "Hero"}`
  };
}

function renderEnemySidebar() {
  const headingEl = document.getElementById("enemy-heading");
  const badgeEl = document.getElementById("enemy-count-badge");
  const listEl = document.getElementById("enemies-list");
  if (!listEl) return;

  if (state.mode !== "combat") {
    if (headingEl) headingEl.textContent = "Floor Recon";
    const remaining = (state.floor?.encounters || []).length - state.clearedEncounters.size;
    if (badgeEl) badgeEl.textContent = `${remaining} Rooms Left`;
    listEl.innerHTML = `
      <div class="explore-recon-card">
        <p class="recon-title">${escapeHtml(state.floor?.name || "Floor 1")}</p>
        <p class="recon-copy">Walk freely across the isometric tiles (WASD, Arrows, or Click/Tap). Approach an enemy room to engage the tactical combat grid.</p>
        <ul class="recon-legend">
          <li><span class="legend-dot dot-box"></span> Bronze Sponsor Box: Draft a Relic or Heal</li>
          <li><span class="legend-dot dot-prop"></span> World Props (!): Broadcast humor + Bonus XP</li>
          <li><span class="legend-dot dot-fire"></span> Safe Room Campfire: Restore 40% Max HP</li>
          <li><span class="legend-dot dot-boss"></span> Sanctum of Ash: Defeat Crypt Lord to unlock Floor 2</li>
        </ul>
      </div>
    `;
    return;
  }

  if (headingEl) headingEl.textContent = state.activeEncounter?.name || "Active Encounter";
  const alive = getLivingEnemies().length;
  if (badgeEl) badgeEl.textContent = `${alive} / ${state.enemies.length} Alive`;

  const pendingSkillObj = state.pendingSkill
    ? gameData.skillsById.get(state.pendingSkill.skillId)
    : null;
  const caster = state.pendingSkill
    ? state.heroes.find((h) => h.uid === state.pendingSkill.heroUid)
    : null;
  const isTargetingEnemy =
    pendingSkillObj &&
    (pendingSkillObj.target === "single_enemy" || pendingSkillObj.target === "tile_aoe");

  listEl.innerHTML = state.enemies
    .map((enemy) => {
      const isDead = enemy.hp <= 0;
      const hpPct = Math.max(0, Math.min(100, Math.round((enemy.hp / enemy.maxHp) * 100)));
      const intent = describeTelegraphedIntent(enemy);
      const dist = caster ? manhattanDist(caster.x, caster.y, enemy.x, enemy.y) : null;
      const inRange =
        isTargetingEnemy && !isDead && dist !== null && dist <= (Number(pendingSkillObj.range) || 1);
      const spriteMeta = gameData.sprites?.units?.[enemy.spriteId] || { primary: "#d15648", badge: "EN" };

      return `
        <article
          id="card-${enemy.uid}"
          class="unit-card enemy-card ${enemy.isBoss ? "is-boss-card" : ""} ${isDead ? "is-dead" : ""} ${
            inRange ? "is-targetable-enemy" : ""
          }"
          data-enemy-uid="${enemy.uid}"
        >
          <div class="intent-strip intent-${intent.tone}">
            <span class="intent-name">${escapeHtml(intent.label)}</span>
            <span class="intent-detail">${escapeHtml(intent.detail)}</span>
          </div>
          <div class="unit-card-main">
            <div class="unit-token-pill" style="--token-color: ${spriteMeta.primary}">
              <span>${escapeHtml(spriteMeta.badge)}</span>
            </div>
            <div class="unit-info">
              <div class="unit-header-row">
                <div class="unit-title-group">
                  <h3 class="unit-name">${escapeHtml(enemy.name)}</h3>
                  ${enemy.isBoss ? `<span class="boss-badge">Boss</span>` : ""}
                </div>
                <div class="unit-defenses">
                  ${enemy.block > 0 ? `<span class="block-badge">&#128737; ${enemy.block}</span>` : ""}
                  <span class="hp-readout">${enemy.hp}/${enemy.maxHp}</span>
                </div>
              </div>
              <div class="hp-track">
                <div class="hp-fill enemy-hp-fill" style="width: ${hpPct}%"></div>
              </div>
              <div class="status-row">
                ${renderStatusTags(enemy.statuses)}
              </div>
            </div>
          </div>
        </article>
      `;
    })
    .join("");

  listEl.querySelectorAll("[data-enemy-uid]").forEach((el) => {
    const uid = el.getAttribute("data-enemy-uid");
    el.addEventListener("click", () => handleEnemyTargetClick(uid));
  });
}

function renderActionBar() {
  const tabsContainer = document.getElementById("action-hero-tabs");
  const passiveEl = document.getElementById("active-hero-passive");
  const skillsContainer = document.getElementById("active-hero-skills");
  const hintBox = document.getElementById("targeting-hint-box");
  const hintText = document.getElementById("targeting-hint-text");
  const cancelBtn = document.getElementById("cancel-target-btn");
  const endTurnBtn = document.getElementById("end-turn-btn");
  const exploreControls = document.getElementById("explore-dpad-panel");
  const combatControls = document.getElementById("combat-skills-panel");

  const activeHero =
    state.heroes.find((h) => h.uid === state.activeHeroUid && h.hp > 0) ||
    getLivingHeroes()[0] ||
    state.heroes[0];

  if (activeHero && state.activeHeroUid !== activeHero.uid && activeHero.hp > 0) {
    state.activeHeroUid = activeHero.uid;
  }

  if (tabsContainer) {
    tabsContainer.innerHTML = state.heroes
      .map((hero) => {
        const isDead = hero.hp <= 0;
        const isCurrent = activeHero && hero.uid === activeHero.uid;
        return `
          <button
            type="button"
            class="hero-tab-btn ${isCurrent ? "is-active" : ""} ${isDead ? "is-dead" : ""}"
            data-tab-hero="${hero.uid}"
            ${isDead ? "disabled" : ""}
          >
            <span>${escapeHtml(hero.name)}</span>
            <span class="hero-tab-hp">Lv.${hero.level} • ${isDead ? "KO" : `${hero.hp} HP`}</span>
          </button>
        `;
      })
      .join("");

    tabsContainer.querySelectorAll("[data-tab-hero]").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.activeHeroUid = btn.getAttribute("data-tab-hero");
        state.pendingSkill = null;
        renderAll();
      });
    });
  }

  if (passiveEl && activeHero?.passive) {
    const moveText =
      state.mode === "combat"
        ? activeHero.freeMoveUsed
          ? " • Dash: 1 AP"
          : ` • Free Step Ready (${activeHero.moveRange} tiles)`
        : ` • Move ${activeHero.moveRange}`;
    passiveEl.innerHTML = `<strong>${escapeHtml(activeHero.passive.name)}:</strong> ${escapeHtml(
      activeHero.passive.description
    )}<span class="move-status-note">${moveText}</span>`;
  }

  // Toggle Explore D-pad vs Combat Skill Controls
  if (exploreControls && combatControls) {
    exploreControls.hidden = state.mode === "combat";
    combatControls.hidden = state.mode !== "combat";
  }

  if (hintBox && hintText && cancelBtn) {
    if (state.mode === "explore") {
      hintBox.classList.remove("is-armed");
      hintText.textContent =
        "Exploration Mode — Move with WASD / Arrows, click any lit tile, or tap the D-Pad.";
      cancelBtn.hidden = true;
    } else if (state.pendingSkill) {
      const pendingSkillObj = gameData.skillsById.get(state.pendingSkill.skillId);
      hintBox.classList.add("is-armed");
      hintText.textContent = `${activeHero?.name}: ${pendingSkillObj?.name} (Rng ${
        pendingSkillObj?.range || 1
      }) — Click a highlighted tile or unit in range.`;
      cancelBtn.hidden = false;
    } else if (state.phase !== "PLAYER") {
      hintBox.classList.remove("is-armed");
      hintText.textContent = `Resolving ${state.phase} phase on the isometric grid...`;
      cancelBtn.hidden = true;
    } else {
      hintBox.classList.remove("is-armed");
      const stepLabel = activeHero && !activeHero.freeMoveUsed ? "Click any green tile for a Free Step" : "Click any blue tile to Dash (1 AP)";
      hintText.textContent = `${stepLabel}, or choose a skill (${state.ap} AP left).`;
      cancelBtn.hidden = true;
    }
  }

  if (skillsContainer && activeHero && state.mode === "combat") {
    skillsContainer.innerHTML = activeHero.skills
      .map((skillId) => {
        const skill = gameData.skillsById.get(skillId);
        if (!skill) return "";

        const availability = getSkillAvailability(activeHero, skill);
        const cdRemaining = activeHero.cooldowns[skill.id] || 0;
        const isArmed =
          state.pendingSkill &&
          state.pendingSkill.heroUid === activeHero.uid &&
          state.pendingSkill.skillId === skill.id;
        const targetLabel = TARGET_LABELS[skill.target] || skill.target;

        return `
          <button
            type="button"
            id="skill-btn-${skill.id}"
            class="skill-btn ${isArmed ? "is-armed" : ""}"
            data-skill-hero="${activeHero.uid}"
            data-skill-id="${skill.id}"
            ${availability.usable ? "" : "disabled"}
          >
            <div class="skill-btn-top">
              <span class="skill-name">${escapeHtml(skill.name)}</span>
              <div class="skill-badges">
                <span class="skill-target-tag">${escapeHtml(targetLabel)}</span>
                ${
                  cdRemaining > 0
                    ? `<span class="skill-cd-tag is-cooling">CD ${cdRemaining}</span>`
                    : skill.cooldown > 0
                    ? `<span class="skill-cd-tag">${skill.cooldown}t</span>`
                    : ""
                }
                <span class="skill-ap-tag">${skill.ap_cost} AP</span>
              </div>
            </div>
            <p class="skill-desc">${escapeHtml(skill.description)}</p>
            ${
              !availability.usable && state.phase === "PLAYER"
                ? `<span class="skill-lock-reason">${escapeHtml(availability.reason)}</span>`
                : ""
            }
          </button>
        `;
      })
      .join("");

    skillsContainer.querySelectorAll("[data-skill-id]").forEach((btn) => {
      btn.addEventListener("click", () => {
        handleSkillButtonClick(
          btn.getAttribute("data-skill-hero"),
          btn.getAttribute("data-skill-id")
        );
      });
    });
  }

  if (endTurnBtn) {
    endTurnBtn.disabled =
      state.mode !== "combat" || state.phase !== "PLAYER" || state.isBusy || Boolean(state.outcome);
  }
}

/* ============================================================================
   12. MODALS (REWARD DRAFT, BRANCHING CLASS EVOLUTION, 1-3 PARTY PICKER, SUMMARY)
   ============================================================================ */

function isAnyModalOpen() {
  return ["reward-modal", "evolution-modal", "party-modal", "outcome-modal"].some((id) => {
    const el = document.getElementById(id);
    return el && !el.hidden;
  });
}

function openRewardModal() {
  const modal = document.getElementById("reward-modal");
  const subtitleEl = document.getElementById("reward-modal-subtitle");
  const partyStatusEl = document.getElementById("reward-party-status");
  const relicsGridEl = document.getElementById("reward-relics-grid");
  const campfireDescEl = document.getElementById("campfire-heal-preview");
  if (!modal || !relicsGridEl) return;

  if (subtitleEl) {
    const reviveNote =
      state.lastRevivedHeroes.length > 0
        ? ` Fallen crawlers revived (${state.lastRevivedHeroes.join(", ")}).`
        : "";
    subtitleEl.textContent = `${state.rewardReason}${reviveNote}`;
  }

  if (partyStatusEl) {
    partyStatusEl.innerHTML = state.heroes
      .map(
        (h) =>
          `<span class="reward-hero-pill">${escapeHtml(h.name)} Lv.${h.level}: <strong>${h.hp}/${h.maxHp} HP</strong></span>`
      )
      .join("");
  }

  relicsGridEl.innerHTML = state.rewardChoices
    .map(
      (relic) => `
        <button
          type="button"
          id="draft-relic-${relic.id}"
          class="reward-relic-card"
          data-draft-relic="${relic.id}"
        >
          <div class="reward-relic-header">
            <span class="reward-relic-icon">${getRelicIcon(relic)}</span>
            <div class="reward-relic-titles">
              <span class="reward-relic-name">${escapeHtml(relic.name)}</span>
              <span class="reward-relic-trigger">${escapeHtml(relic.trigger_label || relic.trigger)}</span>
            </div>
          </div>
          <p class="reward-relic-desc">${escapeHtml(relic.description)}</p>
          <span class="reward-relic-cta">Claim Relic &rarr;</span>
        </button>
      `
    )
    .join("");

  relicsGridEl.querySelectorAll("[data-draft-relic]").forEach((btn) => {
    btn.addEventListener("click", () => selectRewardRelic(btn.getAttribute("data-draft-relic")));
  });

  if (campfireDescEl) {
    const healSummaries = state.heroes
      .map((h) => {
        const delta = Math.min(h.maxHp, h.hp + Math.round(h.maxHp * gameData.campfireHealRatio)) - h.hp;
        return `${h.name} +${delta} HP`;
      })
      .join(" • ");
    campfireDescEl.textContent = `Heal all crawlers for 40% Max HP (${healSummaries}).`;
  }

  modal.hidden = false;
}

function closeRewardModal() {
  const modal = document.getElementById("reward-modal");
  if (modal) modal.hidden = true;
}

function selectRewardRelic(relicId) {
  const relic = gameData.relicsById.get(relicId);
  if (!relic) return;
  state.relics.push(relic);
  appendLog(`Claimed Relic: ${relic.name} — ${relic.description}`, "relic");
  closeRewardModal();
  renderAll();
  processPendingEvolutionModal();
}

function selectRewardCampfire() {
  const logs = [];
  state.heroes.forEach((hero) => {
    const amt = Math.round(hero.maxHp * gameData.campfireHealRatio);
    const before = hero.hp;
    hero.hp = Math.min(hero.maxHp, hero.hp + amt);
    logs.push(`${hero.name} +${hero.hp - before} HP`);
  });
  appendLog(`Rested at Campfire: ${logs.join(", ")}.`, "heal");
  closeRewardModal();
  renderAll();
  processPendingEvolutionModal();
}

function openEvolutionModal(hero) {
  const modal = document.getElementById("evolution-modal");
  const titleEl = document.getElementById("evolution-modal-title");
  const subEl = document.getElementById("evolution-modal-subtitle");
  const gridEl = document.getElementById("evolution-choices-grid");
  if (!modal || !gridEl) return;

  const cls = gameData.classesById.get(hero.classId);
  state.activeEvolutionHeroUid = hero.uid;

  if (titleEl) titleEl.textContent = `Class Evolution — ${hero.name} (Lv.${hero.level})`;
  if (subEl) {
    subEl.textContent =
      "Choose a permanent Tier-2 branching specialization to upgrade stats and unlock a signature grid skill.";
  }

  gridEl.innerHTML = (cls?.evolutions || [])
    .map((evo) => {
      const sk = gameData.skillsById.get(evo.unlock_skill);
      const spriteMeta = gameData.sprites?.units?.[evo.id] || { primary: "#d6a24a", badge: "EV" };
      return `
        <button
          type="button"
          id="evo-choice-${evo.id}"
          class="evolution-choice-card"
          data-evo-id="${evo.id}"
        >
          <div class="evolution-card-top">
            <span class="unit-token-pill" style="--token-color: ${spriteMeta.primary}">${escapeHtml(spriteMeta.badge)}</span>
            <div>
              <div class="evolution-card-name">${escapeHtml(evo.name)}</div>
              <div class="evolution-card-title">${escapeHtml(evo.title || "")}</div>
            </div>
          </div>
          <p class="evolution-card-desc">${escapeHtml(evo.description)}</p>
          <div class="evolution-bonuses">
            <span>+${evo.hp_bonus} Max HP</span>
            ${evo.move_bonus ? `<span>+${evo.move_bonus} Move</span>` : ""}
          </div>
          ${
            sk
              ? `<div class="evolution-skill-box">
                  <strong>Unlocks: ${escapeHtml(sk.name)} (${sk.ap_cost} AP)</strong>
                  <span>${escapeHtml(sk.description)}</span>
                </div>`
              : ""
          }
          <span class="reward-relic-cta">Evolve into ${escapeHtml(evo.name)} &rarr;</span>
        </button>
      `;
    })
    .join("");

  gridEl.querySelectorAll("[data-evo-id]").forEach((btn) => {
    btn.addEventListener("click", () => {
      applyHeroEvolution(hero.uid, btn.getAttribute("data-evo-id"));
    });
  });

  modal.hidden = false;
}

function closeEvolutionModal() {
  const modal = document.getElementById("evolution-modal");
  if (modal) modal.hidden = true;
  state.activeEvolutionHeroUid = null;
}

function openPartyModal() {
  state.modalPartyDraft = [...state.selectedPartyIds];
  renderPartyModalChoices();
  const modal = document.getElementById("party-modal");
  if (modal) modal.hidden = false;
}

function closePartyModal() {
  const modal = document.getElementById("party-modal");
  if (modal) modal.hidden = true;
}

function toggleDraftClass(classId) {
  const idx = state.modalPartyDraft.indexOf(classId);
  if (idx >= 0) {
    state.modalPartyDraft.splice(idx, 1);
  } else if (state.modalPartyDraft.length < gameData.maxPartySize) {
    state.modalPartyDraft.push(classId);
  }
  renderPartyModalChoices();
}

function renderPartyModalChoices() {
  const grid = document.getElementById("party-classes-grid");
  const counter = document.getElementById("party-modal-count");
  const confirmBtn = document.getElementById("confirm-party-btn");
  if (!grid) return;

  grid.innerHTML = gameData.classesList
    .map((cls) => {
      const selectedOrder = state.modalPartyDraft.indexOf(cls.id);
      const isSelected = selectedOrder >= 0;
      const spriteMeta = gameData.sprites?.units?.[cls.id] || { primary: "#d6a24a", badge: "??" };
      const evoNames = (cls.evolutions || []).map((e) => e.name).join(" / ");
      const skillSummaries = cls.skills
        .map((sid) => gameData.skillsById.get(sid)?.name || sid)
        .join(", ");

      return `
        <button
          type="button"
          class="party-choice-card ${isSelected ? "is-picked" : ""}"
          data-draft-class="${cls.id}"
          aria-pressed="${isSelected}"
        >
          <div class="party-choice-top">
            <div class="party-choice-identity">
              <span class="unit-token-pill" style="--token-color: ${spriteMeta.primary}">${escapeHtml(spriteMeta.badge)}</span>
              <div>
                <div class="party-choice-name">${escapeHtml(cls.name)}</div>
                <div class="party-choice-hp">${cls.max_hp} HP • Move ${cls.move_range}</div>
              </div>
            </div>
            <span class="party-slot-indicator">${isSelected ? `#${selectedOrder + 1}` : "+"}</span>
          </div>
          <p class="party-choice-flavor">${escapeHtml(cls.flavor || "")}</p>
          <p class="party-choice-skills"><strong>Skills:</strong> ${escapeHtml(skillSummaries)}</p>
          <p class="party-choice-passive"><strong>Lv.2 Branches:</strong> ${escapeHtml(evoNames)}</p>
        </button>
      `;
    })
    .join("");

  grid.querySelectorAll("[data-draft-class]").forEach((btn) => {
    btn.addEventListener("click", () => toggleDraftClass(btn.getAttribute("data-draft-class")));
  });

  const count = state.modalPartyDraft.length;
  if (counter) {
    counter.textContent = `${count} Crawler${count === 1 ? "" : "s"} Selected (${gameData.minPartySize}–${gameData.maxPartySize} allowed)`;
  }
  if (confirmBtn) {
    confirmBtn.disabled = count < gameData.minPartySize || count > gameData.maxPartySize;
  }
}

function confirmPartyModal() {
  const count = state.modalPartyDraft.length;
  if (count < gameData.minPartySize || count > gameData.maxPartySize) return;
  state.selectedPartyIds = [...state.modalPartyDraft];
  closePartyModal();
  startNewRun();
}

function openOutcomeModal(kind) {
  const modal = document.getElementById("outcome-modal");
  const title = document.getElementById("outcome-title");
  const message = document.getElementById("outcome-message");
  const roomsStatEl = document.getElementById("summary-rooms-cleared");
  const turnsStatEl = document.getElementById("summary-total-turns");
  const viewersStatEl = document.getElementById("summary-viewers");
  const relicsListEl = document.getElementById("summary-relics-list");
  if (!modal || !title || !message) return;

  if (kind === "victory") {
    title.textContent = "Floor 1 Broadcast Complete!";
    title.className = "modal-title outcome-victory";
    message.textContent = "The Crypt Lord is scrap and the stairwell down is open. Ratings are through the roof!";
  } else {
    title.textContent = "Signal Lost — Party Fallen";
    title.className = "modal-title outcome-defeat";
    message.textContent = `Your squad wiped in ${state.activeEncounter?.name || "the catacombs"}. Sponsors are already pivoting.`;
  }

  if (roomsStatEl) {
    roomsStatEl.textContent = `${state.clearedEncounters.size} / ${(state.floor?.encounters || []).length}`;
  }
  if (turnsStatEl) turnsStatEl.textContent = `${state.totalTurns}`;
  if (viewersStatEl) viewersStatEl.textContent = state.viewers.toLocaleString();

  if (relicsListEl) {
    const heroBadges = state.heroes
      .map((h) => `<span class="summary-relic-pill">${escapeHtml(h.name)} (Lv.${h.level})</span>`)
      .join("");
    const relicBadges = state.relics
      .map((r) => `<span class="summary-relic-pill">${escapeHtml(r.name)}</span>`)
      .join("");
    relicsListEl.innerHTML = `${heroBadges}${relicBadges}`;
  }

  modal.hidden = false;
}

function closeOutcomeModal() {
  const modal = document.getElementById("outcome-modal");
  if (modal) modal.hidden = true;
}

/* ============================================================================
   13. COMBAT LOG & UTILITY HELPERS
   ============================================================================ */

function appendLog(message, tone = "normal") {
  const logEl = document.getElementById("combat-log");
  if (!logEl) return;
  const row = document.createElement("div");
  row.className = `log-entry log-${tone}`;
  row.textContent = message;
  logEl.appendChild(row);
  logEl.scrollTop = logEl.scrollHeight;
}

function clearCombatLog() {
  const logEl = document.getElementById("combat-log");
  if (logEl) logEl.innerHTML = "";
}

function pulseRelicChip(relicId) {
  const chip = document.getElementById(`relic-chip-${relicId}`);
  if (!chip) return;
  chip.classList.remove("is-pulsing");
  void chip.offsetWidth;
  chip.classList.add("is-pulsing");
  setTimeout(() => chip.classList.remove("is-pulsing"), 520);
}

function escapeHtml(value) {
  return String(value ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

/* ============================================================================
   14. BOOTSTRAP, KEYBOARD & CONTROL BINDINGS
   ============================================================================ */

function bindControls() {
  const canvas = document.getElementById("dungeon-canvas");
  if (canvas) {
    canvas.addEventListener("click", handleCanvasClick);
    canvas.addEventListener("mousemove", handleCanvasMouseMove);
    canvas.addEventListener("mouseleave", () => window.IsoRenderer?.setHoveredTile(null));
  }

  document.getElementById("open-party-btn")?.addEventListener("click", openPartyModal);
  document.getElementById("restart-btn")?.addEventListener("click", startNewRun);
  document.getElementById("end-turn-btn")?.addEventListener("click", endPlayerTurn);
  document.getElementById("cancel-target-btn")?.addEventListener("click", () => cancelPendingSkill());
  document.getElementById("clear-log-btn")?.addEventListener("click", clearCombatLog);
  document.getElementById("campfire-rest-btn")?.addEventListener("click", selectRewardCampfire);

  document.getElementById("close-party-btn")?.addEventListener("click", closePartyModal);
  document.getElementById("cancel-party-btn")?.addEventListener("click", closePartyModal);
  document.getElementById("confirm-party-btn")?.addEventListener("click", confirmPartyModal);

  document.getElementById("outcome-replay-btn")?.addEventListener("click", startNewRun);
  document.getElementById("outcome-party-btn")?.addEventListener("click", () => {
    closeOutcomeModal();
    openPartyModal();
  });

  // Mobile/On-screen Isometric D-pad controls
  document.getElementById("dpad-nw")?.addEventListener("click", () => stepExploration(0, -1));
  document.getElementById("dpad-ne")?.addEventListener("click", () => stepExploration(1, 0));
  document.getElementById("dpad-sw")?.addEventListener("click", () => stepExploration(-1, 0));
  document.getElementById("dpad-se")?.addEventListener("click", () => stepExploration(0, 1));

  document.getElementById("party-modal")?.addEventListener("click", (e) => {
    if (e.target.id === "party-modal") closePartyModal();
  });

  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape") {
      const partyModal = document.getElementById("party-modal");
      if (partyModal && !partyModal.hidden) {
        closePartyModal();
      } else if (state.pendingSkill) {
        cancelPendingSkill();
      }
      return;
    }

    if (state.mode !== "explore" || isAnyModalOpen()) return;

    // Intuitive isometric directional movement (WASD / Arrow Keys)
    if (e.key === "ArrowUp" || e.key === "w" || e.key === "W") {
      e.preventDefault();
      stepExploration(0, -1);
    } else if (e.key === "ArrowDown" || e.key === "s" || e.key === "S") {
      e.preventDefault();
      stepExploration(0, 1);
    } else if (e.key === "ArrowLeft" || e.key === "a" || e.key === "A") {
      e.preventDefault();
      stepExploration(-1, 0);
    } else if (e.key === "ArrowRight" || e.key === "d" || e.key === "D") {
      e.preventDefault();
      stepExploration(1, 0);
    }
  });
}

async function bootCryptfall() {
  bindControls();
  try {
    await loadGameData();
    const canvas = document.getElementById("dungeon-canvas");
    if (canvas && window.IsoRenderer) {
      window.IsoRenderer.loadManifest(gameData.sprites);
      window.IsoRenderer.init(canvas, getIsoRenderState);
    }
    startNewRun();
  } catch (error) {
    console.error(error);
    appendLog(
      `Data Load Error: ${error.message} Serve the repository over HTTP or GitHub Pages so fetch("./data/...") works.`,
      "death"
    );
  }
}

window.addEventListener("DOMContentLoaded", bootCryptfall);
