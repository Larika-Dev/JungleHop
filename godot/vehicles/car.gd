class_name Car
extends VehicleBody3D
## A drivable car built from a VehicleCatalog model and a record from the Vehicles database
## (or a throwaway record for ambient and showroom cars). Group "vehicle".
##
## Contract other systems read (see vehicles/INTERFACES.md):
##   is_player_driving(), speed_mps(), plate, stolen, owned_by_player, record_id, force_stop(on)
##   signals player_entered / player_exited / damaged(amount, part) / crashed(other, impact_mps)

signal player_entered
signal player_exited
signal damaged(amount: float, part: String)
signal crashed(other: Node, impact_mps: float)

const LAYER := 8          # collision layer 4 ("npc"): the player bumps into it, ground rays ignore it
const STEER_MAX := 0.55
const MPH := 2.23694

var rec: Dictionary = {}
var model: Dictionary = {}
var record_id := ""
var plate := ""
var stolen := false
var owned_by_player := false
var locked := true
## Showroom / display cars: no engine, no theft, actions come from the dealership.
var display := false
## Optional Callable(car, actor) -> Array[Dictionary] and Callable(car, id, actor) for custom menus.
var action_provider: Callable
var action_handler: Callable

var driver: Node3D = null
var throttle := 0.0
var brake_in := 0.0
var handbrake := false
var lights_on := false
var _forced_stop := false
var _engine_on := false
var _body: Node3D
var _body_mesh: MeshInstance3D
var _paint: ShaderMaterial
var _head: StandardMaterial3D
var _tail: StandardMaterial3D
var _wheels: Array[VehicleWheel3D] = []
var _beams: Array[SpotLight3D] = []
var _smoke: CPUParticles3D
var _cam_pivot: Node3D
var _cam_arm: SpringArm3D
var camera: Camera3D
var _cam_yaw := 0.0
var _cam_pitch := -0.18
var _cam_idle := 0.0
var _first_person := false
var _prev_v := Vector3.ZERO
var _seat_z := 0.0
var _belt := 1.0
var _last_hit_t := -10.0
var _pending_hit := {}
var _horn: AudioStreamPlayer3D
var _engine_snd: AudioStreamPlayer3D
var _engine_pb: AudioStreamGeneratorPlayback
var _phase := 0.0
var _dist_acc := 0.0


func _init() -> void:
	add_to_group("vehicle")


## Build from a record: {model, color, finish, wheels, rim, tint, plate, fuel, body, engine, tires, dents, upgrades}.
func setup(r: Dictionary) -> void:
	rec = r
	record_id = str(r.get("id", ""))
	plate = str(r.get("plate", ""))
	stolen = bool(r.get("stolen_by_player", false))
	owned_by_player = bool(r.get("owned", false))
	locked = bool(r.get("locked", not owned_by_player))
	model = VehicleCatalog.get_model(str(r.get("model", "")))
	name = "Car_%s" % (record_id if record_id != "" else str(get_instance_id()))
	collision_layer = LAYER
	collision_mask = 1 | 2 | 8
	mass = float(model.mass)
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 0.38, 0.05)
	contact_monitor = true
	max_contacts_reported = 4
	continuous_cd = true
	can_sleep = true
	linear_damp = 0.05
	angular_damp = 0.6
	body_entered.connect(_on_body_entered)
	rebuild_body()
	_add_collision()
	_add_wheels()
	_add_lights()
	_add_audio()
	var it := CarInteractable.new()
	it.name = "Interact"
	add_child(it)
	_apply_condition()


func rebuild_body() -> void:
	if _body:
		_body.queue_free()
	_body = CarMesh.build(model, VehicleCatalog.color_of(str(rec.get("color", "Silver"))),
		str(rec.get("finish", "gloss")), int(rec.get("upgrades", {}).get("tint", 0)), plate)
	add_child(_body)
	_paint = _body.get_meta("paint_mat")
	_head = _body.get_meta("head_mat")
	_tail = _body.get_meta("tail_mat")
	_seat_z = float(_body.get_meta("seat_z"))
	_belt = float(_body.get_meta("belt"))
	_body_mesh = _body.get_node("Body")
	for d in rec.get("dents", []):
		_dent_mesh(Vector3(d[0], d[1], d[2]), float(d[3]))
	if not _wheels.is_empty():
		for w in _wheels:
			for c in w.get_children():
				c.queue_free()
			w.add_child(CarMesh.wheel(w.wheel_radius, 0.22, str(rec.get("wheels", "steel")), _rim_color()))
	_apply_condition()


func _rim_color() -> Color:
	var rc = rec.get("rim", "Silver")
	return VehicleCatalog.color_of(str(rc))


func _add_collision() -> void:
	var L := float(model.len)
	var W := float(model.wid)
	var clear := float(_body.get_meta("sill")) + 0.04
	# Lower body as a hull whose underside is chamfered up at the bumpers, so the car rides up
	# over curbs and driveway lips like a real car instead of stopping dead against them.
	var lower := CollisionShape3D.new()
	var hx := (W - 0.04) * 0.5
	var hz := (L - 0.04) * 0.5
	var bot := clear + 0.04
	var nose := minf(_belt - 0.05, maxf(bot + 0.18, 0.38))
	var inset := minf(0.75, hz * 0.4)
	var pts := PackedVector3Array()
	for sx in [-hx, hx]:
		pts.append(Vector3(sx, _belt, -hz))
		pts.append(Vector3(sx, _belt, hz))
		pts.append(Vector3(sx, nose, -hz))
		pts.append(Vector3(sx, nose, hz))
		pts.append(Vector3(sx, bot, -hz + inset))
		pts.append(Vector3(sx, bot, hz - inset))
	var hull := ConvexPolygonShape3D.new()
	hull.points = pts
	lower.shape = hull
	add_child(lower)
	var roof := float(_body.get_meta("roof"))
	var cab: Vector2 = _body.get_meta("cabin")
	var upper := CollisionShape3D.new()
	var u := BoxShape3D.new()
	u.size = Vector3(W - 0.3, roof - _belt, (cab.y - cab.x) * 0.8)
	upper.shape = u
	upper.position = Vector3(0, (roof + _belt) * 0.5, (cab.x + cab.y) * 0.5)
	add_child(upper)


func _add_wheels() -> void:
	var r := float(_body.get_meta("wheel_radius"))
	var wb := float(_body.get_meta("wheel_base"))
	var tr := float(_body.get_meta("track"))
	var grip := float(model.get("grip", 1.0)) * (1.0 + 0.1 * _upgrade("suspension"))
	for i in 4:
		var front := i < 2
		var w := VehicleWheel3D.new()
		w.name = ["WheelFL", "WheelFR", "WheelRL", "WheelRR"][i]
		w.position = Vector3(tr if i % 2 == 0 else -tr, r + 0.13, wb * 0.5 if front else -wb * 0.5)
		w.wheel_radius = r
		w.wheel_rest_length = 0.16
		w.suspension_travel = 0.22
		w.suspension_stiffness = 42.0 + 8.0 * _upgrade("suspension")
		w.suspension_max_force = float(model.mass) * 9.81 * 1.8
		w.damping_compression = 0.9
		w.damping_relaxation = 1.1
		w.wheel_friction_slip = 2.6 * grip
		w.wheel_roll_influence = 0.08
		w.use_as_steering = front
		w.use_as_traction = not front if model.style in ["muscle", "sports", "pickup", "coupe"] else front
		w.add_child(CarMesh.wheel(r, 0.22, str(rec.get("wheels", "steel")), _rim_color()))
		add_child(w)
		_wheels.append(w)


func _add_lights() -> void:
	var L := float(model.len)
	var W := float(model.wid)
	for side in [-1.0, 1.0]:
		var sl := SpotLight3D.new()
		sl.position = Vector3(side * W * 0.33, 0.7, L * 0.5 + 0.05)
		sl.rotation = Vector3(deg_to_rad(-6), PI, 0)   # SpotLight shines along -Z; car front is +Z
		sl.spot_range = 38.0
		sl.spot_angle = 32.0
		sl.light_energy = 3.0
		sl.light_color = Color(1.0, 0.95, 0.85)
		sl.shadow_enabled = false
		sl.visible = false
		add_child(sl)
		_beams.append(sl)
	_smoke = CPUParticles3D.new()
	_smoke.position = Vector3(0, 0.9, L * 0.38)
	_smoke.amount = 24
	_smoke.lifetime = 2.2
	_smoke.direction = Vector3.UP
	_smoke.spread = 25.0
	_smoke.initial_velocity_min = 0.6
	_smoke.initial_velocity_max = 1.4
	_smoke.gravity = Vector3(0, 0.4, 0)
	_smoke.scale_amount_min = 0.4
	_smoke.scale_amount_max = 1.1
	var q := QuadMesh.new()
	q.size = Vector2(0.6, 0.6)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.2, 0.2, 0.2, 0.45)
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	q.material = sm
	_smoke.mesh = q
	_smoke.emitting = false
	add_child(_smoke)


func _add_audio() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_engine_snd = AudioStreamPlayer3D.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.15
	_engine_snd.stream = gen
	_engine_snd.unit_size = 6.0
	_engine_snd.max_distance = 60.0
	_engine_snd.volume_db = -14.0
	if AudioServer.get_bus_index("SFX") >= 0:
		_engine_snd.bus = "SFX"
	add_child(_engine_snd)


# ------------------------------------------------------------------------------------------ state
func is_player_driving() -> bool:
	return driver != null and driver.is_in_group("player")


func speed_mps() -> float:
	return linear_velocity.length()


func speed_mph() -> float:
	return linear_velocity.length() * MPH


func forward_speed() -> float:
	return linear_velocity.dot(global_transform.basis.z)


func force_stop(on: bool) -> void:
	_forced_stop = on


func _upgrade(k: String) -> int:
	return int(rec.get("upgrades", {}).get(k, 0))


func fuel_fraction() -> float:
	if VehicleCatalog.is_electric(str(rec.get("model", ""))):
		return clampf(float(rec.get("fuel", 1.0)), 0.0, 1.0)
	return clampf(float(rec.get("fuel", 1.0)), 0.0, 1.0)


func condition() -> float:
	return clampf((float(rec.get("body", 100.0)) * 0.4 + float(rec.get("engine", 100.0)) * 0.6) / 100.0, 0.0, 1.0)


func is_wrecked() -> bool:
	return float(rec.get("engine", 100.0)) <= 0.0


# ------------------------------------------------------------------------------------------ enter / exit
func enter(p: Node3D) -> void:
	if driver != null:
		return
	driver = p
	_engine_on = not is_wrecked() and fuel_fraction() > 0.0
	freeze = false
	sleeping = false
	if p.has_method("set_input_enabled"):
		p.set_input_enabled(false)
	p.visible = false
	p.process_mode = Node.PROCESS_MODE_DISABLED
	if p is CollisionObject3D:
		p.set_meta("veh_layer", p.collision_layer)
		p.set_meta("veh_mask", p.collision_mask)
		p.collision_layer = 0
		p.collision_mask = 0
	_make_camera()
	_cam_yaw = 0.0
	player_entered.emit()


func exit_car() -> bool:
	if driver == null:
		return false
	if speed_mps() > 4.0:
		UI.notify("Slow down to get out.")
		return false
	var p := driver
	var W := float(model.wid)
	var spots := [Vector3(W * 0.5 + 0.7, 0.1, _seat_z), Vector3(-W * 0.5 - 0.7, 0.1, _seat_z),
		Vector3(0, 0.2, float(model.len) * 0.5 + 0.9), Vector3(0, 0.2, -float(model.len) * 0.5 - 0.9)]
	var out: Vector3 = global_transform * spots[0]
	var space := get_world_3d().direct_space_state
	for s in spots:
		var wp: Vector3 = global_transform * s
		var q := PhysicsShapeQueryParameters3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.3
		cap.height = 1.6
		q.shape = cap
		q.transform = Transform3D(Basis.IDENTITY, wp + Vector3.UP * 0.95)
		q.collision_mask = 1 | 8
		if space.intersect_shape(q, 1).is_empty():
			out = wp
			break
	driver = null
	throttle = 0.0
	brake_in = 1.0
	_engine_on = false
	p.process_mode = Node.PROCESS_MODE_INHERIT
	p.visible = true
	if p is CollisionObject3D and p.has_meta("veh_layer"):
		p.collision_layer = p.get_meta("veh_layer")
		p.collision_mask = p.get_meta("veh_mask")
	if p.has_method("teleport"):
		p.teleport(out, global_rotation.y)
	else:
		p.global_position = out
	if p.has_method("set_input_enabled"):
		p.set_input_enabled(not UI.is_panel_open())
	if p.get("camera") is Camera3D:
		p.camera.make_current()
	_drop_camera()
	_set_brake_lights(false)
	player_exited.emit()
	return true


func _make_camera() -> void:
	if _cam_pivot:
		return
	_cam_pivot = Node3D.new()
	_cam_pivot.top_level = true
	add_child(_cam_pivot)
	_cam_arm = SpringArm3D.new()
	_cam_arm.spring_length = 4.2 + float(model.len) * 0.55
	_cam_arm.collision_mask = 1
	_cam_arm.margin = 0.2
	_cam_arm.add_excluded_object(get_rid())
	_cam_pivot.add_child(_cam_arm)
	camera = Camera3D.new()
	camera.fov = Settings.fov if "fov" in Settings else 70.0
	camera.far = Settings.view_distance if "view_distance" in Settings else 1500.0
	camera.near = 0.05
	_cam_arm.add_child(camera)
	camera.make_current()
	_cam_pivot.global_position = global_position + Vector3.UP * 1.5


func _drop_camera() -> void:
	if _cam_pivot:
		_cam_pivot.queue_free()
	_cam_pivot = null
	_cam_arm = null
	camera = null


# ------------------------------------------------------------------------------------------ input
func _unhandled_input(event: InputEvent) -> void:
	if not is_player_driving() or UI.is_panel_open():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var s := (Settings.mouse_sensitivity if "mouse_sensitivity" in Settings else 0.3) * 0.01
		_cam_yaw -= event.relative.x * s
		_cam_pitch = clampf(_cam_pitch - event.relative.y * s, -0.9, 0.35)
		_cam_idle = 0.0
	elif event.is_action_pressed("interact"):
		var v := get_node_or_null("/root/Vehicles")
		if v and v.has_method("player_exit_request"):
			v.player_exit_request(self)
		else:
			exit_car()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("toggle_view"):
		_first_person = not _first_person
	elif event.is_action_pressed("veh_lights"):
		lights_on = not lights_on
	elif event.is_action_pressed("veh_horn"):
		_honk()
	elif event.is_action_pressed("map"):
		UI.open_map()
	elif event.is_action_pressed("people") or event.is_action_pressed("life_menu"):
		var v := get_node_or_null("/root/Vehicles")
		if v:
			v.open_vehicle_menu(self)


func _honk() -> void:
	for n in get_tree().get_nodes_in_group("npc"):
		if n is Node3D and n.global_position.distance_to(global_position) < 25.0 and n.has_method("on_honked"):
			n.on_honked(self)


# ------------------------------------------------------------------------------------------ physics
func _physics_process(delta: float) -> void:
	if display:
		return
	var driving := is_player_driving()
	var fwd := forward_speed()
	var top := float(model.top) / 3.6 * (1.0 + 0.05 * _upgrade("engine"))
	if driving and not UI.is_panel_open():
		var acc := Input.get_action_strength("move_forward")
		var dec := Input.get_action_strength("move_back")
		var steer_in := Input.get_axis("move_right", "move_left")
		handbrake = Input.is_action_pressed("jump")
		if dec > 0.1 and fwd > 1.0:
			throttle = 0.0
			brake_in = dec
		elif dec > 0.1:
			throttle = -dec * 0.5
			brake_in = 0.0
		else:
			throttle = acc
			brake_in = 0.0 if acc > 0.05 else 0.04
		var steer_lim := STEER_MAX * lerpf(1.0, 0.28, clampf(absf(fwd) / 35.0, 0.0, 1.0))
		steering = move_toward(steering, steer_in * steer_lim, delta * 2.4)
	elif driver == null:
		throttle = 0.0
		brake_in = 1.0 if not display else 0.0
		steering = move_toward(steering, 0.0, delta)
		handbrake = false
	if _forced_stop or not _engine_on:
		throttle = 0.0
	var health := clampf(float(rec.get("engine", 100.0)) / 100.0, 0.0, 1.0)
	# Catalog power is a per-wheel-pair figure; x1.8 gives believable 0-60 times on Godot's wheels.
	var power := float(model.power) * 1.8 * (1.0 + float(VehicleCatalog.UPGRADES.engine.effect) * _upgrade("engine"))
	power *= lerpf(0.35, 1.0, health)
	var curve := clampf(1.0 - pow(absf(fwd) / top, 2.0), 0.0, 1.0)
	engine_force = throttle * power * (curve if throttle > 0.0 else 1.0)
	var brake_force := float(model.mass) * 0.05 * (1.0 + float(VehicleCatalog.UPGRADES.brakes.effect) * _upgrade("brakes"))
	brake = brake_in * brake_force + (brake_force * 0.6 if _forced_stop else 0.0)
	# Godot's wheel brakes alone are weak on slopes: add a drag toward a stop while braking.
	var v := linear_velocity.length()
	if brake_in > 0.1 and v > 0.3 and driver != null:
		apply_central_force(-linear_velocity / v * float(model.mass) * 4.5 * brake_in * (1.0 + float(VehicleCatalog.UPGRADES.brakes.effect) * _upgrade("brakes")))
	for i in 4:
		var w := _wheels[i]
		var popped: bool = int(rec.get("tires", 15)) & (1 << i) == 0
		var slip := 2.6 * float(model.get("grip", 1.0)) * (0.35 if popped else 1.0)
		if handbrake and i >= 2:
			w.brake = brake_force * 1.4
			slip *= 0.45
		elif i >= 2:
			w.brake = 0.0
		w.wheel_friction_slip = slip
	_set_brake_lights(brake_in > 0.1 and driving)
	if driving:
		_consume(delta)
	_check_impacts()
	_prev_v = linear_velocity


func _process(delta: float) -> void:
	var night := GameClock.hour_f < 6.5 or GameClock.hour_f > 19.0
	var beams := (lights_on or night) and (_engine_on or driver != null)
	for b in _beams:
		b.visible = beams
	if _head:
		_head.emission_energy_multiplier = 2.5 if beams else 0.0
	if _smoke:
		_smoke.emitting = float(rec.get("engine", 100.0)) < 35.0 and not display
	if _cam_pivot and camera:
		_update_camera(delta)
	_feed_engine_audio()


func _update_camera(delta: float) -> void:
	_cam_idle += delta
	if _cam_idle > 1.8:
		_cam_yaw = lerp_angle(_cam_yaw, 0.0, delta * 2.0)
		_cam_pitch = lerpf(_cam_pitch, -0.18, delta * 2.0)
	var target_yaw := global_rotation.y + PI + _cam_yaw
	if _first_person:
		_cam_arm.spring_length = 0.0
		_cam_pivot.global_position = global_transform * Vector3(float(model.wid) * 0.22, _belt + 0.38, _seat_z + 0.15)
		_cam_pivot.global_rotation = Vector3(_cam_pitch * 0.5, global_rotation.y + PI + _cam_yaw, 0)
	else:
		_cam_arm.spring_length = 4.2 + float(model.len) * 0.55
		var want := global_position + Vector3.UP * (float(model.hgt) + 0.4)
		_cam_pivot.global_position = _cam_pivot.global_position.lerp(want, clampf(delta * 12.0, 0.0, 1.0))
		var cur := _cam_pivot.global_rotation
		_cam_pivot.global_rotation = Vector3(_cam_pitch, lerp_angle(cur.y, target_yaw, clampf(delta * 6.0, 0.0, 1.0)), 0)
	if driver:
		driver.global_position = global_position + Vector3.UP * 0.2


func _set_brake_lights(on: bool) -> void:
	if _tail:
		_tail.emission_energy_multiplier = 3.0 if on else (1.2 if _head and _head.emission_energy_multiplier > 0.0 else 0.3)


## Fuel and miles. Fuel is a fraction of the tank (or battery for electric cars).
func _consume(delta: float) -> void:
	var dist := absf(forward_speed()) * delta
	_dist_acc += dist
	rec["miles"] = float(rec.get("miles", 0.0)) + dist / 1609.34
	var elec := VehicleCatalog.is_electric(str(rec.get("model", "")))
	var cap := float(model.get("kwh", 60.0)) if elec else maxf(1.0, float(model.tank))
	var eff := float(model.get("mpkwh", 3.5)) if elec else maxf(5.0, float(model.mpg))
	# Gameplay scale: the city is small, so fuel burns 8x faster than real life, plus idling.
	var units := (dist / 1609.34 / eff) * 8.0 * (1.0 + 0.6 * throttle) + delta * 0.0004 * cap
	rec["fuel"] = maxf(0.0, float(rec.get("fuel", 1.0)) - units / cap)
	if float(rec.fuel) <= 0.0 and _engine_on:
		_engine_on = false
		UI.notify("Out of %s. Push it to a station or call for delivery." % ("charge" if elec else "gas"))
	# Maintenance: wear one point per 25 game miles, faster when overdue.
	rec["service"] = maxf(0.0, float(rec.get("service", 100.0)) - dist / 1609.34 * 4.0)
	if float(rec.service) <= 0.0:
		rec["engine"] = maxf(1.0, float(rec.get("engine", 100.0)) - dist / 1609.34 * 2.0)


func _feed_engine_audio() -> void:
	if _engine_snd == null:
		return
	if not (_engine_on and driver != null):
		if _engine_snd.playing:
			_engine_snd.stop()
		return
	if not _engine_snd.playing:
		_engine_snd.play()
		_engine_pb = _engine_snd.get_stream_playback()
	if _engine_pb == null:
		return
	var rpm := 0.25 + clampf(absf(forward_speed()) / 20.0, 0.0, 1.0) * 0.6 + throttle * 0.25
	var f := 30.0 + rpm * 90.0
	var n := _engine_pb.get_frames_available()
	for i in n:
		_phase = fmod(_phase + f / 22050.0, 1.0)
		var v := (sin(_phase * TAU) * 0.5 + sin(_phase * TAU * 2.0) * 0.3 + (randf() - 0.5) * 0.15) * (0.25 + throttle * 0.25)
		_engine_pb.push_frame(Vector2(v, v))


# ------------------------------------------------------------------------------------------ damage
func _on_body_entered(other: Node) -> void:
	# Judge the hit a couple of frames later by how much horizontal speed it actually took away,
	# so rolling onto a pad, an apron or a curb at speed is not mistaken for a crash.
	if _pending_hit.is_empty():
		_pending_hit = {"other": other, "v": _prev_v, "frames": 2}


func _resolve_pending_hit() -> void:
	if _pending_hit.is_empty():
		return
	_pending_hit.frames -= 1
	if _pending_hit.frames > 0:
		return
	var before: Vector3 = _pending_hit.v
	var other = _pending_hit.other
	_pending_hit = {}
	var dv := before - linear_velocity
	dv.y = 0.0
	var impact := dv.length()
	if other is RigidBody3D:
		# Rammed by another body while slow: judge by the closing speed instead.
		var rel: Vector3 = before - (other as RigidBody3D).linear_velocity
		rel.y = 0.0
		impact = minf(impact, rel.length())
	elif Vector3(before.x, 0, before.z).length() - Vector3(linear_velocity.x, 0, linear_velocity.z).length() < impact * 0.5:
		return
	var t := Time.get_ticks_msec() / 1000.0
	if impact < 3.0 or t - _last_hit_t < 0.4:
		return
	_last_hit_t = t
	_crash(other if is_instance_valid(other) else null, impact)


## Hard decelerations against static geometry (walls, poles) don't always report a new contact.
func _check_impacts() -> void:
	_resolve_pending_hit()
	var dvv := linear_velocity - _prev_v
	dvv.y = 0.0
	var dv := dvv.length()
	var t := Time.get_ticks_msec() / 1000.0
	var ph := Vector3(_prev_v.x, 0, _prev_v.z).length()
	var nh := Vector3(linear_velocity.x, 0, linear_velocity.z).length()
	# Only a real stop counts: physics depenetration can kick a resting car, which is not a crash.
	if dv > 7.0 and ph - nh > dv * 0.5 and t - _last_hit_t > 0.4 and get_contact_count() > 0:
		_last_hit_t = t
		_crash(null, dv)


func _crash(other: Node, impact: float) -> void:
	var armor := 1.0 - float(VehicleCatalog.UPGRADES.armor.effect) * _upgrade("armor")
	var dmg := pow(maxf(0.0, impact - 2.5), 1.35) * 1.6 * armor
	var local_dir := global_transform.basis.inverse() * (-_prev_v.normalized())
	var hit_local := Vector3(local_dir.x * float(model.wid) * 0.5, 0.6, -local_dir.z * float(model.len) * 0.5)
	if _prev_v.length() > 0.5:
		hit_local = (global_transform.basis.inverse() * _prev_v.normalized()) * Vector3(float(model.wid) * 0.5, 0, float(model.len) * 0.5)
		hit_local.y = 0.6
	apply_damage(dmg, hit_local)
	crashed.emit(other, impact)
	var v := get_node_or_null("/root/Vehicles")
	if v and v.has_method("on_car_crash"):
		v.on_car_crash(self, other, impact)


## Damage the car. Body takes most of it, the engine takes it from the front, tyres can pop.
func apply_damage(amount: float, local_point := Vector3.ZERO) -> void:
	if amount <= 0.0:
		return
	var front := local_point.z > float(model.len) * 0.2
	rec["body"] = maxf(0.0, float(rec.get("body", 100.0)) - amount)
	rec["engine"] = maxf(0.0, float(rec.get("engine", 100.0)) - amount * (0.7 if front else 0.25))
	if amount > 12.0 and randf() < 0.25:
		var tires := int(rec.get("tires", 15))
		var idx := (0 if local_point.x > 0.0 else 1) + (0 if local_point.z > 0.0 else 2)
		rec["tires"] = tires & ~(1 << idx)
	if amount > 3.0 and local_point != Vector3.ZERO:
		var dents: Array = rec.get("dents", [])
		var depth := clampf(amount / 60.0, 0.02, 0.22)
		dents.append([snappedf(local_point.x, 0.01), snappedf(local_point.y, 0.01), snappedf(local_point.z, 0.01), snappedf(depth, 0.001)])
		while dents.size() > 14:
			dents.pop_front()
		rec["dents"] = dents
		_dent_mesh(local_point, depth)
	if is_wrecked() and _engine_on:
		_engine_on = false
		UI.notify("The engine died. The car needs a tow and a mechanic.")
	_apply_condition()
	damaged.emit(amount, "engine" if front else "body")


## Push body vertices near a local point inward, so crashes leave visible dents.
func _dent_mesh(p: Vector3, depth: float) -> void:
	if _body_mesh == null or _body_mesh.mesh == null:
		return
	var src := _body_mesh.mesh as ArrayMesh
	var mdt := MeshDataTool.new()
	if mdt.create_from_surface(src, 0) != OK:
		return
	var sc := _body_mesh.scale
	var lp := p / sc
	var radius := (0.55 + depth * 2.0)
	var c := Vector3(0, lp.y, 0)
	for i in mdt.get_vertex_count():
		var v := mdt.get_vertex(i)
		var d := (v * sc).distance_to(p)
		if d < radius:
			var k := 1.0 - d / radius
			var push := (c - v).normalized() * depth * k
			push.y -= depth * 0.3 * k
			mdt.set_vertex(i, v + push / sc)
	var am := ArrayMesh.new()
	mdt.commit_to_surface(am)
	for si in range(1, src.get_surface_count()):
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, src.surface_get_arrays(si))
	var mats := []
	for si in src.get_surface_count():
		mats.append(_body_mesh.get_surface_override_material(si))
	_body_mesh.mesh = am
	for si in mats.size():
		_body_mesh.set_surface_override_material(si, mats[si])


func _apply_condition() -> void:
	if _paint == null:
		return
	var body := float(rec.get("body", 100.0)) / 100.0
	_paint.set_shader_parameter("damage", clampf(1.0 - body, 0.0, 1.0) * 0.9)
	_paint.set_shader_parameter("dirt", clampf(float(rec.get("dirt", 0.15)), 0.0, 1.0))
	for i in _wheels.size():
		var popped: bool = int(rec.get("tires", 15)) & (1 << i) == 0
		var w := _wheels[i]
		for c in w.get_children():
			c.scale = Vector3(1, 0.86, 0.86) if popped else Vector3.ONE


func repair_all() -> void:
	rec["body"] = 100.0
	rec["engine"] = maxf(float(rec.get("engine", 100.0)), 100.0)
	rec["tires"] = 15
	rec["dents"] = []
	rebuild_body()
