extends Node
## Synthesizes every sound effect at startup so the slice ships without audio assets.

const RATE := 22050

var _streams: Dictionary[StringName, AudioStreamWAV] = {}
var _players: Array[AudioStreamPlayer] = []
var _next: int = 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 1337
	for i in 16:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_streams[&"push"] = _to_wav(_whoomp(0.6, 90.0, 35.0, 1800.0))
	_streams[&"boom"] = _to_wav(_whoomp(1.1, 70.0, 25.0, 900.0))
	_streams[&"explode"] = _to_wav(_explosion(1.4))
	_streams[&"whoosh"] = _to_wav(_whoosh(0.4))
	_streams[&"shot"] = _to_wav(_shot(0.18))
	_streams[&"hit"] = _to_wav(_thud(0.18, 140.0))
	_streams[&"hurt"] = _to_wav(_thud(0.25, 90.0))
	_streams[&"grab"] = _to_wav(_hum(0.45, 180.0, 420.0))
	_streams[&"lift"] = _to_wav(_hum(0.9, 90.0, 260.0))
	_streams[&"bolt"] = _to_wav(_zap(0.35))
	_streams[&"catch"] = _to_wav(_ping(0.18, 1100.0))
	_streams[&"levelup"] = _to_wav(_arp(0.9))
	_streams[&"combo"] = _to_wav(_ping(0.22, 700.0))
	_streams[&"click"] = _to_wav(_ping(0.06, 1500.0))


func play(sound: StringName, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var s: AudioStreamWAV = _streams.get(sound)
	if s == null:
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = maxf(pitch * _rng.randf_range(0.93, 1.07), 0.05)
	p.play()


func _to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w


func _lp_coef(cutoff: float) -> float:
	return 1.0 - exp(-TAU * cutoff / RATE)


## Low sine drop under filtered noise: telekinetic blast / impact.
func _whoomp(dur: float, f0: float, f1: float, noise_cut: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var k := t / dur
		var env := minf(t / 0.012, 1.0) * exp(-k * 5.0)
		var f := lerpf(f0, f1, k)
		phase += TAU * f / RATE
		lp += _lp_coef(lerpf(noise_cut, 200.0, k)) * (_rng.randf_range(-1.0, 1.0) - lp)
		out[i] = (sin(phase) * 0.75 + lp * 1.6) * env
	return out


func _explosion(dur: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / RATE
		var env := minf(t / 0.005, 1.0) * exp(-t * 3.2)
		lp += _lp_coef(1400.0 * exp(-t * 2.0) + 120.0) * (_rng.randf_range(-1.0, 1.0) - lp)
		lp2 += _lp_coef(90.0) * (_rng.randf_range(-1.0, 1.0) - lp2)
		out[i] = (lp * 1.8 + lp2 * 4.0 + sin(TAU * 45.0 * t) * 0.5) * env
	return out


func _whoosh(dur: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var hp_prev := 0.0
	for i in n:
		var t := float(i) / RATE
		var k := t / dur
		var env := sin(PI * k) * sin(PI * k)
		lp += _lp_coef(lerpf(400.0, 3500.0, k)) * (_rng.randf_range(-1.0, 1.0) - lp)
		var hp := lp - hp_prev * 0.8
		hp_prev = lp
		out[i] = hp * env * 1.6
	return out


func _shot(dur: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var env := exp(-t * 35.0)
		lp += _lp_coef(5000.0) * (_rng.randf_range(-1.0, 1.0) - lp)
		out[i] = (lp * 1.4 + sin(TAU * 160.0 * t) * exp(-t * 60.0)) * env
	return out


func _thud(dur: float, f: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var env := exp(-t * 22.0)
		phase += TAU * f * (1.0 - t * 2.0) / RATE
		lp += _lp_coef(1200.0) * (_rng.randf_range(-1.0, 1.0) - lp)
		out[i] = (sin(phase) + lp * 0.8) * env
	return out


func _hum(dur: float, f0: float, f1: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var k := t / dur
		var env := minf(t / 0.05, 1.0) * (1.0 - k)
		var f := lerpf(f0, f1, k) * (1.0 + 0.03 * sin(TAU * 9.0 * t))
		phase += TAU * f / RATE
		out[i] = (sin(phase) * 0.5 + sin(phase * 2.01) * 0.25 + sin(phase * 0.5) * 0.3) * env * 0.8
	return out


func _zap(dur: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var k := t / dur
		phase += TAU * lerpf(900.0, 120.0, k) / RATE
		var saw := fposmod(phase / TAU, 1.0) * 2.0 - 1.0
		out[i] = saw * (1.0 - k) * 0.5
	return out


func _ping(dur: float, f: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		out[i] = (sin(TAU * f * t) + 0.4 * sin(TAU * f * 1.5 * t)) * exp(-t * 18.0) * 0.6
	return out


func _arp(dur: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var notes: Array[float] = [440.0, 554.4, 659.3, 880.0]
	var step := dur / notes.size()
	for i in n:
		var t := float(i) / RATE
		var idx := mini(int(t / step), notes.size() - 1)
		var lt := t - idx * step
		var f: float = notes[idx]
		out[i] = (sin(TAU * f * t) * 0.5 + sin(TAU * f * 2.0 * t) * 0.2) * exp(-lt * 6.0) * 0.7
	return out
