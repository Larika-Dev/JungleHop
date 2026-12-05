## One NPC-driven car (or a city bus). Drives its lane, follows the car ahead,
## stops at red lights and stop signs, gives way to people in the road, honks
## when blocked, and pulls over to park when its driver gets where they're
## going. Driven by Traffic, which owns the lane graph and the neighbour lists.
class_name TrafficCar
extends Node3D

signal hit_by_player(car: TrafficCar, impulse: Vector3)

enum { DRIVE, TURN, WAIT, PARKING, PARKED, HIT }

var graph: LaneGraph
var cls := "sedan"
var color := Color(0.5, 0.5, 0.5)
var plate := ""
var driver := -1             # NPC index (or -1 for a bus driver nobody tracks)
var driver_name := ""
var is_bus := false

var edge := -1
var d := 0.0
var speed := 0.0
var max_speed_factor := 1.0
var state := DRIVE
var braking := false
var length := 4.6
var width := 1.85

var _turn_p := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _turn_len := 1.0
var _turn_t := 0.0
var _next := -1
var _wait_t := 0.0
var _blocked_t := 0.0
var _honk_cool := 0.0
var _park_offset := 0.0
var _park_t := 0.0
var parked_for := 0.0
var yielded_edge := -1
var _wheels: Array[Node3D] = []
var _brake_mats: Array[MeshInstance3D] = []
var _head_meshes: Array[MeshInstance3D] = []
var _lights_on := false
var head_light: SpotLight3D
var body: AnimatableBody3D
var _honk: AudioStreamPlayer3D
var _wheel_r := 0.33
var bubble: Label3D


func setup(p_graph: LaneGraph, p_cls: String, p_color: Color) -> void:
	graph = p_graph
	cls = p_cls
	color = p_color
	is_bus = cls == "bus"
	var dm := CarModel.dims(cls)
	length = dm[0]
	width = dm[1]
	_wheel_r = dm[4]
	var m := CarModel.meshes(cls)
	var bmi := MeshInstance3D.new()
	bmi.mesh = m.body
	bmi.material_override = CarModel.paint(color)
	add_child(bmi)
	var gmi := MeshInstance3D.new()
	gmi.mesh = m.glass
	gmi.material_override = CarModel.glass_mat()
	gmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(gmi)
	var wb: float = dm[3]
	for fx in [-1.0, 1.0]:
		for fz in [-1.0, 1.0]:
			var piv := Node3D.new()
			piv.position = Vector3(fx * (width * 0.5 - 0.12), _wheel_r, fz * wb * 0.5)
			var w := MeshInstance3D.new()
			w.mesh = m.wheel
			w.material_override = CarModel.tire_mat()
			w.rotation.z = PI * 0.5
			piv.add_child(w)
			add_child(piv)
			_wheels.append(piv)
	var H: float = dm[2]
	for fx in [-1.0, 1.0]:
		var head := MeshInstance3D.new()
		var hb := BoxMesh.new()
		hb.size = Vector3(0.32, 0.1, 0.04)
		head.mesh = hb
		head.material_override = CarModel.light_mat("head", false)
		head.position = Vector3(fx * (width * 0.5 - 0.25), H * 0.45, -length * 0.5 - 0.005)
		add_child(head)
		_head_meshes.append(head)
		var tail := MeshInstance3D.new()
		var tb := BoxMesh.new()
		tb.size = Vector3(0.3, 0.1, 0.04)
		tail.mesh = tb
		tail.material_override = CarModel.light_mat("tail", false)
		tail.position = Vector3(fx * (width * 0.5 - 0.22), H * 0.48, length * 0.5 + 0.005)
		add_child(tail)
		_brake_mats.append(tail)
	# A driver in the seat (front left).
	if not is_bus or true:
		var torso := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = 0.2
		cap.height = 0.7
		torso.mesh = cap
		var dm2 := StandardMaterial3D.new()
		dm2.albedo_color = Color(0.12, 0.12, 0.14)
		torso.material_override = dm2
		torso.position = Vector3(-width * 0.22 if not is_bus else -width * 0.3, H * 0.6, -length * 0.05 if not is_bus else -length * 0.43)
		add_child(torso)
	body = AnimatableBody3D.new()
	body.sync_to_physics = false
	body.collision_layer = 8   # the player collides with layer 4; ground rays (layer 1) ignore cars
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width, H * 0.85, length)
	cs.shape = box
	cs.position.y = H * 0.45
	body.add_child(cs)
	body.set_meta("traffic_car", self)
	add_child(body)
	add_to_group("npc_car")
	_honk = AudioStreamPlayer3D.new()
	_honk.stream = CityAudioBank.honk(is_bus)
	_honk.unit_size = 8.0
	_honk.max_distance = 120.0
	_honk.bus = "Master"
	add_child(_honk)


func place_on(p_edge: int, p_d: float) -> void:
	edge = p_edge
	d = p_d
	state = DRIVE
	speed = graph.edges[edge].limit * 0.8
	_apply_pose()


func current_dir() -> Vector3:
	return -global_transform.basis.z


## Called by Traffic every frame. `gap` = free road ahead (m) to the next car
## or person; `stop_at` = distance ahead where the car must stop (light/sign), INF if none.
func drive(delta: float, gap: float, stop_at: float, now_s: float) -> void:
	_honk_cool -= delta
	match state:
		PARKED, HIT:
			speed = move_toward(speed, 0.0, 9.0 * delta)
			parked_for += delta
			_spin_wheels(delta)
			return
		WAIT:
			speed = 0.0
			_wait_t -= delta
			if _wait_t <= 0.0:
				state = DRIVE
			return
	var limit: float = graph.edges[edge].limit * max_speed_factor
	if state == TURN:
		limit = minf(limit, 6.0)
	if state == PARKING:
		limit = 3.0
	# Desired speed from the gap ahead (keep ~2 s headway) and any stop line.
	var want := limit
	var room := minf(gap - 2.5, stop_at)
	if room < INF:
		want = minf(want, sqrt(maxf(0.0, 2.0 * 3.5 * maxf(0.0, room - 1.0))))
	if gap < 3.0:
		want = 0.0
	braking = want < speed - 0.3
	speed = move_toward(speed, want, (6.0 if braking else 2.2) * delta)
	if speed < 0.1 and gap < 6.0 and state != PARKING:
		_blocked_t += delta
		if _blocked_t > 4.0 and _honk_cool <= 0.0:
			honk()
	else:
		_blocked_t = 0.0
	_advance(speed * delta)
	_spin_wheels(delta)
	_set_brake_lights(braking or speed < 0.2)


func _advance(dist: float) -> void:
	if state == TURN:
		_turn_t += dist / maxf(0.5, _turn_len)
		if _turn_t >= 1.0:
			edge = _next
			d = _turn_back(edge)
			state = DRIVE
		_apply_pose()
		return
	d += dist
	if state == PARKING:
		_park_t = minf(1.0, _park_t + dist / 8.0)
		if _park_t >= 1.0 or speed < 0.05:
			state = PARKED
	var e: Dictionary = graph.edges[edge]
	var back := graph.stop_back(edge)
	if d >= float(e.len) - back and state == DRIVE:
		var opts := graph.next_edges(edge)
		_next = opts[_choose(opts)]
		var p0 := graph.lane_point(edge, float(e.len) - back)
		var p2 := graph.lane_point(_next, _turn_back(_next))
		var v: Vector3 = graph.vertices[e.to].pos
		var dir0 := graph.edge_dir(edge, float(e.len) - back)
		var dir2 := graph.edge_dir(_next, _turn_back(_next))
		# Control point where the two lane lines meet (roughly the corner).
		var c := p0 + dir0 * back
		if absf(dir0.dot(dir2)) > 0.95:
			c = (p0 + p2) * 0.5
		c.y = (p0.y + p2.y) * 0.5
		_turn_p = [p0, c, p2]
		_turn_len = p0.distance_to(c) + c.distance_to(p2)
		_turn_t = 0.0
		state = TURN
		v = v
	_apply_pose()


func _turn_back(e_id: int) -> float:
	var e: Dictionary = graph.edges[e_id]
	var v: Dictionary = graph.vertices[e.from]
	if v.get("dead_end", false):
		return 1.0
	var w := 0.0
	for rid in v.roads:
		if rid != e.road:
			w = maxf(w, float(graph.roads[rid].half))
	return clampf(w + 1.5, 3.0, 9.0)


func _choose(opts: Array) -> int:
	if opts.size() == 1:
		return 0
	# Prefer going straight; busier roads for buses.
	var cur := graph.edge_dir(edge, graph.edges[edge].len)
	var w: Array = []
	var tot := 0.0
	for o in opts:
		var nd := graph.edge_dir(o, 0.0)
		var straight := cur.dot(nd)
		var x := 1.0 + maxf(0.0, straight) * 2.0
		if is_bus: x *= 1.0 + float(graph.edges[o].priority)
		w.append(x)
		tot += x
	var r := randf() * tot
	for k in opts.size():
		r -= w[k]
		if r <= 0.0:
			return k
	return 0


func _apply_pose() -> void:
	var p: Vector3
	var fwd: Vector3
	if state == TURN:
		var t := clampf(_turn_t, 0.0, 1.0)
		var a: Vector3 = _turn_p[0].lerp(_turn_p[1], t)
		var b: Vector3 = _turn_p[1].lerp(_turn_p[2], t)
		p = a.lerp(b, t)
		fwd = (b - a)
		fwd.y = 0.0
		if fwd.length_squared() < 1e-5:
			fwd = graph.edge_dir(_next, 0.0)
	else:
		var off := _park_offset * _park_t if state in [PARKING, PARKED] else 0.0
		p = graph.lane_point(edge, d, off)
		fwd = graph.edge_dir(edge, d)
	fwd = fwd.normalized()
	var ahead := p + fwd * 1.5
	var behind := p - fwd * 1.5
	# Pitch with the road: heights of the lane ahead and behind.
	if state != TURN:
		ahead.y = graph.lane_point(edge, minf(d + 1.5, graph.edges[edge].len)).y
		behind.y = graph.lane_point(edge, maxf(d - 1.5, 0.0)).y
	var look := ahead - behind
	if look.length_squared() < 1e-4:
		look = fwd
	global_transform = Transform3D(Basis.looking_at(look.normalized(), Vector3.UP), p + Vector3(0, 0.02, 0))
	if body:
		body.global_transform = global_transform


func _spin_wheels(delta: float) -> void:
	var a := speed * delta / maxf(0.2, _wheel_r)
	for w in _wheels:
		w.rotate_object_local(Vector3.RIGHT, -a)


func _set_brake_lights(on: bool) -> void:
	for m in _brake_mats:
		m.material_override = CarModel.light_mat("brake" if on else "tail", on or _lights_on)


func set_lights(on: bool) -> void:
	if on == _lights_on:
		return
	_lights_on = on
	for m in _head_meshes:
		m.material_override = CarModel.light_mat("head", on)
	_set_brake_lights(braking)


func set_head_lamp(on: bool) -> void:
	if on and head_light == null:
		head_light = SpotLight3D.new()
		head_light.light_color = Color(1.0, 0.95, 0.85)
		head_light.light_energy = 3.0
		head_light.spot_range = 28.0
		head_light.spot_angle = 32.0
		head_light.position = Vector3(0, CarModel.dims(cls)[2] * 0.45, -length * 0.5 - 0.1)
		head_light.rotation.x = deg_to_rad(-6.0)
		add_child(head_light)
	if head_light:
		head_light.visible = on


func honk() -> void:
	if _honk_cool > 0.0:
		return
	_honk_cool = 6.0
	if _honk and _honk.is_inside_tree():
		_honk.play()
	say(["Come on!", "Move!", "Hey!", "Seriously?", "Let's go!"][randi() % 5], 2.0)


## Stop and wait (stop sign, giving way) for `secs` seconds.
func hold(secs: float) -> void:
	if state == DRIVE:
		state = WAIT
		_wait_t = secs
		speed = 0.0
		yielded_edge = edge


## Driver reached their destination: pull over to the curb and stop.
func park() -> void:
	if state in [DRIVE] and not is_bus:
		var r: Dictionary = graph.roads[graph.edges[edge].road]
		_park_offset = maxf(1.2, float(r.half) - float(r.lane_w) * 0.5 - width * 0.5 - 0.2)
		_park_t = 0.0
		state = PARKING
		parked_for = 0.0


## The vehicles thread calls this when the player's car hits this one.
func on_hit_by_player(impulse: Vector3) -> void:
	if state == HIT:
		return
	state = HIT
	parked_for = 0.0
	speed *= 0.3
	honk()
	say(["Hey! You hit my car!", "Are you kidding me?!", "Watch where you're going!"][randi() % 3], 3.5)
	hit_by_player.emit(self, impulse)


func say(text: String, secs: float) -> void:
	if bubble == null:
		bubble = Label3D.new()
		bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		bubble.font_size = 40
		bubble.pixel_size = 0.006
		bubble.outline_size = 10
		bubble.modulate = Color(1, 1, 1)
		bubble.position = Vector3(0, CarModel.dims(cls)[2] + 0.7, 0)
		bubble.no_depth_test = false
		add_child(bubble)
	bubble.text = text
	bubble.visible = true
	var tw := create_tween()
	tw.tween_interval(secs)
	tw.tween_callback(func(): if is_instance_valid(bubble): bubble.visible = false)


func info() -> Dictionary:
	return {"class": cls, "color": color.to_html(false), "plate": plate, "driver": driver, "driver_name": driver_name,
		"speed": speed, "state": ["drive", "turn", "wait", "parking", "parked", "hit"][state], "bus": is_bus}
