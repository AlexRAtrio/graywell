# Graywell — design brief, v2

*Working title (see the name notes in `archive/design-v1-turn-based.md`).*

A **top-down, real-time horde defence** game in pixel art, built in **Godot 4**. One keeper and a ring of **automatic** defences hold a beacon against nights of raiders that come by the thousand. Each raider is a tiny, readable humanoid figure. The horde isn't mindless: **fear spreads through it**. Kill enough of them fast, light them up or blow a hole in a column, and a whole flank breaks, routs and tramples back into the ones behind. Breaking the crowd's nerve is the strategy, not only killing it.

References for feel and scale: They Are Billions, Diplomacy is Not an Option, Million Orcs. What they don't have is a horde that can panic.

v1 (turn-based tactics with a per-raider stance meter) is in `archive/design-v1-turn-based.md`. The setting and lore carry over unchanged: Kessa, Relay Beacon 7, the town of Graywell, the Scrapjacks.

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
- **Win:** survive 8 nights until the rescue ship lands.

## 2. The keeper

A hero unit you control directly.

- **Right-click to move.** It **auto-fires** at the nearest raider in range; you never aim. It carries a lantern, which is one of the few lights at night.
- **It can be hurt:** raiders within two tiles go for it instead of the beacon. At 0 HP it goes down and gets back up at the beacon 8 s later. That isn't a loss, but it costs you the keeper at the worst moment.
- **Abilities** on cooldown (keys 1–3 at night, left-click to use):
  - **Flare:** lights an area for 8 s and frightens everyone in it.
  - **Charge:** a dash toward the cursor that bowls over every raider on the way.
  - **Fix:** repairs every building near the keeper by half its HP.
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

Every building works on its own. You choose what and where. Built by day, with drag-to-build for lines.

| Build | Cost | Does |
|---|---|---|
| **Wall** | 2 | Blocks movement. Raiders break it or walk around it (see 3). Funnels the crowd, and density makes fear spread faster. |
| **Gun turret** | 40 | Fires at the nearest raider within 6 tiles, 2 shots/s. |
| **MG nest** | 70 | 10 shots/s within 4.5 tiles. Shreds a packed lane, wasted in the open. |
| **Catapult** | 60 | Lobs a boulder at the densest crowd within 14 tiles (not closer than 3). Everything near the impact dies and is thrown outward, and the crowd around panics. |
| **Floodlight** | 40 | Lights a big pool in the dark; raiders in it keep getting frightened. |
| **Mine** | 15 | Hidden, so it doesn't change routes. Blows up the first raider to step on it, along with everyone nearby. |

Repair by day costs 60% of the price of the missing HP. Selling refunds the value scaled by HP.

## 5. The horde

The swarm's planning and learning are being rebuilt as the Hive (milestone H): see `docs/hive.md`.

### 5.1 Movement and decisions

- Shared **flow fields** steer every raider (see `core/flow_planner.gd`). Raiders follow them, slide along walls and keep apart through a **crowd-density grid**, with no pairwise checks.
- **Every decision is a cost weighing,** re-evaluated all night as fields are re-planned:
  - **Break or bypass:** a structure costs its remaining HP as a detour, scaled by the type's reluctance to break things.
  - **Danger:** deaths and gunfire mark cells as dangerous. Danger fades over about 17 s and costs superlinearly, so a spot where many died is avoided far more than scattered deaths suggest.
- **Personality:** each raider has a caution score from −5 (reckless) to +5 (careful), leaning careful. It decides how much detour they'll take to avoid danger (three bands share fields) and how easily they scare. When a lane turns deadly, the careful ones peel off to other routes while the reckless ones charge on.
- Fleeing raiders run downhill to the nearest map edge and leave there.

### 5.1b Stance, comfort band and utility (v1's stance AI, for a crowd)

Courage doubles as each alien's **stance** (0 terrified to 1 far too comfortable). Each has a **comfort target** T (0.6 plus 0.02 per caution point, lower the longer it has been on the map) and a band of ±0.12.

- **Position values** move the stance every second: known danger at its cell (−0.012 per point, capped), floodlit (−0.03), quiet and dark (+0.03), crowded with its own (up to +0.04). Seeing a building fall or the keeper go down: +0.25 to everyone within 6–8 tiles. The fear events below still apply.
- **Decision**, about once a second: four actions, each predicted over the next ~4 cells of its route: *push on* (direct route), *careful route* (route that avoids danger), *hold back* (step to the darkest, safest cell nearby, slowly) and *charge* (direct, faster, goes for guns and lights, but spends nerve). It keeps the actions whose predicted stance lands inside its band and picks the most **useful** (progress toward the beacon, times speed); if none fits, the one that lands closest to T.
- Panic and rally thresholds sit relative to T, so a desperate alien doesn't break at the first scare. The last few of a night (or everyone left, 100 s after the last spawn) stop weighing and charge.
- **Inspectable:** point at an alien at night to see its stance, band, the four options with predicted stance and utility, and its choice.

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

### 5.3 Alien types

| Type | Look | Role |
|---|---|---|
| Drone | grey-green bug, feelers | The mass. Average courage. |
| Crusher | big, purple, claws | Tough (5 HP), brave, breaks walls rather than walk around. |
| Spitter | long neck, glowing acid sac | Spits at buildings from 5 tiles: generators first, then lights, manned guns, guns. |
| Overseer | tall, magenta crest | Cancels most of the shock around him. Kill him first. |
| Bloater | swollen glowing belly (from night 2) | Paths almost purely through walls and blows them up. |
| **Overlord** | a huge overseer (boss nights) | Never panics, rallies fleeing raiders within 6 tiles. His death sends a wave of fear across the map. |

### 5.4 Nights

- **8 nights** until the rescue ship lands. Waves grow from 500 to 9,500 and stream in from 2–4 edge points over 40 s.
- **Boss nights 4 and 8:** the warlord arrives halfway through with a brute escort.
- **Darkness:** at night you only see what floodlights, the keeper's lantern, the beacon, muzzle flashes, flares and blasts light up.
- By day the map shows the spawn points and the route the bulk of the horde will take, which updates live as you build.

## 6. Map and view

- **Top-down**, square tiles of **16 px**, in a flat colony-sim style. Ground is muted and flat. Rock and walls are merged, outlined blocks; trees are round with soft shadows. A faint build grid shows by day.
- Raiders are pawns generated in code: a round head on a rounded body with one outline, a colour per type, and arms up when panicking. Killed raiders ragdoll (they're thrown, spin, bounce and lie there for 12 s).
- **Level 1, the Graywell pass:** a valley between cliffs with the beacon in the middle. A river with two bridges cuts the east side, and the open west plain has two ruins. It's mostly free ground, so you build the defences yourself.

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

| # | Milestone | State |
|---|---|---|
| R0 | **Spike:** horde on flow fields, density separation, panic spread, humanoid sprites, turrets, walls that reroute, break-or-bypass | Done (PR 5) |
| R1 | **Playable loop:** day building, finite growing nights, scrap, win/lose, how-to-play card, colony-sim style, ragdolls, catapult, danger-aware personalities | Done (PR 5) |
| R2 | **Building matters:** repair, floodlights, mines, cheap walls and drag-build, open designed level, snipers/officers/sappers, tested `FlowPlanner`, balance with simulated players | Done (PR 6) |
| R3 | **Night and the keeper:** darkness and lights, keeper HP and abilities, 8 nights with warlord boss nights, MG nest, scouts, guessed threats, survivor memory, fury, warband tempers, raiders that wreck defences | Done (PR 7) |
| R4 | **Core and the big map:** the simulation in `core/horde_sim.gd` (deterministic, tested); a headless balance tool that plays whole campaigns with several build strategies; a much larger, more complex map with natural barriers, several chokepoints and approaches; upgrades between nights; a night preview with type counts | Done (PR 8) |
| R5 | **The horde adapts** (type mix in R4; in PR 10: massing and charges, feints, spawning shifting to the weakest side, spitter sabotage of generators, a remembered defence marked and targeted): each night's makeup answers your last build, using what the survivors reported. Wall-heavy: more sappers and brutes. Turret-heavy: more snipers. Catapults: looser, more spread-out crowds. Lights: more officers. The night preview says what the horde is bringing and why ("they saw your walls"). | Done (PR 10) |
| R6 | **Economy and the town** (first version in PR 9: generators and power, scrap crates that make noise, stranded survivors, crew as gunners or night repairers): scavenging runs by day (send the keeper or survivors out to a marked spot for scrap, risking an early raid); survivors you rescue on the map and assign as gunners (a manned turret fires faster), repairers (fix by night) or scouts (reveal the spawn points' tempers); a power budget from a generator that floodlights and the MG draw on, so lighting is a choice | First version (PR 9) |
| R7 | **Weather and terrain:** a weather per night, shown by day. Fog: guns, catapults and the keeper reach 35% less, lights 30% dimmer, scouts see half as far, the swarm guesses gun positions 2.5× worse. Rain: aliens 15% slower, lights dimmer. Snow: everyone slower and the river freezes, open to crossing everywhere. Bridges can be blown (B, any time, or Sell by day; 20 scrap; whoever is on them drowns) and rebuilt by day (Repair, 60). Still to do: gates | First version in PR 11 |
| R8 | **Feel:** synthesized sound (gunfire, MG, impacts, crashes, swarm screech, horn, dawn chime, place/sell/click), screen shake, hit flashes, title and game-over screens (R4); in PR 12: building sprites drawn in code (gun pits, MG bunker, floodlight mast, generator, catapult frame, beacon mast), music made at start-up (wintry day pad with bells; night drone and heartbeat, war drums that rise as the swarm nears the beacon), ambience (swarm chitter by how many are near the camera, rain, wind). Still to do: recorded sound assets if we want them | First version in PR 12 |
| R9 | **UI redesign:** one consistent look for every panel (day panel, tool bar, messages, help, inspector), drawn in the game's pixel style instead of Godot's default theme; a proper HUD (beacon HP, night, scrap, power, crew, weather) that reads at a glance; tool bar with icons, costs and hotkeys; tooltips on hover for buildings, upgrades and aliens; message log that can be scrolled back; readable at 640x360 and scaled up Done in PR 13: `game/rts/ui/game_hud.gd` and a pixel icon set (`ui_icons.gd`); unblurred text; top bar with beacon and keeper health bars; icon tool bar with costs, hotkeys and tooltips; abilities with cooldowns at night; fading message feed plus a scrollable log (L); a Tonight panel with alien sprites; building tooltips; help as a scrollable card. After the first playtest: the alien inspector became a HUD card (and buildings got one); a title screen with a map choice, lore slides, first-time tips that point at what they explain, and a 10-topic manual; a second map (the Drowned City); keeper and crew upgrades; light now matters for aim (70% hits in the dark, all in light; catapults aim into flares); the overlord is three times the size and roars to rally the swarm; the swarm is bolder each night and from night 3 dams at the edge of a kill zone then rushes it or goes round; scrap income cut by about 40% | First version in PR 13 |
| R10 | **Quality of life:** save and load (by day, one slot plus an autosave each dawn); a record of past runs (nights held, kills, date) and best results on the title screen; endless mode (after night 8 the nights keep coming, bigger each time, with a score); settings (volume for sound and music, game speed default, screen shake on/off); restart and quit from a pause menu | Built: a saved slot plus a dawn autosave (Continue on the title, Back to this dawn and Retry from dawn); runs recorded with the best per map on the title; after the landing, Keep going (endless): +900 a night, an overlord every other night, score = kills + 500 a night; Esc menu with save, load, settings (sound, music, speed, shake, tips), manual, restart and quit |
| R11 | **Release builds:** export presets and a build script for a web build (HTML5, playable in the browser on itch.io), a Windows download and a macOS download (universal app for Intel and Apple Silicon, unsigned, so the itch page explains right-click > Open on first launch); an itch.io page with all three; check the web build's frame rate with thousands of aliens and lower the cap or effects there if needed | |
| T1 | **Touch controls (phones and tablets):** tap to build (drag a wall to draw it, lift on the tool bar to cancel), press and hold to move the keeper or man a gun, two fingers to pan, pinch to zoom; at night tap for the ability and one finger pans; a menu button for Esc; touch hints, tips and manual page; Show FPS setting; a card asking to turn the phone sideways. On for phones, touch browsers, any touch tap, or `--touch` (`play.ps1 -Touch`, mouse as one finger). Code: `game/rts/touch_input.gd` | Built, awaiting playtest. Not yet: bigger top-bar buttons, a mobile frame-rate check with thousands of aliens |

## 10. Open questions

- Does the keeper need manual targeting at all, or is auto-fire plus abilities enough?
- Should defences cost upkeep (scrap per night) to stop endless turret carpets?
- How many raiders on screen does the fear system need to feel right: hundreds or thousands?
