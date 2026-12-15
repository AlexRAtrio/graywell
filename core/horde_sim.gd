class_name HordeSim
extends RefCounted
## The horde simulation: raiders, structures, the keeper, nights and scrap.
## Plain data and logic, no scene tree, so it runs the same in the game, in
## tests and in headless balance runs. Seeded: the same seed and the same
## commands give the same game. The game node (game/rts/horde_game.gd) draws
## it, feeds it input, and drains `messages` and `deaths` every frame.

const FlowPlannerScript := preload("res://core/flow_planner.gd")
const MAP_W := 128
const MAP_H := 88
const NIGHTS := 8
const WAVE_SIZE: Array[int] = [500, 1500, 3000, 4000, 5500, 7000, 8500, 9500]
# Boss nights: halfway through the wave a warlord arrives with a brute escort.
# He never panics, rallies fleeing raiders round him, and his death breaks
# the horde's nerve far and wide.
const BOSS_NIGHTS: Array[int] = [4, 8]
const WARLORD_HP := 150
const WARLORD_RALLY := 6.0        # tiles
const WARLORD_SCRAP := 60
# The overlord's roar: every ROAR_EVERY seconds, aliens within ROAR_RADIUS
# stop running and go furious. It also tears through walls.
const ROAR_EVERY := 14.0
const ROAR_RADIUS := 10.0
const ROAR_FURY := 5.0
const WARLORD_DPS := 15.0
const WAVE_SECONDS := 40.0     # how long a night's spawning lasts
const SPAWN_POINTS: Array[int] = [2, 2, 3, 3, 3, 4, 4, 4]
const CAPACITY := 10000
const CREW_NAMES: Array[String] = ["Mara", "Oskar", "Ines", "Tomas", "Yuki", "Dario", "Leni", "Bram",
	"Sofi", "Arno", "Kaya", "Emil", "Noor", "Pavel", "Rhea", "Jonas", "Ilse", "Teo", "Vera", "Milo",
	"Ada", "Rafa", "Greta", "Sami"]
# Endless mode, past night 8: each night brings ENDLESS_GROWTH more, and an
# overlord comes every other night.
const ENDLESS_GROWTH := 900
const ENDLESS_MAX := 16000
const SCORE_PER_NIGHT := 500
const SIM_HZ := 10.0
const SLICES := 6
const SPEED := 1.4
const FLEE_SPEED := 2.2
const BUCKET := 0.5
const CROWD := 2
const PUSH := 0.35
const SHOCK_PER_DEATH := 0.9
const SHOCK_DECAY := 0.80
const SHOCK_FEAR := 0.7
const CONTAGION := 0.07
const RECOVER := 0.05
const PANIC_AT := 0.2
const RALLY_AT := 0.6
# Raider types: grunt, brute, sniper, officer (rows of art/horde.png).
# Raider types: grunt, brute, sniper, officer, sapper (rows of the pawn atlas).
# Snipers shoot buildings from range; officers steady the crowd round them;
# sappers head for walls and blow themselves up against them (from night 2).
const TYPE_WEIGHT := [0.84, 0.07, 0.05, 0.02, 0.02]
const TYPE_FEAR := [1.0, 0.4, 1.2, 0.3, 0.8]
const TYPE_HP := [1, 5, 1, 3, 2]
const TYPE_SCRAP := [0.1, 0.5, 0.25, 0.9, 0.45]
const SNIPER_RANGE := 5.0
const SNIPER_DAMAGE := 4.0
const SNIPER_CHANCE := 0.08      # per sim step: chance a sniper takes a shot
const OFFICER_CALM := 0.6        # share of the shock an officer cancels round him
const SAPPER_DAMAGE := 70.0
const SAPPER_RADIUS := 1.6
const DAWN_SCRAP := 60         # paid at dawn, plus DAWN_SCRAP_PER_NIGHT per night survived
const DAWN_SCRAP_PER_NIGHT := 20
const TYPE_FIELD := [0, 1, 0, 0, 2]
const FIELD_BREAK_MULT := [1.0, 0.25, 0.03]
const TYPE_DPS := [1.0, 4.0, 0.5, 1.0, 0.0]
const BREAK_COST := 0.2
const REPATH_SECONDS := 1.5
# Personality: each raider gets a caution score from -5 (reckless) to +5
# (careful). It sets how many tiles of detour they'd walk to avoid one unit of
# danger, and how easily they scare. Raiders share one flow field per
# (break group, caution band), re-planned all night as the danger map changes.
const CAUTION_BANDS := [-5, -2, 2, 5]      # band edges: reckless, steady, careful
const BAND_DANGER_WEIGHT := [0.0, 1.0, 3.0]
const CAUTION_FEAR := 0.08                 # fear multiplier per caution point
const DANGER_PER_DEATH := 2.5
const DANGER_PER_SHOT := 0.15              # cells a shooter fires into get warier
const DANGER_DECAY := 0.96                 # per second (half-life ~17 s)
const REPLAN_FRAMES := 12
# What the horde works out without seeing it. A kill marks the probable reach
# of the gun that fired (its position guessed to within a couple of tiles);
# a catapult strike or a mine marks the whole neighbourhood.
const THREAT_PER_KILL := 0.25
const THREAT_GUESS := 1.5          # tiles of error in where they think the gun is
const THREAT_BLAST := 1.2
# Scouts: fast, careful raiders sent at dusk and every SCOUT_EVERY seconds.
# Every defence they see gets marked for the whole horde; near the beacon
# they turn back.
const SCOUTS := 3
const SCOUT_EVERY := 20.0
const SCOUT_SPEED := 2.6
const SCOUT_SIGHT := 7.0
const SCOUT_TURN_BACK := 5         # steps from the beacon
const THREAT_SEEN := 0.8
# Pressing on: when a blast tears into a group, sometimes the survivors around
# it get furious instead of scared. The chance rises with how bloody it was
# and with how reckless each one is. Furious raiders feel no fear, ignore
# danger and push on through that same spot for FURY_SECONDS, a little faster.
const FURY_CHANCE := 0.5
const FURY_RADIUS := 4.5
const FURY_SECONDS := 9.0
const FURY_SPEED := 1.2
# Variety: each spawn point's warband gets a temperament for the night
# (-3 bloodthirsty .. +2 wary), shifting its raiders' caution; each raider
# also has its own pace.
const TEMPER_MIN := -3
const TEMPER_MAX := 2
const PACE_MIN := 0.8
const PACE_MAX := 1.3
# Aggression: raiders with caution at or below AGGRO_CAUTION (on 0..10) who
# pass within LURE_RANGE tiles of a gun, catapult or light go and wreck it.
const AGGRO_CAUTION := 4
const LURE_RANGE := 2.5
# Impatience: a raider loses a point of caution on average every this many
# seconds it spends on the map, so careful ones don't dither forever between
# routes; they grow bolder the longer the night drags on.
const IMPATIENCE_SECONDS := 6.0
# Upgrades bought by day, for everything of that kind, old and new.
# Each has a price per level and up to `max` levels.
const UPGRADES := {
	"range": {"label": "Gun range +1", "cost": [60, 100, 150], "max": 3},
	"rate": {"label": "Gun fire rate +25%", "cost": [80, 130, 190], "max": 3},
	"walls": {"label": "Wall HP +50%", "cost": [40, 70, 110], "max": 3},
	"catapult": {"label": "Catapult reload +30%", "cost": [70, 120, 180], "max": 3},
	"k_gun": {"label": "Keeper rifle: faster, further", "cost": [50, 90, 140], "max": 3, "keeper": true},
	"k_speed": {"label": "Keeper boots +20% speed", "cost": [40, 70, 110], "max": 3, "keeper": true},
	"k_armour": {"label": "Keeper armour +50% health", "cost": [50, 90, 140], "max": 3, "keeper": true},
	"k_morale": {"label": "Crew morale: gunners and repairs faster", "cost": [60, 100, 150], "max": 3, "keeper": true},
}
# The adaptive horde: each night's makeup answers what it knows of your
# defences. How much it adapts grows with what last night's survivors told it.
const ADAPT_BASE := 0.4
const TYPE_NAMES := ["drones", "crushers", "spitters", "overseers", "bloaters"]
# Power: the beacon gives BEACON_POWER, each generator its "power". Lights and
# MG nests draw POWER_USE each; when demand is over supply, the ones nearest
# the beacon stay on and the rest go dark (no light, no fire).
const BEACON_POWER := 4
const POWER_USE := {"light": 2, "mg": 2}
# Scavenging: scrap caches appear around the map each dawn, worth more the
# further out they are. The keeper picks one up by walking onto it, but the
# noise draws NOISE_PER_CACHE more of the wave that night per cache.
const CACHES_PER_DAY := 4
const CACHE_SCRAP_MIN := 30
const CACHE_SCRAP_PER_TILE := 1.5
const NOISE_PER_CACHE := 0.08
# Survivors stranded on the map; the keeper rescues them by walking up to them.
const SURVIVORS_PER_DAY := 1
# The day: DAY_HOURS of daylight. Walking costs an hour per TILES_PER_HOUR
# tiles (the keeper is quick by day); salvaging a wreck or burning a nest
# costs SITE_HOURS more. Crew can go instead, at a risk.
const DAY_HOURS := 12.0
const TILES_PER_HOUR := 16.0
const DAY_WALK := 12.0                 # tiles per second by day
const SITE_HOURS := {"wreck": 2.0, "nest": 2.0}
const NEST_CUT := 0.15                 # each nest burned: this much less of tonight's wave
const EXPEDITION_RISK := {"cache": 0.1, "wreck": 0.2, "nest": 0.35}
const EXPEDITION_RISK_PER_TILE := 0.003
const WRECK_SCRAP := 90
# Dawn events: one each morning from day 2, a choice with a trade-off.
# Each option: [label, scrap cost, effect id]. Effects are in _apply_event.
const EVENTS := {
	"trader": {"title": "A trader's rover", "text": "A battered rover rolls up to the wall. The trader wants scrap and has things to sell.",
		"options": [["Buy shells (-60): gun rate +1", 60, "rate"], ["Sell spare parts: +70 scrap, -3 h", 0, "sell_parts"], ["Wave them off", 0, ""]]},
	"refugees": {"title": "Refugees on the ridge", "text": "A family signals from the ridge. Taking them in means noise and lights on the road.",
		"options": [["Take them in: +2 crew, +15% aliens tonight", 0, "refugees"], ["Point them to the ship", 0, ""]]},
	"forecast": {"title": "Weather report", "text": "The beacon's sensors read tonight's weather. A flare into the clouds could change it.",
		"options": [["Seed the clouds (-40): new weather", 40, "reroll"], ["Leave it", 0, ""]]},
	"prisoner": {"title": "A wounded scout", "text": "One of their scouts lies by the wall, too hurt to run. It has seen your defences.",
		"options": [["Finish it: they learn half as much", 0, "silence"], ["Let it crawl home: +2 h of daylight", 0, "release"]]},
	"map": {"title": "A survivor's map", "text": "Scrawled on a crate: a supply dump out past the ruins. Big, and loud to open.",
		"options": [["Mark it: a 200 scrap cache", 0, "dump"], ["Ignore it", 0, ""]]},
	"feast": {"title": "Low spirits", "text": "The crew are tired and scared. A proper meal would help.",
		"options": [["Hold a feast (-50): crew morale +1", 50, "feast"], ["Not tonight", 0, ""]]},
}
# Crew: a gunner mans a gun (fire rate x GUNNER_RATE; dies if the gun falls).
# Crew who aren't manning a gun repair at night: REPAIR_RATE HP/s each, to the
# most damaged building.
const GUNNER_RATE := 1.6
# --- Weather (R7): each night has one, shown in the day preview ------------------
# range: guns, catapults and the keeper; light: floodlight and flare radius;
# speed: aliens; keeper: the keeper's walk; guess: how far off the swarm's
# guess of where a gun is (fog hides muzzle flashes); sight: scouts.
const WEATHER := {
	"clear": {"range": 1.0, "light": 1.0, "speed": 1.0, "keeper": 1.0, "guess": 1.0, "sight": 1.0,
		"text": "Clear night."},
	"fog": {"range": 0.65, "light": 0.7, "speed": 1.0, "keeper": 1.0, "guess": 1.5, "sight": 0.5,
		"text": "Fog: shorter range, dim lights. They see little."},
	"rain": {"range": 0.9, "light": 0.7, "speed": 0.85, "keeper": 0.9, "guess": 1.0, "sight": 0.8,
		"text": "Rain: they're slowed, lights dim."},
	"snow": {"range": 1.0, "light": 0.9, "speed": 0.85, "keeper": 0.75, "guess": 1.0, "sight": 1.0,
		"text": "Snow: all slowed, the river freezes."},
}
const WEATHER_ODDS := {"clear": 0.4, "fog": 0.2, "rain": 0.2, "snow": 0.2}
# Bridges: blow one (any time, Sell tool) to close a route; rebuild by day
# (Repair tool). Aliens on it when it goes fall in the river.
const BRIDGE_BLOW_COST := 20
const BRIDGE_REBUILD_COST := 60
# --- Stance: the comfort band from v1, for a crowd -----------------------------
# Courage is each alien's stance (0 terrified .. 1 far too comfortable). Each
# has its own comfort target T (careful aliens want more comfort) and a band
# of +-STANCE_BAND round it. About once a second it weighs four actions: it
# predicts the stance each would leave it at, from the position values below
# judged against the swarm's danger map, keeps the ones that land inside its
# band, and of those does the most useful (progress toward the beacon).
# If none lands in the band it takes the one that gets closest. So a shaken
# alien holds back in the dark, a steady one pushes on, and one that feels
# too safe charges, which is how it spends its surplus nerve.
enum Act { PUSH, CAREFUL, HOLD, CHARGE }
const ACT_NAMES := ["push on", "careful route", "hold back", "charge"]
const ACT_FIELD := [0, 2, 0, 0]          # caution band of the field each follows
const ACT_SPEED := [1.0, 0.95, 0.2, 1.3]
const ACT_NERVE := [0.0, 0.02, 0.06, -0.09]   # stance per second from the act itself
const ACT_BONUS := [0.0, -0.3, 0.0, 0.4]       # utility on top of progress
const DECIDE_EVERY := 1.0
const STANCE_BAND := 0.12
const STANCE_T_BASE := 0.6
const STANCE_T_PER_CAUTION := 0.02
const STANCE_PATIENCE := 50.0           # seconds on the map before desperation sets in
const STANCE_T_DECAY := 0.006           # comfort target lost per second after that
const STANCE_T_MIN := 0.2
const STANCE_T_PER_NIGHT := 0.02          # the swarm gets bolder night by night
# Dam and break: an alien about to step into ground the swarm knows is deadly
# doesn't go in alone. It holds at the edge until enough have gathered, then
# they all go in together, furious, so they don't turn back halfway. Ones
# that wait too long take the careful route round instead.
const KILLZONE := 5.0                     # known danger that counts as deadly
const DAM_SIZE := 30                      # aliens within DAM_RADIUS to go in
const DAM_RADIUS := 3.0
const DAM_PATIENCE := 20.0                # seconds at the edge before going round
const BREAK_FURY := 1.5
# Light and aim: guns miss a lot in the dark; in a floodlight or a flare they
# always hit. Catapults lob into a flare's glow first: a flare says "here".
const DARK_HIT := 0.7
const FLARE_FOCUS := 4.0
const BEACON_LIGHT := 3.5
const DAM_FROM_NIGHT := 3
const LOOKAHEAD := 4                    # cells along a field a prediction looks
# Position values, stance per second for standing in a cell:
const POS_DANGER := -0.012              # per point of danger the swarm marks there (capped)
const POS_DANGER_CAP := 10.0
const POS_QUIET := 0.03                 # no danger, unlit
const POS_LIT := -0.03
const POS_CROWD := 0.008                # per other alien in the crowd cell, outnumbering
const POS_CROWD_MAX := 0.04
const CHEER := 0.25
const LAST_STAND_AFTER := 40.0          # seconds after the last spawn
const LAST_STAND_SHARE := 0.03          # ...when this share of the wave is left
const LAST_STAND_MIN := 15
const IMPATIENT := 150.0                 # seconds out before holding turns to charging
const FOG_IMPATIENT := 0.5
const LAST_STAND_LATEST := 100.0        # ...or this long after the last spawn, however many                     # stance for seeing a building fall or the keeper go down
# The hive: coordinated behaviour per warband (one per spawn point).
# Massing: a warband stops at a staging point just outside the reach of your
# defences until enough of it has gathered, then charges all at once.
const STAGE_MARGIN := 4.0       # tiles outside the defences' reach
const STAGE_RADIUS := 5.0       # how far from the staging point they gather
const RUSH_SIZE := 25           # gathered aliens that trigger a charge
const RUSH_SHARE := 0.15        # ...or this share of the warband's night
# Regrouping: a warband that loses REGROUP_LOSS in a few seconds (a killbox)
# pulls back for REGROUP_BACK s out of reach, waits, and comes again together
# after REGROUP_SECONDS, by whatever way the danger it saw now favours.
const REGROUP_LOSS := 35.0
const REGROUP_SECONDS := 16.0     # at least; then until most reach the new flank
const REGROUP_MAX := 45.0
const FLANK_RADIUS := 15.0        # the new staging point, this far from the beacon
const FLANK_AVOID := 1.4          # radians either side of the killbox it won't pick
const REGROUP_BACK := 6.0
const REGROUP_COOLDOWN := 40.0
const KILLBOX_RADIUS := 6.0
const KILLBOX_FEAR := 8.0
const RUSH_WAIT := 8.0          # seconds after the first arrives before charging anyway
# Exploit: spawning shifts toward the warbands that are losing fewest.
const SHIFT_EVERY := 6.0
# Sabotage: spitters pick targets: generators first, then lights, manned
# guns, guns, catapults; they walk up to a generator within SABOTAGE_RANGE.
const SABOTAGE_RANGE := 12.0
const REPAIR_RATE := 2.0
const KNOCKBACK := 0.35         # tiles a non-lethal hit shoves a raider                  # one field re-planned every this many frames
const BEACON_HP := 100
const START_SCRAP := 200
# Buildables: cost, HP; turrets also range (tiles) and shots per second.
const BUILD := {
	"wall": {"cost": 2, "hp": 40.0},
	"turret": {"cost": 40, "hp": 60.0, "range": 6.0, "rate": 2.0},
	# Lobs a boulder at the thickest crowd in range; everything near the impact
	# dies and is thrown outward. Slow, can't hit close.
	# Floodlight: raiders in its glow are frightened all night long.
	# Machine-gun nest: a hail of fire at short range. Shreds a packed lane,
	# wasted on a thin crowd in the open.
	"mg": {"cost": 70, "hp": 80.0, "range": 4.5, "rate": 10.0},
	"light": {"cost": 40, "hp": 30.0, "radius": 4.5, "fear": 0.35},
	# Mine: hidden in the ground (raiders don't see it, so it doesn't block),
	# goes off once when a raider steps on it.
	"mine": {"cost": 15, "radius": 1.3},
	# Generator: power for floodlights and MG nests.
	"generator": {"cost": 60, "hp": 50.0, "power": 6},
	"catapult": {"cost": 60, "hp": 50.0, "range": 14.0, "min_range": 3.0, "rate": 0.35, "radius": 1.6, "flight": 1.1},
}
# Buildings bigger than one tile: width x height in tiles, from the cell
# clicked (the anchor, top-left). Every cell is solid, blocks the swarm and
# takes hits; the building lives in `structures` under its anchor only.
const FOOTPRINT := {"catapult": Vector2i(2, 2)}
const SCARE_COOLDOWN := 8.0
const CORPSE_STAY := 12.0      # seconds a blood splat stays
# The keeper: can be hurt by raiders in reach, goes down at 0 HP and gets up
# at the beacon after KEEPER_DOWN seconds. Three abilities at night.
const KEEPER_HP := 20.0
const KEEPER_DOWN := 8.0
const KEEPER_REACH := 0.9         # tiles: raiders this close hit the keeper
const ABILITIES := {
	"flare": {"cooldown": 10.0, "range": 14.0, "radius": 5.0, "seconds": 8.0},
	"charge": {"cooldown": 14.0, "range": 6.0, "width": 1.2},
	"fix": {"cooldown": 20.0, "radius": 2.5, "share": 0.5},
}
const REPAIR_SHARE := 0.6       # repairing costs this share of the price of the missing HP
const SCATTER_SECONDS := 25.0  # a raider who keeps fleeing this long fades away
const FADE := 0.6               # seconds to fade in at spawn and out when scattering
var grid: TileGrid

# Horde: rows 0..n-1 of packed arrays are alive.
var n := 0
var pos := PackedVector2Array()
var prev := PackedVector2Array()
var kind := PackedByteArray()
var hp := PackedByteArray()
var courage := PackedFloat32Array()
var fleeing := PackedByteArray()
var flee_t := PackedFloat32Array()
var born := PackedFloat32Array()        # game time it arrived, for the fade-in
var stepped_at := PackedInt32Array()    # frame of its last sim step, for smooth drawing
var flee_field := PackedVector2Array()  # downhill to the nearest map edge
var bucket_of := PackedInt32Array()
var dens := PackedInt32Array()
var fear := PackedInt32Array()
var shock := PackedFloat32Array()
var flows: Array[PackedVector2Array] = []
var planner: RefCounted                 # FlowPlanner: routes, danger map, flee field
var caution := PackedByteArray()
var boss := PackedByteArray()           # 1 = the warlord
var scout := PackedByteArray()          # 0 = not a scout, 1 = scouting, 2 = heading home
var nerve := PackedFloat32Array()       # how hard fear hits this one (0.3 .. 1.7)
var fury := PackedFloat32Array()        # > 0: seconds left pressing on regardless
var pace := PackedFloat32Array()        # walking speed multiplier
var _temper: Array[int] = []            # per spawn point, this night
var _lure := PackedInt32Array()         # per cell: index of a nearby defence cell, or -1
var _scout_t := 0.0
var _seen := {}                         # defences the scouts have reported tonight
var warlord_at := Vector2(-999, -999)   # where the warlord is (off-map: none)
var _roar_t := 0.0
var roars := 0
var misses := 0
var endless := false               # keep going after the ship lands
# Trial rule: walls are much tougher but block line of sight, so guns and
# the keeper can't shoot across them (catapults lob over).
var solid_walls := false
const SOLID_WALL_HP := 3.0
const KEEPER_GUN_RATE := 1.8
var _wallm := PackedByteArray()          # per cell: 1 where a wall stands
var _rockm := PackedByteArray()          # per cell: 1 where rock, cliff or ruin blocks the view
var ability_fx: Array[Dictionary] = []  # {kind, a, b}: drained by the game to animate
var _warlord_sent := false        # per raider: caution score + 5 (0..10)
var _replan_next := 0
var _replan_wait := 0
var _danger_decay_t := 0.0
var dist := PackedInt32Array()
var structures := {}
var parts := {}                          # extra cell of a multi-tile building -> its anchor
var turrets: Array[Dictionary] = []
var catapults: Array[Dictionary] = []
var lights: Array[Vector2i] = []
var mines := {}                          # cell -> true
var _light_t := 0.0
var _boulders: Array[Dictionary] = []   # {from, to, t, dur}
var _blasts: Array[Dictionary] = []     # {p, t}: dust rings
var keeper := {}

# Game state.
var phase := "day"            # day, night, won, lost
var night := 1
var scrap := float(START_SCRAP)
var beacon_hp := BEACON_HP
var kills := 0
var routs := 0
var survivors := 0      # raiders who got away tonight (routed or scouts home)
# Survivors needed to pass on everything they saw; fewer pass on a share.
const INTEL_FULL := 150.0
var to_spawn := 0
var spawn_points: Array[Vector2i] = []
var scare_cooldown := 0.0
var cooldowns := {"flare": 0.0, "charge": 0.0, "fix": 0.0}
var keeper_hp := KEEPER_HP
var keeper_down := 0.0            # > 0: seconds until the keeper is back
var keeper_post := Vector2i(-1, -1)  # a gun or catapult the keeper is manning (or heading to)
var _flares: Array[Dictionary] = []   # {p, t}

var _spawn_acc := 0.0
var _last_spawn := 0.0
var _last_stand := false
var _bw := 0
var _slice := 0
var _frame := 0
var _night_time := 0.0
var _structure_levels := {}
var _repath_timer := 0.0
var _repath_dirty := false
var _edge_cells: Array[Vector2i] = []
var _tracers: Array[Dictionary] = []
var _splats: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _keeper_path: Array[Vector2i] = []

var beacon := Vector2i.ZERO
var upgrades := {"range": 0, "rate": 0, "walls": 0, "catapult": 0, "k_gun": 0, "k_speed": 0, "k_armour": 0, "k_morale": 0}
## Tonight's type mix (sums to 1) and why the horde chose it.
var wave_weights: Array[float] = []
var wave_reason := ""
var _intel_share := 0.0
var caches: Array[Dictionary] = []      # {cell, scrap}
var stranded: Array[Vector2i] = []       # survivors waiting for rescue
var crew := 0                            # rescued survivors
var manned := {}                         # gun or catapult cell -> crew name
var crew_names: Array[String] = []       # everyone rescued, on a gun or not
var day_hours := DAY_HOURS               # daylight left
var sites: Array[Dictionary] = []        # {cell, kind}: wrecks and nests out on the map
var expeditions: Array[Dictionary] = []  # {name, kind, cell, scrap}: crew sent out by day
var event := ""                          # this dawn's event, until it's answered
var nests_burned := 0                    # tonight
var _no_light_told := false
var noise := 0                           # caches taken today
var powered := {}                        # cell -> bool, for lights and MGs
## Lines for the player, oldest first. The game shows and clears them.
var messages: Array[String] = []
## Bodies to draw: [position, push direction, type, blast]. The game clears them.
var deaths: Array = []
## Sounds and shakes for the game: [name, position]. The game clears them.
var events: Array = []
## Per raider: seconds left of a white hit flash (the game counts it down).
var flash := PackedFloat32Array()
## Per alien: its warband (spawn point index) and 1 while waiting at the
## warband's staging point (2 once it has charged).
var group := PackedByteArray()
var holding := PackedByteArray()
## Per alien: the action it chose (Act) and seconds to its next decision.
var act := PackedByteArray()
var decide_t := PackedFloat32Array()
var dam_t := PackedFloat32Array()      # seconds spent waiting at a kill zone's edge
## Per map cell: the position value without the crowd term, refreshed twice
## a second (danger, light).
var _pv := PackedFloat32Array()
var _lit := PackedByteArray()           # 1 where a powered floodlight shines
var _pv_t := 0.0
## Per warband: {stage (dist value to wait at, -1 none), cell, gathered,
## wait, spawned, lost, weight}.
var bands: Array[Dictionary] = []
var _shift_t := 0.0
var _generators: Array[Vector2i] = []
var _wx_speed := 1.0
## The defence the swarm remembers best from earlier nights: spitters go for
## it first, and the preview names it. (-1, -1): none.
var marked := Vector2i(-1, -1)
## Tonight's (or, by day, the coming night's) weather: a key of WEATHER.
var weather := "clear"
## River cells (impassable unless frozen) and the bridges over it: each an
## array of cells. Blown bridge cells: cell -> true.
var water: Array[Vector2i] = []
var bridges: Array = []
var blown := {}
var frozen := false
## Set when a structure is built or removed: the map needs a redraw.
var structures_changed := false


## A fresh game on a generated map. `p_grid` is shared with the map node:
## building writes walls into it.
func setup(p_grid: TileGrid, p_beacon: Vector2i, seed: int, p_water: Array[Vector2i] = [], p_bridges: Array[Vector2i] = []) -> void:
	grid = p_grid
	beacon = p_beacon
	water = p_water.duplicate()
	bridges = _group_cells(p_bridges)
	blown.clear()
	frozen = false
	weather = "clear"
	_rng.seed = seed
	structures = {}
	parts = {}
	turrets.clear()
	catapults.clear()
	lights.clear()
	mines.clear()
	_boulders.clear()
	_blasts.clear()
	_tracers.clear()
	_splats.clear()
	planner = null
	_alloc()
	_wallm = PackedByteArray()
	_wallm.resize(MAP_W * MAP_H)
	# Natural cover: rock, cliffs, ruins and house walls block sight; water
	# (and the bridges over it) never does.
	_rockm = PackedByteArray()
	_rockm.resize(MAP_W * MAP_H)
	var wet := {}
	for c: Vector2i in water:
		wet[c] = true
	for b: Array in bridges:
		for c: Vector2i in b:
			wet[c] = true
	for y: int in range(MAP_H):
		for x: int in range(MAP_W):
			var c := Vector2i(x, y)
			var t := grid.get_terrain(c)
			if not wet.has(c) and (t == TileGrid.Terrain.ROCK or t == TileGrid.Terrain.RUINS or t == TileGrid.Terrain.WALL):
				_rockm[grid.index_of(c)] = 1
	for off: Vector2i in [Vector2i(-3, 0), Vector2i(3, 0)]:
		_place("turret", beacon + off, true)
	keeper = {"pos": Vector2(beacon + Vector2i(0, 2)), "range": 8.0, "rate": 4.0, "cooldown": 0.0, "target": -1, "best": 1e9}
	for k: String in upgrades:
		upgrades[k] = 0
	keeper_hp = keeper_max_hp()
	keeper_down = 0.0
	_keeper_path.clear()
	keeper_post = Vector2i(-1, -1)
	phase = "day"
	night = 1
	scrap = float(START_SCRAP)
	beacon_hp = BEACON_HP
	kills = 0
	routs = 0
	survivors = 0
	for k: String in upgrades:
		upgrades[k] = 0
	_intel_share = 0.0
	caches.clear()
	stranded.clear()
	crew = 0
	crew_names.clear()
	manned.clear()
	sites.clear()
	expeditions.clear()
	event = ""
	nests_burned = 0
	day_hours = DAY_HOURS
	noise = 0
	_build_flow()
	_pick_spawn_points()
	plan_wave()
	_scatter_finds()


## Dawn: new caches and stranded survivors on open ground away from the beacon.
## How many come on night `nt`, past the eighth in endless mode too.
static func wave_size(nt: int) -> int:
	if nt <= NIGHTS:
		return WAVE_SIZE[nt - 1]
	return mini(ENDLESS_MAX, WAVE_SIZE[NIGHTS - 1] + ENDLESS_GROWTH * (nt - NIGHTS))


static func is_boss_night(nt: int) -> bool:
	return nt in BOSS_NIGHTS or (nt > NIGHTS and nt % 2 == 0)


## Nights fully held (the one under way doesn't count).
func nights_held() -> int:
	return night if phase == "won" else night - 1


## A run's score: every kill, plus a bonus for each night held.
func score() -> int:
	return kills + SCORE_PER_NIGHT * nights_held()


## Goes on past the landing: the ship waits, and the nights keep coming.
func go_endless() -> void:
	if phase != "won":
		return
	endless = true
	var pay := DAWN_SCRAP + DAWN_SCRAP_PER_NIGHT * night
	scrap += pay
	night += 1
	phase = "day"
	_pick_spawn_points()
	plan_wave()
	_scatter_finds()
	messages.append("Endless: the ship waits. +%d scrap." % pay)


# --- Saving --------------------------------------------------------------------

## Everything a day needs to pick up where it was: the map is rebuilt from
## its seed, then this is laid over it by load_state. Days only.
func save_state() -> Dictionary:
	var sts: Array = []
	for c: Vector2i in structures:
		sts.append([c, String(structures[c]["kind"]), float(structures[c]["hp"])])
	return {
		"version": 1, "night": night, "scrap": scrap, "beacon_hp": beacon_hp,
		"kills": kills, "routs": routs, "endless": endless,
		"upgrades": upgrades.duplicate(), "structures": sts,
		"mines": mines.keys(), "manned": manned.duplicate(), "crew": crew, "crew_names": crew_names.duplicate(),
		"caches": caches.duplicate(true), "stranded": stranded.duplicate(), "noise": noise,
		"blown": blown.keys(), "keeper_pos": Vector2(keeper["pos"]),
		"keeper_hp": keeper_hp, "weather": weather,
		"wave_weights": wave_weights.duplicate(), "wave_reason": wave_reason,
		"intel": _intel_share, "spawn_points": spawn_points.duplicate(),
		"temper": _temper.duplicate(), "rng": _rng.state,
		"known": planner.known, "witnessed": planner.witnessed,
		"day_hours": day_hours, "sites": sites.duplicate(true), "expeditions": expeditions.duplicate(true),
		"event": event, "nests_burned": nests_burned, "solid_walls": solid_walls,
	}


## Lays a saved day over a fresh setup() of the same map.
func load_state(d: Dictionary) -> void:
	manned.clear()
	crew = 0
	for c: Vector2i in structures.keys():
		_remove_structure_only(c)
	for k: String in upgrades:
		upgrades[k] = int(d["upgrades"].get(k, 0))
	night = int(d["night"])
	scrap = float(d["scrap"])
	beacon_hp = int(d["beacon_hp"])
	kills = int(d["kills"])
	routs = int(d["routs"])
	endless = bool(d["endless"])
	solid_walls = bool(d.get("solid_walls", solid_walls))
	for e: Array in d["structures"]:
		_place(e[1], e[0], true)
		if structures.has(e[0]):
			structures[e[0]]["hp"] = minf(float(e[2]), float(structures[e[0]]["max_hp"]))
	mines.clear()
	for c: Vector2i in d["mines"]:
		mines[c] = true
	crew = int(d["crew"])
	crew_names.assign(d.get("crew_names", []))
	# Older saves listed manned cells only; newer ones map cell -> name.
	var saved_manned: Variant = d["manned"]
	if saved_manned is Dictionary:
		for c: Vector2i in saved_manned:
			if structures.has(c):
				manned[c] = String(saved_manned[c])
	else:
		for c: Vector2i in saved_manned:
			if structures.has(c):
				manned[c] = _free_crew()
	caches.assign(d["caches"])
	stranded.assign(d["stranded"])
	noise = int(d["noise"])
	for c: Vector2i in d["blown"]:
		blown[c] = true
		grid.set_terrain(c, TileGrid.Terrain.ROCK)
	keeper["pos"] = Vector2(d["keeper_pos"])
	_apply_keeper_upgrades()
	keeper_hp = float(d["keeper_hp"])
	weather = String(d["weather"])
	wave_weights.assign(d["wave_weights"])
	wave_reason = String(d["wave_reason"])
	_intel_share = float(d["intel"])
	spawn_points.assign(d["spawn_points"])
	_temper.assign(d["temper"])
	_rng.state = int(d["rng"])
	phase = "day"
	_terrain_changed()
	planner.known = PackedFloat32Array(d["known"])
	planner.witnessed = PackedFloat32Array(d["witnessed"])
	day_hours = float(d.get("day_hours", DAY_HOURS))
	sites.assign(d.get("sites", []))
	expeditions.assign(d.get("expeditions", []))
	event = String(d.get("event", ""))
	nests_burned = int(d.get("nests_burned", 0))
	_recompute_power()
	structures_changed = true


func _scatter_finds() -> void:
	caches.clear()
	stranded.clear()
	noise = 0
	var tries := 0
	while (caches.size() < CACHES_PER_DAY or stranded.size() < SURVIVORS_PER_DAY) and tries < 2000:
		tries += 1
		var c := Vector2i(_rng.randi_range(2, MAP_W - 3), _rng.randi_range(2, MAP_H - 3))
		var d := TileGrid.distance(c, beacon)
		if d < 16 or grid.get_terrain(c) != TileGrid.Terrain.OPEN or dist[grid.index_of(c)] < 0:
			continue
		if caches.size() < CACHES_PER_DAY:
			caches.append({"cell": c, "scrap": CACHE_SCRAP_MIN + roundi(d * CACHE_SCRAP_PER_TILE)})
		else:
			stranded.append(c)
	_place_sites()


## A wreck somewhere out in the open, and from day 2 a nest on the way in
## from each of the first two spawn points.
func _place_sites() -> void:
	sites.clear()
	expeditions.clear()
	day_hours = DAY_HOURS
	_no_light_told = false
	var tries := 0
	while tries < 500:
		tries += 1
		var c := Vector2i(_rng.randi_range(4, MAP_W - 5), _rng.randi_range(4, MAP_H - 5))
		var d := TileGrid.distance(c, beacon)
		if d >= 20 and d <= 45 and grid.get_terrain(c) == TileGrid.Terrain.OPEN and dist[grid.index_of(c)] >= 0:
			sites.append({"cell": c, "kind": "wreck"})
			break
	if night < 2:
		return
	for k: int in range(mini(2, spawn_points.size())):
		# Follow the swarm's way in for a while from the spawn point.
		var cell := spawn_points[k]
		for _s: int in range(12):
			var dv: Vector2 = flows[_field_of(0, 5)][grid.index_of(cell)]
			if dv == Vector2.ZERO:
				break
			cell += Vector2i(dv.round())
		if grid.get_terrain(cell) == TileGrid.Terrain.OPEN and TileGrid.distance(cell, beacon) > 16:
			sites.append({"cell": cell, "kind": "nest"})


## The keeper walking onto a cache or up to a survivor (day or night).
func _check_pickups() -> void:
	var kp: Vector2 = keeper["pos"]
	for cache: Dictionary in caches.duplicate():
		if kp.distance_to(Vector2(cache["cell"])) < 1.0:
			caches.erase(cache)
			scrap += int(cache["scrap"])
			noise += 1
			events.append(["crash", kp])
			messages.append("+%d scrap (+%d aliens tonight)." % [int(cache["scrap"]), roundi(wave_size(night) * NOISE_PER_CACHE)])
	for site: Dictionary in sites.duplicate():
		if kp.distance_to(Vector2(site["cell"])) < 1.0:
			var cost: float = SITE_HOURS[site["kind"]]
			if phase == "day" and day_hours < cost:
				if not bool(site.get("told", false)):
					site["told"] = true
					messages.append("Not enough daylight: it takes %d h." % int(cost))
				continue
			if phase == "day":
				day_hours -= cost
			sites.erase(site)
			_site_reward(site["kind"], "You")
	for c: Vector2i in stranded.duplicate():
		if kp.distance_to(Vector2(c)) < 1.5:
			stranded.erase(c)
			var name := _new_name()
			crew_names.append(name)
			crew += 1
			messages.append("%s rescued (crew %d)." % [name, crew])


func power_supply() -> int:
	var p := BEACON_POWER
	for c: Vector2i in structures:
		if structures[c]["kind"] == "generator":
			p += int(BUILD["generator"]["power"])
	return p


func power_use() -> int:
	var u := 0
	for c: Vector2i in structures:
		u += int(POWER_USE.get(structures[c]["kind"], 0))
	return u


## Who gets power: lights and MGs nearest the beacon first.
func _recompute_power() -> void:
	powered.clear()
	_generators.clear()
	for c: Vector2i in structures:
		if structures[c]["kind"] == "generator":
			_generators.append(c)
	var users: Array[Vector2i] = []
	for c: Vector2i in structures:
		if POWER_USE.has(structures[c]["kind"]):
			users.append(c)
	users.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return TileGrid.distance(a, beacon) < TileGrid.distance(b, beacon))
	var left := power_supply()
	for c: Vector2i in users:
		var need := int(POWER_USE[structures[c]["kind"]])
		powered[c] = left >= need
		if left >= need:
			left -= need


func is_powered(c: Vector2i) -> bool:
	return bool(powered.get(c, true))


## Crew tool by day: man or unman a gun.
func toggle_crew(c: Vector2i) -> bool:
	c = anchor_of(c)
	if not structures.has(c) or not (structures[c]["kind"] in ["turret", "mg", "catapult"]):
		return false
	if manned.has(c):
		manned.erase(c)
	elif crew_free() > 0:
		manned[c] = _free_crew()
	else:
		return false
	return true


## A name not yet taken by anyone in the crew.
func _new_name() -> String:
	var free: Array[String] = []
	for nm: String in CREW_NAMES:
		if not nm in crew_names:
			free.append(nm)
	if free.is_empty():
		return "Crew %d" % (crew_names.size() + 1)
	return free[(crew_names.size() * 7 + beacon.x) % free.size()]   # not from _rng: keeps the night the same


## What a wreck or nest gives, whoever got there.
func _site_reward(kind: String, who: String) -> void:
	match kind:
		"wreck":
			var open: Array[String] = []
			for k: String in UPGRADES:
				if upgrades[k] < int(UPGRADES[k]["max"]):
					open.append(k)
			if open.is_empty():
				scrap += WRECK_SCRAP
				messages.append("%s salvaged the wreck: +%d scrap." % [who, WRECK_SCRAP])
			else:
				var k: String = open[_rng.randi() % open.size()]
				_free_upgrade(k)
				messages.append("%s salvaged the wreck: %s." % [who, String(UPGRADES[k]["label"])])
			events.append(["sell", beacon])
		"nest":
			nests_burned += 1
			messages.append("%s burned a nest: %d%% fewer tonight." % [who, roundi(NEST_CUT * 100.0)])
			events.append(["boom", beacon])


func _free_upgrade(k: String) -> void:
	var lvl: int = upgrades[k]
	scrap += float(UPGRADES[k]["cost"][lvl])
	buy_upgrade(k)


## Crew who can be sent or posted: not on a gun, not out.
func crew_free() -> int:
	return crew - manned.size() - expeditions.size()


## Sends a free crew member to a cache, wreck or nest (by day). They come
## back, or don't, when the night starts.
func send_crew(c: Vector2i) -> bool:
	if phase != "day" or crew_free() <= 0:
		return false
	var kind := ""
	var gain := 0
	for cache: Dictionary in caches:
		if cache["cell"] == c:
			kind = "cache"
			gain = int(cache["scrap"])
	for site: Dictionary in sites:
		if site["cell"] == c:
			kind = site["kind"]
	if kind == "":
		return false
	for e: Dictionary in expeditions:
		if e["cell"] == c:
			return false
	var who := ""
	for nm: String in crew_names:
		if not nm in manned.values() and not _away(nm):
			who = nm
			break
	if who == "":
		who = _free_crew()
	expeditions.append({"name": who, "kind": kind, "cell": c, "scrap": gain})
	messages.append("%s sets out for the %s." % [who, "crates" if kind == "cache" else kind])
	return true


func _away(nm: String) -> bool:
	for e: Dictionary in expeditions:
		if e["name"] == nm:
			return true
	return false


## The chance a crew member doesn't come back from going to c.
func expedition_risk(kind: String, c: Vector2i) -> float:
	return clampf(float(EXPEDITION_RISK[kind]) + EXPEDITION_RISK_PER_TILE * TileGrid.distance(c, beacon), 0.0, 0.9)


## Nightfall: those sent out come back with what they found, or not at all.
func _resolve_expeditions() -> void:
	for e: Dictionary in expeditions:
		var c: Vector2i = e["cell"]
		var still := false
		for cache: Dictionary in caches:
			still = still or cache["cell"] == c
		for site: Dictionary in sites:
			still = still or site["cell"] == c
		if not still:
			continue   # the keeper got there first
		if _rng.randf() < expedition_risk(e["kind"], c):
			crew_names.erase(e["name"])
			crew -= 1
			messages.append("%s didn't come back from the %s." % [e["name"], "crates" if e["kind"] == "cache" else e["kind"]])
			continue
		if e["kind"] == "cache":
			for cache: Dictionary in caches.duplicate():
				if cache["cell"] == c:
					caches.erase(cache)
			scrap += int(e["scrap"])
			noise += 1
			messages.append("%s is back with %d scrap." % [e["name"], int(e["scrap"])])
		else:
			for site: Dictionary in sites.duplicate():
				if site["cell"] == c:
					sites.erase(site)
			_site_reward(e["kind"], String(e["name"]))
	expeditions.clear()


## Answers this dawn's event with option k. False if it can't be afforded.
func answer_event(k: int) -> bool:
	if event == "":
		return false
	var opt: Array = EVENTS[event]["options"][k]
	if scrap < float(opt[1]):
		return false
	scrap -= float(opt[1])
	match String(opt[2]):
		"rate":
			if upgrades["rate"] < int(UPGRADES["rate"]["max"]):
				_free_upgrade("rate")
			else:
				scrap += 60
		"sell_parts":
			scrap += 70
			day_hours = maxf(0.0, day_hours - 3.0)
		"refugees":
			for _k: int in range(2):
				crew_names.append(_new_name())
				crew += 1
			noise += 2
		"reroll":
			var was := weather
			for _k: int in range(6):
				_pick_weather()
				if weather != was:
					break
		"silence":
			for i: int in range(planner.known.size()):
				planner.known[i] *= 0.5
			_intel_share *= 0.5
		"release":
			day_hours += 2.0
		"dump":
			var best := Vector2i(-1, -1)
			for _k: int in range(400):
				var c := Vector2i(_rng.randi_range(3, MAP_W - 4), _rng.randi_range(3, MAP_H - 4))
				if grid.get_terrain(c) == TileGrid.Terrain.OPEN and dist[grid.index_of(c)] >= 0 and TileGrid.distance(c, beacon) > 30:
					best = c
					break
			if best.x >= 0:
				caches.append({"cell": best, "scrap": 200})
		"feast":
			if upgrades["k_morale"] < int(UPGRADES["k_morale"]["max"]):
				_free_upgrade("k_morale")
	event = ""
	return true


func _pick_event() -> void:
	event = ""
	if night < 2:
		return
	var ids: Array = EVENTS.keys()
	if upgrades["rate"] >= int(UPGRADES["rate"]["max"]):
		ids.erase("trader")
	if upgrades["k_morale"] >= int(UPGRADES["k_morale"]["max"]):
		ids.erase("feast")
	event = ids[_rng.randi() % ids.size()]


## The first of the crew not on a gun (names are made up for old saves).
func _free_crew() -> String:
	while crew_names.size() < crew:
		crew_names.append(_new_name())
	for nm: String in crew_names:
		if not nm in manned.values() and not _away(nm):
			return nm
	return _new_name()


## Crew not manning a gun patch the most damaged building, a little at a time.
func _crew_repair(delta: float) -> void:
	var free := crew - manned.size()   # expeditions are back by night
	if free <= 0:
		return
	var worst := Vector2i(-1, -1)
	var worst_share := 0.98
	for c: Vector2i in structures:
		var st: Dictionary = structures[c]
		var share := float(st["hp"]) / float(st["max_hp"])
		if share < worst_share:
			worst_share = share
			worst = c
	if worst.x >= 0:
		var st: Dictionary = structures[worst]
		st["hp"] = minf(float(st["max_hp"]), float(st["hp"]) + REPAIR_RATE * (1.0 + 0.4 * upgrades["k_morale"]) * free * delta)


## Buys the next level of an upgrade by day. Returns false if it can't.
func buy_upgrade(what: String) -> bool:
	var spec: Dictionary = UPGRADES[what]
	var lvl: int = upgrades[what]
	if phase != "day" or lvl >= int(spec["max"]) or scrap < float(spec["cost"][lvl]):
		return false
	scrap -= float(spec["cost"][lvl])
	upgrades[what] = lvl + 1
	for st: Dictionary in turrets:
		_apply_gun_upgrades(st)
	_apply_keeper_upgrades()
	if what == "k_armour":
		keeper_hp += KEEPER_HP * 0.5
	if what == "walls":
		for c: Vector2i in structures:
			var w: Dictionary = structures[c]
			if w["kind"] == "wall":
				var old := float(w["max_hp"])
				w["max_hp"] = _wall_hp()
				w["hp"] = float(w["hp"]) + float(w["max_hp"]) - old
		_repath_dirty = true
	return true


## The gun (pit or MG) at a cell, or {}.
func turret_at(c: Vector2i) -> Dictionary:
	for s: Dictionary in turrets:
		if s["cell"] == c:
			return s
	return {}


## Boulders per second, with the reload upgrade.
func catapult_rate() -> float:
	return float(BUILD["catapult"]["rate"]) * (1.0 + 0.3 * upgrades["catapult"])


func keeper_max_hp() -> float:
	return KEEPER_HP * (1.0 + 0.5 * upgrades["k_armour"])


func keeper_range() -> float:
	return (8.0 + upgrades["k_gun"]) * (wx("range") if phase == "night" else 1.0)


## The keeper at their post: standing by that gun or catapult, and up.
func keeper_mans(c: Vector2i) -> bool:
	return keeper_post == c and keeper_down <= 0.0 and structures.has(c) and Vector2(keeper["pos"]).distance_to(center_of(c)) < _post_reach(c)


## Fire rate multiplier for a crewed gun or catapult (crew, the keeper, or both).
func post_rate(c: Vector2i) -> float:
	var m := 1.0
	if manned.has(c):
		m *= gunner_rate()
	if keeper_mans(c):
		m *= KEEPER_GUN_RATE
	return m


func gunner_rate() -> float:
	return GUNNER_RATE * (1.0 + 0.15 * upgrades["k_morale"])


func _apply_keeper_upgrades() -> void:
	keeper["range"] = keeper_range()
	keeper["rate"] = 4.0 * (1.0 + 0.3 * upgrades["k_gun"])


func upgrade_cost(what: String) -> int:
	var lvl: int = upgrades[what]
	var spec: Dictionary = UPGRADES[what]
	return -1 if lvl >= int(spec["max"]) else int(spec["cost"][lvl])


func _wall_hp() -> float:
	return float(BUILD["wall"]["hp"]) * (1.0 + 0.5 * upgrades["walls"]) * (SOLID_WALL_HP if solid_walls else 1.0)


## Line of sight from a gun's cell to p: with solid walls, no wall, rock,
## cliff or ruin on the way (half-tile steps). Water doesn't block.
func _sight(from: Vector2i, p: Vector2) -> bool:
	if not solid_walls:
		return true
	var a := Vector2(from)
	var steps := ceili(a.distance_to(p) * 2.0)
	var end := Vector2i(p.round())
	for k: int in range(1, steps):
		var q := a.lerp(p, float(k) / steps)
		var c := Vector2i(roundi(q.x), roundi(q.y))
		if c != from and c != end and grid.in_bounds(c) and (_wallm[grid.index_of(c)] == 1 or _rockm[grid.index_of(c)] == 1):
			return false
	return true


func wx(key: String) -> float:
	return float(WEATHER[weather][key])


func light_radius() -> float:
	return float(BUILD["light"]["radius"]) * (wx("light") if phase == "night" else 1.0)


func _apply_gun_upgrades(st: Dictionary) -> void:
	var spec: Dictionary = BUILD["mg" if st.get("mg", false) else "turret"]
	st["range"] = (float(spec["range"]) + upgrades["range"]) * (wx("range") if phase == "night" else 1.0)
	st["rate"] = float(spec["rate"]) * (1.0 + 0.25 * upgrades["rate"])


## Tonight's makeup. Night 1 is the plain mix; later nights shift it to
## counter the defences the horde knows about, more so the more of last
## night's horde got back to tell it.
func plan_wave() -> void:
	_pick_weather()
	wave_weights.clear()
	for w: float in TYPE_WEIGHT:
		wave_weights.append(w)
	if night < 2:
		wave_weights[0] += wave_weights[4]
		wave_weights[4] = 0.0
	wave_reason = ""
	if night >= 2:
		var count := {"wall": 0, "gun": 0, "catapult": 0, "light": 0}
		for c: Vector2i in structures:
			var k: String = structures[c]["kind"]
			if k == "turret" or k == "mg":
				count["gun"] += 1
			elif count.has(k):
				count[k] += 1
		var total := maxf(1.0, float(count["wall"]) * 0.25 + count["gun"] + count["catapult"] + count["light"])
		var adapt := ADAPT_BASE + (1.0 - ADAPT_BASE) * _intel_share
		var walls := float(count["wall"]) * 0.25 / total * adapt
		var guns := float(count["gun"]) / total * adapt
		var cats := float(count["catapult"]) / total * adapt
		var lit := float(count["light"]) / total * adapt
		wave_weights[4] += 0.12 * walls
		wave_weights[1] += 0.10 * walls + 0.04 * cats
		wave_weights[2] += 0.10 * guns + 0.06 * cats
		wave_weights[3] += 0.06 * lit
		var rest := 0.0
		for j: int in range(1, wave_weights.size()):
			rest += wave_weights[j]
		wave_weights[0] = maxf(0.4, 1.0 - rest)
		var biggest := maxf(maxf(walls, guns), maxf(cats, lit))
		if biggest > 0.05:
			if biggest == walls:
				wave_reason = "Answering your walls: bloaters, crushers."
			elif biggest == guns:
				wave_reason = "Answering your guns: spitters."
			elif biggest == cats:
				wave_reason = "Answering your catapults: crushers, spitters."
			else:
				wave_reason = "Answering your lights: overseers."
			if _intel_share < 0.2:
				wave_reason += " (a guess)"
	if planner != null and night >= 2:
		_pick_marked()
		if marked.x >= 0:
			var what: String = structures[marked]["kind"]
			what = {"turret": "gun", "mg": "MG nest"}.get(what, what)
			wave_reason += (" " if wave_reason != "" else "") + "Target: your %s (%s)." % [what, _side(marked)]
	var sum := 0.0
	for w: float in wave_weights:
		sum += w
	for j: int in range(wave_weights.size()):
		wave_weights[j] /= sum


## Rough counts by type for the night preview.
func wave_counts() -> Array[int]:
	var out: Array[int] = []
	for w: float in wave_weights:
		out.append(roundi(w * wave_size(night)))
	return out


func _corpse(at: Vector2, push_dir: Vector2, t: int, blast: float = 1.0) -> void:
	deaths.append([at, push_dir, t, blast])


func _alloc() -> void:
	for arr_name: String in ["pos", "prev", "courage", "bucket_of", "kind", "hp", "fleeing", "flee_t", "born", "stepped_at", "caution", "boss", "scout", "nerve", "fury", "pace", "flash", "group", "holding", "act", "decide_t", "dam_t"]:
		var arr: Variant = get(arr_name)
		arr.resize(CAPACITY)
		set(arr_name, arr)
	_bw = ceili(MAP_W / BUCKET) + 2
	var cells := _bw * (ceili(MAP_H / BUCKET) + 2)
	dens.resize(cells)
	dens.fill(0)
	fear.resize(cells)
	fear.fill(0)
	shock.resize(cells)
	shock.fill(0.0)
	n = 0


# --- Flow fields -------------------------------------------------------------------

func _traversable(c: Vector2i) -> bool:
	return planner.traversable(c)


func _field_of(t: int, caution_value: int) -> int:
	var c := caution_value - 5
	var band := 0 if c < CAUTION_BANDS[1] else (1 if c <= CAUTION_BANDS[2] else 2)
	return TYPE_FIELD[t] * BAND_DANGER_WEIGHT.size() + band


## Every field from scratch (on building or a new game). Routing lives in
## core/flow_planner.gd (tested); this keeps it fed with the structures.
## For every cell, the nearest defence (gun, catapult, light) within
## LURE_RANGE tiles, as a cell index, or -1.
func _rebuild_lure() -> void:
	_lure.resize(grid.cell_count())
	_lure.fill(-1)
	var best := PackedFloat32Array()
	best.resize(grid.cell_count())
	best.fill(1e9)
	var r := ceili(LURE_RANGE)
	var targets: Array[Vector2i] = []
	for st: Dictionary in turrets:
		targets.append(st["cell"])
	for st: Dictionary in catapults:
		targets.append_array(cells_of("catapult", st["cell"]))
	for c: Vector2i in lights:
		targets.append(c)
	for c: Vector2i in targets:
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				var q := c + Vector2i(dx, dy)
				if not grid.in_bounds(q):
					continue
				var d := float(dx * dx + dy * dy)
				var qi := grid.index_of(q)
				if d <= LURE_RANGE * LURE_RANGE and d < best[qi]:
					best[qi] = d
					_lure[qi] = grid.index_of(c)


func _build_flow() -> void:
	_rebuild_lure()
	if planner == null:
		planner = FlowPlannerScript.new(grid, beacon, _hp_map())
		dist = planner.dist
		flee_field = planner.flee
		_edge_cells = planner.edge_cells
	var fields := FIELD_BREAK_MULT.size() * BAND_DANGER_WEIGHT.size()
	if flows.size() != fields:
		flows.resize(fields)
	for f: int in range(fields):
		_plan_field(f)
	_repath_dirty = false
	_structure_levels.clear()
	for c: Vector2i in structures:
		_structure_levels[c] = _hp_level(c)


## One (break group, caution band) field: strong walls get walked round and
## weak ones broken (brutes and sappers sooner); careful raiders detour round
## danger, reckless ones charge straight through.
func _plan_field(f: int) -> void:
	var bands := BAND_DANGER_WEIGHT.size()
	planner.structure_hp = _hp_map()
	flows[f] = planner.plan(BREAK_COST * float(FIELD_BREAK_MULT[f / bands]), float(BAND_DANGER_WEIGHT[f % bands]))


func _add_danger(at: Vector2, amount: float, radius: int) -> void:
	planner.add_danger(at, amount, radius)


func _hp_level(c: Vector2i) -> int:
	return ceili(5.0 * float(structures[c]["hp"]) / float(structures[c]["max_hp"]))


func _fields_stale() -> bool:
	for c: Vector2i in structures:
		if _hp_level(c) != int(_structure_levels.get(c, -1)):
			return true
	return false


# --- Structures and building -------------------------------------------------------

## Size in tiles of a building of this kind (most are 1 x 1).
static func footprint(what: String) -> Vector2i:
	return FOOTPRINT.get(what, Vector2i.ONE)


## Every cell a building of this kind covers with its anchor at c.
static func cells_of(what: String, c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var sz := footprint(what)
	for dy: int in range(sz.y):
		for dx: int in range(sz.x):
			out.append(c + Vector2i(dx, dy))
	return out


## The anchor of the building covering cell c, or (-1, -1) if none does.
func anchor_of(c: Vector2i) -> Vector2i:
	if structures.has(c):
		return c
	return parts.get(c, Vector2i(-1, -1))


## True where any building stands (anchor or not).
func occupied(c: Vector2i) -> bool:
	return structures.has(c) or parts.has(c)


## Middle of a building, in tile coordinates (its anchor cell for 1 x 1).
func center_of(anchor: Vector2i) -> Vector2:
	if not structures.has(anchor):
		return Vector2(anchor)
	return Vector2(anchor) + Vector2(footprint(structures[anchor]["kind"]) - Vector2i.ONE) * 0.5


## How far from its middle the keeper can stand and still man it.
func _post_reach(anchor: Vector2i) -> float:
	var sz := footprint(structures[anchor]["kind"]) if structures.has(anchor) else Vector2i.ONE
	return 1.6 + float(maxi(sz.x, sz.y) - 1) * 0.75


## The free cell next to a building nearest to `from`, for the keeper to man
## it from, or (-1, -1).
func post_spot(anchor: Vector2i, from: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	if not structures.has(anchor):
		return best
	var own := cells_of(structures[anchor]["kind"], anchor)
	for cell: Vector2i in own:
		for d: Vector2i in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			var q := cell + d
			if q in own or not grid.in_bounds(q) or not grid.is_passable(q):
				continue
			if best.x < 0 or Vector2(q).distance_to(Vector2(from)) < Vector2(best).distance_to(Vector2(from)):
				best = q
	return best


## Structure HP per cell for the planner: every cell of a big building
## costs the swarm the whole building's HP to break through.
func _hp_map() -> Dictionary:
	var hp_of := {}
	for c: Vector2i in structures:
		hp_of[c] = float(structures[c]["hp"])
	for q: Vector2i in parts:
		hp_of[q] = float(structures[parts[q]]["hp"])
	return hp_of


func can_place(what: String, c: Vector2i) -> bool:
	if what == "mine" and mines.has(c):
		return false
	if phase != "day" or scrap < float(BUILD[what]["cost"]):
		return false
	var kc := Vector2i(Vector2(keeper["pos"]).round())
	for q: Vector2i in cells_of(what, c):
		if not (grid.in_bounds(q) and grid.get_terrain(q) == TileGrid.Terrain.OPEN
				and TileGrid.distance(q, beacon) > 1 and kc != q):
			return false
	return true


func _place(what: String, c: Vector2i, free: bool = false) -> void:
	var spec: Dictionary = BUILD[what]
	if what == "mine":
		mines[c] = true
		if not free:
			scrap -= int(spec["cost"])
		return
	for q: Vector2i in cells_of(what, c):
		grid.set_terrain(q, TileGrid.Terrain.WALL)
		if q != c:
			parts[q] = c
	structures[c] = {"kind": what, "hp": spec["hp"], "max_hp": spec["hp"]}
	if what == "wall":
		_wallm[grid.index_of(c)] = 1
		structures[c]["hp"] = _wall_hp()
		structures[c]["max_hp"] = _wall_hp()
	if what == "turret" or what == "mg":
		turrets.append({"pos": Vector2(c), "cell": c, "range": spec["range"], "rate": spec["rate"],
			"cooldown": 0.0, "target": -1, "best": 1e9, "mg": what == "mg"})
		_apply_gun_upgrades(turrets[-1])
	if what == "light":
		lights.append(c)
	if what == "catapult":
		catapults.append({"pos": center_of(c), "cell": c, "cooldown": 1.0, "arm": 0.0})
	if not free:
		scrap -= int(spec["cost"])
	_recompute_power()
	_repath_dirty = true
	structures_changed = true


func repair_cost(c: Vector2i) -> int:
	c = anchor_of(c)
	if not structures.has(c):
		return 0
	var st: Dictionary = structures[c]
	var missing := 1.0 - float(st["hp"]) / float(st["max_hp"])
	return ceili(float(BUILD[st["kind"]]["cost"]) * missing * REPAIR_SHARE)


## Repairing by day: pay for the missing HP, cheaper than rebuilding.
func _repair(c: Vector2i) -> void:
	c = anchor_of(c)
	var cost := repair_cost(c)
	if phase != "day" or cost <= 0 or scrap < cost:
		return
	scrap -= cost
	structures[c]["hp"] = structures[c]["max_hp"]
	_repath_dirty = true


## Selling by day refunds the cost, scaled by how damaged it is.
func _sell(c: Vector2i) -> void:
	if phase == "day" and mines.has(c):
		mines.erase(c)
		scrap += int(BUILD["mine"]["cost"])
		return
	c = anchor_of(c)
	if phase != "day" or not structures.has(c):
		return
	var st: Dictionary = structures[c]
	scrap += floori(float(BUILD[st["kind"]]["cost"]) * float(st["hp"]) / float(st["max_hp"]))
	_remove_structure(c)


func _remove_structure(c: Vector2i) -> void:
	_remove_structure_only(c)
	_rebuild_lure()


func _remove_structure_only(c: Vector2i) -> void:
	var was: String = structures[c]["kind"] if structures.has(c) else ""
	for q: Vector2i in cells_of(was, c):
		parts.erase(q)
		grid.set_terrain(q, TileGrid.Terrain.OPEN)
	structures.erase(c)
	_wallm[grid.index_of(c)] = 0
	for t: Dictionary in turrets.duplicate():
		if t["cell"] == c:
			turrets.erase(t)
	for t: Dictionary in catapults.duplicate():
		if t["cell"] == c:
			catapults.erase(t)
	lights.erase(c)
	if manned.has(c):
		var who: String = manned[c]
		manned.erase(c)
		crew_names.erase(who)
		crew -= 1
		messages.append("%s was killed at the %s (crew %d)." % [who, "catapult" if was == "catapult" else "gun", crew])
	_recompute_power()
	_repath_dirty = true
	structures_changed = true


## Hits the building covering cell c (any of its cells).
func _damage_structure(c: Vector2i, amount: float) -> void:
	c = anchor_of(c)
	if c.x < 0:
		return
	var st: Dictionary = structures[c]
	st["hp"] = float(st["hp"]) - amount
	if float(st["hp"]) <= 0.0:
		var mid := center_of(c)
		_splats.append({"p": mid, "t": 3.0})
		messages.append("A %s was destroyed." % st["kind"])
		events.append(["crash", mid])
		_remove_structure(c)
		_cheer(mid, 6.0)


# --- Waves -------------------------------------------------------------------------

## Picks tonight's spawn points: edge cells spread around the map.
func _pick_spawn_points() -> void:
	spawn_points.clear()
	var want: int = SPAWN_POINTS[mini(night, NIGHTS) - 1] + (1 if night > NIGHTS else 0)
	var tries := 0
	while spawn_points.size() < want and tries < 500:
		tries += 1
		var c: Vector2i = _edge_cells[_rng.randi() % _edge_cells.size()]
		var ok := true
		for other: Vector2i in spawn_points:
			if TileGrid.distance(c, other) < 25:
				ok = false
		if ok:
			spawn_points.append(c)
	_temper.clear()
	for k: int in range(spawn_points.size()):
		_temper.append(_rng.randi_range(TEMPER_MIN, TEMPER_MAX))


func _start_night() -> void:
	if phase != "day":
		return
	phase = "night"
	_begin_weather()
	_last_stand = false
	_last_spawn = 0.0
	_warlord_sent = false
	_scout_t = 0.0
	_seen.clear()
	warlord_at = Vector2(-999, -999)
	planner.clear_danger()
	_resolve_expeditions()
	event = ""
	to_spawn = roundi(wave_size(night) * (1.0 + NOISE_PER_CACHE * noise) * (1.0 - NEST_CUT * nests_burned))
	nests_burned = 0
	_setup_bands()
	_spawn_acc = 0.0
	scare_cooldown = 0.0
	for k: String in cooldowns:
		cooldowns[k] = 0.0
	_flares.clear()
	messages.append(("Night %d: %d aliens and the OVERLORD." if is_boss_night(night) else "Night %d: %d aliens.") % [night, to_spawn])


func _end_night() -> void:
	_end_weather()
	if keeper_down > 0.0:
		keeper["pos"] = Vector2(beacon + Vector2i(0, 1))
	keeper_down = 0.0
	keeper_hp = keeper_max_hp()
	var share := clampf(survivors / INTEL_FULL, 0.0, 1.0)
	_intel_share = share
	planner.remember(share)
	planner.clear_danger()
	survivors = 0
	if night == NIGHTS and not endless:
		phase = "won"
		messages.append("The ship has landed! You held all %d nights." % NIGHTS)
	else:
		var pay := DAWN_SCRAP + DAWN_SCRAP_PER_NIGHT * night
		scrap += pay
		night += 1
		phase = "day"
		_pick_spawn_points()
		plan_wave()
		_scatter_finds()
		_pick_event()
		messages.append("Dawn: +%d scrap. %d%% of what they saw got back." % [pay, roundi(share * 100.0)])


func _spawn_tick(delta: float) -> void:
	if to_spawn <= 0:
		return
	_scout_t -= delta
	if _scout_t <= 0.0:
		_scout_t = SCOUT_EVERY
		for k: int in range(SCOUTS):
			if n >= CAPACITY:
				break
			var ssp: Vector2i = spawn_points[_rng.randi() % spawn_points.size()]
			_add_raider(Vector2(ssp))
			kind[n - 1] = 0
			hp[n - 1] = 1
			scout[n - 1] = 1
			caution[n - 1] = 10
			nerve[n - 1] = 0.5
	_spawn_acc += float(wave_size(night)) / WAVE_SECONDS * delta
	while _spawn_acc >= 1.0 and to_spawn > 0 and n < CAPACITY:
		_spawn_acc -= 1.0
		to_spawn -= 1
		_last_spawn = _night_time
		var sp: Vector2i = spawn_points[_pick_band()]
		var at := Vector2(sp) + Vector2(_rng.randf_range(-0.8, 0.8), _rng.randf_range(-0.8, 0.8))
		at = at.clamp(Vector2.ZERO, Vector2(MAP_W - 1, MAP_H - 1))
		if not _open(at):
			at = Vector2(sp)
		_add_raider(at)
		if is_boss_night(night) and not _warlord_sent and to_spawn < wave_size(night) / 2 and n < CAPACITY:
			_warlord_sent = true
			_roar_t = 4.0
			_add_raider(at)
			var w := n - 1
			kind[w] = 3
			hp[w] = WARLORD_HP
			boss[w] = 1
			courage[w] = 1.0
			caution[w] = 0
			messages.append("The OVERLORD is here. Kill it to break them.")


func _add_raider(at: Vector2) -> void:
	var i := n
	n += 1
	var roll := _rng.randf()
	var t := 0
	var acc := 0.0
	if is_boss_night(night) and roll < 0.12:
		roll = 2.0   # the warlord's escort: extra brutes
		t = 1
	for j: int in range(wave_weights.size()):
		acc += wave_weights[j]
		if roll <= acc:
			t = j
			break
	if roll > 1.5:
		t = 1
	kind[i] = t
	hp[i] = TYPE_HP[t]
	courage[i] = _rng.randf_range(0.7, 1.0)
	# Caution: a rough bell curve over -5..+5, so most are near 0.
	var tmp := 0
	var spi := spawn_points.find(Vector2i(at.round()))
	if spi < 0:
		var best := 1e9
		for k: int in range(spawn_points.size()):
			var dd := Vector2(spawn_points[k]).distance_squared_to(at)
			if dd < best:
				best = dd
				spi = k
	if spi >= 0 and spi < _temper.size():
		tmp = _temper[spi]
	caution[i] = clampi(5 + tmp + _rng.randi_range(-3, 3) + _rng.randi_range(-2, 2), 0, 10)
	courage[i] = clampf(comfort_target(i) + _rng.randf_range(0.0, 0.2), 0.0, 1.0)
	group[i] = maxi(spi, 0)
	holding[i] = 0
	if group[i] < bands.size():
		bands[group[i]]["spawned"] = int(bands[group[i]]["spawned"]) + 1
	pace[i] = _rng.randf_range(PACE_MIN, PACE_MAX)
	fleeing[i] = 0
	boss[i] = 0
	scout[i] = 0
	fury[i] = 0.0
	flash[i] = 0.0
	act[i] = Act.PUSH
	decide_t[i] = _rng.randf() * DECIDE_EVERY
	dam_t[i] = 0.0
	# Nerve varies a lot between individuals: most are steady, some brittle,
	# a few fearless.
	nerve[i] = clampf(_rng.randfn(0.85, 0.35), 0.25, 1.7)
	flee_t[i] = 0.0
	born[i] = _night_time
	stepped_at[i] = _frame
	pos[i] = at
	prev[i] = at
	bucket_of[i] = _bucket(at)
	dens[bucket_of[i]] += 1


## Removes raider i by moving the last live raider into its row.
func _remove_raider(i: int) -> void:
	if holding[i] == 1 and group[i] < bands.size():
		bands[group[i]]["gathered"] = int(bands[group[i]]["gathered"]) - 1
	dens[bucket_of[i]] -= 1
	if fleeing[i]:
		fear[bucket_of[i]] -= 1
	n -= 1
	if i != n:
		pos[i] = pos[n]
		prev[i] = prev[n]
		kind[i] = kind[n]
		hp[i] = hp[n]
		courage[i] = courage[n]
		fleeing[i] = fleeing[n]
		caution[i] = caution[n]
		boss[i] = boss[n]
		scout[i] = scout[n]
		nerve[i] = nerve[n]
		fury[i] = fury[n]
		pace[i] = pace[n]
		flash[i] = flash[n]
		group[i] = group[n]
		holding[i] = holding[n]
		act[i] = act[n]
		decide_t[i] = decide_t[n]
		dam_t[i] = dam_t[n]
		flee_t[i] = flee_t[n]
		born[i] = born[n]
		stepped_at[i] = stepped_at[n]
		bucket_of[i] = bucket_of[n]
	for s: Dictionary in turrets:
		_retarget(s, i)
	_retarget(keeper, i)


func _retarget(s: Dictionary, removed: int) -> void:
	if s["target"] == removed or s["target"] >= n:
		s["target"] = -1
		s["best"] = 1e9


# --- Horde step ---------------------------------------------------------------------

func _bucket(p: Vector2) -> int:
	return (int((p.x + 0.5) / BUCKET) + 1) + (int((p.y + 0.5) / BUCKET) + 1) * _bw


func _relocate(i: int, np: Vector2) -> void:
	var b := bucket_of[i]
	var nb := _bucket(np)
	pos[i] = np
	if nb != b:
		dens[b] -= 1
		dens[nb] += 1
		if fleeing[i]:
			fear[b] -= 1
			fear[nb] += 1
		bucket_of[i] = nb


func _set_fleeing(i: int, value: bool) -> void:
	if bool(fleeing[i]) == value:
		return
	fleeing[i] = 1 if value else 0
	fear[bucket_of[i]] += 1 if value else -1


func _step(from: int, to: int, dt: float) -> void:
	var w := MAP_W
	var bw := _bw
	var kp: Vector2 = keeper["pos"]
	var kr2: float = float(keeper["range"]) ** 2
	var i := from
	while i < mini(to, n):
		var p := pos[i]
		prev[i] = p
		stepped_at[i] = _frame
		var b := bucket_of[i]
		var t := kind[i]
		var c := courage[i]
		if fleeing[i] and p.distance_squared_to(warlord_at) < WARLORD_RALLY * WARLORD_RALLY:
			c += 0.8 * dt   # the warlord's bellowing steadies them
		if boss[i]:
			c = 1.0
			warlord_at = p
			_roar_t -= dt
			if _roar_t <= 0.0:
				_roar_t = ROAR_EVERY
				_roar(p)
		if fury[i] > 0.0:
			fury[i] -= dt
			c = maxf(c, 0.9)
		else:
			c -= (shock[b] * SHOCK_FEAR + fear[b] * CONTAGION) * TYPE_FEAR[t] * nerve[i] * (1.0 + (caution[i] - 5) * CAUTION_FEAR) * dt
		# Stance drifts with where it stands and what it's doing (v1's
		# position values), on top of the fear events above.
		if boss[i] == 0 and fury[i] <= 0.0:
			c += (position_value(p) + float(ACT_NERVE[act[i]])) * dt
		c = clampf(c, 0.0, 1.0)
		courage[i] = c
		decide_t[i] -= dt
		if decide_t[i] <= 0.0:
			decide_t[i] += DECIDE_EVERY * _rng.randf_range(0.8, 1.2)
			if not fleeing[i]:
				act[i] = decide(i)
		# Panic and rally sit relative to the comfort target, so a desperate
		# alien (low target) doesn't break at the first scare.
		var tgt := comfort_target(i)
		if not fleeing[i] and c < minf(PANIC_AT, maxf(0.08, tgt - 0.2)):
			_set_fleeing(i, true)
		elif fleeing[i] and c > minf(RALLY_AT, tgt):
			_set_fleeing(i, false)
			flee_t[i] = 0.0
		if not fleeing[i] and t >= 2:
			_type_actions(i, t, b)
		if caution[i] > 0 and scout[i] == 0 and _rng.randf() < dt / IMPATIENCE_SECONDS:
			caution[i] -= 1
		var cx := clampi(roundi(p.x), 0, w - 1)
		var cy := clampi(roundi(p.y), 0, MAP_H - 1)
		# The chosen action sets the route; the furious charge regardless.
		var a := Act.CHARGE if fury[i] > 0.0 else int(act[i])
		if scout[i] != 0 or boss[i] != 0:
			a = Act.PUSH   # scouts and the overlord keep to their errand
		var dir: Vector2 = flows[_act_field(t, a) if scout[i] == 0 else _field_of(t, caution[i])][cx + cy * w]
		var speed := SPEED * _wx_speed * pace[i] * (FURY_SPEED if fury[i] > 0.0 else float(ACT_SPEED[a]))
		if a == Act.HOLD:
			dir = _hold_dir(Vector2i(cx, cy), dir)
		if fleeing[i]:
			dir = flee_field[cx + cy * w]
			speed = FLEE_SPEED
			flee_t[i] += dt
		elif dir != Vector2.ZERO:
			var ahead := Vector2i(cx, cy) + Vector2i(dir.round())
			if occupied(ahead) and p.distance_squared_to(Vector2(ahead)) < 1.0:
				if t == 4:
					# Sapper: the charge goes off against the wall.
					_sapper_blast(Vector2(ahead))
					_kill(i, Vector2.ZERO, 2.0)
					continue
				_damage_structure(ahead, (WARLORD_DPS if boss[i] else TYPE_DPS[t]) * dt)
				speed = 0.0
		# The bloodthirsty go for any gun or light they pass.
		if not fleeing[i] and scout[i] == 0 and a != Act.HOLD and (a == Act.CHARGE or caution[i] <= AGGRO_CAUTION) and _lure.size() > 0:
			var li := _lure[cx + cy * w]
			if li >= 0:
				var lc := grid.cell_at_index(li)
				if occupied(lc):
					if p.distance_squared_to(Vector2(lc)) < 1.0:
						_damage_structure(lc, maxf(TYPE_DPS[t], 0.5) * dt)
						speed = 0.0
					elif _clear_line(p, Vector2(lc)):
						# Only when it can actually get there: a gun up on a cliff
						# would just have them pacing along the foot of it.
						dir = (Vector2(lc) - p).normalized()
		if scout[i] != 0 and not fleeing[i]:
			speed = SCOUT_SPEED
			if scout[i] == 2:
				dir = flee_field[cx + cy * w]
			else:
				_scout_look(p)
				if (dist[cx + cy * w] >= 0 and dist[cx + cy * w] <= SCOUT_TURN_BACK) or _night_time - born[i] > 45.0:
					scout[i] = 2
		# Massing: wait at the warband's staging point until it charges.
		if holding[i] == 3 and group[i] < bands.size():
			# Regrouping: an orderly pull-back, not a rout. Back out of
			# reach, then round to the new flank and wait for the band.
			if fleeing[i]:
				_set_fleeing(i, false)
				flee_t[i] = 0.0
			var bd: Dictionary = bands[group[i]]
			speed = SPEED * _wx_speed * pace[i]   # on the move, whatever they last decided
			if float(bd["regroup"]) > REGROUP_MAX - REGROUP_BACK:
				dir = flee_field[cx + cy * w]
			elif bd.has("flank_cost"):
				# Round the outside to the new flank, away from the guns.
				var fc: PackedFloat32Array = bd["flank_cost"]
				var here_i := cx + cy * w
				if fc[here_i] < 3.0:
					speed *= 0.15
					dir = Vector2.from_angle(_rng.randf() * TAU)
				else:
					var best_j := -1
					for oy: int in range(-1, 2):
						for ox: int in range(-1, 2):
							var nx := cx + ox
							var ny := cy + oy
							if (ox != 0 or oy != 0) and nx >= 0 and ny >= 0 and nx < w and ny < MAP_H:
								var j := nx + ny * w
								if fc[j] < fc[here_i] and (best_j < 0 or fc[j] < fc[best_j]):
									best_j = j
					dir = (Vector2(best_j % w, best_j / w) - p).normalized() if best_j >= 0 else Vector2.ZERO
			else:
				speed *= 0.15
				dir = Vector2.from_angle(_rng.randf() * TAU)
		elif holding[i] < 2 and not fleeing[i] and scout[i] == 0 and fury[i] <= 0.0 and boss[i] == 0 and group[i] < bands.size():
			var st_d: int = bands[group[i]]["stage"]
			var here := dist[cx + cy * w]
			# Only at the staging point itself: anyone who came another way
			# carries on, or the whole swarm would stand in a ring round the base.
			if st_d >= 0 and here >= 0 and here <= st_d and p.distance_squared_to(Vector2(bands[group[i]]["cell"])) < STAGE_RADIUS * STAGE_RADIUS:
				if holding[i] == 0:
					holding[i] = 1
					bands[group[i]]["gathered"] = int(bands[group[i]]["gathered"]) + 1
				speed *= 0.15   # milling about
				dir = Vector2.from_angle(_rng.randf() * TAU)
		# Spitters walk up to a generator in range to snipe it.
		if t == 2 and not fleeing[i] and holding[i] != 1:
			for gc: Vector2i in _generators:
				var gd := p.distance_to(Vector2(gc))
				if gd < SABOTAGE_RANGE and gd > SNIPER_RANGE - 0.5 and _night_time - born[i] < 60.0:
					var to_gen := (Vector2(gc) - p).normalized()
					# Only straight at it when the way is open; a cliff in
					# between means following the route round instead.
					if _open(p + to_gen * 0.7) and _open(p + to_gen * 1.5):
						dir = to_gen
					break
		# Raiders close to the keeper go for them instead of the beacon.
		if not fleeing[i] and keeper_down <= 0.0 and p.distance_squared_to(kp) < 4.0:
			dir = (kp - p).normalized()
		var push := Vector2.ZERO
		var d := dens[b]
		if d > CROWD:
			push = Vector2(dens[b - 1] - dens[b + 1], dens[b - bw] - dens[b + bw]) * PUSH
			push += Vector2(_rng.randf() - 0.5, _rng.randf() - 0.5) * PUSH * d
		var np := p + dir * speed * dt + push * dt
		if not _open(np):
			if _open(Vector2(np.x, p.y)):
				np = Vector2(np.x, p.y)
			elif _open(Vector2(p.x, np.y)):
				np = Vector2(p.x, np.y)
			else:
				np = p
		var ncx := clampi(roundi(np.x), 0, w - 1)
		var ncy := clampi(roundi(np.y), 0, MAP_H - 1)
		if mines.has(Vector2i(ncx, ncy)):
			mines.erase(Vector2i(ncx, ncy))
			_relocate(i, np)
			_explode(Vector2(ncx, ncy), float(BUILD["mine"]["radius"]), 2.0)
			continue
		if not fleeing[i] and Vector2i(ncx, ncy) == beacon:
			beacon_hp -= 1
			_remove_raider(i)
			continue
		if scout[i] == 2 and (grid.is_edge(Vector2i(ncx, ncy)) or _night_time - born[i] > 100.0):
			survivors += 10   # a scout's report is worth a lot
			_remove_raider(i)
			continue
		if fleeing[i] and (grid.is_edge(Vector2i(ncx, ncy)) or flee_t[i] > SCATTER_SECONDS):
			routs += 1
			survivors += 1
			_remove_raider(i)
			continue
		_relocate(i, np)
		for s: Dictionary in turrets:
			var dd: float = np.distance_squared_to(s["pos"])
			var r: float = s["range"]
			if dd <= r * r and dd < float(s["best"]) and _sight(s["cell"], np):
				s["best"] = dd
				s["target"] = i
		var kd := np.distance_squared_to(kp)
		if kd < KEEPER_REACH * KEEPER_REACH and not fleeing[i] and keeper_down <= 0.0:
			keeper_hp -= maxf(TYPE_DPS[t], 0.5) * dt
		if kd <= kr2 and kd < float(keeper["best"]) and _sight(Vector2i(kp.round()), np):
			keeper["best"] = kd
			keeper["target"] = i
		i += 1


## Walkable all the way from a to b (structures at b count as reachable).
func _clear_line(a: Vector2, b: Vector2) -> bool:
	var steps := ceili(a.distance_to(b) * 2.0)
	for k: int in range(1, steps):
		var q := a.lerp(b, float(k) / steps)
		var c := Vector2i(roundi(q.x), roundi(q.y))
		if c != Vector2i(roundi(b.x), roundi(b.y)) and not _open(q) and not occupied(c):
			return false
	return true


# --- Stance and decisions ---------------------------------------------------

## The stance this alien is comfortable at: careful ones want more.
## Time on the map wears it down too: stragglers get desperate.
func comfort_target(i: int) -> float:
	var age := maxf(0.0, _night_time - born[i] - STANCE_PATIENCE)
	return maxf(STANCE_T_MIN, STANCE_T_BASE - STANCE_T_PER_NIGHT * (night - 1) + (caution[i] - 5) * STANCE_T_PER_CAUTION - age * STANCE_T_DECAY)


## Stance per second for standing at p: what the swarm knows of the danger
## there, light, and how many of its own are packed round it.
func position_value(p: Vector2) -> float:
	if _pv.size() != grid.cell_count():
		_refresh_pv()
	var ix := grid.index_of(Vector2i(clampi(roundi(p.x), 0, MAP_W - 1), clampi(roundi(p.y), 0, MAP_H - 1)))
	var v := _pv[ix]
	var b := _bucket(p)
	if b >= 0 and b < dens.size():
		v += minf(float(dens[b] - 1) * POS_CROWD, POS_CROWD_MAX)
	return v


func _refresh_pv() -> void:
	var cells := grid.cell_count()
	_pv.resize(cells)
	_lit.resize(cells)
	_lit.fill(0)
	# The beacon's own lamp lights the ground round it.
	var br := ceili(BEACON_LIGHT)
	for dy: int in range(-br, br + 1):
		for dx: int in range(-br, br + 1):
			var q := beacon + Vector2i(dx, dy)
			if grid.in_bounds(q) and dx * dx + dy * dy <= BEACON_LIGHT * BEACON_LIGHT:
				_lit[grid.index_of(q)] = 1
	for ix: int in range(cells):
		var d := minf(planner.danger[ix] + planner.known[ix], POS_DANGER_CAP)
		_pv[ix] = d * POS_DANGER + (POS_QUIET if d < 0.5 else 0.0)
	var r: float = light_radius()
	var ri := ceili(r)
	for c: Vector2i in lights:
		if not is_powered(c):
			continue
		for dy: int in range(-ri, ri + 1):
			for dx: int in range(-ri, ri + 1):
				var q := c + Vector2i(dx, dy)
				if grid.in_bounds(q) and dx * dx + dy * dy <= r * r:
					var ix := grid.index_of(q)
					var d := minf(planner.danger[ix] + planner.known[ix], POS_DANGER_CAP)
					_pv[ix] = d * POS_DANGER + POS_LIT
					_lit[ix] = 1


func _act_field(t: int, a: int) -> int:
	return TYPE_FIELD[t] * BAND_DANGER_WEIGHT.size() + int(ACT_FIELD[a])


## Holding back: the darkest, safest cell next to it (or stay).
func _hold_dir(c: Vector2i, fallback: Vector2) -> Vector2:
	var best := position_value(Vector2(c)) + 0.005
	var out := Vector2.ZERO
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
		var q := c + d
		if not grid.in_bounds(q) or not grid.is_passable(q) or occupied(q):
			continue
		var v := position_value(Vector2(q))
		if v > best:
			best = v
			out = Vector2(d).normalized()
	return out if out != Vector2.ZERO else fallback * 0.0


## Weighs the four actions for alien i. Each entry: act, predicted stance,
## utility, in_band. Pure: the inspector calls it too.
func evaluate(i: int) -> Array:
	var p := pos[i]
	var c := Vector2i(clampi(roundi(p.x), 0, MAP_W - 1), clampi(roundi(p.y), 0, MAP_H - 1))
	var here := dist[grid.index_of(c)]
	var s := courage[i]
	var tgt := comfort_target(i)
	var out: Array = []
	for a: int in range(4):
		var dest := c
		if a != Act.HOLD:
			var f := flows[_act_field(kind[i], a)]
			for _k: int in range(LOOKAHEAD):
				var d: Vector2 = f[grid.index_of(dest)]
				if d == Vector2.ZERO:
					break
				var nx := dest + Vector2i(d.round())
				if not grid.in_bounds(nx):
					break
				dest = nx
		var pv := position_value(Vector2(dest))
		if a == Act.HOLD:
			var hd := _hold_dir(c, Vector2.ZERO)
			pv = maxf(pv, position_value(Vector2(c) + hd))
		var s2 := clampf(s + (pv + float(ACT_NERVE[a])) * DECIDE_EVERY * 2.0, 0.0, 1.0)
		var there := dist[grid.index_of(dest)]
		var progress := float(here - there) if here >= 0 and there >= 0 else 0.0
		var util := progress * float(ACT_SPEED[a]) + float(ACT_BONUS[a])
		out.append({"act": a, "stance": s2, "utility": util, "in_band": absf(s2 - tgt) <= STANCE_BAND})
	return out


## In a flare's glow.
func flare_lit(p: Vector2) -> bool:
	var r: float = ABILITIES["flare"]["radius"]
	for f: Dictionary in _flares:
		if p.distance_squared_to(f["p"]) < r * r:
			return true
	return false


## Lit by a powered floodlight or a flare: guns don't miss there.
func is_lit(p: Vector2) -> bool:
	if _lit.size() == grid.cell_count():
		var c := Vector2i(clampi(roundi(p.x), 0, MAP_W - 1), clampi(roundi(p.y), 0, MAP_H - 1))
		if _lit[grid.index_of(c)] != 0:
			return true
	return flare_lit(p)


## Known danger at a cell (what the swarm has learned plus fresh deaths).
func _deadly(c: Vector2i) -> float:
	var ix := grid.index_of(c)
	return planner.danger[ix] + planner.known[ix]


## How many aliens stand within r tiles of p (from the bucket counts).
func crowd_near(p: Vector2, r: float) -> int:
	var k := ceili(r / BUCKET)
	var bx := clampi(floori(p.x / BUCKET), 0, _bw - 1)
	var by := clampi(floori(p.y / BUCKET), 0, dens.size() / _bw - 1)
	var total := 0
	for y: int in range(maxi(0, by - k), mini(dens.size() / _bw, by + k + 1)):
		var row := y * _bw
		for x: int in range(maxi(0, bx - k), mini(_bw, bx + k + 1)):
			total += dens[row + x]
	return total


## Dam and break, for an alien whose way ahead runs into a kill zone while it
## still stands outside one: hold at the edge, charge in with the crowd once
## it's big enough, or go round after waiting too long. -1: not at a dam.
func _dam(i: int, options: Array) -> int:
	if night < DAM_FROM_NIGHT or scout[i] != 0 or boss[i] != 0 or fury[i] > 0.0:
		return -1
	var c := Vector2i(clampi(roundi(pos[i].x), 0, MAP_W - 1), clampi(roundi(pos[i].y), 0, MAP_H - 1))
	if _deadly(c) >= KILLZONE:
		return -1   # already in it: the usual weighing
	var push_dest := _lookahead(i, Act.PUSH)
	if _deadly(push_dest) < KILLZONE:
		dam_t[i] = 0.0
		return -1
	if crowd_near(pos[i], DAM_RADIUS) >= DAM_SIZE:
		# Break: everyone at the edge goes in together.
		_break_dam(pos[i])
		return Act.CHARGE
	dam_t[i] += DECIDE_EVERY
	if dam_t[i] > DAM_PATIENCE and _deadly(_lookahead(i, Act.CAREFUL)) < KILLZONE:
		return Act.CAREFUL
	return Act.HOLD


## The overlord's roar: the swarm around it rallies and charges.
func _roar(p: Vector2) -> void:
	roars += 1
	var r2 := ROAR_RADIUS * ROAR_RADIUS
	for j: int in range(n):
		if pos[j].distance_squared_to(p) < r2 and scout[j] == 0:
			if fleeing[j]:
				_set_fleeing(j, false)
				flee_t[j] = 0.0
			courage[j] = maxf(courage[j], 0.9)
			fury[j] = maxf(fury[j], ROAR_FURY)
	events.append(["roar", p])
	_blasts.append({"p": p, "t": 0.0, "r": ROAR_RADIUS, "roar": true})
	if roars == 1:
		messages.append("The overlord roars: the swarm charges!")


func _break_dam(p: Vector2) -> void:
	var r2 := DAM_RADIUS * DAM_RADIUS
	for j: int in range(n):
		if not fleeing[j] and scout[j] == 0 and pos[j].distance_squared_to(p) < r2:
			fury[j] = maxf(fury[j], BREAK_FURY)
			act[j] = Act.CHARGE


## Where action a's field leads alien i in LOOKAHEAD steps.
func _lookahead(i: int, a: int) -> Vector2i:
	var dest := Vector2i(clampi(roundi(pos[i].x), 0, MAP_W - 1), clampi(roundi(pos[i].y), 0, MAP_H - 1))
	var f := flows[_act_field(kind[i], a)]
	for _k: int in range(LOOKAHEAD):
		var d: Vector2 = f[grid.index_of(dest)]
		if d == Vector2.ZERO:
			break
		var nx := dest + Vector2i(d.round())
		if not grid.in_bounds(nx):
			break
		dest = nx
	return dest


## v1's rule: the most useful action that keeps the stance in the band, or
## failing that the one that lands closest to it.
func decide(i: int) -> int:
	var a := _decide(i)
	# Nobody waits in the dark all night: past its patience (shorter in fog,
	# where it can't see what it fears) a holding alien stops waiting and edges in the careful way.
	if a == Act.HOLD and boss[i] == 0 and scout[i] == 0 and _night_time - born[i] > IMPATIENT * (FOG_IMPATIENT if weather == "fog" else 1.0):
		return Act.CAREFUL
	return a


func _decide(i: int) -> int:
	var options := evaluate(i)
	var dam := _dam(i, options)
	if dam >= 0:
		return dam
	var tgt := comfort_target(i)
	var best := -1
	var best_u := -1e9
	for o: Dictionary in options:
		var u: float = float(o["utility"]) + _rng.randf() * 0.3
		if o["in_band"] and u > best_u:
			best_u = u
			best = o["act"]
	if best >= 0:
		return best
	var best_gap := 1e9
	for o: Dictionary in options:
		var gap := absf(float(o["stance"]) - tgt) - float(o["utility"]) * 0.001
		if gap < best_gap:
			best_gap = gap
			best = o["act"]
	return best


# --- Weather and bridges -----------------------------------------------------

func _pick_weather() -> void:
	weather = "clear"
	if night < 2:
		return
	var r := _rng.randf()
	for k: String in WEATHER_ODDS:
		r -= float(WEATHER_ODDS[k])
		if r <= 0.0:
			weather = k
			return


func weather_text() -> String:
	return String(WEATHER[weather]["text"])


func _begin_weather() -> void:
	_wx_speed = wx("speed")
	for st: Dictionary in turrets:
		_apply_gun_upgrades(st)
	_apply_keeper_upgrades()
	if weather == "snow" and not water.is_empty():
		_set_frozen(true)
	_refresh_pv()


func _end_weather() -> void:
	_set_frozen(false)
	phase = "dawn"   # so the guns get their clear-weather range back
	for st: Dictionary in turrets:
		_apply_gun_upgrades(st)
	_apply_keeper_upgrades()
	_wx_speed = 1.0


## Snow freezes the river: every river cell, blown bridges too, is walkable
## until dawn.
func _set_frozen(on: bool) -> void:
	if frozen == on:
		return
	frozen = on
	for c: Vector2i in water:
		grid.set_terrain(c, TileGrid.Terrain.OPEN if on else TileGrid.Terrain.ROCK)
	for c: Vector2i in blown:
		grid.set_terrain(c, TileGrid.Terrain.OPEN if on else TileGrid.Terrain.ROCK)
	_terrain_changed()
	if on:
		messages.append("The river has frozen.")


func _terrain_changed() -> void:
	if planner != null:
		planner.rebuild_static()
		dist = planner.dist
		flee_field = planner.flee
		_edge_cells = planner.edge_cells
	_build_flow()
	structures_changed = true


## Splits cells into connected groups (4-neighbours): one per bridge.
func _group_cells(cells: Array[Vector2i]) -> Array:
	var left := {}
	for c: Vector2i in cells:
		left[c] = true
	var out: Array = []
	while not left.is_empty():
		var start: Vector2i = left.keys()[0]
		var group_cells: Array[Vector2i] = []
		var todo: Array[Vector2i] = [start]
		left.erase(start)
		while not todo.is_empty():
			var c: Vector2i = todo.pop_back()
			group_cells.append(c)
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if left.has(c + d):
					left.erase(c + d)
					todo.append(c + d)
		out.append(group_cells)
	return out


## The bridge a cell belongs to, or -1.
func bridge_at(c: Vector2i) -> int:
	for k: int in range(bridges.size()):
		if c in bridges[k]:
			return k
	return -1


func bridge_is_blown(k: int) -> bool:
	return k >= 0 and blown.has(bridges[k][0])


## Blows a bridge (any time). Aliens on it drop into the river.
func blow_bridge(c: Vector2i) -> bool:
	var k := bridge_at(c)
	if k < 0 or bridge_is_blown(k) or scrap < BRIDGE_BLOW_COST or phase not in ["day", "night"]:
		return false
	scrap -= BRIDGE_BLOW_COST
	var cells: Array = bridges[k]
	for bc: Vector2i in cells:
		blown[bc] = true
		if not frozen:
			grid.set_terrain(bc, TileGrid.Terrain.ROCK)
	var i := 0
	var fell := 0
	while i < n:
		if Vector2i(pos[i].round()) in cells and not frozen:
			_corpse(pos[i], Vector2.ZERO, kind[i], 0.2)
			kills += 1
			fell += 1
			_remove_raider(i)
		else:
			i += 1
	events.append(["boom", Vector2(cells[cells.size() / 2])])
	_terrain_changed()
	messages.append("Bridge blown!" + (" %d aliens went into the river." % fell if fell > 0 else ""))
	return true


func rebuild_bridge(c: Vector2i) -> bool:
	var k := bridge_at(c)
	if k < 0 or not bridge_is_blown(k) or scrap < BRIDGE_REBUILD_COST or phase != "day":
		return false
	scrap -= BRIDGE_REBUILD_COST
	for bc: Vector2i in bridges[k]:
		blown.erase(bc)
		grid.set_terrain(bc, TileGrid.Terrain.OPEN)
	_terrain_changed()
	messages.append("Bridge rebuilt.")
	return true


## The last few of a night stop wavering and throw themselves at you, so a
## night doesn't end with a handful dithering in the dark.
func _check_last_stand() -> void:
	if _last_stand or to_spawn > 0 or _night_time - _last_spawn < LAST_STAND_AFTER:
		return
	var few := n <= maxi(LAST_STAND_MIN, roundi(wave_size(night) * LAST_STAND_SHARE))
	if not few and _night_time - _last_spawn < LAST_STAND_LATEST:
		return
	_last_stand = true
	for i: int in range(n):
		if scout[i] == 0:
			if fleeing[i]:
				_set_fleeing(i, false)
			fury[i] = 1e6
			courage[i] = 1.0
	if n >= 5:
		messages.append("The last %d charge!" % n)


## Seeing a building fall or the keeper drop emboldens everyone near.
func _cheer(at: Vector2, radius: float) -> void:
	var r2 := radius * radius
	for i: int in range(n):
		if pos[i].distance_squared_to(at) < r2:
			courage[i] = minf(1.0, courage[i] + CHEER)


func _open(p: Vector2) -> bool:
	var c := Vector2i(roundi(p.x), roundi(p.y))
	return grid.in_bounds(c) and grid.is_passable(c)


func _shoot(s: Dictionary, delta: float, color: Color) -> void:
	s["cooldown"] = float(s["cooldown"]) - delta
	if float(s["cooldown"]) > 0.0:
		return
	var i: int = s["target"]
	var r: float = s["range"]
	if i < 0 or i >= n or pos[i].distance_to(s["pos"]) > r:
		s["target"] = -1
		s["best"] = 1e9
		return
	s["cooldown"] = 1.0 / float(s["rate"])
	s["aim"] = (pos[i] - Vector2(s["pos"])).angle()
	_add_danger(pos[i], DANGER_PER_SHOT, 1)
	_tracers.append({"a": s["pos"], "b": pos[i], "t": 0.08, "color": color})
	events.append(["mg" if s.get("mg", false) else "shot", Vector2(s["pos"])])
	s["target"] = -1
	s["best"] = 1e9
	if not is_lit(pos[i]) and _rng.randf() > DARK_HIT:
		misses += 1
		return   # a miss in the dark
	hp[i] -= 1
	flash[i] = 0.12
	var push_dir := (pos[i] - Vector2(s["pos"])).normalized()
	if hp[i] == 0:
		# The others work out roughly where that came from and how far it reaches.
		var g := THREAT_GUESS * wx("guess")
		var guess := Vector2(s["pos"]) + Vector2(_rng.randf_range(-g, g), _rng.randf_range(-g, g))
		planner.add_threat_area(guess, r * 0.8, THREAT_PER_KILL)
		s["kills"] = int(s.get("kills", 0)) + 1
		_kill(i, push_dir)
	else:
		# A hit that doesn't kill still staggers them back.
		var np := pos[i] + push_dir * KNOCKBACK
		if _open(np):
			_relocate(i, np)


func _kill(i: int, push_dir: Vector2 = Vector2.ZERO, blast: float = 1.0) -> void:
	kills += 1
	if group[i] < bands.size():
		bands[group[i]]["lost"] = int(bands[group[i]]["lost"]) + 1
		bands[group[i]]["recent"] = float(bands[group[i]].get("recent", 0.0)) + 1.0
		bands[group[i]]["where"] = Vector2(bands[group[i]].get("where", Vector2.ZERO)) + pos[i]
		bands[group[i]]["wn"] = float(bands[group[i]].get("wn", 0.0)) + 1.0
	scrap += TYPE_SCRAP[kind[i]]
	if boss[i]:
		scrap += WARLORD_SCRAP
		warlord_at = Vector2(-999, -999)
		for k: int in range(3):
			_scare(pos[i], 10.0, true)
		_blasts.append({"p": pos[i], "t": 0.0, "r": 3.0})
		messages.append("The overlord is dead! (+%d scrap)" % WARLORD_SCRAP)
	var b := bucket_of[i]
	_corpse(pos[i], push_dir, kind[i], blast)
	_add_danger(pos[i], DANGER_PER_DEATH, 2)
	for dy: int in [-1, 0, 1]:
		for dx: int in [-1, 0, 1]:
			var nb := b + dx + dy * _bw
			if nb >= 0 and nb < shock.size():
				shock[nb] += SHOCK_PER_DEATH * (1.0 if dx == 0 and dy == 0 else 0.5)
	_remove_raider(i)


## Catapults: when loaded, aim at the raider in range standing in the densest
## crowd (from a sample), and lob a boulder that lands after `flight` seconds.
func _update_lights(delta: float) -> void:
	_light_t += delta
	if _light_t < 0.5:
		return
	_light_t -= 0.5
	var spec: Dictionary = BUILD["light"]
	var r: float = light_radius()
	var steps := ceili(r / BUCKET)
	for c: Vector2i in lights:
		if not is_powered(c):
			continue
		var at := Vector2(c)
		for iy: int in range(-steps, steps + 1):
			for ix: int in range(-steps, steps + 1):
				var off := Vector2(ix, iy) * BUCKET
				if off.length_squared() <= r * r:
					var b := _bucket(at + off)
					if b >= 0 and b < shock.size() and dens[b] > 0:
						shock[b] += float(spec["fear"])


func _update_catapults(delta: float) -> void:
	var spec: Dictionary = BUILD["catapult"]
	for cat: Dictionary in catapults:
		cat["arm"] = maxf(0.0, float(cat["arm"]) - delta * 3.0)
		cat["cooldown"] = float(cat["cooldown"]) - delta
		if float(cat["cooldown"]) > 0.0 or n == 0:
			continue
		var cp: Vector2 = cat["pos"]
		var best := -1
		var best_d := 0
		for _k: int in range(60):
			var i := _rng.randi() % n
			var dd := pos[i].distance_to(cp)
			if fleeing[i] or dd > float(spec["range"]) * wx("range") or dd < float(spec["min_range"]):
				continue
			var score := dens[bucket_of[i]] * (int(FLARE_FOCUS) if flare_lit(pos[i]) else 1)
			if score > best_d:
				best_d = score
				best = i
		if best < 0:
			cat["cooldown"] = 0.3
			continue
		cat["cooldown"] = 1.0 / (catapult_rate() * post_rate(cat["cell"]))
		cat["arm"] = 1.0
		cat["aim"] = (pos[best] - cp).angle()
		# Lead the target a little along its path.
		var to := pos[best] + flows[_field_of(kind[best], caution[best])][grid.index_of(Vector2i(pos[best].round()))] * SPEED * float(spec["flight"]) * 0.7
		_boulders.append({"from": cp, "to": to, "t": 0.0, "dur": float(spec["flight"])})
	for bo: Dictionary in _boulders.duplicate():
		bo["t"] = float(bo["t"]) + delta
		if float(bo["t"]) >= float(bo["dur"]):
			_boulders.erase(bo)
			_impact(bo["to"])
	for bl: Dictionary in _blasts.duplicate():
		bl["t"] = float(bl["t"]) + delta
		if float(bl["t"]) > 0.6:
			_blasts.erase(bl)


func _sapper_blast(at: Vector2) -> void:
	_blasts.append({"p": at, "t": 0.0, "r": SAPPER_RADIUS})
	var c := Vector2i(at.round())
	var hit := {}   # a big building takes the blast once, however many cells it covers
	for dy: int in range(-2, 3):
		for dx: int in range(-2, 3):
			var q := c + Vector2i(dx, dy)
			if occupied(q) and Vector2(q).distance_to(at) <= SAPPER_RADIUS:
				hit[anchor_of(q)] = true
	for a: Vector2i in hit:
		if structures.has(a):
			_damage_structure(a, SAPPER_DAMAGE)


## Per-type extras in the sim step: snipers fire at buildings in range,
## officers cancel part of the shock round them.
func _type_actions(i: int, t: int, b: int) -> void:
	if t == 2:
		if _rng.randf() < SNIPER_CHANCE:
			var p := pos[i]
			var best := Vector2i(-1, -1)
			var best_rank := 99
			for c: Vector2i in structures:
				var rank := -1 if c == marked else _sabotage_rank(c)
				if rank < best_rank and p.distance_to(center_of(c)) <= SNIPER_RANGE:
					best_rank = rank
					best = c
			if best.x >= 0:
				_tracers.append({"a": p, "b": center_of(best), "t": 0.1, "color": Color("#c8e03a")})
				var kind_hit: String = structures[best]["kind"]
				_damage_structure(best, SNIPER_DAMAGE)
				if kind_hit == "generator" and not structures.has(best):
					messages.append("Spitters destroyed a generator!")
				return
	elif t == 3:
		for dy: int in [-2, -1, 0, 1, 2]:
			for dx: int in [-2, -1, 0, 1, 2]:
				var nb := b + dx + dy * _bw
				if nb >= 0 and nb < shock.size():
					shock[nb] *= 1.0 - OFFICER_CALM


## A scout notes every defence within sight, once per night, for everyone.
## Spitters' target order: 0 generator, 1 light, 2 manned gun, 3 gun or MG,
## 4 catapult; walls and the rest are not worth the acid (99).
func _sabotage_rank(c: Vector2i) -> int:
	match structures[c]["kind"]:
		"generator":
			return 0
		"light":
			return 1
		"turret", "mg":
			return 2 if manned.has(c) else 3
		"catapult":
			return 4
	return 99


## The known defence that worries the swarm most: the gun, catapult or light
## whose cell the survivors' reports mark as most dangerous.
func _pick_marked() -> void:
	marked = Vector2i(-1, -1)
	var best := 1.5
	for c: Vector2i in structures:
		if _sabotage_rank(c) >= 99:
			continue
		var k: float = planner.known[grid.index_of(c)]
		if structures[c]["kind"] == "catapult":
			k *= 1.5
		if k > best:
			best = k
			marked = c


## Tonight's warbands: where each will stage before charging.
func _setup_bands() -> void:
	bands.clear()
	_shift_t = 0.0
	for k: int in range(spawn_points.size()):
		bands.append({"stage": -1, "cell": Vector2i(-1, -1), "gathered": 0, "wait": 0.0, "spawned": 0, "lost": 0, "weight": 1.0, "recent": 0.0, "regroup": 0.0, "cd": 0.0})
	# Night 1 the swarm is still feeling you out: no massing yet.
	if night >= 2:
		_place_stages()
	# A feint: from night 2, one warband (smaller) attacks at once, to draw your
	# fire and your keeper, while the others mass for the real charge.
	if night >= 2 and bands.size() >= 2:
		var f := _rng.randi() % bands.size()
		bands[f]["stage"] = -1
		bands[f]["weight"] = 0.6
		bands[f]["feint"] = true


## Follows each warband's route from its spawn point and puts the staging
## point STAGE_MARGIN tiles before the first defence could reach it.
func _place_stages() -> void:
	var reach: Array = []
	for st: Dictionary in turrets:
		reach.append([Vector2(st["pos"]), float(st["range"]) + STAGE_MARGIN])
	for st: Dictionary in catapults:
		reach.append([Vector2(st["pos"]), 6.0 + STAGE_MARGIN])
	for c: Vector2i in lights:
		reach.append([Vector2(c), light_radius() + STAGE_MARGIN])
	for k: int in range(bands.size()):
		var cell := spawn_points[k]
		var stage := -1
		var at := Vector2i(-1, -1)
		for _s: int in range(400):
			var hit := false
			for r: Array in reach:
				if Vector2(cell).distance_to(r[0]) <= float(r[1]):
					hit = true
					break
			if hit:
				stage = dist[grid.index_of(cell)]
				at = cell
				break
			var d: Vector2 = flows[_field_of(0, 5)][grid.index_of(cell)]
			if d == Vector2.ZERO:
				break
			cell += Vector2i(d.round())
		# Don't stage right at the spawn or on top of the beacon.
		if stage >= 0 and (TileGrid.distance(at, spawn_points[k]) < 6 or stage < 6):
			stage = -1
		bands[k]["stage"] = stage
		bands[k]["cell"] = at


## Every frame at night: charge when enough have gathered, or when the
## stragglers stop coming; shift spawning toward the warbands losing fewest.
func _update_bands(delta: float) -> void:
	var wave := float(wave_size(night)) / maxf(1.0, float(bands.size()))
	for k: int in range(bands.size()):
		_update_regroup(k, delta)
	for k: int in range(bands.size()):
		var band: Dictionary = bands[k]
		var g := int(band["gathered"])
		if g <= 0:
			band["wait"] = 0.0
			continue
		band["wait"] = float(band["wait"]) + delta
		if g >= RUSH_SIZE or g >= wave * RUSH_SHARE or float(band["wait"]) > RUSH_WAIT:
			_charge(k)
	_shift_t += delta
	if _shift_t >= SHIFT_EVERY and bands.size() > 1:
		_shift_t = 0.0
		var best := -1
		var best_rate := 1e9
		for k: int in range(bands.size()):
			var sp := float(bands[k]["spawned"])
			if sp < 20.0:
				continue
			var rate := float(bands[k]["lost"]) / sp
			bands[k]["weight"] = clampf(1.5 - rate * 2.0, 0.25, 1.5)
			if rate < best_rate:
				best_rate = rate
				best = k
		var lost_total := 0
		for bd: Dictionary in bands:
			lost_total += int(bd["lost"])
		if best >= 0 and lost_total >= 40 and float(bands[best]["weight"]) >= 1.3 and not bool(bands[best].get("told", false)):
			bands[best]["told"] = true
			messages.append("The swarm shifts %s." % _side(spawn_points[best]))


## Losses in the last few seconds decay; a massacre makes the band pull back
## (holding 3), and when its time is up it comes again (holding 2).
func _update_regroup(k: int, delta: float) -> void:
	var band: Dictionary = bands[k]
	var fade := exp(-delta / 6.0)
	band["recent"] = float(band.get("recent", 0.0)) * fade
	band["where"] = Vector2(band.get("where", Vector2.ZERO)) * fade
	band["wn"] = float(band.get("wn", 0.0)) * fade
	band["cd"] = maxf(0.0, float(band.get("cd", 0.0)) - delta)
	var rg := float(band.get("regroup", 0.0))
	if rg > 0.0:
		rg -= delta
		# Past the minimum, go as soon as most have reached the new flank.
		if rg < REGROUP_MAX - REGROUP_SECONDS and band.has("flank_cost") and _flank_share(k) >= 0.7:
			rg = 0.0
		band["regroup"] = rg
		if rg <= 0.0:
			if band.has("flank"):
				# Mass at the new flank and charge from there.
				band["cell"] = band["flank"]
				band["stage"] = dist[grid.index_of(band["flank"])]
				band["gathered"] = 0
				band["wait"] = 0.0
				band.erase("flank_cost")
			var count := 0
			for i: int in range(n):
				if group[i] == k and holding[i] == 3:
					# Back to thinking for themselves, bold, with the killbox
					# now in what they know: the routes bend round it.
					holding[i] = 0
					courage[i] = maxf(courage[i], 0.8)
					decide_t[i] = 0.0
					count += 1
			if count >= 10:
				events.append(["roar", Vector2(spawn_points[k])])
				messages.append("%d come again, now from the %s!" % [count, _side(Vector2i(band.get("flank", spawn_points[k])))])
		return
	if float(band["recent"]) < REGROUP_LOSS or float(band["cd"]) > 0.0 or _last_stand:
		return
	var count := 0
	for i: int in range(n):
		if group[i] == k and holding[i] != 3 and not fleeing[i] and fury[i] <= 0.0 and boss[i] == 0 and scout[i] == 0:
			if holding[i] == 1:
				band["gathered"] = int(band["gathered"]) - 1
			holding[i] = 3
			count += 1
	band["recent"] = 0.0
	band["cd"] = REGROUP_COOLDOWN
	if count >= 10:
		band["regroup"] = REGROUP_MAX
		# Mark the killbox as known deadly, so the next routes go round it,
		# and pick another side to come from.
		if float(band.get("wn", 0.0)) > 1.0:
			var at := Vector2(band["where"]) / float(band["wn"])
			planner.add_known(at, KILLBOX_RADIUS, KILLBOX_FEAR)
			band["killbox"] = at
			_pick_flank(k, at)
		band["where"] = Vector2.ZERO
		band["wn"] = 0.0
		_repath_dirty = true
		messages.append("The swarm pulls back from the %s to regroup." % _side(spawn_points[k]))
	else:
		for i: int in range(n):
			if group[i] == k and holding[i] == 3:
				holding[i] = 0


## A new side for warband k to come from after a killbox at `box`: the
## staging point round the beacon whose way in is cheapest (danger, walls),
## not within FLANK_AVOID of the killbox. Also the route there, round the
## outside of the guns.
func _pick_flank(k: int, box: Vector2) -> void:
	var b := Vector2(beacon)
	var box_ang := (box - b).angle()
	var into: PackedFloat32Array = planner.costs_to_goal(planner.enter_costs(FIELD_BREAK_MULT[0] * BREAK_COST, 3.0))
	var best := Vector2i(-1, -1)
	var best_c := INF
	for a: int in range(24):
		var ang := TAU * a / 24.0
		if absf(angle_difference(ang, box_ang)) < FLANK_AVOID:
			continue
		var c := Vector2i((b + Vector2.from_angle(ang) * FLANK_RADIUS).round())
		if not grid.in_bounds(c) or dist[grid.index_of(c)] < 0:
			continue
		var cost: float = into[grid.index_of(c)] + _rng.randf() * 4.0
		if cost < best_c:
			best_c = cost
			best = c
	if best.x < 0:
		return
	band_flank(k, best)


func band_flank(k: int, c: Vector2i) -> void:
	var band: Dictionary = bands[k]
	band["flank"] = c
	# Getting there: stay out of the guns' reach, walk round walls.
	var enter: PackedFloat32Array = planner.enter_costs(1000.0, 6.0)
	# ...and round the outside, never across the middle of the base.
	var keep_out := FLANK_RADIUS * 0.65
	for y: int in range(maxi(0, beacon.y - ceili(keep_out)), mini(MAP_H, beacon.y + ceili(keep_out) + 1)):
		for x: int in range(maxi(0, beacon.x - ceili(keep_out)), mini(MAP_W, beacon.x + ceili(keep_out) + 1)):
			var q := Vector2i(x, y)
			var dd := Vector2(q).distance_to(Vector2(beacon))
			if dd < keep_out:
				enter[grid.index_of(q)] += 40.0 * (1.0 - dd / keep_out) + 5.0
	band["flank_cost"] = planner.costs_to_goal(enter, c)


## Share of warband k's regrouping aliens that have reached the flank.
func _flank_share(k: int) -> float:
	var fc: PackedFloat32Array = bands[k]["flank_cost"]
	var tot := 0
	var there := 0
	for i: int in range(n):
		if group[i] == k and holding[i] == 3:
			tot += 1
			var c := Vector2i(clampi(roundi(pos[i].x), 0, MAP_W - 1), clampi(roundi(pos[i].y), 0, MAP_H - 1))
			if fc[grid.index_of(c)] < 6.0:
				there += 1
	return 1.0 if tot == 0 else float(there) / tot


func _charge(k: int) -> void:
	var count := 0
	for i: int in range(n):
		if group[i] == k and holding[i] == 1:
			holding[i] = 2
			courage[i] = maxf(courage[i], 0.9)
			count += 1
	bands[k]["gathered"] = 0
	bands[k]["wait"] = 0.0
	if count >= 15:
		events.append(["roar", Vector2(bands[k]["cell"])])
		messages.append("%d charging from the %s!" % [count, _side(spawn_points[k])])


func _pick_band() -> int:
	if bands.size() != spawn_points.size():
		return _rng.randi() % spawn_points.size()
	var total := 0.0
	for b: Dictionary in bands:
		total += float(b["weight"])
	var r := _rng.randf() * total
	for k: int in range(bands.size()):
		r -= float(bands[k]["weight"])
		if r <= 0.0:
			return k
	return bands.size() - 1


func _side(c: Vector2i) -> String:
	var d := Vector2(c - beacon)
	if absf(d.x) > absf(d.y) * 1.3:
		return "east" if d.x > 0 else "west"
	if absf(d.y) > absf(d.x) * 1.3:
		return "south" if d.y > 0 else "north"
	return ("south" if d.y > 0 else "north") + ("east" if d.x > 0 else "west")


func _scout_look(p: Vector2) -> void:
	for list: Array in [turrets, catapults]:
		for st: Dictionary in list:
			var sp: Vector2 = st["pos"]
			if not _seen.has(st["cell"]) and p.distance_squared_to(sp) <= (SCOUT_SIGHT * wx("sight")) ** 2:
				_seen[st["cell"]] = true
				var reach: float = st.get("range", 6.0)
				if list == catapults:
					reach = 5.0
				planner.add_threat_area(sp, reach * 0.9, THREAT_SEEN)
	for c: Vector2i in lights:
		if not _seen.has(c) and p.distance_squared_to(Vector2(c)) <= (SCOUT_SIGHT * wx("sight")) ** 2:
			_seen[c] = true
			planner.add_threat_area(Vector2(c), float(BUILD["light"]["radius"]), THREAT_SEEN * 0.5)


func _impact(at: Vector2) -> void:
	_explode(at, float(BUILD["catapult"]["radius"]), 1.0)


## Everything within r dies and is thrown outward; the crowd around panics.
func _explode(at: Vector2, r: float, extra: float) -> void:
	events.append(["boom", at])
	_blasts.append({"p": at, "t": 0.0, "r": r})
	# Where one strike landed, more may follow: mark the neighbourhood.
	planner.add_threat_area(at, r + 3.0, THREAT_BLAST)
	_splats.append({"p": at, "t": CORPSE_STAY})
	_scare(at, r * 2.5, true)
	var victims: Array[int] = []
	for i: int in range(n):
		if pos[i].distance_squared_to(at) <= r * r:
			victims.append(i)
	# Kill from the highest index down: removing swaps the last raider in.
	victims.reverse()
	for i: int in victims:
		var off := pos[i] - at
		var closeness := 1.0 - off.length() / r
		_kill(i, off.normalized() if off.length() > 0.05 else Vector2.from_angle(_rng.randf() * TAU), (1.5 + 2.5 * closeness) * extra)
	_maybe_fury(at, victims.size())


## Each spawn point's warband has its own temper (shown by day: bloodthirsty, steady or wary), and raiders walk at different paces. Reckless raiders go out of their way to wreck guns and lights they pass. Sometimes a slaughter makes the group around it furious rather than
## afraid: they rally and push through the same spot.
func _maybe_fury(at: Vector2, dead: int) -> void:
	if phase != "night" or dead < 3:
		return
	if _rng.randf() > FURY_CHANCE * clampf(dead / 8.0, 0.4, 1.5):
		return
	var r2 := FURY_RADIUS * FURY_RADIUS
	var took := 0
	for i: int in range(n):
		if scout[i] != 0 or pos[i].distance_squared_to(at) > r2:
			continue
		# Reckless ones (low caution) almost always join, careful ones rarely.
		if _rng.randf() < 0.9 - caution[i] * 0.08:
			fury[i] = FURY_SECONDS * _rng.randf_range(0.7, 1.3)
			courage[i] = 1.0
			if fleeing[i]:
				_set_fleeing(i, false)
				flee_t[i] = 0.0
			took += 1
	if took >= 10:
		events.append(["roar", at])
		messages.append("%d push through, furious!" % took)


## The keeper's shout: a burst of fear where you click (night, on a cooldown).
func _scare(at: Vector2, radius: float, free: bool = false) -> void:
	if phase != "night" or (scare_cooldown > 0.0 and not free):
		return
	if not free:
		scare_cooldown = SCARE_COOLDOWN
	var steps := ceili(radius / BUCKET)
	for iy: int in range(-steps, steps + 1):
		for ix: int in range(-steps, steps + 1):
			var off := Vector2(ix, iy) * BUCKET
			if off.length_squared() <= radius * radius:
				var b := _bucket(at + off)
				if b >= 0 and b < shock.size():
					shock[b] += 3.0
	if not free:
		_tracers.append({"a": keeper["pos"], "b": at, "t": 0.3, "color": Color("#ff7a2f")})


func _update_keeper(delta: float) -> void:
	for k: String in cooldowns:
		cooldowns[k] = maxf(0.0, float(cooldowns[k]) - delta)
	for f: Dictionary in _flares.duplicate():
		f["t"] = float(f["t"]) - delta
		if float(f["t"]) <= 0.0:
			_flares.erase(f)
	if keeper_down > 0.0:
		keeper_down -= delta
		if keeper_down <= 0.0:
			keeper_hp = keeper_max_hp()
			keeper["pos"] = Vector2(beacon + Vector2i(0, 1))
			messages.append("The keeper is back up.")
	elif keeper_hp <= 0.0:
		keeper_down = KEEPER_DOWN
		_cheer(keeper["pos"], 8.0)
		_keeper_path.clear()
		_corpse(keeper["pos"], Vector2.from_angle(_rng.randf() * TAU), 0, 0.3)
		messages.append("Keeper down! Back in %d s." % int(KEEPER_DOWN))
	else:
		keeper_hp = minf(keeper_max_hp(), keeper_hp + 0.3 * delta)


## Night left-click: use the selected ability at the cursor.
func use_ability(name: String, at: Vector2) -> bool:
	if phase != "night" or keeper_down > 0.0 or float(cooldowns[name]) > 0.0:
		return false
	var spec: Dictionary = ABILITIES[name]
	var kp: Vector2 = keeper["pos"]
	match name:
		"flare":
			# Lights an area for a while and frightens everyone in it.
			if kp.distance_to(at) > float(spec["range"]):
				at = kp + (at - kp).normalized() * float(spec["range"])
			_flares.append({"p": at, "t": float(spec["seconds"])})
			_scare(at, float(spec["radius"]), true)
			ability_fx.append({"kind": "flare", "a": kp, "b": at})
			events.append(["flare", at])
		"charge":
			# Dash toward the cursor, bowling over everything on the way.
			var dir := (at - kp).normalized()
			var end := kp
			for k: int in range(int(float(spec["range"]) * 4.0)):
				var nxt := end + dir * 0.25
				if not _open(nxt):
					break
				end = nxt
			var w: float = spec["width"]
			var hit: Array[int] = []
			for i: int in range(n):
				var q := Geometry2D.get_closest_point_to_segment(pos[i], kp, end)
				if q.distance_squared_to(pos[i]) <= w * w:
					hit.append(i)
			hit.reverse()
			for i: int in hit:
				_kill(i, (pos[i] - kp).normalized().lerp(dir, 0.5).normalized(), 1.8)
			_scare(end, 2.5, true)
			ability_fx.append({"kind": "charge", "a": kp, "b": end})
			events.append(["zap", end])
			keeper["pos"] = end
			_keeper_path.clear()
		"fix":
			var r: float = spec["radius"]
			var fixed := 0
			for c: Vector2i in structures:
				if center_of(c).distance_to(kp) <= r:
					var st: Dictionary = structures[c]
					st["hp"] = minf(float(st["max_hp"]), float(st["hp"]) + float(st["max_hp"]) * float(spec["share"]))
					fixed += 1
			if fixed == 0:
				return false
			_repath_dirty = true
			_blasts.append({"p": kp, "t": 0.0, "r": r})
	cooldowns[name] = float(spec["cooldown"])
	return true


func _move_keeper(delta: float) -> void:
	if keeper_down > 0.0:
		return
	if _keeper_path.is_empty():
		return
	var target := Vector2(_keeper_path[0])
	var p: Vector2 = keeper["pos"]
	var base := DAY_WALK if phase == "day" else 3.0
	var step: float = base * (1.0 + 0.2 * upgrades["k_speed"]) * delta * (wx("keeper") if phase == "night" else 1.0)
	if phase == "day":
		# By day the keeper is quick, but the daylight runs down as they walk.
		if day_hours <= 0.0:
			_keeper_path.clear()
			if not _no_light_told:
				_no_light_told = true
				messages.append("Out of daylight: start the night (Enter).")
			return
		step = minf(step, day_hours * TILES_PER_HOUR)
		day_hours = maxf(0.0, day_hours - step / TILES_PER_HOUR)
	if p.distance_to(target) <= step:
		keeper["pos"] = target
		_keeper_path.pop_front()
	else:
		keeper["pos"] = p + (target - p).normalized() * step
	_check_pickups()


func _night_frame(delta: float) -> void:
	_frame += 1
	_night_time += delta
	_spawn_tick(delta)
	scare_cooldown = maxf(0.0, scare_cooldown - delta)
	var per := ceili(float(n) / SLICES)
	_step(mini(_slice * per, n), mini((_slice + 1) * per, n), 1.0 / SIM_HZ)
	_slice = (_slice + 1) % SLICES
	if _slice == 0:
		for k: int in range(shock.size()):
			shock[k] *= SHOCK_DECAY
	_danger_decay_t += delta
	if _danger_decay_t >= 1.0:
		_danger_decay_t -= 1.0
		planner.decay_danger(DANGER_DECAY)
	if _repath_dirty:
		_build_flow()
	else:
		# Keep re-planning, one field at a time, so routes follow the danger
		# and the damage done to walls without a big hitch.
		_replan_wait -= 1
		if _replan_wait <= 0:
			_replan_wait = REPLAN_FRAMES
			_plan_field(_replan_next)
			_replan_next = (_replan_next + 1) % flows.size()
	for s: Dictionary in turrets:
		if is_powered(s["cell"]):
			_shoot(s, delta * post_rate(s["cell"]), Color("#ffe27a"))
	_crew_repair(delta)
	_update_bands(delta)
	_check_last_stand()
	_pv_t += delta
	if _pv_t >= 0.5:
		_pv_t = 0.0
		_refresh_pv()
	_update_keeper(delta)
	if keeper_down <= 0.0 and not keeper_mans(keeper_post):
		_shoot(keeper, delta, Color("#9fd0ff"))
	_update_catapults(delta)
	_update_lights(delta)
	for f: Dictionary in _tracers:
		f["t"] = float(f["t"]) - delta
	_tracers = _tracers.filter(func(f: Dictionary) -> bool: return float(f["t"]) > 0.0)
	for f: Dictionary in _splats:
		f["t"] = float(f["t"]) - delta
	_splats = _splats.filter(func(f: Dictionary) -> bool: return float(f["t"]) > 0.0)
	if beacon_hp <= 0:
		phase = "lost"
		messages.append("The beacon went dark on night %d." % night)
	elif to_spawn <= 0 and n == 0:
		_end_night()
