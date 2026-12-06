## Where every one of the 4,000 NPCs is, all the time, from their schedules.
## Cheap enough to update everyone a few times a second; bodies only exist for
## the nearest few (see NpcStreamer).
##
## Travel: NPCs walk at their own speed between front doors. For trips longer
## than RIDE_DISTANCE they walk the first and last WALK_EDGE meters and ride
## (bus, car, bike) in between (time-compressed, at most MAX_RIDE_SECONDS), during which they are off the street and never
## streamed in.
##
## Routes follow the pedestrian network (NpcWalkways): out of the front door,
## along sidewalks and paths, over the street at crossings, in at the other
## front door. Routing is lazy: trips that start and end far from the player
## (more than ROUTE_RADIUS) keep a straight line until they come into range, so
## the morning rush never routes 4,000 people in one frame. People out for a
## stroll walk a loop along the sidewalks near their door (STROLLING).
class_name NpcSimulation
extends RefCounted

enum { AT_PLACE, WALKING, RIDING, GONE, STROLLING }

const RIDE_DISTANCE := 100.0   # path meters; shorter trips are walked the whole way
const WALK_EDGE := 30.0         # longer trips walk this far at each end
const ROUTE_RADIUS := 300.0     # trips within this of the focus follow the walkways
const STROLL_LENGTH := 60.0     # meters out before turning back
const STROLL_PACE := 0.7        # strolling speed vs walking speed
const RIDE_SPEED := 9.0
## Walking far from the player (out of sight) is compressed so trips fit the
## schedule; within ROUTE_RADIUS people walk at their real pace.
const FAR_SPEEDUP := 6.0
const SEEN_RADIUS := 150.0      # beyond the streamer's unload radius (140 m)
const MAX_RIDE_SECONDS := 10.0   # real seconds; one game hour is 60 s, so trips fit the schedule

var population: Array
var buildings: Array
## Optional: func(x: float, z: float, fallback_y: float) -> float, e.g. a terrain raycast.
var ground_height: Callable

var pos := PackedVector3Array()
var heading := PackedFloat32Array()
var state := PackedByteArray()
var _from := PackedVector3Array()
var _dest := PackedVector3Array()
var _depart := PackedFloat64Array()
var _key := PackedInt64Array()
var _block := PackedInt32Array()
var _last_t := -1.0
## Pedestrian network; null or not ok -> straight lines.
var walkways: NpcWalkways
## Where the player is (set by NpcStreamer). Without it every trip is routed.
var focus := Vector3.ZERO
var has_focus := false
var _path: Array = []                 # per NPC PackedVector3Array
var _cum: Array = []                  # per NPC PackedFloat32Array
var _plen := PackedFloat32Array()
var _bld := PackedInt32Array()        # building of the current block
var _pfrom := PackedInt32Array()      # building the trip left from (-1 = from the street)
var _pending := PackedByteArray()     # 1 = straight-line placeholder, route when in range
var _stroll: Array = []               # per NPC PackedVector3Array loop, or null
var _scum: Array = []
var _skey := PackedInt64Array()
var routes_built := 0
const ROUTE_BUDGET := 60        # routes per update_all pass (about 0.3 ms each)
const ROUTE_USEC := 12000       # and at most this long routing in one pass
var _want: Array = []
var _status := {}   # index -> "hurt" | "killed" | "away" (removed from the street)
## Optional: func(i: int, day: int) -> Array, a schedule for that day (CityLife
## routines vary every day). Without it, rec.day_work / rec.day_off repeat.
var schedule_provider: Callable
## Optional: func(day: int) -> void, called once per update_all pass (prebuilds tomorrow).
var tick_hook: Callable
var _spot := PackedByteArray()        # 1 = the current block has an exact outdoor spot


func _init(p_population: Array, p_buildings: Array) -> void:
	population = p_population
	buildings = p_buildings
	var n := population.size()
	for arr in [pos, _from, _dest]:
		arr.resize(n)
	heading.resize(n)
	state.resize(n)
	_depart.resize(n)
	_key.resize(n)
	_key.fill(-1)
	_block.resize(n)
	_resize_paths(n)
	if ResourceLoader.exists(NpcWalkways.PATH) or FileAccess.file_exists(NpcWalkways.PATH):
		walkways = NpcWalkways.shared()


func _resize_paths(n: int) -> void:
	var old := _path.size()
	_path.resize(n)
	_cum.resize(n)
	_stroll.resize(n)
	_scum.resize(n)
	_plen.resize(n)
	_bld.resize(n)
	_pfrom.resize(n)
	_pending.resize(n)
	_skey.resize(n)
	_spot.resize(n)
	for i in range(old, n):
		_path[i] = PackedVector3Array()
		_cum[i] = PackedFloat32Array()
		_bld[i] = -1
		_pfrom[i] = -1
		_skey[i] = -1


func resize_for_new_npcs() -> void:
	var n := population.size()
	var old := pos.size()
	for arr in [pos, _from, _dest]:
		arr.resize(n)
	heading.resize(n)
	state.resize(n)
	_depart.resize(n)
	_key.resize(n)
	_block.resize(n)
	for i in range(old, n):
		_key[i] = -1
	_resize_paths(n)


## Game time in hours since Day 1 00:00 (GameClock.total_minutes / 60).
func update_all(t: float) -> void:
	var snap := _last_t < 0.0 or absf(t - _last_t) > 0.75
	if tick_hook.is_valid():
		tick_hook.call(int(floorf(t / 24.0)))
	_want.clear()
	for i in population.size():
		update_one(i, t, snap, false)
	_last_t = t
	if _want.is_empty():
		return
	# Route the nearest first, a budget per pass; the rest wait for the next one.
	if has_focus and _want.size() > ROUTE_BUDGET:
		var scored: Array = []
		for i in _want:
			scored.append(Vector2(focus.distance_squared_to(pos[i]), i))
		scored.sort_custom(func(a, b): return a.x < b.x)
		_want.clear()
		for k in ROUTE_BUDGET:
			_want.append(int(scored[k].y))
	var t0 := Time.get_ticks_usec()
	var n := 0
	for i in _want:
		update_one(i, t, false, true)
		n += 1
		if n >= ROUTE_BUDGET or Time.get_ticks_usec() - t0 > ROUTE_USEC:
			break   # the rest keep walking straight placeholders until a later pass


func update_one(i: int, t: float, snap := false, can_route := true) -> void:
	if _status.has(i):
		state[i] = GONE
		return
	var rec: Dictionary = population[i]
	var day := int(floorf(t / 24.0))
	var h := t - day * 24.0
	var sched: Array = schedule_of(i, day)
	var bi := sched.size() - 1
	while bi > 0 and sched[bi][0] > h:
		bi -= 1
	var key := day * 64 + bi
	var speed := float(rec.walk_speed)
	if key != _key[i]:
		var first := _key[i] == -1
		var was_home := state[i] == AT_PLACE or state[i] == STROLLING
		_key[i] = key
		_block[i] = bi
		var dest := place_point(i, sched[bi])
		var nb: int = sched[bi][2]
		_spot[i] = 1 if sched[bi].size() > 3 else 0
		if first or snap:
			pos[i] = dest
			_from[i] = dest
			_dest[i] = dest
			_depart[i] = t - 1000.0
			_set_path(i, PackedVector3Array([dest]))
			_pending[i] = 0
		else:
			_from[i] = pos[i]
			_dest[i] = dest
			_depart[i] = day * 24.0 + float(sched[bi][0])
			_pfrom[i] = _bld[i] if was_home else -1
			_plen[i] = pos[i].distance_to(dest)   # straight placeholder until routed
			_pending[i] = 1
		_bld[i] = nb
	if _pending[i] == 1 and _in_range(i):
		if can_route:
			_pending[i] = 0
			_set_path(i, _route(i))
		else:
			_want.append(i)
	if has_focus and focus.distance_squared_to(pos[i]) > SEEN_RADIUS * SEEN_RADIUS:
		speed *= FAR_SPEEDUP   # nobody sees them: get there in time for their next block
	var plen := _plen[i]
	var travelled := maxf(0.0, (t - _depart[i]) * NpcConfig.REAL_SECONDS_PER_GAME_HOUR) * speed
	var total := _travel_equivalent(plen, speed) * speed
	if plen < 0.05 or travelled >= total:
		if sched[bi][1] == "away":
			pos[i] = _dest[i]
			state[i] = GONE
			return
		if sched[bi][1] == "stroll" and _stroll_at(i, key, t - _depart[i] - total / speed / NpcConfig.REAL_SECONDS_PER_GAME_HOUR, speed):
			return
		pos[i] = _dest[i]
		state[i] = AT_PLACE
		return
	var along := _distance_along(plen, travelled, speed)
	state[i] = RIDING if along.y > 0.5 else WALKING
	var d: Vector3
	if _pending[i] == 1:
		d = _dest[i] - _from[i]
		pos[i] = _from[i].lerp(_dest[i], along.x / plen)
	else:
		var smp := NpcWalkways.sample(_path[i], _cum[i], along.x)
		pos[i] = smp[0]
		d = smp[1]
	if d.x * d.x + d.z * d.z > 1e-6:
		heading[i] = atan2(-d.x, -d.z)


func _set_path(i: int, p: PackedVector3Array) -> void:
	_path[i] = p
	var c := NpcWalkways.cumulative(p)
	_cum[i] = c
	_plen[i] = c[c.size() - 1] if c.size() > 0 else 0.0


func _in_range(i: int) -> bool:
	if not has_focus:
		return true
	var r2 := ROUTE_RADIUS * ROUTE_RADIUS
	return focus.distance_squared_to(_from[i]) < r2 or focus.distance_squared_to(_dest[i]) < r2 \
		or focus.distance_squared_to(pos[i]) < r2


## Door to door over the walkways: start spot, (own front door), network, front
## door of the destination, the spot inside.
func _route(i: int) -> PackedVector3Array:
	var start := _from[i]
	var dest := _dest[i]
	var straight := PackedVector3Array([start, dest])
	if walkways == null or not walkways.ok:
		return straight
	var out := PackedVector3Array([start])
	var a := -1
	var fb := _pfrom[i]
	if fb >= 0:
		out.append(_door(buildings[fb]))
		a = walkways.node_for_building(str(buildings[fb].id))
	if a < 0:
		a = walkways.closest_node(start)
	var tb := _bld[i]
	var outdoor := _spot[i] == 1
	var b := -1
	if outdoor:
		b = walkways.closest_node(dest)
	elif tb >= 0:
		b = walkways.node_for_building(str(buildings[tb].id))
	if b < 0:
		return straight
	var mid := walkways.route_nodes(a, b)
	if mid.is_empty():
		return straight
	routes_built += 1
	out.append_array(mid)
	if outdoor:
		out.append(dest)
		return out
	var door := _door(buildings[tb])
	out.append(door)
	if dest.distance_squared_to(door) > 0.01:
		out.append(dest)
	return out


## Walks the stroll loop. hours_since = game hours since arriving at the door.
func _stroll_at(i: int, key: int, hours_since: float, speed: float) -> bool:
	if walkways == null or not walkways.ok or not _in_range(i):
		return false
	if _skey[i] != key:
		_skey[i] = key
		var b := _bld[i]
		var n0 := walkways.node_for_building(str(buildings[b].id)) if b >= 0 else -1
		var loop := walkways.stroll_path(n0, STROLL_LENGTH, hash([i, key]))
		if loop.size() > 1:
			loop.insert(0, _dest[i])
		_stroll[i] = loop
		_scum[i] = NpcWalkways.cumulative(loop)
	var loop: PackedVector3Array = _stroll[i]
	if loop.size() < 2:
		return false
	var cum: PackedFloat32Array = _scum[i]
	var L := cum[cum.size() - 1]
	var s := fposmod(maxf(0.0, hours_since) * NpcConfig.REAL_SECONDS_PER_GAME_HOUR * speed * STROLL_PACE, 2.0 * L)
	var back := s > L
	if back:
		s = 2.0 * L - s
	var smp := NpcWalkways.sample(loop, cum, s)
	pos[i] = smp[0]
	var d: Vector3 = smp[1] * (-1.0 if back else 1.0)
	if d.x * d.x + d.z * d.z > 1e-6:
		heading[i] = atan2(-d.x, -d.z)
	state[i] = STROLLING
	return true


static func _door(b: Dictionary) -> Vector3:
	return Vector3(b.door[0], b.door[1], b.door[2])


## Total trip time expressed as seconds of walking at `speed`.
func _travel_equivalent(dist: float, speed: float) -> float:
	if dist <= RIDE_DISTANCE:
		return dist / speed
	return (2.0 * WALK_EDGE) / speed + (dist - 2.0 * WALK_EDGE) / _ride_speed(dist)


static func _ride_speed(dist: float) -> float:
	return maxf(RIDE_SPEED, (dist - 2.0 * WALK_EDGE) / MAX_RIDE_SECONDS)


## x = meters along the line, y = 1 while riding.
func _distance_along(dist: float, walked_equiv: float, speed: float) -> Vector2:
	var secs := walked_equiv / speed
	if dist <= RIDE_DISTANCE:
		return Vector2(minf(secs * speed, dist), 0.0)
	var t1 := WALK_EDGE / speed
	var rs := _ride_speed(dist)
	var t2 := t1 + (dist - 2.0 * WALK_EDGE) / rs
	if secs < t1:
		return Vector2(secs * speed, 0.0)
	if secs < t2:
		return Vector2(WALK_EDGE + (secs - t1) * rs, 1.0)
	return Vector2(minf(dist, dist - WALK_EDGE + (secs - t2) * speed), 0.0)


## The spot an NPC goes to for a schedule block: inside the building on the
## ground floor, or outside near the door for a stroll. Stable per NPC.
func place_point(i: int, block: Array) -> Vector3:
	if block.size() > 3 and block[3] is Vector3:
		return block[3]
	var b: Dictionary = buildings[block[2]]
	var hsh := hash([i, block[2], block[1]])
	var u := float(hsh & 0xffff) / 65535.0 - 0.5
	var v := float((hsh >> 16) & 0xffff) / 65535.0 - 0.5
	var door := Vector3(b.door[0], b.door[1], b.door[2])
	if block[1] == "stroll":
		if walkways != null and walkways.ok:
			return door   # the loop along the sidewalks starts and ends here
		var ang := u * TAU
		return door + Vector3(cos(ang), 0, sin(ang)) * (3.0 + 6.0 * (v + 0.5))
	# Building local -> world, same convention as buildings.json:
	# world = R_y(rotY) * local + origin, local +x along the frontage, +z inward.
	var rot: float = b.rot_y
	var c := cos(rot)
	var s := sin(rot)
	var lx: float = b.size[0] * (0.5 + u * 0.6)
	var lz: float = b.size[1] * (0.5 + v * 0.6)
	return Vector3(b.origin[0] + c * lx + s * lz, door.y, b.origin[2] - s * lx + c * lz)


## Today's schedule for NPC i (day = floor(game hours / 24)).
func schedule_of(i: int, day: int) -> Array:
	if schedule_provider.is_valid():
		return schedule_provider.call(i, day)
	var rec: Dictionary = population[i]
	return rec.day_work if rec.work_days[day % 7] else rec.day_off


## The current schedule block of NPC i: [hour, activity, building_index(, spot)].
func block_of(i: int) -> Array:
	if _key[i] < 0: return []
	var sched: Array = schedule_of(i, int(_key[i] / 64))
	return sched[mini(_block[i], sched.size() - 1)]


func activity_of(i: int) -> String:
	var rec: Dictionary = population[i]
	if _key[i] < 0: return ""
	var day := int(_key[i] / 64)
	var sched: Array = schedule_of(i, day)
	if state[i] == WALKING or state[i] == RIDING:
		return "commuting"
	return sched[mini(_block[i], sched.size() - 1)][1]


func place_of(i: int) -> String:
	var rec: Dictionary = population[i]
	if _key[i] < 0: return ""
	var day := int(_key[i] / 64)
	var sched: Array = schedule_of(i, day)
	return buildings[sched[mini(_block[i], sched.size() - 1)][2]].id


## The schedule changed mid-day (an appointment, a new job): walk to the new
## block from where they are instead of teleporting.
func refresh(i: int) -> void:
	if i >= 0 and i < _key.size() and _key[i] >= 0:
		_key[i] = -2


func set_status(i: int, status: String) -> void:
	if status == "" or status == "ok":
		_status.erase(i)
		_key[i] = -1
	else:
		_status[i] = status


func status_of(i: int) -> String:
	return _status.get(i, "ok")


func is_visible_candidate(i: int) -> bool:
	return state[i] != RIDING and state[i] != GONE
