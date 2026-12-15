# The Hive: the swarm's mind

The Hive overhaul (milestone H) turns the swarm from a crowd that reacts into
an enemy that plans, learns across nights and changes its plan within seconds
when it fails. The full plan, with the reasoning, is the "Graywell: the Hive
overhaul" doc in the project; this file tracks what is in the code.

## Layers

| Layer | Holds a goal for | Code | Status |
| --- | --- | --- | --- |
| Hive memory | the whole run | `core/hive/memory.gd` | H1 (done) |
| Director | a night | `core/hive/director.gd` | H2 |
| Doctrine playbook | a few minutes | `PLAYBOOK` in `core/hive/director.gd` | H2 (data files later) |
| Squads | one task | `director.squads` | H2 |
| Aliens | about a second | `core/horde_sim.gd` (stance AI, fear, routes) | kept |

Today (H2) the Hive is:

- `core/hive/hive.gd`: the facade HordeSim owns (`sim.hive`). Hooks:
  `plan_night`, `night_started`, `tick`, `spawn`, `alien_lost`,
  `night_ended`. `note()` logs each move (charge, pivot, commit, storm, ...)
  to `hive.log`; `snapshot()` summarises the Hive's state for tools.
- `core/hive/intel.gd`: what it knows of your base, tonight's unit mix, its
  marked target, scout reports.
- `core/hive/director.gd`: the night's plan. At dawn it scores the 12
  sectors (0 = north, clockwise) and picks a doctrine (probe, probe and
  exploit, hammer, pincer), whose tell shows in the night preview, and moves
  spawn points to the edge behind the planned sectors. At dusk it builds the
  doctrine's squads and holds the rest of the wave in reserve: aliens only
  enter when a squad is released, in bursts, so nights have lulls and surges.
  Squads march to a staging point out of range, then attack on arrival,
  when massed, or in sync with another squad.

Attack lanes: an attacking squad follows its own lane into its sector. Walls
in the lane are broken rather than walked round, and leaving the lane costs,
so it comes straight in on its side instead of circling the base under the
guns to the cheapest gap. Sectors are scored the same way (rays across each
lane).

Same-night pivots: every 2 s each attacking squad is scored. When it has
lost a lot and gained under 2 tiles, it changes plan at once. Walls in the
way (first time): a breakers squad of crushers and bloaters. Otherwise two
scout parties run for two other sides, well apart, while the rest head round
out of range for the likelier one. After a short look (or 10 s) the squad,
backed by the reserve, strikes where the scouts bled least, at a run. A second
squad failing meanwhile waits on the same scouts. After three changes of
plan it just hits the weakest side. Each step gets a callout and an arrow
(thin and pale for scouts, thick and orange for the strike). A failed spot
is marked as a killbox the planner avoids.

- `core/hive/memory.gd` (H1): what it has learned across nights, saved
  with the game. See "Hive memory" below.

Modules reach the sim through a weak reference, so sim and Hive free each
other (tested). HordeSim keeps thin forwards (`bands` is now `director.squads`, `marked`,
`_intel_share`).

## Hive memory (H1)

`hive.memory` (class `HiveMemory`) remembers the run. It learns from
evidence only: what scouts saw (weighted by how much got home at dawn),
where aliens died, which buildings it hurt or broke, where mines went off,
what the keeper did. It never reads your base directly, and it never changes
what the swarm does; the Director (H2) reads it.

- Base model: 12 sectors round the beacon (0 = north, clockwise, 30 deg
  each, up to 32 tiles out). Per sector: `fire` (kills a second of the guns
  it saw that reach the sector's middle line), `reach` (how far out they
  bite), `walls` and `wall_hp` (wall layers and HP on the cheapest of three
  lines in), `light`, `mines`, `kill_rate` (dead per alien-minute there),
  `conf` (0..1) and `seen` (night of last news). Confidence fades 15% a
  night without news, and drops when the scouts see something changed.
- Attempts: `record_attempt({night, doctrine, sector, spent, damage, depth,
  breached})`, `outcomes(doctrine)`. Each keeps the sector as believed then
  (`profile`). Until the Director records its own, every sector the
  squads attacked or hurt is recorded as an `assault` at dawn.
- Habits: `habits()`: does the keeper run to the first attack and how
  fast, flares a night and how early, whether you build up where it hit you
  (`reinforces_hit`, > 1 yes), repair volume, where the keeper spends the
  night.
- Debrief: `debrief_lines` (Tried / Concluded / Remembers), shown at dawn as
  "What the Hive learned", in the F9 panel, and by the arena (`debrief=1`).
- Saved as `save_state()["hive_memory"]`; older saves load with a blank
  memory.

## The scripted swarm (title screen: SWARM AI > Scripted)

`core/hive/scripted.gd` (`HiveScripted`, picked by `HordeSim.scripted_ai`,
set from the title screen's switch, kept in saves; arena `ai=scripted`)
replaces the Director's decisions with five hand-crafted strategies:
Flood (four sides at once), Spearhead (all massed on one side), Pincer (two
opposite sides together), Siege (brutes and sappers first, the rest 10 s
behind) and Feint (a small push, the real one opposite 8 s later). The night
opens with one at random and switches to another every 30-45 s; the wave is
split over four strategies, the last takes what's left. Squads that haven't
attacked yet turn for the new side; squads already fighting keep fighting.
Every switch is a message plus an orange arrow.

No sector scoring, pivots, scouts, breach pushes or learning. Attackers come
straight in on their bearing and smash what's in the way (`lane()` with a
steep cost for leaving the straight line) instead of hunting for a gap.

## The arena

Scripted bases play whole campaigns against the swarm, headless:

    godot --headless --path . -s tools/arena/arena.gd -- bots=turtle,killbox,spread,maze nights=8 seeds=1

Bases (`tools/arena/bots.gd`): `turtle` (two closed wall rings), `killbox`
(one gap, mines, guns behind), `spread` (a loose ring of mixed defences),
`maze` (two rings with gaps on opposite sides). The beacon is restored each
dawn (`immortal=1`), so every night is measured.

Per night: beacon damage, seconds to the first breach, buildings lost, aliens
killed per building lost (`cost`, lower is a smarter swarm), the Hive's moves,
how many sides it attacked from, the doctrine, and a checksum of the end state (same code
and seed, same number). Results also go to `user://arena.json` (`out=`).

Each H PR should report the arena before and after.

## Debug view

F9 in game: the danger the Hive knows (red cells), its memory of your base
(a wedge per sector round the beacon: red is deadly, solid is sure, with
confidence, fire F and wall layers W), the last dawn debrief and the keeper's
habits, tonight's doctrine and reserve, each squad's entry, route, staging
point and state, the spots where it failed, its target, and tonight's moves.
