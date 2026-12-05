## NPC traffic around the player. The number of cars follows how many NPCs are
## driving somewhere right now (rush hour, quiet nights), and every car belongs
## to a real NPC who owns one: their car class, colour and plate. When the
## driver's trip ends the car pulls over and parks. City buses run on the main
## roads in the day. Cars stop at red lights and stop signs, keep their
## distance, and give way to the player, people and other vehicles in the road.
##
##   Traffic: the node (CityLife.world_layer.traffic)
##   traffic.cars_near(pos, r) -> Array[TrafficCar]
##   traffic.nearest_lane(pos) -> {edge, d, distance, limit_mps, heading, road, road_name, direction}
##   traffic.signal_at(pos, dir) -> "green" | "yellow" | "red" | "none"
class_name Traffic
extends Node3D

signal car_hit(car: TrafficCar, driver_npc_id: String, impulse: Vector3)

const SPAWN_MIN := 70.0
const SPAWN_MAX := 190.0
const DESPAWN := 240.0
const RIDERS_PER_CAR := 14.0

var graph: LaneGraph
var cars: Array[TrafficCar] = []
var max_cars := 26
var enabled := true
var _spawn_t := 0.0
var _clock_s := 0.0
var _claimed := {}     # driver index -> car
var _rng := RandomNumberGenerator.new()
var _bad_weather := false


func _ready() -> void:
	graph = LaneGraph.shared()
	_rng.seed = 1795
	_apply_quality()
	var s := get_node_or_null("/root/Settings")
	if s and s.has_signal("settings_changed"):
		s.settings_changed.connect(_apply_quality)


func _apply_quality() -> void:
	var s := get_node_or_null("/root/Settings")
	var q: int = int(s.quality) if s and "quality" in s else 2
	max_cars = [10, 18, 26, 36][clampi(q, 0, 3)]


func _focus() -> Vector3:
	var gs := get_node_or_null("/root/GameState")
	var p: Node3D = gs.get_player() if gs else null
	if p:
		return p.global_position
	var cam := get_viewport().get_camera_3d()
	return cam.global_position if cam else Vector3.ZERO


func _process(delta: float) -> void:
	if graph == null or not graph.ok or not enabled:
		return
	_clock_s += delta
	var focus := _focus()
	_spawn_t -= delta
	if _spawn_t <= 0.0:
		_spawn_t = 0.5
		_manage(focus)
	_drive_all(delta, focus)


## Target car count: NPCs on the road in cars right now, scaled to the streets
## around the player.
func target_count() -> int:
	var npcs := get_node_or_null("/root/NPCs")
	var riders := 0
	if npcs and npcs.sim:
		var sim: NpcSimulation = npcs.sim
		var cl := get_node_or_null("/root/CityLife")
		for i in range(0, sim.population.size(), 4):
			if _driving(sim, i):
				riders += 4
		_bad_weather = cl != null and cl.weather.is_bad(cl.now_hours())
	var h := fmod(float(get_node("/root/GameClock").total_minutes) / 60.0, 24.0) if has_node("/root/GameClock") else 12.0
	var base := 2 if h < 5.5 or h > 23.5 else 5
	return clampi(base + int(riders / RIDERS_PER_CAR), 2, max_cars)


func _manage(focus: Vector3) -> void:
	# Despawn far cars and cars that have been parked a while out of sight.
	for c in cars.duplicate():
		var dist: float = c.global_position.distance_to(focus)
		var gone: bool = dist > DESPAWN or (c.state == TrafficCar.PARKED and c.parked_for > 25.0 and dist > 50.0 and not _in_view(c.global_position))
		if gone:
			_remove(c)
	# Drivers who have arrived: park their cars.
	var npcs := get_node_or_null("/root/NPCs")
	if npcs and npcs.sim:
		for c in cars:
			if c.driver >= 0 and c.state == TrafficCar.DRIVE and npcs.sim.state[c.driver] == NpcSimulation.AT_PLACE:
				c.park()
	var want := target_count()
	var tries := 0
	while cars.size() < want and tries < 3:
		tries += 1
		_spawn(focus)
	var h := fmod(float(get_node("/root/GameClock").total_minutes) / 60.0, 24.0) if has_node("/root/GameClock") else 12.0
	var lights := h < 7.0 or h > 18.5
	var cl := get_node_or_null("/root/CityLife")
	if cl and float(cl.weather_now().cloud) > 0.85 and float(cl.weather_now().rain) > 0.2:
		lights = true
	# Head lamps (real lights) on the nearest four at night; light panels on all.
	var by_d := cars.duplicate()
	by_d.sort_custom(func(a, b): return a.global_position.distance_squared_to(focus) < b.global_position.distance_squared_to(focus))
	for k in by_d.size():
		var c: TrafficCar = by_d[k]
		c.set_lights(lights and c.state != TrafficCar.PARKED)
		c.set_head_lamp(lights and k < 4 and c.state != TrafficCar.PARKED)


func _in_view(p: Vector3) -> bool:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return false
	return cam.is_position_in_frustum(p) and cam.global_position.distance_to(p) < 160.0


func _spawn(focus: Vector3) -> void:
	var near := graph.edges_near(focus, SPAWN_MAX)
	if near.is_empty():
		return
	for attempt in 8:
		var eid: int = near[_rng.randi() % near.size()]
		var e: Dictionary = graph.edges[eid]
		var dd := _rng.randf_range(4.0, maxf(4.5, float(e.len) - graph.stop_back(eid) - 2.0))
		var p := graph.lane_point(eid, dd)
		var dist := p.distance_to(focus)
		if dist < SPAWN_MIN or dist > SPAWN_MAX or _in_view(p):
			continue
		var clear := true
		for c in cars:
			if c.global_position.distance_to(p) < 14.0:
				clear = false
				break
		if not clear:
			continue
		var h := fmod(float(get_node("/root/GameClock").total_minutes) / 60.0, 24.0) if has_node("/root/GameClock") else 12.0
		var bus := int(e.priority) >= 3 and h > 6.0 and h < 22.0 and _rng.randf() < 0.08 and not cars.any(func(c): return c.is_bus)
		var car := _make_car(bus)
		add_child(car)
		car.place_on(eid, dd)
		cars.append(car)
		car.hit_by_player.connect(_on_hit)
		return


func _make_car(bus: bool) -> TrafficCar:
	var car := TrafficCar.new()
	var cls := "bus"
	var col := Color("#142B4E")   # ONSU_NAVY: Cathedral Mount Transit
	if not bus:
		var drv := _pick_driver()
		cls = "sedan"
		col = Color(0.5, 0.5, 0.52)
		if drv >= 0:
			var npcs := get_node("/root/NPCs")
			var rec: Dictionary = npcs.population[drv]
			var car_info: Dictionary = rec.life.car
			cls = str(car_info.get("class", "sedan"))
			col = Color(str(car_info.get("color", "#808080")))
			car.driver = drv
			car.plate = str(car_info.get("plate", ""))
			car.driver_name = NpcPopulation.full_name(rec)
			_claimed[drv] = car
		elif _rng.randf() < 0.15:
			cls = "van"
			col = Color("#F3F0E8")
	car.name = "Car_%s" % (car.plate if car.plate != "" else str(randi() % 100000))
	car.setup(graph, cls, col)
	car.max_speed_factor = _rng.randf_range(0.85, 1.12) if not bus else 0.8
	return car


## A driver for a new car: someone on the road right now who owns a car.
func _pick_driver() -> int:
	var npcs := get_node_or_null("/root/NPCs")
	if npcs == null or npcs.sim == null:
		return -1
	var sim: NpcSimulation = npcs.sim
	var n: int = sim.population.size()
	var start := _rng.randi() % n
	for k in 400:
		var i := (start + k * 7) % n
		if not _claimed.has(i) and _driving(sim, i):
			return i
	return -1


## On a trip long enough to drive, and owns a car (bad weather: anyone with a car).
func _driving(sim: NpcSimulation, i: int) -> bool:
	var st := sim.state[i]
	if st != NpcSimulation.RIDING and st != NpcSimulation.WALKING:
		return false
	if sim._plen[i] < NpcSimulation.RIDE_DISTANCE:
		return false
	var life: Dictionary = sim.population[i].get("life", {})
	return not life.get("car", {}).is_empty() and (str(life.get("commute", "")) == "car" or _bad_weather)


func _remove(c: TrafficCar) -> void:
	cars.erase(c)
	if c.driver >= 0:
		_claimed.erase(c.driver)
	c.queue_free()


func _drive_all(delta: float, focus: Vector3) -> void:
	# Obstacles: the player, loaded NPC bodies, other vehicles (player cars).
	var obstacles: Array = []
	var gs := get_node_or_null("/root/GameState")
	var player: Node3D = gs.get_player() if gs else null
	if player:
		obstacles.append(player.global_position)
	for v in get_tree().get_nodes_in_group("vehicle"):
		if v is Node3D:
			obstacles.append((v as Node3D).global_position)
	for b in get_tree().get_nodes_in_group("npc"):
		if b is Node3D and (b as Node3D).global_position.distance_squared_to(focus) < 150.0 * 150.0:
			obstacles.append((b as Node3D).global_position)
	for c in cars:
		var fwd := -c.global_transform.basis.z
		var pos := c.global_position
		var gap := INF
		for o in cars:
			if o == c:
				continue
			var rel := o.global_position - pos
			var ahead := rel.dot(fwd)
			if ahead <= 0.0 or ahead > 40.0:
				continue
			var lateral := (rel - fwd * ahead).length()
			if lateral < 1.7:
				gap = minf(gap, ahead - (c.length + o.length) * 0.5)
		for p in obstacles:
			var rel2: Vector3 = p - pos
			rel2.y = 0.0
			var ahead2 := rel2.dot(fwd)
			if ahead2 <= 0.0 or ahead2 > 25.0:
				continue
			var lat2 := (rel2 - fwd * ahead2).length()
			if lat2 < c.width * 0.5 + 0.7:
				gap = minf(gap, ahead2 - c.length * 0.5 - 0.5)
		var stop_at := INF
		if c.state == TrafficCar.DRIVE:
			var e: Dictionary = graph.edges[c.edge]
			var left: float = float(e.len) - graph.stop_back(c.edge) - c.d
			if left < 40.0:
				var dir := graph.edge_dir(c.edge, float(e.len))
				var sig := graph.signal_state(int(e.to), dir, _clock_s)
				if sig == "red" or (sig == "yellow" and left > 8.0):
					stop_at = left
				elif graph.must_yield(c.edge) and c.yielded_edge != c.edge:
					if left < 1.5 and c.speed < 0.5:
						c.hold(_rng.randf_range(0.8, 1.6))
					else:
						stop_at = left
		c.drive(delta, gap, stop_at, _clock_s)


func _on_hit(car: TrafficCar, impulse: Vector3) -> void:
	var npc_id := ""
	var npcs := get_node_or_null("/root/NPCs")
	if npcs and car.driver >= 0:
		npc_id = str(npcs.population[car.driver].npc_id)
		var cl := get_node_or_null("/root/CityLife")
		if cl:
			cl.remember(npc_id, "hit_car")
	car_hit.emit(car, npc_id, impulse)


func cars_near(p: Vector3, r: float) -> Array:
	return cars.filter(func(c): return c.global_position.distance_to(p) < r)


func nearest_lane(p: Vector3) -> Dictionary:
	return graph.nearest_lane(p)


## Signal colour facing a driver at p heading dir (nearest signalled intersection within 30 m).
func signal_at(p: Vector3, dir: Vector3) -> String:
	var best := -1
	var bd := 30.0
	for v in graph.vertices:
		if v.signal:
			var dd := (v.pos as Vector3).distance_to(p)
			if dd < bd:
				bd = dd
				best = v.id
	return graph.signal_state(best, dir, _clock_s) if best >= 0 else "none"
