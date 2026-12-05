## A mission NPC: a real resident from the NPC population (or a one-off character) given a body
## and a behavior while a mission holds them. The resident is taken off the street simulation
## ("away") while held, so the crowd streamer never shows a double, and put back afterwards.
##
## Behaviors (set_behavior):
##   idle        stand at home_pos, turn to face the player when close
##   follow      walk/run after the player, stopping ~2 m behind (escort)
##   flee        run away from the player along roads; `caught` when the player gets within 1.6 m
##   route       walk through `route` points at walking pace; looks back now and then (tailing)
##   goto        walk to `target` then idle there
##   wander      drift around home_pos (parties, crowds)
extends Node3D

signal reached(actor_key: String)
signal caught(actor_key: String)
signal escaped(actor_key: String)
signal noticed_player(actor_key: String)

const WALK := 1.4
const RUN := 3.7
const CATCH_M := 1.6
const ESCAPE_M := 75.0

var key := ""
var npc_id := ""
var display_name := ""
var body: Node3D
var behavior := "idle"
var home_pos := Vector3.ZERO
var target := Vector3.ZERO
var route: Array = []          # Array[Vector3]
var route_i := 0
var speed_scale := 1.0
var talk_handler: Callable     # func(actor) called when the player picks the mission talk action
var talk_label := "Talk"
var mission_id := ""
var spot_range := 9.0          # route: how close behind the player can be before being noticed
var _look_t := 0.0
var _looking := false
var _flee_pts: Array = []
var _flee_i := 0
var _snap_t := 0.0
var _rng := RandomNumberGenerator.new()
var _done := false


static func make(p_key: String, rec: Dictionary, pos: Vector3, p_mission: String) -> Node3D:
	var a: Node3D = load("res://missions/mission_actor.gd").new()
	a.key = p_key
	a.mission_id = p_mission
	a.npc_id = str(rec.get("npc_id", ""))
	a.display_name = str(rec.get("display_name", rec.get("name", "Someone")))
	a.home_pos = pos
	a.name = "Actor_" + p_key
	a.set_meta("record", rec)
	return a


func _ready() -> void:
	_rng.seed = hash(npc_id + key)
	add_to_group("mission_actor")
	global_position = home_pos
	var rec: Dictionary = get_meta("record", {})
	if ResourceLoader.exists("res://npc/npc_body.gd"):
		body = load("res://npc/npc_body.gd").new()
		body.name = "Body"
		add_child(body)
		if rec.has("height_cm") or rec.has("sex"):
			body.apply_record(rec)
		if body.get("display_name") != null:
			body.display_name = display_name
		if body.has_method("set_lod"):
			body.set_lod(1)
		_hook_interactable()
	else:
		# Headless tests without the NPC system: a plain marker node stands in.
		body = Node3D.new()
		add_child(body)
	_hold(true)


func _exit_tree() -> void:
	_hold(false)


func _hold(on: bool) -> void:
	if npc_id == "" or not npc_id.begins_with("npc_"):
		return
	var npcs := get_node_or_null("/root/NPCs")
	if npcs and npcs.has_method("set_npc_status") and npcs.get("sim") != null:
		npcs.set_npc_status(npc_id, "away" if on else "ok")


func _hook_interactable() -> void:
	var it = body.get("interactable")
	if it == null:
		return
	# Prepend the mission talk action to whatever the NPC already offers.
	var ext: Interactable = load("res://missions/actor_interactable.gd").new()
	ext.name = "MissionInteractable"
	ext.actor = self
	ext.display_name = display_name
	var col: Node = it.get_parent()
	it.enabled = false
	col.add_child(ext)
	col.move_child(ext, 0)
	ext.fallback = it


func set_behavior(b: String, opts: Dictionary = {}) -> void:
	behavior = b
	_done = false
	speed_scale = float(opts.get("speed", 1.0))
	if opts.has("target"):
		target = opts.target
	if opts.has("route"):
		route = opts.route
		route_i = 0
	if b == "flee":
		_plan_flee()


func pos() -> Vector3:
	return global_position


func dist_to_player() -> float:
	var p := GameState.get_player()
	if p == null:
		return 1e9
	var d := p.global_position - global_position
	d.y = 0.0
	return d.length()


func say(text: String, seconds := 4.0) -> void:
	UI.notify("%s: \"%s\"" % [display_name, text], seconds)


func _physics_process(delta: float) -> void:
	var p := GameState.get_player()
	if p == null:
		return
	var pp: Vector3 = p.global_position
	var to_p := pp - global_position
	to_p.y = 0.0
	var dp := to_p.length()
	var move := Vector3.ZERO
	var spd := 0.0
	match behavior:
		"idle":
			if dp < 6.0:
				_face(pp, delta)
		"wander":
			if target == Vector3.ZERO or global_position.distance_to(target) < 0.6:
				target = home_pos + Vector3(_rng.randf_range(-4, 4), 0, _rng.randf_range(-4, 4))
				_look_t = _rng.randf_range(2.0, 7.0)
			_look_t -= delta
			if _look_t <= 0.0:
				move = _toward(target)
				spd = WALK * 0.6
		"follow":
			if dp > 2.2:
				spd = RUN if dp > 6.0 else WALK
				move = to_p.normalized()
			else:
				_face(pp, delta)
		"goto":
			var d := Vector2(target.x - global_position.x, target.z - global_position.z).length()
			if d > 0.7:
				move = _toward(target)
				spd = WALK
			elif not _done:
				_done = true
				reached.emit(key)
		"route":
			if route_i < route.size():
				var t: Vector3 = route[route_i]
				if Vector2(t.x - global_position.x, t.z - global_position.z).length() < 1.0:
					route_i += 1
					if route_i >= route.size():
						_done = true
						reached.emit(key)
				else:
					# Stop and glance back now and then; a player standing close is noticed.
					_look_t -= delta
					if _looking:
						_face(pp, delta)
						if _look_t <= 0.0:
							_looking = false
							_look_t = _rng.randf_range(6.0, 12.0)
						elif dp < spot_range and _visible_from_eyes(pp):
							noticed_player.emit(key)
					else:
						if _look_t <= 0.0:
							_looking = true
							_look_t = 1.6
						move = _toward(t)
						spd = WALK
		"flee":
			if dp < CATCH_M and not _done:
				_done = true
				behavior = "idle"
				caught.emit(key)
			elif dp > ESCAPE_M and not _done:
				_done = true
				behavior = "idle"
				escaped.emit(key)
			else:
				if _flee_i < _flee_pts.size():
					var t: Vector3 = _flee_pts[_flee_i]
					if Vector2(t.x - global_position.x, t.z - global_position.z).length() < 1.5:
						_flee_i += 1
					move = _toward(t)
				else:
					move = -to_p.normalized()
				# Tires as the chase drags on, so a determined player can catch up.
				spd = RUN * speed_scale
	if move != Vector3.ZERO and spd > 0.0:
		global_position += move * spd * delta
		rotation.y = lerp_angle(rotation.y, atan2(-move.x, -move.z), clampf(delta * 8.0, 0.0, 1.0))
	_snap_t -= delta
	if _snap_t <= 0.0:
		_snap_t = 0.15
		var g := MissionLocations.ground_below(global_position)
		global_position.y = g
	if body and body.has_method("animate"):
		body.animate(delta, spd if move != Vector3.ZERO else 0.0)
	if body and body.has_method("set_lod"):
		var want := 0 if dp < 10.0 else (1 if dp < 40.0 else 2)
		if body.get("lod") != want:
			body.set_lod(want)
	if behavior == "flee":
		speed_scale = maxf(0.82, speed_scale - delta * 0.004)


func _toward(t: Vector3) -> Vector3:
	var d := t - global_position
	d.y = 0.0
	return d.normalized() if d.length() > 0.01 else Vector3.ZERO


func _face(p: Vector3, delta: float) -> void:
	var d := p - global_position
	if Vector2(d.x, d.z).length() > 0.05:
		rotation.y = lerp_angle(rotation.y, atan2(-d.x, -d.z), clampf(delta * 5.0, 0.0, 1.0))


func _visible_from_eyes(p: Vector3) -> bool:
	if not is_inside_tree():
		return true
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 1.6, p + Vector3.UP * 1.2, 1)
	return space.intersect_ray(q).is_empty()


## Pick a run along road points leading away from the player.
func _plan_flee() -> void:
	_flee_pts.clear()
	_flee_i = 0
	var nr := MissionLocations.nearest_road(global_position)
	if nr.is_empty():
		return
	var r: Dictionary = nr.road
	var pts: Array = r.get("pts", [])
	var away := global_position - MissionLocations.player_pos()
	var seg: int = nr.seg
	var a: Vector2 = nr.a
	var b: Vector2 = nr.b
	var forward := (b - a).dot(Vector2(away.x, away.z)) >= 0.0
	var side := 5.0 if _rng.randf() < 0.5 else -5.0
	var c: Vector2 = nr.point
	var n := (b - a).normalized().orthogonal() * side
	_flee_pts.append(Vector3(c.x + n.x, 0, c.y + n.y))
	var idx := seg + 1 if forward else seg
	var step := 1 if forward else -1
	while idx >= 0 and idx < pts.size() and _flee_pts.size() < 8:
		var q := Vector2(float(pts[idx][0]), float(pts[idx][1]))
		# Break long segments into 25 m hops so the runner hugs the sidewalk.
		var last: Vector3 = _flee_pts.back()
		var lv := Vector2(last.x, last.z)
		var hops := maxi(1, int(lv.distance_to(q) / 25.0))
		for h in hops:
			var m := lv.lerp(q, float(h + 1) / hops) + n
			_flee_pts.append(Vector3(m.x, 0, m.y))
		idx += step
