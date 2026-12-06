## Every ambient sound in the city, synthesized at startup (no audio files):
## rain, wind, distant traffic, a crowd murmur, birdsong, crickets, a car horn,
## thunder and an indoor room tone. Loops are seamless; all are mono 22.05 kHz.
class_name CityAudioBank
extends RefCounted

const RATE := 22050
static var _cache := {}


static func _wav(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for k in samples.size():
		bytes.encode_s16(k * 2, int(clampf(samples[k], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	return w


## Crossfades the end of a buffer into its start so the loop has no click.
static func _seamless(s: PackedFloat32Array, fade: int) -> PackedFloat32Array:
	var n := s.size() - fade
	var out := PackedFloat32Array()
	out.resize(n)
	for k in n:
		out[k] = s[k]
	for k in fade:
		var f := float(k) / fade
		out[k] = s[k] * f + s[n + k] * (1.0 - f)
	return out


static func _make(key: String, maker: Callable) -> AudioStreamWAV:
	if not _cache.has(key):
		_cache[key] = maker.call()
	return _cache[key]


static func rain() -> AudioStreamWAV:
	return _make("rain", func():
		var rng := RandomNumberGenerator.new(); rng.seed = 11
		var n := RATE * 4
		var s := PackedFloat32Array(); s.resize(n)
		var lp := 0.0
		var lp2 := 0.0
		for k in n:
			var w := rng.randf_range(-1.0, 1.0)
			lp += (w - lp) * 0.35
			lp2 += (lp - lp2) * 0.08
			var drop := 0.0
			if rng.randf() < 0.004:
				drop = rng.randf_range(0.3, 0.9) * (1.0 if rng.randf() < 0.5 else -1.0)
			s[k] = (lp - lp2) * 0.9 + drop * 0.4
		return _wav(_seamless(s, 2000), true))


static func wind() -> AudioStreamWAV:
	return _make("wind", func():
		var rng := RandomNumberGenerator.new(); rng.seed = 12
		var n := RATE * 6
		var s := PackedFloat32Array(); s.resize(n)
		var lp := 0.0
		for k in n:
			lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.02
			var gust := 0.6 + 0.4 * sin(TAU * k / float(n) * 2.0) * sin(TAU * k / float(n) * 3.0 + 1.0)
			s[k] = lp * 3.5 * gust
		return _wav(_seamless(s, 4000), true))


static func traffic() -> AudioStreamWAV:
	return _make("traffic", func():
		var rng := RandomNumberGenerator.new(); rng.seed = 13
		var n := RATE * 8
		var s := PackedFloat32Array(); s.resize(n)
		var lp := 0.0
		var lp2 := 0.0
		for k in n:
			lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.05
			lp2 += (lp - lp2) * 0.15
			var t := float(k) / RATE
			var swell := 0.55 + 0.25 * sin(t * 0.9) + 0.2 * sin(t * 2.3 + 2.0)
			s[k] = (lp2 * 2.2 + 0.05 * sin(TAU * 48.0 * t) * swell) * swell
		return _wav(_seamless(s, 6000), true))


static func crowd() -> AudioStreamWAV:
	return _make("crowd", func():
		var rng := RandomNumberGenerator.new(); rng.seed = 14
		var n := RATE * 6
		var s := PackedFloat32Array(); s.resize(n)
		# Many overlapping "voices": band-limited noise with syllable-rate envelopes and formants.
		var voices := []
		for v in 9:
			voices.append({"f": rng.randf_range(110.0, 260.0), "rate": rng.randf_range(3.0, 6.0), "ph": rng.randf() * TAU, "amp": rng.randf_range(0.4, 1.0)})
		var lp := 0.0
		for k in n:
			var t := float(k) / RATE
			var acc := 0.0
			for vv in voices:
				var env := maxf(0.0, sin(TAU * vv.rate * t + vv.ph)) * (0.5 + 0.5 * sin(t * 0.7 + vv.ph))
				acc += sin(TAU * vv.f * t * (1.0 + 0.03 * sin(t * 5.0 + vv.ph))) * env * vv.amp
			lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.3
			s[k] = acc * 0.07 + lp * 0.08
		return _wav(_seamless(s, 4000), true))


static func birds() -> AudioStreamWAV:
	return _make("birds", func():
		var rng := RandomNumberGenerator.new(); rng.seed = 15
		var n := RATE * 10
		var s := PackedFloat32Array(); s.resize(n)
		var t0 := 0
		while t0 < n - RATE:
			# A chirp phrase: 2-6 quick frequency sweeps.
			var notes := rng.randi_range(2, 6)
			var base := rng.randf_range(2600.0, 4800.0)
			var pos := t0
			for c in notes:
				var len := int(RATE * rng.randf_range(0.04, 0.11))
				var sweep := rng.randf_range(-1500.0, 1500.0)
				var ph := 0.0
				for k in len:
					if pos + k >= n: break
					var f := base + sweep * float(k) / len
					ph += TAU * f / RATE
					var env := sin(PI * float(k) / len)
					s[pos + k] += sin(ph) * env * 0.25
				pos += len + int(RATE * rng.randf_range(0.02, 0.08))
			t0 = pos + int(RATE * rng.randf_range(0.4, 2.2))
		return _wav(s, true))


static func crickets() -> AudioStreamWAV:
	return _make("crickets", func():
		var rng := RandomNumberGenerator.new(); rng.seed = 16
		var n := RATE * 4
		var s := PackedFloat32Array(); s.resize(n)
		for c in 5:
			var f := rng.randf_range(3800.0, 5200.0)
			var rate := rng.randf_range(2.0, 3.5)
			var ph0 := rng.randf()
			for k in n:
				var t := float(k) / RATE
				var pulse := fposmod(t * rate + ph0, 1.0)
				var env := 0.0
				if pulse < 0.25:
					env = maxf(0.0, sin(TAU * 30.0 * t)) * sin(PI * pulse / 0.25)
				s[k] += sin(TAU * f * t) * env * 0.08
		return _wav(_seamless(s, 1500), true))


static func room_tone() -> AudioStreamWAV:
	return _make("room", func():
		var rng := RandomNumberGenerator.new(); rng.seed = 17
		var n := RATE * 4
		var s := PackedFloat32Array(); s.resize(n)
		var lp := 0.0
		for k in n:
			var t := float(k) / RATE
			lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.01
			s[k] = lp * 1.5 + 0.03 * sin(TAU * 60.0 * t) + 0.015 * sin(TAU * 120.0 * t)
		return _wav(_seamless(s, 2000), true))


static func thunder() -> AudioStreamWAV:
	return _make("thunder", func():
		var rng := RandomNumberGenerator.new(); rng.seed = 18
		var n := RATE * 5
		var s := PackedFloat32Array(); s.resize(n)
		var lp := 0.0
		for k in n:
			var t := float(k) / RATE
			lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.03
			var env := exp(-t * 0.9) * (1.0 + 0.6 * sin(t * 7.0) * exp(-t * 1.5))
			if t < 0.05: env *= t / 0.05
			s[k] = lp * 4.0 * env
		return _wav(s, false))


static func honk(bus := false) -> AudioStreamWAV:
	return _make("honk_bus" if bus else "honk", func():
		var n := int(RATE * (0.55 if bus else 0.4))
		var s := PackedFloat32Array(); s.resize(n)
		var f1 := 280.0 if bus else 420.0
		var f2 := 350.0 if bus else 520.0
		for k in n:
			var t := float(k) / RATE
			var env := minf(1.0, t / 0.01) * minf(1.0, (n - k) / (RATE * 0.03))
			var sq := signf(sin(TAU * f1 * t)) * 0.5 + signf(sin(TAU * f2 * t)) * 0.5
			s[k] = sq * env * 0.35
		return _wav(s, false))


## A street musician's guitar: Karplus-Strong plucks over a I-V-vi-IV progression.
static func busker() -> AudioStreamWAV:
	return _make("busker", func():
		var rng := RandomNumberGenerator.new(); rng.seed = 19
		var bpm := 96.0
		var beat := 60.0 / bpm
		var chords := [[196.0, 246.9, 293.7], [146.8, 185.0, 220.0], [164.8, 196.0, 246.9], [130.8, 164.8, 196.0]]   # G D Em C
		var n := int(RATE * beat * 16.0)
		var s := PackedFloat32Array(); s.resize(n)
		for bar in 4:
			var ch: Array = chords[bar]
			for step in 8:
				var f: float = ch[[0, 1, 2, 1, 0, 2, 1, 2][step]] * (2.0 if step % 4 == 3 else 1.0)
				var start := int(RATE * beat * (bar * 4.0 + step * 0.5))
				var period := int(RATE / f)
				var buf := PackedFloat32Array(); buf.resize(period)
				for k in period: buf[k] = rng.randf_range(-1.0, 1.0)
				var idx := 0
				var len := int(RATE * beat * 2.0)
				for k in len:
					var at := (start + k) % n
					var nxt := (idx + 1) % period
					var v := (buf[idx] + buf[nxt]) * 0.5 * 0.996
					buf[idx] = v
					idx = nxt
					s[at] += v * 0.22
		return _wav(s, true))


## A band at the Grove: kick, snare, bass line and the same chords, louder.
static func concert() -> AudioStreamWAV:
	return _make("concert", func():
		var gtr := busker()
		var n := gtr.data.size() / 2
		var s := PackedFloat32Array(); s.resize(n)
		var beat := 60.0 / 96.0
		var bass := [98.0, 73.4, 82.4, 65.4]
		var rng := RandomNumberGenerator.new(); rng.seed = 20
		for k in n:
			var t := float(k) / RATE
			var b := fmod(t, beat)
			var bar := int(t / (beat * 4.0)) % 4
			var kick := sin(TAU * (50.0 + 80.0 * exp(-b * 30.0)) * b) * exp(-b * 9.0)
			var sb := fmod(t + beat, beat * 2.0)
			var snare := rng.randf_range(-1.0, 1.0) * exp(-sb * 18.0) * 0.5
			var bs := sin(TAU * bass[bar] * t) * 0.35 * (0.6 + 0.4 * exp(-b * 4.0))
			s[k] = gtr.data.decode_s16(k * 2) / 32000.0 * 1.3 + kick * 0.55 + snare * 0.4 + bs
		return _wav(s, true))


static func alarm() -> AudioStreamWAV:
	return _make("alarm", func():
		var n := RATE
		var s := PackedFloat32Array(); s.resize(n)
		for k in n:
			var t := float(k) / RATE
			var on := fmod(t, 0.5) < 0.3
			s[k] = (signf(sin(TAU * 950.0 * t)) * 0.3 if on else 0.0)
		return _wav(s, true))
