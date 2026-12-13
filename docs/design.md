# Graywell — design brief

*Working title. Formerly "Holdout", dropped because the name is crowded on Steam (see 0).*

An isometric pixel-art tactics game on square tiles, built in **Godot 4**. One defender holds a beacon against waves of raiders. Every raider is driven by a single **stance meter**: it advances, takes cover, panics and comes back on its own. Breaking the raiders' nerve is a strategy in its own right, alongside killing them.

The simulation runs on a **fixed tick**, so the same core supports turn-based play and pausable real-time (see 2.1).

> Reference prototype: https://claude.ai/artifact/Ftm1oDWUaXeZV6byqfT2dJ (single HTML file, turn-based; the stance AI, LOS, cover, sandbags and the inspector already work there). Port its logic; its numbers are the starting values below.

---

## 0. Name

| Name | Status |
|---|---|
| Holdout | **Dropped.** "Hold Out" (delisted zombie shooter), "The Holdouts" (Ruckus Games, upcoming) and "Outhold" (a tower defense released in 2025 where you defend your "Holdout"). |
| Anything with "Beacon" | **Avoid.** Beacon Keeper (survival RTS / tower defense, 2027), Beaconfall, Beacon of Neyda and others. |
| Nerve | **Taken** (city-siege strategy game). |
| **Graywell** | Working title. No Steam game found in a quick search. |
| Scrapjacks | Alternative. No Steam game found in a quick search. |
| Kessa Relay, Flinch | Alternatives, not yet checked. |

Before committing to a name, check Steam, itch.io and trademarks properly.

---

## 1. Setting and lore

**Genre:** low-key frontier sci-fi. It is grounded and a bit worn, with no aliens or lasers everywhere. It suits pixel art, floodlights, auto-turrets and holo-decoys, and it gives human enemies, who have fear for a reason.

**The story**

Kessa is a frozen mining moon that the company abandoned eleven years ago. Its only link to the rest of the system is **Relay Beacon 7**, an automated transmitter on a ridge above the dead town of Graywell. You are its last keeper, a contractor who missed the final evacuation shuttle and stayed behind to keep the beacon running.

Tonight a rescue ship is finally inbound. It needs the beacon's signal to find the moon and land. Its ETA is a handful of nights.

The beacon's fusion core is the most valuable object left on Kessa, and the **Scrapjacks** know it. They are a loose crew of salvagers who stayed behind for the leftovers. They aren't soldiers or fanatics: they're paid by the job, they're cold and hungry, and nobody wants to die for someone else's paycheck. They come in waves at night, each crew under whoever is bossing it that night. They retreat when it gets too hot, and they come back when they think you're tired.

You have a rifle, a workshop full of old company hardware, and whatever you strip from the raiders who don't make it home.

**How the lore explains the mechanics**

| Mechanic | In-world reason |
|---|---|
| Stance meter, routing | Mercenaries aren't suicidal. Paid salvagers retreat when the job turns deadly. |
| Waves at night, build phase by day | The raiders strike in the dark. Days are for repairs. |
| Scrap economy | You salvage gear from the fallen and the fleeing. |
| Floodlights, auto-turrets, holo-decoys | Leftover company security hardware from the workshop. |
| Generator / objective | The beacon core. If it goes dark, the rescue ship can't find the moon. |
| Win condition | Survive N nights until the ship lands. |

**Alternative settings** (same mechanics, different look)

- **Medieval:** the last lamplighter holds a lighthouse tower against wreckers. Ballista instead of the machine-gun nest, braziers instead of floodlights, a scarecrow knight as the decoy.
- **Weird West:** a lone telegraph operator holds the line against a bandit gang. Gatling nest, lanterns, a dummy in a hat.

---

## 2. Core loop

### 2.1 Time model: fixed tick, two modes

The core simulation advances in **fixed ticks**: 10 ticks = 1 second of game time. All rates in this doc are per **turn**, and **1 turn = 10 ticks**.

- **Stance changes:**
  - per-turn values are applied as per-tick fractions (+3 per turn = +0.3 per tick)
  - events are applied instantly
- **Decisions:** each raider re-runs its decision every `decision_interval` ticks (default 5, staggered per raider so they don't all think on the same tick).
- **Commitment:** a chosen action is kept for at least `commit_ticks` (default 5) unless a new event hits the raider. This prevents twitching between options.
- **Movement and actions take ticks:**
  - moving one tile: 3 ticks
  - aiming and firing: 3 ticks
  - reloading: 10 ticks

Two play modes on the same core:

| Mode | How it plays |
|---|---|
| **Turn-based** (the prototype's feel) | The keeper's input pauses the sim. Each keeper action costs ticks, and the sim then runs that many ticks. |
| **Pausable real-time** | The sim runs continuously at 1×/2×. Space pauses, and orders can be given while paused. |

**Decision for M1:** build the tick core and ship turn-based first, since it's the most readable for the stance AI. Try real-time once the AI and the inspector are solid (M5 at the latest), and pick a default mode by playtesting. Everything below that says "turn" means 10 ticks.

### 2.2 Loop

```
DAY (build phase)              NIGHT (wave)
───────────────────            ──────────────────────────────────────
see wave preview         →     raiders spawn at map edges
spend scrap: build,            each round:
  upgrade, repair                1. player phase (2 action points)
reposition freely                2. structures act (turrets, mines)
start night (early = bonus)      3. raiders act, one by one (stance AI)
                                 4. end-of-round: sabotage, per-turn effects
                               night ends when every raider is dead or routed
```

Scrap comes from kills (full value) and routs (half value). After the last night, the ship lands and you win.

**Lose:** the keeper dies, or the beacon core reaches 0 HP.

---

## 3. The stance AI (core system)

### 3.1 Meter

- Every raider has a stance **S** in [−100, +100]. −100 means in mortal danger and +100 means far too comfortable.
- **T** is its personal target and **ε** the half-width of its comfort band.
- **S persists between turns.** Events and positions push it around.

### 3.2 Decision rule (each raider, each turn)

1. **Update belief.** If it can see a threat, it records the threat's position. Threats are the keeper, turrets and decoys.
2. **Apply per-turn modifiers** (table 3.4) to S.
3. **Generate candidates:**
   - move to any reachable tile (including holding)
   - shoot a visible target
   - reload
   - special actions by type (demolish, throw a grenade, …)
4. **Compute** `S' = clamp(S + Δ(candidate))` for each candidate.
5. **Band** = candidates with `|S' − T| ≤ ε`.
   - If the band is non-empty, pick the candidate in it with the highest **utility**.
   - Otherwise pick the one with the smallest `|S' − T|`, breaking ties by utility.
6. Set `S = S'` and execute.

**Utility** is plain tactics, kept separate from the meter:

- shooting: about 20 + 100 × hit chance
- moving: −distance to the type's target (beacon, keeper or structure)
- reloading: high when the gun is empty, otherwise low
- small random jitter

The band decides *how brave* the raider is. Utility decides *what useful thing* it does at that level of bravery.

### 3.3 Position values (Δ for ending a turn on a tile)

These are judged against the raider's **belief** about threats, not the truth.

| Tile | Δ |
|---|---|
| Open ground, visible to any known threat | −3 |
| Crates / sandbags, visible | 0 |
| Ruins / hard cover, visible | +2 |
| Not visible to any known threat | +3 |
| Lit by a floodlight | never counts as "not visible" |
| Barbed wire | additional −2 |
| No known threats at all | +1 |

Action modifiers: firing −1 (it exposes you), reloading while visible −2.

### 3.4 Events and per-turn modifiers

| Event (one-off) | Δ |
|---|---|
| Hit | −20 × sensitivity |
| Shot at, missed | −5 × sensitivity |
| Ally killed within 5 tiles | −10 × sensitivity |
| Officer killed within 5 tiles | −15 |
| Stepped on a mine | −15 |
| Mine went off within 2 tiles | −5 |
| Adjacent to an ally who was hit (suppression) | −2 |
| Saw the keeper reload | +5 |
| Saw the keeper get hit | +5 |

| Per-turn modifier | Δ |
|---|---|
| Wounded | −2 |
| In a machine-gun nest's cone | −2 |
| Ally adjacent | +1 |
| Officer within 2 tiles | +2 |
| Outnumbering (3 or more raiders alive) | +1 |
| Lost track of every threat for 3+ turns | +1 |

### 3.5 Panic and routing

- **S ≤ −60 → panicking.** Utility flips: it flees, maximising distance from known threats, and never shoots.
- A panicking raider that reaches a map edge has **routed**. It leaves the night and pays half scrap.
- **Hysteresis:** if S climbs back above −40 before it reaches the edge, it rejoins the fight.
- **Routed raiders come back next night as shaken veterans.** They start at S = −20 and have +1 HP: harder to kill, easier to break again.

### 3.6 Belief model

Each raider keeps:

- **knownThreats:** last-seen positions with a turn stamp.
- **Updates:** a threat's entry updates when the raider sees it, or when that threat fires (everyone hears gunfire).
- **Decoys:** a seen decoy registers as the keeper. A raider can't tell them apart until the decoy is destroyed or expires.
- **Forgetting:** an entry not refreshed for 6 turns is dropped.
- **Scouts:** they broadcast their beliefs to every raider within 6 tiles.

### 3.7 Personalities (initial values)

| Type | HP | T | ε | Sensitivity | Move | Range | Goes for | Special |
|---|---|---|---|---|---|---|---|---|
| Grunt | 2 | 0 | 3 | 1.0 | 2 | 7 | beacon | — |
| Berserker | 3 | −25 | 6 | 0.5 | 3 | 4 | keeper | — |
| Sniper | 1 | +20 | 3 | 1.3 | 2 | 11 | beacon | +15% accuracy |
| Officer | 3 | +5 | 4 | 0.8 | 2 | 6 | beacon | aura +2/turn to allies within 2 |
| Scout | 1 | +10 | 4 | 1.2 | 3 | 6 | keeper | shares beliefs within 6 tiles |
| Engineer | 2 | 0 | 3 | 1.0 | 2 | 5 | nearest structure | demolishes an adjacent structure (1 turn) |
| Grenadier | 2 | −5 | 4 | 1.0 | 2 | 4 (arc) | keeper | grenade ignores cover bonus, damages walls |

---

## 4. Map and terrain

- **Grid:** square tiles with 8-way movement (diagonals may not cut a blocked corner). Distance is Chebyshev (a diagonal step costs 1).
- **Levels:** hand-made text maps in `levels/` (first one: `ridge.txt`, 28×22, a beacon on a rock-ringed plateau above a ruined town, pines and a frozen pond). One character per tile; the legend is in `core/level.gd`. Ground symbols (snow, road, ice) are cosmetic.
- **View:** isometric, 32×16 diamonds, objects depth-sorted by x+y, camera with pan and zoom. The grid is hidden except for highlighted tiles.
- **Line of sight:** a sampled line between tile centres, blocked by rock and walls; symmetric, and adjacent tiles always see each other.
- **Cover:** comes from the tile you stand on. Crates/sandbags −25% to be hit, ruins/hard cover −45%.
- **Hit chance:** `clamp(0.92 + accuracy − 0.07 × distance − cover, 0.05, 0.95)`. Raiders get ×0.75.

| Terrain | Passable | Blocks LOS | Cover |
|---|---|---|---|
| Open | yes | no | — |
| Rock | no | yes | — |
| Ruins | yes | no | hard |
| Crates / sandbags (buildable) | yes | no | light |
| Wall (buildable) | no | yes | — (hard cover next to it, see open questions) |
| Beacon | yes | no | — |

- **No fixed lanes and no mazing.** Raiders choose their own routes. Walls can shape routes but **may never fully block** the path from the spawn edges to the beacon; placement is refused if they would.
- **Cover cuts both ways.** Raiders use your crates and walls too, so where you build is a real decision.

---

## 5. The keeper

- **Stats:** HP 10, rifle 6 rounds, range 9.
- **2 action points a turn:**
  - move (up to 2 tiles) = 1 AP
  - shoot = 1 AP
  - reload = 1 AP
  - repair an adjacent structure = 2 AP
- **Between nights:** +3 HP and a full rifle. The keeper can be repositioned anywhere during the day.

---

## 6. Buildables (day phase, paid in scrap)

There are deliberately few of them. Each one changes how raiders behave, not only how fast they die.

| Build | Cost | HP | Effect |
|---|---|---|---|
| **Crates** | 5 | 3 | Light cover. Both sides can use it. |
| **Wall segment** | 8 | 6 | Blocks movement and LOS. Can't seal the beacon off. |
| **Machine-gun nest** | 30 | 4 | Auto-fires at one raider in a 60° cone (range 6, 30% hit). Every raider in the cone takes −2 per turn. Its job is pinning, not killing. Raiders treat it as a threat. |
| **Floodlight** | 15 | 2 | Lights a cone (range 5). Lit tiles never count as hidden, so raiders lose their safe spots there. Raiders may shoot it out. |
| **Holo-decoy** | 12 | 1 | Projects the keeper for 3 enemy turns. Raiders that see it believe it's you: they take cover against it and shoot at it. Use it to flank. |
| **Mine** | 10 | — | Hidden. 2 damage to whoever enters, −15 to them, −5 within 2 tiles. |
| **Barbed wire** | 6 | — | Costs +1 to enter; −2 per turn to anyone standing in it. |

**Upgrades** (one tier each to start):

- Machine-gun nest: wider cone
- Floodlight: longer range
- Decoy: lasts 5 turns
- Walls: +HP

---

## 7. Waves and economy

- **Wave preview:** shows the raider types and count of the coming night, e.g. "4 Grunts, 1 Officer, 2 veterans".
- **Rewards:**

| Raider | Kill | Rout |
|---|---|---|
| Grunt | 10 | 5 |
| Berserker, Sniper, Scout, Engineer, Grenadier | 15 | 7 |
| Officer | 25 | 12 |

- **Call early:** starting the night before the build timer runs out pays +10% scrap for that night (if there's a timer; otherwise a flat +5).
- **Starting scrap:** 10. **Day building (M2):** crates only, on open ground within 6 tiles of the beacon; a build can be taken back during the same day for a full refund. The keeper can be placed on any passable tile during the day.
- **Turns (M2):** keeper actions happen at once and cost AP; when the AP run out, or the keeper ends the turn, the 10-tick turn plays out and the AP refill.
- **Boss nights** (every 4th night): a foreman (an officer variant with an aura radius of 3) with a bodyguard squad. It's a puzzle about the meter more than about damage.
- **Escalation:** later nights mix in new types and more veterans, not just more HP.
- **Win:** survive N nights. The first target is 8.

---

## 8. Design principles and non-goals

**Principles**

- The meter is the star. Every new feature should interact with S or with beliefs. If it only changes damage numbers, cut it.
- Few buildables, each with a strong behavioural signature.
- The AI must always be inspectable (see 9).

**Non-goals**

- No fixed lanes or forced mazes.
- No pure stat towers such as slow or poison.
- No large tower catalogue.
- No twitch real-time play: real-time, if it ships, is always pausable.

---

## 9. UI essentials

- The map fills the screen behind a thin overlay UI; pixel art at an integer scale, drawn in Pixelwright and exported to `art/` (one PNG per key; missing keys fall back to placeholder shapes).
- **Meter pip** above each raider: green inside its band, red shaken, blue restless, yellow panicking.
- **Inspector** for the selected raider:
  - meter, band and current mood
  - its last decision, as a list of candidates with Δ, S′ and distance from T
  - the reason it chose what it did
  - events since its last turn
- **AI view toggle:** tints the selected raider's candidate tiles (band / too scared / too comfortable) and outlines its choice.
- **Mobile-friendly:** tap to select, tap again to fire, 44 px buttons.

---

## 10. Technical architecture

**Stack:**

- Godot 4.x (latest stable)
- **GDScript** with static typing everywhere (`var x: int`, typed arrays, `class_name`). Switch to C# only if the AI code gets painful.
- **gdUnit4** for tests
- pixel-perfect 2D settings:
  - stretch mode `canvas_items`, so text and UI render sharp at the window's real resolution (playtest of M0: `viewport` mode at 480×270 made text unreadable)
  - integer scaling
  - nearest-neighbour texture filtering
  - base resolution 640×360 (2× = 720p, 3× = 1080p)

**Core idea:** a **pure, deterministic simulation core** written as plain `RefCounted` classes, with no nodes, scenes or signals in it. The Godot scene tree only *displays* the core state and *forwards* input as commands. The same core runs in-game, in unit tests and headless for balancing.

```
project.godot
core/                     # NO Node, NO scene, NO Input, NO randf(): only injected RNG
  tile_grid.gd            # square tiles, distance, neighbours, LOS, pathing (own BFS)
  level.gd                # parses hand-made level text files
  rng.gd                  # seeded RNG wrapper (RandomNumberGenerator with fixed seed), passed in
  game_state.gd           # all state; to_dict()/from_dict() for saves and replays
  sim.gd                  # step(state, commands) → events; advances 1 tick
  rules.gd                # hit chance, damage, event → stance deltas
  ai/
    stance_ai.gd          # candidates, Δ, band selection → DecisionRecord
    belief.gd             # known threats, decoys, scout sharing, forgetting
    decision_record.gd    # candidates, scores, pick, reason (for inspector + tests)
  structures.gd           # build rules (incl. no-seal check), turret/light/decoy/mine logic
  waves.gd                # composition, spawning, veterans, preview
config/
  balance.json            # every number in this doc lives here, nowhere else
  raiders.json            # personality table (3.7)
game/                     # Godot presentation layer
  main.tscn / main.gd     # owns GameState, runs the tick loop, mode switch (turn / real-time)
  board/                  # iso_view.gd: isometric drawing, depth sort, unit lerps between ticks
  ui/                     # HUD, inspector panel, AI-view overlay, build menu, wave preview
  fx/                     # tracers, floating numbers, screen shake, sound
tests/                    # gdUnit4 suites against core/ only
tools/
  headless_sim.gd         # `godot --headless -s tools/headless_sim.gd -- --games 1000 --seed 1`
```

**Rules**

- **core/ never touches the scene tree.** If a core file needs `Node`, `get_tree()`, `Input`, `randf()` or `Time`, it's in the wrong folder.
- **Determinism:** `sim.step` is deterministic: same state + same commands + same seed → same result. A replay is the seed plus the command log.
- **Presentation is one-way:** `game/` reads state and the event list after each tick and animates it. Visuals may tween between ticks, but they never change state.
- **Decision records:** the AI returns its whole decision record. The inspector shows it and tests assert on it.
- **Config:** all balance numbers are loaded from `config/*.json` at startup, and hot-reloaded in debug builds.
- **Pathing and LOS** live in `core/tile_grid.gd`, not Godot's AStar or physics, so they run headless and deterministically. The isometric view only draws and maps mouse clicks to cells.
- **Working with Claude Code:**
  - `.gd` and `.tscn` files are plain text, so Claude Code can edit them. It can't see the editor, so a human checks layout and visuals.
  - Keep scenes small and build more of the UI in code than usual.
  - Run tests from the CLI: `godot --headless -s addons/gdUnit4/bin/GdUnitCmdTool.gd -a tests`.

---

## 11. Milestones

Each milestone ships with tests and leaves the game playable.

| # | Milestone | Done when |
|---|---|---|
| M0 | **Godot project skeleton:** pixel settings, folder layout, gdUnit4, headless test command, `balance.json` loader | `godot --headless` runs an empty test suite green. |
| M1 | **Port the prototype** to the tick core: grid, LOS, keeper, grunts, sandbags, stance AI, inspector; turn-based mode | Tests: LOS cases; a hit grunt retreats to cover and returns after ≤ 8 turns (80 ticks); the sniper settles at its target and fires from cover. Determinism test passes (same seed + same commands = same game). |
| M2 | **2 AP turns, day/night loop, scrap, wave preview** | A full 3-night run is playable; scrap totals match the rules. |
| M3 | **Routing and veterans** | Panic triggers at −60, hysteresis at −40, a routed raider exits at the edge, veterans spawn next night at S −20. |
| M4 | **Buildables, part 1:** walls (with the no-seal check), machine-gun nest, floodlight, decoy | Decoy test: raiders that saw it aim at it and take cover against it. Floodlight test: lit tiles never count as hidden. Seal test: a wall that would cut every path is refused. |
| M5 | **New raiders:** officer, scout, engineer. Plus a **real-time mode spike** (pausable, 1×/2×) on the same core | Killing the officer drops nearby raiders by 15; a scout's sighting reaches allies within 6 tiles. Real-time mode plays a full night without twitching (commitment works), and a playtest decides the default mode. |
| M6 | **Mines, wire, grenadier, upgrades, boss night, win after 8 nights** | Feature-complete vertical slice. |
| M7 | **Headless balancing** | `tools/headless_sim.gd` runs 1,000 games with `--headless` and writes the metrics in 12 to CSV. |
| M8 | **Pixel art pass, sound, juice** | Looks and feels finished. |

---

## 12. Tuning plan

Run the headless simulator with a simple scripted keeper (greedy best shot, otherwise hold) and, later, a smarter one.

**Metrics to track:**

- rounds per night
- kill : rout ratio
- keeper survival per night
- beacon damage per night
- time raiders spend in each mood
- how often each candidate type is chosen

**First targets:**

- a night lasts 8–15 rounds
- 20–40% of raiders removed by routing
- the scripted keeper survives about 50% of 8-night runs

Tune `balance.json` against these targets, by hand or with a simple search over the values.

---

## 13. Open questions

- Default play mode: turn-based or pausable real-time? To be decided by playtest at M5.
- Final name (see 0).
- Should the raiders' knowledge of threats be visible to the player (fog of war), or only in the inspector?
- Do raiders coordinate at all (a squad meter assigning pin/flank roles), or is everything emergent from shared events?
- Should walls give hard cover to units standing next to them (directional cover), or only block movement and LOS?
- Does the keeper level up between nights, or is all progression through structures?
- Does "routed" count toward clearing the night immediately, or must routed raiders physically leave the map first? (Current answer: they must leave.)
