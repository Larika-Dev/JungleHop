## The rest of an NPC's life, derived once from their record: money, a car (or
## not), how they get around, what and where they like to eat, drink, shop and
## unwind, when they like to sleep, and their family. Deterministic per NPC, so
## nothing here needs saving; it is stored on the record as rec.life.
##
##   rec.life = {
##     finances: {income_year, savings, debt, rent_month, bracket, money_mood},
##     car: {} or {class, color, year, plate},  commute: "car"|"bus"|"bike"|"walk",
##     prefs: {cuisine, cafe, food, bar, shop, park, gym, chronotype, music, hobby, sweet_tooth, homebody},
##     family: [{id, relation}],
##   }
class_name NpcLifeProfile
extends RefCounted

const CUISINES := ["pizza", "tacos", "takeout", "deli", "diner", "cafe", "bakery"]
const MUSIC := ["indie", "hip-hop", "country", "classical", "jazz", "pop", "metal", "bluegrass", "R&B", "electronic"]
const CAR_CLASSES := {
	"struggling": [["economy", 0.6], ["compact", 0.3], ["pickup", 0.1]],
	"getting_by": [["compact", 0.4], ["sedan", 0.3], ["pickup", 0.15], ["economy", 0.15]],
	"comfortable": [["sedan", 0.4], ["suv", 0.3], ["compact", 0.15], ["pickup", 0.15]],
	"well_off": [["suv", 0.4], ["sedan", 0.3], ["luxury", 0.2], ["sports", 0.1]],
	"wealthy": [["luxury", 0.5], ["suv", 0.25], ["sports", 0.25]],
}
const CAR_COLORS := ["#1d1f22", "#f2f2ef", "#8a8f94", "#5d6166", "#7a1f1f", "#1f3a5f", "#2f4a32", "#c9c3b4", "#3b2d24", "#b8412d", "#4f7cac"]
## Monthly housing cost per person by home typology.
const RENT := {"house": 950.0, "downtown_commercial": 1250.0, "office_lab": 1650.0,
	"residence_highrise": 780.0, "residence_historic": 820.0}


static func build_all(population: Array, buildings: Array, places: Dictionary) -> void:
	var by_last := {}
	for rec in population:
		by_last.get_or_add(str(rec.last), []).append(rec)
	for rec in population:
		rec.life = build(rec, buildings, places)
	_link_family(population, by_last)


static func build(rec: Dictionary, buildings: Array, places: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([rec.npc_id, "life"])
	var fin := _finances(rec, buildings, rng)
	var car := _car(rec, fin, rng)
	var home_i: int = int(rec.get("home_index", -1))
	var home_door := _door(buildings[home_i]) if home_i >= 0 else Vector3.ZERO
	var work_i: int = int(rec.get("work_index", -1))
	var commute_d := home_door.distance_to(_door(buildings[work_i])) if work_i >= 0 else 400.0
	var commute := "walk"
	if not car.is_empty() and (commute_d > 250.0 or rng.randf() < 0.5):
		commute = "car"
	elif commute_d > 450.0:
		commute = "bus" if rng.randf() < 0.6 else "bike"
	elif commute_d > 250.0 and rng.randf() < 0.35:
		commute = "bike"
	var t: Dictionary = rec.traits
	var interests: Array = rec.get("interests", [])
	var cuisine: String = CUISINES[rng.randi() % CUISINES.size()]
	var prefs := {
		"cuisine": cuisine,
		"cafe": _nearest_of(places.get("cafe", []), buildings, home_door, rng, 4),
		"food": _nearest_kind(places.get("food_by_kind", {}).get(cuisine, places.get("food", [])), buildings, home_door, rng),
		"food2": _nearest_of(places.get("food", []), buildings, home_door, rng, 8),
		"bar": _nearest_of(places.get("bar", []), buildings, home_door, rng, 5),
		"shop": _nearest_of(places.get("shop", []), buildings, home_door, rng, 10),
		"grocery": _nearest_of(places.get("grocery", []), buildings, home_door, rng, 2),
		"park": rng.randi() % maxi(1, CityParks.PARKS.size()),
		"gym": float(rec.get("muscle", 0.3)) > 0.4 or "basketball" in interests or "running" in interests or "fitness" in interests or rng.randf() < 0.18,
		"chronotype": "night_owl" if (rec.age < 30 and t.get("wild", 0.5) > 0.5) else ("early_bird" if rec.age > 55 or t.get("ambitious", 0.5) > 0.75 else "regular"),
		"music": MUSIC[rng.randi() % MUSIC.size()],
		"hobby": interests[0] if not interests.is_empty() else "people-watching",
		"sweet_tooth": rng.randf() < 0.3,
		"homebody": float(t.get("outgoing", 0.5)) < 0.3,
		"cinema_fan": rng.randf() < 0.25 or "movies" in interests,
	}
	prefs.park = _closest_park(home_door) if rng.randf() < 0.7 else prefs.park
	return {"finances": fin, "car": car, "commute": commute, "prefs": prefs, "family": []}


static func _finances(rec: Dictionary, buildings: Array, rng: RandomNumberGenerator) -> Dictionary:
	var income := 0.0
	var debt := 0.0
	match str(rec.role):
		"worker":
			var days := 0
			for d in rec.work_days: days += 1 if d else 0
			income = float(rec.wage_per_hour) * float(rec.get("_shift_len", 8.0)) * days * 50.0
		"student":
			income = rng.randf_range(2000.0, 9000.0)        # part-time work, family help
			debt = rng.randf_range(0.0, 1.0) * 6500.0 * clampf(float(rec.age) - 17.0, 1.0, 5.0)
		"retired":
			income = rng.randf_range(18000.0, 62000.0)      # pension and social security
		_:
			income = rng.randf_range(0.0, 8000.0)
	var age := float(rec.age)
	var ambitious := float(rec.traits.get("ambitious", 0.5))
	var savings := maxf(0.0, income * clampf((age - 20.0) / 40.0, 0.02, 1.5) * rng.randf_range(0.05, 0.5) * (0.6 + ambitious))
	if str(rec.role) == "retired":
		savings += rng.randf_range(20000.0, 260000.0)
	if str(rec.role) == "worker" and age < 40 and rng.randf() < 0.45:
		debt += rng.randf_range(4000.0, 38000.0)    # student loans, car loans
	var home_i: int = int(rec.get("home_index", -1))
	var typ: String = str(buildings[home_i].typology) if home_i >= 0 else "house"
	var rent: float = RENT.get(typ, 950.0) * rng.randf_range(0.85, 1.2)
	if str(rec.role) == "retired" and rng.randf() < 0.7:
		rent = rng.randf_range(250.0, 600.0)    # mortgage paid off: taxes and upkeep
	var bracket := "getting_by"
	if income < 18000.0: bracket = "struggling"
	elif income < 40000.0: bracket = "getting_by"
	elif income < 75000.0: bracket = "comfortable"
	elif income < 140000.0: bracket = "well_off"
	else: bracket = "wealthy"
	if str(rec.role) == "student":
		bracket = "struggling" if income < 4000.0 else "getting_by"
	if str(rec.role) == "retired" and savings > 150000.0:
		bracket = "comfortable"
	var cushion := savings - debt * 0.25 - rent * 3.0
	var mood := "secure" if cushion > income * 0.3 else ("tight" if cushion > 0.0 else "worried")
	return {"income_year": snappedf(income, 10.0), "savings": snappedf(savings, 10.0), "debt": snappedf(debt, 10.0),
		"rent_month": snappedf(rent, 5.0), "bracket": bracket, "money_mood": mood}


static func _car(rec: Dictionary, fin: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var p := 0.78
	match str(rec.role):
		"student": p = 0.18
		"retired": p = 0.85
		"unemployed": p = 0.4
	if fin.bracket == "struggling": p *= 0.6
	if rng.randf() >= p:
		return {}
	var table: Array = CAR_CLASSES[fin.bracket]
	var r := rng.randf()
	var cls: String = table[0][0]
	for row in table:
		r -= float(row[1])
		if r <= 0.0:
			cls = row[0]
			break
	var letters := "ABCDEFGHJKLMNPRSTVWXYZ"
	var plate := "%s%s%s-%04d" % [letters[rng.randi() % letters.length()], letters[rng.randi() % letters.length()], letters[rng.randi() % letters.length()], rng.randi() % 10000]
	return {"class": cls, "color": CAR_COLORS[rng.randi() % CAR_COLORS.size()], "year": 2026 - int(absf(rng.randfn(0.0, 6.0))), "plate": plate}


## Parents/children (same last name, same home, 18+ years apart) and siblings
## (same last name, close in age, living elsewhere in town).
static func _link_family(population: Array, by_last: Dictionary) -> void:
	for rec in population:
		var fam: Array = rec.life.family
		var partner: int = int(rec.social.get("partner", -1))
		if partner >= 0:
			fam.append({"id": partner, "relation": str(rec.social.get("partner_kind", "partner"))})
	for last in by_last:
		var list: Array = by_last[last]
		if list.size() < 2 or list.size() > 40:
			continue   # very common names: strangers, not family
		for a in list:
			for b in list:
				if a == b: continue
				var rel := ""
				var same_home: bool = a.home == b.home
				var gap: int = int(b.age) - int(a.age)
				if same_home and gap >= 18: rel = "parent"
				elif same_home and gap <= -18: rel = "child"
				elif not same_home and absi(gap) <= 10 and hash([mini(a.id, b.id), maxi(a.id, b.id), "sib"]) % 7 == 0:
					rel = "sibling"
				if rel != "" and a.life.family.size() < 6 and not a.life.family.any(func(f): return f.id == b.id):
					a.life.family.append({"id": b.id, "relation": rel})


static func _door(b: Dictionary) -> Vector3:
	return Vector3(b.door[0], b.door[1], b.door[2])


## One of the n nearest buildings in list to p (a favourite near home).
static var _near_cache := {}


static func _nearest_of(list: Array, buildings: Array, p: Vector3, rng: RandomNumberGenerator, n: int) -> int:
	if list.is_empty():
		return -1
	var key := hash([list.size(), list[0], list[list.size() - 1], p])
	var best: PackedInt32Array = _near_cache.get(key, PackedInt32Array())
	if best.is_empty():
		var scored: Array = []
		for bi in list:
			scored.append(Vector2(_door(buildings[bi]).distance_squared_to(p), bi))
		scored.sort_custom(func(a, b): return a.x < b.x)
		for k in mini(10, scored.size()):
			best.append(int(scored[k].y))
		_near_cache[key] = best
	return best[rng.randi() % mini(n, best.size())]


static func _nearest_kind(list: Array, buildings: Array, p: Vector3, rng: RandomNumberGenerator) -> int:
	return _nearest_of(list, buildings, p, rng, 3)


static func _closest_park(p: Vector3) -> int:
	var best := 0
	var bd := INF
	for k in CityParks.PARKS.size():
		var c: Vector3 = CityParks.PARKS[k].center
		var d := c.distance_squared_to(p)
		if d < bd:
			bd = d
			best = k
	return best


static func bracket_label(b: String) -> String:
	return {"struggling": "Struggling", "getting_by": "Getting by", "comfortable": "Comfortable",
		"well_off": "Well off", "wealthy": "Wealthy"}.get(b, b)
