# AGENTS.md — Cryptfall Architecture & Contributor Rules

**Cryptfall** is a data-driven, 2:1 isometric dungeon crawler and turn-based tactical roguelike inspired by *Dungeons of Dredmor*, *Dungeon Crawler Carl*, and *Primal Hunter* tag-driven ability evolutions. It is built in **pure vanilla HTML, CSS, and JavaScript** with **no frameworks and no build step**, ready for direct static hosting on GitHub Pages.

---

## Strict Data-Driven Rule

> **MANDATORY RULE:** All playable classes, skills, achievement-locked skill variants, tag-based ability evolutions, enemies, resistances, floor layouts, interactables, relics, sprite manifests, and System AI achievements **MUST** be defined declaratively in `data/*.json`.
>
> **Never hardcode class stats, skill logic, evolution offers, enemy stats/resistances, floor maps, or relic/achievement definitions inside `engine.js` or `iso-renderer.js`.**
>
> `engine.js` and `iso-renderer.js` are strictly interpreters for JSON schemas, trigger hooks, modification ops, and atomic effect primitives. When adding new mechanics, extend `resolveEffect(source, target, effect)`, `applySkillModificationOp(skill, mod)`, `triggerRelics(triggerName, context)`, or `triggerAchievement(triggerName)` generically, then author the content in `data/*.json`.

---

## Repository Structure

```text
Cryptfall/
├── AGENTS.md                    # Architecture guide, grid combat & tag-evolution rules
├── Gameplay_Spec.md             # Target balance metrics and pillar design specification
├── ABILITY_EVOLUTION_HANDOFF.md # Playtest calibration notes & tag-evolution schema spec
├── index.html                   # Semantic mobile-first UI shell with isometric <canvas> and modals
├── style.css                    # Vanilla dark-fantasy & broadcast-HUD stylesheet
├── iso-renderer.js              # 2:1 isometric HTML5 Canvas renderer, fog of war, stand-in sprites
├── engine.js                    # Data loader, free exploration, grid combat, tag evolutions & AI hooks
├── sim.js                       # Headless Node.js balance simulator (node sim.js 1000)
└── data/
    ├── classes.json             # 5 base crawler classes, 1–3 squad rules, XP thresholds, passives
    ├── skills.json              # 20 skills with tags[], damage_type, ranges, effects[], and variants
    ├── evolutions.json          # Tag & milestone-gated ability evolutions + rarity/achievement weights
    ├── enemies.json             # Enemy & Boss archetypes, XP rewards, resistances[], intent_pattern[]
    ├── relics.json              # 10 passive relics with trigger hooks, conditions, effects, or modifiers
    ├── floors.json              # Isometric ASCII tile map, encounter zones, Sponsor Boxes, Campfire, props
    ├── sprites.json             # Sprite manifest (optional PNG `image` overrides + procedural 2.5D fallbacks)
    ├── achievements.json        # Broadcast System AI achievements (`NEW ACHIEVEMENT!`), XP & Viewer awards
    └── encounters.json          # Encounter recovery ratios and room metadata
```

All data files load via relative `fetch("./data/...")` paths so GitHub Pages subpath deployments work cleanly.

---

## Dual-Mode Isometric Gameplay Loop

### 1. Free Exploration Mode (`state.mode === "explore"`)
- Players assemble a squad of **1 to 3 Crawlers** (`min_party_size: 1`, `max_party_size: 3`).
- Move freely across the 2:1 isometric dungeon floor using **WASD / Arrow keys**, **click/tap-to-walk** (BFS shortest path), or the on-screen **Isometric D-Pad**.
- Companion heroes follow smoothly along the leader's trail, and summoned pets (e.g., **Skeletons**, **Skeletal Archers**) trail right behind their assigned `ownerUid` hero.
- Fog of War reveals tiles within `vision_radius`, uncovering world humor props (`!`), **Bronze Sponsor Boxes**, **Safe Room Campfires**, ambient room monsters, and the locked **Stairwell Down (`>`)**.

### 2. Seamless Transition into Tactical Grid Combat (`state.mode === "combat"`)
- Stepping onto an uncleared encounter's `trigger_tiles` (or approaching within aggro range of room enemies) seamlessly switches the floor into **Isometric Grid Combat** right where the party stands.
- Heroes and pets deploy onto walkable tiles; the encounter executes a strict **4-phase loop**:
  1. **`UPKEEP`**: Refresh shared party AP to `4`, grant every living hero **1 Free Step** (`move_range` tiles; additional Dash moves cost `1 AP`), tick Poison & Burn, trigger `on_combat_start` (Turn 1) and `on_turn_start` relics, and lock enemy telegraphed intents.
  2. **`PLAYER`**: Click reachable highlighted tiles to move, or cast skills (`self`, `single_enemy`, `single_ally`, `tile_aoe` 3×3 blast, `all_enemies`, `all_heroes`) respecting Manhattan `range`, AP cost, cooldowns, and `requires_minions`.
  3. **`MINION`**: Active summons execute their declarative `ai_behavior` (`rush_nearest` melee Skeletons or `kite_and_shoot` ranged Skeletal Archers) and strike with `attack + passive_modifier`.
  4. **`ENEMY`**: Surviving enemies advance via BFS toward their target hero (respecting `taunt`) if out of intent `range`, execute their looping `intent_pattern`, then end-of-round cleanup resets hero Block, decrements cooldowns, and decays `vulnerable`, `bless`, and `taunt`.
- Clearing an encounter revives fallen crawlers at **25% Max HP**, awards XP, opens the **Sponsor Box / Campfire Draft**, opens any queued **3-Choice Level-Up Ability Drafts**, and returns smoothly to **Free Exploration**.

---

## Tag-Based Ability Evolutions & 3-Choice Level-Up Drafts

Instead of locking heroes into static subclasses, **Cryptfall** tracks each hero's combat habits (`hero.tracker.tags` and `hero.tracker.milestones`) across the run:
- **Controlled Tag Vocabulary**: `melee`, `ranged`, `fire`, `necrotic`, `poison`, `radiant`, `block`, `heal`, `summon`, `aoe`, `burst`, `control`, `status`.
- **Tracked Milestones**: `kills`, `damage_blocked`, `overheal_converted`, `burn_detonated`, `summon_kills`, `kill_resistant_enemy`.
- **Every Level-Up Generates 3 Choices (`generateLevelUpChoices(hero)`)**:
  - Combines eligible tag/milestone evolutions from `data/evolutions.json`, achievement-unlocked skill variants (`skill.variant`), and tag-weighted additional unowned skills from `data/skills.json` using `weight = 1 + (matching_tag_uses * 0.5)`.
  - Rarer evolutions (`Uncommon`, `Rare`, `Epic`) are boosted by `rarity_weights` and multiplied by `achievement_weight_multiplier` (`2.5x`) when the player has unlocked a relevant System AI achievement (e.g., killing a resistant enemy with its resisted element triggers `ach_resist_breaker` and unlocks/weights **Ash-Piercing Lance**, which ignores 100% resistance and Block!).
  - Common fallback evolutions (`requires: {}`) guarantee every level-up always presents 3 valid choices.
- **Declarative Variant Modifier Interpreter (`getEffectiveSkill(hero, skillId)`)**:
  - Applies `modify_damage` (`delta`, `bonus_multiplier`, `pierce_resist`, `bypass_block`), `modify_cooldown`, `modify_ap_cost`, `modify_range`, `modify_target`, `modify_effect`, `modify_dot`, `modify_summon`, `add_effect`, `remove_effect`, and `add_tag` dynamically.
  - Unlocked variants can also be toggled directly on the hero's skill card.

---

## Stand-In Sprites & Swapping Real Art (`data/sprites.json`)

Every tile and unit ID in `data/sprites.json` includes an `"image": ""` slot alongside procedural 2.5D fallback colors and silhouette shapes.
- When `"image"` is empty, `iso-renderer.js` renders crisp procedural 2.5D isometric stand-in sprites with zero network requests and zero 404 console errors.
- To drop in custom PNG sprite art later, place assets under `./assets/` and set `"image": "./assets/<file>.png"` in `data/sprites.json` — no code changes required.

---

## Atomic Effect System & Trigger Hooks

- **`resolveEffect(source, target, effect)`**: `damage` (`damage_type`, `pierce_resist`, `bypass_block`, `bonus_if_target_has`, `bonus_multiplier`, `+3` Bless, `1.5x` Vulnerable, `0.75x` Resistance mitigation), `block` (numeric or `"overheal"`), `heal`, `apply_status` (`poison`, `burn`, `vulnerable`, `bless`, `taunt`), `detonate_status`, `displace` (`push`/`pull`, `distance`, `collision_damage`), `summon` (`unit`, `attack`, `attack_range`, `ai_behavior`), `sacrifice_minion`, `gain_ap`.
- **Relic Hooks (`triggerRelics`)**: `on_combat_start`, `on_turn_start`, `on_block_gained`, `on_status_applied`, `on_kill`, `passive_modifier`.
- **System AI Hooks (`triggerAchievement`)**: `on_combat_engaged`, `on_first_kill`, `on_detonate`, `on_summon`, `on_sponsor_box`, `on_ability_evolved`, `on_kill_resistant`, `on_block_milestone`, `on_overheal_milestone`, `on_summon_kills_milestone`, `on_kills_milestone`, `on_boss_defeated`.

---

## Running & Verifying Locally

```bash
python3 -m http.server 8000
node sim.js 1000
```

Before opening a Pull Request:
1. Validate all JSON files with `jq empty data/*.json` and JS syntax with `node --check iso-renderer.js && node --check engine.js && node --check sim.js`.
2. Run `node sim.js 1000` and confirm balance metrics stay aligned with `Gameplay_Spec.md`.
3. Confirm zero browser console errors and zero 404s across desktop (`1280×900`) and mobile (`390×844`) viewports.
