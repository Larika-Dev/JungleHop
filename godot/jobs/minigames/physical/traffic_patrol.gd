extends PhysicalMinigame
## Patrol: you're parked by an intersection on your beat. Each car that comes
## through can be clean or breaking the law. Aim the radar gun at it to read
## its speed (and watch the light), flip on your lights over it to pull it
## over, then lay the right citation on your ticket book. Stopping a clean
## driver is a complaint; letting a violator go is a missed call.

const LIMIT := 35
const CITATIONS := ["Speeding", "Red light", "Expired tag", "No headlights"]
const CAR_COLORS := [Color(0.3, 0.4, 0.6), Color(0.75, 0.2, 0.2), Color(0.85, 0.85, 0.82), Color(0.15, 0.15, 0.17), Color(0.4, 0.55, 0.35)]
const LANE_Z := -0.12

var car: Node3D
var car_data: Dictionary = {}   # {speed, light_red, expired, no_lights, violation, plate, driver}
var radar_read := false
var stopped := false
var cited := ""
var light_lamp: MeshInstance3D
var speed_label: Label3D
var _dir := 1.0


func _setup() -> void:
	set_camera(Vector3(0, 1.25, 0.8), Vector3(0, 0, -0.1))
	WorkplaceSet.ground(self, Color("#4E6A30"), Color("#55606A"))  # roadside verge
	add_box(Vector3(1.8, 0.01, 1.2), Color(0.37, 0.5, 0.25), Vector3(0, -0.01, 0))
	add_box(Vector3(1.8, 0.012, 0.3), Color(0.29, 0.29, 0.3), Vector3(0, 0, LANE_Z))  # ASPHALT_AGED
	add_box(Vector3(0.04, 0.012, 0.3), Color(0.93, 0.93, 0.9), Vector3(0.3, 0.001, LANE_Z))  # stop line
	add_box(Vector3(0.03, 0.3, 0.03), Color(0.55, 0.57, 0.59), Vector3(0.36, 0, -0.32))
	light_lamp = add_cylinder(0.025, 0.02, Color(0.1, 0.8, 0.2), Vector3(0.36, 0.3, -0.32))
	add_label("Speed limit %d" % LIMIT, Vector3(-0.6, 0.15, -0.34), 0.022)
	speed_label = add_label("", Vector3(-0.3, 0.32, 0.2), 0.03, null, Color(1, 0.5, 0.4))
	add_box(Vector3(0.22, 0.01, 0.15), Color(0.95, 0.95, 0.9), Vector3(0.55, 0, 0.32))
	add_label("Ticket book", Vector3(0.55, 0.05, 0.42), 0.02)
	add_zone("ticket", Vector3(0.55, 0, 0.32), 0.09)
	add_zone("road", Vector3(0, 0, LANE_Z), 0.9)
	add_item("radar", _tool(Color(0.2, 0.2, 0.22), "Radar"), true, {"tool": "radar"})
	items.radar.node.position = Vector3(-0.45, 0, 0.32)
	items.radar.home = items.radar.node.position
	add_item("lights", _tool(Color(0.2, 0.3, 0.9), "Lights"), true, {"tool": "lights"})
	items.lights.node.position = Vector3(-0.2, 0, 0.32)
	items.lights.home = items.lights.node.position
	for i in CITATIONS.size():
		var pos := Vector3(0.1 + i * 0.12, 0, 0.45)
		add_source("cite_" + CITATIONS[i], pos, _card_maker(CITATIONS[i]), {"citation": CITATIONS[i]})
	add_label("Let it go", Vector3(0.6, 0.06, 0.1), 0.02)
	add_zone("letgo", Vector3(0.6, 0, 0.1), 0.06, {}, Color(0.3, 0.3, 0.3, 1))
	car = Node3D.new()
	world_root.add_child(car)


func _tool(c: Color, label: String) -> Node3D:
	var n := Node3D.new()
	world_root.add_child(n)
	add_box(Vector3(0.06, 0.03, 0.08), c, Vector3.ZERO, n)
	add_label(label, Vector3(0, 0.06, 0), 0.017, n)
	return n


func _card_maker(t: String) -> Callable:
	return func():
		var n := Node3D.new()
		world_root.add_child(n)
		add_box(Vector3(0.1, 0.003, 0.06), Color(1, 0.98, 0.85), Vector3.ZERO, n)
		add_label(t, Vector3(0, 0.02, 0), 0.014, n, Color(0.2, 0.2, 0.2))
		return n


func _new_round() -> void:
	for c in car.get_children():
		c.queue_free()
	for id in items.keys():
		if items[id].data.has("citation") and not items[id].data.has("_source"):
			remove_item(id)
	radar_read = false
	stopped = false
	cited = ""
	_dir = 1.0
	var violation := ""
	var speed := rng.randi_range(LIMIT - 8, LIMIT + 4)
	var red := rng.randf() < 0.45
	var roll := rng.randf()
	if roll < 0.3:
		violation = "Speeding"
		speed = rng.randi_range(LIMIT + 9, LIMIT + 25)
	elif roll < 0.5 and red:
		violation = "Red light"
	elif roll < 0.6:
		violation = "Expired tag"
	elif roll < 0.68:
		violation = "No headlights"
	var c: Color = pick(CAR_COLORS)
	add_box(Vector3(0.22, 0.07, 0.1), c, Vector3.ZERO, car)
	var plate_year := 2026 if violation != "Expired tag" else 2024
	car_data = {"speed": speed, "light_red": red and violation == "Red light", "violation": violation,
		"plate": "%s%s%s-%04d" % [char(65 + rng.randi_range(0, 25)), char(65 + rng.randi_range(0, 25)), char(65 + rng.randi_range(0, 25)), rng.randi_range(0, 9999)],
		"tag": plate_year, "lights_on": violation != "No headlights", "driver": person_name()}
	add_label("%s  tag '%02d" % [car_data.plate, plate_year % 100], Vector3(0, 0.12, 0), 0.016, car)
	if car_data.lights_on:
		add_box(Vector3(0.01, 0.02, 0.08), Color(1, 1, 0.8), Vector3(0.11, 0.03, 0), car)
	car.position = Vector3(-0.9, 0, LANE_Z)
	light_lamp.material_override = mat(Color(0.9, 0.15, 0.1) if car_data.light_red else Color(0.1, 0.8, 0.2))
	speed_label.text = ""
	set_hint("Radar the car, check the light, tag and headlights. Lights on a violator, then lay the right citation. Clean car? Let it go.")


func _car_speed_world() -> float:
	return 0.1 + float(car_data.speed) / 200.0


func _on_hover(id: String, zone: String, delta: float) -> void:
	if not items.has(id) or stopped:
		return
	var p: Vector3 = items[id].node.position
	if items[id].data.get("tool", "") == "radar" and Vector2(p.x - car.position.x, p.z - car.position.z).length() < 0.15:
		radar_read = true
		speed_label.text = "%d mph" % int(car_data.speed)


func _on_drop(id: String, zone: String) -> bool:
	if not items.has(id):
		return false
	var d: Dictionary = items[id].data
	if d.get("tool", "") == "lights":
		var p: Vector3 = items[id].node.position
		if Vector2(p.x - car.position.x, p.z - car.position.z).length() < 0.18 and not stopped:
			stopped = true
			set_hint("Pulled over %s. Lay the citation on the ticket book." % first_name(car_data.driver))
		return false
	if d.has("citation") and zone == "ticket" and stopped:
		cited = d.citation
		remove_item(id)
		_finish()
		return true
	return false


func _finish() -> void:
	var v: String = car_data.violation
	var s := 0.0
	var note := ""
	if v == "":
		s = 1.0 if not stopped else 0.15
		note = "clean driver" + (", complaint filed" if stopped else "")
	elif not stopped:
		s = 0.0
		note = "missed: " + v.to_lower()
	else:
		s = 1.0 if cited == v else 0.35
		note = "cited " + cited.to_lower() + ("" if cited == v else " (was %s)" % v.to_lower())
		if v == "Speeding" and not radar_read:
			s *= 0.5  # no radar reading, it won't hold up
			note += ", no radar"
	finish_round(s * time_factor(10.0), note)


func _phys_process(delta: float) -> void:
	if _waiting_next:
		return
	if stopped:
		car.position.x = move_toward(car.position.x, 0.55, delta * 0.2)
		car.position.z = move_toward(car.position.z, 0.05, delta * 0.2)
		return
	car.position.x += _car_speed_world() * delta * 0.6
	if car.position.x > 0.95:
		_finish()


## Test/automation: let the car leave without acting.
func let_go() -> void:
	if not stopped:
		_finish()


func simulate_round(perfect: bool) -> float:
	var before := scores.size()
	var v: String = car_data.violation
	car.position.x = -0.3
	if perfect:
		if v != "":
			hold_over("radar", "road", 0.2)
			items.radar.node.position = car.position
			_on_hover("radar", "road", 0.1)
			release()
			grab("lights")
			items.lights.node.position = car.position
			release()
			take_to_zone("cite_" + v, "ticket")
		else:
			let_go()
	else:
		if v == "":
			grab("lights")
			items.lights.node.position = car.position
			release()
			take_to_zone("cite_Speeding", "ticket")
		else:
			let_go()
	var s: float = scores[before] if scores.size() > before else 0.0
	_start_round()
	return s
