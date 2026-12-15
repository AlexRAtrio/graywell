extends Node
## Sound effects synthesized in code (no audio files yet): gunshots, MG
## bursts, boulder impacts, crashes, a war cry and the dawn horn. A small pool
## of players, with a per-sound rate limit so ten thousand raiders don't
## turn into noise. Volume falls off with distance from the camera.

const RATE := 22050
const POOL := 12
const MIN_GAP := {"shot": 0.05, "mg": 0.06, "boom": 0.12, "crash": 0.2, "roar": 5.0, "horn": 2.0, "hit": 0.04, "place": 0.04, "sell": 0.08, "click": 0.03, "dawn": 3.0, "flare": 0.1, "zap": 0.1}

# Per-sound volume trim (dB): the swarm's cries sit well under the guns.
const TRIM := {"roar": -10.0, "shot": -2.0, "mg": -3.0}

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
	_streams["roar"] = _swarm_screech(1.1)
	_streams["horn"] = _sweep(1.6, 220.0, 220.0, 0.5, false)
	_streams["place"] = _tones([[110.0, 18.0, 0.8], [220.0, 30.0, 0.3]], 0.25, 0.35)
	_streams["sell"] = _tones([[523.0, 9.0, 0.5], [1371.0, 12.0, 0.35], [2093.0, 16.0, 0.25]], 0.5, 0.0)
	_streams["click"] = _tones([[1800.0, 90.0, 0.6]], 0.05, 0.0)
	_streams["dawn"] = _arpeggio([69, 72, 76, 81], 0.18, 1.6)
	_streams["flare"] = _zap(0.45, 300.0, 1600.0, 0.35)
	_streams["zap"] = _zap(0.3, 1800.0, 120.0, 0.5)
	for k: int in range(POOL):
		var p := AudioStreamPlayer.new()
		p.bus = Profile.ensure_bus("Sfx")
		add_child(p)
		_players.append(p)


## Plays `name`; `distance` in tiles from the camera centre.
func play(name: String, distance: float = 0.0) -> void:
	if not _streams.has(name):
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last.get(name, -10.0)) < float(MIN_GAP.get(name, 0.05)):
		return
	var vol := -4.0 - distance * 0.6 + float(TRIM.get(name, 0.0))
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


## The swarm surging: many chittering voices. Noise through a few resonant
## band-pass filters that drift down in pitch, each fluttered by a fast,
## uneven tremolo (the clicking of mandibles), with a soft attack.
func _swarm_screech(seconds: float) -> AudioStreamWAV:
	var count := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	var voices := 5
	var low := PackedFloat32Array()
	var band := PackedFloat32Array()
	var f0 := PackedFloat32Array()
	var rate := PackedFloat32Array()
	var ph := PackedFloat32Array()
	low.resize(voices)
	band.resize(voices)
	f0.resize(voices)
	rate.resize(voices)
	ph.resize(voices)
	for v: int in range(voices):
		f0[v] = _rng.randf_range(700.0, 1600.0)
		rate[v] = _rng.randf_range(18.0, 34.0)
		ph[v] = _rng.randf()
	var q := 0.08   # narrow bands: a hiss with a voice in it
	var buf := PackedFloat32Array()
	buf.resize(count)
	var peak := 0.0001
	for i: int in range(count):
		var t := float(i) / RATE
		var mix := 0.0
		for v: int in range(voices):
			var f := f0[v] * (1.0 - 0.35 * t / seconds) * (1.0 + 0.04 * sin(t * 37.0 + v))
			var k := 2.0 * sin(PI * minf(f / RATE, 0.45))
			var x := _rng.randf_range(-1.0, 1.0)
			low[v] += k * band[v]
			band[v] += k * (x - low[v] - q * band[v] * 10.0)
			ph[v] = fmod(ph[v] + rate[v] * (1.0 + 0.3 * _rng.randf()) / RATE, 1.0)
			var flutter := 0.35 + 0.65 * maxf(0.0, sin(ph[v] * TAU))
			mix += band[v] * flutter
		var env := minf(1.0, t * 8.0) * exp(-maxf(0.0, t - 0.25) * 3.0)
		buf[i] = mix * env
		peak = maxf(peak, absf(buf[i]))
	for i: int in range(count):
		data.encode_s16(i * 2, int(clampf(buf[i] / peak * 0.85, -1.0, 1.0) * 30000.0))
	return _wav(data)


## Decaying sines (frequency, decay per second, gain), plus an optional
## puff of low noise at the start: thunks, clanks, ticks.
func _tones(parts: Array, seconds: float, thump: float) -> AudioStreamWAV:
	var count := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	var lp := 0.0
	for i: int in range(count):
		var t := float(i) / RATE
		var v := 0.0
		for part: Array in parts:
			v += sin(TAU * float(part[0]) * t) * exp(-t * float(part[1])) * float(part[2])
		lp += 0.1 * (_rng.randf_range(-1.0, 1.0) - lp)
		v += lp * thump * 3.0 * exp(-t * 25.0)
		data.encode_s16(i * 2, int(clampf(v * 0.7, -1.0, 1.0) * 30000.0))
	return _wav(data)


## Bell notes one after another (MIDI numbers), each ringing out.
func _arpeggio(notes: Array, gap: float, seconds: float) -> AudioStreamWAV:
	var count := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	for i: int in range(count):
		var t := float(i) / RATE
		var v := 0.0
		for k: int in range(notes.size()):
			var tt := t - k * gap
			if tt >= 0.0:
				var f := 440.0 * pow(2.0, (float(notes[k]) - 69.0) / 12.0)
				v += (sin(TAU * f * tt) + 0.25 * sin(TAU * f * 2.0 * tt)) * exp(-tt * 2.5) * 0.3
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	return _wav(data)


## An electric whine: a sine sweep with a buzzing square underneath and a
## crackle of noise, for the keeper's plasma flare and charge.
func _zap(seconds: float, f0: float, f1: float, gain: float) -> AudioStreamWAV:
	var count := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	var ph := 0.0
	for i: int in range(count):
		var t := float(i) / RATE
		var f := f0 * pow(f1 / f0, t / seconds)
		ph = fmod(ph + f / RATE, 1.0)
		var v := sin(ph * TAU) * 0.6 + (0.25 if fmod(ph * 3.0, 1.0) < 0.5 else -0.25)
		v += _rng.randf_range(-1.0, 1.0) * 0.25 * exp(-t * 10.0)
		var env := minf(1.0, t * 60.0) * pow(1.0 - t / seconds, 1.5)
		data.encode_s16(i * 2, int(clampf(v * env * gain, -1.0, 1.0) * 30000.0))
	return _wav(data)


func _wav(data: PackedByteArray) -> AudioStreamWAV:
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	return s
