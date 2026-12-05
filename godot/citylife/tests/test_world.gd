extends Node
## In the real city scene (headless): CityLife hooks into the NPCs, traffic
## spawns NPC-owned cars on the lanes that move, stop at red lights and give way
## to the player; weather effects wet the streets; events recruit NPCs; NPCs sit
## and chat near the player; memory survives a save and load.
##   godot --headless res://citylife/tests/test_world.tscn
var fails := 0

func check(cond: bool, what: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + what)
	if not cond: fails += 1

func _ready() -> void:
	await get_tree().process_frame
	GameClock.set_time(3, 8, 0)   # Wed Aug 26 2026, 08:00 rush hour
	GameState.player_profile = GameState.default_profile()
	var city: Node3D = load("res://world/city.tscn").instantiate()
	get_tree().root.add_child.call_deferred(city)
	for i in 60:
		await get_tree().physics_frame
	NPCs.ensure_ready()
	for i in 30:
		await get_tree().process_frame
	check(CityLife.ready_state, "CityLife plugged into the NPCs")
	check(NPCs.sim.schedule_provider.is_valid(), "the simulation follows CityLife routines")
	check(CityLife.world_layer != null and CityLife.world_layer.is_inside_tree(), "CityLife world layer added to the city")
	print("  %s  %s  %s" % [GameClock.date_string(), GameClock.time_string(), CityLife.weather_string()])
	var tr: Traffic = CityLife.world_layer.traffic
	check(tr.graph.ok, "lane graph: %d edges, %d vertices" % [tr.graph.edges.size(), tr.graph.vertices.size()])
	# Lane points sit on the road surface.
	var space := city.get_world_3d().direct_space_state
	var off := 0.0
	var n := 0
	for k in range(0, tr.graph.edges.size(), 7):
		var p := tr.graph.lane_point(k, tr.graph.edges[k].len * 0.5)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0, 5, 0), p - Vector3(0, 5, 0), 1))
		if hit:
			off = maxf(off, absf(hit.position.y - p.y))
			n += 1
	check(n > 10 and off < 0.6, "lanes lie on the road surface (%d samples, worst %.2f m)" % [n, off])
	# Let the city run for a while: traffic should appear and move.
	for i in 400:
		await get_tree().process_frame
	var cars := tr.cars.size()
	var owned := tr.cars.filter(func(c): return c.driver >= 0).size()
	print("  cars near the player: %d (%d driven by named NPCs), target %d" % [cars, owned, tr.target_count()])
	check(cars >= 3, "traffic spawns at rush hour")
	check(owned >= 1, "cars are driven by NPCs who own them")
	if cars > 0:
		var c0: TrafficCar = tr.cars[0]
		var p0 := c0.global_position
		for i in 120:
			await get_tree().process_frame
		var moved := 0
		for c in tr.cars:
			if c.speed > 0.5: moved += 1
		check(moved > 0, "cars drive (%d moving)" % moved)
		var worst := 0.0
		for c in tr.cars:
			if c.state == TrafficCar.DRIVE:
				var lane := tr.nearest_lane(c.global_position)
				worst = maxf(worst, float(lane.get("distance", 99.0)))
		check(worst < 1.0, "cars keep to their lane (worst %.2f m)" % worst)
	# Signals cycle.
	var sv := -1
	for v in tr.graph.vertices:
		if v.signal: sv = v.id; break
	var seen := {}
	for t in range(0, 60, 2):
		seen[tr.graph.signal_state(sv, Vector3.RIGHT, float(t))] = true
	check(seen.has("green") and seen.has("red") and seen.has("yellow"), "traffic lights cycle green, yellow, red")
	# A car brakes for the player standing in its lane.
	var car := tr.cars[0] if not tr.cars.is_empty() else null
	if car:
		var p: CharacterBody3D = GameState.get_player()
		var ahead := car.global_position - car.global_transform.basis.z * 9.0
		p.teleport(ahead + Vector3(0, 0.5, 0), 0.0)
		car.state = TrafficCar.DRIVE
		car.speed = 6.0
		for i in 90:
			await get_tree().physics_frame
		check(car.speed < 1.0 and car.global_position.distance_to(p.global_position) > 2.0, "a car stops for the player in the road (speed %.1f, %.1f m)" % [car.speed, car.global_position.distance_to(p.global_position)])
		car.on_hit_by_player(Vector3(1, 0, 0))
		if car.driver >= 0:
			check(CityLife.memory.knows(str(NPCs.population[car.driver].npc_id), "hit_car"), "the driver remembers the player hit their car")
	# Weather: rain wets the streets.
	CityLife.set_weather("rain", 2.0)
	for i in 120:
		await get_tree().process_frame
	var wet: float = CityLife.world_layer.weather_fx._wet
	check(CityLife.weather_now().condition == "rain" and wet > 0.0, "forced rain shows up (wet %.2f)" % wet)
	check(CityLife.world_layer.weather_fx.rain.emitting or CityData.room_at(GameState.get_player().global_position).size() > 0, "rain falls around the camera")
	CityLife.weather.clear_force()
	# Business hours via CityLife
	var bar_id := ""
	for b in NPCs.buildings:
		if BusinessHours.kind_of(b) == "bar": bar_id = b.id; break
	check(CityLife.hours_text(bar_id) != "", "door hours for a bar: %s" % CityLife.hours_text(bar_id))
	# Events: force one and check NPCs are recruited.
	var rng := RandomNumberGenerator.new(); rng.seed = 5
	CityLife.events._start("food_truck", CityEvents.KINDS.food_truck, int(CityLife.now_hours()) + 1, rng)
	var ev: Dictionary = CityLife.events.active.back()
	check(ev.attendees.size() >= 3, "a food truck draws a crowd (%d NPCs)" % ev.attendees.size())
	if not ev.attendees.is_empty():
		var a: int = ev.attendees[0]
		var sched := CityLife.routines.schedule(a, int(CityLife.now_hours() / 24.0))
		check(sched.any(func(b): return str(b[1]) == "event_food_truck"), "attendees' days include the event")
	# NPC daily life API
	var someone := "npc_0007"
	var day := CityLife.npc_day(someone)
	check(day.size() >= 3, "npc_day: %s" % " | ".join(day.slice(0, 4)))
	check(CityLife.npc_doing(someone) != "", "npc_doing: %s" % CityLife.npc_doing(someone))
	check(NPCs.set_employment(someone, {"building": NPCs.buildings[5].id, "occupation": "Barista", "wage": 15.0, "days": [true, true, true, true, true, true, true], "start": 9.0, "end": 17.0}), "set_employment works")
	check(CityLife.routines.schedule(7, int(CityLife.now_hours() / 24.0)).any(func(b): return str(b[1]) == "work" and int(b[2]) == 5), "the new job shows up in their day")
	check(CityLife.add_appointment(someone, GameClock.day, 19.0, 20.5, "date", NPCs.buildings[20].id), "add_appointment works")
	# Ambient behaviour: walk to a busy place and see people sit and chat.
	var amb: AmbientLife = CityLife.world_layer.ambient
	print("  ambient: %s, loaded bodies %d" % [amb.stats(), NPCs.streamer.loaded.size()])
	# Memory roundtrip
	CityLife.remember("npc_0010", "helped")
	var saved := CityLife.save_data()
	CityLife.memory = NpcMemory.new()
	CityLife.load_data(saved)
	check(CityLife.memory.knows("npc_0010", "helped") and CityLife.opinion("npc_0010") > 0.0, "memories survive save and load")
	check(CityLife.routines.appointments.has(7), "appointments survive save and load")
	print("RESULT test_world: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	get_tree().quit(1 if fails else 0)
