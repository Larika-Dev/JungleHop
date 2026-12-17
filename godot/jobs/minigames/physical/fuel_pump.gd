extends PhysicalMinigame
## Gas station forecourt: a car pulls up and the driver asks for a grade and
## an amount. Lift the right nozzle, hold it in the filler until the meter
## reads what they asked (the pump clicks off when the tank is full), hang it
## back up, squeegee the bugs off the windshield, then hand over the receipt.

const GRADES := [["Regular 87", 3.19, Color(0.2, 0.55, 0.25)], ["Plus 89", 3.49, Color(0.85, 0.6, 0.15)],
	["Premium 93", 3.79, Color(0.75, 0.15, 0.15)], ["Diesel", 3.69, Color(0.95, 0.85, 0.1)]]
const FLOW_GAL_PER_S := 0.9
const CARS := [["Sedan", Color(0.3, 0.4, 0.6), 14.0], ["Pickup", Color(0.6, 0.6, 0.62), 24.0], ["Hatchback", Color(0.75, 0.2, 0.2), 12.0],
	["Minivan", Color(0.85, 0.85, 0.82), 20.0], ["Work truck", Color(0.95, 0.95, 0.95), 30.0]]

var want: Dictionary = {}   # {grade, dollars (0 = fill), customer, car}
var gallons := 0.0
var space := 0.0            # gallons the tank can still take
var grade_used := -1
var spots_left := 0
var nozzle_back := true
var meter: Label3D
var car_root: Node3D
var _spot_ids: Array = []


func _setup() -> void:
	set_camera(Vector3(0, 1.3, 0.85), Vector3(0, 0, -0.1))
	WorkplaceSet.ground(self, Color("#A6A29A"), Color("#3A3C3E"), 0.6)  # CONCRETE_AGED apron joints
	add_box(Vector3(1.8, 0.01, 1.2), Color(0.74, 0.73, 0.69), Vector3(0, -0.01, 0))  # concrete apron
	add_box(Vector3(0.3, 0.42, 0.14), Color(0.88, 0.88, 0.86), Vector3(-0.62, 0, -0.1))  # pump
	meter = add_label("", Vector3(-0.62, 0.5, -0.02), 0.028, null, Color(0.6, 1, 0.6))
	for i in GRADES.size():
		var hook := Vector3(-0.72 + i * 0.065, 0.0, 0.0)
		add_zone("hook%d" % i, hook, 0.03)
		var n := _nozzle(GRADES[i][2])
		n.position = hook
		add_item("nozzle%d" % i, n, true, {"grade": i})
		add_label(String(GRADES[i][0]).split(" ")[0], hook + Vector3(0, 0.07, 0.04), 0.014)
	add_zone("filler", Vector3(0.0, 0, 0.05), 0.05)
	add_source("squeegee", Vector3(-0.35, 0, 0.35), func():
		var n := Node3D.new()
		world_root.add_child(n)
		add_box(Vector3(0.1, 0.01, 0.02), Color(0.1, 0.1, 0.1), Vector3.ZERO, n)
		add_box(Vector3(0.015, 0.008, 0.1), Color(0.2, 0.4, 0.7), Vector3(0, 0, 0.05), n)
		return n, {"squeegee": true})
	add_label("Squeegee", Vector3(-0.35, 0.06, 0.42), 0.02)
	add_zone("driver", Vector3(0.5, 0, 0.25), 0.07, {}, Color(0.3, 0.3, 0.3, 1))
	add_label("Driver window", Vector3(0.5, 0.06, 0.33), 0.02)
	car_root = Node3D.new()
	world_root.add_child(car_root)


func _nozzle(c: Color) -> Node3D:
	var n := Node3D.new()
	world_root.add_child(n)
	add_box(Vector3(0.025, 0.04, 0.06), c, Vector3.ZERO, n)
	return n


func _new_round() -> void:
	for c in car_root.get_children():
		c.queue_free()
	for id in _spot_ids:
		zones.erase(id)
	_spot_ids.clear()
	for id in items.keys():
		if items[id].data.has("squeegee") and not items[id].data.has("_source"):
			remove_item(id)
	remove_item("receipt")
	for i in GRADES.size():
		if items.has("nozzle%d" % i):
			items["nozzle%d" % i].node.position = zones["hook%d" % i].pos
	var car: Array = pick(CARS)
	var grade := 3 if car[0] == "Work truck" else rng.randi_range(0, 2)
	var tank: float = car[2]
	space = snappedf(tank * (0.35 + rng.randf() * 0.5), 0.01)
	var dollars := 0.0
	if rng.randf() < 0.65:
		var max_d: float = space * GRADES[grade][1]
		dollars = float(clampi(int(max_d * (0.4 + rng.randf() * 0.5) / 5.0) * 5, 10, 80))
	want = {"grade": grade, "dollars": dollars, "customer": person_name(), "car": car[0]}
	gallons = 0.0
	grade_used = -1
	nozzle_back = true
	add_box(Vector3(0.9, 0.16, 0.38), car[1], Vector3(0.25, 0, -0.12), car_root)
	add_box(Vector3(0.36, 0.005, 0.3), Color(0.55, 0.7, 0.8, 0.9), Vector3(0.48, 0.16, -0.12), car_root)  # windshield
	add_cylinder(0.02, 0.01, Color(0.1, 0.1, 0.1), Vector3(0.0, 0.0, 0.05), car_root)
	spots_left = 2 + int(difficulty * 3)
	for i in spots_left:
		var p := Vector3(0.36 + rng.randf() * 0.24, 0.17, -0.24 + rng.randf() * 0.24)
		var mk := add_cylinder(0.018, 0.004, Color(0.25, 0.22, 0.12), p, car_root)
		var zid := "spot%d" % i
		zones[zid] = {"pos": Vector3(p.x, 0, p.z), "radius": 0.035, "node": mk, "data": {"spot": true, "dirt": 0.6}}
		_spot_ids.append(zid)
	var ask := ("$%d of %s" % [int(dollars), GRADES[grade][0]]) if dollars > 0 else ("Fill it up, %s" % GRADES[grade][0])
	set_hint("%s (%s): \"%s, and could you get the windshield?\"" % [first_name(want.customer), car[0], ask])
	_update_meter()


func _update_meter() -> void:
	var price: float = GRADES[grade_used][1] if grade_used >= 0 else 0.0
	meter.text = "%.3f gal\n$%.2f" % [gallons, gallons * price]


func _on_hover(id: String, zone: String, delta: float) -> void:
	if not items.has(id):
		return
	var d: Dictionary = items[id].data
	if d.has("grade") and zone == "filler":
		if grade_used < 0:
			grade_used = int(d.grade)
		if int(d.grade) != grade_used:
			return
		nozzle_back = false
		gallons = minf(space, gallons + FLOW_GAL_PER_S * delta)
		_update_meter()
	elif d.has("squeegee") and zones.has(zone) and zones[zone].data.has("spot"):
		var z: Dictionary = zones[zone]
		z.data.dirt = float(z.data.dirt) - delta
		if z.data.dirt <= 0.0 and z.node != null:
			z.node.queue_free()
			z.node = null
			spots_left -= 1
			zones.erase(zone)
			_spot_ids.erase(zone)
			_maybe_receipt()


func _on_drop(id: String, zone: String) -> bool:
	if not items.has(id):
		return false
	var d: Dictionary = items[id].data
	if d.has("grade"):
		if zone == "hook%d" % int(d.grade):
			items[id].node.position = zones[zone].pos
			nozzle_back = true
			_maybe_receipt()
			return true
		return false
	if d.has("receipt"):
		if zone == "driver":
			remove_item(id)
			_finish()
			return true
		return false
	return d.has("squeegee") and zone.begins_with("spot")


func _maybe_receipt() -> void:
	if items.has("receipt") or gallons <= 0.0 or not nozzle_back or spots_left > 0:
		return
	var n := Node3D.new()
	world_root.add_child(n)
	add_box(Vector3(0.04, 0.003, 0.07), Color(1, 1, 1), Vector3.ZERO, n)
	add_label("Receipt", Vector3(0, 0.02, 0), 0.015, n, Color(0.2, 0.2, 0.2))
	n.position = Vector3(-0.62, 0, 0.18)
	add_item("receipt", n, true, {"receipt": true})


func _finish() -> void:
	var price: float = GRADES[maxi(grade_used, 0)][1]
	var spent := gallons * price
	var amount_score := 1.0
	if want.dollars > 0:
		var err := absf(spent - float(want.dollars))
		amount_score = 1.0 if err < 0.15 else clampf(1.0 - err / float(want.dollars) * 2.0, 0.0, 1.0)
	else:
		amount_score = clampf(gallons / maxf(0.01, space), 0.0, 1.0)
	var grade_score := 1.0 if grade_used == int(want.grade) else 0.0
	var s := (grade_score * 0.45 + amount_score * 0.4 + 0.15) * time_factor(14.0 + gallons / FLOW_GAL_PER_S)
	if grade_used == 3 and want.grade != 3 or grade_used != 3 and want.grade == 3:
		s *= 0.3  # diesel in a gas car (or the reverse) is a tow truck
	finish_round(s, "%s %.2f gal, $%.2f" % [GRADES[maxi(grade_used, 0)][0], gallons, spent])


func simulate_round(perfect: bool) -> float:
	var before := scores.size()
	var g: int = want.grade if perfect else (want.grade + 1) % GRADES.size()
	var nz := "nozzle%d" % g
	var price: float = GRADES[g][1]
	var secs := (space / FLOW_GAL_PER_S + 0.5) if want.dollars == 0 else (float(want.dollars) / price / FLOW_GAL_PER_S)
	if not perfect:
		secs *= 0.4
	# Hold in steps that land on the exact amount.
	hold_over(nz, "filler", secs, 0.01)
	release()
	move_item_to_zone(nz, "hook%d" % g)
	if perfect:
		for zid in _spot_ids.duplicate():
			var sq := source_item("squeegee")
			hold_over(sq, zid, 0.7)
			release()
	else:
		spots_left = 0
		_maybe_receipt()
	move_item_to_zone("receipt", "driver")
	var s: float = scores[before] if scores.size() > before else 0.0
	_start_round()
	return s
