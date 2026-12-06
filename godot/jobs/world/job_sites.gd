extends RefCounted
## Places a clock-in terminal in the main ground-floor room of every
## employer building once the city is ready (GameState.world_ready).

const SKIP := ["stair", "elevator_lobby", "restroom", "corridor", "hall", "kitchen", "mechanical", "storage", "stockroom", "parking", "court", "field", "pool"]


static func spawn_all(jobs: Node, world: Node3D) -> Node3D:
	var root := Node3D.new()
	root.name = "JobSites"
	world.add_child(root)
	var city := jobs.get_tree().root.get_node_or_null("CityData")
	for b in jobs.employer_buildings():
		var pos = site_position(city, b, floor_for(jobs, b))
		if pos == null:
			continue
		root.add_child(make_terminal(jobs, b, pos))
	if city:
		for cid in jobs.company_order:
			var c: Dictionary = jobs.companies[cid]
			for b in c.get("signs", {}):
				root.add_child(make_sign(city, b, String(c.signs[b])))
			if c.get("fuel", false):
				for b in c.buildings:
					root.add_child(make_pumps(city, b, String(c.get("branch_names", {}).get(b, c.name))))
	return root


## Floor the staff terminal stands on (upper-floor offices say so in companies.json).
static func floor_for(jobs: Node, building_id: String) -> int:
	for cid in jobs.company_order:
		var c: Dictionary = jobs.companies[cid]
		if c.buildings.has(building_id) and c.get("site_floor", {}).has(building_id):
			return int(c.site_floor[building_id])
	return 0


## Point in front of the building, `out` metres out from the facade, `up` metres high.
static func front_point(city: Node, building_id: String, out: float, up: float, along := 0.5) -> Vector3:
	var b: Dictionary = city.building(building_id)
	var w := float(b.get("footprintCm", [800, 0])[0]) / 100.0
	return city.building_transform(building_id) * Vector3(w * along, up, -out)


## A company sign by the entrance, for offices upstairs and services that took over a building.
static func make_sign(city: Node, building_id: String, text: String) -> Node3D:
	var n := Node3D.new()
	n.name = "JobSign_" + building_id
	n.position = front_point(city, building_id, 0.35, 3.1)
	var board := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.4, 0.5, 0.06)
	board.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.08, 0.17, 0.31)  # ONSU_NAVY / SIGN_CAMPUS_NAVY
	board.material_override = m
	n.add_child(board)
	n.basis = city.building_transform(building_id).basis
	var l := Label3D.new()
	l.text = text
	l.font_size = 64
	l.pixel_size = 0.004
	l.position = Vector3(0, 0, -0.04)
	l.rotation_degrees.y = 180
	l.modulate = Color(0.93, 0.93, 0.9)  # MARKING_WHITE
	n.add_child(l)
	return n


## Two fuel pumps and a price sign on the forecourt of a gas-station storefront.
static func make_pumps(city: Node, building_id: String, name: String) -> Node3D:
	var root := Node3D.new()
	root.name = "FuelPumps_" + building_id
	var t: Transform3D = city.building_transform(building_id)
	for k in 2:
		var p := front_point(city, building_id, 2.6, 0.0, 0.3 + 0.4 * k)
		var body := StaticBody3D.new()
		body.position = p
		body.basis = t.basis
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.9, 1.7, 0.5)
		cs.shape = bs
		cs.position.y = 0.85
		body.add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.9, 1.7, 0.5)
		mi.mesh = bm
		mi.position.y = 0.85
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.93, 0.93, 0.9)
		mi.material_override = m
		body.add_child(mi)
		var band := MeshInstance3D.new()
		var bb := BoxMesh.new()
		bb.size = Vector3(0.92, 0.18, 0.52)
		band.mesh = bb
		band.position.y = 1.5
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = Color(0.66, 0.2, 0.16)  # CURB_PAINT_RED
		band.material_override = bmat
		body.add_child(band)
		var l := Label3D.new()
		l.text = "PUMP %d\nRegular  Plus  Premium  Diesel" % (k + 1)
		l.font_size = 32
		l.pixel_size = 0.003
		l.position = Vector3(0, 1.15, -0.27)
		l.rotation_degrees.y = 180
		l.modulate = Color(0.1, 0.1, 0.1)
		body.add_child(l)
		root.add_child(body)
	var sign := Label3D.new()
	sign.text = "%s\nFUEL  ·  OPEN 24 HOURS" % name
	sign.font_size = 72
	sign.pixel_size = 0.005
	sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sign.position = front_point(city, building_id, 2.6, 3.0)
	sign.modulate = Color(0.91, 0.73, 0.14)  # MARKING_YELLOW
	root.add_child(sign)
	return root


## World position for the terminal, or null when the building is unknown.
static func site_position(city: Node, building_id: String, floor := 0):
	if city == null:
		return null
	var best := {}
	for r in city.rooms_for_building(building_id):
		if int(r.floor) != floor or SKIP.has(String(r.roomType)):
			continue
		if best.is_empty() or float(r.areaM2) > float(best.areaM2):
			best = r
	if best.is_empty():
		var rooms: Array = city.rooms_for_building(building_id)
		if rooms.is_empty():
			return null
		best = rooms[0]
	var rc: Array = best.rect
	# Against the room's back half, 60 cm in from the side wall.
	var local := Vector3(rc[0] + 0.6, float(best.y), lerpf(rc[1], rc[3], 0.7))
	return city.building_transform(building_id) * local


static func make_terminal(jobs: Node, building_id: String, pos: Vector3) -> Node3D:
	var body := StaticBody3D.new()
	body.name = "JobSite_" + building_id
	body.collision_layer = 1 << 2  # layer 3 "interact"
	body.collision_mask = 0
	body.position = pos
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.45, 1.3, 0.35)
	shape.shape = box
	shape.position.y = 0.65
	body.add_child(shape)
	# Post + screen: a 120 cm clock-in kiosk.
	var post := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.12, 1.05, 0.12)
	post.mesh = pm
	post.position.y = 0.525
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.23, 0.24, 0.24)  # ALUMINUM_STOREFRONT
	pmat.metallic = 0.6
	post.material_override = pmat
	body.add_child(post)
	var screen := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.36, 0.26, 0.05)
	screen.mesh = sm
	screen.position = Vector3(0, 1.15, 0)
	screen.rotation_degrees.x = -15
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.08, 0.17, 0.31)  # ONSU_NAVY
	smat.emission_enabled = true
	smat.emission = Color(0.5, 0.71, 0.85)  # HEAVEN_BLUE
	smat.emission_energy_multiplier = 0.6
	screen.material_override = smat
	body.add_child(screen)
	var label := Label3D.new()
	label.text = "STAFF"
	label.font_size = 48
	label.pixel_size = 0.002
	label.position = Vector3(0, 1.36, 0)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	body.add_child(label)
	var site = load("res://jobs/world/job_site.gd").new()
	site.building_id = building_id
	site.jobs = jobs
	var ids: Array = jobs.jobs_at_building(building_id)
	site.display_name = "Staff terminal  -  " + (jobs.place_name(ids[0], building_id) if not ids.is_empty() else building_id)
	body.add_child(site)
	return body
