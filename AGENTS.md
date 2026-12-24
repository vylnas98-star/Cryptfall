# AGENTS.md — Cryptfall Architecture & Contributor Rules

**Cryptfall** is a data-driven, turn-based dark-fantasy roguelike built in pure vanilla HTML, CSS, and JavaScript. It requires **no frameworks and no build step**, allowing direct static deployment to GitHub Pages.

---

## Strict Data-Driven Rule

> **MANDATORY RULE:** All playable classes, skills, enemies, encounters, and future relics **MUST** be defined declaratively in `data/*.json`.
>
> **Never hardcode class stats, skill logic, enemy stats, enemy AI patterns, or relic definitions inside `engine.js`.**
>
> `engine.js` is strictly an interpreter for JSON schemas and atomic effect primitives. When introducing new gameplay mechanics that cannot be expressed with existing atomic effects, add a generic, reusable atomic effect type to `resolveEffect(source, target, effect)` in `engine.js`, then author the content itself in `data/*.json`.

---

## Repository Structure

```text
Cryptfall/
├── AGENTS.md           # Architecture guide, 4-phase loop spec, and data-driven rules
├── index.html          # Semantic mobile-first UI shell (no inline JS or CSS frameworks)
├── style.css           # Vanilla dark-fantasy stylesheet (mobile & desktop responsive)
├── engine.js           # Data loader, 4-phase combat state machine, and resolveEffect()
└── data/
    ├── classes.json    # Playable hero classes, base HP, starting skill IDs, and passives
    ├── skills.json     # Skill definitions, AP costs, cooldowns, targets, and effects[]
    └── enemies.json    # Enemy archetypes, HP, looping intent_pattern[], and encounters
```

*(Future expansions such as relics or multi-room dungeon runs should add `data/relics.json`, `data/encounters.json`, etc., loaded via relative `fetch("./data/...")` paths so GitHub Pages subpath hosting works out of the box.)*

---

## The 4-Phase Combat Loop

Every turn in `engine.js` executes in a strict four-phase sequence:

1. **`UPKEEP`**
   - Refresh shared party Action Points (`AP`) to `4`.
   - Tick start-of-turn damage-over-time statuses on all living combatants:
     - **`poison`**: Deals damage equal to current stacks (bypasses Block), then decrements stacks by `1`.
     - **`burn`**: Deals damage equal to current stacks (absorbs into Block first), then decrements stacks by `1`.
   - Lock and display each surviving enemy's next telegraphed intent from its looping `intent_pattern`.

2. **`PLAYER`**
   - The player spends shared party `AP` across their 3-hero party in **any order**.
   - Heroes can cast skills whose `ap_cost`, `cooldown`, and `requires_minions` constraints are satisfied.
   - Supports `"self"`, `"single_enemy"`, `"single_ally"`, `"all_enemies"`, and `"all_heroes"` targeting modes.
   - Ends when the player presses **End Player Turn**.

3. **`MINION`**
   - Each active summoned minion (e.g., **Skeleton**, `4 ATK`, max `3`) automatically attacks a random living enemy through `resolveEffect()`.

4. **`ENEMY`**
   - Each surviving enemy executes its telegraphed intent from its looping `intent_pattern` array.
   - Single-target enemy attacks (`"front_hero"`, `"random_hero"`) respect **`taunt`** — if any living hero has `taunt > 0`, the attack redirects to a taunting hero.
   - **End-of-round cleanup** (immediately after enemies act):
     - Reset hero Block to `0` (enemy Block gained during an earlier round expires before enemies act, while newly raised enemy Block persists across the upcoming player turn).
     - Tick down all hero skill cooldowns by `1` (minimum `0`).
     - Decrement `vulnerable`, `bless`, and `taunt` stacks by `1` on all living units.
   - Advance turn counter and loop back to **`UPKEEP`**.

---

## Atomic Effect System (`resolveEffect(source, target, effect)`)

All hero skills, class passives, minion attacks, and enemy intents resolve through a single function in `engine.js`:

```js
resolveEffect(source, target, effect)
```

### Supported Atomic Effect Types

| `effect.type` | Key Fields | Behavior |
| :--- | :--- | :--- |
| `damage` | `value`, optional `target`, `bonus_if_target_has`, `bonus_multiplier` | Deals attack damage. Applies `bonus_multiplier` if `target` has any status in `bonus_if_target_has`, adds `+3` flat damage if `source` has `bless`, and multiplies by `1.5x` (floored) if `target` has `vulnerable`. Absorbs into `target.block` before reducing `target.hp`. |
| `block` | `value` (number or `"overheal"`), optional `target` | Grants Block to the resolved target. Triggers `on_block_gained` passive on heroes. |
| `heal` | `value`, optional `target` | Restores HP up to `maxHp` and records excess healing as overheal. If `overheal > 0`, triggers `source`'s `on_overheal` passive. |
| `apply_status` | `status`, `value`, optional `target` | Applies stacks of `poison`, `burn`, `vulnerable`, `bless`, or `taunt`. Triggers `source`'s `on_status_applied` passive. |
| `detonate_status` | `status`, `damage_per_stack`, optional `target` | Consumes all stacks of `status` on the resolved target and deals `stacks * damage_per_stack` damage (absorbed by Block before HP). |
| `summon` | `unit`, `attack`, `max_count` | Summons an allied minion (default Skeleton, `4 ATK`) up to `max_count` (default `3`). |
| `sacrifice_minion` | `value` | Sacrifices `value` active minion(s) without triggering `on_any_death` passives. |
| `gain_ap` | `value` | Adds `value` Action Points to the shared party AP pool (can exceed base 4 AP). |

### Target Specifiers (`effect.target`)

- *Omitted*: Uses the `target` passed from the skill or passive context.
- `"self"`: Resolves against `source`.
- `"same_target"`: Resolves against the most recently affected target in the current skill/intent chain.
- `"random_enemy"`: Picks a random living enemy.
- `"front_hero"`: Picks a taunting hero if one exists; otherwise the first living hero in party order.
- `"random_hero"`: Picks a taunting hero if one exists; otherwise a random living hero.
- `"all_enemies"` / `"all_heroes"`: Broadcasts the atomic effect across all living enemies or heroes.

### Passive Triggers (`passive.trigger`)

- `on_block_gained` — Fires when the hero gains Block (e.g., Fighter's *Spiked Bulwark*).
- `on_kill` — Fires when the hero lands a killing blow on an enemy (e.g., Rogue's *Blood Momentum*).
- `on_status_applied` — Fires when the hero applies a status effect (e.g., Wizard's *Kindled Cinders*).
- `on_overheal` — Fires when the hero heals a target past `maxHp` (e.g., Cleric's *Aegis of Grace*).
- `on_any_death` — Fires when any combatant is slain in battle (e.g., Necromancer's *Grave Harvest*).

---

## Running & Verifying Locally

Because `engine.js` loads `./data/*.json` via `fetch()`, serve the root folder over any static HTTP server rather than opening `index.html` over `file://`:

```bash
python3 -m http.server 8000
```

Before opening a Pull Request:
1. Validate all `data/*.json` files with `jq empty data/*.json` or `python3 -m json.tool`.
2. Confirm there are zero browser console errors and all `fetch("./data/...")` requests return `HTTP 200`.
3. Test both desktop and mobile viewports, including party switching via **Choose 3 Heroes**.
