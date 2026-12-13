extends Node
## Sound effects synthesized in code (no audio files yet): gunshots, MG
## bursts, boulder impacts, crashes, a war cry and the dawn horn. A small pool
## of players, with a per-sound rate limit so ten thousand raiders don't
## turn into noise. Volume falls off with distance from the camera.

const RATE := 22050
const POOL := 12
const MIN_GAP := {"shot": 0.05, "mg": 0.06, "boom": 0.12, "crash": 0.2, "roar": 1.0, "horn": 2.0, "hit": 0.04}

var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _last := {}
var _next := 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 4
	_streams["shot"] = _noise_burst(0.09, 900.0, 18.0, 0.7)
	_streams["mg"] = _noise_burst(0.05, 1400.0, 30.0, 0.5)
	_streams["hit"] = _noise_burst(0.04, 2500.0, 40.0, 0.3)
	_streams["boom"] = _noise_burst(0.7, 180.0, 4.5, 1.0)
	_streams["crash"] = _noise_burst(0.4, 500.0, 7.0, 0.8)
	_streams["roar"] = _sweep(0.9, 140.0, 90.0, 0.6, true)
	_streams["horn"] = _sweep(1.6, 220.0, 220.0, 0.5, false)
	for k: int in range(POOL):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)


## Plays `name`; `distance` in tiles from the camera centre.
func play(name: String, distance: float = 0.0) -> void:
	if not _streams.has(name):
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last.get(name, -10.0)) < float(MIN_GAP.get(name, 0.05)):
		return
	var vol := -4.0 - distance * 0.6
	if vol < -30.0:
		return
	_last[name] = now
	var p := _players[_next]
	_next = (_next + 1) % POOL
	p.stream = _streams[name]
	p.volume_db = vol
	p.pitch_scale = _rng.randf_range(0.9, 1.1)
	p.play()


## White noise through a one-pole low-pass, with an exponential decay.
func _noise_burst(seconds: float, cutoff: float, decay: float, gain: float) -> AudioStreamWAV:
	var count := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	var a := clampf(cutoff / RATE * TAU, 0.0, 1.0)
	var y := 0.0
	for i: int in range(count):
		var t := float(i) / RATE
		y += a * (_rng.randf_range(-1.0, 1.0) - y)
		var v := clampf(y * 3.0 * gain * exp(-t * decay), -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 32000.0))
	return _wav(data)


## A tone gliding from f0 to f1: a saw for the war cry, a soft square for
## the horn.
func _sweep(seconds: float, f0: float, f1: float, gain: float, saw: bool) -> AudioStreamWAV:
	var count := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	var phase := 0.0
	for i: int in range(count):
		var t := float(i) / RATE
		var f := lerpf(f0, f1, t / seconds)
		phase = fmod(phase + f / RATE, 1.0)
		var wave := (phase * 2.0 - 1.0) if saw else (0.6 if phase < 0.5 else -0.6) + 0.4 * sin(phase * TAU * 2.0)
		var env := minf(1.0, t * 12.0) * minf(1.0, (seconds - t) * 4.0)
		data.encode_s16(i * 2, int(clampf(wave * env * gain, -1.0, 1.0) * 30000.0))
	return _wav(data)


func _wav(data: PackedByteArray) -> AudioStreamWAV:
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	return s
