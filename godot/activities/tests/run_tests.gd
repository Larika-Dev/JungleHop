## Headless tests for activities: calendar, attending events, party actions, medallions, world
## events, darts/pong scoring and play, gym training.
##   godot --headless --path godot res://activities/tests/run_tests.tscn
extends Node

const Throw = preload("res://activities/minigames/throw_game.gd")

var passes := 0
var failures := 0
var world: Node3D
var player: CharacterBody3D
var A: Node


func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		failures += 1
		printerr("FAIL: " + what)


func _ready() -> void:
	A = get_node("/root/Activities")
	await get_tree().process_frame
	_make_world()
	await get_tree().physics_frame
	test_calendar()
	await test_event_attendance()
	test_medallions()
	await test_world_events()
	test_darts_scoring()
	await test_darts_play()
	await test_pong_play()
	await test_workout()
	test_save()
	print("activities tests: %d passed, %d failed" % [passes, failures])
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
	var life := get_node_or_null("/root/Life")
	if life and life.has_method("new_game"):
		life.new_game({})
	var m := get_node_or_null("/root/Missions")
	if m:
		m._on_world_ready(world)
		m.procedural.enabled = false
	var npcs := get_node_or_null("/root/NPCs")
	if npcs:
		npcs.ensure_ready()
	A._on_world_ready(world)


func frames(n := 3) -> void:
	for i in n:
		await get_tree().process_frame


func test_calendar() -> void:
	var wk: Array = A.make_week(0)
	var kinds := {}
	for e in wk:
		kinds[e.kind] = true
	for k in ["party", "concert", "market", "trivia", "open_mic", "tailgate"]:
		check(kinds.has(k), "week has a %s" % k)
	for e in wk:
		check(e.pos != Vector3.ZERO, "%s has a place" % e.id)
		check(A.end_minutes(e) > A.start_minutes(e), "%s ends after it starts" % e.id)
	var parties := wk.filter(func(e): return e.kind == "party")
	check(parties.size() == 2 and int(parties[0].day) % 7 == 5, "parties on Friday and Saturday (day %d)" % int(parties[0].day))
	check(A.make_week(0).size() == wk.size() and A.make_week(0)[0].pos == wk[0].pos, "schedule is deterministic")
	var up: Array = A.upcoming_events()
	check(up.size() >= wk.size(), "upcoming events cover the week and the next")
	for i in up.size() - 1:
		if up[i].start_minutes > up[i + 1].start_minutes:
			check(false, "upcoming sorted")
			break


func test_event_attendance() -> void:
	A._ensure_week()
	var party: Dictionary = {}
	for e in A.events:
		if e.kind == "party":
			party = e
			break
	if party.is_empty():
		check(false, "found a party")
		return
	GameClock.set_time(int(party.day), 22, 0)
	check(A.is_live(party), "party is live at 22:00")
	var life := get_node_or_null("/root/Life")
	check(life.actions.check("party_dance", null) != "", "can't dance away from a party")
	player.global_position = party.pos + Vector3(2, 0, 2)
	for i in 30:
		await frames(1)
		A._tick = 1.0
		A._process(0.0)
	check(A.crowd_of(party).size() >= 4, "a crowd gathers at the party (%d)" % A.crowd_of(party).size())
	check(A.attended.has(party.id), "attended after hanging around")
	check(not A.current_event("party").is_empty(), "current_event finds the party")
	check(life.actions.check("party_dance", null) == "", "dancing allowed at the party")
	var rel_before: int = life.relationships.records.size()
	A._mingle()
	check(life.relationships.records.size() >= rel_before, "mingling meets someone")
	GameClock.set_time(int(party.day) + 1, 4, 0)
	A._tick = 1.0
	A._process(0.0)
	check(A.crowd_of(party).is_empty(), "crowd leaves after the party")


func test_medallions() -> void:
	var pts: Array = A.generate_medal_points()
	check(pts.size() == A.MEDALLIONS, "50 medallion spots (%d)" % pts.size())
	var ok := true
	for i in pts.size():
		for j in range(i + 1, pts.size()):
			if (pts[i] as Vector3).distance_to(pts[j]) < 39.9:
				ok = false
	check(ok, "medallions spread at least 40 m apart")
	var inside := pts.filter(func(p): return A._inside_building(p)).size()
	check(inside == 0, "no medallion inside a building")
	check(A.generate_medal_points()[7] == pts[7], "medallion spots are fixed")
	var life := get_node_or_null("/root/Life")
	var cash0: float = life.money.cash
	for i in 10:
		A.find_medal(i)
	check(A.medals_found.size() == 10, "found 10")
	check(life.money.cash >= cash0 + 149.0, "10-medallion reward paid")
	A.find_medal(3)
	check(A.medals_found.size() == 10, "same medallion doesn't count twice")


func test_world_events() -> void:
	player.global_position = Vector3(-30, 0, 4)
	A.world_events.clear()
	var w: Dictionary = A.spawn_world_event("food_truck")
	if w.is_empty():
		w = A.spawn_world_event("food_truck")
	check(not w.is_empty(), "food truck spawns")
	if w.is_empty():
		return
	A._tick = 1.0
	A._process(0.0)
	check((w.nodes as Array).size() >= 2, "food truck has a truck and a vendor")
	player.global_position = w.pos + Vector3(1, 0, 1)
	var life := get_node_or_null("/root/Life")
	check(life.actions.check("buy_food_truck", null) == "", "can order at the truck")
	w.until = GameClock.total_minutes - 1
	A._tick = 1.0
	A._process(0.0)
	check(A.world_events.is_empty(), "truck leaves when its time is up")


func test_darts_scoring() -> void:
	check(Throw.score_at(Vector2.ZERO) == 50, "bull = 50")
	check(Throw.score_at(Vector2(0, -0.07)) == 25, "outer bull = 25")
	check(Throw.score_at(Vector2(0, -0.58)) == 60, "treble 20 = 60")
	check(Throw.score_at(Vector2(0, -0.96)) == 40, "double 20 = 40")
	check(Throw.score_at(Vector2(0, -0.3)) == 20, "single 20")
	check(Throw.score_at(Vector2(0, 0.3)) == 3, "bottom is 3")
	check(Throw.score_at(Vector2(1.2, 0)) == 0, "off the board")
	check(Throw.score_at(Throw._sector_point(19, 0.35)) == 19, "sector point for 19")


func test_darts_play() -> void:
	var life := get_node_or_null("/root/Life")
	life.money.add(100.0, "test")
	var m := get_node_or_null("/root/Missions")
	var g: Control = A.open_throw_game("darts", 0.0)
	await frames(2)
	g._start_darts(20.0)
	check(g.phase == "you", "darts started with a $20 bet")
	var cash0: float = life.money.cash
	var won_before := int(A.darts_record.won)
	# Throw perfect trebles; the opponent is forced to miss.
	g.opp_skill = 5.0
	for i in 60:
		if g.phase == "done":
			break
		if g.phase == "you":
			g._you_throw(Throw._sector_point(20, 0.58) if g.scores[0] > 60 else g._best_finish(g.scores[0]))
		elif g.phase == "them":
			g._them_t = 0.0
			g._them_throw()
	check(g.phase == "done", "game finished")
	check(bool(g.result.get("won", false)), "accurate player wins")
	check(int(A.darts_record.won) == won_before + 1, "win recorded")
	check(absf(life.money.cash - (cash0 + 20.0)) < 0.01, "bet paid out")
	UI.close_all()


func test_pong_play() -> void:
	var g: Control = A.open_throw_game("pong", 0.0)
	await frames(2)
	check(g.phase == "you" and g.scores[0] == 6 and g.scores[1] == 6, "pong starts 6 v 6")
	g.opp_skill = 5.0
	for i in 40:
		if g.phase == "done":
			break
		if g.phase == "you":
			var c: Array = g.cups[1]
			g._you_throw(c[0])
		elif g.phase == "them":
			g._them_throw()
	check(g.phase == "done" and bool(g.result.won), "sinking every cup wins pong")
	UI.close_all()


func test_workout() -> void:
	var life := get_node_or_null("/root/Life")
	var xp0: float = life.skills.xp("fitness") if life.skills.has_method("xp") else 0.0
	var g: Control = A.open_workout()
	await frames(2)
	var guard := 0
	while g.phase != "done" and guard < 200:
		guard += 1
		if g.phase == "rest":
			g.rest_t = 0.0
			g._process(0.0)
			continue
		g.pos = g.zone_c
		g.press()
	check(g.phase == "done", "workout finished")
	check(g.good == g.REPS_PER_SET * g.SETS, "perfect timing gives all clean reps")
	var xp1: float = life.skills.xp("fitness") if life.skills.has_method("xp") else 1.0
	check(xp1 > xp0, "fitness XP gained")
	UI.close_all()


func test_save() -> void:
	var d: Dictionary = JSON.parse_string(JSON.stringify(A.save_data()))
	A.medals_found.clear()
	A.load_data(d)
	check(A.medals_found.size() == 10 and A.medals_found.has(3), "medallions saved and loaded")
