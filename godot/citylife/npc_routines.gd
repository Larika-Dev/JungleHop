## Everyone's day, built fresh for each calendar day from who they are: their job
## and shift, classes (a weekly timetable for students), sleep type, money, car,
## favourite places, friends and family, the weather, the academic calendar,
## holidays, game days, parties and business hours. A schedule is the same
## format NpcSimulation always used ([hour, activity, building_index]) with an
## optional 4th entry, an exact spot (Vector3) for places that are not inside a
## building: parks, the farmers' market, a tailgate.
##
## Activities: sleep, home, work, class, study, eat, shop, groceries, gym, park,
## stroll, leisure (bar), party, visit, date, cinema, errand, jobhunt, market,
## game, tailgate, away (out of town; not on the street).
##
## Days here are 0-based like NpcSimulation (floor(t / 24)); calendar day = day + 1.
class_name NpcRoutines
extends RefCounted

var population: Array
var buildings: Array
var places: Dictionary
var weather: CityWeather
## i -> Array of [day, start, end, activity, building_index, spot_or_null]
var appointments := {}
## Optional: func(i: int, day: int) -> Array of the same rows, for world events.
var event_rows: Callable

var _day := PackedInt32Array()
var _sched: Array = []
var _next_day := PackedInt32Array()
var _next: Array = []
var _prebuild_cursor := 0
var _party_cache := {}
var _student_houses: Array = []
var builds := 0
var _doors := PackedVector3Array()
var _plans := {}    # i -> {day: plan} for the last two days built


func _init(p_population: Array, p_buildings: Array, p_weather: CityWeather) -> void:
	population = p_population
	buildings = p_buildings
	weather = p_weather
	places = CityPlaces.index(buildings)
	for b in buildings:
		_doors.append(CityPlaces.door(b))
	resize()
	var seen := {}
	for rec in population:
		if rec.role == "student":
			var hi := home_of(rec)
			if hi >= 0 and str(buildings[hi].typology) == "house" and not seen.has(hi):
				seen[hi] = true
				_student_houses.append(hi)


func resize() -> void:
	var n := population.size()
	var old := _day.size()
	_day.resize(n)
	_next_day.resize(n)
	_sched.resize(n)
	_next.resize(n)
	for i in range(old, n):
		_day[i] = -999
		_next_day[i] = -999


func invalidate(i: int = -1) -> void:
	if i < 0:
		_day.fill(-999)
		_next_day.fill(-999)
		_plans.clear()
	elif i < _day.size():
		_day[i] = -999
		_next_day[i] = -999
		_plans.erase(i)


## The schedule NpcSimulation follows for NPC i on day (0-based).
func schedule(i: int, day: int) -> Array:
	if i >= _day.size():
		resize()
	if _day[i] == day:
		return _sched[i]
	if _next_day[i] == day:
		_sched[i] = _next[i]
		_day[i] = day
		return _sched[i]
	_sched[i] = build(i, day)
	_day[i] = day
	return _sched[i]


## Builds up to `budget` of tomorrow's schedules ahead of time, so midnight is not a spike.
func prebuild(day: int, budget: int) -> void:
	var n := population.size()
	for k in budget:
		if n == 0: return
		_prebuild_cursor = (_prebuild_cursor + 1) % n
		var i := _prebuild_cursor
		if _next_day[i] != day + 1:
			_next[i] = build(i, day + 1)
			_next_day[i] = day + 1


func home_of(rec: Dictionary) -> int:
	var hi: int = places.by_id.get(str(rec.home), int(rec.get("home_index", -1)))
	return hi


# ----------------------------------------------------------------------------- building a day

func build(i: int, day: int) -> Array:
	builds += 1
	var rec: Dictionary = population[i]
	var home := home_of(rec)
	if home < 0:
		return [[0.0, "home", 0]]
	var prev := _plan_cached(i, day - 1)
	var cur := _plan_cached(i, day)
	var out: Array = []
	# What they were doing at midnight: asleep, or still out from last night.
	var carry: Array = []
	for b in prev.blocks:
		if float(b[0]) < 24.0:
			carry = b
	var bed_prev: float = prev.bed
	if bed_prev <= 24.0 or carry.is_empty():
		out.append([0.0, "sleep", home])
	else:
		var c: Array = carry.duplicate()
		c[0] = 0.0
		out.append(c)
		for b in prev.blocks:
			if float(b[0]) >= 24.0:
				var s: Array = b.duplicate()
				s[0] = float(b[0]) - 24.0
				out.append(s)
		out.append([bed_prev - 24.0, "sleep", home])
	var after: float = out[out.size() - 1][0]
	for b in cur.blocks:
		if float(b[0]) < 24.0 and float(b[0]) > after:
			out.append(b)
	if cur.bed < 24.0:
		out.append([cur.bed, "sleep", home])
	_apply_rows(out, _rows_for(i, day), home)
	_close_check(out, day, home)
	return _normalize(out)


func _plan_cached(i: int, day: int) -> Dictionary:
	var m: Dictionary = _plans.get(i, {})
	if m.has(day):
		return m[day]
	var p := _plan(i, day)
	if m.size() >= 3:
		var lo: int = m.keys().min()
		m.erase(lo)
	m[day] = p
	_plans[i] = m
	return p


## One day's plan from waking up: {wake, bed (may pass 24), blocks}.
func _plan(i: int, day: int) -> Dictionary:
	var rec: Dictionary = population[i]
	var life: Dictionary = rec.get("life", {})
	var prefs: Dictionary = life.get("prefs", {})
	var info := CityCalendar.describe(day + 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([rec.npc_id, day, "day"])
	var home := home_of(rec)
	var p := {"wake": 7.0, "bed": 23.0, "blocks": []}
	var chrono := str(prefs.get("chronotype", "regular"))
	var off: bool = bool(info.weekend) or str(info.holiday) != ""
	match chrono:
		"early_bird":
			p.wake = rng.randf_range(5.5, 6.5) + (0.5 if off else 0.0)
			p.bed = rng.randf_range(21.5, 22.5)
		"night_owl":
			p.wake = rng.randf_range(8.5, 10.0) + (1.25 if off else 0.0)
			p.bed = rng.randf_range(24.5, 26.0) + (0.75 if info.weekday in [4, 5] else 0.0)
		_:
			p.wake = rng.randf_range(6.5, 7.5) + (1.0 if off else 0.0)
			p.bed = rng.randf_range(22.5, 23.75) + (0.75 if info.weekday in [4, 5] else 0.0)
	match str(rec.role):
		"worker": _worker(i, rec, prefs, info, day, rng, p, home)
		"student": _student(i, rec, prefs, info, day, rng, p, home)
		"retired":
			p.wake = minf(p.wake, rng.randf_range(5.75, 7.0))
			p.bed = minf(p.bed, rng.randf_range(21.0, 22.5))
			_free_day(i, rec, prefs, info, day, rng, p, home, true)
		_: _unemployed(i, rec, prefs, info, day, rng, p, home)
	return p


func _add(p: Dictionary, h: float, act: String, bi: int, spot = null) -> void:
	if bi < 0:
		return
	if spot == null:
		p.blocks.append([h, act, bi])
	else:
		p.blocks.append([h, act, bi, spot])


func _open(bi: int, day: int, h: float, dur: float = 0.5) -> bool:
	if bi < 0:
		return false
	var b: Dictionary = buildings[bi]
	return BusinessHours.is_open_at(b, day * 24.0 + h) and BusinessHours.is_open_at(b, day * 24.0 + h + dur * 0.9)


## First open place among candidates (favourite first), nearest to `near` if given.
func _pick_open(cands: Array, day: int, h: float, dur: float, rng: RandomNumberGenerator, near := Vector3.INF) -> int:
	if near == Vector3.INF:
		for c in cands:
			if c is int and c >= 0 and _open(c, day, h, dur):
				return c
		return -1
	# A favourite ([fav] + list: the first entry appears twice) if open, else
	# one of the three nearest open places.
	if cands.size() > 1 and cands[0] is int and cands[0] >= 0 and cands.find(cands[0], 1) >= 0 and _open(cands[0], day, h, dur):
		return cands[0]
	var best := [-1, -1, -1]
	var bd := [INF, INF, INF]
	for c in cands:
		if not (c is int) or c < 0:
			continue
		var d := _doors[c].distance_squared_to(near)
		if d >= bd[2] or not _open(c, day, h, dur):
			continue
		if d < bd[0]:
			best = [c, best[0], best[1]]; bd = [d, bd[0], bd[1]]
		elif d < bd[1]:
			best = [best[0], c, best[1]]; bd = [bd[0], d, bd[1]]
		else:
			best[2] = c; bd[2] = d
	var n := 3 if best[2] >= 0 else (2 if best[1] >= 0 else (1 if best[0] >= 0 else 0))
	return best[rng.randi() % n] if n > 0 else -1


func _bad(day: int, h: float) -> bool:
	return weather != null and weather.is_bad(day * 24.0 + h)


func _home_pos(home: int) -> Vector3:
	return _doors[home]


func _worker(i: int, rec: Dictionary, prefs: Dictionary, info: Dictionary, day: int, rng: RandomNumberGenerator, p: Dictionary, home: int) -> void:
	var work: int = places.by_id.get(str(rec.get("workplace", "")), int(rec.get("work_index", -1)))
	var s := float(rec.get("_shift_start", 9.0))
	var l := float(rec.get("_shift_len", 8.0))
	var works: bool = work >= 0 and bool(rec.work_days[info.weekday])
	if works and CityCalendar.is_closure_holiday(info) and BusinessHours.hours_on(buildings[work], day + 1).is_empty():
		works = false
	if not works:
		_free_day(i, rec, prefs, info, day, rng, p, home, false)
		return
	if s >= 20.0:   # night shift: up in the afternoon, home after sunrise
		p.wake = rng.randf_range(13.5, 15.0)
		_add(p, p.wake, "home", home)
		_evening_errand(i, rec, prefs, info, day, rng, p, home, p.wake + 1.0, s - 1.0)
		_add(p, s - 0.75 if p.blocks.size() > 1 else s, "home", home)
		_add(p, s, "work", work)
		_add(p, s + l, "home", home)
		p.bed = s + l + rng.randf_range(0.5, 1.0)
		return
	p.wake = s - rng.randf_range(1.0, 1.75)
	_add(p, p.wake, "home", home)
	var cafe := int(prefs.get("cafe", -1))
	if rng.randf() < 0.3 and p.wake + 0.5 < s - 0.6 and _open(cafe, day, p.wake + 0.5, 0.35):
		_add(p, p.wake + 0.5, "eat", cafe)
	_add(p, s, "work", work)
	if l >= 6.0:
		var lunch := s + l * 0.5
		if rng.randf() < 0.6:
			var wp := _doors[work]
			var f := _pick_open(places.food, day, lunch, 0.5, rng, wp)
			if f >= 0:
				_add(p, lunch, "eat", f)
				_add(p, lunch + 0.5, "work", work)
	var end := s + l
	if end + 0.5 < p.bed - 0.5:
		_add(p, end, "home", home)
		_evening(i, rec, prefs, info, day, rng, p, home, end + 0.25)
	else:
		_add(p, end, "home", home)


func _student(i: int, rec: Dictionary, prefs: Dictionary, info: Dictionary, day: int, rng: RandomNumberGenerator, p: Dictionary, home: int) -> void:
	var term: String = info.term
	if term in ["break", "summer"]:
		# Most students leave town over breaks; the rest have free days.
		var stays := hash([rec.npc_id, "stays", term, info.month]) % 10 < (3 if term == "summer" else 4)
		if not stays:
			p.blocks = [[p.wake, "away", home]]
			p.bed = 23.0
			return
		_free_day(i, rec, prefs, info, day, rng, p, home, false)
		return
	if info.weekend:
		_free_day(i, rec, prefs, info, day, rng, p, home, false)
		return
	var classes := timetable(i).filter(func(c): return info.weekday in c.days) if term == "classes" else []
	classes.sort_custom(func(a, b): return a.start < b.start)
	var first: float = classes[0].start if not classes.is_empty() else 10.0
	p.wake = minf(p.wake, first - rng.randf_range(0.6, 1.2))
	_add(p, p.wake, "home", home)
	var dining: Array = places.dining
	if rng.randf() < 0.4 and p.wake + 0.4 < first - 0.6:
		_add(p, p.wake + 0.35, "eat", _pick_open(dining + places.cafe, day, p.wake + 0.35, 0.4, rng, _home_pos(home)))
	var t: float = p.wake + 0.4
	var ate_lunch := false
	var lib: int = places.library[hash([rec.npc_id, "lib"]) % places.library.size()] if not places.library.is_empty() else -1
	var ambitious := float(rec.traits.get("ambitious", 0.5))
	for c in classes:
		if c.start - t > 1.0:
			# A gap: lunch if it is lunchtime, otherwise study or hang out on the quad.
			if not ate_lunch and t <= 13.5 and c.start >= 12.0:
				var f := _pick_open(dining + places.food, day, maxf(t, 11.5), 0.6, rng, _doors[c.building])
				_add(p, maxf(t, 11.5), "eat", f)
				ate_lunch = f >= 0
			elif not _bad(day, t) and rng.randf() < 0.35:
				var pk := CityParks.nearest(_doors[c.building])
				_add(p, t, "park", c.building, CityParks.spot(pk, hash([i, day, int(t)]), buildings))
			elif lib >= 0 and _open(lib, day, t, 0.8):
				_add(p, t, "study", lib)
		_add(p, c.start - 0.1, "class", c.building)
		t = c.start + c.length
	if not classes.is_empty():
		_add(p, t, "home", home)
	if not ate_lunch and t < 14.0:
		_add(p, maxf(t, 12.0), "eat", _pick_open(dining + places.food, day, maxf(t, 12.0), 0.6, rng))
		t = maxf(t, 12.0) + 0.6
		_add(p, t, "home", home)
	# Afternoon: gym, library or home.
	if bool(prefs.get("gym", false)) and rng.randf() < 0.45:
		var g := _pick_open(places.gym, day, maxf(t, 15.0), 1.25, rng)
		if g >= 0:
			_add(p, maxf(t, 15.0), "gym", g)
			t = maxf(t, 15.0) + 1.25
			_add(p, t, "home", home)
	if lib >= 0 and (rng.randf() < 0.25 + ambitious * 0.5 or term == "finals") and _open(lib, day, t + 0.25, 1.5):
		_add(p, t + 0.25, "study", lib)
		t += rng.randf_range(1.25, 2.5)
		_add(p, t, "home", home)
	var dinner := maxf(t + 0.25, 17.5 + rng.randf_range(0.0, 1.5))
	_add(p, dinner, "eat", _pick_open(dining + places.food, day, dinner, 0.7, rng, _home_pos(home)))
	_add(p, dinner + 0.75, "home", home)
	_evening(i, rec, prefs, info, day, rng, p, home, dinner + 1.0)


func _unemployed(i: int, rec: Dictionary, prefs: Dictionary, info: Dictionary, day: int, rng: RandomNumberGenerator, p: Dictionary, home: int) -> void:
	if info.weekend or info.holiday != "":
		_free_day(i, rec, prefs, info, day, rng, p, home, false)
		return
	p.wake = maxf(p.wake, rng.randf_range(7.5, 9.5))
	_add(p, p.wake, "home", home)
	var t: float = p.wake + 1.0
	if rng.randf() < 0.6:
		var cands: Array = places.office.duplicate()
		if cands.is_empty(): cands = places.shop.duplicate()
		var o := _pick_open(cands, day, t, 1.5, rng, _home_pos(home))
		_add(p, t, "jobhunt", o)
		t += 1.5
		if not places.library.is_empty() and rng.randf() < 0.5:
			_add(p, t, "jobhunt", _pick_open(places.library, day, t, 1.5, rng))
			t += 1.5
		_add(p, t, "home", home)
	_afternoon(i, rec, prefs, info, day, rng, p, home, maxf(t, 13.0), 17.0)
	_evening(i, rec, prefs, info, day, rng, p, home, 17.5)


## A day with nothing fixed: sleep in, brunch, errands, the park or the market,
## friends and family, then an evening out or in.
func _free_day(i: int, rec: Dictionary, prefs: Dictionary, info: Dictionary, day: int, rng: RandomNumberGenerator, p: Dictionary, home: int, retired: bool) -> void:
	_add(p, p.wake, "home", home)
	var t: float = p.wake + rng.randf_range(0.5, 1.25)
	var fan: bool = rec.role == "student" or "basketball" in rec.get("interests", []) or "sports" in rec.get("interests", []) or hash([rec.npc_id, "fan"]) % 5 == 0
	if info.game_day and fan and places.stadium >= 0 and hash([rec.npc_id, day, "game"]) % 10 < (7 if rec.role == "student" else 5):
		var fq := 1
		_add(p, maxf(t, 9.5), "tailgate", places.stadium, CityParks.spot(fq, hash([i, day, "tg"]), buildings))
		_add(p, 12.0, "game", places.stadium)
		_add(p, 15.75, "home", home)
		_evening(i, rec, prefs, info, day, rng, p, home, 17.5)
		return
	# Morning
	var market: bool = info.weekday == 5 and info.month >= 4 and info.month <= 11 and not _bad(day, 9.0)
	var r := rng.randf()
	if market and r < (0.45 if retired else 0.25):
		_add(p, maxf(t, 8.0), "market", int(places.grocery[0]) if not places.grocery.is_empty() else home, CityParks.spot(3, hash([i, day, "mk"]), buildings))
		t = maxf(t, 8.0) + rng.randf_range(0.75, 1.5)
		_add(p, t, "home", home)
	elif retired and not _bad(day, t) and r < 0.6:
		var pk := int(prefs.get("park", 0))
		_add(p, t, "park", home, CityParks.spot(pk, hash([i, day, "am"]), buildings))
		t += rng.randf_range(0.75, 1.5)
		var c := _pick_open([int(prefs.get("cafe", -1))] + places.cafe, day, t, 0.6, rng)
		if c >= 0 and rng.randf() < 0.5:
			_add(p, t, "eat", c)
			t += 0.6
		_add(p, t, "home", home)
	elif r < 0.55:
		var brunch := maxf(t, 9.5)
		var c2 := _pick_open([int(prefs.get("cafe", -1)), int(prefs.get("food", -1))] + places.cafe, day, brunch, 0.9, rng, _home_pos(home))
		if c2 >= 0:
			_add(p, brunch, "eat", c2)
			t = brunch + rng.randf_range(0.7, 1.2)
			_add(p, t, "home", home)
	# Errands: bank and groceries most free days.
	if info.weekday <= 5 and rng.randf() < 0.25 and not places.bank.is_empty() and _open(places.bank[0], day, maxf(t, 10.0), 0.4):
		_add(p, maxf(t, 10.0), "errand", places.bank[0])
		t = maxf(t, 10.0) + 0.4
		_add(p, t, "home", home)
	if rng.randf() < 0.45:
		var g := _pick_open([int(prefs.get("grocery", -1))] + places.grocery, day, maxf(t, 10.5), 0.75, rng, _home_pos(home))
		if g >= 0:
			_add(p, maxf(t, 10.5), "groceries", g)
			t = maxf(t, 10.5) + rng.randf_range(0.6, 1.0)
			_add(p, t, "home", home)
	_afternoon(i, rec, prefs, info, day, rng, p, home, maxf(t + 0.25, 12.5), 17.0 if not retired else 16.5)
	_evening(i, rec, prefs, info, day, rng, p, home, 17.5 if not retired else 17.0)


func _afternoon(i: int, rec: Dictionary, prefs: Dictionary, info: Dictionary, day: int, rng: RandomNumberGenerator, p: Dictionary, home: int, from: float, to: float) -> void:
	if to - from < 1.0:
		return
	var opts := {}
	var good := not _bad(day, from + 0.5)
	opts["home"] = 0.6 if bool(prefs.get("homebody", false)) else 0.25
	if good: opts["park"] = 0.5
	if bool(prefs.get("gym", false)): opts["gym"] = 0.45
	opts["shop"] = 0.35
	opts["visit"] = 0.3
	opts["family"] = 0.15
	if bool(prefs.get("cinema_fan", false)) and not places.cinema.is_empty(): opts["cinema"] = 0.2
	if not good: opts["eat"] = 0.25
	if good: opts["stroll"] = 0.2
	var pick := _weighted(opts, rng)
	var dur := minf(to - from, rng.randf_range(1.0, 2.25))
	_do(i, rec, prefs, day, rng, p, home, pick, from, dur)


## Evening after work or class: dinner out, a date, the gym, a bar, a party,
## friends, a film, or a night in.
func _evening(i: int, rec: Dictionary, prefs: Dictionary, info: Dictionary, day: int, rng: RandomNumberGenerator, p: Dictionary, home: int, from: float) -> void:
	var bed: float = p.bed
	if bed - from < 1.0:
		return
	# Date night with the partner, the same night and place for both of them.
	var partner := int(rec.social.get("partner", -1))
	if partner >= 0 and partner < population.size():
		var a := mini(i, partner)
		var b := maxi(i, partner)
		if hash([a, b, int(day / 7), "date"]) % 7 == info.weekday and _evening_free(population[partner], info) and from <= 19.0:
			var drng := RandomNumberGenerator.new()
			drng.seed = hash([a, b, day, "place"])
			var cands: Array = places.food.duplicate()
			var hp := _home_pos(home)
			cands.sort_custom(func(x, y): return _doors[x].distance_squared_to(hp) < _doors[y].distance_squared_to(hp))
			var spot_b := _pick_open(cands.slice(0, 12), day, 19.0, 1.5, drng)
			if spot_b >= 0:
				_add(p, 19.0, "date", spot_b)
				_add(p, 20.5, "home", home)
				return
	var party := party_for(i, day)
	if party >= 0:
		_add(p, 22.0 + float(hash([i, day]) % 4) * 0.25, "party", party)
		p.bed = maxf(bed, 25.5 + float(hash([i, day, "pb"]) % 4) * 0.25)
		_add(p, p.bed - 0.4, "home", home)
		return
	var opts := {}
	var outgoing := float(rec.traits.get("outgoing", 0.5))
	var wild := float(rec.traits.get("wild", 0.5))
	var weekend_night: bool = info.weekday in [4, 5]
	opts["home"] = 0.9 if bool(prefs.get("homebody", false)) else 0.45
	opts["eat"] = 0.3 + (0.15 if str(rec.life.get("finances", {}).get("bracket", "")) in ["well_off", "wealthy"] else 0.0)
	if bool(prefs.get("gym", false)) and from < 20.0: opts["gym"] = 0.45
	if int(rec.age) >= 21 and not places.bar.is_empty():
		opts["leisure"] = (outgoing * 0.35 + wild * 0.25) * (2.2 if weekend_night else 1.0)
	opts["visit"] = 0.2
	opts["groceries"] = 0.15 if from < 20.0 else 0.0
	if bool(prefs.get("cinema_fan", false)) and not places.cinema.is_empty(): opts["cinema"] = 0.25 if weekend_night else 0.12
	if not _bad(day, from) and from < 20.5: opts["stroll"] = 0.15
	var pick := _weighted(opts, rng)
	var dur := rng.randf_range(1.0, 2.0)
	if pick == "leisure":
		dur = rng.randf_range(1.5, 3.0) + (1.0 if weekend_night else 0.0)
		var start := maxf(from, 20.0 + rng.randf_range(0.0, 1.5))
		if start + dur > bed:
			p.bed = start + dur + 0.4
		_do(i, rec, prefs, day, rng, p, home, pick, start, dur)
		return
	if from + dur > bed - 0.25:
		dur = bed - 0.25 - from
	if dur >= 0.75:
		_do(i, rec, prefs, day, rng, p, home, pick, from, dur)


func _evening_errand(i: int, rec: Dictionary, prefs: Dictionary, info: Dictionary, day: int, rng: RandomNumberGenerator, p: Dictionary, home: int, from: float, to: float) -> void:
	if to - from >= 1.5:
		_afternoon(i, rec, prefs, info, day, rng, p, home, from, to)


func _evening_free(rec: Dictionary, info: Dictionary) -> bool:
	if rec.role != "worker":
		return true
	if not bool(rec.work_days[info.weekday]):
		return true
	return float(rec.get("_shift_start", 9.0)) + float(rec.get("_shift_len", 8.0)) <= 18.5


## Carries out an activity choice: finds the place, adds the block and the trip home.
func _do(i: int, rec: Dictionary, prefs: Dictionary, day: int, rng: RandomNumberGenerator, p: Dictionary, home: int, pick: String, from: float, dur: float) -> void:
	var hp := _home_pos(home)
	var bi := -1
	var spot = null
	var act := pick
	match pick:
		"home":
			return
		"park":
			var pk := int(prefs.get("park", 0)) if rng.randf() < 0.7 else rng.randi() % CityParks.PARKS.size()
			spot = CityParks.spot(pk, hash([i, day, int(from)]), buildings)
			bi = home
		"stroll":
			bi = home
		"gym":
			bi = _pick_open(places.gym, day, from, dur, rng)
		"shop":
			bi = _pick_open([int(prefs.get("shop", -1))] + places.shop, day, from, dur, rng, hp)
		"groceries":
			bi = _pick_open([int(prefs.get("grocery", -1))] + places.grocery, day, from, 0.75, rng, hp)
			dur = minf(dur, 0.9)
		"eat":
			bi = _pick_open([int(prefs.get("food", -1)), int(prefs.get("food2", -1))] + places.food, day, from, dur, rng, hp)
			dur = minf(dur, 1.25)
		"leisure":
			bi = _pick_open([int(prefs.get("bar", -1))] + places.bar, day, from, minf(dur, 2.0), rng, hp)
		"cinema":
			bi = _pick_open(places.cinema, day, from, 2.25, rng)
			dur = 2.25
		"visit":
			var friends: Array = rec.social.get("friends", [])
			if not friends.is_empty():
				var f: int = friends[rng.randi() % friends.size()]
				if f < population.size():
					bi = home_of(population[f])
		"family":
			act = "visit"
			var fam: Array = rec.get("life", {}).get("family", [])
			var away: Array = fam.filter(func(e): return e.id < population.size() and population[e.id].home != rec.home)
			if not away.is_empty():
				bi = home_of(population[away[rng.randi() % away.size()].id])
	if bi < 0:
		return
	_add(p, from, act, bi, spot)
	_add(p, from + dur, "home", home)


func _weighted(opts: Dictionary, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for k in opts: total += float(opts[k])
	var r := rng.randf() * total
	for k in opts:
		r -= float(opts[k])
		if r <= 0.0:
			return k
	return "home"


# ----------------------------------------------------------------------------- timetables and parties

## A student's weekly classes: 4 or 5 courses, each MWF (50 min) or TuTh (75 min).
func timetable(i: int) -> Array:
	var rec: Dictionary = population[i]
	if rec.role != "student" or places.academic.is_empty():
		return []
	var out: Array = []
	var n := 4 + hash([rec.npc_id, "load"]) % 2
	var mwf_slots := [8.0, 9.0, 10.0, 11.0, 12.0, 13.0, 14.0, 15.0]
	var tth_slots := [8.0, 9.5, 11.0, 12.5, 14.0, 15.5, 17.0]
	var used := {}
	for k in n:
		var hsh := hash([rec.npc_id, "course", k])
		var mwf := hsh % 2 == 0
		var slots: Array = mwf_slots if mwf else tth_slots
		var si := (hsh >> 3) % slots.size()
		for tries in slots.size():
			var key := ("m" if mwf else "t") + str(slots[si])
			if not used.has(key):
				used[key] = true
				break
			si = (si + 1) % slots.size()
		out.append({"days": [0, 2, 4] if mwf else [1, 3], "start": slots[si], "length": 0.83 if mwf else 1.25,
			"building": places.academic[(hsh >> 7) % places.academic.size()], "course": k})
	return out


## Student party house for this night, or -1. Thursday to Saturday nights in
## term, a few houses each night; outgoing students and the hosts go.
func party_for(i: int, day: int) -> int:
	var rec: Dictionary = population[i]
	var info := CityCalendar.describe(day + 1)
	if not (info.weekday in [3, 4, 5]) or _student_houses.is_empty():
		return -1
	if rec.role != "student" and not (int(rec.age) < 30 and float(rec.traits.get("wild", 0.5)) > 0.7):
		return -1
	if info.term == "summer" or (info.term == "break" and not info.weekend):
		return -1
	if not _party_cache.has(day):
		var r := RandomNumberGenerator.new()
		r.seed = hash([day, "parties"])
		var hosts: Array = []
		for k in (2 + r.randi() % 3):
			hosts.append(_student_houses[r.randi() % _student_houses.size()])
		_party_cache[day] = hosts
		if _party_cache.size() > 16:
			_party_cache.erase(_party_cache.keys()[0])
	var hosts: Array = _party_cache[day]
	var home := home_of(rec)
	if home in hosts:
		return home
	var outgoing := float(rec.traits.get("outgoing", 0.5)) + float(rec.traits.get("wild", 0.5)) * 0.5
	if outgoing > 0.75 and hash([rec.npc_id, day, "party"]) % 3 == 0:
		return hosts[hash([rec.npc_id, day]) % hosts.size()]
	return -1


# ----------------------------------------------------------------------------- overrides and checks

func add_appointment(i: int, day: int, start: float, end: float, activity: String, bi: int, spot = null) -> void:
	appointments.get_or_add(i, []).append([day, start, end, activity, bi, spot])
	invalidate(i)


func clear_appointments(i: int) -> void:
	appointments.erase(i)
	invalidate(i)


func _rows_for(i: int, day: int) -> Array:
	var rows: Array = []
	for r in appointments.get(i, []):
		if int(r[0]) == day:
			rows.append(r)
	if event_rows.is_valid():
		rows.append_array(event_rows.call(i, day))
	return rows


## Puts appointment rows into a schedule: during [start, end) they do the
## appointment; at end they pick up whatever the schedule had them doing.
func _apply_rows(out: Array, rows: Array, home: int) -> void:
	for r in rows:
		var s := clampf(float(r[1]), 0.0, 23.99)
		var e := clampf(float(r[2]), s + 0.05, 24.0)
		var resume: Array = [e, "home", home]
		for b in out:
			if float(b[0]) <= e:
				resume = b.duplicate()
		resume[0] = e
		var keep: Array = out.filter(func(b): return float(b[0]) < s or float(b[0]) >= e)
		out.clear()
		out.append_array(keep)
		var blk: Array = [s, str(r[3]), int(r[4])]
		if r.size() > 5 and r[5] != null:
			blk.append(r[5])
		out.append(blk)
		if e < 24.0:
			out.append(resume)
		out.sort_custom(func(a, b): return float(a[0]) < float(b[0]))


## Nobody waits inside a closed shop: blocks at a place that is closed then go home.
func _close_check(out: Array, day: int, home: int) -> void:
	for b in out:
		var act := str(b[1])
		var bi := int(b[2])
		if b.size() > 3 or bi < 0 or bi == home or act in ["home", "sleep", "visit", "party", "work", "class", "away", "stroll", "date"]:
			continue
		if not BusinessHours.is_open_at(buildings[bi], day * 24.0 + float(b[0]) + 0.05):
			b[1] = "home"
			b[2] = home


func _normalize(ev: Array) -> Array:
	ev.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var out: Array = []
	for e in ev:
		var h := clampf(float(e[0]), 0.0, 23.99)
		if not out.is_empty():
			var last: Array = out[out.size() - 1]
			if absf(float(last[0]) - h) < 0.02:
				out[out.size() - 1] = e   # a later block at the same moment wins
				e[0] = last[0]
				continue
			if str(last[1]) == str(e[1]) and int(last[2]) == int(e[2]) and last.size() == e.size() and e.size() <= 3:
				continue
		var c: Array = e.duplicate()
		c[0] = snappedf(h, 0.01)
		out.append(c)
	if out.is_empty() or float(out[0][0]) > 0.0:
		out.push_front([0.0, "sleep", out[0][2] if not out.is_empty() else 0])
	return out


# ----------------------------------------------------------------------------- readable

const VERBS := {"sleep": "asleep", "home": "at home", "work": "working", "class": "in class", "study": "studying",
	"eat": "eating", "shop": "shopping", "groceries": "getting groceries", "gym": "working out", "park": "at the park",
	"stroll": "out for a walk", "leisure": "out for drinks", "party": "at a party", "visit": "visiting", "date": "on a date",
	"cinema": "at the movies", "errand": "running errands", "jobhunt": "job hunting", "market": "at the farmers' market",
	"game": "at the game", "tailgate": "tailgating", "away": "out of town", "commuting": "on the way somewhere"}


func describe_block(b: Array) -> String:
	var act := str(b[1])
	if act.begins_with("event_") and CityEvents.KINDS.has(act.substr(6)):
		return str(CityEvents.KINDS[act.substr(6)].verb)
	var place := ""
	var bi := int(b[2])
	if act == "park" and b.size() > 3:
		place = CityParks.name_of(CityParks.nearest(b[3]))
	elif act in ["tailgate"]:
		place = "Founders' Quad"
	elif act == "market":
		place = "Carrburg Town Commons"
	elif bi >= 0 and bi < buildings.size() and not (act in ["home", "sleep", "stroll", "away"]):
		var b2: Dictionary = buildings[bi]
		place = str(b2.get("business_name")) if b2.get("business_name") else (str(b2.name) if b2.get("name") else "")
	return VERBS.get(act, act) + ("" if place == "" else " at " + place)


## "7:10 AM  at home" lines for a day, for dialogue ("what are you up to?") and debugging.
func describe_day(i: int, day: int) -> PackedStringArray:
	var out := PackedStringArray()
	for b in schedule(i, day):
		out.append("%s  %s" % [BusinessHours.fmt_hour(float(b[0])), describe_block(b)])
	return out
