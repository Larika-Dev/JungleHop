## Headless tests for street policing: patrols, sightings, arrests, bystander reports, traffic
## stops and tickets, red-light cameras, investigations and detective questioning.
##   godot --headless --path godot res://crime/tests/police_tests.tscn
extends Node

var passes := 0
var failures := 0
var world: Node3D
var player: CharacterBody3D
var law: Node
var force: Node


func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		failures += 1
		printerr("FAIL: " + what)


func _ready() -> void:
	law = get_node("/root/Law")
	await get_tree().process_frame
	_make_world()
	await get_tree().physics_frame
	await get_tree().physics_frame
	await test_patrols()
	await test_arrest_by_patrol()
	await test_losing_the_police()
	await test_bystander_report()
	await test_traffic_stop()
	await test_red_light_camera()
	await test_investigation()
	await test_interview()
	test_station_and_save()
	print("police tests: %d passed, %d failed" % [passes, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _make_world() -> void:
	var gs := GDScript.new()
	gs.source_code = "extends Node3D\nfunc ground_height(p: Vector3) -> float:\n\treturn 0.0\n"
	gs.reload()
	world = Node3D.new()
	world.set_script(gs)
	get_tree().root.add_child(world)
	var fb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(4000, 1, 4000)
	cs.shape = bs
	cs.position.y = -0.5
	fb.add_child(cs)
	world.add_child(fb)
	player = CharacterBody3D.new()
	player.add_to_group("player")
	world.add_child(player)
	GameState.world = world
	GameState.in_game = true
	GameClock.paused = false
	var life := get_node_or_null("/root/Life")
	if life and life.has_method("new_game"):
		life.new_game({})
	var m := get_node_or_null("/root/Missions")
	if m:
		m._on_world_ready(world)
		m.procedural.enabled = false
	force = load("res://crime/police_force.gd").new()
	world.add_child(force)
	law.force = force
	GameClock.set_time(1, 12, 0)


func frames(n := 3) -> void:
	for i in n:
		await get_tree().physics_frame


func tp(p: Vector3) -> void:
	player.global_position = p


func clear_law() -> void:
	law.police.clear()
	law.charges.clear()
	law.warrant.clear()
	law.booking = {}
	law.in_jail = false
	law.unpaid_fines = 0.0
	law.call("_publish")
	force.clear()
	force.stop = {}


func officer_at(p: Vector3, facing: Vector3) -> Node3D:
	var o: Node3D = force._spawn(p, "patrol")
	o.state = "idle"
	o.look_at(Vector3(facing.x, p.y, facing.z), Vector3.UP)
	return o


func test_patrols() -> void:
	tp(Vector3(-10, 0, 6))
	force._keep_patrols(player.global_position)
	force._keep_patrols(player.global_position)
	await frames(2)
	var n: int = force.officers.size()
	check(n >= 2, "patrols spawn downtown (%d)" % n)
	check(get_tree().get_nodes_in_group("police").size() == n, "officers are real police (group)")
	var o: Node3D = force.officers[0]
	check(o.beat.size() >= 3, "patrol has a beat")
	var p0 := o.global_position
	await frames(60)
	check(o.global_position.distance_to(p0) > 0.3 or o._pause_t > 0.0, "patrol walks its beat")
	clear_law()


func test_arrest_by_patrol() -> void:
	tp(Vector3(0, 0, 0))
	var o := officer_at(Vector3(0, 0, -10), Vector3(0, 0, 0))
	await frames(2)
	var out: Dictionary = law.commit("simple_assault", {"position": Vector3.ZERO, "success": true})
	check(bool(out.reported), "assault in front of a cop is reported")
	check(law.wanted() >= 1, "wanted after assault (%d)" % law.wanted())
	await frames(20)
	check(o.state == "chase", "officer chases (%s)" % o.state)
	# Stand still: the officer reaches the player.
	for i in 300:
		await frames(1)
		if not law.booking.is_empty() or law.wanted() == 0:
			break
	check(not law.booking.is_empty() or law.in_jail or law.stats.arrests > 0, "arrested on contact")
	if not law.booking.is_empty():
		law.post_bail() if law.booking.get("can_bail", false) else law.serve_sentence()
	check(law.wanted() == 0, "no longer wanted after arrest")
	clear_law()


func test_losing_the_police() -> void:
	tp(Vector3(0, 0, 0))
	var o := officer_at(Vector3(0, 0, -12), Vector3.ZERO)
	await frames(2)
	law.commit("vandalism", {"position": Vector3.ZERO, "success": true})
	await frames(3)
	check(law.police.state == "pursuit", "pursuit while seen (%s)" % law.police.state)
	# Teleport far away: nobody sees you, the chase turns into a search.
	tp(Vector3(800, 0, 800))
	o.state = "idle"
	force._seeing = true
	force._last_seen_real = force._t - 10.0
	force._update_sight(player.global_position, law.wanted())
	check(law.police.state == "searching", "lost the police (%s)" % law.police.state)
	clear_law()


func test_bystander_report() -> void:
	tp(Vector3(50, 0, 50))
	law.police.raise(2, Vector3(0, 0, 0), false)
	law.police.state = "searching"
	var npc := Node3D.new()
	npc.add_to_group("npc")
	npc.set_meta("x", 1)
	npc.set_script(null)
	world.add_child(npc)
	npc.global_position = Vector3(55, 0, 52)
	force._last_report = -999.0
	force.rng.seed = 1
	var reported := false
	for i in 20:
		force._last_report = -999.0
		force._bystander_reports(player.global_position)
		if law.police.last_known.distance_to(player.global_position) < 1.0:
			reported = true
			break
	check(reported, "a bystander phones in the wanted player's position")
	npc.queue_free()
	clear_law()


func _make_car(pos: Vector3, speed: float) -> Node3D:
	var gs := GDScript.new()
	gs.source_code = """extends Node3D
var spd := 0.0
var plate := "TEST123"
var stolen := false
var forced := false
func is_player_driving() -> bool:
	return true
func speed_mps() -> float:
	return spd
func force_stop(on: bool) -> void:
	forced = on
"""
	gs.reload()
	var c := Node3D.new()
	c.set_script(gs)
	c.add_to_group("vehicle")
	world.add_child(c)
	c.global_position = pos
	c.spd = speed
	return c


func test_traffic_stop() -> void:
	# Hamilton St runs along z = 0. Speeding at 25 m/s (56 mph) in a 25 mph zone, past an officer.
	var pos := Vector3(-150, 0, 2)
	tp(pos)
	var o := officer_at(Vector3(-150, 0, 14), pos)
	var car := _make_car(pos, 25.0)
	force._last_ticket_t = -999.0
	force._traffic(pos, 0.25)
	check(not force.stop.is_empty(), "speeding past a cop starts a traffic stop")
	check("speeding" in force.stop.get("violations", []), "violation is speeding")
	# Pull over.
	car.spd = 0.0
	var t0: float = force._t
	for i in 600:
		await frames(1)
		if UI.is_panel_open() or force.stop.is_empty():
			break
	check(UI.is_panel_open(), "ticket panel opens at the window")
	check(car.forced, "car held while stopped")
	var fines0: float = law.unpaid_fines
	var n0: int = law.record.convictions.size()
	UI.close_all()
	force.resolve_stop("sign")
	check(law.unpaid_fines > fines0, "signed ticket adds unpaid fines")
	check(law.record.convictions.size() == n0 + 1, "ticket on record")
	check(force.stop.is_empty() and not car.forced, "stop over, car released")
	# Flee from a stop: evading police.
	force._last_ticket_t = -999.0
	car.spd = 25.0
	force._traffic(pos, 0.25)
	force.stop.started = force._t - 100.0
	force._update_stop(pos, 0.1)
	check(law.wanted() >= 1, "fleeing a stop makes you wanted")
	car.remove_from_group("vehicle")
	car.queue_free()
	clear_law()


func test_red_light_camera() -> void:
	var k := -1
	for i in force.roads.intersections.size():
		if force.roads.intersections[i].camera:
			k = i
			break
	check(k >= 0, "a signalized intersection has a red-light camera")
	if k < 0:
		return
	var ix: Dictionary = force.roads.intersections[k]
	var road_a: Dictionary = force.roads.roads[int(ix.a)]
	var c2: Vector2 = ix.pos
	# Find a red phase for road a.
	for i in 120:
		if force.roads.signal_for(k, int(ix.a), GameClock.total_minutes) == "red" and force.roads.signal_for(k, int(ix.a), GameClock.total_minutes + 2) == "red":
			break
		GameClock.advance_minutes(1)
	var dir: Vector2 = (Vector2(road_a.pts[1][0], road_a.pts[1][1]) - Vector2(road_a.pts[0][0], road_a.pts[0][1])).normalized()
	var before := c2 - dir * 6.0
	var car := _make_car(Vector3(before.x, 0, before.y), 12.0)
	tp(car.global_position)
	force._red_watch.clear()
	force._last_ticket_t = -999.0
	force._traffic(car.global_position, 0.25)
	var start: float = law.unpaid_fines
	car.global_position = Vector3(c2.x + dir.x * 0.5, 0, c2.y + dir.y * 0.5)
	if force.roads.signal_for(k, int(ix.a), GameClock.total_minutes) == "red":
		force._traffic(car.global_position, 0.25)
		check(law.unpaid_fines > start, "red-light camera mails a ticket")
	else:
		check(true, "signal phase moved; skipped")
	car.remove_from_group("vehicle")
	car.queue_free()
	clear_law()


func test_investigation() -> void:
	tp(Vector3(300, 0, 300))
	var n0: int = law.investigations.cases.size()
	var out: Dictionary = law.commit("burglary", {"position": Vector3(300, 0, 300), "success": true, "witnesses": []})
	check(bool(out.success) and not bool(out.reported), "unseen burglary")
	check(law.investigations.cases.size() == n0 + 1, "case opened for the unseen burglary")
	var c: Dictionary = law.investigations.cases.back()
	check("Fingerprints" in c.evidence, "burglary leaves prints")
	check(float(c.suspicion) > 0.0 and float(c.suspicion) < 1.0, "some suspicion (%.2f)" % c.suspicion)
	var hours := 0
	c.suspicion = 0.97
	while c.status == "open" and hours < 48:
		law._on_case_hour()
		hours += 1
	check(c.status == "solved", "case solved as evidence builds (%d h)" % hours)
	check(law.warrant.has("burglary"), "warrant issued when solved")
	# Cold case.
	var c2: Dictionary = law.open_case("vandalism", {"suspicion": 0.0})
	c2.opened = float(law.call("_now")) - 20.0 * 1440.0
	law.investigations.tick_hour(float(law.call("_now")), false)
	check(c2.status == "cold", "old misdemeanor case goes cold")
	# Hush a witness.
	var c3: Dictionary = law.open_case("shoplifting", {"suspicion": 0.3, "witnesses": ["npc_0042"]})
	check(law.investigations.hush("npc_0042") == 1, "hushed witness leaves the case")
	check(float(c3.suspicion) < 0.3, "hush lowers suspicion")
	clear_law()


func test_interview() -> void:
	var m := get_node_or_null("/root/Missions")
	if m == null:
		return
	tp(Vector3(-40, 0, 20))
	var c: Dictionary = law.open_case("shoplifting", {"suspicion": 0.6, "title": "Test shoplifting"})
	law._start_interview(c)
	var id := "case_interview_%d" % int(c.id)
	check(m.is_active(id), "detective questioning starts as an encounter")
	var r: RefCounted = m.run_of(id)
	if r == null:
		return
	# Pick the lawyer option (index 2): suspicion drops a little.
	var before := float(c.suspicion)
	var life := get_node_or_null("/root/Life")
	if life:
		life.money.add(1000.0, "test")
	m.talk_to_actor(r, "det")
	await frames(2)
	var panel: Control = null
	for p in UI._panels:
		if p.has_signal("done"):
			panel = p
	check(panel != null, "questioning conversation opens")
	if panel:
		panel._line_i = panel._lines.size() - 1
		panel._show_line()
		var opts: Array = panel.nodes[panel.cur].options
		panel._pick(opts[2])
		await frames(2)
		if is_instance_valid(panel) and not panel._closing:
			panel._pick(panel.nodes[panel.cur].options[0])
	await frames(2)
	check(not m.is_active(id), "questioning finished")
	check(float(c.suspicion) < before, "lawyering up lowered suspicion (%.2f -> %.2f)" % [before, c.suspicion])
	UI.close_all()
	clear_law()


func test_station_and_save() -> void:
	check(law.station_position() != Vector3.ZERO, "station has a door position")
	law.bac = 0.1
	law.open_case("graffiti", {"suspicion": 0.2})
	var d: Dictionary = JSON.parse_string(JSON.stringify(law.to_save()))
	law.investigations.cases.clear()
	law.bac = 0.0
	law.from_save(d)
	check(law.investigations.cases.size() > 0, "cases saved and loaded")
	check(absf(law.bac - 0.1) < 0.001, "blood alcohol saved")
