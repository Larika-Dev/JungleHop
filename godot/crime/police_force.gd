## The police on the street: foot patrols that walk beats (more downtown and at night), units
## that respond to Law's dispatches, sightings that drive the wanted level, bystanders who phone
## in your location, traffic enforcement (speeding, red lights, DUI, stolen cars) and traffic stops
## with a ticket. Added to the world by Law on GameState.world_ready.
##
## Officers are real (group "police"), so Law stops simulating sightings and listens to them:
## police_saw_player / police_lost_player / police_contact.
extends Node3D

const Officer = preload("res://crime/officer.gd")
const RoadNet = preload("res://crime/road_net.gd")

const MAX_PATROL := 6
const MAX_RESPONDERS := 8
const SPAWN_MIN := 55.0
const SPAWN_MAX := 110.0
const DESPAWN := 190.0
const SIGHT_DAY := 30.0
const SIGHT_NIGHT := 18.0
const LOSE_AFTER := 6.0           # real seconds with no officer seeing the player
const REPORT_COOLDOWN := 20.0
const PULLOVER_SECONDS := 15.0
const DOWNTOWN := Vector2(-60, -30)
const DOWNTOWN_R := 330.0

var law: Node
var roads := RoadNet.new()
var officers: Array = []
var rng := RandomNumberGenerator.new()
var _badge := 0
var _sight_acc := 0.0
var _patrol_acc := 0.0
var _civ_acc := 0.0
var _traffic_acc := 0.0
var _seeing := false
var _last_seen_real := -999.0
var _last_saw_call := -999.0
var _last_report := -999.0
var _t := 0.0
## Traffic stop: {officer, violations: [ids], fine, started, stopped_t, phase: "signal"|"walk"|"ticket"}
var stop: Dictionary = {}
var _last_ticket_t := -999.0
var _red_watch := {}               # intersection index -> previous distance (for crossing detection)
var _stolen_flagged := {}
var _prev_car_pos := Vector3.ZERO


func _ready() -> void:
	rng.randomize()
	law = get_node_or_null("/root/Law")
	roads.setup(CityData.labels.get("roads", []) if CityData.labels is Dictionary else [])
	if law and law.has_signal("police_dispatched"):
		law.police_dispatched.connect(_on_dispatched)
	if law and law.has_signal("arrested"):
		law.arrested.connect(func(_b): _stand_down())


func _physics_process(delta: float) -> void:
	_t += delta
	var p := GameState.get_player()
	if law == null or p == null:
		return
	if GameClock.paused:
		return
	var pp := p.global_position
	var wanted := int(law.wanted())
	_sight_acc += delta
	if _sight_acc >= 0.25:
		_sight_acc = 0.0
		_update_sight(pp, wanted)
	for o in officers.duplicate():
		if not is_instance_valid(o):
			officers.erase(o)
			continue
		var d: float = o.dist_to(pp)
		_assign(o, pp, wanted)
		if o.step(delta, pp) == "contact":
			if wanted > 0 or not law.warrant.is_empty():
				law.police_contact(o)
		o.set_lod_for(d)
		if d > DESPAWN and o.state in ["patrol", "idle", "leave", "search"] or o.leave_done():
			_remove(o)
	_patrol_acc += delta
	if _patrol_acc >= 1.5:
		_patrol_acc = 0.0
		_keep_patrols(pp)
	_civ_acc += delta
	if _civ_acc >= 2.0:
		_civ_acc = 0.0
		if wanted > 0:
			_bystander_reports(pp)
	_traffic_acc += delta
	if _traffic_acc >= 0.25:
		_traffic_acc = 0.0
		_traffic(pp, 0.25)
	if not stop.is_empty():
		_update_stop(pp, delta)


# --------------------------------------------------------------------------------------------
# Sightings
# --------------------------------------------------------------------------------------------

func sight_range() -> float:
	var night := GameClock.hour >= 20 or GameClock.hour < 6
	var vis := float(law.call("_visibility")) if law.has_method("_visibility") else 1.0
	return (SIGHT_NIGHT if night else SIGHT_DAY) * clampf(vis, 0.12, 1.2)


func _update_sight(pp: Vector3, wanted: int) -> void:
	var rng_m := sight_range()
	var any := false
	for o in officers:
		if not is_instance_valid(o):
			continue
		o.sees_player = o.can_see(pp, rng_m if o.state != "chase" else rng_m * 1.4)
		if o.sees_player:
			o.last_seen_t = _t
			any = true
	if any:
		_last_seen_real = _t
	var has_warrant: bool = not law.warrant.is_empty()
	if any and (wanted > 0 or has_warrant):
		# Recognizing a wanted face takes a moment unless already chasing.
		if wanted > 0 or rng.randf() < 0.08:
			if not _seeing or _t - _last_saw_call > 2.0:
				_last_saw_call = _t
				law.police_saw_player(_first_seer())
			_seeing = true
	elif _seeing and _t - _last_seen_real > LOSE_AFTER:
		_seeing = false
		if wanted > 0:
			law.police_lost_player(null)


func _first_seer() -> Node:
	for o in officers:
		if is_instance_valid(o) and o.sees_player:
			return o
	return null


func _assign(o: Node3D, pp: Vector3, wanted: int) -> void:
	if not stop.is_empty() and stop.get("officer") == o:
		return
	if wanted > 0:
		o.run_speed = 3.6 + 0.12 * wanted
		if _seeing and (o.sees_player or o.dist_to(pp) < 70.0):
			o.state = "chase"
		elif o.state == "chase":
			o.set_state("search", law.police.last_known)
		elif o.role == "responder" and o.state not in ["respond", "search"]:
			o.set_state("respond", law.police.last_known)
		elif o.role == "patrol" and o.state == "patrol" and o.dist_to(law.police.last_known) < 120.0:
			o.set_state("respond", law.police.last_known)
	else:
		if o.state in ["chase", "respond", "search"]:
			if o.role == "responder":
				o.set_state("leave")
			else:
				o.state = "patrol"


func _on_dispatched(stars: int, units: int, _kind: String, pos: Vector3, eta: int) -> void:
	if stars <= 0:
		return
	var responders := officers.filter(func(o): return is_instance_valid(o) and o.role == "responder").size()
	var want := mini(units, MAX_RESPONDERS) - responders
	var at := pos if pos != Vector3.ZERO else GameState.get_player().global_position
	for i in want:
		# Units arrive over the response time, from just outside the player's view.
		var delay := clampf(float(eta) * 0.6, 0.5, 6.0) + i * 0.7
		get_tree().create_timer(delay).timeout.connect(func():
			if law.wanted() > 0:
				var o := _spawn(_spawn_point(at, 32.0, 48.0), "responder")
				if o:
					o.set_state("respond", law.police.last_known))


func _stand_down() -> void:
	_seeing = false
	stop = {}
	for o in officers:
		if is_instance_valid(o):
			o.set_state("leave" if o.role == "responder" else "patrol")


# --------------------------------------------------------------------------------------------
# Patrols
# --------------------------------------------------------------------------------------------

func patrol_target(pp: Vector3) -> int:
	var downtown := Vector2(pp.x, pp.z).distance_to(DOWNTOWN) < DOWNTOWN_R
	var night := GameClock.hour >= 20 or GameClock.hour < 3
	var n := 2
	if downtown:
		n = 4 if not night else 6
	elif GameClock.hour >= 1 and GameClock.hour < 6:
		n = 1
	return mini(n, MAX_PATROL)


func _keep_patrols(pp: Vector3) -> void:
	var patrols := officers.filter(func(o): return is_instance_valid(o) and o.role == "patrol").size()
	if patrols >= patrol_target(pp):
		return
	var at := _spawn_point(pp, SPAWN_MIN, SPAWN_MAX)
	var o := _spawn(at, "patrol")
	if o == null:
		return
	o.beat = roads.beat_near(at, rng)
	o.beat_i = 0
	o.state = "patrol"
	# Patrols walk in pairs downtown.
	if patrol_target(pp) >= 4 and patrols + 1 < patrol_target(pp):
		var o2 := _spawn(at + Vector3(1.2, 0, 0.8), "patrol")
		if o2:
			o2.beat = o.beat.map(func(v): return v + Vector3(1.2, 0, 0.8))
			o2.state = "patrol"


func _spawn_point(center: Vector3, rmin: float, rmax: float) -> Vector3:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var best := center + Vector3(rmin, 0, 0)
	for _i in 12:
		var a := rng.randf() * TAU
		var r := rng.randf_range(rmin, rmax)
		var p := center + Vector3(cos(a) * r, 0, sin(a) * r)
		var n := roads.nearest(p)
		if not n.is_empty():
			var c: Vector2 = n.point
			var off: Vector2 = (n.dir as Vector2).orthogonal() * (5.5 if rng.randf() < 0.5 else -5.5)
			p = Vector3(c.x + off.x, center.y, c.y + off.y)
		best = p
		# Prefer spots behind the camera so officers don't pop in on screen.
		if cam == null or cam.is_position_behind(p + Vector3.UP):
			return p
	return best


func _spawn(at: Vector3, role: String) -> Node3D:
	if officers.size() >= MAX_PATROL + MAX_RESPONDERS:
		return null
	var o: Node3D = Officer.new()
	_badge += 1
	o.badge = _badge
	o.role = role
	o.name = "Officer%d" % _badge
	add_child(o)
	o.global_position = at
	officers.append(o)
	return o


func _remove(o: Node3D) -> void:
	officers.erase(o)
	if stop.get("officer") == o:
		stop = {}
	o.queue_free()


func clear() -> void:
	for o in officers:
		if is_instance_valid(o):
			o.queue_free()
	officers.clear()
	stop = {}


# --------------------------------------------------------------------------------------------
# Bystanders
# --------------------------------------------------------------------------------------------

func _bystander_reports(pp: Vector3) -> void:
	if _t - _last_report < REPORT_COOLDOWN:
		return
	var space := get_world_3d().direct_space_state
	for n in get_tree().get_nodes_in_group("npc"):
		if not (n is Node3D) or n.is_in_group("police"):
			continue
		var d := (n as Node3D).global_position.distance_to(pp)
		if d > 16.0:
			continue
		var q := PhysicsRayQueryParameters3D.create((n as Node3D).global_position + Vector3.UP * 1.6, pp + Vector3.UP * 1.2, 1)
		if not space.intersect_ray(q).is_empty():
			continue
		var lawful := float((n.get("traits") as Dictionary).get("lawful", 0.5)) if n.get("traits") is Dictionary else 0.5
		if rng.randf() < 0.2 + 0.4 * lawful:
			_last_report = _t
			law.civilian_report(pp, str(n.get("npc_id")) if n.get("npc_id") != null else "")
			if n.has_method("face_toward"):
				n.face_toward(pp)
			return


# --------------------------------------------------------------------------------------------
# Traffic enforcement
# --------------------------------------------------------------------------------------------

func player_car() -> Node:
	var v := get_node_or_null("/root/Vehicles")
	if v and v.has_method("current_car"):
		var c = v.current_car()
		if c:
			return c
	for c in get_tree().get_nodes_in_group("vehicle"):
		if c.has_method("is_player_driving") and c.is_player_driving():
			return c
	return null


func car_speed(c: Node) -> float:
	if c.has_method("speed_mps"):
		return float(c.speed_mps())
	if "linear_velocity" in c:
		return (c.linear_velocity as Vector3).length()
	return 0.0


## Officers or a camera that can see a spot (traffic violations need a witness).
func witnessed_by(pos: Vector3, cam_ok := false) -> Node:
	for o in officers:
		if is_instance_valid(o) and o.can_see(pos, 50.0):
			return o
	return self if cam_ok else null


func _traffic(pp: Vector3, dt: float) -> void:
	var c := player_car()
	if c == null or not (c is Node3D):
		_red_watch.clear()
		return
	var cp: Vector3 = (c as Node3D).global_position
	var spd := car_speed(c)
	var wanted := int(law.wanted())
	# Stolen car: an officer who reads the plate up close calls it in.
	if bool(c.get("stolen")) and not _stolen_flagged.has(c.get_instance_id()):
		for o in officers:
			if is_instance_valid(o) and o.dist_to(cp) < 18.0 and o.can_see(cp, 18.0):
				_stolen_flagged[c.get_instance_id()] = true
				law.commit("car_theft", {"position": cp, "witnesses": [{"id": "", "kind": "police", "distance": 10.0, "node": o, "can_see": true, "alertness": 1.0}]})
				break
	if wanted > 0 or not stop.is_empty() or _t - _last_ticket_t < 30.0:
		return
	var violations: Array[String] = []
	# Speeding: 10% over the posted limit, plus a little slack.
	var limit := roads.limit_at(cp)
	if spd > limit * 1.1 + 1.5:
		var w := witnessed_by(cp, false)
		if w:
			violations.append("speeding")
	# Red lights: crossing a signalized intersection on red, faster than walking pace.
	var k := roads.nearest_intersection(cp, 14.0)
	if k >= 0:
		var ix: Vector2 = roads.intersections[k].pos
		var d := ix.distance_to(Vector2(cp.x, cp.z))
		var prev: float = _red_watch.get(k, 999.0)
		_red_watch[k] = d
		if d < 3.5 and prev >= 3.5 and spd > 3.0:
			# Which of the two crossing roads is the car traveling along?
			var mv := Vector2(cp.x - _prev_car_pos.x, cp.z - _prev_car_pos.z)
			var ra := int(roads.intersections[k].a)
			var rb := int(roads.intersections[k].b)
			var ri := ra
			if mv.length() > 0.01 and absf(roads.dir_on(rb, cp).dot(mv.normalized())) > absf(roads.dir_on(ra, cp).dot(mv.normalized())):
				ri = rb
			if true:
				if roads.signal_for(k, ri, GameClock.total_minutes) == "red":
					var cam: bool = roads.intersections[k].camera
					var w := witnessed_by(cp, cam)
					if w == self:
						# Red-light camera: ticket in the mail, no stop.
						_mail_ticket("red_light", cp)
					elif w:
						violations.append("red_light")
	else:
		_red_watch.clear()
	_prev_car_pos = cp
	# Drunk driving: blood alcohol from drinks (Law tracks it).
	if float(law.get("bac")) >= 0.08 and spd > 2.0:
		for o in officers:
			if is_instance_valid(o) and o.dist_to(cp) < 25.0 and o.can_see(cp, 25.0) and rng.randf() < 0.25 * dt * 4.0:
				violations.append("drunk_driving")
				break
	if not violations.is_empty():
		start_stop(violations, cp)


func _mail_ticket(crime_id: String, pos: Vector3) -> void:
	_last_ticket_t = _t
	var fine := float(law.Catalog.find(crime_id).get("fine", 100))
	law.unpaid_fines += fine
	law.record.add_conviction(crime_id, law.call("_now"))
	law.call("_publish")
	UI.notify("Flash! A traffic camera caught you running a red light. $%d ticket in the mail." % int(fine), 5.0)
	law.citation_issued.emit(crime_id, fine, false)


## Begin a traffic stop: the nearest officer signals you to pull over.
func start_stop(violations: Array, at: Vector3) -> void:
	var o: Node3D = null
	var bd := 1e9
	for x in officers:
		if is_instance_valid(x) and x.dist_to(at) < bd:
			bd = x.dist_to(at)
			o = x
	if o == null or bd > 80.0:
		o = _spawn(_spawn_point(at, 18.0, 26.0), "traffic")
	if o == null:
		return
	var fine := 0.0
	for v in violations:
		fine += float(law.Catalog.find(v).get("fine", 100))
	stop = {"officer": o, "violations": violations, "fine": fine, "started": _t, "stopped_t": -1.0, "phase": "signal"}
	o.set_state("approach")
	UI.notify("Police lights behind you: PULL OVER and stop within %d seconds." % int(PULLOVER_SECONDS), 5.0)
	law.police_event.emit("pullover")


func _update_stop(pp: Vector3, _delta: float) -> void:
	var o: Node3D = stop.get("officer")
	if o == null or not is_instance_valid(o):
		stop = {}
		return
	var c := player_car()
	var spd := car_speed(c) if c else 0.0
	match str(stop.phase):
		"signal":
			if spd < 1.0:
				if float(stop.stopped_t) < 0.0:
					stop.stopped_t = _t
				elif _t - float(stop.stopped_t) > 1.5:
					stop.phase = "walk"
					if c and c.has_method("force_stop"):
						c.force_stop(true)
					UI.notify("The officer walks up to your window.")
			else:
				stop.stopped_t = -1.0
			if str(stop.phase) == "signal" and _t - float(stop.started) > PULLOVER_SECONDS:
				_flee_stop()
		"walk":
			o.set_state("approach")
			if spd > 3.0:
				_flee_stop()
			elif o.dist_to(pp) < 3.0 or _t - float(stop.started) > PULLOVER_SECONDS + 25.0:
				stop.phase = "ticket"
				_open_ticket()


func _flee_stop() -> void:
	var o: Node3D = stop.get("officer")
	var c := player_car()
	if c and c.has_method("force_stop"):
		c.force_stop(false)
	stop = {}
	UI.notify("You didn't stop. Now they're chasing you.")
	var w: Array = []
	if o and is_instance_valid(o):
		w = [{"id": "", "kind": "police", "distance": 10.0, "node": o, "can_see": true, "alertness": 1.0}]
	law.commit("evading_police", {"witnesses": w})


func _open_ticket() -> void:
	var panel: Control = load("res://crime/ui/ticket_panel.gd").new()
	panel.setup(self, stop.duplicate())
	UI.open_panel(panel)


## Ticket panel result: "pay" | "sign" | "talk" | "bribe" | "flee".
func resolve_stop(choice: String, talked_down := false) -> void:
	var o: Node3D = stop.get("officer")
	var vio: Array = stop.get("violations", [])
	var c := player_car()
	if c and c.has_method("force_stop"):
		c.force_stop(false)
	_last_ticket_t = _t
	match choice:
		"pay", "sign":
			for v in vio:
				var fine := float(law.Catalog.find(v).get("fine", 100))
				var paid: bool = choice == "pay" and law.call("_spend", fine, "Ticket: " + str(law.Catalog.find(v).name))
				if not paid:
					law.unpaid_fines += fine
				var entry: Dictionary = law.record.add_conviction(v, law.call("_now"))
				law.convicted.emit(entry)
				law.citation_issued.emit(v, fine, paid)
			# A DUI is not a ticket: it's an arrest.
			if "drunk_driving" in vio:
				law.charges.append("drunk_driving")
				law.call("_arrest", true)
			law.call("_publish")
		"talk":
			if talked_down:
				UI.notify("\"Slow down out there.\" You get off with a warning.")
				if law.get("record") and law.record.has_method("note_warning"):
					law.record.note_warning(law.call("_now"))
			else:
				resolve_stop("sign")
				return
		"bribe":
			law.commit("bribery", {"victim_node": o})
		"flee":
			_flee_stop()
			return
	stop = {}
	if o and is_instance_valid(o):
		o.state = "patrol" if o.role == "patrol" else "leave"
		if o.role == "traffic":
			o.set_state("leave")
