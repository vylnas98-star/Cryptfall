# Main Development Agent Handoff — PR #3 Balance Calibration & Ability Evolution Redesign

**Branch:** `feat/pr3-balance-and-ability-tags` (branched cleanly from `origin/main` `1d90c97` / PR #3)  
**Worktree:** `/home/antigravity/vylnas98-star/Cryptfall-pr3-balance`  
**Spec Reference:** `Gameplay_Spec.md` (Sections 3, 4, and 5) & `AGENTS.md`

---

## 1. Executive Summary

Using a PR #3-faithful headless simulator (`sim.js`, 1,000 iterations across all 10 unique 3-hero party combinations) and live desktop (`1280×900`) + mobile (`390×844`) browser QA, we audited PR #3 and completed all **declarative data optimizations** without modifying `engine.js` or `iso-renderer.js` (zero merge conflicts with `origin/main`):

1. **Balance Tuned (6/8 FAIL → 8/8 PASS across 1,000 runs):** Unmodified PR #3 had a `100%` win rate across all 3 rooms in `1.9–2.6` turns because heroes gained Free Steps, Level 2/3 HP bonuses, and overtuned Tier-2 skills while enemies remained on PR #2's `22 / 55 / 95` HP stats.
2. **Full Skill Taxonomy & Damage Types Added (`data/skills.json`, `data/enemies.json`):** Every one of the 20 skills now declares 2–4 controlled-vocabulary `tags[]`, explicit `damage_type` (`physical`, `fire`, `poison`, `radiant`, `necrotic`, `none`), spatial metadata (`min_range`, `max_range`, `aoe_shape`, `requires_los`), and `variant` (Achievement-Locked Ability Evolution) objects on all 10 base starter skills.
3. **Tag-Driven Ability Evolution Schema Authored (`data/evolutions.json`):** Defines 12 Tier-2 Primal Hunter ability evolutions (including 2 mandatory `"Common"` fallbacks with `"requires": {}`) ready to replace PR #3's static class-branching modal.

**Action Requested From Main Development Agent:** Redesign PR #3's static Level-2 **Class Evolutions** (`data/classes.json -> evolutions[]`) into **Primal Hunter Tag-Driven Ability Evolutions & Achievement-Locked Skill Variants** per Section 4 below.

---

## 2. Playtest Telemetry — Unmodified PR #3 vs. Optimized Data (`node sim.js 1000`)

| Metric | `Gameplay_Spec.md` Target | Unmodified PR #3 (`1d90c97`) | Optimized PR #3 (`feat/pr3-balance-and-ability-tags`) | Status |
| :--- | :--- | :--- | :--- | :--- |
| **Room 1 (`Crypt Entrance`) Win Rate** | `85% – 95%` | `100.0%` | **`88.6%`** | **PASS** |
| **Room 1 Avg Turns** | `3 – 4` | `1.90` | **`3.59`** | **PASS** |
| **Room 2 (`Bone Hall`) Clear Rate** | `70% – 85%` | `100.0%` | **`76.9%`** (Cond `86.8%`) | **PASS** |
| **Room 2 Avg Turns** | `4 – 6` | `2.52` | **`4.73`** | **PASS** |
| **Room 3 (`Sanctum of Ash` Boss) Win Rate** | `45% – 65%` | `100.0%` | **`53.2%`** (Cond `69.2%`) | **PASS** |
| **Room 3 Avg Turns** | `6 – 9` | `2.60` | **`6.48`** | **PASS** |
| **Class Viability (`±10%` of avg)** | All 5 within `±10%` | All `100%` (untested) | `man_at_arms` `-2.9%`, `scoundrel` `-5.2%`, `flash_elementalist` `+1.3%`, `penance_medic` `+9.0%`, `bone_caller` `-2.2%` | **PASS** |
| **Dead Skills (`< 5%` when available)** | `0%` | `0%` (at 100% win; `phalanx_oath` & `skeletal_legion` dropped `< 5%` once enemies scaled) | **`0%`** — all 20 skills between **`8.5%`** and **`82.4%`** | **PASS** |

---

## 3. Summary of JSON Data Optimizations Already Committed

All changes preserve 100% compatibility with PR #3's current `engine.js` and `iso-renderer.js`:

- **`data/classes.json`**:
  - Balanced base HP: `man_at_arms` `42`, `scoundrel` `37`, `flash_elementalist` `34`, `penance_medic` `35`, `bone_caller` `34`.
  - Smoothed XP curve & HP inflation: `level_thresholds: [0, 55, 130, 220]`, `level_up_hp_bonus: 3`, evolution `hp_bonus: 4–6` (down from `6–14`).
  - Synced `Grave Harvest` Skeleton to `5 ATK` with `ai_behavior: "rush_nearest"` and added `damage_type: "physical"` to `Spiked Bulwark`.
- **`data/skills.json`**:
  - Added controlled `tags[]` (`melee`, `ranged`, `fire`, `necrotic`, `poison`, `radiant`, `block`, `heal`, `summon`, `aoe`, `burst`, `control`, `status`), `damage_type`, `min_range`, `max_range`, `aoe_shape`, `requires_los` to all **20 skills**.
  - Added achievement-locked `variant` definitions (with clear mechanical tradeoffs) to all **10 starter skills**.
  - Key balance dials:
    - `iron_wall`: `10 Block + 1 Taunt` (`2t CD`) — eliminates permanent 100% Taunt uptime.
    - `phalanx_oath`: `8 Block` squad + `1 Taunt` (`2t CD`) — rescued from `3.5%` dead-skill territory (`8.5%` usage).
    - `venom_shiv`: `Rng 2`, `7 poison dmg + 4 Poison`; `backstab`: `10 physical dmg` (`2x` bonus).
    - `firebolt`: `8 fire dmg + 3 Burn`; `arcane_detonation`: `7 fire dmg + 5/stack Burn`; `napalm_burst`: `9 fire dmg + 5 Burn`; `chain_scorch`: `2t CD`.
    - `radiant_mend`: `7 HP + 2 Bless` (`1t CD`); `smite`: `8 radiant dmg + 1 Vulnerable`; `sanctuary_pulse`: `7 HP + 2 Bless`; `judgment_flare`: `9 radiant dmg + 1 Vulnerable + 2 Burn` (`2t CD`).
    - `bone_shatter`: `2 AP`, `13 necrotic dmg`; `corpse_rupture`: `2 AP`, `12 necrotic dmg + 4 Poison`; `skeletal_legion`: `1 AP` (`2t CD`), `2 Skeletons (5 ATK) + 6 squad Block` (rescued from `4.7%` dead-skill territory → `28.2%` usage).
- **`data/enemies.json`, `data/floors.json`, `data/encounters.json`, `data/relics.json`**:
  - Added a 3rd `goblin_raider` to Room 1 (`crypt_entrance` at `(13,3)`) so Room 1 hits `88.6%` win rate and `3.59` turns.
  - Added `damage_type` and `resistances[]` (`crypt_knight`: `["physical"]`; `crypt_lord`: `["fire", "necrotic"]`) ready for resist-pierce & `kill_resistant_enemy` achievements.
  - Reordered `Crypt Knight` (`Cleave` → `Raise Shield`) and `Crypt Lord` (`Soul Rend` → `Ash Storm` → `Dark Bulwark`) so Room 2 & Room 3 threaten on Turn 1.
  - Tuned enemy stats for PR #3's Free-Step + Level-2/3 power curve:
    - `goblin_raider`: `49 HP`, `move_range: 4`, `Rusty Shiv` `25 dmg (Rng 2)`, `Dirty Trick` `19 dmg + 4 Poison (Rng 4)`.
    - `crypt_knight`: `106 HP`, `Cleave` `11 AoE dmg`, `Raise Shield` `+18 Block + 1 Bless`.
    - `crypt_lord`: `285 HP`, `Soul Rend` `19 dmg + 2 Vulnerable (Rng 4)`, `Ash Storm` `13 AoE dmg + 3 Burn`, `Dark Bulwark` `+26 Block + 2 Bless`.
  - Synced `necrotic_bell` in `data/relics.json` to `5 ATK`.
- **`data/evolutions.json` (NEW)** & **`sim.js` (NEW)**:
  - 12 tag-driven Tier-2 ability evolutions (`2 Common` fallbacks with `"requires": {}`, `4 Uncommon`, `4 Rare`, `2 Epic` cross-class) validated with zero broken ID references.

---

## 4. Redesign Spec for Main Development Agent: Replace Class Evolutions With Ability Evolutions

PR #3 currently binds Tier-2 progression to **fixed class branches** (`data/classes.json -> evolutions[]`: e.g. *Man-at-Arms* → *Siegebreaker* or *Ironclad Warden*). Per `Gameplay_Spec.md` Sections 3 & 4 and user direction, please refactor this into **Primal Hunter Tag-Driven Ability Evolutions & Achievement-Locked Skill Variants**:

### A. Add Per-Hero Combat Habit Tracker (`engine.js`)
Persist on each hero object across the entire run:
```js
tracker: {
  tags: {}, // incremented for every tag in skill.tags[] whenever hero casts a skill
  milestones: {
    kills: 0,
    damage_blocked: 0,
    overheal_converted: 0,
    burn_detonated: 0,
    summon_kills: 0,
    kill_resistant_enemy: 0
  }
},
unlockedVariants: {}, // { [baseSkillId]: variant_id }
skillModifiers: []    // generic delta ops from Common fallback evolutions
```
Increment hooks inside `engine.js`:
- **`executeHeroSkill`**: For every `tag` in `skill.tags`, increment `hero.tracker.tags[tag]`.
- **`inflictRawDamage`**: When `target.team === "hero"` absorbs damage via `block`, add `absorbed` to `target.tracker.milestones.damage_blocked`.
- **`resolveEffect("heal")`**: When `overheal > 0` and `source.team === "hero"`, add `overheal` to `source.tracker.milestones.overheal_converted`.
- **`resolveEffect("detonate_status")`**: When `statusKey === "burn"` and `source.team === "hero"`, add `stacks` to `source.tracker.milestones.burn_detonated`.
- **`handleUnitDeath`**:
  - If `killer.team === "hero"` and `victim.team === "enemy"`: increment `killer.tracker.milestones.kills`. If the killing skill's `damage_type` is in `victim.resistances`, increment `killer.tracker.milestones.kill_resistant_enemy`.
  - If `killer.team === "minion"` and `killer.ownerUid`: increment that owner hero's `tracker.milestones.summon_kills`.

### B. Load `data/evolutions.json` & Replace Branching Class Modal (`engine.js`, `index.html`)
1. Fetch `./data/evolutions.json` in `loadGameData()`.
2. Remove/deprecate static `cls.evolutions` selection in `openEvolutionModal` / `applyHeroEvolution`. Instead, when a hero triggers Tier-2 Ability Evolution (at Level 2 or Room 2 clear):
   - Filter `gameData.evolutions` where:
     - `evo.allowed_base === "any" || evo.allowed_base === hero.classId`
     - Every `(tag, minVal)` in `evo.requires.tags` satisfies `(hero.tracker.tags[tag] || 0) >= minVal`
     - Every `(m, minVal)` in `evo.requires.milestones` satisfies `(hero.tracker.milestones[m] || 0) >= minVal`
   - Rank eligible offers by rarity (`Epic > Rare > Uncommon > Common`), preferring highest matching tag affinity on ties, and present **up to 3 ability-evolution choices** in the modal (guaranteed never empty thanks to the 2 `Common` fallback entries with `"requires": {}`).
3. On selection (`applyAbilityEvolution(heroUid, evolutionId)`):
   - Do **not** rename/lock the hero into a rigid subclass. Instead, evolve their **abilities**:
     - If `evo.grants.unlock_variant`: swap/upgrade the matching base skill to its `variant` (`variant_name`, `modifications[]`).
     - If `evo.grants.unlock_skill`: add the new skill (repurposing PR #3's 10 Tier-2 skills as tag-earned abilities!).
     - If `evo.grants.skill_modifier`: apply generic stat delta (`modify_damage`, `modify_cooldown`, etc.) to matching hero skill.
     - Apply any `hp_bonus` / `move_bonus`.

### C. Implement Generic Skill Variant Modifier Interpreter (`getEffectiveSkill(hero, baseSkill)`)
Interpret `skill.variant.modifications[]` declaratively (never hardcode individual variants):
- `modify_cooldown`, `modify_ap_cost`, `modify_damage` (supports `delta`, `bonus_multiplier`, `pierce_resist`, `bypass_block`), `modify_range`, `modify_summon` (`unit`, `name`, `attack`, `attack_range`, `ai_behavior`), `modify_dot`, `modify_effect`, `add_effect`, `remove_effect`, `add_tag`.
- Also allow **mid-run Achievement-Locked Variant Unlocks**: whenever a hero crosses `skill.variant.unlock_milestone` during combat, trigger a System AI `NEW ACHIEVEMENT!` toast and let the player toggle/equip the evolved skill variant!

### D. Wire Enemy `resistances[]` & Weighted Skill Drafts
- In `computeAttackDamage`: if `effect.damage_type` is in `target.resistances` and `!effect.pierce_resist`, apply resistance mitigation (e.g. `0.75x`, floored) — giving *Ash-Piercing Lance* (`pierce_resist: 1.0`) genuine puzzle value against the `Crypt Lord` (`resistances: ["fire", "necrotic"]`)!
- For post-combat skill rewards, weight unowned skills using `1 + (matching_tag_uses * 0.5)` so heroes naturally snowball into cohesive tag synergies.

---

## 5. Additional Live Browser QA Notes From `http://localhost:8013`

Live testing at `1280×900` and `390×844` passed with **0 console errors**, **0 horizontal scroll**, and **0 overflowing elements** across 323 visible DOM nodes. Two small polish items for the Main Development Agent while in `engine.js` / `style.css`:
1. **Hardcoded Skeleton ATK text (`engine.js`)**: The `Crawler Squad` header currently prints `1 / 3 Skeletons (4 ATK)` while `data/classes.json`, `data/skills.json`, and `data/relics.json` summon `5 ATK` Skeletons. Read the base ATK dynamically from `skillsById.get("raise_skeleton")` + `getMinionBonusAttack("skeleton")`.
2. **Mobile `390×844` Vertical Ergonomics (`index.html` / `style.css`)**: On mobile, the 6 roster cards (`Crawler Squad` + enemy list) sit between the isometric canvas (`y: 245..631`) and the Command Bar (`y: 1520..1709`), requiring ~900px of vertical scroll during combat. Reordering the Command Bar directly beneath the canvas on `< 920px` viewports will make mobile combat effortless.

---

## 6. Re-Running Verification After Redesign

After wiring Ability Evolutions into `engine.js`, update `sim.js` to simulate tag tracking + `data/evolutions.json` offers and re-verify:
```bash
jq empty data/*.json
node --check iso-renderer.js && node --check engine.js && node --check sim.js
node sim.js 1000
```
