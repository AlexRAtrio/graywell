extends Node
## Music and ambience, synthesized in a background thread at start-up (no
## audio files). Layers that fade in and out with the game:
##   day     a slow wintry pad (Am, F, C, G) with a sparse bell melody
##   night   a low drone, a heartbeat, and a dissonant swell
##   drums   war drums that come in as the swarm closes on the beacon
##   swarm   a bed of chittering, louder the more aliens are near the camera
##   rain / wind   weather beds
## The game sets `phase`, `danger` (0..1), `swarm` (0..1) and `weather`.

const RATE := 16000
const DAY_SECONDS := 16.0
const NIGHT_SECONDS := 8.0
const FADE := 1.5            # dB per frame-ish smoothing, see _process

var phase := "day"
var danger := 0.0
var swarm := 0.0
var weather := "clear"
var music_db := -10.0        # master music level
var ambience_db := -8.0

var _players := {}
var _thread: Thread
var _ready_streams := {}
var _mutex := Mutex.new()
var _rng := RandomNumberGenerator.new()
var _pending: Array[String] = []


func _ready() -> void:
	for k: String in ["day", "night", "drums", "swarm", "rain", "wind"]:
		var p := AudioStreamPlayer.new()
		p.volume_db = -80.0
		p.bus = Profile.ensure_bus("Music")
		add_child(p)
		_players[k] = p
	if OS.has_feature("threads"):
		_thread = Thread.new()
		_thread.start(_generate)
	else:
		# A web build without threads: make one layer per frame instead.
		_rng.seed = 11
		_pending = ["day", "night", "drums", "swarm", "rain", "wind"]


func _exit_tree() -> void:
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()


func _process(delta: float) -> void:
	if not _pending.is_empty():
		var k: String = _pending.pop_front()
		_publish(k, call("_" + ("swarm_bed" if k == "swarm" else k)))
	_mutex.lock()
	for k: String in _ready_streams:
		var p: AudioStreamPlayer = _players[k]
		p.stream = _ready_streams[k]
		p.play()
	_ready_streams.clear()
	_mutex.unlock()
	var night := phase == "night"
	_fade("day", music_db if not night else -80.0, delta)
	_fade("night", music_db - 2.0 if night else -80.0, delta)
	_fade("drums", music_db - 4.0 + 6.0 * danger if night and danger > 0.05 else -80.0, delta)
	_fade("swarm", ambience_db - 24.0 + 10.0 * swarm if night and swarm > 0.02 else -80.0, delta)
	_fade("rain", ambience_db - 4.0 if night and weather == "rain" else -80.0, delta)
	_fade("wind", ambience_db - 6.0 if night and weather in ["snow", "fog"] else -80.0, delta)


func _fade(k: String, target: float, delta: float) -> void:
	var p: AudioStreamPlayer = _players[k]
	if p.stream == null:
		return
	# Move in linear volume so fades sound even; -80 dB is silence.
	var cur := db_to_linear(p.volume_db)
	var want := db_to_linear(target) if target > -79.0 else 0.0
	cur = move_toward(cur, want, delta * 0.4)
	p.volume_db = linear_to_db(maxf(cur, 0.0001))


# --- Synthesis (runs in the thread) ------------------------------------------

func _generate() -> void:
	_rng.seed = 11
	_publish("day", _day())
	_publish("night", _night())
	_publish("drums", _drums())
	_publish("swarm", _swarm_bed())
	_publish("rain", _rain())
	_publish("wind", _wind())


func _publish(k: String, data: PackedFloat32Array) -> void:
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(data.size() * 2)
	var peak := 0.0001
	for v: float in data:
		peak = maxf(peak, absf(v))
	for i: int in range(data.size()):
		bytes.encode_s16(i * 2, int(clampf(data[i] / peak * 0.8, -1.0, 1.0) * 30000.0))
	s.data = bytes
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_begin = 0
	s.loop_end = data.size()
	_mutex.lock()
	_ready_streams[k] = s
	_mutex.unlock()


static func _hz(midi: float) -> float:
	return 440.0 * pow(2.0, (midi - 69.0) / 12.0)


## Four bars of pad chords with a slow swell each, and a bell melody.
func _day() -> PackedFloat32Array:
	var count := int(DAY_SECONDS * RATE)
	var out := PackedFloat32Array()
	out.resize(count)
	var chords := [[57, 60, 64], [53, 57, 60], [48, 55, 64], [55, 59, 62]]   # Am F C G
	var bar := DAY_SECONDS / chords.size()
	for b: int in range(chords.size()):
		var start := int(b * bar * RATE)
		var length := int(bar * RATE * 1.15)   # a little overlap into the next bar
		for note: int in chords[b]:
			for detune: float in [-0.06, 0.06]:
				var f := _hz(note - 12 + detune)
				for i: int in range(length):
					var j := (start + i) % count
					var t := float(i) / RATE
					var env := sin(PI * clampf(t / (bar * 1.15), 0.0, 1.0))
					# Soft triangle-ish tone: a sine plus a little third harmonic.
					var ph := TAU * f * t
					out[j] += (sin(ph) + 0.15 * sin(ph * 3.0)) * env * 0.12
	# Bells: a few pentatonic notes, plucked with a long decay.
	var scale := [69, 72, 74, 76, 79, 81]
	var t0 := 0.6
	while t0 < DAY_SECONDS - 0.5:
		var f := _hz(scale[_rng.randi() % scale.size()])
		var start := int(t0 * RATE)
		for i: int in range(int(2.5 * RATE)):
			var t := float(i) / RATE
			var j := (start + i) % count
			var env := exp(-t * 2.2)
			out[j] += (sin(TAU * f * t) + 0.3 * sin(TAU * f * 2.01 * t)) * env * 0.10
		t0 += _rng.randf_range(1.2, 3.0)
	return out


## A low drone, a heartbeat at 72 bpm, and a minor-second swell.
func _night() -> PackedFloat32Array:
	var count := int(NIGHT_SECONDS * RATE)
	var out := PackedFloat32Array()
	out.resize(count)
	var lp := 0.0
	for i: int in range(count):
		var t := float(i) / RATE
		# Drone: two detuned saws on A1, low-passed.
		var saw := fmod(55.0 * t, 1.0) * 2.0 - 1.0 + fmod(55.25 * t, 1.0) * 2.0 - 1.0
		lp += 0.02 * (saw - lp)
		var swell := 0.5 - 0.5 * cos(TAU * t / NIGHT_SECONDS)
		var strings := (sin(TAU * _hz(69) * t) + sin(TAU * _hz(70) * t)) * 0.04 * swell
		out[i] = lp * 0.35 + strings
	# Heartbeat: lub-dub every beat.
	var beat := 60.0 / 72.0
	var bt := 0.0
	while bt < NIGHT_SECONDS:
		for off: float in [0.0, 0.22]:
			var start := int((bt + off) * RATE)
			for i: int in range(int(0.25 * RATE)):
				var t := float(i) / RATE
				var j := (start + i) % count
				var f := 60.0 * exp(-t * 18.0) + 38.0
				out[j] += sin(TAU * f * t) * exp(-t * 14.0) * (0.6 if off == 0.0 else 0.4)
		bt += beat
	return out


## War drums: toms and a big low hit on a 6/8 pattern, same tempo as the night.
func _drums() -> PackedFloat32Array:
	var count := int(NIGHT_SECONDS * RATE)
	var out := PackedFloat32Array()
	out.resize(count)
	var step := 60.0 / 72.0 / 3.0
	var pattern := [1.0, 0.0, 0.5, 0.7, 0.0, 0.5]
	var k := 0
	var st := 0.0
	while st < NIGHT_SECONDS - 0.01:
		var hit: float = pattern[k % pattern.size()]
		if hit > 0.0:
			var start := int(st * RATE)
			var base := 90.0 if hit < 0.9 else 55.0
			for i: int in range(int(0.4 * RATE)):
				var t := float(i) / RATE
				var j := (start + i) % count
				var f := base * (1.0 + exp(-t * 30.0))
				var noise := _rng.randf_range(-1.0, 1.0) * exp(-t * 60.0) * 0.4
				out[j] += (sin(TAU * f * t) * exp(-t * 9.0) + noise) * hit
		st += step
		k += 1
	return out


## Many chittering voices: noise through resonant bands with flutter.
func _swarm_bed() -> PackedFloat32Array:
	var seconds := 4.0
	var count := int(seconds * RATE)
	var out := PackedFloat32Array()
	out.resize(count)
	for v: int in range(6):
		var f0 := _rng.randf_range(600.0, 1800.0)
		var rate := _rng.randf_range(12.0, 30.0)
		var low := 0.0
		var band := 0.0
		for i: int in range(count):
			var t := float(i) / RATE
			var f := f0 * (1.0 + 0.05 * sin(TAU * t / seconds * (v + 1)))
			var k := 2.0 * sin(PI * minf(f / RATE, 0.45))
			low += k * band
			band += k * (_rng.randf_range(-1.0, 1.0) - low - 0.8 * band)
			var flutter := maxf(0.0, sin(TAU * rate * t + v))
			# Fade the loop's ends into each other so it doesn't click.
			var edge := minf(1.0, minf(t, seconds - t) * 8.0)
			out[i] += band * flutter * edge
	return out


func _rain() -> PackedFloat32Array:
	var count := int(3.0 * RATE)
	var out := PackedFloat32Array()
	out.resize(count)
	var lp := 0.0
	for i: int in range(count):
		lp += 0.35 * (_rng.randf_range(-1.0, 1.0) - lp)
		out[i] = lp
		if _rng.randf() < 0.002:   # a heavier drop now and then
			out[i] += _rng.randf_range(0.5, 1.0)
	return out


func _wind() -> PackedFloat32Array:
	var seconds := 6.0
	var count := int(seconds * RATE)
	var out := PackedFloat32Array()
	out.resize(count)
	var lp := 0.0
	for i: int in range(count):
		var t := float(i) / RATE
		var gust := 0.55 + 0.45 * sin(TAU * t / seconds) * sin(TAU * t / seconds * 2.0 + 1.0)
		lp += (0.01 + 0.03 * gust) * (_rng.randf_range(-1.0, 1.0) - lp)
		out[i] = lp * gust
	return out
