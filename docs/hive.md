# The Hive: the swarm's mind

The Hive overhaul (milestone H) turns the swarm from a crowd that reacts into
an enemy that plans, learns across nights and changes its plan within seconds
when it fails. The full plan, with the reasoning, is the "Graywell: the Hive
overhaul" doc in the project; this file tracks what is in the code.

## Layers

| Layer | Holds a goal for | Code | Status |
| --- | --- | --- | --- |
| Hive memory | the whole run | `core/hive/memory.gd` | H1 |
| Director | a night | `core/hive/director.gd` | H2 |
| Doctrine playbook | a few minutes | `core/hive/doctrines/` (data) | H2+ |
| Squads | one task | `core/hive/warbands.gd` (today's warbands) | H2 replaces |
| Aliens | about a second | `core/horde_sim.gd` (stance AI, fear, routes) | kept |

Today (H0) the Hive is:

- `core/hive/hive.gd`: the facade HordeSim owns (`sim.hive`). Hooks:
  `plan_night`, `night_started`, `tick`, `alien_lost`, `night_ended`,
  `pick_band`. `note()` logs each move (charge, regroup, come again, shift)
  to `hive.log`; `snapshot()` summarises the Hive's state for tools.
- `core/hive/intel.gd`: what it knows of your base, tonight's unit mix, its
  marked target, scout reports.
- `core/hive/warbands.gd`: staging, charging, feints, regrouping, spawn drift.

Modules reach the sim through a weak reference, so sim and Hive free each
other (tested). HordeSim keeps thin forwards (`bands`, `marked`,
`_intel_share`, `_update_bands`, ...) so the game and tests didn't change.

## The arena

Scripted bases play whole campaigns against the swarm, headless:

    godot --headless --path . -s tools/arena/arena.gd -- bots=turtle,killbox,spread,maze nights=8 seeds=1

Bases (`tools/arena/bots.gd`): `turtle` (two closed wall rings), `killbox`
(one gap, mines, guns behind), `spread` (a loose ring of mixed defences),
`maze` (two rings with gaps on opposite sides). The beacon is restored each
dawn (`immortal=1`), so every night is measured.

Per night: beacon damage, seconds to the first breach, buildings lost, aliens
killed per building lost (`cost`, lower is a smarter swarm), the Hive's moves,
how many sides it attacked from, and a checksum of the end state (same code
and seed, same number). Results also go to `user://arena.json` (`out=`).

Each H PR should report the arena before and after.

## Debug view

F9 in game: the danger the Hive knows (red cells), each warband's spawn,
staging point, flank and killbox, its target, and tonight's moves.
