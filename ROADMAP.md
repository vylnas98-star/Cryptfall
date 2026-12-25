# ROADMAP.md — Cryptfall Post-PR #7 Ordered Design & Architecture Plan

> **Baseline:** `origin/main` (`0bfc2e9`, PR #7) — Godot 4 Steam vertical slice, 3 playable floors, 5 starter classes (`man_at_arms`, `scoundrel`, `flash_elementalist`, `penance_medic`, `bone_caller`), 30 abilities (10 with achievement-locked variants), 21 tag-based evolutions, 10 relics, 3 enemy archetypes, 57/57 headless Godot tests, and 8/8 `sim.js 1000` balance pass.
>
> **Purpose:** Ordered proposal for the Main Developer Agent to review and iterate on. Phases are ordered strictly by **architectural dependency** so foundational data schemas land *before* content layers, preventing rewrites.

---

## Ordered Priority Sequence (Phases 1 → 8)

| Order | Phase | Status | Core Deliverable | Why This Order |
| :--- | :--- | :---: | :--- | :--- |
| **1** | **Multi-Axis Tag Architecture (`data/tags.json`, `data/statuses.json`)** | **Implemented (P1–2 PR)** | 4-axis tag registry (21 active + 9 reserved), `data/statuses.json`, `ConditionEvaluator`, `allowed_base` deprecation, priority-cascading 1-of-5 drafts, `sim.js` Floor 1 parity. | Every downstream system (custom builder, evolutions, hazards, combos, item affixes) queries tags. |
| **2** | **Fluid Classes & 10-Point Pillar Affinity Slider (`data/pillars.json`)** | **Implemented (P1–2 PR)** | `CrawlerBuilder`, 1040×590 slider modal, exact preset HP parity (`49/41/38/37/38`), `>=8` capstones XOR `4+4` hybrids XOR Cross-Trained fallback, non-AP Jack-of-All-Trades, Save v2 + v1 migration, 4-tier `sim.js` QA. | Establishes class fluidity early so every new ability, enemy, and item is designed for hybrid builds. |
| **3** | **Spatial Primitives & Floor Hazards (`data/hazards.json`)** *(Swapped ahead of Broadcast/Combos)* | Planned | `requires_los`, real `aoe_shape` (`square_radius` rename), `min_range`, cached `IsoDungeonView` highlights, destructible obstacles (`bone_wall` w/ doorway attack fallback), hazard-weighted Dijkstra, `+1` `oil_slick` slide cap. | Unifies unit + tile reactions and lets windup wall-slam interrupts and Care Drop barrels build directly on real hazards. |
| **4** | **Broadcast Economy, Unified `data/combos.json`, Interrupts & AP Overdraft** | Planned | Per-room Sponsor Challenges (Viewers/rerolls, never raw AP), unified unit+tile combo bus (`Toxic Ignition` distinct-caster/once-per-turn), Boss Stagger Resistance, immediate non-lethal `-4 HP` AP Overdraft. | Differentiates Cryptfall (*Into the Breach* math + *DCC* broadcast economy + *Primal Hunter* habit evolution). |
| **5** | **Floor-Specific Bosses & Spatial Enemies (Floors 1–3)** *(Rescoped post-PR #9)* | Planned | Unique Floor 2 (`furnace_warden`) & Floor 3 (`executive_lich`, 260–280 eHP) Bosses + 3 spatial/hazard enemies (`goblin_sapper` w/ non-hero-AP explosion, `slag_golem`, `sponsor_turret`) + 3-floor `sim.js`. | PR #9 already delivered 7 contrasting enemies; unique Bosses and hazard-aware foes complete the 3-floor arc. |
| **6** | **Hybrid & Cross-Tag Abilities (+ Variants)** | Planned | Cross-school bridge skills (`Cinder Bulwark`, `Venomous Harvest` cap `10` HP, `Bone Barricade`, `Radiant Hook`, `Cryo-Snap`, `Blood Tithe` `1→+2 AP` unique, `Flashstep Swap`). | Gives hybrid 10-point builds natural mid-run ability payoffs and multi-tag combos. |
| **7** | **New Fluid Archetype Pillars / Starter Kits** | Planned | 3 new mechanical pillars: *Stagehand Sapper*, *Chrono-Intern* (`+1` party banked AP cap), *Blood Accountant* (`sacrifice`-tag 1/turn cap). Scales cleanly via `ScrollContainer` & `hybrid_fallback_rules[]`. | Expands both starter presets and the 10-point Pillar Affinity Slider pool. |
| **8** | **Relics → Full Itemization Migration (`data/items.json`)** | Planned | Convert relics into per-wearer (`scope: "wearer"`) Weapon / Armor / Trinket + 2 shared Consumables + dynamic `[W]` Weapon Action Slot + Cursed Gear (non-Free-Step drawbacks). | Reuses `trigger`, `condition`, `effect`, and `modifier` without rewriting `effect_resolver.gd`. |

---

## Phase 1 — Multi-Axis Tag Architecture & Future-Proofing (`data/tags.json`)

Currently `data/evolutions.json` tracks 13 flat tags (`melee`, `ranged`, `fire`, `necrotic`, `poison`, `radiant`, `block`, `heal`, `summon`, `aoe`, `burst`, `control`, `status`). To support 80+ abilities, hazards, items, and custom builds without brittle string checks:

1. **Central Tag Registry (`data/tags.json`):**
   - Group tags cleanly across 4 axes (still stored as flat string IDs on skills/items for simplicity, validated by `DataLoader` on startup):
     - **Delivery:** `melee`, `ranged`, `aoe`, `line`, `cone`, `trap`, `stance`, `movement`, `reaction`
     - **Element / Damage:** `physical`, `fire`, `poison`, `radiant`, `necrotic`, `frost`, `lightning`, `bleed`
     - **Role:** `block`, `heal`, `summon`, `control`, `burst`, `status`, `economy`, `sacrifice`
     - **Synergy Hooks:** `pet_synergy`, `hazard_synergy`, `overheal_synergy`, `displacement`, `pierce`
2. **Tag Propagation Through `EffectResolver`:**
   - Pass `context.tags` (the acting skill's or item's `tags[]`) into every `resolve_effect` and trigger hook (`on_status_applied`, `on_block_gained`, `on_kill`, `on_damage_dealt`).
   - Enables generic data-driven triggers like *"Whenever this Crawler resolves any `fire` + `melee` action, gain +3 Block"* with zero GDScript changes per new skill.
3. **Unified Condition DSL:**
   - Support `has_tag`, `has_all_tags`, `has_any_tag`, `target_has_status`, `on_hazard`, `min_distance`, and `max_distance` in `condition` blocks across evolutions, passives, and items.
4. **Fluidity Unlock (`allowed_base` Deprecation):**
   - Replace hard `allowed_base` locks in `data/evolutions.json` with pure `requires.tags` + `requires.milestones` (keeping an optional soft `affinity_bonus` weight for thematic flavor). Any Crawler who plays like a pyromancer or tank earns those evolutions organically.

---

## Phase 2 — Fluid Classes & 10-Point Pillar Affinity Slider Character Builder

### Core Philosophy: Classes Are Fluid Starting Loadouts, Not Cages
- The 5 existing classes remain available as **1-click Preset Loadouts** (pre-filled 10-point slider splits), while players can freely customize any Crawler before a run using the **10-Point Pillar Affinity Sliders**!
- **Emergent Dynamic Titles:** Derive each Crawler's displayed class title dynamically from their top 2 tags (or top 2 pillar sliders) — e.g. `Vanguard + Pyro` → *"Crucible Brawler"*, `Scoundrel + Bone` → *"Plague Shepherd"*, `Medic + Pyro` → *"Cauterize Zealot"*.

### Approved Design: 10-Point Pillar Affinity Sliders (`data/pillars.json`)
Every Custom Crawler starts with a **Base Chassis** (`32 HP`, `Move 3`) and allocates **exactly 10 Weight Points** across the Archetype Pillars (`0–10` per slider, sum `= 10`):

| Pillar (Maps to Existing Kit) | Per-Point Micro-Bonus (Deterministic) | Starting Tags Seeded | Threshold Unlocks (Per Pillar) |
| :--- | :--- | :--- | :--- |
| **Vanguard** *(Man-at-Arms)* | `+1.5 Max HP` (floored) | `melee`, `block` | **2 pts:** Pick 1 Vanguard starter · **4 pts:** Unlock Vanguard Passive (`Spiked Bulwark`) · **6 pts:** Pick 2nd Vanguard starter + `+2` Starting Block on Turn 1 |
| **Scoundrel** *(Scoundrel)* | `+0.5 Max HP`, `+1 Move` at `>= 4 pts` | `poison`, `burst` | **2 pts:** Pick 1 Scoundrel starter · **4 pts:** Unlock Scoundrel Passive (`Blood Momentum`) · **6 pts:** Pick 2nd Scoundrel starter + `+1` Poison on first hit/room |
| **Elementalist** *(Pyro)* | `+0.5 Max HP`, `+1` `fire` tag affinity | `fire`, `ranged` | **2 pts:** Pick 1 Fire starter · **4 pts:** Unlock Fire Passive (`Kindled Cinders`) · **6 pts:** Pick 2nd Fire starter + `+1` Burn on Turn 1 attack |
| **Medic** *(Radiant)* | `+1 Max HP` | `heal`, `radiant` | **2 pts:** Pick 1 Radiant starter · **4 pts:** Unlock Medic Passive (`Aegis of Grace`) · **6 pts:** Pick 2nd Radiant starter + `+2` Overheal Block bonus |
| **Bone Caller** *(Necrotic)* | `+0.5 Max HP`, `+1` `necrotic` affinity | `summon`, `necrotic` | **2 pts:** Pick 1 Necro starter · **4 pts:** Unlock Necro Passive (`Grave Harvest`) · **6 pts:** Pick 2nd Necro starter + Start room with 1 Skeleton at `>= 8 pts` |

#### Builder Rules & Guardrails
1. **Total Starting Kit Cap (Clean Balance Parity):**
   - Every 10-point Crawler starts with **3 Active Abilities** (selected from any pillar with `>= 2` weight, at least 1 from each `>= 2` pillar up to 3 total) and **1 Primary Passive** (chosen from any pillar with `>= 4` weight; if no pillar reaches `4`, e.g., a `2/2/2/2/2` Jack-of-All-Trades build, grant a universal *"Improvised Specialist"* passive: `+1 AP` on Turn 1 or `+1` to all `tracker.tags`!).
2. **Immediate Primal Hunter Tag Seeding:**
   - Every weight point allocated directly seeds `hero.tracker.tags` at Run Start (e.g., `5 Vanguard / 5 Elementalist` begins with `melee: 5, block: 5, fire: 5, ranged: 5`), immediately steering Level-Up 3-Choice Drafts and `data/evolutions.json` offers toward hybrid evolutions!
3. **Hybrid Threshold Perks (`>= 4` in TWO Pillars):**
   - Reaching `4+` in two pillars unlocks a declarative **Hybrid Synergy Tag** (from `data/pillars.json -> hybrid_perks`), e.g.:
     - `4+ Vanguard` + `4+ Elementalist` → **Molten Guard** (first Block gained each turn applies `1 Burn` to adjacent enemies).
     - `4+ Scoundrel` + `4+ Bone Caller` → **Blight Handler** (Skeleton attacks apply `1 Poison`).
     - `4+ Medic` + `4+ Vanguard` → **Templar Bulwark** (first heal each turn grants caster `+3 Block`).
4. **Preset Equivalence:**
   - Standard *Man-at-Arms* is simply a `10 Vanguard` preset (giving `32 + 15 = 47 HP`, 3 Vanguard skills, `Spiked Bulwark`) — so presets and custom Crawlers share **100% identical math and `sim.js` testing**!

---

## Phase 3 — Unique Core Mechanics (Signature Cryptfall Identity)

1. **Active Live Broadcast Economy (Viewers & Sponsor Challenges):**
   - Turn Viewers from a passive score into an active tactical loop:
     - **Per-Room Sponsor Challenges** (1 visible banner per combat): e.g., *"Wall-Slam an enemy (+300 Viewers & free Sponsor Reroll)"*, *"Clear in ≤ 3 Turns (+1 Bonus Consumable)"*, *"Detonate 6+ Burn (+1 AP Crowd Frenzy next turn)"*.
     - **Ratings Drop Thresholds (`1k / 2.5k / 5k Viewers`):** Unlock a once-per-floor **Sponsor Care Drop** callable onto any walkable tile (Heal Crate, Volatile Barrel, or Automated Camera Turret).
2. **Cross-Hero Tag Combo Chains (`data/combos.json`):**
   - Reward the shared 4-AP, any-order party puzzle with deterministic tag combos when two heroes chain effects on the same target:
     - **Fire + Poison → *Toxic Ignition*:** Consumes 2 Poison + 2 Burn to trigger an immediate 3×3 blast (`8 fire dmg`).
     - **Vulnerable + Wall/Obstacle Collision → *Shatter Impact*:** Doubles collision damage (`4 → 8`) and refunds `+1 AP` (once/turn).
     - **Radiant + Necrotic → *Eclipse Brand*:** Heals caster for `30%` of damage dealt and applies `1 Vulnerable`.
3. **Telegraphed Windup Interrupts:**
   - Elite/Boss heavy intents telegraph exact target tiles; displacing (`push`/`pull`) the caster shifts their AoE footprint or **interrupts** the channel if slammed into a wall or `bone_wall`!
4. **Adrenaline AP Overdraft (Once per Room):**
   - Allow borrowing `+1 AP` during a clutch Player Phase at the deterministic cost of `+2 Burn` or `+1 Vulnerable` on the acting Crawler (or `-1 AP` next turn).

---

## Phase 4 — Floor Hazards & Elemental Tile Reactions (`data/hazards.json`)

Integrate real combat tile hazards into `grid_utils.gd`, `effect_resolver.gd`, `iso_dungeon_view.gd`, and `floors.json` (stepping through tiles triggers hazards step-by-step):

| Hazard | Visual / Floor | Effect | Chain Reaction |
| :--- | :--- | :--- | :--- |
| **`fire_tile`** | Glowing embers (F1–F3) | `3 fire dmg + 1 Burn` on enter/turn start | Ignites connected `oil_slick` puddles; detonates `poison_cloud`. |
| **`oil_slick`** | Dark sheen (F1–F3) | Moving/pushed units slide `+1` tile | Any `fire` hit converts the entire connected puddle into `fire_tile`. |
| **`poison_cloud`** | Green miasma (F1–F2) | `+2 Poison` (bypasses Block) | Hit by `fire` → *Toxic Ignition* AoE burst, clearing the cloud. |
| **`bone_wall`** | 3D ossuary pillar (`15 HP`) | Blocks movement & LOS | Wall-slam deals `4` dmg + shatters pillar for bone shrapnel. |
| **`consecrated_tile`** | Golden runes (Skill) | Allies gain `+3 Block + 1 Bless`; Undead take `4 radiant dmg` | Created by `Consecrate Ground`. |
| **`broadcast_pylon`** | Camera rig (F2–F3) | Blocks movement & LOS | Slamming an enemy into it deals `6 lightning dmg` + `+250 Viewers` (*"CAMERA CRASH!"*). |
| **`spike_grate`** | Retractable floor trap (F2–F3) | Alternates Armed/Safe every turn (100% telegraphed) | Armed grate deals `8 physical dmg + 1 Vulnerable` on enter/push. |

---

## Phase 5 — Floor-Specific Enemy & Boss Roster (Floors 1–3)

Replace repeating the same 3 enemies across all 3 floors with distinct floor themes and resistance/spatial puzzles:

- **Floor 1 (*Broadcast Catacombs*):** Keep `Goblin Raider`, add:
  - **`goblin_sapper` (`36 HP`, Weak to `fire`):** Throws `oil_slick`; explodes in a 3×3 blast (`10 fire dmg` to *all* units, including enemies!) on death — pushable bomb!
  - **`ossuary_hound` (`34 HP`, Move `4`):** Fast `bleed` rusher that flanks backliners unless blocked by `Taunt` or Skeletons.
- **Floor 2 (*The Ash Catacombs*):** Keep `Crypt Knight`, add:
  - **`cinder_acolyte` (`54 HP`, Resist: `fire`):** Backline buffer (`Bless`) & `fire_tile` mortar; prime target for `Ash-Piercing Lance` (`kill_resistant_enemy`).
  - **`slag_golem` (`118 HP`, Resist: `physical`, `fire`):** Telegraphs a 1-turn windup 3-tile `line` slam (`22 dmg`) — teaches side-stepping, off-axis pulling, and `poison`/`radiant` damage.
  - **Floor 2 Boss — `furnace_warden` (`210 HP`, Resist: `fire`):** Ignites alternating floor lanes and spawns `goblin_sapper` bombs the party can push back into the boss.
- **Floor 3 (*The Broadcast Vault*):** Add:
  - **`sponsor_turret` (`48 HP`, Stationary, Resist: `poison`, `necrotic`):** Fires telegraphed `line` laser + shields allies; counterplay via `bone_wall` LOS cover.
  - **`stage_enforcer` (`95 HP`, Resist: `physical`):** Pull hook + `cone` shockwave disrupter.
  - **Floor 3 Final Boss — `executive_lich` (`310 HP`, 2 Phases):** Phase 2 at ≤ 50% HP (*"COMMERCIAL BREAK OVER!"*) drops `broadcast_pylon` rigs and telegraphs a room-wide *Rating Spike Nova* dodgeable behind LOS cover.

---

## Phase 6 — Hybrid & Cross-Tag Abilities (`data/skills.json`)

Add bridge skills that reward hybrid 10-point builds and cross-tag combos:

| Skill | AP / CD | Tags | Damage Type | Role / Synergy |
| :--- | :---: | :--- | :--- | :--- |
| **`cinder_bulwark`** | 1 AP / 2 CD | `block`, `fire`, `melee`, `reaction` | `fire` | Gain `7 Block`; adjacent attackers take `2 Burn` this round. |
| **`venomous_harvest`** | 1 AP / 2 CD | `poison`, `necrotic`, `heal`, `status` | `poison` | `6 poison dmg` (Rng 3); heal caster `2 HP` per Poison stack on target. |
| **`bone_barricade`** | 1 AP / 2 CD | `summon`, `control`, `block`, `necrotic` | `none` | Raise destructible `bone_wall` (`15 HP`, blocks LOS/movement) on empty tile (Rng 3). |
| **`radiant_hook`** | 1 AP / 2 CD | `ranged`, `radiant`, `control`, `displacement` | `radiant` | Pull enemy `2` tiles (`6 radiant dmg`) + `+4 Block` to adjacent allies. |
| **`cryo_snap`** | 1 AP / 1 CD | `ranged`, `frost`, `control`, `status` | `frost` | `6 frost dmg` (Rng 4), spawns `oil_slick`/`ice_slick`, applies `Chill` (`-2` enemy Move). |
| **`volatile_conduit`** | 2 AP / 3 CD | `ranged`, `lightning`, `aoe`, `burst` | `lightning` | `10 lightning dmg`, arcs `7 dmg` within 2 tiles; bypasses Block on hazards. |
| **`blood_tithe`** | 0 AP / 2 CD | `sacrifice`, `economy`, `necrotic`, `burst` | `none` | Spend `5 HP` (or 1 Skeleton) for `+2 AP` and `+1 Bless`. |
| **`flashstep_swap`** | 1 AP / 2 CD | `movement`, `control`, `melee`, `block` | `none` | Swap tiles with an ally or Skeleton (Rng 4); both gain `5 Block`. |

---

## Phase 7 — New Fluid Archetype Pillars (Starter Kits & Slider Options)

1. **Stagehand Sapper** *(Terrain & Trap Pillar — `hazard_synergy`, `control`, `aoe`)*: Passive `Improvised Demolition` (`+3` dmg & `+40 Viewers` on hazard/collision damage). Starters: `Bone Barricade`, `Oil Flask`, `Trigger Charge`.
2. **Chrono-Intern** *(AP & Tempo Pillar — `economy`, `movement`, `lightning`)*: Passive `Time-Sheet Fraud` (bank up to `+1` unspent AP into next turn). Starters: `Flashstep Swap`, `Rewind Pulse`, `Stutter Bolt`.
3. **Blood Accountant** *(HP-as-Resource Pillar — `sacrifice`, `bleed`, `burst`)*: Passive `Hostile Takeover` (self-inflicted HP loss during Player Phase grants `+1 Bless + 4 Block`). Starters: `Blood Tithe`, `Siphon Cleave`, `Sanguine Ledger`.

---

## Phase 8 — Relics → Full Itemization Migration (`data/items.json`)

Evolve Relics cleanly into equippable gear without rewriting `effect_resolver.gd`:

1. **Per-Hero 3-Slot Loadout + 2 Shared Consumables:**
   - **`weapon`**: Offensive tag scaling, damage-type conversion, or **Item-Granted Active Skill** (e.g., equipping *Pyromancer's Torch* grants `Firebolt` to any Crawler, driving organic mid-run class pivots!).
   - **`armor`**: Max HP, Block scaling, resistances, or `on_block_gained` / `on_hit` triggers.
   - **`trinket` (Sponsor Charm)**: Directly absorbs all 10 existing `data/relics.json` entries (`Venom Vial`, `Bone Polish`, `Cracked Hourglass`, `Blood Chalice`, etc.) as hero-equippable trinkets!
   - **`consumable`** (2 shared belt slots): Single-use tactical Sponsor drops (*Goblin Energy Drink* `+2 AP`, *Oil Bomb*, *Smoke Canister*, *Triage Patch*).
2. **Tag-Weighted Loot + Wildcard Pivot:**
   - Sponsor Boxes offer 2 items weighted by squad `tracker.tags` (`1 + matching_tag_uses * 0.5`) + **1 Wildcard Pivot item** with an off-build tag or granted skill so players can intentionally evolve into hybrids mid-run.
3. **Sponsored / Cursed Broadcast Gear:**
   - High-upside, humorous-tradeoff items (*"Borrowed Bones Sponsorship"*: `+4 melee dmg`, but ending a turn without moving deals `2 dmg` to wearer).

---

## Verification Standard for Each Phase
- Keep 100% of definitions declarative in `data/*.json` (zero hardcoded stats/skills/enemies/items in GDScript).
- Update `sim.js` (1,000+ iterations) after every balance-affecting phase (`0%` dead skills, all presets/archetypes within `±10%` win rate).
- Extend `tests/test_godot_engine.gd` so `godot4 --headless --path . -s res://tests/test_godot_engine.gd` validates every new primitive cleanly.
