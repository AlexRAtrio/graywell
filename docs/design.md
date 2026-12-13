# Graywell — design brief, v2

*Working title (see the name notes in `design-v1-turn-based.md`).*

A **top-down, real-time horde defence** game in pixel art, built in **Godot 4**. One keeper and a ring of **automatic** defences hold a beacon against nights of raiders that come by the thousand. Each raider is a tiny, readable humanoid figure. The horde isn't mindless: **fear spreads through it**. Kill enough of them fast, light them up or blow a hole in a column, and a whole flank breaks, routs and tramples back into the ones behind. Breaking the crowd's nerve is the strategy, not only killing it.

References for feel and scale: They Are Billions, Diplomacy is Not an Option, Million Orcs. What they don't have is a horde that can panic.

v1 (turn-based tactics with a per-raider stance meter) is in `design-v1-turn-based.md`. The setting and lore carry over unchanged: Kessa, Relay Beacon 7, the town of Graywell, the Scrapjacks.

---

## 1. Core loop

```
DAY (build, paused clock)              NIGHT (real time, pausable, 1× / 2×)
─────────────────────────              ───────────────────────────────────────────
see the night preview            →     the horde arrives from the map edges, in streams
spend scrap on defences                defences fire on their own
move the keeper anywhere               you steer the keeper and use its abilities
start the night                        fear ripples through the crowd; flanks rout
                                       night ends when no raider is left on the map
```

- **Real time, always pausable.** Space pauses; you can give orders while paused. No twitch play.
- **Scrap** from every kill and from loot a routing raider drops. Spent by day.
- **Lose:** the beacon core reaches 0 HP. The keeper going down is not a loss: it respawns at the beacon after a delay, which costs you its firepower at the worst moment.
- **Win:** survive N nights until the ship lands (first target: 8).

## 2. The keeper

A hero unit you control directly.

- **Right-click to move** (pathing on the flow-field grid). It **auto-fires** at the nearest raider in range; you never aim.
- HP, a rifle with a fire rate, range and a reload pause.
- **Abilities** on cooldown, each aimed at the horde's nerve, not only its HP. First set:
  - **Flare:** lights an area for 10 s. Raiders in light are visible to every defence and feel exposed (fear up).
  - **Charge:** a short rush and a shout. Raiders in a cone panic if their courage is already low.
  - **Repair:** channel to heal a structure.
- The keeper is a strong unit, not an army: it plugs gaps and turns a wavering flank into a rout.

## 3. Building: you control the flow

Building is the main lever of the game. The horde always takes the shortest open path to the beacon, so **every wall you place reroutes thousands of raiders at once** (the shared flow field is rebuilt). You decide where the crowd goes, where it bunches up, and which turrets it has to walk past.

- **Mazing is allowed and encouraged.** Long funnels past turrets, choke points under a floodlight, a detour across the ice.
- **Density is a weapon.** Fear spreads through crowd cells, so a packed funnel breaks far more easily than a loose crowd. A kill zone is where you squeeze the horde and then scare it.
- **Everything you place can be destroyed:** walls, turrets, lights, mines. Each has HP; raiders hit what stands in their way, and you repair or rebuild it.
- **Break or bypass** is the horde's decision, made like its others, as a weighing of costs: in the flow field a structure counts as a detour of *(its remaining HP × the raider type's reluctance to break things)* tiles. A strong wall with a short way round gets walked around; a weak one, or one with a long detour, gets broken. As a wall loses HP the balance tips and more of the crowd commits to it. Brutes and sappers have a low reluctance, so they break what grunts would avoid; fleeing raiders never stop to break anything. Later inputs to the same cost: crowd pressure (a long queue on the detour makes breaking more attractive) and courage.
- **Sealing the beacon off is allowed:** the horde then picks the cheapest point in your ring and breaks through there, so a full ring is a commitment to defend it.
- **When to build:** mostly by day, with the clock stopped. At night you can still build, repair and sell while paused, at a higher price, to patch a breach or open a new funnel mid-wave.

## 4. Defences (automatic)

Every building works on its own: **it shoots at rate X at targets inside radius Y.** You choose what and where.

| Build | Does | Nerve effect |
|---|---|---|
| **Wall** | Blocks movement. Raiders break it or walk around it (see 3). | None. It funnels the crowd into kill zones, which makes fear spread faster (density). |
| **Gun turret** | Fires at the nearest raider in radius, at a fixed rate. | Each kill scares raiders around the victim. |
| **Machine-gun nest** | Fast, inaccurate, sweeps the densest spot in its radius. | Suppression: raiders inside its radius gain fear every second. |
| **Floodlight** | Lights a radius. No damage. | Lit raiders gain fear; defences get more range on lit targets. |
| **Mortar** | Slow, big splash at long range, prefers clusters. | A hit causes a burst of fear around the impact. |
| **Mine field** | Hidden, single use. | Big fear burst; crowds avoid the spot afterwards. |

Upgrades (rate, radius, HP) by day. Every defence has HP and can be destroyed (see 3).

## 5. The horde

### 5.1 Movement

- One **flow field** per goal (the beacon; later also structures and the keeper) steers every raider. Raiders follow it, slide along walls and keep apart through a **crowd-density grid**, with no pairwise checks.
- When a wall blocks the way, the field routes around it; if there's no way round, the front ranks attack the wall.

### 5.2 Fear (the core system)

Each raider has a **courage** value. It drops from:

- a raider dying nearby (the closer, the more), being hit, explosions, being lit, suppression from a machine-gun nest
- seeing others run: **panic is contagious**, scaled by how many panicking raiders are in the same crowd cell

and recovers slowly when nothing bad is happening, faster near an officer.

- Below a threshold the raider **panics**: it turns and runs back along the flow field (away from the goal), pushes through the crowd and spreads fear as it goes.
- A panicking raider that reaches the edge has **routed**: it leaves the night and drops loot (half scrap).
- Above a second, higher threshold it **rallies** and turns back (hysteresis, as in v1).
- **Visible:** panicking raiders change colour and pose, so you see a rout ripple through the crowd.

This is v1's stance meter moved from the individual to the crowd: individual values, but they spread through local density, which is cheap to compute for tens of thousands of raiders.

### 5.3 Raider types

Few, readable at a glance by silhouette and colour, each changing how fear moves:

| Type | Look | Role |
|---|---|---|
| Grunt | small figure, drab coat | The mass. Average courage. |
| Brute | bigger, red | Tough and brave. Its courage props up those around it. |
| Sniper | thin, long rifle | Stays back and shoots the keeper and the floodlights. |
| Officer | figure with a banner | Aura: nearby raiders recover courage faster. Killing it is a fear burst. |
| Sapper | carries a charge | Runs for walls and blows them up. |

### 5.4 Nights

- The night preview lists types and rough counts ("~1,800 grunts, 40 brutes, 3 officers") and where they come from.
- Raiders arrive in **streams** from a few edge points over the first minutes, so the flow is readable.
- Night 1 is a few hundred; later nights reach thousands. Boss nights every 4th: a warlord with a large aura.

## 6. Map and view

- **Top-down**, square tiles of **16 px**, pixel art. Raider sprites about 6×8 px with a 2–4 frame walk cycle, readable as little humanoids.
- Hand-made level files (`levels/`) as in v1: the ridge with the beacon, the dead town, pines, a frozen pond.
- Terrain: open, road (faster), ice (slippery, slower to turn), rock and buildings (block), pines (slow, block sight of defences).

## 7. Economy

- Starting scrap, plus scrap per kill by type, plus loot from routs.
- Day: build, upgrade, repair, sell (full refund the same day).

## 8. Technical architecture

**Stack:** Godot 4.x, GDScript with static typing, gdUnit4, pixel-perfect 2D (`canvas_items`, integer scaling, nearest filtering, base 640×360).

**Core idea (unchanged from v1):** a **pure, deterministic simulation core** in plain `RefCounted` classes, with a fixed tick (10 ticks per second). The scene tree only displays core state and forwards input as commands. The same core runs in game, in tests and headless for balancing.

**Horde at scale:**

- Data-oriented: raiders are rows in packed arrays (`PackedVector2Array` positions, `PackedFloat32Array` courage, `PackedByteArray` type and state), not objects or nodes.
- Shared flow fields per goal and per break-reluctance group, built with Dijkstra over a static neighbour table. Rebuilt when something is built or destroyed, and when a structure loses a fifth of its HP: about 25 ms for two fields on a 96×64 map in GDScript.
- Crowd-density and fear-density grids, updated incrementally as raiders change cell.
- Updates are **time-sliced**: a tick updates the whole horde, spread over the frames between ticks; drawing interpolates.
- Drawn with one `MultiMeshInstance2D` per raider type, with per-instance colour and animation frame.
- Budget measured in the GDScript spike: 20,000 raiders at 60 FPS, 40,000 at about 30. If later features need more headroom, the horde step moves to C# or a native GDExtension behind the same interface.

**Rules:** core/ never touches the scene tree; same seed + same commands = same game; all balance numbers live in `config/*.json`, hot-reloaded in debug builds.

## 9. Milestones

Each milestone ships with tests and leaves the game playable; Àlex playtests each one before merging.

| # | Milestone | Done when |
|---|---|---|
| R0 | **Spike** (done): horde on a flow field, density separation, panic spread, top-down, humanoid sprites, automatic turrets, walls that reroute the horde live, destructible structures with break-or-bypass | 10,000 raiders at 60 FPS; turrets kill, kills scare, walls reroute, a sealed ring gets broken at its weakest point. |
| R1 | **Horde core:** move the spike into a deterministic `core/horde.gd` with tests; top-down level renderer with art; keeper movement and auto-fire | Determinism test; a scare test (a kill makes neighbours' courage drop; a rout reaches the edge). |
| R2 | **Defences and the day phase:** walls (no-seal check), gun turret, floodlight; scrap, building, selling; night preview | A full 3-night run plays; scrap totals add up. |
| R3 | **Fear in full:** contagion, routing with loot, rallying, officers; panic visible in the sprites | A killed officer starts a measurable rout in a test crowd. |
| R4 | **More defences and types:** machine-gun nest, mortar, mines; brute, sniper, sapper; keeper abilities | Each new piece has a behaviour test. |
| R5 | **Nights 1–8, boss nights, balance tooling** | Headless runs of whole nights produce stats. |
| R6 | **Art, sound, juice** | Looks and feels finished. |

## 10. Open questions

- Does the keeper need manual targeting at all, or is auto-fire plus abilities enough?
- Should defences cost upkeep (scrap per night) to stop endless turret carpets?
- How many raiders on screen does the fear system need to feel right: hundreds or thousands?
