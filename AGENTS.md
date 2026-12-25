# AGENTS.md — Cryptfall Architecture & Contributor Rules

**Cryptfall** is a data-driven, 2:1 isometric dungeon crawler and turn-based tactical roguelike inspired by *Dungeons of Dredmor*, *Dungeon Crawler Carl*, and *Primal Hunter* tag-driven ability evolutions.

Cryptfall's primary production target is **Godot 4 (GDScript)** for a **Steam release**, sharing a single declarative `data/*.json` source of truth with the headless Node.js balance simulator (`sim.js`).

---

## Strict Data-Driven Rule

> **MANDATORY RULE:** All playable classes, skills, achievement-locked skill variants, tag-based ability evolutions, enemies, resistances, floor layouts, interactables, relics, sprite manifests, and System AI achievements **MUST** be defined declaratively in `data/*.json`.
>
> **Never hardcode class stats, skill logic, evolution offers, enemy stats/resistances, floor maps, or relic/achievement definitions inside GDScript (`scripts/**/*.gd`) or `sim.js`.**
>
> `scripts/core/` and `scripts/world/` are strictly interpreters for `res://data/*.json` schemas, trigger hooks, modification ops, and atomic effect primitives. When adding new mechanics, extend `EffectResolver.resolve_effect()`, `SkillInterpreter.apply_modification_op()`, `EffectResolver.trigger_relics()`, or `EvolutionSystem.trigger_achievement()` generically, then author the content in `data/*.json`.

---

## Repository Structure

```text
Cryptfall/
├── project.godot                      # Godot 4 project config (Autoloads, WASD InputMap, 1280x720)
├── icon.svg                           # Project icon
├── AGENTS.md                          # Architecture guide, Godot 4 rules & data-driven spec
├── Gameplay_Spec.md                   # Target balance metrics and pillar design specification
├── ABILITY_EVOLUTION_HANDOFF.md       # Playtest calibration notes & tag-evolution schema spec
├── scenes/
│   └── main.tscn                      # Main playable scene (CombatManager + IsoDungeonView + MainHUD)
├── scripts/
│   ├── autoload/
│   │   ├── data_loader.gd             # Autoload `DataLoader`: loads res://data/*.json + optional PNGs
│   │   └── game_state.gd              # Autoload `GameState`: run/combat state + decoupled event signals
│   ├── core/
│   │   ├── grid_utils.gd              # 2:1 iso math, BFS pathfinding, range queries, Fog of War
│   │   ├── skill_interpreter.gd       # 11 declarative modification ops for skill variants & evolutions
│   │   ├── evolution_system.gd        # Tag habit tracking, 3-choice Level-Up drafts, XP, System AI
│   │   ├── effect_resolver.gd         # 9 atomic effect primitives, resistance/pierce, passives, relics
│   │   └── combat_manager.gd          # Free exploration -> 4-phase grid combat loop & input controller
│   ├── world/
│   │   └── iso_dungeon_view.gd        # 2:1 isometric renderer, depth-sorted 3D walls, Camera2D, floaters
│   └── ui/
│       └── main_hud.gd                # Dark-fantasy Broadcast HUD, skill/variant bar, toasts & modals
├── tests/
│   └── test_godot_engine.gd           # Headless Godot 4 automated end-to-end verification suite
├── data/                              # SINGLE SOURCE OF TRUTH (read by both Godot 4 and sim.js)
│   ├── classes.json                   # 5 base crawler classes, 1–3 squad rules, XP thresholds, passives
│   ├── skills.json                    # 20 skills with tags[], damage_type, ranges, effects[], variants
│   ├── evolutions.json                # Tag & milestone-gated ability evolutions + rarity/achievement weights
│   ├── enemies.json                   # Enemy & Boss archetypes, XP rewards, resistances[], intent_pattern[]
│   ├── relics.json                    # 10 passive relics with trigger hooks, conditions, effects/modifiers
│   ├── floors.json                    # Isometric ASCII tile map, encounter zones, Sponsor Boxes, Campfire, props
│   ├── sprites.json                   # Sprite manifest (optional PNG `image` overrides + procedural 2.5D fallbacks)
│   ├── achievements.json              # Broadcast System AI achievements (`NEW ACHIEVEMENT!`), XP & Viewer awards
│   └── encounters.json                # Encounter recovery ratios and room metadata
├── sim.js                             # Headless Node.js balance simulator (`node sim.js 1000`)
└── (legacy web prototype files: index.html, style.css, engine.js, iso-renderer.js)
```

---

## Dual-Mode Isometric Gameplay Loop

### 1. Free Exploration Mode (`GameState.mode == "explore"`)
- Players assemble a squad of **1 to 3 Crawlers** (`min_party_size: 1`, `max_party_size: 3`).
- Move freely across the 2:1 isometric dungeon floor using **WASD / Arrow keys**, **click-to-walk** (BFS shortest path), or the on-screen **D-Pad**. Mouse wheel zooms `Camera2D`.
- Companion heroes follow smoothly along the leader's trail, and summoned pets (e.g., **Skeletons**, **Skeletal Archers**) trail right behind their assigned `owner_uid` hero.
- Fog of War reveals tiles within `vision_radius`, uncovering world humor props (`!`), **Bronze Sponsor Boxes**, **Safe Room Campfires**, ambient room monsters, and the Boss-locked **Stairwell Down**.

### 2. Seamless Transition into Tactical Grid Combat (`GameState.mode == "combat"`)
- Stepping onto an uncleared encounter's `trigger_tiles` (or approaching within Chebyshev distance 2 of room spawns) switches the floor seamlessly into **Isometric Grid Combat** right where the party stands.
- Heroes and pets deploy onto walkable tiles; `CombatManager` executes a strict **4-phase loop**:
  1. **`UPKEEP`**: Refresh shared party AP to `4`, grant every living hero **1 Free Step** (`move_range` tiles; additional Dash moves cost `1 AP`), tick Poison & Burn, trigger `on_combat_start` (Turn 1) and `on_turn_start` relics, and lock enemy telegraphed intents.
  2. **`PLAYER`**: Click reachable highlighted tiles to move, or cast skills (`self`, `single_enemy`, `single_ally`, `tile_aoe` 3×3 blast, `all_enemies`, `all_heroes`) respecting Manhattan `range`, AP cost, cooldowns, and `requires_minions`.
  3. **`MINION`**: Active summons execute their declarative `ai_behavior` (`rush_nearest` melee Skeletons or `kite_and_shoot` ranged Skeletal Archers) and strike with `attack + passive_modifier`.
  4. **`ENEMY`**: Surviving enemies advance via BFS toward their target hero (respecting `taunt`) if out of intent `range`, execute their looping `intent_pattern`, then end-of-round cleanup resets hero Block, decrements cooldowns, and decays `vulnerable`, `bless`, and `taunt`.
- Clearing an encounter revives fallen crawlers at **25% Max HP**, awards XP, opens the **Sponsor Box / Campfire Draft**, opens any queued **3-Choice Level-Up Ability Drafts**, and returns smoothly to **Free Exploration**.

---

## Tag-Based Ability Evolutions & 3-Choice Level-Up Drafts

Instead of locking heroes into static subclasses, **Cryptfall** tracks each hero's combat habits (`hero["tracker"]["tags"]` and `hero["tracker"]["milestones"]`) across the run:
- **Controlled Tag Vocabulary**: `melee`, `ranged`, `fire`, `necrotic`, `poison`, `radiant`, `block`, `heal`, `summon`, `aoe`, `burst`, `control`, `status`.
- **Tracked Milestones**: `kills`, `damage_blocked`, `overheal_converted`, `burn_detonated`, `summon_kills`, `kill_resistant_enemy`.
- **Every Level-Up Generates 3 Choices (`EvolutionSystem.generate_level_up_choices(hero)`)**:
  - Combines eligible tag/milestone evolutions from `data/evolutions.json`, achievement-unlocked skill variants (`skill.variant`), and tag-weighted additional unowned skills from `data/skills.json` using `weight = 1 + (matching_tag_uses * 0.5)`.
  - Rarer evolutions (`Uncommon`, `Rare`, `Epic`) are boosted by `rarity_weights` and multiplied by `achievement_weight_multiplier` (`2.5x`) when the player has unlocked a relevant System AI achievement (e.g., killing a resistant enemy with its resisted element triggers `ach_resist_breaker` and unlocks/weights **Ash-Piercing Lance**, which ignores 100% resistance and Block).
  - Common fallback evolutions (`requires: {}`) guarantee every level-up always presents 3 valid choices.
- **Declarative Variant Modifier Interpreter (`SkillInterpreter.get_effective_skill(dl, hero, skill_id)`)**:
  - Applies `modify_damage` (`delta`, `bonus_multiplier`, `pierce_resist`, `bypass_block`), `modify_cooldown`, `modify_ap_cost`, `modify_range`, `modify_target`, `modify_effect`, `modify_dot`, `modify_summon`, `add_effect`, `remove_effect`, and `add_tag` dynamically.
  - Unlocked variants can also be toggled directly on the hero's skill card in `MainHUD`.

---

## Stand-In Sprites & Swapping Real Art (`data/sprites.json`)

Every tile and unit ID in `data/sprites.json` includes an `"image": ""` slot alongside procedural 2.5D fallback colors and silhouette shapes.
- When `"image"` is empty, `IsoDungeonView` renders crisp procedural 2.5D isometric stand-in sprites with zero missing-asset errors.
- To drop in custom PNG sprite art later, place assets under `res://assets/` and set `"image": "res://assets/<file>.png"` (or `"./assets/<file>.png"`) in `data/sprites.json` — `DataLoader` preloads `Texture2D` assets automatically with no code changes required.

---

## Atomic Effect System & Trigger Hooks

- **`EffectResolver.resolve_effect(source, target, effect)`**: `damage` (`damage_type`, `pierce_resist`, `bypass_block`, `bonus_if_target_has`, `bonus_multiplier`, `+3` Bless, `1.5x` Vulnerable, `0.75 + 0.25 * pierce` Resistance mitigation), `block` (numeric or `"overheal"`), `heal`, `apply_status` (`poison`, `burn`, `vulnerable`, `bless`, `taunt`), `detonate_status`, `displace` (`push`/`pull`, `distance`, `collision_damage`), `summon` (`unit`, `name`, `attack`, `attack_range`, `ai_behavior`, `max_count`), `sacrifice_minion`, `gain_ap`.
- **Relic Hooks (`EffectResolver.trigger_relics`)**: `on_combat_start`, `on_turn_start`, `on_block_gained`, `on_status_applied`, `on_kill`, `passive_modifier`.
- **System AI Hooks (`EvolutionSystem.trigger_achievement`)**: `on_combat_engaged`, `on_first_kill`, `on_detonate`, `on_summon`, `on_sponsor_box`, `on_ability_evolved`, `on_kill_resistant`, `on_block_milestone`, `on_overheal_milestone`, `on_summon_kills_milestone`, `on_kills_milestone`, `on_boss_defeated`.

---

## Running & Verifying Locally

Open `project.godot` in **Godot 4.3+** and press **F5** to play `res://scenes/main.tscn`, or verify headlessly from the terminal:

```bash
# 1. Validate all declarative JSON schemas
jq empty data/*.json

# 2. Import and run the headless Godot 4 automated verification suite
godot4 --headless --path . --import
godot4 --headless --path . -s res://tests/test_godot_engine.gd

# 3. Run headless Node.js balance simulation against Gameplay_Spec.md
node sim.js 1000
```

Before opening a Pull Request:
1. Validate all JSON files with `jq empty data/*.json`.
2. Run `godot4 --headless --path . -s res://tests/test_godot_engine.gd` and confirm exit code `0` with zero GDScript parse/runtime errors.
3. Run `node sim.js 1000` and confirm balance metrics stay aligned with `Gameplay_Spec.md`.
4. Never commit `.godot/`, `export_presets.cfg`, or build exports (`exports/`, `builds/`).
