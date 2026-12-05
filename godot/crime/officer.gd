## One police officer on foot: a uniformed body with a state machine. Officers are in group
## "police" (Law treats them as real eyes: witnesses for crimes, sightings, arrests), and are
## driven by crime/police_force.gd, which decides who chases, who searches and who patrols.
##
## States: patrol (walk a beat), respond (run to a call), search (sweep around the last known
## position), chase (run at the player), approach (walk up for a ticket), idle, leave.
extends Node3D

const UNIFORM := {"top": "oxford_blue", "bottom": "slacks", "shoes": "work_boot", "outer": ""}
const UNIFORM_TINT := {"top": Color("#142B4E"), "bottom": Color("#1A1F2B")}
const WALK := 1.35
const CATCH_M := 1.4
const FOV_DOT := 0.35          # about 140 degrees

var is_police := true
var display_name := "Officer"
var npc_id := ""
var alertness := 1.0
var badge := 0
var state := "patrol"
var role := "patrol"           # patrol | responder | traffic
var beat: Array = []           # Array[Vector3] patrol points
var beat_i := 0
var target := Vector3.ZERO
var sees_player := false
var last_seen_t := -999.0
var body: Node3D
var run_speed := 3.7
var _pause_t := 0.0
var _search_t := 0.0
var _snap_t := 0.0
var _rng := RandomNumberGenerator.new()
var _leave_t := 0.0
var _anim_speed := 0.0


func _ready() -> void:
	add_to_group("police")
	_rng.seed = badge * 7919 + 13
	npc_id = "police_%d" % badge
	display_name = "Officer %s" % ["Reyes", "Hollis", "Park", "Danforth", "Okoye", "Brandt", "Liu", "Mercer", "Sato", "Whitlock", "Vance", "Ibarra"][badge % 12]
	if ResourceLoader.exists("res://npc/npc_body.gd"):
		var prof := {"sex": "male" if _rng.randf() < 0.7 else "female", "height_cm": _rng.randf_range(165, 190),
			"build": _rng.randf_range(0.35, 0.65), "skin": _rng.randi_range(0, 5), "hair_style": 5,
			"hair_color": _rng.randi_range(0, 3), "muscle": 6, "name": display_name}
		var rec: Dictionary = load("res://npc/npc_appearance.gd").record_from_profile(prof)
		rec["npc_id"] = npc_id
		rec["wardrobe"] = UNIFORM
		rec["wardrobe_tint"] = UNIFORM_TINT
		body = load("res://npc/npc_body.gd").new()
		body.name = "Body"
		add_child(body)
		body.remove_from_group("npc")
		body.apply_record(rec)
		body.set("is_police", true)
		body.set("display_name", display_name)
		body.set_lod(1)
		# Talking to an officer: the body's own interactable, plus Law's police actions (bribe, surrender).
	else:
		body = Node3D.new()
		add_child(body)


func set_state(s: String, at := Vector3.ZERO) -> void:
	state = s
	if at != Vector3.ZERO:
		target = at
	_search_t = 0.0
	if s == "search":
		_pick_search_point()


## Can this officer see the player right now? range_m already includes day/night and hiding.
func can_see(p: Vector3, range_m: float) -> bool:
	var to := p - global_position
	to.y = 0.0
	var d := to.length()
	if d > range_m:
		return false
	if d > 5.0:
		var fwd := -global_transform.basis.z
		fwd.y = 0.0
		if fwd.normalized().dot(to / d) < FOV_DOT and state not in ["chase", "approach"]:
			return false
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null:
		return true
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 1.6, p + Vector3.UP * 1.2, 1)
	return space.intersect_ray(q).is_empty()


func dist_to(p: Vector3) -> float:
	return Vector2(p.x - global_position.x, p.z - global_position.z).length()


func step(delta: float, player_pos: Vector3) -> String:
	## Returns "contact" when the officer reaches the player during a chase.
	var move := Vector3.ZERO
	var spd := 0.0
	match state:
		"patrol":
			if beat.is_empty():
				state = "idle"
			elif _pause_t > 0.0:
				_pause_t -= delta
			else:
				var t: Vector3 = beat[beat_i]
				if dist_to(t) < 1.0:
					beat_i = (beat_i + 1) % beat.size()
					if _rng.randf() < 0.25:
						_pause_t = _rng.randf_range(3.0, 9.0)
				move = _dir(t)
				spd = WALK
		"respond":
			if dist_to(target) < 2.0:
				set_state("search", target)
			else:
				move = _dir(target)
				spd = run_speed
		"search":
			_search_t += delta
			if dist_to(target) < 1.2:
				_pick_search_point()
			move = _dir(target)
			spd = WALK * 1.6
		"chase":
			if dist_to(player_pos) <= CATCH_M:
				return "contact"
			move = _dir(player_pos)
			spd = run_speed
		"approach":
			if dist_to(player_pos) > 2.2:
				move = _dir(player_pos)
				spd = WALK * 1.5
			else:
				_face(player_pos, delta)
		"idle":
			pass
		"leave":
			var away := -_dir(player_pos)
			move = away if away != Vector3.ZERO else Vector3.FORWARD
			spd = WALK
			_leave_t += delta
	if move != Vector3.ZERO and spd > 0.0:
		global_position += move * spd * delta
		rotation.y = lerp_angle(rotation.y, atan2(-move.x, -move.z), clampf(delta * 8.0, 0.0, 1.0))
	_snap_t -= delta
	if _snap_t <= 0.0:
		_snap_t = 0.2
		_snap_ground()
	_anim_speed = spd if move != Vector3.ZERO else 0.0
	if body and body.has_method("animate"):
		body.animate(delta, _anim_speed)
	return ""


func set_lod_for(d: float) -> void:
	if body and body.has_method("set_lod"):
		var want := 0 if d < 10.0 else (1 if d < 45.0 else 2)
		if body.get("lod") != want:
			body.set_lod(want)


func leave_done() -> bool:
	return state == "leave" and _leave_t > 20.0


func _pick_search_point() -> void:
	var c := target if target != Vector3.ZERO else global_position
	var a := _rng.randf() * TAU
	var r := _rng.randf_range(6.0, 22.0)
	target = c + Vector3(cos(a) * r, 0.0, sin(a) * r)


func _dir(t: Vector3) -> Vector3:
	var d := t - global_position
	d.y = 0.0
	return d.normalized() if d.length() > 0.01 else Vector3.ZERO


func _face(p: Vector3, delta: float) -> void:
	var d := p - global_position
	if Vector2(d.x, d.z).length() > 0.05:
		rotation.y = lerp_angle(rotation.y, atan2(-d.x, -d.z), clampf(delta * 5.0, 0.0, 1.0))


func _snap_ground() -> void:
	if not is_inside_tree():
		return
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 1.5, global_position + Vector3.DOWN * 30.0, 1)
	var hit := space.intersect_ray(q)
	if hit:
		global_position.y = hit.position.y
	else:
		var w = GameState.world
		if w and w.has_method("ground_height"):
			global_position.y = float(w.ground_height(global_position))
