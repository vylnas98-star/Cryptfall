# AGENTS.md — Cryptfall Architecture & Contributor Rules

**Cryptfall** is a data-driven, turn-based dark-fantasy roguelike built in pure vanilla HTML, CSS, and JavaScript. It requires **no frameworks and no build step**, allowing direct static deployment to GitHub Pages.

---

## Strict Data-Driven Rule

> **MANDATORY RULE:** All playable classes, skills, enemies, encounters, and relics **MUST** be defined declaratively in `data/*.json`.
>
> **Never hardcode class stats, skill logic, enemy stats, enemy AI patterns, room compositions, or relic definitions inside `engine.js`.**
>
> `engine.js` is strictly an interpreter for JSON schemas, trigger hooks, and atomic effect primitives. When introducing new gameplay mechanics that cannot be expressed with existing atomic effects or modifiers, add a generic, reusable primitive to `resolveEffect(source, target, effect)` or `triggerRelics(triggerName, context)` in `engine.js`, then author the content itself in `data/*.json`.

---

## Repository Structure

```text
Cryptfall/
├── AGENTS.md              # Architecture guide, run & combat loop specs, and data-driven rules
├── index.html             # Semantic mobile-first UI shell (no inline JS or CSS frameworks)
├── style.css              # Vanilla dark-fantasy stylesheet (mobile & desktop responsive)
├── engine.js              # Data loader, 3-room run loop, 4-phase combat engine, and relic system
└── data/
    ├── classes.json       # Playable hero classes, base HP, starting skill IDs, and passives
    ├── skills.json        # Skill definitions, AP costs, cooldowns, targets, and effects[]
    ├── enemies.json       # Enemy & Boss archetypes, HP, and looping intent_pattern[]
    ├── relics.json        # Passive relics with trigger hooks, conditions, effects, or modifiers
    └── encounters.json    # Multi-room dungeon sequence, room types, and recovery ratios
```

All data files are loaded via relative `fetch("./data/...")` calls so GitHub Pages subpath hosting works out of the box.

---

## The 3-Room Dungeon Run Loop

A full run progresses across the ordered `rooms` array in `data/encounters.json`:

1. **Room 1 — `Crypt Entrance` (`skirmish`)**: 2 Goblin Raiders.
2. **Post-Combat Reward Draft**:
   - Hero HP persists across rooms.
   - Any fallen hero (`0 HP`) automatically revives with **25% Max HP** (`revive_hp_ratio`) upon room victory.
   - The player chooses **one** reward before advancing:
     - **Draft 1 of 3 Random Unowned Relics** from `data/relics.json`, **OR**
     - **Rest at Campfire** to heal all heroes for **40% Max HP** (`campfire_heal_ratio`).
3. **Room 2 — `Bone Hall` (`elite`)**: 2 Goblin Raiders + 1 Crypt Knight, followed by a second **Post-Combat Reward Draft**.
4. **Room 3 — `Sanctum of Ash` (`boss`)**: 1 Crypt Lord (`95 HP` Boss) + 1 Goblin Raider.
5. **Run Summary & Reset**:
   - Clearing Room 3 (or losing all heroes in any room) opens the **Run Summary Modal** displaying **Rooms Cleared**, **Total Turns**, and **Relics Collected**.
   - **Restart** or **Start New Run** resets the entire run (clears collected relics, restores full hero HP, and returns to Room 1).

---

## The 4-Phase Combat Loop

Every turn within a room executes in a strict four-phase sequence:

1. **`UPKEEP`**
   - Refresh shared party Action Points (`AP`) to `4`.
   - Tick start-of-turn damage-over-time statuses on all living combatants:
     - **`poison`**: Deals damage equal to current stacks (bypasses Block), then decrements stacks by `1`.
     - **`burn`**: Deals damage equal to current stacks (absorbs into Block first), then decrements stacks by `1`.
   - On Turn 1 of each room, fire `triggerRelics("on_combat_start")`.
   - On every turn, fire `triggerRelics("on_turn_start")`.
   - Lock and display each surviving enemy's next telegraphed intent from its looping `intent_pattern`.

2. **`PLAYER`**
   - The player spends shared party `AP` across their 3-hero party in **any order**.
   - Heroes can cast skills whose `ap_cost`, `cooldown`, and `requires_minions` constraints are satisfied.
   - Supports `"self"`, `"single_enemy"`, `"single_ally"`, `"all_enemies"`, and `"all_heroes"` targeting modes.
   - Ends when the player presses **End Player Turn**.

3. **`MINION`**
   - Each active summoned minion (e.g., **Skeleton**, base `4 ATK`, max `3`, boosted dynamically by `passive_modifier` relics such as *Bone Polish*) automatically attacks a random living enemy through `resolveEffect()`.

4. **`ENEMY`**
   - Each surviving enemy executes its telegraphed intent from its looping `intent_pattern` array.
   - Single-target enemy attacks (`"front_hero"`, `"random_hero"`) respect **`taunt`** — if any living hero has `taunt > 0`, the attack redirects to a taunting hero.
   - **End-of-round cleanup** (immediately after enemies act):
     - Reset hero Block to `0` (enemy Block gained during an earlier round expires before enemies act, while newly raised enemy Block persists across the upcoming player turn).
     - Tick down all hero skill cooldowns by `1` (minimum `0`).
     - Decrement `vulnerable`, `bless`, and `taunt` stacks by `1` on all living units.
   - Increment room `turn` and run `totalTurns`, then loop back to **`UPKEEP`**.

---

## Atomic Effect System (`resolveEffect(source, target, effect)`)

All hero skills, class passives, triggered relics, minion attacks, and enemy intents resolve through a single function in `engine.js`:

```js
resolveEffect(source, target, effect)
```

### Supported Atomic Effect Types

| `effect.type` | Key Fields | Behavior |
| :--- | :--- | :--- |
| `damage` | `value`, optional `target`, `bonus_if_target_has`, `bonus_multiplier` | Deals attack damage. Applies `bonus_multiplier` if `target` has any status in `bonus_if_target_has`, adds `+3` flat damage if `source` has `bless`, and multiplies by `1.5x` (floored) if `target` has `vulnerable`. Absorbs into `target.block` before reducing `target.hp`. |
| `block` | `value` (number or `"overheal"`), optional `target` | Grants Block to the resolved target. On heroes, triggers `on_block_gained` class passives and relics. |
| `heal` | `value`, optional `target` | Restores HP up to `maxHp` and records excess healing as overheal. If `overheal > 0`, triggers `source`'s `on_overheal` passive. |
| `apply_status` | `status`, `value`, optional `target` | Applies stacks of `poison`, `burn`, `vulnerable`, `bless`, or `taunt`. On hero sources, triggers `on_status_applied` class passives and relics. |
| `detonate_status` | `status`, `damage_per_stack`, optional `target` | Consumes all stacks of `status` on the resolved target and deals `stacks * damage_per_stack` damage (absorbed by Block before HP). |
| `summon` | `unit`, `attack`, `max_count` | Summons an allied minion (default Skeleton, `4 ATK`) up to `max_count` (default `3`). |
| `sacrifice_minion` | `value` | Sacrifices `value` active minion(s) without triggering `on_any_death` passives. |
| `gain_ap` | `value` | Adds `value` Action Points to the shared party AP pool (can exceed base 4 AP). |

### Target Specifiers (`effect.target`)

- *Omitted*: Uses the `target` passed from the skill, passive, or relic context.
- `"self"`: Resolves against `source`.
- `"same_target"`: Resolves against the most recently affected target in the current chain.
- `"killer"`: Resolves against the hero that scored the killing blow during `on_kill` triggers.
- `"random_ally"`: Picks a random living hero uniformly (ignores `taunt`, used for friendly buffs).
- `"random_enemy"`: Picks a random living enemy.
- `"front_hero"`: Picks a taunting hero if one exists; otherwise the first living hero in party order.
- `"random_hero"`: Picks a taunting hero if one exists; otherwise a random living hero.
- `"all_enemies"` / `"all_heroes"`: Broadcasts the atomic effect across all living enemies or heroes.

---

## Class Passive & Relic Trigger Hooks

### Hero Passive Triggers (`passive.trigger`)
- `on_block_gained` — Fires when the hero gains Block (e.g., Fighter's *Spiked Bulwark*).
- `on_kill` — Fires when the hero lands a killing blow on an enemy (e.g., Rogue's *Blood Momentum*).
- `on_status_applied` — Fires when the hero applies a status effect (e.g., Wizard's *Kindled Cinders*).
- `on_overheal` — Fires when the hero heals a target past `maxHp` (e.g., Cleric's *Aegis of Grace*).
- `on_any_death` — Fires when any combatant is slain in battle (e.g., Necromancer's *Grave Harvest*).

### Relic Trigger Hooks (`relic.trigger` via `triggerRelics(triggerName, context)`)
- `on_combat_start` — Fires once on Turn 1 `UPKEEP` of each room after base AP refresh (e.g., *Iron Spurs*, *Cracked Hourglass*, *Ember Shard*, *Necrotic Bell*).
- `on_turn_start` — Fires during `UPKEEP` on every turn (e.g., *Sunstone Idol*, *Whetstone*).
- `on_block_gained` — Fires whenever any hero gains Block (e.g., *Thorn Mantle*).
- `on_status_applied` — Fires whenever a hero applies a status; supports optional `condition: { "status": "poison" }` filtering (e.g., *Venom Vial*).
- `on_kill` — Fires whenever a hero slays an enemy, passing `killer` in context (e.g., *Blood Chalice*).
- `passive_modifier` — Continuous stat aura evaluated dynamically, such as `modifier: { "stat": "minion_attack", "unit": "skeleton", "flat_bonus": 2 }` (e.g., *Bone Polish*).

---

## Running & Verifying Locally

Serve the root folder over any static HTTP server rather than opening `index.html` over `file://`:

```bash
python3 -m http.server 8000
```

Before opening a Pull Request:
1. Validate all `data/*.json` files with `jq empty data/*.json` and `node --check engine.js`.
2. Confirm there are zero browser console errors and all `fetch("./data/...")` requests return `HTTP 200`.
3. Play through a complete 3-room run (Room 1 → Reward Draft → Room 2 → Reward Draft → Room 3 Boss → Run Summary) across desktop and mobile viewports.
