# GAMEPLAY_SPEC.md — Cryptfall

## 1. Core Vision & Pillar Goals
**Cryptfall** is a dark-fantasy, turn-based tactical roguelike played on a **2:1 isometric grid** with a **3-hero party** (selected from Fighter, Wizard, Cleric, Rogue, Necromancer).

* **Pillar 1 — Crisp Math Puzzles:** Every turn is a readable tactical puzzle with 100% telegraphed enemy intents. No hidden RNG hit/miss rolls on basic attacks.
* **Pillar 2 — Organic Class Evolution:** Heroes evolve based on how the player actually uses them (Primal Hunter style) rather than rigid, predetermined skill trees.
* **Pillar 3 — Meaningful Variant Tradeoffs:** Achievement-locked skill variants reshape how a skill works (e.g., trading DoT for armor/resist pierce) rather than acting as flat +10% stat sticks.
* **Pillar 4 — Data-Driven First:** All classes, skills, variants, enemies, relics, and encounters live in `data/*.json` (authored via the Cryptfall Skill Forge). `engine.js` only executes generic rules.

---

## 2. 2:1 Isometric Combat Architecture
* **Projection:** Standard 2:1 diamond isometric tiles (width = 2 × height).
* **Grid Size:** Compact **7×7** tactical arena (keeps combat fast, legible on mobile screens, and prevents wasted turns walking).
* **Core 4-Phase Loop:**
  1. **UPKEEP:** Refresh shared party AP to **4**. Tick start-of-turn `Poison` and `Burn` damage (then decrement each by 1). Display all enemies' telegraphed intents and target tiles.
  2. **PLAYER:** Spend shared AP across the 3 heroes in any order (movement + skills).
  3. **MINION:** Active summons (e.g., Skeletons, Skeletal Archers) automatically execute their `ai_behavior` (`rush_nearest`, `kite_and_shoot`, `stationary_turret`, `bodyguard_caster`).
  4. **ENEMY:** Surviving enemies execute their looping `intent_pattern` (respecting `Taunt` and range). At round end, reset `Block` to 0, tick cooldowns down by 1, and decrement `Vulnerable`, `Bless`, and `Taunt` by 1.
* **Spatial & Tactical Rules:**
  * Skills enforce `min_range`, `max_range`, `aoe_shape` (`single_tile`, `line`, `cone`, `diamond_radius`, `cross_plus`, `ring`), and `requires_los`.
  * Displacement (`push`, `pull`, `knockback`) and terrain hazards (`fire_tile`, `poison_cloud`, `ice_slick`, `bone_wall`) must interact cleanly with collision and line-of-sight.
  * Summons occupy real tiles, block movement, and can be sacrificed or targeted.

---

## 3. Primal Hunter Tag-Evolution System
Heroes do not pick from a static branching tree. Instead, the game tracks their combat habits and offers evolutions that match their playstyle.

* **Skill Tags:** Every skill carries 2–4 tags from a controlled vocabulary (`melee`, `ranged`, `fire`, `necrotic`, `poison`, `radiant`, `block`, `heal`, `summon`, `aoe`, `burst`, `control`, `status`).
* **Hero Tracker (Persists Across Run):**
  * `tracker.tags`: Increments every time the hero casts a skill with that tag.
  * `tracker.milestones`: Increments on combat events (`kills`, `damage_blocked`, `overheal_converted`, `burn_detonated`, `summon_kills`, `kill_resistant_enemy`).
* **Evolution Triggers (Tier 2 at Level 5 / Room 2 Clear):**
  * Filter `data/evolutions.json` by `allowed_base` (or `"any"` for cross-class evolutions) and `requires` (tag + milestone thresholds).
  * Rank eligible offers by rarity (`Epic > Rare > Uncommon > Common`) and present up to 3 choices.
  * **Guardrail:** Every tier MUST include at least 2 `"Common"` fallback evolutions with `"requires": {}` so a player can never hit an empty evolution screen.
* **Weighted Skill Drafts:** Post-combat skill rewards weight unowned skills using `1 + (matching_tag_uses * 0.5)` so builds naturally snowball into cohesive synergies.

---

## 4. Achievement-Locked Skill Variants
* **Unlocking:** Completing specific combat achievements (e.g., killing a fire-resistant enemy with a `fire` skill, or landing 5 `summon_kills`) unlocks a **Variant** of that base skill.
* **Structure:** Variants are stored in `skills.json` under `variant.modifications` (`modify_cooldown`, `modify_ap_cost`, `modify_damage`, `modify_range`, `modify_summon`, `modify_dot`, `add_effect`, `remove_effect`, `add_tag`) with a unique `variant_name` and `variant_id`.
* **Design Rule:** Every variant must include a clear mechanical shift or tradeoff (e.g., *Firebolt* → *Ash-Piercing Lance*: loses Burn stacks, gains 100% resist pierce and +1 range).

---

## 5. Run Structure & Balance Targets (For Playtester & Simulator Agents)
Automated simulation runs (`sim.js`, 500+ iterations) and browser playtests should evaluate the game against these exact targets:

| Metric | Target Range | Fail / Rebalance Trigger |
| :--- | :--- | :--- |
| **3-Room Run Duration** | 8–12 minutes (manual play) | > 15 min (reduce enemy HP or grid bloat) |
| **Room 1 (Skirmish) Win Rate** | 92% – 100% | < 87% (too punishing early) |
| **Room 2 (Elite) Win Rate** | 77% – 92% | < 67% or > 98% |
| **Room 3 (Boss) Win Rate** | 52% – 72% | < 42% (unfair) or > 87% (too easy) |
| **Average Turns per Room** | Room 1: 3–4 · Room 2: 4–6 · Boss: 6–9 | > 12 turns (combat feels spongy) |
| **Class Viability** | All 5 base classes within ±10% win rate | Any class > 15% below average |
| **Dead Skills** | 0% | Any skill cast in < 5% of turns when available |

### Hard QA Guardrails (Auto-Fail Any Build)
1. **Zero Console/Network Errors:** No uncaught JS exceptions or failed `fetch("./data/...")` calls.
2. **No Soft-Locks:** Player must always be able to end their turn; enemy/minion phases must always resolve even if all targets die mid-phase.
3. **Mobile Legibility:** On a 390×844 viewport, the 2:1 isometric grid, active hero skills, AP counter, and End Turn button must all be reachable without horizontal scrolling.
4. **JSON Integrity:** All `data/*.json` files must parse cleanly, and every referenced `skill_id`, `enemy_id`, or `unit_id` must exist.
