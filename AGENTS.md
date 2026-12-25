# AGENTS.md — Cryptfall Architecture & Contributor Rules

**Cryptfall** is a data-driven, 2:1 isometric dungeon crawler and turn-based tactical roguelike inspired by *Dungeons of Dredmor* and *Dungeon Crawler Carl*. It is built in **pure vanilla HTML, CSS, and JavaScript** with **no frameworks and no build step**, ready for direct static hosting on GitHub Pages.

---

## Strict Data-Driven Rule

> **MANDATORY RULE:** All playable classes, branching evolutions, skills, enemies, floor layouts, interactables, relics, sprite manifests, and System AI achievements **MUST** be defined declaratively in `data/*.json`.
>
> **Never hardcode class stats, evolution paths, skill logic, enemy stats, floor maps, or relic/achievement definitions inside `engine.js` or `iso-renderer.js`.**
>
> `engine.js` and `iso-renderer.js` are strictly interpreters for JSON schemas, trigger hooks, and atomic effect primitives. When adding new mechanics, extend `resolveEffect(source, target, effect)`, `triggerRelics(triggerName, context)`, or `triggerAchievement(triggerName)` generically, then author the content in `data/*.json`.

---

## Repository Structure

```text
Cryptfall/
├── AGENTS.md              # Architecture guide, grid combat & evolution specs, and data-driven rules
├── index.html             # Semantic mobile-first UI shell with isometric <canvas> and modals
├── style.css              # Vanilla dark-fantasy & broadcast-HUD stylesheet
├── iso-renderer.js        # 2:1 isometric HTML5 Canvas renderer, fog of war, and stand-in sprite loader
├── engine.js              # Data loader, free exploration, grid combat loop, leveling, and relic/AI hooks
└── data/
    ├── classes.json       # 5 descriptive classes, 1–3 squad rules, XP thresholds, and Tier-2 evolutions
    ├── skills.json        # Starter & Tier-2 skills with grid range, tile_aoe radius, and atomic effects[]
    ├── enemies.json       # Enemy & Boss archetypes, XP rewards, move_range, and intent_pattern[]
    ├── relics.json        # 10 passive relics with trigger hooks, conditions, effects, or modifiers
    ├── floors.json        # Isometric ASCII tile map, encounter zones, Sponsor Boxes, Campfire, and props
    ├── sprites.json       # Sprite manifest (optional PNG `image` overrides + procedural 2.5D fallbacks)
    ├── achievements.json  # Broadcast System AI achievements (`NEW ACHIEVEMENT!`), XP & Viewer awards
    └── encounters.json    # Encounter recovery ratios and room metadata
```

All data files load via relative `fetch("./data/...")` paths so GitHub Pages subpath deployments work cleanly.

---

## Dual-Mode Isometric Gameplay Loop

### 1. Free Exploration Mode (`state.mode === "explore"`)
- Players assemble a squad of **1 to 3 Crawlers** (`min_party_size: 1`, `max_party_size: 3`).
- Move freely across the 2:1 isometric dungeon floor using **WASD / Arrow keys**, **click/tap-to-walk** (BFS shortest path), or the on-screen **Isometric D-Pad**.
- Companion heroes follow smoothly along the leader's trail, and summoned pets (e.g., **Skeletons**) trail right behind their assigned `ownerUid` hero.
- Fog of War reveals tiles within `vision_radius`, uncovering world humor props (`!`), **Bronze Sponsor Boxes**, **Safe Room Campfires**, ambient room monsters, and the locked **Stairwell Down (`>`)**.

### 2. Seamless Transition into Tactical Grid Combat (`state.mode === "combat"`)
- Stepping onto an uncleared encounter's `trigger_tiles` (or approaching within aggro range of room enemies) seamlessly switches the floor into **Isometric Grid Combat** right where the party stands.
- Heroes and pets deploy onto walkable tiles; the encounter executes a strict **4-phase loop**:
  1. **`UPKEEP`**: Refresh shared party AP to `4`, grant every living hero **1 Free Step** (`move_range` tiles; additional Dash moves cost `1 AP`), tick Poison & Burn, trigger `on_combat_start` (Turn 1) and `on_turn_start` relics, and lock enemy telegraphed intents.
  2. **`PLAYER`**: Click reachable highlighted tiles to move, or cast skills (`self`, `single_enemy`, `single_ally`, `tile_aoe` 3×3 blast, `all_enemies`, `all_heroes`) respecting Manhattan `range`, AP cost, cooldowns, and `requires_minions`.
  3. **`MINION`**: Each Skeleton pet pathfinds toward the nearest living enemy and strikes for `4 + passive_modifier` ATK.
  4. **`ENEMY`**: Surviving enemies advance via BFS toward their target hero (respecting `taunt`) if out of intent `range`, execute their looping `intent_pattern`, then end-of-round cleanup resets hero Block, decrements cooldowns, and decays `vulnerable`, `bless`, and `taunt`.
- Clearing an encounter revives fallen crawlers at **25% Max HP**, awards XP, opens the **Sponsor Box / Campfire Draft** (and any unlocked **Branching Class Evolution** modal), and returns smoothly to **Free Exploration**.

---

## Classes, XP Leveling & Branching Evolution Paths

Defined in `data/classes.json`:
- **Man-at-Arms** (`45 HP`, Move `3`) → Level 2 branches: **Siegebreaker** (`Seismic Slam`) or **Ironclad Warden** (`Phalanx Oath`)
- **Scoundrel** (`30 HP`, Move `4`) → Level 2 branches: **Gutter Alchemist** (`Plague Flask`) or **Cutthroat Duelist** (`Hamstring Lunge`)
- **Flash Elementalist** (`26 HP`, Move `3`) → Level 2 branches: **Cinder Pyromaniac** (`Napalm Burst`) or **Arc Conduit** (`Chain Scorch`)
- **Penance Medic** (`34 HP`, Move `3`) → Level 2 branches: **Hospice Zealot** (`Sanctuary Pulse`) or **Inquisitor Bellringer** (`Judgment Flare`)
- **Bone Caller** (`28 HP`, Move `3`) → Level 2 branches: **Ossified Marshal** (`Skeletal Legion`) or **Marrow Bomber** (`Corpse Rupture`)

---

## Stand-In Sprites & Swapping Real Art (`data/sprites.json`)

Every tile and unit ID in `data/sprites.json` includes an `"image": ""` slot alongside procedural 2.5D fallback colors and silhouette shapes.
- When `"image"` is empty, `iso-renderer.js` renders crisp procedural 2.5D isometric stand-in sprites with zero network requests and zero 404 console errors.
- To drop in custom PNG sprite art later, place assets under `./assets/` and set `"image": "./assets/<file>.png"` in `data/sprites.json` — no code changes required.

---

## Atomic Effect System & Trigger Hooks

- **`resolveEffect(source, target, effect)`**: `damage` (`bonus_if_target_has`, `bonus_multiplier`, `+3` Bless, `1.5x` Vulnerable), `block` (numeric or `"overheal"`), `heal`, `apply_status` (`poison`, `burn`, `vulnerable`, `bless`, `taunt`), `detonate_status`, `summon` (assigns `ownerUid` pet near caster), `sacrifice_minion`, `gain_ap`.
- **Relic Hooks (`triggerRelics`)**: `on_combat_start`, `on_turn_start`, `on_block_gained`, `on_status_applied` (optional `condition.status`), `on_kill`, `passive_modifier`.
- **System AI Hooks (`triggerAchievement`)**: `on_combat_engaged`, `on_first_kill`, `on_detonate`, `on_summon`, `on_sponsor_box`, `on_class_evolved`, `on_boss_defeated`.

---

## Running & Verifying Locally

```bash
python3 -m http.server 8000
```

Before opening a Pull Request:
1. Validate all JSON files with `jq empty data/*.json` and JS syntax with `node --check iso-renderer.js && node --check engine.js`.
2. Confirm zero browser console errors and zero 404s when served statically.
3. Verify free exploration, pet following, Sponsor Box drafting, grid combat movement & skills, Level 2 branching class evolution, and the Floor 1 Boss victory across desktop and mobile viewports.
