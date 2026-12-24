/**
 * Cryptfall — Data-Driven 4-Phase Tactical Roguelike Engine
 * Pure vanilla ES2022 JavaScript. Zero frameworks, zero build step.
 * All classes, skills, enemies, relics, and encounters are loaded from ./data/*.json.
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
  single_enemy: "Single Enemy",
  all_enemies: "All Enemies",
  single_ally: "Single Ally",
  all_heroes: "All Allies"
};

const ROOM_TYPE_LABELS = {
  skirmish: "Skirmish",
  elite: "Elite",
  boss: "Boss"
};

const UNIT_EMBLEMS = {
  fighter: `<svg viewBox="0 0 48 48" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2">
    <path d="M24 5L39 11V23C39 32.5 32.6 39.8 24 43C15.4 39.8 9 32.5 9 23V11L24 5Z" fill="rgba(214, 162, 74, 0.14)" stroke="#d6a24a"/>
    <path d="M24 12V34M16 20H32" stroke="#f0d399" stroke-width="2.2" stroke-linecap="round"/>
  </svg>`,
  rogue: `<svg viewBox="0 0 48 48" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2">
    <path d="M35 8L17 26L12 36L22 31L40 13L35 8Z" fill="rgba(82, 183, 136, 0.15)" stroke="#52b788"/>
    <path d="M13 23L25 35" stroke="#95d5b2" stroke-width="2.2" stroke-linecap="round"/>
    <circle cx="34.5" cy="13.5" r="1.6" fill="#95d5b2" stroke="none"/>
  </svg>`,
  wizard: `<svg viewBox="0 0 48 48" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2">
    <path d="M24 6C29 14 35 19 35 27C35 33.6 30.1 39 24 39C17.9 39 13 33.6 13 27C13 21.5 16.5 17.5 19 13.5C19.5 17 21.5 18.5 24 6Z" fill="rgba(229, 118, 66, 0.16)" stroke="#e57642"/>
    <path d="M24 21C26.8 24.5 28 26.8 28 29.5C28 31.8 26.2 33.6 24 33.6C21.8 33.6 20 31.8 20 29.5C20 26.8 21.2 24.5 24 21Z" fill="#f6bd60" stroke="none"/>
  </svg>`,
  cleric: `<svg viewBox="0 0 48 48" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2">
    <circle cx="24" cy="24" r="15" fill="rgba(233, 196, 106, 0.14)" stroke="#e9c46a"/>
    <path d="M24 12V36M14 22H34" stroke="#faedcd" stroke-width="2.6" stroke-linecap="round"/>
  </svg>`,
  necromancer: `<svg viewBox="0 0 48 48" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2">
    <path d="M13 23C13 14.8 17.6 9.5 24 9.5C30.4 9.5 35 14.8 35 23C35 28 32.2 31.3 29.5 33.2V38H18.5V33.2C15.8 31.3 13 28 13 23Z" fill="rgba(126, 178, 168, 0.14)" stroke="#7eb2a8"/>
    <circle cx="19.5" cy="22" r="2.4" fill="#d8e2dc" stroke="none"/>
    <circle cx="28.5" cy="22" r="2.4" fill="#d8e2dc" stroke="none"/>
    <path d="M21 33.5V38M24 33.5V38M27 33.5V38" stroke="#d8e2dc" stroke-width="1.6"/>
  </svg>`,
  skeleton: `<svg viewBox="0 0 36 36" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.8">
    <path d="M10 16C10 11 13.4 7.5 18 7.5C22.6 7.5 26 11 26 16C26 19.6 24 21.8 22 23.2V27H14V23.2C12 21.8 10 19.6 10 16Z" fill="rgba(216, 226, 220, 0.12)" stroke="#c7d3cc"/>
    <circle cx="15" cy="15.5" r="1.6" fill="#e5ece8" stroke="none"/>
    <circle cx="21" cy="15.5" r="1.6" fill="#e5ece8" stroke="none"/>
  </svg>`,
  goblin_raider: `<svg viewBox="0 0 48 48" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2">
    <path d="M7 18L15.5 20C16.8 13.8 19.8 10.5 24 10.5C28.2 10.5 31.2 13.8 32.5 20L41 18L33.5 26.5C32.2 33.5 28.4 37.5 24 37.5C19.6 37.5 15.8 33.5 14.5 26.5L7 18Z" fill="rgba(122, 168, 96, 0.15)" stroke="#84a96c"/>
    <circle cx="19.5" cy="23" r="2" fill="#e05a47" stroke="none"/>
    <circle cx="28.5" cy="23" r="2" fill="#e05a47" stroke="none"/>
    <path d="M18.5 30.5L21.5 28.5L24 30.5L26.5 28.5L29.5 30.5" stroke="#d8e2dc" stroke-width="1.8" stroke-linecap="round"/>
  </svg>`,
  crypt_knight: `<svg viewBox="0 0 48 48" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2">
    <path d="M12 15L24 7L36 15V29C36 35.5 30.6 39.6 24 42C17.4 39.6 12 35.5 12 29V15Z" fill="rgba(209, 86, 72, 0.15)" stroke="#d15648"/>
    <path d="M17 22H31M24 22V35" stroke="#f2b8b2" stroke-width="2.3" stroke-linecap="round"/>
    <path d="M17.5 17.5L21.5 19.5M30.5 17.5L26.5 19.5" stroke="#f0d399" stroke-width="2" stroke-linecap="round"/>
  </svg>`,
  crypt_lord: `<svg viewBox="0 0 48 48" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2">
    <path d="M9 17L15 8L21 15L24 6L27 15L33 8L39 17L35 33C33 38.5 28.8 42 24 43C19.2 42 15 38.5 13 33L9 17Z" fill="rgba(201, 74, 63, 0.22)" stroke="#e06d3b"/>
    <path d="M17 24L22 26M31 24L26 26" stroke="#f6bd60" stroke-width="2.3" stroke-linecap="round"/>
    <path d="M19 34H29M24 28V39" stroke="#f2b8b2" stroke-width="2" stroke-linecap="round"/>
  </svg>`
};

const RELIC_ICONS = {
  on_combat_start: `<svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.9">
    <path d="M12 3L19 7V13C19 17.4 16 20.6 12 22C8 20.6 5 17.4 5 13V7L12 3Z"/>
    <path d="M12 8V16M9 11H15" stroke-linecap="round"/>
  </svg>`,
  on_turn_start: `<svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.9">
    <circle cx="12" cy="12" r="7"/>
    <path d="M12 2V4M12 20V22M2 12H4M20 12H22M12 9V12L14.5 13.5" stroke-linecap="round"/>
  </svg>`,
  on_status_applied: `<svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.9">
    <path d="M10 3H14M11 3V8L6.5 16.2C5.8 17.5 6.7 19.2 8.2 19.2H15.8C17.3 19.2 18.2 17.5 17.5 16.2L13 8V3"/>
    <path d="M8 14.5H16" stroke-linecap="round"/>
  </svg>`,
  on_block_gained: `<svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.9">
    <path d="M12 3L20 7V12.5C20 17 16.6 20.3 12 21.8C7.4 20.3 4 17 4 12.5V7L12 3Z"/>
    <path d="M8.5 12L12 8.5L15.5 12L12 15.5Z"/>
  </svg>`,
  on_kill: `<svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.9">
    <path d="M7 4H17V9C17 12.2 14.8 14.5 12 14.5C9.2 14.5 7 12.2 7 9V4Z"/>
    <path d="M12 14.5V20M8.5 20H15.5" stroke-linecap="round"/>
  </svg>`,
  passive_modifier: `<svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.9">
    <path d="M12 3L14.6 8.5L20.5 9.3L16.2 13.5L17.3 19.5L12 16.6L6.7 19.5L7.8 13.5L3.5 9.3L9.4 8.5L12 3Z"/>
  </svg>`
};

const gameData = {
  classesById: new Map(),
  classesList: [],
  defaultParty: [],
  skillsById: new Map(),
  enemiesById: new Map(),
  relicsById: new Map(),
  relicsList: [],
  rooms: [],
  reviveHpRatio: 0.25,
  campfireHealRatio: 0.4,
  rewardRelicChoices: 3
};

const state = {
  loaded: false,
  // 3-Room Run State
  currentRoomIndex: 0,
  roomsCleared: 0,
  relics: [],
  totalTurns: 0,
  rewardChoices: [],
  lastRevivedHeroes: [],
  inspectedRelicId: null,
  // Per-Room Combat State
  turn: 1,
  phase: "UPKEEP", // UPKEEP | PLAYER | MINION | ENEMY
  ap: BASE_PARTY_AP,
  baseAp: BASE_PARTY_AP,
  selectedPartyIds: [],
  modalPartyDraft: [],
  heroes: [],
  minions: [],
  enemies: [],
  activeHeroUid: null,
  pendingSkill: null, // { heroUid, skillId }
  isBusy: false,
  outcome: null, // null | "room_cleared" | "victory" | "defeat"
  combatRunId: 0,
  // Transient resolution tracking for resolveEffect(), passives, and relics
  lastEffectTarget: null,
  lastOverheal: 0,
  lastTriggerKiller: null,
  activePassiveLocks: new Set(),
  activeRelicLocks: new Set(),
  suppressDeathTriggers: false
};

const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function getEmblem(id) {
  return UNIT_EMBLEMS[id] || UNIT_EMBLEMS.fighter;
}

function getRelicIcon(relic) {
  return RELIC_ICONS[relic?.trigger] || RELIC_ICONS.passive_modifier;
}

/* ============================================================================
   1. DATA LOADING VIA RELATIVE FETCH
   ============================================================================ */

async function loadGameData() {
  const [classesRes, skillsRes, enemiesRes, relicsRes, encountersRes] = await Promise.all([
    fetch("./data/classes.json"),
    fetch("./data/skills.json"),
    fetch("./data/enemies.json"),
    fetch("./data/relics.json"),
    fetch("./data/encounters.json")
  ]);

  const responses = [classesRes, skillsRes, enemiesRes, relicsRes, encountersRes];
  const failed = responses.find((res) => !res.ok);
  if (failed) {
    throw new Error(`Failed to load ${failed.url} (HTTP ${failed.status}).`);
  }

  const [classesJson, skillsJson, enemiesJson, relicsJson, encountersJson] = await Promise.all(
    responses.map((res) => res.json())
  );

  gameData.classesList = classesJson.classes || [];
  gameData.classesById = new Map(gameData.classesList.map((c) => [c.id, c]));
  gameData.defaultParty = classesJson.default_party || ["fighter", "wizard", "necromancer"];

  const skillsList = skillsJson.skills || [];
  gameData.skillsById = new Map(skillsList.map((s) => [s.id, s]));

  const enemiesList = enemiesJson.enemies || [];
  gameData.enemiesById = new Map(enemiesList.map((e) => [e.id, e]));

  gameData.relicsList = relicsJson.relics || [];
  gameData.relicsById = new Map(gameData.relicsList.map((r) => [r.id, r]));

  gameData.rooms = encountersJson.rooms || [];
  gameData.reviveHpRatio = Number(encountersJson.revive_hp_ratio) || 0.25;
  gameData.campfireHealRatio = Number(encountersJson.campfire_heal_ratio) || 0.4;
  gameData.rewardRelicChoices = Number(encountersJson.reward_relic_choices) || 3;

  state.selectedPartyIds = [...gameData.defaultParty];
  state.loaded = true;
}

/* ============================================================================
   2. 3-ROOM RUN & ENCOUNTER INITIALIZATION
   ============================================================================ */

function startNewRun() {
  state.currentRoomIndex = 0;
  state.roomsCleared = 0;
  state.relics = [];
  state.totalTurns = 0;
  state.rewardChoices = [];
  state.lastRevivedHeroes = [];
  state.inspectedRelicId = null;

  state.heroes = state.selectedPartyIds.map((classId, index) => {
    const cls = gameData.classesById.get(classId);
    if (!cls) {
      throw new Error(`Unknown class id "${classId}" in party selection.`);
    }
    const cooldowns = {};
    cls.skills.forEach((skillId) => {
      cooldowns[skillId] = 0;
    });

    return {
      uid: `hero_${index}`,
      team: "hero",
      classId: cls.id,
      name: cls.name,
      title: cls.title || "",
      hp: cls.max_hp,
      maxHp: cls.max_hp,
      block: 0,
      statuses: {},
      skills: [...cls.skills],
      cooldowns,
      passive: cls.passive
    };
  });

  closeRewardModal();
  closeOutcomeModal();
  clearCombatLog();
  appendLog(
    `New dungeon run started with ${state.heroes.map((h) => h.name).join(", ")}.`,
    "system"
  );

  startRoomCombat(0);
}

function startRoomCombat(roomIndex) {
  state.combatRunId += 1;
  const runId = state.combatRunId;

  const room = gameData.rooms[roomIndex];
  if (!room) {
    throw new Error(`Missing room definition at index ${roomIndex}.`);
  }

  state.currentRoomIndex = roomIndex;
  state.turn = 1;
  state.totalTurns += 1;
  state.phase = "UPKEEP";
  state.ap = state.baseAp;
  state.minions = [];
  state.pendingSkill = null;
  state.isBusy = false;
  state.outcome = null;
  state.lastEffectTarget = null;
  state.lastOverheal = 0;
  state.lastTriggerKiller = null;
  state.activePassiveLocks.clear();
  state.activeRelicLocks.clear();
  state.suppressDeathTriggers = false;

  // Preserve hero HP across rooms while resetting transient combat statuses, block, and cooldowns
  state.heroes.forEach((hero) => {
    hero.block = 0;
    hero.statuses = {};
    Object.keys(hero.cooldowns).forEach((skillId) => {
      hero.cooldowns[skillId] = 0;
    });
  });

  const firstLiving = getLivingHeroes()[0];
  state.activeHeroUid = firstLiving ? firstLiving.uid : state.heroes[0]?.uid || null;

  // Count duplicate enemy archetypes so multiple Goblin Raiders get distinct labels
  const archetypeCounts = {};
  room.enemies.forEach((enemyId) => {
    archetypeCounts[enemyId] = (archetypeCounts[enemyId] || 0) + 1;
  });
  const archetypeSeen = {};

  state.enemies = room.enemies.map((enemyId, index) => {
    const template = gameData.enemiesById.get(enemyId);
    if (!template) {
      throw new Error(`Unknown enemy id "${enemyId}" in room "${room.id}".`);
    }
    archetypeSeen[enemyId] = (archetypeSeen[enemyId] || 0) + 1;
    const suffix =
      archetypeCounts[enemyId] > 1
        ? ` ${String.fromCharCode(64 + archetypeSeen[enemyId])}`
        : "";

    return {
      uid: `enemy_${index}`,
      team: "enemy",
      enemyId: template.id,
      name: `${template.name}${suffix}`,
      isBoss: Boolean(template.is_boss),
      hp: template.max_hp,
      maxHp: template.max_hp,
      block: 0,
      gainedBlockThisPhase: false,
      statuses: {},
      intentPattern: template.intent_pattern,
      intentIndex: 0,
      telegraphedIntent: null
    };
  });

  closeRewardModal();
  closeOutcomeModal();

  const roomTag = ROOM_TYPE_LABELS[room.type] || room.type;
  appendLog(
    `=== Room ${roomIndex + 1} / ${gameData.rooms.length}: ${room.name} (${roomTag}) ===`,
    "system"
  );

  renderAll();
  runUpkeepPhase(runId);
}

/* ============================================================================
   3. RELIC SYSTEM & PASSIVE MODIFIERS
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

    if (relic.condition) {
      if (relic.condition.status && relic.condition.status !== context.status) {
        continue;
      }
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
        statuses: {}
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
  // Fisher-Yates shuffle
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
      `Fallen heroes revived at ${Math.round(gameData.reviveHpRatio * 100)}% Max HP: ${revived.join(", ")}.`,
      "heal"
    );
  }
}

/* ============================================================================
   4. ATOMIC EFFECT RESOLVER — resolveEffect(source, target, effect)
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

  // Taunt always overrides single-target enemy attacks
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

  if (rule === "front_hero") {
    return living[0];
  }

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

  // Conditional multiplier if target has any required status (e.g. Rogue Backstab)
  if (effect.bonus_if_target_has && target?.statuses) {
    const required = Array.isArray(effect.bonus_if_target_has)
      ? effect.bonus_if_target_has
      : [effect.bonus_if_target_has];
    const hasCondition = required.some((statusKey) => (target.statuses[statusKey] || 0) > 0);
    if (hasCondition) {
      dmg *= Number(effect.bonus_multiplier) || 1;
    }
  }

  // +3 flat damage if source has Bless
  if (source?.statuses && (source.statuses.bless || 0) > 0) {
    dmg += 3;
  }

  // 1.5x incoming damage if target has Vulnerable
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

  animateCardHit(target.uid);
  if (remaining > 0) {
    spawnFloatingTag(target.uid, `-${remaining}`, options.tagTone || "damage");
  } else if (absorbed > 0) {
    spawnFloatingTag(target.uid, "Blocked", "block");
  }

  const sourceLabel = options.label || source?.name || "Effect";
  const blockSuffix = absorbed > 0 ? ` (${absorbed} absorbed by Block)` : "";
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

  // Ensure active hero points to a living hero if the active hero died
  if (victim.team === "hero" && state.activeHeroUid === victim.uid) {
    const nextLiving = getLivingHeroes()[0];
    state.activeHeroUid = nextLiving ? nextLiving.uid : null;
  }

  if (state.suppressDeathTriggers) return;

  // Trigger killer's on_kill passive (e.g. Rogue +1 AP) and on_kill relics (e.g. Blood Chalice)
  if (killer && killer.team === "hero" && victim.team === "enemy" && killer.hp > 0) {
    triggerHeroPassive(killer, "on_kill", victim);
    triggerRelics("on_kill", { killer, victim, target: killer });
  }

  // Trigger any living hero's on_any_death passive (e.g. Necromancer summon Skeleton)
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
    appendLog(
      `[Passive] ${hero.name} — ${hero.passive.name || triggerType}: ${hero.passive.description}`,
      "passive"
    );
    resolveEffect(hero, contextTarget || hero, hero.passive.effect);
  } finally {
    state.activePassiveLocks.delete(lockKey);
    state.lastEffectTarget = savedTarget;
    state.lastOverheal = savedOverheal;
  }
}

/**
 * Single atomic effect dispatcher used by all hero skills, passives, relics, minions, and enemy intents.
 */
function resolveEffect(source, target, effect) {
  if (!effect || !effect.type) return;

  // Group multi-target overrides directly inside resolveEffect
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

      spawnFloatingTag(resolvedTarget.uid, `+${amount} Block`, "block");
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
        spawnFloatingTag(resolvedTarget.uid, `+${actualHeal} HP`, "heal");
      } else if (overheal > 0) {
        spawnFloatingTag(resolvedTarget.uid, `Overheal +${overheal}`, "heal");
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
      spawnFloatingTag(resolvedTarget.uid, `+${stacks} ${label}`, "status");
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

      appendLog(
        `${source.name} detonates ${stacks} ${label} on ${resolvedTarget.name} for ${detonateDamage} damage!`,
        "damage"
      );
      inflictRawDamage(source, resolvedTarget, detonateDamage, {
        label: `${label} Detonation`,
        tagTone: "burn"
      });
      break;
    }

    case "summon": {
      const maxCount = Number(effect.max_count) || 3;
      if (state.minions.length >= maxCount) {
        appendLog(
          `${source.name} cannot summon another Skeleton (max ${maxCount} active).`,
          "muted"
        );
        return;
      }
      const baseAttack = Number(effect.attack) || 4;
      const minion = {
        uid: `minion_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
        team: "minion",
        unitId: effect.unit || "skeleton",
        name: effect.name || "Skeleton",
        attack: baseAttack
      };
      state.minions.push(minion);
      const effectiveAtk = getEffectiveMinionAttack(minion);
      appendLog(
        `${source.name} summons a ${minion.name} (${effectiveAtk} ATK) [${state.minions.length}/${maxCount}].`,
        "summon"
      );
      break;
    }

    case "sacrifice_minion": {
      const count = Math.max(1, Math.floor(Number(effect.value ?? effect.count) || 1));
      let sacrificed = 0;
      state.suppressDeathTriggers = true;
      try {
        for (let i = 0; i < count; i += 1) {
          if (state.minions.length > 0) {
            state.minions.pop();
            sacrificed += 1;
          }
        }
      } finally {
        state.suppressDeathTriggers = false;
      }
      if (sacrificed > 0) {
        appendLog(
          `${source.name} sacrifices ${sacrificed} Skeleton${sacrificed > 1 ? "s" : ""}!`,
          "summon"
        );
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

    default: {
      console.warn(`Unhandled atomic effect type: "${effect.type}"`, effect);
    }
  }
}

/* ============================================================================
   5. STRICT 4-PHASE COMBAT LOOP
   1. UPKEEP -> 2. PLAYER -> 3. MINION -> 4. ENEMY
   ============================================================================ */

function checkCombatOutcome() {
  if (state.outcome) return true;

  const heroesAlive = getLivingHeroes().length > 0;
  const enemiesAlive = getLivingEnemies().length > 0;
  const currentRoom = gameData.rooms[state.currentRoomIndex];

  if (!enemiesAlive) {
    state.isBusy = false;
    state.pendingSkill = null;
    state.roomsCleared = Math.max(state.roomsCleared, state.currentRoomIndex + 1);

    const isFinalRoom = state.currentRoomIndex >= gameData.rooms.length - 1;

    if (!isFinalRoom) {
      state.outcome = "room_cleared";
      appendLog(
        `Room ${state.currentRoomIndex + 1} (${currentRoom?.name || "Chamber"}) cleared on Turn ${state.turn}!`,
        "system"
      );
      reviveFallenHeroesPostRoom();
      state.rewardChoices = pickRandomUnownedRelics(gameData.rewardRelicChoices);
      renderAll();
      openRewardModal();
      return true;
    }

    state.outcome = "victory";
    appendLog(
      `Dungeon Cleared! ${currentRoom?.name || "Final Sanctum"} conquered in ${state.totalTurns} total turns!`,
      "system"
    );
    renderAll();
    openOutcomeModal("victory");
    return true;
  }

  if (!heroesAlive) {
    state.outcome = "defeat";
    state.isBusy = false;
    state.pendingSkill = null;
    appendLog(
      `Party defeated in Room ${state.currentRoomIndex + 1} (${currentRoom?.name || "Crypt"}) on Turn ${state.turn}.`,
      "death"
    );
    renderAll();
    openOutcomeModal("defeat");
    return true;
  }

  return false;
}

function tickStartOfTurnDots(unit) {
  if (!unit || unit.hp <= 0) return;

  // Poison: deals stacks damage (bypasses Block), then reduces by 1
  if ((unit.statuses.poison || 0) > 0 && unit.hp > 0) {
    const stacks = unit.statuses.poison;
    unit.statuses.poison -= 1;
    if (unit.statuses.poison <= 0) delete unit.statuses.poison;
    inflictRawDamage({ name: "Poison", team: "status" }, unit, stacks, {
      bypassBlock: true,
      label: "Poison",
      tagTone: "poison"
    });
  }

  // Burn: deals stacks damage (absorbed by Block), then reduces by 1
  if ((unit.statuses.burn || 0) > 0 && unit.hp > 0) {
    const stacks = unit.statuses.burn;
    unit.statuses.burn -= 1;
    if (unit.statuses.burn <= 0) delete unit.statuses.burn;
    inflictRawDamage({ name: "Burn", team: "status" }, unit, stacks, {
      bypassBlock: false,
      label: "Burn",
      tagTone: "burn"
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
    summary: step.summary || "",
    effects: step.effects,
    previewHeroUid
  };
}

async function runUpkeepPhase(runId = state.combatRunId) {
  if (runId !== state.combatRunId || checkCombatOutcome()) return;

  state.isBusy = true;
  state.pendingSkill = null;
  state.phase = "UPKEEP";
  appendLog(`— Turn ${state.turn}: UPKEEP —`, "phase");

  // 1. Refresh shared party AP to 4
  state.ap = state.baseAp;

  // 2. Tick start-of-turn Poison and Burn damage (then reduce each by 1)
  const allCombatants = [...state.heroes, ...state.enemies];
  for (const unit of allCombatants) {
    if (unit.hp > 0) {
      tickStartOfTurnDots(unit);
    }
  }

  if (checkCombatOutcome()) return;

  // 3. Trigger on_combat_start relics on Turn 1, then on_turn_start relics on every turn
  if (state.turn === 1) {
    triggerRelics("on_combat_start");
    if (checkCombatOutcome()) return;
  }

  triggerRelics("on_turn_start");
  if (checkCombatOutcome()) return;

  // 4. Lock & display surviving enemies' telegraphed intents
  state.enemies.forEach((enemy) => lockEnemyIntent(enemy));

  // Ensure active hero selection points to a living hero
  if (!state.activeHeroUid || !getLivingHeroes().some((h) => h.uid === state.activeHeroUid)) {
    state.activeHeroUid = getLivingHeroes()[0]?.uid || null;
  }

  renderAll();
  await delay(340);
  if (runId !== state.combatRunId || checkCombatOutcome()) return;

  // Enter Phase 2: PLAYER
  state.phase = "PLAYER";
  state.isBusy = false;
  renderAll();
}

async function endPlayerTurn() {
  if (state.phase !== "PLAYER" || state.isBusy || state.outcome) return;
  const runId = state.combatRunId;

  cancelPendingSkill(false);
  state.isBusy = true;

  // =========================================================================
  // PHASE 3: MINION
  // =========================================================================
  state.phase = "MINION";
  renderAll();

  if (state.minions.length > 0) {
    appendLog(`— Turn ${state.turn}: MINION PHASE —`, "phase");
    for (const minion of [...state.minions]) {
      if (runId !== state.combatRunId || checkCombatOutcome()) return;
      const livingEnemies = getLivingEnemies();
      if (livingEnemies.length === 0) break;

      const randomEnemy = livingEnemies[Math.floor(Math.random() * livingEnemies.length)];
      const effectiveAtk = getEffectiveMinionAttack(minion);
      animateCardLunge(minion.uid, "right");
      resolveEffect(minion, randomEnemy, { type: "damage", value: effectiveAtk });
      renderAll();
      if (checkCombatOutcome()) return;
      await delay(300);
    }
  } else {
    await delay(160);
  }

  if (runId !== state.combatRunId || checkCombatOutcome()) return;

  // =========================================================================
  // PHASE 4: ENEMY
  // =========================================================================
  state.phase = "ENEMY";
  appendLog(`— Turn ${state.turn}: ENEMY PHASE —`, "phase");

  // Expire enemies' previous-round Block before they execute new intents
  state.enemies.forEach((enemy) => {
    enemy.block = 0;
    enemy.gainedBlockThisPhase = false;
  });
  renderAll();

  for (const enemy of state.enemies) {
    if (runId !== state.combatRunId || checkCombatOutcome()) return;
    if (enemy.hp <= 0) continue;

    const intent =
      enemy.telegraphedIntent ||
      (() => {
        lockEnemyIntent(enemy);
        return enemy.telegraphedIntent;
      })();

    if (!intent) continue;

    animateCardLunge(enemy.uid, "left");
    appendLog(`${enemy.name} executes ${intent.name}!`, "enemy-hit");

    state.lastEffectTarget = null;
    intent.effects.forEach((eff) => {
      if (eff.target === "front_hero" || eff.target === "random_hero") {
        const chosenHero = chooseHeroTarget(eff.target, intent.previewHeroUid);
        if (chosenHero) {
          resolveEffect(enemy, chosenHero, { ...eff, target: "explicit" });
        }
      } else {
        resolveEffect(enemy, enemy, eff);
      }
    });

    enemy.intentIndex = (enemy.intentIndex + 1) % enemy.intentPattern.length;
    renderAll();

    if (checkCombatOutcome()) return;
    await delay(400);
  }

  if (runId !== state.combatRunId || checkCombatOutcome()) return;

  // End-of-round cleanup after enemies act:
  // 1. Reset Block to 0 (preserving Block an enemy just raised during this Enemy phase for the upcoming turn)
  state.heroes.forEach((hero) => {
    hero.block = 0;
  });
  state.enemies.forEach((enemy) => {
    if (!enemy.gainedBlockThisPhase) {
      enemy.block = 0;
    }
    enemy.gainedBlockThisPhase = false;
  });

  // 2. Tick down hero skill cooldowns by 1
  state.heroes.forEach((hero) => {
    if (hero.hp <= 0) return;
    Object.keys(hero.cooldowns).forEach((skillId) => {
      if (hero.cooldowns[skillId] > 0) {
        hero.cooldowns[skillId] -= 1;
      }
    });
  });

  // 3. Decrement Vulnerable, Bless, and Taunt by 1
  [...state.heroes, ...state.enemies].forEach((unit) => {
    if (unit.hp <= 0) return;
    ["vulnerable", "bless", "taunt"].forEach((statusKey) => {
      if ((unit.statuses[statusKey] || 0) > 0) {
        unit.statuses[statusKey] -= 1;
        if (unit.statuses[statusKey] <= 0) {
          delete unit.statuses[statusKey];
        }
      }
    });
  });

  renderAll();
  await delay(180);
  if (runId !== state.combatRunId || checkCombatOutcome()) return;

  state.turn += 1;
  state.totalTurns += 1;
  runUpkeepPhase(runId);
}

/* ============================================================================
   6. PLAYER TARGETING & SKILL EXECUTION
   ============================================================================ */

function getSkillAvailability(hero, skill) {
  if (!hero || !skill) return { usable: false, reason: "Unavailable" };
  if (hero.hp <= 0) return { usable: false, reason: "Fallen" };
  if (state.phase !== "PLAYER" || state.isBusy || state.outcome) {
    return { usable: false, reason: "Wait for Player Phase" };
  }
  const cd = hero.cooldowns[skill.id] || 0;
  if (cd > 0) {
    return { usable: false, reason: `Cooldown (${cd}t)` };
  }
  const minMinions = skill.requires_minions || 0;
  if (minMinions > 0 && state.minions.length < minMinions) {
    return { usable: false, reason: `Needs ${minMinions} Skeleton` };
  }
  if (state.ap < skill.ap_cost) {
    return { usable: false, reason: `Need ${skill.ap_cost} AP` };
  }
  return { usable: true, reason: "Ready" };
}

function selectActiveHero(heroUid) {
  const hero = state.heroes.find((h) => h.uid === heroUid);
  if (!hero || hero.hp <= 0) return;

  if (state.pendingSkill && state.phase === "PLAYER" && !state.isBusy) {
    const pendingSkillObj = gameData.skillsById.get(state.pendingSkill.skillId);
    if (pendingSkillObj?.target === "single_ally") {
      castPendingSkillOnTarget(hero);
      return;
    }
  }

  state.activeHeroUid = heroUid;
  state.pendingSkill = null;
  renderAll();
}

function switchActiveHeroTab(heroUid) {
  const hero = state.heroes.find((h) => h.uid === heroUid);
  if (!hero || hero.hp <= 0) return;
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

function handleEnemyCardClick(enemyUid) {
  if (!state.pendingSkill || state.phase !== "PLAYER" || state.isBusy) return;
  const skill = gameData.skillsById.get(state.pendingSkill.skillId);
  if (!skill || skill.target !== "single_enemy") return;

  const enemy = state.enemies.find((e) => e.uid === enemyUid && e.hp > 0);
  if (!enemy) return;

  castPendingSkillOnTarget(enemy);
}

function castPendingSkillOnTarget(targetUnit) {
  if (!state.pendingSkill) return;
  const hero = state.heroes.find((h) => h.uid === state.pendingSkill.heroUid);
  const skill = gameData.skillsById.get(state.pendingSkill.skillId);
  if (!hero || !skill) return;

  executeHeroSkill(hero, skill, targetUnit);
}

function executeHeroSkill(hero, skill, targetUnit) {
  state.pendingSkill = null;
  state.ap -= skill.ap_cost;
  if (skill.cooldown > 0) {
    hero.cooldowns[skill.id] = skill.cooldown;
  }

  animateCardLunge(hero.uid, "right");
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
   7. UI RENDERING (MAP, RELIC TRAY, BATTLEFIELD & ACTION BAR)
   ============================================================================ */

function renderAll() {
  renderTopBar();
  renderDungeonProgressBar();
  renderRelicTray();
  renderPartyPanel();
  renderMinionBar();
  renderEnemyPanel();
  renderActionBar();
}

function renderTopBar() {
  const turnEl = document.getElementById("turn-badge");
  if (turnEl) {
    turnEl.textContent = `Room ${state.currentRoomIndex + 1}/${gameData.rooms.length} • Turn ${state.turn}`;
  }

  const phases = ["UPKEEP", "PLAYER", "MINION", "ENEMY"];
  phases.forEach((phaseId) => {
    const pill = document.getElementById(`phase-pill-${phaseId.toLowerCase()}`);
    if (!pill) return;
    pill.classList.toggle("is-active", state.phase === phaseId);
  });
}

function renderDungeonProgressBar() {
  const container = document.getElementById("dungeon-map-nodes");
  if (!container) return;

  container.innerHTML = gameData.rooms
    .map((room, index) => {
      const isCompleted = index < state.roomsCleared;
      const isActive = index === state.currentRoomIndex && state.outcome !== "victory";
      const isBoss = room.type === "boss";

      const nodeClasses = [
        "map-node",
        isCompleted ? "is-completed" : "",
        isActive ? "is-active" : "",
        isBoss ? "is-boss" : ""
      ]
        .filter(Boolean)
        .join(" ");

      const statusMarker = isCompleted
        ? "&#10003;"
        : isBoss
        ? "&#9760;"
        : `${index + 1}`;
      const typeLabel = ROOM_TYPE_LABELS[room.type] || room.type;

      const connector =
        index < gameData.rooms.length - 1
          ? `<span class="map-connector ${isCompleted ? "is-completed" : ""}" aria-hidden="true">&rarr;</span>`
          : "";

      return `
        <div class="${nodeClasses}" aria-current="${isActive ? "step" : "false"}">
          <span class="map-node-index">${statusMarker}</span>
          <div class="map-node-text">
            <span class="map-node-name">${index + 1}. ${escapeHtml(room.name)}</span>
            <span class="map-node-type">${escapeHtml(typeLabel)}</span>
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

  if (countEl) {
    countEl.textContent = `${state.relics.length}`;
  }
  if (!listEl) return;

  if (state.relics.length === 0) {
    listEl.innerHTML = `<span class="relic-empty-hint">Clear a room to draft relics</span>`;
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
          aria-expanded="${isInspected}"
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
  if (activeEntries.length === 0) {
    return `<span class="status-empty">No statuses</span>`;
  }
  return activeEntries
    .map(([key, count]) => {
      const def = STATUS_DEFINITIONS[key] || {
        label: key,
        tone: "neutral",
        description: key
      };
      return `<span class="status-tag status-${def.tone}" title="${escapeHtml(def.description)}">${escapeHtml(def.label)} <strong>${count}</strong></span>`;
    })
    .join("");
}

function renderPartyPanel() {
  const apValueEl = document.getElementById("ap-badge-value");
  if (apValueEl) {
    apValueEl.textContent = `${state.ap} / ${state.baseAp} AP`;
  }

  const pipsEl = document.getElementById("ap-pips");
  if (pipsEl) {
    const totalPips = Math.max(state.baseAp, state.ap);
    let pipsHtml = "";
    for (let i = 0; i < totalPips; i += 1) {
      let stateClass = "is-spent";
      if (i < state.ap) {
        stateClass = i >= state.baseAp ? "is-bonus" : "is-filled";
      }
      pipsHtml += `<span class="ap-pip ${stateClass}" aria-hidden="true"></span>`;
    }
    pipsEl.innerHTML = pipsHtml;
  }

  const container = document.getElementById("heroes-list");
  if (!container) return;

  const pendingSkillObj = state.pendingSkill
    ? gameData.skillsById.get(state.pendingSkill.skillId)
    : null;
  const isTargetingAlly = pendingSkillObj?.target === "single_ally";

  container.innerHTML = state.heroes
    .map((hero, idx) => {
      const isDead = hero.hp <= 0;
      const isActive = hero.uid === state.activeHeroUid && !isDead;
      const hpPercent = Math.max(0, Math.min(100, Math.round((hero.hp / hero.maxHp) * 100)));
      const isLowHp = !isDead && hpPercent <= 35;

      const cardClasses = [
        "unit-card",
        "hero-card",
        isActive ? "is-selected" : "",
        isDead ? "is-dead" : "",
        isTargetingAlly && !isDead ? "is-targetable-ally" : ""
      ]
        .filter(Boolean)
        .join(" ");

      const positionTag = idx === 0 ? "Front" : `Slot ${idx + 1}`;

      return `
        <article
          id="card-${hero.uid}"
          class="${cardClasses}"
          role="button"
          tabindex="${isDead ? -1 : 0}"
          aria-pressed="${isActive}"
          data-hero-uid="${hero.uid}"
        >
          <div class="unit-card-main">
            <div class="unit-emblem hero-emblem-${hero.classId}">
              ${getEmblem(hero.classId)}
            </div>
            <div class="unit-info">
              <div class="unit-header-row">
                <div class="unit-title-group">
                  <h3 class="unit-name">${escapeHtml(hero.name)}</h3>
                  <span class="unit-role-badge">${positionTag}</span>
                </div>
                <div class="unit-defenses">
                  ${
                    hero.block > 0
                      ? `<span class="block-badge" title="Absorbs incoming damage">&#128737; ${hero.block}</span>`
                      : ""
                  }
                  <span class="hp-readout ${isLowHp ? "is-critical" : ""}">${hero.hp} / ${hero.maxHp}</span>
                </div>
              </div>

              <div class="hp-track" aria-label="${escapeHtml(hero.name)} HP ${hero.hp} of ${hero.maxHp}">
                <div class="hp-fill hero-hp-fill ${isLowHp ? "is-critical" : ""}" style="width: ${hpPercent}%"></div>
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

  container.querySelectorAll("[data-hero-uid]").forEach((cardEl) => {
    const uid = cardEl.getAttribute("data-hero-uid");
    cardEl.addEventListener("click", () => selectActiveHero(uid));
    cardEl.addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") {
        e.preventDefault();
        selectActiveHero(uid);
      }
    });
  });
}

function renderMinionBar() {
  const countEl = document.getElementById("minion-count");
  if (countEl) {
    countEl.textContent = `${state.minions.length} / 3`;
  }

  const ruleEl = document.getElementById("minion-bar-rule");
  const skeletonBonus = getMinionBonusAttack("skeleton");
  if (ruleEl) {
    ruleEl.textContent = `Auto-attack random enemy (${4 + skeletonBonus} ATK)`;
  }

  const slotsEl = document.getElementById("minion-slots");
  if (!slotsEl) return;

  let html = "";
  for (let i = 0; i < 3; i += 1) {
    const minion = state.minions[i];
    if (minion) {
      const effectiveAtk = getEffectiveMinionAttack(minion);
      const isBoosted = effectiveAtk > minion.attack;
      html += `
        <div id="card-${minion.uid}" class="minion-slot is-occupied">
          <span class="minion-icon">${getEmblem(minion.unitId)}</span>
          <div class="minion-meta">
            <span class="minion-name">${escapeHtml(minion.name)}</span>
            <span class="minion-atk ${isBoosted ? "is-boosted" : ""}">${effectiveAtk} ATK</span>
          </div>
        </div>
      `;
    } else {
      html += `
        <div class="minion-slot is-empty">
          <span>Empty Summon</span>
        </div>
      `;
    }
  }
  slotsEl.innerHTML = html;
}

function describeTelegraphedIntent(enemy) {
  if (enemy.hp <= 0 || !enemy.telegraphedIntent) {
    return {
      tone: "slain",
      icon: "&#10006;",
      label: "Defeated",
      detail: ""
    };
  }

  const intent = enemy.telegraphedIntent;
  const primary = intent.effects[0];

  if (!primary) {
    return { tone: "neutral", icon: "&bull;", label: intent.name, detail: intent.summary };
  }

  const statusEffects = intent.effects
    .filter((e) => e.type === "apply_status")
    .map((e) => {
      const def = STATUS_DEFINITIONS[e.status];
      return `+${e.value} ${def ? def.label : e.status}`;
    });
  const extraText = statusEffects.length > 0 ? ` (${statusEffects.join(", ")})` : "";

  if (primary.type === "block") {
    const suffix = statusEffects.length > 0 ? `, ${statusEffects.join(", ")}` : "";
    return {
      tone: "defend",
      icon: "&#128737;",
      label: intent.name,
      detail: `+${primary.value} Block${suffix}`
    };
  }

  if (primary.target === "all_heroes") {
    const previewDmg = computeAttackDamage(enemy, null, primary);
    return {
      tone: "aoe",
      icon: "&#9876;",
      label: intent.name,
      detail: `${previewDmg} dmg${extraText} \u2192 ALL heroes`
    };
  }

  const targetHero = chooseHeroTarget(primary.target, intent.previewHeroUid);
  const previewDmg = computeAttackDamage(enemy, targetHero, primary);
  const targetName = targetHero ? targetHero.name : "Hero";

  return {
    tone: "attack",
    icon: "&#9876;",
    label: intent.name,
    detail: `${previewDmg} dmg${extraText} \u2192 ${targetName}`
  };
}

function renderEnemyPanel() {
  const roomHeadingEl = document.getElementById("enemy-heading");
  const currentRoom = gameData.rooms[state.currentRoomIndex];
  if (roomHeadingEl && currentRoom) {
    roomHeadingEl.textContent = currentRoom.name;
  }

  const livingCountEl = document.getElementById("enemy-count-badge");
  if (livingCountEl) {
    const alive = getLivingEnemies().length;
    livingCountEl.textContent = `${alive} / ${state.enemies.length} Alive`;
  }

  const container = document.getElementById("enemies-list");
  if (!container) return;

  const pendingSkillObj = state.pendingSkill
    ? gameData.skillsById.get(state.pendingSkill.skillId)
    : null;
  const isTargetingEnemy = pendingSkillObj?.target === "single_enemy";

  container.innerHTML = state.enemies
    .map((enemy) => {
      const isDead = enemy.hp <= 0;
      const hpPercent = Math.max(0, Math.min(100, Math.round((enemy.hp / enemy.maxHp) * 100)));
      const intentInfo = describeTelegraphedIntent(enemy);

      const cardClasses = [
        "unit-card",
        "enemy-card",
        enemy.isBoss ? "is-boss-card" : "",
        isDead ? "is-dead" : "",
        isTargetingEnemy && !isDead ? "is-targetable-enemy" : ""
      ]
        .filter(Boolean)
        .join(" ");

      return `
        <article
          id="card-${enemy.uid}"
          class="${cardClasses}"
          role="${isTargetingEnemy && !isDead ? "button" : "region"}"
          tabindex="${isTargetingEnemy && !isDead ? 0 : -1}"
          data-enemy-uid="${enemy.uid}"
        >
          <div class="intent-strip intent-${intentInfo.tone}">
            <span class="intent-name">
              <span aria-hidden="true">${intentInfo.icon}</span>
              ${escapeHtml(intentInfo.label)}
            </span>
            <span class="intent-detail">${escapeHtml(intentInfo.detail)}</span>
          </div>

          <div class="unit-card-main">
            <div class="unit-emblem enemy-emblem-${enemy.enemyId}">
              ${getEmblem(enemy.enemyId)}
            </div>
            <div class="unit-info">
              <div class="unit-header-row">
                <div class="unit-title-group">
                  <h3 class="unit-name">${escapeHtml(enemy.name)}</h3>
                  ${enemy.isBoss ? `<span class="boss-badge">Boss</span>` : ""}
                </div>
                <div class="unit-defenses">
                  ${
                    enemy.block > 0
                      ? `<span class="block-badge" title="Absorbs incoming damage">&#128737; ${enemy.block}</span>`
                      : ""
                  }
                  <span class="hp-readout">${enemy.hp} / ${enemy.maxHp}</span>
                </div>
              </div>

              <div class="hp-track" aria-label="${escapeHtml(enemy.name)} HP ${enemy.hp} of ${enemy.maxHp}">
                <div class="hp-fill enemy-hp-fill" style="width: ${hpPercent}%"></div>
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

  container.querySelectorAll("[data-enemy-uid]").forEach((cardEl) => {
    const uid = cardEl.getAttribute("data-enemy-uid");
    cardEl.addEventListener("click", () => handleEnemyCardClick(uid));
    cardEl.addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") {
        e.preventDefault();
        handleEnemyCardClick(uid);
      }
    });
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
            <span class="hero-tab-hp">${isDead ? "KO" : `${hero.hp} HP`}</span>
          </button>
        `;
      })
      .join("");

    tabsContainer.querySelectorAll("[data-tab-hero]").forEach((btn) => {
      btn.addEventListener("click", () => {
        switchActiveHeroTab(btn.getAttribute("data-tab-hero"));
      });
    });
  }

  if (passiveEl && activeHero?.passive) {
    passiveEl.innerHTML = `<strong>Passive — ${escapeHtml(activeHero.passive.name || activeHero.passive.trigger)}:</strong> ${escapeHtml(activeHero.passive.description)}`;
  }

  if (hintBox && hintText && cancelBtn) {
    if (state.pendingSkill) {
      const pendingHero = state.heroes.find((h) => h.uid === state.pendingSkill.heroUid);
      const pendingSkillObj = gameData.skillsById.get(state.pendingSkill.skillId);
      const targetNoun =
        pendingSkillObj?.target === "single_ally"
          ? "a highlighted ally card"
          : "a highlighted enemy card";
      hintBox.classList.add("is-armed");
      hintText.textContent = `${pendingHero?.name || "Hero"} — ${pendingSkillObj?.name || "Skill"}: Tap ${targetNoun} to cast.`;
      cancelBtn.hidden = false;
    } else if (state.phase !== "PLAYER") {
      hintBox.classList.remove("is-armed");
      hintText.textContent = `Resolving ${state.phase} phase...`;
      cancelBtn.hidden = true;
    } else {
      hintBox.classList.remove("is-armed");
      hintText.textContent = `Spend shared AP across any hero, or press End Player Turn (${state.ap} AP left).`;
      cancelBtn.hidden = true;
    }
  }

  if (skillsContainer && activeHero) {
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
                    ? `<span class="skill-cd-tag">${skill.cooldown}t CD</span>`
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
    endTurnBtn.disabled = state.phase !== "PLAYER" || state.isBusy || Boolean(state.outcome);
  }
}

/* ============================================================================
   8. COMBAT LOG & FLOATING VISUAL CUES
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

function spawnFloatingTag(unitUid, text, tone = "damage") {
  const card = document.getElementById(`card-${unitUid}`);
  if (!card) return;
  const floater = document.createElement("span");
  floater.className = `floating-tag floating-${tone}`;
  floater.textContent = text;
  card.appendChild(floater);
  setTimeout(() => floater.remove(), 950);
}

function animateCardHit(unitUid) {
  const card = document.getElementById(`card-${unitUid}`);
  if (!card) return;
  card.classList.remove("anim-hit");
  void card.offsetWidth;
  card.classList.add("anim-hit");
  setTimeout(() => card.classList.remove("anim-hit"), 360);
}

function animateCardLunge(unitUid, direction = "right") {
  const card = document.getElementById(`card-${unitUid}`);
  if (!card) return;
  const cls = direction === "left" ? "anim-lunge-left" : "anim-lunge-right";
  card.classList.remove(cls);
  void card.offsetWidth;
  card.classList.add(cls);
  setTimeout(() => card.classList.remove(cls), 320);
}

function pulseRelicChip(relicId) {
  const chip = document.getElementById(`relic-chip-${relicId}`);
  if (!chip) return;
  chip.classList.remove("is-pulsing");
  void chip.offsetWidth;
  chip.classList.add("is-pulsing");
  setTimeout(() => chip.classList.remove("is-pulsing"), 520);
}

/* ============================================================================
   9. POST-COMBAT REWARD DRAFT MODAL (3 RELICS OR CAMPFIRE REST)
   ============================================================================ */

function openRewardModal() {
  const modal = document.getElementById("reward-modal");
  const subtitleEl = document.getElementById("reward-modal-subtitle");
  const partyStatusEl = document.getElementById("reward-party-status");
  const relicsGridEl = document.getElementById("reward-relics-grid");
  const campfireDescEl = document.getElementById("campfire-heal-preview");

  if (!modal || !relicsGridEl) return;

  const clearedRoom = gameData.rooms[state.currentRoomIndex];
  const nextRoom = gameData.rooms[state.currentRoomIndex + 1];
  const nextLabel = nextRoom
    ? `Next: Room ${state.currentRoomIndex + 2} — ${nextRoom.name} (${ROOM_TYPE_LABELS[nextRoom.type] || nextRoom.type})`
    : "";

  if (subtitleEl) {
    const reviveNote =
      state.lastRevivedHeroes.length > 0
        ? ` Fallen heroes revived at 25% Max HP (${state.lastRevivedHeroes.join(", ")}).`
        : "";
    subtitleEl.textContent = `${clearedRoom?.name || "Chamber"} cleared!${reviveNote} Claim 1 Relic or Rest at Campfire. ${nextLabel}`;
  }

  if (partyStatusEl) {
    partyStatusEl.innerHTML = state.heroes
      .map(
        (h) =>
          `<span class="reward-hero-pill">${escapeHtml(h.name)}: <strong>${h.hp} / ${h.maxHp} HP</strong></span>`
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
    btn.addEventListener("click", () => {
      selectRewardRelic(btn.getAttribute("data-draft-relic"));
    });
  });

  if (campfireDescEl) {
    const healSummaries = state.heroes
      .map((h) => {
        const healAmt = Math.round(h.maxHp * gameData.campfireHealRatio);
        const projected = Math.min(h.maxHp, h.hp + healAmt);
        const delta = projected - h.hp;
        return `${h.name} +${delta} HP`;
      })
      .join(" • ");
    campfireDescEl.textContent = `Heal all heroes for ${Math.round(
      gameData.campfireHealRatio * 100
    )}% Max HP (${healSummaries}).`;
  }

  modal.hidden = false;
}

function closeRewardModal() {
  const modal = document.getElementById("reward-modal");
  if (modal) modal.hidden = true;
}

function selectRewardRelic(relicId) {
  if (state.outcome !== "room_cleared") return;
  const relic = gameData.relicsById.get(relicId);
  if (!relic) return;

  state.relics.push(relic);
  appendLog(`Claimed Relic: ${relic.name} — ${relic.description}`, "relic");

  closeRewardModal();
  startRoomCombat(state.currentRoomIndex + 1);
}

function selectRewardCampfire() {
  if (state.outcome !== "room_cleared") return;

  const healLogs = [];
  state.heroes.forEach((hero) => {
    const amount = Math.round(hero.maxHp * gameData.campfireHealRatio);
    const before = hero.hp;
    hero.hp = Math.min(hero.maxHp, hero.hp + amount);
    healLogs.push(`${hero.name} +${hero.hp - before} HP (${hero.hp}/${hero.maxHp})`);
  });

  appendLog(`Rested at Campfire: ${healLogs.join(", ")}.`, "heal");

  closeRewardModal();
  startRoomCombat(state.currentRoomIndex + 1);
}

/* ============================================================================
   10. "CHOOSE 3 HEROES" MODAL & RUN VICTORY / DEFEAT MODAL
   ============================================================================ */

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
  const existingIdx = state.modalPartyDraft.indexOf(classId);
  if (existingIdx >= 0) {
    state.modalPartyDraft.splice(existingIdx, 1);
  } else if (state.modalPartyDraft.length < 3) {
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
      const skillSummaries = cls.skills
        .map((skillId) => {
          const sk = gameData.skillsById.get(skillId);
          return sk ? `${sk.name} (${sk.ap_cost} AP)` : skillId;
        })
        .join(" • ");

      return `
        <button
          type="button"
          class="party-choice-card ${isSelected ? "is-picked" : ""}"
          data-draft-class="${cls.id}"
          aria-pressed="${isSelected}"
        >
          <div class="party-choice-top">
            <div class="party-choice-identity">
              <span class="unit-emblem hero-emblem-${cls.id}">${getEmblem(cls.id)}</span>
              <div>
                <div class="party-choice-name">${escapeHtml(cls.name)}</div>
                <div class="party-choice-hp">${cls.max_hp} Max HP</div>
              </div>
            </div>
            <span class="party-slot-indicator">
              ${isSelected ? `#${selectedOrder + 1}` : "+"}
            </span>
          </div>
          <p class="party-choice-skills"><strong>Skills:</strong> ${escapeHtml(skillSummaries)}</p>
          <p class="party-choice-passive"><strong>${escapeHtml(cls.passive.name || "Passive")}:</strong> ${escapeHtml(cls.passive.description)}</p>
        </button>
      `;
    })
    .join("");

  grid.querySelectorAll("[data-draft-class]").forEach((btn) => {
    btn.addEventListener("click", () => {
      toggleDraftClass(btn.getAttribute("data-draft-class"));
    });
  });

  if (counter) {
    counter.textContent = `${state.modalPartyDraft.length} / 3 Heroes Selected`;
  }
  if (confirmBtn) {
    confirmBtn.disabled = state.modalPartyDraft.length !== 3;
  }
}

function confirmPartyModal() {
  if (state.modalPartyDraft.length !== 3) return;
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
  const relicsStatEl = document.getElementById("summary-relics-count");
  const relicsListEl = document.getElementById("summary-relics-list");

  if (!modal || !title || !message) return;

  const currentRoom = gameData.rooms[state.currentRoomIndex];

  if (kind === "victory") {
    title.textContent = "Sanctum Conquered";
    title.className = "modal-title outcome-victory";
    message.textContent = "The Crypt Lord has fallen and the 3-room dungeon run is complete!";
  } else {
    title.textContent = "Run Ended in Defeat";
    title.className = "modal-title outcome-defeat";
    message.textContent = `Your party fell in Room ${state.currentRoomIndex + 1} (${currentRoom?.name || "Crypt"}).`;
  }

  if (roomsStatEl) {
    roomsStatEl.textContent = `${state.roomsCleared} / ${gameData.rooms.length}`;
  }
  if (turnsStatEl) {
    turnsStatEl.textContent = `${state.totalTurns}`;
  }
  if (relicsStatEl) {
    relicsStatEl.textContent = `${state.relics.length}`;
  }
  if (relicsListEl) {
    if (state.relics.length === 0) {
      relicsListEl.innerHTML = `<span class="summary-no-relics">No relics collected this run</span>`;
    } else {
      relicsListEl.innerHTML = state.relics
        .map(
          (r) =>
            `<span class="summary-relic-pill" title="${escapeHtml(r.description)}">${escapeHtml(r.name)}</span>`
        )
        .join("");
    }
  }

  modal.hidden = false;
}

function closeOutcomeModal() {
  const modal = document.getElementById("outcome-modal");
  if (modal) modal.hidden = true;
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
   11. BOOTSTRAP & EVENT LISTENERS
   ============================================================================ */

function bindStaticControls() {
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
    }
  });
}

async function bootCryptfall() {
  bindStaticControls();
  try {
    await loadGameData();
    startNewRun();
  } catch (error) {
    console.error(error);
    appendLog(
      `Data Load Error: ${error.message} Serve the repository over HTTP or GitHub Pages so fetch("./data/...") can load JSON files.`,
      "death"
    );
  }
}

window.addEventListener("DOMContentLoaded", bootCryptfall);
