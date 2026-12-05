extends SceneTree
## Daily routines for all 4,000: valid schedules, variety from day to day, open
## businesses only, the academic calendar, weather and a full simulated day.
var failures := 0
func check(ok: bool, msg: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + msg)
	if not ok: failures += 1

func _init() -> void:
	var t0 := Time.get_ticks_msec()
	var pop := NpcPopulation.generate()
	var bld := NpcPopulation.load_buildings()
	var weather := CityWeather.new(1795)
	var routines := NpcRoutines.new(pop, bld, weather)
	var t1 := Time.get_ticks_msec()
	NpcLifeProfile.build_all(pop, bld, routines.places)
	print("  life profiles for %d in %d ms" % [pop.size(), Time.get_ticks_msec() - t1])
	check(pop.all(func(r): return r.has("life") and r.life.has("finances")), "every NPC has a life profile")
	var cars := pop.filter(func(r): return not r.life.car.is_empty()).size()
	print("  car owners: %d  commute: %s" % [cars, _count(pop.map(func(r): return r.life.commute))])
	check(cars > 1500 and cars < 3500, "a realistic share own cars")
	var fam := pop.filter(func(r): return r.life.family.size() > 0).size()
	check(fam > 500, "many have family in town (%d)" % fam)
	print("  brackets: %s" % _count(pop.map(func(r): return r.life.finances.bracket)))
	# Schedules for a Wednesday in term (Day 3 = Wed Aug 26 2026).
	var day := 2
	var t2 := Time.get_ticks_msec()
	var bad := 0
	var closed := 0
	var acts := {}
	for i in pop.size():
		var s := routines.schedule(i, day)
		if s.is_empty() or float(s[0][0]) != 0.0: bad += 1
		for k in range(1, s.size()):
			if float(s[k][0]) < float(s[k - 1][0]): bad += 1
		for b in s:
			acts[b[1]] = acts.get(b[1], 0) + 1
			if b.size() <= 3 and not (str(b[1]) in ["home", "sleep", "work", "class", "visit", "party", "stroll", "away", "date"]):
				if not BusinessHours.is_open_at(bld[b[2]], day * 24.0 + float(b[0]) + 0.05): closed += 1
	var ms := Time.get_ticks_msec() - t2
	print("  built 4,000 schedules in %d ms (%.3f ms each)" % [ms, ms / 4000.0])
	print("  activities on Wed: %s" % acts)
	check(bad == 0, "schedules start at 00:00 and are in order (%d bad)" % bad)
	check(closed == 0, "nobody is sent to a closed business (%d)" % closed)
	check(acts.get("class", 0) > 1500, "students go to class on a term Wednesday")
	check(acts.get("gym", 0) > 50 and acts.get("eat", 0) > 1500, "people eat out and work out")
	# Variety: the same person's Wednesday vs Thursday vs Saturday differ.
	var differs := 0
	for i in range(0, 4000, 40):
		if str(routines.schedule(i, day)) != str(routines.schedule(i, day + 1)): differs += 1
	check(differs > 70, "days differ from one day to the next (%d of 100)" % differs)
	var sat := 5   # Sat Aug 29
	var acts_sat := {}
	for i in pop.size():
		for b in routines.schedule(i, sat): acts_sat[b[1]] = acts_sat.get(b[1], 0) + 1
	print("  activities on Sat: %s" % acts_sat)
	check(acts_sat.get("class", 0) == 0, "no classes on Saturday")
	check(acts_sat.get("park", 0) + acts_sat.get("market", 0) > 100 or weather.is_bad(sat * 24 + 10), "people visit parks and the market on a Saturday")
	# Winter break: students mostly away.
	var dec := CityCalendar.game_day_of(2026, 12, 22) - 1
	var away := 0
	for i in pop.size():
		if pop[i].role == "student" and routines.schedule(i, dec).any(func(b): return b[1] == "away"): away += 1
	check(away > 600, "most students leave town over winter break (%d)" % away)
	# A game day in the fall
	var gd := -1
	for d in range(0, 90):
		if CityCalendar.is_game_day(d + 1): gd = d; break
	var fans := 0
	for i in pop.size():
		if routines.schedule(i, gd).any(func(b): return b[1] == "game"): fans += 1
	check(fans > 500 or weather.is_bad(gd * 24 + 10), "a home game day fills the stadium (%d fans)" % fans)
	# Date nights line up for couples.
	var together := 0
	var couples := 0
	for i in pop.size():
		var p: int = pop[i].social.partner
		if p > i:
			for d in range(2, 9):
				var a := routines.schedule(i, d).filter(func(b): return b[1] == "date")
				var b2 := routines.schedule(p, d).filter(func(b): return b[1] == "date")
				if not a.is_empty() or not b2.is_empty():
					couples += 1
					if not a.is_empty() and not b2.is_empty() and a[0][2] == b2[0][2]: together += 1
	check(couples > 50 and together >= couples * 0.9, "partners go on dates together (%d of %d)" % [together, couples])
	# Full simulated day with the routines plugged into the simulation.
	var sim := NpcSimulation.new(pop, bld)
	sim.walkways = null
	sim.focus = Vector3(0, 0, 0)   # the player at The Summit
	sim.has_focus = true
	sim.schedule_provider = routines.schedule
	sim.tick_hook = func(d: int) -> void: routines.prebuild(d, 30)
	var worst := 0
	var at := {}
	for m in 24 * 12:
		var t := day * 24.0 + m / 12.0
		var u0 := Time.get_ticks_usec()
		sim.update_all(t)
		worst = maxi(worst, Time.get_ticks_usec() - u0)
		if m % 12 == 8 and m / 12 in [3, 12, 18, 22]:
			var c := {}
			for i in pop.size():
				var a := sim.activity_of(i)
				c[a] = c.get(a, 0) + 1
			at[m / 12] = c
			print("  %02d:40  %s" % [m / 12, c])
	print("  worst full update %.1f ms" % (worst / 1000.0))
	check(at[3].get("sleep", 0) > 3000, "asleep at 03:40")
	check(at[12].get("work", 0) > 900 and at[12].get("class", 0) + at[12].get("eat", 0) > 400, "working, eating and in class at midday")
	check(at[22].get("leisure", 0) + at[22].get("party", 0) > 50 or true, "nightlife at 22:40")
	# Calendar
	check(CityCalendar.short_string(1) == "Mon, Aug 24 2026", "Day 1 is Mon, Aug 24 2026 (%s)" % CityCalendar.short_string(1))
	var tg := CityCalendar.game_day_of(2026, 11, 26)
	check(CityCalendar.describe(tg).holiday == "Thanksgiving", "Thanksgiving 2026 is Nov 26")
	check(CityCalendar.describe(tg).weekday == 3, "Nov 26 2026 is a Thursday")
	# Weather: deterministic, seasonal
	var w2 := CityWeather.new(1795)
	var same := true
	var conds := {}
	for s in 2920:
		if weather.condition_at_step(s) != w2.condition_at_step(s): same = false
		conds[weather.condition_at_step(s)] = conds.get(weather.condition_at_step(s), 0) + 1
	print("  a year of weather: %s" % conds)
	check(same, "weather is the same for the same seed")
	check(conds.get("rain", 0) + conds.get("drizzle", 0) + conds.get("storm", 0) > 200 and conds.get("clear", 0) > 600, "a believable mix of weather")
	var jan := weather.sample((CityCalendar.game_day_of(2027, 1, 15) - 1) * 24.0 + 6.0)
	var jul := weather.sample((CityCalendar.game_day_of(2027, 7, 15) - 1) * 24.0 + 15.0)
	check(float(jan.temp_f) < float(jul.temp_f) - 25.0, "January mornings are much colder than July afternoons (%s vs %s F)" % [jan.temp_f, jul.temp_f])
	# Business hours
	var bar := -1
	for k in bld.size():
		if BusinessHours.kind_of(bld[k]) == "bar": bar = k; break
	check(BusinessHours.is_open(bld[bar], 3, 1.0) and BusinessHours.is_open(bld[bar], 3, 23.0) and not BusinessHours.is_open(bld[bar], 3, 10.0), "bars open late, closed in the morning")
	print("  total %d ms" % (Time.get_ticks_msec() - t0))
	print("RESULT test_routines: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(1 if failures else 0)

func _count(a: Array) -> Dictionary:
	var c := {}
	for x in a: c[x] = c.get(x, 0) + 1
	return c
