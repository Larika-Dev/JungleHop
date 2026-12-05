## Random things that happen around town: a busker on Hamilton St with a small
## crowd, a food truck at the Quarry, a student rally on the North Quad, a
## Friday concert at the Grove Amphitheatre, a fire alarm that empties a
## building onto the sidewalk, a weekend run club. Each event recruits real
## NPCs who were free and nearby, so their routines bend around it.
##
## Rolled once per game hour from the city seed and the hour, so a day plays out
## the same way after loading a save.
class_name CityEvents
extends RefCounted

const KINDS := {
	"busker": {"name": "Street musician", "verb": "watching a street musician", "hours": [11, 21], "len": [1.0, 2.0], "crowd": [4, 9], "chance": 0.22,
		"spots": [Vector3(-60, 0.1, 9.5), Vector3(-185, 0.1, 9.5), Vector3(95, 0.1, 9.5), Vector3(52, -8.6, 590)], "radius": 3.5},
	"food_truck": {"name": "Food truck", "verb": "at the food truck", "hours": [11, 14], "len": [2.0, 3.0], "crowd": [6, 12], "chance": 0.35, "weekdays": true,
		"spots": [Vector3(60, -8.6, 600), Vector3(-700, -10.1, -55), Vector3(10, 0.1, -118)], "radius": 5.0},
	"rally": {"name": "Student rally", "verb": "at a student rally", "hours": [12, 15], "len": [1.0, 1.5], "crowd": [10, 22], "chance": 0.06, "students": true, "term": true,
		"spots": [Vector3(190, -2.1, 120), Vector3(190, -6.2, 450)], "radius": 7.0},
	"concert": {"name": "Concert at the Grove", "verb": "at a concert at the Grove", "hours": [19, 19], "len": [2.5, 2.5], "crowd": [25, 45], "chance": 1.0, "fridays": true,
		"spots": [Vector3(478, -6.0, 292)], "radius": 9.0},
	"fire_alarm": {"name": "Fire alarm", "verb": "waiting out a fire alarm", "hours": [9, 20], "len": [0.4, 0.6], "crowd": [0, 0], "chance": 0.04, "evacuate": true,
		"spots": [], "radius": 6.0},
	"run_club": {"name": "Run club", "verb": "out with the run club", "hours": [8, 8], "len": [1.0, 1.0], "crowd": [8, 14], "chance": 0.8, "saturdays": true,
		"spots": [Vector3(-150, -3.2, -112), Vector3(190, -2.1, 40)], "radius": 4.0},
}

var owner: Node
var active: Array = []      # events running or about to
var history: Array = []     # recent finished events (for the phone / missions)
var _rolled_hour := -1
var _by_npc := {}           # index -> Array of events


func _init(p_owner: Node) -> void:
	owner = p_owner


func tick(t: float) -> void:
	var hour := int(floor(t))
	if hour != _rolled_hour and owner.get("routines") != null:
		var first := _rolled_hour < 0
		_rolled_hour = hour
		_roll(hour + 1)    # plan an hour ahead so people can get there
		if first:
			_roll(hour)
	for e in active.duplicate():
		if not e.get("started", false) and t >= float(e.start):
			e.started = true
			owner.world_event_started.emit(e)
		if t >= float(e.end):
			active.erase(e)
			history.push_front(e)
			if history.size() > 30: history.resize(30)
			_unindex(e)
			owner.world_event_ended.emit(e)


func _roll(hour: int) -> void:
	var day := int(hour / 24)
	var h := hour % 24
	var info := CityCalendar.describe(day + 1)
	var bad: bool = owner.weather.is_bad(float(hour))
	for kind in KINDS:
		var k: Dictionary = KINDS[kind]
		if h < int(k.hours[0]) or h > int(k.hours[1]):
			continue
		if k.get("weekdays", false) and info.weekend: continue
		if k.get("fridays", false) and (info.weekday != 4 or info.month in [12, 1, 2, 6, 7]): continue
		if k.get("saturdays", false) and info.weekday != 5: continue
		if k.get("term", false) and info.term != "classes": continue
		if bad and kind != "fire_alarm": continue
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([1795, kind, hour])
		if rng.randf() >= float(k.chance):
			continue
		if active.any(func(e): return e.kind == kind):
			continue
		_start(kind, k, hour, rng)


func _start(kind: String, k: Dictionary, hour: int, rng: RandomNumberGenerator) -> void:
	var routines: NpcRoutines = owner.routines
	var npcs := owner.get_node_or_null("/root/NPCs")
	if npcs == null or routines == null:
		return
	var start := float(hour) + rng.randf_range(0.0, 0.5)
	var len := rng.randf_range(float(k.len[0]), float(k.len[1]))
	var e := {"id": "%s_%d" % [kind, hour], "kind": kind, "name": k.name, "start": start, "end": start + len,
		"center": Vector3.ZERO, "building": "", "attendees": [], "performer": -1}
	var day := int(start / 24.0)
	if k.get("evacuate", false):
		# Pick a busy building; everyone inside waits on the sidewalk out front.
		var cands: Array = routines.places.shop + routines.places.food + routines.places.academic
		if cands.is_empty(): return
		var bi: int = cands[rng.randi() % cands.size()]
		var b: Dictionary = npcs.buildings[bi]
		e.building = str(b.id)
		var door := CityPlaces.door(b)
		var rot: float = b.rot_y
		e.center = door + Vector3(-sin(rot), 0, -cos(rot)) * 6.0   # out front, away from the facade
		for i in npcs.population.size():
			var sched := routines.schedule(i, day)
			var blk := _block_at(sched, fmod(start, 24.0))
			if not blk.is_empty() and int(blk[2]) == bi and blk.size() <= 3 and str(blk[1]) != "home":
				e.attendees.append(i)
				if e.attendees.size() >= 40: break
	else:
		var spots: Array = k.spots
		e.center = spots[rng.randi() % spots.size()]
		var want := rng.randi_range(int(k.crowd[0]), int(k.crowd[1]))
		var students: bool = k.get("students", false)
		var offset: int = rng.randi() % npcs.population.size()
		var n: int = npcs.population.size()
		for s in n:
			var i: int = (offset + s * 7919) % n
			var rec: Dictionary = npcs.population[i]
			if students and rec.role != "student": continue
			var hi := routines.home_of(rec)
			if hi < 0: continue
			var dist := CityPlaces.door(npcs.buildings[hi]).distance_to(e.center)
			if dist > (900.0 if kind == "concert" else 450.0): continue
			var blk := _block_at(routines.schedule(i, day), fmod(start, 24.0))
			if blk.is_empty() or not (str(blk[1]) in ["home", "stroll", "park"]): continue
			if rng.randf() > 0.25 + float(rec.traits.get("outgoing", 0.5)) * 0.5: continue
			e.attendees.append(i)
			if e.attendees.size() >= want: break
		if kind == "busker" and not e.attendees.is_empty():
			e.performer = e.attendees[0]
	active.append(e)
	_index(e)
	for i in e.attendees:
		routines.invalidate(i)
		npcs.sim.refresh(i)


static func _block_at(sched: Array, h: float) -> Array:
	var out: Array = []
	for b in sched:
		if float(b[0]) <= h:
			out = b
	return out


func _index(e: Dictionary) -> void:
	for i in e.attendees:
		_by_npc.get_or_add(int(i), []).append(e)


func _unindex(e: Dictionary) -> void:
	for i in e.attendees:
		var l: Array = _by_npc.get(int(i), [])
		l.erase(e)
		if l.is_empty(): _by_npc.erase(int(i))


## Rows for NpcRoutines: [day, start, end, activity, building_index, spot].
func rows_for(i: int, day: int) -> Array:
	var out: Array = []
	if not _by_npc.has(i):
		return out
	var routines: NpcRoutines = owner.routines
	for e in _by_npc[i]:
		if int(float(e.start) / 24.0) != day:
			continue
		var k: Dictionary = KINDS[e.kind]
		var spot := spot_for(e, i)
		var bi: int = routines.places.by_id.get(str(e.building), routines.home_of(routines.population[i]))
		var act := "event_" + str(e.kind)
		var s := fmod(float(e.start), 24.0)
		if not k.get("evacuate", false):
			s -= 0.25 if e.kind != "concert" else 0.5   # time to get there
		out.append([day, maxf(0.0, s), minf(24.0, fmod(float(e.start), 24.0) + float(e.end) - float(e.start)), act, bi, spot])
	return out


## Where attendee i stands: a ring around the center, facing in; the performer in the middle.
func spot_for(e: Dictionary, i: int) -> Vector3:
	var c: Vector3 = e.center
	if i == int(e.performer):
		return c
	var k: Dictionary = KINDS[e.kind]
	var h := hash([e.id, i])
	var a := float(h & 0xffff) / 65535.0 * TAU
	var r := float(k.radius) * (0.7 + float((h >> 16) & 0xff) / 255.0 * 0.6)
	if e.kind == "concert":
		# Rows on the terraces facing the stage, to the south.
		a = PI * (0.15 + 0.7 * float(h & 0xffff) / 65535.0)
	return c + Vector3(cos(a) * r, 0, sin(a) * r)


func event_of(i: int) -> Dictionary:
	for e in _by_npc.get(i, []):
		return e
	return {}


func events_near(p: Vector3, radius: float) -> Array:
	return active.filter(func(e): return (e.center as Vector3).distance_to(p) < radius)


func save_data() -> Dictionary:
	var out: Array = []
	for e in active:
		var c: Vector3 = e.center
		out.append({"id": e.id, "kind": e.kind, "name": e.name, "start": e.start, "end": e.end, "center": [c.x, c.y, c.z],
			"building": e.building, "attendees": e.attendees, "performer": e.performer})
	return {"active": out, "rolled": _rolled_hour}


func load_data(d: Dictionary) -> void:
	active.clear()
	_by_npc.clear()
	for r in d.get("active", []):
		var e: Dictionary = r.duplicate(true)
		e.center = Vector3(r.center[0], r.center[1], r.center[2])
		e.attendees = (r.attendees as Array).map(func(x): return int(x))
		e.performer = int(r.get("performer", -1))
		active.append(e)
		_index(e)
	_rolled_hour = int(d.get("rolled", -1))
	if owner.get("routines") != null:
		owner.routines.invalidate()
