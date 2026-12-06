## Weather for Cathedral Mount: a seasonal Markov chain stepped every 3 game hours,
## seeded from the city seed, so the same save always has the same skies. Values
## blend smoothly between steps. Climate follows Chapel Hill monthly normals.
##
##   var w := weather.sample(t_hours)   # {condition, cloud, rain, fog, wind, temp_c, temp_f, wet, lightning}
class_name CityWeather
extends RefCounted

const STEP_HOURS := 3.0
const BLEND_HOURS := 0.75
const CONDITIONS := ["clear", "partly_cloudy", "cloudy", "fog", "drizzle", "rain", "storm", "snow"]
const LABELS := {"clear": "Clear", "partly_cloudy": "Partly cloudy", "cloudy": "Overcast", "fog": "Fog",
	"drizzle": "Drizzle", "rain": "Rain", "storm": "Thunderstorm", "snow": "Snow"}
## Average high / low in deg F by month (Chapel Hill normals), and rainy-day share.
const CLIMATE := [
	[50, 29, 0.33], [54, 31, 0.30], [62, 38, 0.33], [72, 46, 0.30], [79, 55, 0.32], [86, 64, 0.33],
	[89, 68, 0.37], [87, 67, 0.33], [81, 60, 0.27], [72, 48, 0.23], [62, 38, 0.27], [53, 31, 0.30],
]
## What each condition looks like: cloud cover, rain amount, fog, wind m/s.
const LOOK := {
	"clear": [0.05, 0.0, 0.0, 2.0], "partly_cloudy": [0.4, 0.0, 0.0, 3.0], "cloudy": [0.85, 0.0, 0.05, 4.0],
	"fog": [0.7, 0.0, 0.85, 1.0], "drizzle": [0.9, 0.3, 0.15, 3.5], "rain": [0.95, 0.65, 0.1, 5.5],
	"storm": [1.0, 1.0, 0.05, 9.0], "snow": [0.95, 0.0, 0.2, 3.0],
}

var seed_value := 1795
var _states := PackedByteArray()   # condition index per step from step 0
var _override := -1
var _override_until := -1.0


func _init(p_seed := 1795) -> void:
	seed_value = p_seed


func _month_of_step(step: int) -> int:
	var day := int(floor(step * STEP_HOURS / 24.0)) + 1
	return int(CityCalendar.date_of(day).month)


## Transition from one condition to the next, shaped by the month's wetness.
func _next(prev: int, step: int, rng: RandomNumberGenerator) -> int:
	var m := _month_of_step(step)
	var wet: float = CLIMATE[m - 1][2]
	var hour := fmod(step * STEP_HOURS, 24.0)
	var cold: bool = CLIMATE[m - 1][1] < 34
	var summer_pm := m in [6, 7, 8] and hour >= 12.0 and hour <= 18.0
	var w := {}
	match CONDITIONS[prev]:
		"clear": w = {"clear": 0.7, "partly_cloudy": 0.25, "fog": 0.05 if hour < 9.0 else 0.0}
		"partly_cloudy": w = {"clear": 0.3, "partly_cloudy": 0.4, "cloudy": 0.25 + wet * 0.2, "storm": 0.06 if summer_pm else 0.0}
		"cloudy": w = {"partly_cloudy": 0.3, "cloudy": 0.35, "drizzle": wet * 0.5, "rain": wet * 0.6, "fog": 0.05}
		"fog": w = {"cloudy": 0.4, "partly_cloudy": 0.4, "fog": 0.2 if hour < 9.0 else 0.0}
		"drizzle": w = {"drizzle": 0.3, "rain": 0.25, "cloudy": 0.45}
		"rain": w = {"rain": 0.4, "drizzle": 0.25, "cloudy": 0.3, "storm": 0.1 if m in [5, 6, 7, 8, 9] else 0.02}
		"storm": w = {"rain": 0.6, "cloudy": 0.3, "storm": 0.1}
		"snow": w = {"snow": 0.45, "cloudy": 0.55}
	var total := 0.0
	for k in w: total += float(w[k])
	var r := rng.randf() * total
	var pick := "clear"
	for k in w:
		r -= float(w[k])
		if r <= 0.0:
			pick = k
			break
	if cold and pick in ["rain", "drizzle"] and rng.randf() < 0.35:
		pick = "snow"
	if pick == "snow" and not cold:
		pick = "rain"
	return CONDITIONS.find(pick)


func _ensure(step: int) -> void:
	if step < _states.size():
		return
	var rng := RandomNumberGenerator.new()
	var start := _states.size()
	_states.resize(step + 1)
	for s in range(start, step + 1):
		rng.seed = hash([seed_value, "weather", s])
		_states[s] = 1 if s == 0 else _next(_states[s - 1], s, rng)


func condition_at_step(step: int) -> String:
	if step < 0:
		step = 0
	_ensure(step)
	return CONDITIONS[_states[step]]


## Force a condition for some game hours (missions, debug). t_hours = now.
func force(condition: String, t_hours: float, hours: float) -> void:
	_override = CONDITIONS.find(condition)
	_override_until = t_hours + hours if _override >= 0 else -1.0


func clear_force() -> void:
	_override = -1


func _cond_at(t_hours: float) -> String:
	if _override >= 0 and t_hours < _override_until:
		return CONDITIONS[_override]
	return condition_at_step(int(floor(t_hours / STEP_HOURS)))


## Everything the world needs to show the weather at a moment.
func sample(t_hours: float) -> Dictionary:
	var cond := _cond_at(t_hours)
	var into := fmod(t_hours, STEP_HOURS)
	var look: Array = LOOK[cond].duplicate()
	if into > STEP_HOURS - BLEND_HOURS:
		var nxt := _cond_at(t_hours + BLEND_HOURS + 0.01)
		var f := smoothstep(STEP_HOURS - BLEND_HOURS, STEP_HOURS, into)
		var b: Array = LOOK[nxt]
		for k in 4:
			look[k] = lerpf(float(look[k]), float(b[k]), f)
	var day := int(floor(t_hours / 24.0)) + 1
	var hour := fmod(t_hours, 24.0)
	var m := int(CityCalendar.date_of(day).month)
	var hi: float = CLIMATE[m - 1][0]
	var lo: float = CLIMATE[m - 1][1]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, "temp", day])
	var anomaly := rng.randfn(0.0, 5.0)
	# Coldest near 06:00, warmest near 15:00; clouds and rain flatten the curve.
	var diurnal := 0.5 - 0.5 * cos((hour - 6.0) / 9.0 * PI) if hour >= 6.0 and hour <= 15.0 \
		else 0.5 + 0.5 * cos((fposmod(hour - 15.0, 24.0)) / 15.0 * PI)
	var flatten := 1.0 - 0.45 * float(look[0])
	var temp_f := lerpf(lo, hi, 0.5 + (diurnal - 0.5) * flatten) + anomaly - float(look[1]) * 4.0
	var lightning := 0.0
	if cond == "storm":
		var r2 := RandomNumberGenerator.new()
		r2.seed = hash([seed_value, "bolt", int(t_hours * 600.0)])
		lightning = 1.0 if r2.randf() < 0.02 else 0.0
	return {
		"condition": cond, "label": LABELS[cond], "cloud": look[0], "rain": look[1], "fog": look[2],
		"wind": look[3], "snow": 1.0 if cond == "snow" else 0.0,
		"temp_f": snappedf(temp_f, 0.1), "temp_c": snappedf((temp_f - 32.0) * 5.0 / 9.0, 0.1),
		"wet": clampf(float(look[1]) * 1.5, 0.0, 1.0), "lightning": lightning,
	}


## Conditions for the next `hours`, one entry per step: [{hour_from_now, condition, label}].
func forecast(t_hours: float, hours: float = 24.0) -> Array:
	var out: Array = []
	var s0 := int(floor(t_hours / STEP_HOURS))
	for k in int(ceil(hours / STEP_HOURS)) + 1:
		var c := condition_at_step(s0 + k)
		out.append({"t": (s0 + k) * STEP_HOURS, "condition": c, "label": LABELS[c]})
	return out


func is_bad(t_hours: float) -> bool:
	return _cond_at(t_hours) in ["rain", "storm", "snow"]


func save_data() -> Dictionary:
	return {"override": _override, "until": _override_until}


func load_data(d: Dictionary) -> void:
	_override = int(d.get("override", -1))
	_override_until = float(d.get("until", -1.0))
