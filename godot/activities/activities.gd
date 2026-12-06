## Activities: things to do around Cathedral Mount beyond work (autoload).
##
##   Activities="*res://activities/activities.gd"
##
## - Scheduled events on a weekly calendar: house parties (hosted by residents, friends invite
##   you), a Saturday concert at the Grove Amphitheatre, the Saturday farmers' market, trivia
##   night, open mic, game-day tailgates. Crowds of real residents gather there while it runs.
## - Party and event actions: dance, mingle (meet new people), drinks, beer pong.
## - Ambient world events: street performers and food trucks that pop up downtown.
## - 50 hidden Billram medallions to collect, with milestone rewards.
## - Mini-games: darts at any bar (vs. a local, with optional wager), beer pong at parties,
##   gym training sets that build muscle.
## See activities/INTERFACES.md.
extends Node

const Loc = preload("res://missions/locations.gd")
const MEDALLIONS := 50
const MEDAL_SEED := 1795
const CROWD_RADIUS := 130.0
const ATTEND_SECONDS := 10.0

signal event_started(e: Dictionary)
signal event_attended(e: Dictionary)
signal collectible_found(index: int, total_found: int)
signal minigame_finished(id: String, result: Dictionary)

var events: Array = []           # this week's schedule
var attended := {}               # event id -> true
var medals_found := {}           # index -> day found
var medal_points: Array = []     # Array[Vector3]
var world_events: Array = []     # [{id, kind, pos, until, nodes}]
var darts_record := {"won": 0, "lost": 0}
var rng := RandomNumberGenerator.new()
var _week := -1
var _root: Node3D
var _crowds := {}                # event id -> [actor nodes]
var _event_nodes := {}           # event id -> marker
var _medal_nodes := {}           # index -> pickup node
var _attend_t := {}
var _tick := 0.0
var _invited := {}


func _ready() -> void:
	rng.randomize()
	add_to_group("map_overlay")
	_hook_up.call_deferred()


func _hook_up() -> void:
	GameState.register_saveable("activities", self)
	GameState.world_ready.connect(_on_world_ready)
	GameClock.hour_passed.connect(_on_hour)
	var life := get_node_or_null("/root/Life")
	if life and life.get("actions"):
		_register_actions(life)


func _on_world_ready(world: Node3D) -> void:
	_root = Node3D.new()
	_root.name = "Activities"
	world.add_child(_root)
	_crowds.clear()
	_event_nodes.clear()
	_medal_nodes.clear()
	for w in world_events:
		w.nodes = []
	if medal_points.is_empty():
		medal_points = generate_medal_points()
	_ensure_week()


# --------------------------------------------------------------------------------------------
# Calendar
# --------------------------------------------------------------------------------------------

func _week_of(day: int) -> int:
	return int((day - 1) / 7)


func _ensure_week() -> void:
	var w := _week_of(GameClock.day)
	if w == _week and not events.is_empty():
		return
	_week = w
	events = make_week(w)


## The week's schedule. Day 1 is a Monday (weekday 0).
func make_week(w: int) -> Array:
	var r := RandomNumberGenerator.new()
	r.seed = hash(["week", w])
	var out: Array = []
	var first_day := w * 7 + 1
	# House parties Friday and Saturday nights.
	for wd in [4, 5]:
		var house := Loc.resolve({"typology": "house", "near": "home", "min": 120, "max": 600}, r)
		if house.pos == Vector3.ZERO:
			continue
		out.append(_ev("party", "House party at %s" % house.label, first_day + wd, 21, 2, house.pos, house.building, 14))
	var amph := Loc.resolve({"landmark": "Grove Amphitheatre"}, r)
	out.append(_ev("concert", "Live at the Grove: %s" % _band(r), first_day + 5, 19, 23, amph.pos, amph.building, 16))
	var quad := Loc.resolve({"district": "Founders' Quad"}, r)
	out.append(_ev("market", "Saturday Farmers' Market", first_day + 5, 8, 13, quad.pos, "", 12))
	var pub := Loc.resolve({"business": "brewpub", "near": "player"}, r)
	if pub.pos != Vector3.ZERO:
		out.append(_ev("trivia", "Trivia Night at %s" % pub.label, first_day + 2, 20, 23, pub.pos, pub.building, 8))
	var cafe := Loc.resolve({"business": "cafe", "near": "player", "pick": "random"}, r)
	if cafe.pos != Vector3.ZERO:
		out.append(_ev("open_mic", "Open Mic at %s" % cafe.label, first_day + 3, 19, 22, cafe.pos, cafe.building, 8))
	var deck := Loc.resolve({"building": "RRD_0029"}, r)
	if deck.pos != Vector3.ZERO:
		out.append(_ev("tailgate", "Game Day Tailgate", first_day + 5, 10, 13, deck.pos, deck.building, 14))
	# Hosts: a resident of the party house, or someone the player knows.
	for e in out:
		if e.kind == "party":
			e.host_npc_id = _pick_host(str(e.building), r)
	return out


func _ev(kind: String, title: String, day: int, h0: int, h1: int, pos: Vector3, building: String, crowd: int) -> Dictionary:
	return {"id": "%s_d%d" % [kind, day], "kind": kind, "title": title, "day": day, "start_h": h0, "end_h": h1,
		"pos": pos, "building": building, "crowd": crowd, "host_npc_id": ""}


func _band(r: RandomNumberGenerator) -> String:
	var a := ["The Pitch Soles", "Billram & the Goats", "Carrburg Mill Choir", "Velvet Ravine", "Hamilton Static", "Rosemary Deck Collapse", "The Old Cisterns"]
	return a[r.randi_range(0, a.size() - 1)]


func _pick_host(bid: String, r: RandomNumberGenerator) -> String:
	var life := get_node_or_null("/root/Life")
	if life and life.get("relationships"):
		var friends: Array = []
		for nid in life.relationships.records:
			if float(life.relationships.records[nid].get("friendship", 0)) >= 25.0 and str(nid).begins_with("npc_"):
				friends.append(str(nid))
		if not friends.is_empty() and r.randf() < 0.6:
			friends.sort()
			return friends[r.randi_range(0, friends.size() - 1)]
	var npcs := get_node_or_null("/root/NPCs")
	if npcs and npcs.get("ready_state") and bid != "":
		var res: Array = npcs.residents_of(bid)
		if not res.is_empty():
			return str(res[0].get("npc_id", ""))
	return ""


## Minutes since Day 1 00:00 when an event starts / ends (parties end after midnight).
func start_minutes(e: Dictionary) -> int:
	return (int(e.day) - 1) * 1440 + int(e.start_h) * 60


func end_minutes(e: Dictionary) -> int:
	var end_day := int(e.day) if int(e.end_h) > int(e.start_h) else int(e.day) + 1
	return (end_day - 1) * 1440 + int(e.end_h) * 60


func is_live(e: Dictionary) -> bool:
	var t := int(GameClock.total_minutes)
	return t >= start_minutes(e) and t < end_minutes(e)


## For the phone calendar: events from now on, soonest first.
func upcoming_events() -> Array:
	_ensure_week()
	var t := int(GameClock.total_minutes)
	var out: Array = []
	var all := events.duplicate()
	all.append_array(make_week(_week + 1))
	for e in all:
		if end_minutes(e) > t:
			out.append({"id": e.id, "kind": e.kind, "title": e.title, "start_minutes": start_minutes(e), "end_minutes": end_minutes(e),
				"location": e.pos, "host_npc_id": e.host_npc_id, "live": is_live(e)})
	out.sort_custom(func(a, b): return a.start_minutes < b.start_minutes)
	return out


func live_events() -> Array:
	return events.filter(func(e): return is_live(e))


## The live event the player is at (within 30 m), or {}.
func current_event(kind := "") -> Dictionary:
	var pp := Loc.player_pos()
	for e in live_events():
		if (kind == "" or e.kind == kind) and Vector2(pp.x - e.pos.x, pp.z - e.pos.z).length() < 30.0:
			return e
	return {}


func _on_hour(_day: int, hour: int) -> void:
	_ensure_week()
	for e in events:
		# Invitations: a friend hosting texts you that evening.
		if e.kind == "party" and int(e.day) == GameClock.day and hour == 18 and not _invited.has(e.id):
			_invited[e.id] = true
			var host := str(e.host_npc_id)
			var life := get_node_or_null("/root/Life")
			if host != "" and life and life.relationships.records.has(host) and float(life.relationships.records[host].get("friendship", 0)) >= 25.0:
				var name := str(get_node("/root/NPCs").get_record(host).get("name", "A friend")) if get_node_or_null("/root/NPCs") else "A friend"
				var msg := "Party at my place tonight, 9 till late. %s. Bring people!" % str(e.title).trim_prefix("House party at ")
				UI.notify("%s: \"%s\"" % [name, msg], 7.0)
				var phone := get_node_or_null("/root/Phone")
				if phone and phone.has_method("send_message"):
					phone.send_message(host, msg)
		if int(e.day) == GameClock.day and hour == int(e.start_h):
			event_started.emit(e)
			var pp := Loc.player_pos()
			if Vector2(pp.x - e.pos.x, pp.z - e.pos.z).length() < 600.0:
				UI.notify("Happening now: %s" % e.title, 5.0)
	# Ambient world events downtown.
	if hour >= 9 and hour < 22 and rng.randf() < 0.35:
		spawn_world_event("")


# --------------------------------------------------------------------------------------------
# Per-frame: crowds, attendance, medallions, world events
# --------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _root == null or not is_instance_valid(_root) or GameState.get("in_game") != true:
		return
	_tick += delta
	if _tick < 0.5:
		return
	var dt := _tick
	_tick = 0.0
	var pp := Loc.player_pos()
	_ensure_week()
	for e in events:
		var near := Vector2(pp.x - e.pos.x, pp.z - e.pos.z).length()
		var live := is_live(e)
		if live and near < CROWD_RADIUS:
			_spawn_crowd(e)
		elif _crowds.has(e.id):
			_despawn_crowd(e.id)
		if live and near < 600.0 and not _event_nodes.has(e.id):
			var mk: Node3D = load("res://missions/marker.gd").make("event", e.pos, 6.0, e.title)
			_root.add_child(mk)
			_event_nodes[e.id] = mk
		elif (not live or near > 700.0) and _event_nodes.has(e.id):
			_event_nodes[e.id].queue_free()
			_event_nodes.erase(e.id)
		if live and near < 25.0 and not attended.has(e.id):
			_attend_t[e.id] = float(_attend_t.get(e.id, 0.0)) + dt
			if float(_attend_t[e.id]) >= ATTEND_SECONDS:
				_attend(e)
	_update_medals(pp)
	_update_world_events(pp)


func _attend(e: Dictionary) -> void:
	attended[e.id] = true
	var life := get_node_or_null("/root/Life")
	if life:
		life.apply_need_delta("social", 15.0)
		life.apply_need_delta("fun", 12.0)
	var host := str(e.get("host_npc_id", ""))
	if host != "" and life and life.get("relationships"):
		life.relationships.change(host, 6.0, 0.0, "Came to my party")
	UI.notify("You're at %s. (Q for things to do here)" % e.title, 5.0)
	event_attended.emit(e)
	var m := get_node_or_null("/root/Missions")
	if m:
		m.event("event_attended", {"kind": e.kind, "id": e.id})


func _spawn_crowd(e: Dictionary) -> void:
	if _crowds.has(e.id):
		return
	var npcs := get_node_or_null("/root/NPCs")
	if npcs == null or npcs.population.is_empty():
		return
	var r := RandomNumberGenerator.new()
	r.seed = hash(e.id)
	var actors: Array = []
	var pop: Array = npcs.population
	var want := int(e.crowd) if Settings.get("quality") == null else int(e.crowd * (0.5 + 0.2 * int(Settings.quality)))
	var host := str(e.get("host_npc_id", ""))
	var picks: Array = []
	if host != "":
		picks.append(npcs.get_record(host))
		var ties: Dictionary = npcs.social_ties(host) if npcs.has_method("social_ties") else {}
		for k in ["friends", "household", "coworkers", "classmates"]:
			for f in ties.get(k, []):
				picks.append(npcs.get_record(f))
	var tries := 0
	while picks.size() < want and tries < want * 6:
		tries += 1
		var x: Dictionary = pop[r.randi_range(0, pop.size() - 1)]
		var age := int(x.get("age", 30))
		if e.kind in ["party", "concert", "tailgate"] and (age < 18 or age > 40):
			continue
		picks.append(x)
	var actor_script: Script = load("res://missions/mission_actor.gd")
	for i in mini(picks.size(), want):
		var rec: Dictionary = picks[i]
		if rec.is_empty():
			continue
		rec = rec.duplicate(true)
		rec["display_name"] = str(rec.get("name", "Guest"))
		var a := r.randf() * TAU
		var rad := r.randf_range(2.0, 9.0)
		var p: Vector3 = e.pos + Vector3(cos(a) * rad, 0, sin(a) * rad)
		var node: Node3D = actor_script.make("guest%d" % i, rec, p, e.id)
		_root.add_child(node)
		node.set_behavior("wander")
		node.home_pos = p
		actors.append(node)
	_crowds[e.id] = actors


func _despawn_crowd(id: String) -> void:
	for a in _crowds.get(id, []):
		if is_instance_valid(a):
			a.queue_free()
	_crowds.erase(id)


func crowd_of(e: Dictionary) -> Array:
	return (_crowds.get(e.get("id", ""), []) as Array).filter(func(a): return is_instance_valid(a))


# --------------------------------------------------------------------------------------------
# Medallions
# --------------------------------------------------------------------------------------------

## 50 spots spread over the map: near landmarks, along streets, alleys and quads, never inside a
## building footprint, at least 40 m apart. Same spots every game (seed 1795).
func generate_medal_points() -> Array:
	var r := RandomNumberGenerator.new()
	r.seed = MEDAL_SEED
	var cands: Array = []
	for l in Loc.labels().get("landmarks", []):
		for k in 2:
			var a := r.randf() * TAU
			cands.append(Vector3(float(l.x) + cos(a) * r.randf_range(14, 26), 0, float(l.z) + sin(a) * r.randf_range(14, 26)))
	for road in Loc.roads():
		var pts: Array = road.get("pts", [])
		var kind := str(road.get("kind", ""))
		for i in pts.size() - 1:
			var a := Vector2(float(pts[i][0]), float(pts[i][1]))
			var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
			var n := int(a.distance_to(b) / 70.0)
			for j in n:
				var c := a.lerp(b, (j + r.randf()) / maxf(n, 1))
				var side := (b - a).normalized().orthogonal() * (r.randf_range(7.5, 10.0) * (1.0 if r.randf() < 0.5 else -1.0))
				if kind == "alley":
					side *= 0.25
				cands.append(Vector3(c.x + side.x, 0, c.y + side.y))
	var chosen: Array = []
	# Shuffle deterministically.
	for i in range(cands.size() - 1, 0, -1):
		var j := r.randi_range(0, i)
		var t: Vector3 = cands[i]
		cands[i] = cands[j]
		cands[j] = t
	for p in cands:
		if chosen.size() >= MEDALLIONS:
			break
		if _inside_building(p):
			continue
		var ok := true
		for q in chosen:
			if (q as Vector3).distance_to(p) < 40.0:
				ok = false
				break
		if ok:
			chosen.append(p)
	return chosen


func _inside_building(p: Vector3) -> bool:
	for bid in CityData.buildings_near(p, 120.0):
		var b: Dictionary = CityData.building(str(bid))
		var fp: Array = b.get("footprintCm", [0, 0])
		var local := CityData.building_transform(str(bid)).affine_inverse() * p
		if local.x > -1.5 and local.x < float(fp[0]) / 100.0 + 1.5 and local.z > -1.5 and local.z < float(fp[1]) / 100.0 + 1.5:
			return true
	return false


func _update_medals(pp: Vector3) -> void:
	for i in medal_points.size():
		if medals_found.has(i) or medals_found.has(str(i)):
			continue
		var p: Vector3 = medal_points[i]
		var d := Vector2(pp.x - p.x, pp.z - p.z).length()
		if d < 90.0 and not _medal_nodes.has(i):
			var pu: Area3D = load("res://missions/pickup.gd").make("medal%d" % i, "Billram Medallion", p, "medallion", Color("#C9A86B"))
			_root.add_child(pu)
			var idx := i
			pu.picked.connect(func(_k): _medal_nodes.erase(idx); find_medal(idx))
			_medal_nodes[i] = pu
		elif d > 130.0 and _medal_nodes.has(i):
			if is_instance_valid(_medal_nodes[i]):
				_medal_nodes[i].queue_free()
			_medal_nodes.erase(i)


func find_medal(i: int) -> void:
	if medals_found.has(i):
		return
	medals_found[i] = GameClock.day
	var n := medals_found.size()
	collectible_found.emit(i, n)
	UI.notify("Billram Medallion found  (%d / %d)" % [n, MEDALLIONS], 4.0)
	var life := get_node_or_null("/root/Life")
	var milestones := {10: [150, 1, "Ten down. Somebody at the Student Union is impressed."], 25: [400, 2, "Halfway. The Billram smiles upon you."],
		50: [1500, 4, "Every medallion in Cathedral Mount. Legend status."]}
	if milestones.has(n) and life:
		var m: Array = milestones[n]
		life.money.add(float(m[0]), "Medallion reward")
		if life.get("standing"):
			life.standing.add_reputation(int(m[1]))
		UI.notify("%s  +$%d" % [m[2], int(m[0])], 6.0)


# --------------------------------------------------------------------------------------------
# Ambient world events
# --------------------------------------------------------------------------------------------

func spawn_world_event(kind: String) -> Dictionary:
	if _root == null or world_events.size() >= 2:
		return {}
	if kind == "":
		kind = "performer" if rng.randf() < 0.55 else "food_truck"
	var pp := Loc.player_pos()
	var p := Loc.random_road_point_near(pp, 45.0, 110.0, rng)
	if _inside_building(p):
		return {}
	var w := {"id": "%s_%d" % [kind, int(GameClock.total_minutes)], "kind": kind, "pos": p,
		"until": GameClock.total_minutes + rng.randf_range(90, 180), "nodes": []}
	world_events.append(w)
	return w


func world_event_near(kind: String, within := 8.0) -> Dictionary:
	var pp := Loc.player_pos()
	for w in world_events:
		if w.kind == kind and Vector2(pp.x - w.pos.x, pp.z - w.pos.z).length() < within:
			return w
	return {}


func _update_world_events(pp: Vector3) -> void:
	for w in world_events.duplicate():
		var near := Vector2(pp.x - w.pos.x, pp.z - w.pos.z).length()
		if GameClock.total_minutes > float(w.until):
			_free_world_event(w)
			world_events.erase(w)
			continue
		if near < 120.0 and (w.nodes as Array).is_empty():
			_build_world_event(w)
		elif near > 160.0 and not (w.nodes as Array).is_empty():
			_free_world_event(w)


func _build_world_event(w: Dictionary) -> void:
	var npcs := get_node_or_null("/root/NPCs")
	var pop: Array = npcs.population if npcs else []
	var r := RandomNumberGenerator.new()
	r.seed = hash(w.id)
	var actor_script: Script = load("res://missions/mission_actor.gd")
	var nodes: Array = []
	if w.kind == "food_truck":
		var truck := _truck_mesh()
		_root.add_child(truck)
		truck.global_position = Loc.on_ground(w.pos)
		nodes.append(truck)
	var n := 4 if w.kind == "performer" else 3
	for i in n:
		if pop.is_empty():
			break
		var rec: Dictionary = (pop[r.randi_range(0, pop.size() - 1)] as Dictionary).duplicate(true)
		rec["display_name"] = str(rec.get("name", "Someone"))
		var off := Vector3.ZERO if i == 0 else Vector3(cos(i * 1.7) * 3.5, 0, sin(i * 1.7) * 3.5)
		if w.kind == "food_truck" and i == 0:
			off = Vector3(0, 0, 2.6)
		var a: Node3D = actor_script.make("we%d" % i, rec, w.pos + off, w.id)
		_root.add_child(a)
		a.set_behavior("idle")
		if i == 0:
			a.talk_label = "Tip the performer ($5)" if w.kind == "performer" else "Order food ($9)"
			var kind := str(w.kind)
			a.talk_handler = func(_act): _world_event_use(kind)
		nodes.append(a)
	w.nodes = nodes


func _world_event_use(kind: String) -> void:
	var life := get_node_or_null("/root/Life")
	if life == null:
		return
	if kind == "performer":
		life.actions.perform("tip_performer", null)
	else:
		life.actions.perform("buy_food_truck", null)


func _free_world_event(w: Dictionary) -> void:
	for n in w.get("nodes", []):
		if is_instance_valid(n):
			n.queue_free()
	w.nodes = []


func _truck_mesh() -> Node3D:
	var t := Node3D.new()
	t.name = "FoodTruck"
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.3, 2.6, 5.6)
	body.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#E0B341")
	body.material_override = mat
	body.position.y = 1.7
	t.add_child(body)
	var win := MeshInstance3D.new()
	var wm := BoxMesh.new()
	wm.size = Vector3(0.05, 1.0, 2.6)
	win.mesh = wm
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color("#18191A")
	win.material_override = wmat
	win.position = Vector3(1.16, 2.1, 0)
	t.add_child(win)
	for z in [-1.8, 1.8]:
		for x in [-1.1, 1.1]:
			var wh := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.42
			cm.bottom_radius = 0.42
			cm.height = 0.3
			wh.mesh = cm
			wh.rotation_degrees.z = 90
			wh.position = Vector3(x, 0.42, z)
			var tm := StandardMaterial3D.new()
			tm.albedo_color = Color("#1A1A1A")
			wh.material_override = tm
			t.add_child(wh)
	t.rotation.y = 0.0
	return t


# --------------------------------------------------------------------------------------------
# Life actions (Q menu) and mini-games
# --------------------------------------------------------------------------------------------

func _register_actions(life: Node) -> void:
	var A = life.actions
	var defs := [
		{"id": "party_dance", "name": "Dance", "category": "fun", "target": "self", "minutes": 20,
			"needs": {"fun": 18, "social": 10, "energy": -8, "hygiene": -6}, "skills": {"athletics": 4}, "message": "You own the dance floor for a song or three."},
		{"id": "party_mingle", "name": "Mingle", "category": "social", "target": "self", "minutes": 15,
			"needs": {"social": 16}, "skills": {"charm": 6}, "message": "You work the room."},
		{"id": "party_drink", "name": "Grab a drink", "category": "fun", "target": "self", "minutes": 5, "cost": 0,
			"needs": {"fun": 6, "bladder": -10}, "message": "Someone hands you a red cup."},
		{"id": "party_beer_pong", "name": "Play beer pong", "category": "fun", "target": "self", "minutes": 0},
		{"id": "concert_watch", "name": "Watch the show", "category": "fun", "target": "self", "minutes": 45,
			"needs": {"fun": 30, "social": 10}, "skills": {"music": 5}, "message": "The crowd sings every word."},
		{"id": "market_buy_produce", "name": "Buy fresh produce ($12)", "category": "food", "target": "self", "minutes": 10, "cost": 12,
			"needs": {"hunger": 25}, "skills": {"cooking": 4}, "message": "Peaches, tomatoes and a loaf still warm from the oven."},
		{"id": "tip_performer", "name": "Tip the street performer", "category": "fun", "target": "self", "minutes": 5, "cost": 5,
			"needs": {"fun": 10}, "skills": {"music": 3}, "message": "They nod and play your request."},
		{"id": "buy_food_truck", "name": "Order from the food truck", "category": "food", "target": "self", "minutes": 8, "cost": 9,
			"needs": {"hunger": 45, "fun": 4}, "message": "Brisket tacos. Worth the line."},
		{"id": "play_darts", "name": "Play darts", "category": "fun", "target": "place", "place": ["bar", "brewpub"], "minutes": 0},
		{"id": "gym_training", "name": "Train (gym set)", "category": "fitness", "target": "place", "place": ["gym", "court", "locker", "pool_room"], "minutes": 0},
		{"id": "gym_training_weights", "name": "Train hard (sets)", "category": "fitness", "target": "furniture", "furniture": ["weights", "weight_bench", "dumbbells", "lift_weights"], "minutes": 0},
		{"id": "medallion_count", "name": "Billram medallions found", "category": "self", "target": "self", "minutes": 0},
	]
	for d in defs:
		A.register(d)
	var at := func(kinds: Array) -> String:
		for k in kinds:
			if not current_event(k).is_empty():
				return ""
		return "Only at a %s" % "/".join(kinds.map(func(k): return str(k).replace("_", " ")))
	A.set_check("party_dance", func(_d, _t): return at.call(["party", "concert", "tailgate"]))
	A.set_check("party_mingle", func(_d, _t): return at.call(["party", "concert", "tailgate", "trivia", "open_mic", "market"]))
	A.set_check("party_drink", func(_d, _t): return at.call(["party", "tailgate"]))
	A.set_check("party_beer_pong", func(_d, _t): return at.call(["party", "tailgate"]))
	A.set_check("concert_watch", func(_d, _t): return at.call(["concert", "open_mic"]))
	A.set_check("market_buy_produce", func(_d, _t): return at.call(["market"]))
	A.set_check("tip_performer", func(_d, _t): return "" if not world_event_near("performer").is_empty() else "No performer here")
	A.set_check("buy_food_truck", func(_d, _t): return "" if not world_event_near("food_truck", 10.0).is_empty() else "No food truck here")
	A.set_handler("party_mingle", func(_d, _t, result): _mingle(); return result)
	A.set_handler("party_drink", func(_d, _t, result):
		var law := get_node_or_null("/root/Law")
		if law:
			law.bac = float(law.bac) + 0.03
		return result)
	A.set_handler("party_beer_pong", func(_d, _t, result): open_throw_game.call_deferred("pong", 0.0); return result)
	A.set_handler("play_darts", func(_d, _t, result): open_throw_game.call_deferred("darts", 0.0); return result)
	A.set_handler("gym_training", func(_d, _t, result): open_workout.call_deferred(); return result)
	A.set_handler("gym_training_weights", func(_d, _t, result): open_workout.call_deferred(); return result)
	A.set_handler("medallion_count", func(_d, _t, result):
		UI.notify.call_deferred("Billram medallions: %d / %d. They glint gold near landmarks, streets and alleys." % [medals_found.size(), MEDALLIONS], 5.0)
		return result)


## Mingle: meet someone new in the crowd (they become an acquaintance).
func _mingle() -> void:
	var e := current_event()
	var crowd := crowd_of(e)
	var life := get_node_or_null("/root/Life")
	if crowd.is_empty() or life == null:
		return
	var a: Node3D = crowd[rng.randi_range(0, crowd.size() - 1)]
	var nid := str(a.npc_id)
	if nid == "" or life.get("relationships") == null:
		return
	var first: bool = not life.relationships.knows(nid) if life.relationships.has_method("knows") else true
	life.relationships.change(nid, rng.randf_range(4, 10), 0.0, "Met at " + str(e.get("title", "an event")))
	if life.get("standing") and life.standing.has_method("note_interaction"):
		life.standing.note_interaction(nid)
	UI.notify(("You hit it off with %s." if first else "You catch up with %s.") % str(a.display_name), 4.0)


## Opens darts ("darts", any bar) or beer pong ("pong", parties). wager: dollars on the game.
func open_throw_game(mode: String, wager: float) -> Control:
	if UI.is_panel_open():
		return null
	var g: Control = load("res://activities/minigames/throw_game.gd").new()
	g.setup(mode, wager, self)
	UI.open_panel(g)
	return g


func open_workout() -> Control:
	if UI.is_panel_open():
		return null
	var g: Control = load("res://activities/minigames/workout_game.gd").new()
	g.setup(self)
	UI.open_panel(g)
	return g


## Mini-games report here. result: {won: bool, score: float, ...}
func finish_minigame(id: String, result: Dictionary) -> void:
	var life := get_node_or_null("/root/Life")
	match id:
		"darts", "pong":
			if bool(result.get("won", false)):
				darts_record.won = int(darts_record.won) + 1
			else:
				darts_record.lost = int(darts_record.lost) + 1
			if life:
				life.apply_need_delta("fun", 15.0)
				life.apply_need_delta("social", 8.0)
				if life.get("skills"):
					life.skills.add_xp("gaming", 10.0 if result.get("won", false) else 5.0)
		"workout":
			var reps := int(result.get("good_reps", 0))
			if life:
				var xp := 4.0 + reps * 1.5
				if life.get("skills"):
					life.skills.add_xp("fitness", xp)
				if life.get("body") and life.body.has_method("exercised"):
					life.body.exercised(xp, 0.0)
				life.apply_need_delta("energy", -4.0 - reps * 0.6)
				life.apply_need_delta("hygiene", -3.0 - reps * 0.5)
				var mins := 3 + int(result.get("sets", 1)) * 4
				if life.get("clock"):
					life.clock.advance_minutes(mins)
	minigame_finished.emit(id, result)
	var m := get_node_or_null("/root/Missions")
	if m:
		m.event("activity", {"id": id, "score": 1.0 if result.get("won", false) else float(result.get("score", 0.0)) if id == "workout" else 0.0})


# --------------------------------------------------------------------------------------------
# Map overlay (ui/map_screen.gd draws every node in group "map_overlay")
# --------------------------------------------------------------------------------------------

func map_points() -> Array:
	var out: Array = []
	for e in live_events():
		out.append({"pos": e.pos, "color": Color("#B48CF2"), "label": e.title})
	for w in world_events:
		out.append({"pos": w.pos, "color": Color("#F29A4A"), "label": "Street performer" if w.kind == "performer" else "Food truck"})
	return out


# --------------------------------------------------------------------------------------------
# Save
# --------------------------------------------------------------------------------------------

func save_data() -> Dictionary:
	var mf := {}
	for k in medals_found:
		mf[str(k)] = medals_found[k]
	return {"attended": attended, "medals": mf, "darts": darts_record, "invited": _invited}


func load_data(d: Dictionary) -> void:
	attended = d.get("attended", {})
	medals_found.clear()
	for k in d.get("medals", {}):
		medals_found[int(k)] = d.medals[k]
	for i in _medal_nodes.keys():
		if medals_found.has(i) and is_instance_valid(_medal_nodes[i]):
			_medal_nodes[i].queue_free()
			_medal_nodes.erase(i)
	darts_record = d.get("darts", {"won": 0, "lost": 0})
	_invited = d.get("invited", {})
