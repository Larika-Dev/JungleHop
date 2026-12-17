extends Node3D
## Every vehicle place in the city, built in code on level pads beside the roads (all outside
## building footprints): Mount Motors (walk-in new-car showroom + lot), Columbia Auto Exchange (used
## lot with haggling), Ridgeline Customs (paint, wheels, upgrades, repairs), three gas stations, the
## city impound lot, a chop shop for hot cars, and public garages at the five parking decks.
## Local site frame: origin at the pad centre on its top, +Z faces the road.

const SITES := [
	{"id": "mount_motors", "kind": "dealer", "name": "Mount Motors", "x": -672.0, "z": -230.0, "road": Vector2(1, 0), "w": 36.0, "d": 34.0},
	{"id": "auto_exchange", "kind": "used", "name": "Columbia Auto Exchange", "x": -170.0, "z": 650.0, "road": Vector2(1, 0), "w": 30.0, "d": 30.0},
	{"id": "ridgeline", "kind": "customs", "name": "Ridgeline Customs", "x": -612.0, "z": -165.0, "road": Vector2(-1, 0), "w": 26.0, "d": 24.0},
	{"id": "gas_bobbin", "kind": "gas", "name": "Pump & Go", "x": -611.0, "z": -252.0, "road": Vector2(-1, 0), "w": 22.0, "d": 20.0, "price": 2.95, "ev": true},
	{"id": "gas_summit", "kind": "gas", "name": "Summit Fuel", "x": 132.0, "z": 30.0, "road": Vector2(0, -1), "w": 22.0, "d": 20.0, "price": 3.39, "ev": true},
	{"id": "gas_manor", "kind": "gas", "name": "Manor Mart Gas", "x": -108.0, "z": 742.0, "road": Vector2(-1, 0), "w": 22.0, "d": 20.0, "price": 3.09, "ev": false},
	{"id": "impound", "kind": "impound", "name": "City Impound Lot", "x": -512.0, "z": -100.0, "road": Vector2(1, 0), "w": 28.0, "d": 26.0},
	{"id": "chop", "kind": "chop", "name": "No Questions Auto", "x": -671.0, "z": -150.0, "road": Vector2(1, 0), "w": 18.0, "d": 16.0},
]
const DECK_RATE := 3.0
const DECK_CAP := 20.0
const TEST_DRIVE_SECONDS := 150.0
const DOC_FEE := 599.0
const TAX := 0.03

var xf := {}                  # site id -> Transform3D (pad top centre, +Z toward the road)
var site_by_id := {}
var used_inventory: Array = []   # records for sale at the used lot
var used_week := -1
var fuel_prices := {}          # site id -> $/gal today
var insulted_day := -10
var gas_cans := 0
var test_drive: Dictionary = {}   # {car, site, t, model}
var _display: Array[Car] = []
var _used_cars: Array[Car] = []
var _impound_cars := {}
var _zones: Array = []         # [{kind, id, center: Vector3, radius}]
var _garage_markers := {}
var _mat_cache := {}
var _built := false
var _bay_cam: Camera3D
var _public := {}            # deck garage id -> garage dict


func _ready() -> void:
	for s in SITES:
		site_by_id[s.id] = s
		if s.kind == "gas":
			fuel_prices[s.id] = float(s.price)
	var pending = Vehicles.get_meta("pending_sites", {})
	if pending is Dictionary and not pending.is_empty():
		load_data(pending)
	_build.call_deferred()


func _build() -> void:
	# Trimesh ground needs a physics step before rays hit it.
	await get_tree().physics_frame
	await get_tree().physics_frame
	for s in SITES:
		_build_site(s)
	_build_decks()
	var prop := get_node_or_null("/root/Property")
	if prop and prop.has_signal("garages_changed"):
		prop.garages_changed.connect(_build_property_garages)
	_build_property_garages()
	_built = true
	if used_inventory.is_empty() or used_week != _week():
		_restock_used()
	_spawn_used()
	_spawn_impound()
	Vehicles.vehicles_changed.connect(_spawn_impound)


func _week() -> int:
	return int((GameClock.day - 1) / 7)


func _ground(p: Vector3) -> float:
	var w := GameState.world
	if w and w.has_method("ground_height"):
		return w.ground_height(p)
	return p.y


func _mat(key: String, fallback: Color, rough := 0.8, metal := 0.0) -> StandardMaterial3D:
	if _mat_cache.has(key + str(rough)):
		return _mat_cache[key + str(rough)]
	var m := StandardMaterial3D.new()
	m.albedo_color = CityData.color(key, fallback) if key.to_upper() == key else fallback
	m.roughness = rough
	m.metallic = metal
	_mat_cache[key + str(rough)] = m
	return m


func _glass() -> StandardMaterial3D:
	if not _mat_cache.has("glass"):
		var g := StandardMaterial3D.new()
		g.albedo_color = Color(0.55, 0.68, 0.75, 0.28)
		g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		g.roughness = 0.05
		g.metallic = 0.3
		g.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat_cache["glass"] = g
	return _mat_cache["glass"]


## A box in a site's local frame; solid boxes collide on the world layer.
func box(root: Node3D, size: Vector3, pos: Vector3, mat: Material, solid := true, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	root.add_child(mi)
	if solid:
		var sb := StaticBody3D.new()
		sb.collision_layer = 1
		sb.collision_mask = 0
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		sb.add_child(cs)
		mi.add_child(sb)
	return mi


func label(root: Node3D, t: String, pos: Vector3, px := 0.02, col := Color.WHITE, yaw := 0.0, outline := 8) -> Label3D:
	var l := Label3D.new()
	l.text = t
	l.font = UI.title_font if UI.title_font else null
	l.font_size = 96
	l.pixel_size = px
	l.modulate = col
	l.outline_size = outline
	l.outline_modulate = Color(0, 0, 0, 0.6)
	l.position = pos
	l.rotation.y = yaw
	root.add_child(l)
	return l


## Price tags only show (and fade in) when you walk up to the car, so a lot full of
## them does not pile into one unreadable cluster from across the showroom.
func _near_only(tag: Label3D, reach := 7.5) -> void:
	tag.visibility_range_end = reach
	tag.visibility_range_end_margin = 1.5
	tag.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


func lamp(root: Node3D, pos: Vector3, col: Color, energy := 1.6, rng := 12.0) -> OmniLight3D:
	var o := OmniLight3D.new()
	o.position = pos
	o.light_color = col
	o.light_energy = energy
	o.omni_range = rng
	o.shadow_enabled = false
	root.add_child(o)
	return o


## Interactable on its own little collider (layer 3 "interact" so the player walks through it).
func spot(root: Node3D, pos: Vector3, size: Vector3, name_: String, actions: Callable, handler: Callable) -> SiteSpot:
	var area := StaticBody3D.new()
	area.collision_layer = 4
	area.collision_mask = 0
	area.position = pos
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	area.add_child(cs)
	var it := SiteSpot.new()
	it.display_name = name_
	it.actions = actions
	it.handler = handler
	area.add_child(it)
	root.add_child(area)
	return it


# ------------------------------------------------------------------------------------------ pads
func _build_site(s: Dictionary) -> void:
	var dir := Vector3(s.road.x, 0, s.road.y).normalized()
	var yaw := atan2(dir.x, dir.z)
	var basis := Basis(Vector3.UP, yaw)
	var c := Vector3(s.x, 0, s.z)
	var w := float(s.w)
	var d := float(s.d)
	var hs: Array[float] = []
	for ix in 5:
		for iz in 5:
			var p := c + basis * Vector3((ix / 4.0 - 0.5) * w, 0, (iz / 4.0 - 0.5) * d)
			hs.append(_ground(Vector3(p.x, 50.0, p.z)))
	# Rays can land on a tree, lamp or roof edge: drop samples far above the median.
	var sorted := hs.duplicate()
	sorted.sort()
	var med: float = sorted[sorted.size() / 2]
	var hi := -INF
	var lo := INF
	for h in hs:
		if h < med + 1.5:
			hi = maxf(hi, h)
		lo = minf(lo, h)
	var top := hi + 0.15
	var root := Node3D.new()
	root.name = "Site_" + str(s.id)
	root.transform = Transform3D(basis, Vector3(c.x, top, c.z))
	add_child(root)
	xf[s.id] = root.transform
	var depth := top - lo + 0.6
	box(root, Vector3(w, depth, d), Vector3(0, -depth * 0.5, 0), _mat("CONCRETE_NEW", Color("#BDB9B0"), 0.9))
	# Curb lip and a driveway apron sloping down to the road.
	var front := root.transform * Vector3(0, 0, d * 0.5)
	var road := Vehicles.nearest_road(front)
	var gap := 6.0
	if not road.is_empty():
		gap = clampf(float(road.dist) - float(road.half) + 0.5, 1.0, 14.0)
	# The road edge is often a raised terrain bank: take the lowest of several samples just past
	# the apron's end, so the apron lands flush on the asphalt with no lip to hit.
	var road_y := INF
	for sx in [-3.0, 0.0, 3.0]:
		for sz in [0.4, 1.2]:
			var gy := _ground(root.transform * Vector3(sx, 50.0 - top, d * 0.5 + gap + sz))
			if gy > -INF and gy < top + 1.0:
				road_y = minf(road_y, gy)
	if road_y == INF:
		road_y = top - 0.15
	gap += 0.6
	var drop := top - road_y + 0.02
	var hyp := sqrt(gap * gap + drop * drop)
	var ang := atan2(drop, gap)
	box(root, Vector3(9.0, 0.3, hyp + 0.4), Vector3(0, -drop * 0.5 - 0.15, d * 0.5 + gap * 0.5), _mat("CONCRETE_AGED", Color("#A6A29A"), 0.9), true, Vector3(ang, 0, 0))
	match str(s.kind):
		"dealer": _build_dealer(root, s)
		"used": _build_used(root, s)
		"customs": _build_customs(root, s)
		"gas": _build_gas(root, s)
		"impound": _build_impound(root, s)
		"chop": _build_chop(root, s)


func _lines(root: Node3D, xs: Array, z0: float, z1: float) -> void:
	var m := _mat("MARKING_WHITE", Color("#EDEDE6"), 0.6)
	for x in xs:
		box(root, Vector3(0.12, 0.01, z1 - z0), Vector3(x, 0.006, (z0 + z1) * 0.5), m, false)


## Simple room: back wall, two side walls, roof; front is built by the caller.
func _shell(root: Node3D, x0: float, x1: float, z0: float, z1: float, h: float, wall: Material, roof: Material) -> void:
	var w := x1 - x0
	var d := z1 - z0
	box(root, Vector3(w, h, 0.3), Vector3((x0 + x1) * 0.5, h * 0.5, z0 + 0.15), wall)
	box(root, Vector3(0.3, h, d), Vector3(x0 + 0.15, h * 0.5, (z0 + z1) * 0.5), wall)
	box(root, Vector3(0.3, h, d), Vector3(x1 - 0.15, h * 0.5, (z0 + z1) * 0.5), wall)
	box(root, Vector3(w + 0.6, 0.35, d + 0.6), Vector3((x0 + x1) * 0.5, h + 0.175, (z0 + z1) * 0.5), roof)


## Front wall with openings: [[x0, x1, glass?]] spans; gaps between are open doorways.
func _front(root: Node3D, z: float, h: float, spans: Array, wall: Material, head := 2.6) -> void:
	for sp in spans:
		var x0 := float(sp[0])
		var x1 := float(sp[1])
		if sp[2]:
			box(root, Vector3(x1 - x0, h - 0.4, 0.06), Vector3((x0 + x1) * 0.5, (h - 0.4) * 0.5 + 0.2, z), _glass())
			box(root, Vector3(x1 - x0, 0.2, 0.25), Vector3((x0 + x1) * 0.5, 0.1, z), _mat("ALUMINUM_STOREFRONT", Color("#3A3C3E"), 0.4, 0.6))
			for k in int((x1 - x0) / 3.0) + 1:
				box(root, Vector3(0.1, h, 0.15), Vector3(lerpf(x0, x1, k / maxf(1.0, floorf((x1 - x0) / 3.0))), h * 0.5, z), _mat("ALUMINUM_STOREFRONT", Color("#3A3C3E"), 0.4, 0.6), false)
		else:
			box(root, Vector3(x1 - x0, h, 0.3), Vector3((x0 + x1) * 0.5, h * 0.5, z), wall)
	box(root, Vector3(absf(float(spans[-1][1]) - float(spans[0][0])), 0.4, 0.3), Vector3((float(spans[0][0]) + float(spans[-1][1])) * 0.5, h - 0.2, z), wall, false)


func _person(root: Node3D, pos: Vector3, yaw: float, seed: int) -> Node3D:
	var prof := GameState.default_profile()
	var r := RandomNumberGenerator.new()
	r.seed = seed
	prof.sex = "female" if r.randf() < 0.5 else "male"
	prof.height_cm = r.randi_range(158, 186)
	prof.skin = r.randf()
	prof.shirt_color = ["#142B4E", "#F3F0E8", "#2F3F33", "#6B1F1A"][r.randi() % 4]
	prof.pants_color = ["#18191A", "#3A3C3E", "#4A4B4D"][r.randi() % 3]
	var a := CharacterAppearance.new()
	a.position = pos
	a.rotation.y = yaw
	root.add_child(a)
	a.build(prof)
	return a


# ------------------------------------------------------------------------------------------ Mount Motors
func _build_dealer(root: Node3D, s: Dictionary) -> void:
	var wall := _mat("dealer_wall", Color(0.93, 0.93, 0.91), 0.7)
	var dark := _mat("ALUMINUM_STOREFRONT", Color("#3A3C3E"), 0.4, 0.6)
	var h := 6.2
	# Showroom: back half of the pad, glass front with a walk-in door.
	box(root, Vector3(28.4, 0.06, 15.8), Vector3(0, 0.03, -9.0), _mat("TERRAZZO", Color("#CFC8BA"), 0.25))
	_shell(root, -14.2, 14.2, -16.9, -1.1, h, wall, _mat("TPO_ROOF", Color("#D9D9D4")))
	_front(root, -1.1, h, [[-14.2, -9.4, true], [-7.0, 14.2, true]], wall)
	box(root, Vector3(29.0, 1.4, 0.4), Vector3(0, h + 0.5, -0.9), _mat("ONSU_NAVY", Color("#142B4E"), 0.5))
	label(root, "MOUNT MOTORS", Vector3(0, h + 0.55, -0.66), 0.024, Color("#F3F0E8"))
	label(root, "New cars  ·  Financing  ·  Trade-ins at Columbia Auto Exchange", Vector3(0, 3.0, -0.9), 0.006, Color("#142B4E"), 0.0, 0)
	for x in [-9.0, 0.0, 9.0]:
		for z in [-12.5, -5.5]:
			lamp(root, Vector3(x, h - 0.6, z), Color("#F2F6FF"), 0.9, 11.0)
			box(root, Vector3(2.4, 0.04, 0.6), Vector3(x, h - 0.05, z), _emissive(Color("#F2F6FF")), false)
	# Brand feature wall behind the display floor (navy panel, lit lettering) and a darker
	# plinth band, so the white box reads as a designed showroom.
	box(root, Vector3(12.0, 4.2, 0.08), Vector3(-2.5, 2.5, -16.55), _mat("ONSU_NAVY", Color("#142B4E"), 0.55), false)
	box(root, Vector3(12.0, 0.06, 0.1), Vector3(-2.5, 4.62, -16.5), _emissive(Color("#80B4D9")), false)
	label(root, "MOUNT MOTORS", Vector3(-2.5, 3.2, -16.48), 0.016, Color("#F3F0E8"), 0.0, 0)
	label(root, "DRIVE SOMETHING NEW", Vector3(-2.5, 2.3, -16.48), 0.006, Color("#80B4D9"), 0.0, 0)
	box(root, Vector3(28.0, 0.3, 0.06), Vector3(0, 0.21, -16.55), _mat("SHUTTER_BLACK", Color("#1E1F1F"), 0.6), false)
	# Sales desk and salesperson at the back.
	box(root, Vector3(4.0, 1.05, 0.9), Vector3(9.0, 0.55, -14.6), _mat("WALNUT_DARK", Color("#4F3524"), 0.5))
	box(root, Vector3(0.6, 0.4, 0.05), Vector3(9.0, 1.3, -14.8), dark, false)
	_person(root, Vector3(9.0, 0.06, -15.6), 0.0, 101)
	label(root, "SALES", Vector3(9.0, 3.2, -16.5), 0.008, Color("#142B4E"), 0.0, 0)
	spot(root, Vector3(9.0, 1.0, -14.0), Vector3(4.2, 2.0, 1.4), "Dana, sales", _dealer_desk_actions, _dealer_desk_do)
	box(root, Vector3(3.0, 1.05, 0.9), Vector3(-10.0, 0.55, -14.6), _mat("WALNUT_DARK", Color("#4F3524"), 0.5))
	label(root, "FINANCE", Vector3(-10.0, 3.2, -16.5), 0.008, Color("#142B4E"), 0.0, 0)
	# Five display cars on turntables inside, eight on the lot outside.
	var show := ["lumiere_vela", "arden_regent", "vance_summit", "corva_stallion", "bolt_ion"]
	var spots := [Vector3(-9.5, 0, -6.5), Vector3(-3.0, 0, -11.0), Vector3(3.5, 0, -6.0), Vector3(-9.5, 0, -12.6), Vector3(3.0, 0, -12.8)]
	var cols := ["Racing Red", "Midnight Black", "Arctic White", "Carolina Blue", "Teal"]
	for i in show.size():
		var tt := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 3.0
		cm.bottom_radius = 3.0
		cm.height = 0.12
		tt.mesh = cm
		tt.material_override = _mat("turntable", Color(0.2, 0.21, 0.23), 0.3, 0.4)
		tt.position = spots[i] + Vector3(0, 0.06, 0)
		root.add_child(tt)
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 2.98
		tm.outer_radius = 3.04
		tm.rings = 48
		ring.mesh = tm
		ring.material_override = _emissive(Color("#80B4D9"))
		ring.position = spots[i] + Vector3(0, 0.12, 0)
		root.add_child(ring)
		_display_car(root, show[i], cols[i], spots[i] + Vector3(0, 0.12, 0), 0.6 + i * 0.9, "mount_motors", true)
	var lot := ["pellham_dot", "pellham_strand", "arden_civis", "vance_tern", "vance_ridgeback", "haw_tradesman", "haw_mule", "corva_sprint", "lumiere_aria"]
	var lc := ["Sunburst Yellow", "Sage", "Silver", "Forest Green", "Navy", "Brick Red", "Arctic White", "Tangerine", "Graphite"]
	for i in lot.size():
		var x := -15.0 + (i % 5) * 3.4
		var z := 3.5 + (i / 5) * 7.0
		_display_car(root, lot[i], lc[i], Vector3(x + (0.0 if i < 5 else 1.7), 0.0, z), PI * 0.08, "mount_motors", false)
	_lines(root, [-16.7, -13.3, -9.9, -6.5, -3.1, 0.3], 1.0, 6.4)
	for x in [-16.0, 16.0]:
		box(root, Vector3(0.18, 7.0, 0.18), Vector3(x, 3.5, 15.5), dark)
		lamp(root, Vector3(x, 6.6, 14.5), Color("#EAF0FF"), 2.0, 22.0)
	# Pennant strings along the front.
	for i in 18:
		var t := i / 17.0
		box(root, Vector3(0.5, 0.6, 0.02), Vector3(lerpf(-16.0, 16.0, t), 6.2 - sin(t * PI) * 1.2, 15.5), _mat("pennant%d" % (i % 3), [Color("#80B4D9"), Color("#F3F0E8"), Color("#142B4E")][i % 3], 0.8), false, Vector3(0, 0, PI * 0.25))
	_zones.append({"kind": "delivery", "id": "mount_motors", "center": root.transform * Vector3(12.0, 0, 11.0), "radius": 5.0})


func _emissive(c: Color) -> StandardMaterial3D:
	var k := "em" + c.to_html()
	if not _mat_cache.has(k):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 1.5
		_mat_cache[k] = m
	return _mat_cache[k]


func _display_car(root: Node3D, model_id: String, color: String, pos: Vector3, yaw: float, site_id: String, indoor: bool) -> Car:
	var r := Vehicles.make_record(model_id, {"color": color, "finish": "metallic" if indoor else "gloss", "owned": false,
		"wheels": "five_spoke" if indoor else "steel", "plate": "", "dirt": 0.0, "locked": true})
	var c := Car.new()
	c.display = true
	c.setup(r)
	c.freeze = true
	c.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	c.set_meta("site", site_id)
	c.set_meta("indoor", indoor)
	c.action_provider = _display_actions
	c.action_handler = _display_do
	root.add_child(c)
	c.position = pos
	c.rotation.y = yaw
	var m := VehicleCatalog.get_model(model_id)
	var tag := label(root, "%s\n%s" % [m.name, VPanel.money(float(m.price))], pos + Vector3(0, float(m.hgt) + 0.35, 0), 0.0035, Color.WHITE, yaw + PI, 6)
	tag.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_near_only(tag)
	_display.append(c)
	return c


func _display_actions(c: Car, _actor: Node) -> Array:
	var m := c.model
	var out := [{"id": "browse", "label": "Look at the %s (%s)" % [m.name, VPanel.money(float(m.price))]},
		{"id": "test", "label": "Test drive", "enabled": test_drive.is_empty()}]
	return out


func _display_do(c: Car, id: String, _actor: Node) -> void:
	match id:
		"browse":
			open_dealer(str(c.rec.model), c)
		"test":
			start_test_drive(str(c.rec.model), str(c.rec.color), str(c.get_meta("site", "mount_motors")))


func _dealer_desk_actions(_actor: Node) -> Array:
	return [{"id": "catalog", "label": "Browse every model"}, {"id": "talk", "label": "Ask about financing"}]


func _dealer_desk_do(id: String, _actor: Node) -> void:
	match id:
		"catalog":
			open_dealer("", null)
		"talk":
			UI.notify("Dana: \"Put 10% or more down and we finance the rest over 1 to 5 years. Your credit and record set the rate.\"", 7.0)


func open_dealer(model_id: String, display_car: Car) -> void:
	var p: Control = load("res://vehicles/ui/dealer_panel.gd").new()
	p.set("focus_model", model_id)
	p.set("display_car", display_car)
	UI.open_panel(p)


func delivery_spot(site_id: String) -> Transform3D:
	var t: Transform3D = xf.get(site_id, Transform3D.IDENTITY)
	var s: Dictionary = site_by_id.get(site_id, {})
	var local := Transform3D(Basis.IDENTITY, Vector3(4.5, 0.15, float(s.get("d", 30.0)) * 0.5 - 4.0))
	if s.get("kind", "") == "used":
		local.origin = Vector3(3.0, 0.15, 10.0)
	return t * local


## Price of a new car with options, tax and fees.
func quote(model_id: String, finish: String, wheels: String) -> Dictionary:
	var m := VehicleCatalog.get_model(model_id)
	var opts := float(VehicleCatalog.FINISHES.get(finish, {"price": 0}).price) + float(VehicleCatalog.WHEELS.get(wheels, {"price": 0}).price)
	var base := float(m.price) + opts
	var tax := roundf(base * TAX)
	return {"base": float(m.price), "options": opts, "tax": tax, "fees": DOC_FEE, "total": base + tax + DOC_FEE}


## Buy a new car. opts: color, finish, wheels, rim, insurance, pay ("auto" | "cash" | "debit" | "finance"),
## down (dollars, finance only), weeks. Returns {ok, id, reason, loan}.
func purchase(model_id: String, opts: Dictionary, site_id := "mount_motors") -> Dictionary:
	var q := quote(model_id, str(opts.get("finish", "gloss")), str(opts.get("wheels", "steel")))
	var total: float = q.total
	var pay := str(opts.get("pay", "auto"))
	var loan := {}
	var name_: String = VehicleCatalog.get_model(model_id).name
	if pay == "finance":
		var down := clampf(float(opts.get("down", total * 0.2)), total * 0.1, total)
		if not Vehicles.can_afford(down):
			return {"ok": false, "reason": "You need %s for the down payment." % VPanel.money(down)}
		loan = Vehicles.request_loan(total - down, int(opts.get("weeks", 104)), name_)
		if not loan.get("ok", false):
			return {"ok": false, "reason": "Loan declined: %s" % str(loan.get("reason", "credit check failed"))}
		Vehicles.charge(down, "Down payment: " + name_, "vehicle_purchase")
	else:
		if not Vehicles.charge(total, "Bought " + name_, "vehicle_purchase", pay):
			return {"ok": false, "reason": "Not enough money (%s)." % VPanel.money(total)}
	var r := Vehicles.make_record(model_id, {"color": opts.get("color", "Silver"), "finish": opts.get("finish", "gloss"),
		"wheels": opts.get("wheels", "steel"), "rim": opts.get("rim", "Silver"), "price_paid": total,
		"loan_id": str(loan.get("loan_id", "")), "dirt": 0.0})
	var id := Vehicles.add_vehicle(r)
	var spot_xf := delivery_spot(site_id)
	Vehicles.place(id, spot_xf.origin, spot_xf.basis.get_euler().y)
	Vehicles.set_insurance(id, str(opts.get("insurance", "none")))
	Vehicles.stats.bought += 1
	Vehicles.vehicle_purchased.emit(id)
	Vehicles.alert("New car", "Your %s is parked out front. Plate %s." % [name_, r.plate])
	return {"ok": true, "id": id, "loan": loan}


# ------------------------------------------------------------------------------------------ test drives
func start_test_drive(model_id: String, color: String, site_id: String) -> void:
	if not test_drive.is_empty() or Vehicles.is_driving():
		return
	var r := Vehicles.make_record(model_id, {"color": color, "owned": false, "locked": false, "plate": "DEALER"})
	var c := Car.new()
	c.setup(r)
	GameState.world.add_child(c)
	var t := delivery_spot(site_id)
	c.global_transform = t
	test_drive = {"car": c, "site": site_id, "t": TEST_DRIVE_SECONDS, "model": model_id, "color": color}
	c.player_exited.connect(_on_test_exit)
	Vehicles.enter_car(c, GameState.get_player())
	UI.notify("Test drive: bring it back within %d seconds." % int(TEST_DRIVE_SECONDS), 5.0)


func _on_test_exit() -> void:
	if test_drive.is_empty():
		return
	var c: Car = test_drive.car
	var home := (xf[test_drive.site] as Transform3D).origin
	if c.global_position.distance_to(home) < 45.0:
		_end_test_drive(true)


func _end_test_drive(returned: bool) -> void:
	var c: Car = test_drive.car
	var model_id: String = test_drive.model
	var site: String = test_drive.site
	test_drive = {}
	if returned:
		if is_instance_valid(c):
			if c.driver:
				c.exit_car()
				Vehicles._after_exit(c)
			c.queue_free()
		if float(c.rec.get("body", 100.0)) < 85.0:
			Vehicles.charge(minf(2500.0, (100.0 - float(c.rec.body)) * 60.0), "Test drive damage", "vehicle_repair")
			UI.notify("Dana: \"You scratched it up. We'll be billing you for that.\"", 5.0)
		elif site == "mount_motors":
			open_dealer(model_id, null)
	else:
		# Kept it: that's theft.
		var law := get_node_or_null("/root/Law")
		if law and law.has_method("commit"):
			law.commit("car_theft", {"position": c.global_position, "success": true})
		c.rec["stolen_by_player"] = true
		c.stolen = true
		var id := "hot_test_%d" % Time.get_ticks_msec()
		c.rec["id"] = id
		c.rec["status"] = "parked"
		c.rec["stolen_day"] = GameClock.day
		c.record_id = id
		Vehicles.db[id] = c.rec
		Vehicles.nodes[id] = c
		UI.notify("You never brought the test car back. The dealer called the police.", 6.0)


func _process(delta: float) -> void:
	if not test_drive.is_empty():
		var c: Car = test_drive.car
		if not is_instance_valid(c):
			test_drive = {}
			return
		test_drive.t -= delta
		if Vehicles.hud:
			Vehicles.hud.set_note("Test drive: %ds left" % maxi(0, int(test_drive.t)))
		if test_drive.t <= 0.0:
			var home := (xf[test_drive.site] as Transform3D).origin
			if c.global_position.distance_to(home) > 160.0:
				if Vehicles.hud:
					Vehicles.hud.set_note("")
				_end_test_drive(false)
			elif test_drive.t < -30.0:
				UI.notify("Dana radios: \"Time's up, bring it in.\"")
				test_drive.t = 0.0


# ------------------------------------------------------------------------------------------ used lot
func _build_used(root: Node3D, s: Dictionary) -> void:
	var cabin := _mat("used_cabin", Color("#E9E4D8"), 0.8)
	var trim := _mat("SHUTTER_GREEN", Color("#2F3F33"), 0.7)
	# Sales cabin at the back with an open door.
	box(root, Vector3(9.0, 0.05, 4.4), Vector3(-8.0, 0.025, -12.0), _mat("OAK_FLOOR", Color("#A47A4F"), 0.7))
	_shell(root, -12.5, -3.5, -14.2, -9.8, 3.0, cabin, trim)
	_front(root, -9.8, 3.0, [[-12.5, -9.0, true], [-7.8, -3.5, false]], cabin)
	box(root, Vector3(9.6, 1.0, 0.25), Vector3(-8.0, 3.6, -9.7), trim)
	label(root, "COLUMBIA AUTO EXCHANGE", Vector3(-8.0, 3.6, -9.55), 0.008, Color("#E8B923"))
	box(root, Vector3(2.2, 0.8, 0.8), Vector3(-6.0, 0.4, -12.6), _mat("WALNUT_DARK", Color("#4F3524"), 0.5))
	_person(root, Vector3(-6.0, 0.05, -13.4), 0.0, 202)
	lamp(root, Vector3(-8.0, 2.6, -12.0), Color("#FFD9A0"), 1.0, 7.0)
	spot(root, Vector3(-6.0, 1.0, -11.9), Vector3(2.6, 2.0, 1.2), "Ray, used cars", _used_desk_actions, _used_desk_do)
	label(root, "WE BUY CARS", Vector3(8.0, 4.2, -14.0), 0.014, Color("#A8322A"))
	box(root, Vector3(6.0, 1.6, 0.2), Vector3(8.0, 4.2, -14.15), _mat("sign_white", Color("#F3F0E8"), 0.7))
	box(root, Vector3(0.2, 4.0, 0.2), Vector3(5.5, 2.0, -14.2), trim)
	box(root, Vector3(0.2, 4.0, 0.2), Vector3(10.5, 2.0, -14.2), trim)
	_lines(root, [-14.0, -10.8, -7.6, -4.4, -1.2, 2.0], -6.5, -1.0)
	for x in [-13.0, 13.0]:
		box(root, Vector3(0.16, 6.0, 0.16), Vector3(x, 3.0, 13.0), trim)
		lamp(root, Vector3(x, 5.7, 12.0), Color("#FFB765"), 1.8, 18.0)


func used_slots(site_root_xf: Transform3D) -> Array:
	var out := []
	for i in 9:
		var local := Vector3(-12.4 + (i % 5) * 3.2, 0.0, -3.7) if i < 5 else Vector3(-8.0 + (i - 5) * 4.6, 0.0, 4.0)
		out.append(site_root_xf * Transform3D(Basis(Vector3.UP, PI if i < 5 else PI * 0.85), local))
	return out


## New stock every game week: older cars with miles, wear and the odd hidden problem.
func _restock_used() -> void:
	used_week = _week()
	used_inventory.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 9000 + used_week
	var ids := VehicleCatalog.ids()
	var cols := VehicleCatalog.COLORS.keys()
	for i in 9:
		var mid: String = ids[r.randi() % ids.size()]
		if mid == "lumiere_vela" and r.randf() < 0.7:
			mid = "pellham_strand"
		var miles := r.randf_range(18000.0, 165000.0)
		var engine := clampf(100.0 - miles / 2500.0 + r.randf_range(-10.0, 10.0), 25.0, 100.0)
		var hidden := r.randf() < 0.3
		var rec := Vehicles.make_record(mid, {"color": cols[r.randi() % cols.size()], "miles": miles,
			"body": r.randf_range(55.0, 98.0), "engine": engine, "used": true, "owned": false, "fuel": r.randf_range(0.15, 0.6),
			"service": r.randf_range(10.0, 80.0), "dirt": r.randf_range(0.2, 0.6), "wheels": ["steel", "five_spoke", "turbine"][r.randi() % 3],
			"hidden_issue": hidden, "inspected": false})
		if hidden:
			rec["true_engine"] = maxf(10.0, engine - r.randf_range(25.0, 45.0))
		rec["ask"] = roundf(VehicleCatalog.market_value(rec) * 1.15 / 50.0) * 50.0
		rec["floor"] = roundf(VehicleCatalog.market_value(rec) * r.randf_range(0.86, 0.96) / 50.0) * 50.0
		rec["slot"] = i
		used_inventory.append(rec)


func _spawn_used() -> void:
	for c in _used_cars:
		if is_instance_valid(c):
			c.queue_free()
	_used_cars.clear()
	if not xf.has("auto_exchange"):
		return
	var slots := used_slots(xf.auto_exchange)
	for rec in used_inventory:
		var c := Car.new()
		c.display = true
		c.setup(rec)
		c.freeze = true
		c.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		c.action_provider = _used_actions
		c.action_handler = _used_do
		add_child(c)
		var t: Transform3D = slots[int(rec.get("slot", 0)) % slots.size()]
		c.global_transform = t
		var m := VehicleCatalog.get_model(rec.model)
		var tag := Label3D.new()
		tag.text = "%s\n%s mi\n%s" % [m.name, Vehicles._commas(float(rec.miles)), VPanel.money(float(rec.ask))]
		tag.font_size = 64
		tag.pixel_size = 0.0035
		tag.outline_size = 8
		tag.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		tag.position = Vector3(0, float(m.hgt) + 0.6, 0)
		_near_only(tag)
		c.add_child(tag)
		_used_cars.append(c)


func _used_actions(c: Car, _actor: Node) -> Array:
	var r := c.rec
	return [{"id": "look", "label": "Look it over (asking %s)" % VPanel.money(float(r.ask))},
		{"id": "offer", "label": "Make an offer"},
		{"id": "inspect", "label": "Pay a mechanic to inspect it ($90)", "enabled": not r.get("inspected", false)},
		{"id": "test", "label": "Test drive", "enabled": test_drive.is_empty()}]


func _used_do(c: Car, id: String, _actor: Node) -> void:
	var r := c.rec
	match id:
		"look":
			UI.notify(Vehicles.condition_text(r) + ("\nInspected: " + ("hidden engine trouble!" if r.get("hidden_issue", false) else "clean") if r.get("inspected", false) else ""), 8.0)
		"offer":
			var p: Control = load("res://vehicles/ui/haggle_panel.gd").new()
			p.set("rec", r)
			p.set("mode", "buy")
			UI.open_panel(p)
		"inspect":
			if Vehicles.charge(90.0, "Pre-purchase inspection", "vehicle_repair"):
				r["inspected"] = true
				if r.get("hidden_issue", false):
					r["engine"] = float(r.get("true_engine", r.engine))
					r["floor"] = roundf(float(r.floor) * 0.8 / 50.0) * 50.0
					UI.notify("Mechanic: \"Head gasket's going. I wouldn't pay sticker for this.\" Engine %d%%." % int(r.engine), 7.0)
				else:
					UI.notify("Mechanic: \"Solid car. Nothing hiding.\"", 5.0)
		"test":
			start_test_drive(str(r.model), str(r.color), "auto_exchange")


func used_seller_mood_ok() -> bool:
	return insulted_day != GameClock.day


## Close a used-car deal at a price. Hidden issues come with it if you skipped the inspection.
func buy_used(rec: Dictionary, price: float, pay := "auto") -> Dictionary:
	var name_: String = VehicleCatalog.get_model(rec.model).name
	var tax := roundf(price * TAX)
	if not Vehicles.charge(price + tax, "Bought used " + name_, "vehicle_purchase", pay):
		return {"ok": false, "reason": "Not enough money (%s with tax)." % VPanel.money(price + tax)}
	used_inventory.erase(rec)
	var r: Dictionary = rec.duplicate(true)
	if r.get("hidden_issue", false) and not r.get("inspected", false):
		r["engine"] = float(r.get("true_engine", r.engine))
	for k in ["ask", "floor", "slot", "hidden_issue", "true_engine", "inspected", "offers"]:
		r.erase(k)
	r["price_paid"] = price + tax
	r["plate"] = Vehicles.new_plate()
	r["bought_day"] = GameClock.day
	var id := Vehicles.add_vehicle(r)
	var t := delivery_spot("auto_exchange")
	Vehicles.place(id, t.origin, t.basis.get_euler().y)
	_spawn_used()
	Vehicles.stats.bought += 1
	Vehicles.vehicle_purchased.emit(id)
	return {"ok": true, "id": id}


func _used_desk_actions(_actor: Node) -> Array:
	return [{"id": "sell", "label": "Sell or trade in a car you drove here"}, {"id": "chat", "label": "Ask what's new on the lot"}]


func _used_desk_do(id: String, _actor: Node) -> void:
	match id:
		"sell":
			var here := []
			for cid in Vehicles.owned_ids():
				var r: Dictionary = Vehicles.db[cid]
				if str(r.status) == "parked" and Vehicles.location_of(cid).distance_to((xf.auto_exchange as Transform3D).origin) < 40.0:
					here.append(r)
			if here.is_empty():
				UI.notify("Ray: \"Drive it onto the lot and I'll take a look.\"")
				return
			var p: Control = load("res://vehicles/ui/haggle_panel.gd").new()
			p.set("rec", here[0])
			p.set("mode", "sell")
			p.set("choices", here)
			UI.open_panel(p)
		"chat":
			UI.notify("Ray: \"New trade-ins every Monday. Get anything inspected before you buy, friend.\"", 6.0)


func used_offer_for(rec: Dictionary) -> float:
	return roundf(VehicleCatalog.market_value(rec) * 0.72 / 50.0) * 50.0


## Sell an owned car to the used lot; it joins next week's stock.
func sell_to_lot(id: String, price: float) -> void:
	var r: Dictionary = Vehicles.db.get(id, {}).duplicate(true)
	Vehicles.sell(id, price, "Columbia Auto Exchange")
	if used_inventory.size() < 9 and not r.is_empty():
		r["owned"] = false
		r["used"] = true
		r["ask"] = roundf(VehicleCatalog.market_value(r) * 1.15 / 50.0) * 50.0
		r["floor"] = roundf(price * 1.05 / 50.0) * 50.0
		var taken := used_inventory.map(func(x): return int(x.get("slot", 0)))
		for i in 9:
			if not i in taken:
				r["slot"] = i
				break
		used_inventory.append(r)
		_spawn_used()


# ------------------------------------------------------------------------------------------ customs
func _build_customs(root: Node3D, s: Dictionary) -> void:
	var wall := _mat("BRICK_DOWNTOWN_C", Color("#6E3A2C"), 0.85)
	var h := 5.4
	box(root, Vector3(18.0, 0.05, 12.0), Vector3(0, 0.025, -5.0), _mat("SEALED_CONCRETE", Color("#9D9A93"), 0.6))
	_shell(root, -9.2, 9.2, -11.2, 1.0, h, wall, _mat("STANDING_SEAM", Color("#6C7378"), 0.5))
	_front(root, 1.0, h, [[-9.2, -8.0, false], [-0.6, 0.6, false], [8.0, 9.2, false]], wall, 4.4)
	box(root, Vector3(18.4, 1.0, 0.4), Vector3(0, h - 0.5, 1.0), wall)
	box(root, Vector3(14.0, 1.2, 0.3), Vector3(0, h + 0.8, 1.1), _mat("IRON_BLACK", Color("#1A1A1A"), 0.6))
	label(root, "RIDGELINE CUSTOMS", Vector3(0, h + 0.8, 1.3), 0.016, Color("#E8B923"))
	label(root, "PAINT · WHEELS · TUNING · REPAIR", Vector3(0, h + 0.15, 1.25), 0.006, Color("#F3F0E8"))
	for x in [-4.3, 4.3]:
		box(root, Vector3(6.5, 0.02, 9.0), Vector3(x, 0.06, -5.0), _mat("bay", Color(0.75, 0.65, 0.2), 0.7), false)
		lamp(root, Vector3(x, h - 0.6, -5.0), Color("#F2F6FF"), 1.6, 10.0)
		label(root, "DRIVE IN · PRESS E", Vector3(x, 0.08, -0.8), 0.006, Color("#18191A"), 0.0, 0).rotation.x = -PI * 0.5
		_zones.append({"kind": "customs", "id": "ridgeline", "center": root.transform * Vector3(x, 0, -5.0), "radius": 4.0})
	box(root, Vector3(3.0, 1.0, 0.8), Vector3(-6.5, 0.5, -10.2), _mat("GALV_STEEL", Color("#8E9396"), 0.5, 0.6))
	_person(root, Vector3(-6.5, 0.05, -10.9), 0.0, 303)
	spot(root, Vector3(-6.5, 1.0, -9.6), Vector3(3.2, 2.0, 1.2), "Mo, mechanic", _customs_desk_actions, _customs_desk_do)
	# Tire stacks and a tool chest for life.
	for i in 4:
		var t := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.33
		cm.bottom_radius = 0.33
		cm.height = 0.22
		t.mesh = cm
		t.material_override = _mat("tyre", Color(0.06, 0.06, 0.06), 0.9)
		t.position = Vector3(8.2, 0.11 + i * 0.22, -10.3)
		root.add_child(t)
	box(root, Vector3(1.2, 1.1, 0.5), Vector3(7.0, 0.55, -10.7), _mat("toolchest", Color(0.62, 0.08, 0.06), 0.4, 0.3))


func customs_zone_at(p: Vector3) -> bool:
	for z in _zones:
		if z.kind == "customs" and Vector2(p.x - z.center.x, p.z - z.center.z).length() < float(z.radius) and absf(p.y - z.center.y) < 3.0:
			return true
	return false


func customs_drop_spot() -> Transform3D:
	var t: Transform3D = xf.get("ridgeline", Transform3D.IDENTITY)
	return t * Transform3D(Basis.IDENTITY, Vector3(4.3, 0.15, -5.0))


func open_customs(c: Car) -> void:
	var p: Control = load("res://vehicles/ui/customs_panel.gd").new()
	p.set("car", c)
	UI.open_panel(p)


## A camera that looks at a car in a bay while the customs panel is open.
func bay_camera(c: Car, on: bool) -> void:
	if on:
		if _bay_cam == null:
			_bay_cam = Camera3D.new()
			_bay_cam.fov = 55.0
			add_child(_bay_cam)
		var t := c.global_transform
		var eye := t * Vector3(4.2, 2.3, 5.6)
		_bay_cam.look_at_from_position(eye, t.origin + Vector3.UP * 0.7)
		_bay_cam.make_current()
	elif _bay_cam:
		_bay_cam.current = false
		var p := GameState.get_player()
		if p and p.get("camera") is Camera3D:
			p.camera.make_current()


func orbit_bay_camera(c: Car, angle: float) -> void:
	if _bay_cam == null:
		return
	var t := c.global_transform
	var eye := t * (Basis(Vector3.UP, angle) * Vector3(0, 2.3, 7.0))
	_bay_cam.look_at_from_position(eye, t.origin + Vector3.UP * 0.7)


func _customs_desk_actions(_actor: Node) -> Array:
	var near := _nearest_owned(xf.ridgeline.origin, 30.0)
	return [{"id": "work", "label": "Work on my car parked here" + ("" if near else " (bring it in)"), "enabled": near != null},
		{"id": "can", "label": "Buy a gas can ($25)"}]


func _customs_desk_do(id: String, _actor: Node) -> void:
	match id:
		"work":
			var c := _nearest_owned(xf.ridgeline.origin, 30.0)
			if c:
				open_customs(c)
		"can":
			if Vehicles.charge(25.0, "Gas can", "fuel"):
				gas_cans += 1
				UI.notify("You bought a gas can (2 gallons). Use it on a car that ran dry.")


func _nearest_owned(p: Vector3, r: float) -> Car:
	var best: Car = null
	var bd := r
	for id in Vehicles.nodes:
		var c = Vehicles.nodes[id]
		if is_instance_valid(c) and (c.owned_by_player or c.rec.get("stolen_by_player", false)) and c.driver == null:
			var d: float = c.global_position.distance_to(p)
			if d < bd:
				bd = d
				best = c
	return best


## Repair prices: body by damage, engine by damage, tyres each, service flat.
func repair_quote(r: Dictionary) -> Dictionary:
	var m := VehicleCatalog.get_model(r.model)
	var lux := float(VehicleCatalog.CLASS_INSURANCE.get(m.get("class", "midsize"), 1.0))
	var body := roundf((100.0 - float(r.get("body", 100.0))) * 18.0 * lux)
	var engine := roundf((100.0 - float(r.get("engine", 100.0))) * 32.0 * lux)
	var tires := (4 - Vehicles._bits(int(r.get("tires", 15)))) * 140.0
	var service := 89.0 if float(r.get("service", 100.0)) < 60.0 else 0.0
	return {"body": body, "engine": engine, "tires": tires, "service": service, "wash": 15.0 if float(r.get("dirt", 0.0)) > 0.2 else 0.0}


# ------------------------------------------------------------------------------------------ gas
func _build_gas(root: Node3D, s: Dictionary) -> void:
	var canopy := _mat("gas_canopy", Color("#F3F0E8"), 0.6)
	var band := _mat("gas_band", [Color("#1F6E6E"), Color("#A8322A"), Color("#142B4E")][abs(hash(s.id)) % 3], 0.5)
	box(root, Vector3(14.0, 0.5, 9.0), Vector3(0, 5.0, 2.0), canopy, false)
	box(root, Vector3(14.1, 0.5, 9.1), Vector3(0, 5.0, 2.0), band, false).scale = Vector3(1.0, 0.5, 1.0)
	box(root, Vector3(13.0, 0.04, 8.0), Vector3(0, 4.74, 2.0), _emissive(Color("#EAF0FF")), false)
	for x in [-5.0, 5.0]:
		for z in [0.0, 4.0]:
			box(root, Vector3(0.35, 4.8, 0.35), Vector3(x, 2.4, z), canopy)
	lamp(root, Vector3(-3.0, 4.4, 2.0), Color("#EAF0FF"), 1.8, 12.0)
	lamp(root, Vector3(3.0, 4.4, 2.0), Color("#EAF0FF"), 1.8, 12.0)
	for i in 2:
		var x := -2.5 + i * 5.0
		box(root, Vector3(1.0, 0.18, 4.8), Vector3(x, 0.09, 2.0), _mat("CONCRETE_AGED", Color("#A6A29A")))
		for z in [0.8, 3.2]:
			box(root, Vector3(0.7, 1.7, 0.5), Vector3(x, 1.03, z), _mat("pump", Color(0.85, 0.85, 0.83), 0.4), true)
			box(root, Vector3(0.5, 0.3, 0.52), Vector3(x, 1.5, z), _emissive(Color(0.2, 0.6, 0.4)), false)
			spot(root, Vector3(x, 1.1, z), Vector3(1.4, 2.0, 1.2), "%s pump" % s.name, _pump_actions.bind(s.id), _pump_do.bind(s.id))
	if s.get("ev", false):
		for z in [-5.0, -2.0]:
			box(root, Vector3(0.5, 1.5, 0.35), Vector3(6.5, 0.75, z), _mat("charger", Color("#1F6E6E"), 0.4))
			spot(root, Vector3(6.5, 1.0, z), Vector3(1.0, 2.0, 1.0), "EV charger", _pump_actions.bind(s.id + ":ev"), _pump_do.bind(s.id + ":ev"))
	# Mini mart at the back.
	var wall := _mat("BRICK_DOWNTOWN_B", Color("#B0623F"), 0.85)
	_shell(root, -7.0, 3.0, -9.6, -4.4, 3.4, wall, _mat("TPO_ROOF", Color("#D9D9D4")))
	_front(root, -4.4, 3.4, [[-7.0, -3.2, true], [-1.8, 3.0, true]], wall)
	box(root, Vector3(10.0, 0.06, 5.0), Vector3(-2.0, 0.03, -7.0), _mat("VCT_A", Color("#D8D3C6"), 0.5))
	box(root, Vector3(2.4, 1.0, 0.7), Vector3(1.0, 0.5, -8.6), _mat("counter", Color(0.3, 0.3, 0.32), 0.5))
	_person(root, Vector3(1.0, 0.05, -9.2), 0.0, abs(hash(s.id)))
	lamp(root, Vector3(-2.0, 3.0, -7.0), Color("#F2F6FF"), 1.0, 7.0)
	spot(root, Vector3(1.0, 1.0, -8.1), Vector3(2.6, 2.0, 1.0), "%s register" % s.name, _mart_actions.bind(s.id), _mart_do.bind(s.id))
	label(root, s.name.to_upper(), Vector3(-2.0, 3.8, -4.3), 0.012, Color("#F3F0E8"))
	# Price sign by the road.
	box(root, Vector3(0.25, 5.0, 0.25), Vector3(-9.5, 2.5, 8.8), _mat("IRON_BLACK", Color("#1A1A1A")))
	box(root, Vector3(2.6, 1.8, 0.3), Vector3(-9.5, 5.6, 8.8), band)
	var pl := label(root, "", Vector3(-9.5, 5.6, 9.0), 0.01, Color("#E8B923"))
	pl.set_meta("price_sign", s.id)
	_zones.append({"kind": "gas", "id": s.id, "center": root.transform * Vector3(0, 0, 2.0), "radius": 9.0})
	_update_price_signs()


func _update_price_signs() -> void:
	for l in find_children("*", "Label3D", true, false):
		if l.has_meta("price_sign"):
			var sid: String = l.get_meta("price_sign")
			l.text = "%s\nREG $%.2f" % [site_by_id[sid].name.to_upper(), float(fuel_prices.get(sid, 3.1))]


func fuel_price(site_id: String) -> float:
	if site_id.ends_with(":ev"):
		return 0.38   # $/kWh fast charging
	return float(fuel_prices.get(site_id, 3.1))


func _pump_actions(_actor: Node, site_id: String) -> Array:
	var c := _nearest_owned((xf[site_id.split(":")[0]] as Transform3D).origin, 14.0)
	var ev := site_id.ends_with(":ev")
	var out := []
	if c and VehicleCatalog.is_electric(str(c.rec.model)) != ev:
		out.append({"id": "wrong", "label": "Wrong pump for your %s" % c.model.name, "enabled": false})
	else:
		out.append({"id": "fill", "label": ("Charge" if ev else "Fill up") + (" your %s" % c.model.name if c else " (park a car here)"), "enabled": c != null})
	if not ev:
		out.append({"id": "can", "label": "Fill a gas can (%d owned)" % gas_cans, "enabled": gas_cans > 0})
	return out


func _pump_do(id: String, _actor: Node, site_id: String) -> void:
	match id:
		"fill":
			var c := _nearest_owned((xf[site_id.split(":")[0]] as Transform3D).origin, 14.0)
			if c:
				var p: Control = load("res://vehicles/ui/fuel_panel.gd").new()
				p.set("car", c)
				p.set("site_id", site_id)
				p.set("price", fuel_price(site_id))
				UI.open_panel(p)
		"can":
			UI.notify("Gas cans come full when you buy them. Pour one into a dry car from the car's menu.")


## Buy fuel: gallons (or kWh) into a car. Returns the cost charged, 0 if it failed.
func refuel(c: Car, units: float, site_id: String, method := "auto") -> float:
	var m := c.model
	var ev := VehicleCatalog.is_electric(str(c.rec.model))
	var cap := float(m.get("kwh", 60.0)) if ev else float(m.tank)
	units = minf(units, (1.0 - float(c.rec.fuel)) * cap)
	if units <= 0.01:
		return 0.0
	var cost := snappedf(units * fuel_price(site_id), 0.01)
	if not Vehicles.charge(cost, ("Charging" if ev else "Gas") + " at " + str(site_by_id[site_id.split(":")[0]].name), "fuel", method):
		return 0.0
	c.rec["fuel"] = minf(1.0, float(c.rec.fuel) + units / cap)
	c._engine_on = false
	return cost


func _mart_actions(_actor: Node, _site_id: String) -> Array:
	return [{"id": "can", "label": "Buy a gas can, filled ($32)"}, {"id": "wash", "label": "Buy a car wash token ($12)"}]


func _mart_do(id: String, _actor: Node, site_id: String) -> void:
	match id:
		"can":
			if Vehicles.charge(25.0 + 2.0 * fuel_price(site_id), "Gas can", "fuel"):
				gas_cans += 1
				UI.notify("Gas can (2 gallons). Pour it into a dry car from the car's menu.")
		"wash":
			var c := _nearest_owned((xf[site_id] as Transform3D).origin, 20.0)
			if c and Vehicles.charge(12.0, "Car wash", "vehicle_repair"):
				c.rec["dirt"] = 0.0
				c._apply_condition()
				UI.notify("Your %s comes out gleaming." % c.model.name)
			elif c == null:
				UI.notify("Park your car by the pumps first.")


func pour_gas_can(c: Car) -> bool:
	if gas_cans <= 0 or VehicleCatalog.is_electric(str(c.rec.model)):
		return false
	gas_cans -= 1
	c.rec["fuel"] = minf(1.0, float(c.rec.fuel) + 2.0 / maxf(1.0, float(c.model.tank)))
	UI.notify("You pour in the gas can.")
	return true


# ------------------------------------------------------------------------------------------ impound
func _build_impound(root: Node3D, s: Dictionary) -> void:
	var fence := _mat("GALV_STEEL", Color("#8E9396"), 0.5, 0.6)
	var w := float(s.w)
	var d := float(s.d)
	for side in [-1.0, 1.0]:
		box(root, Vector3(0.08, 2.4, d - 1.0), Vector3(side * (w * 0.5 - 0.5), 1.2, 0), fence)
	box(root, Vector3(w - 1.0, 2.4, 0.08), Vector3(0, 1.2, -d * 0.5 + 0.5), fence)
	box(root, Vector3(w * 0.5 - 5.0, 2.4, 0.08), Vector3(-w * 0.25 - 2.25, 1.2, d * 0.5 - 0.5), fence)
	box(root, Vector3(w * 0.5 - 5.0, 2.4, 0.08), Vector3(w * 0.25 + 2.25, 1.2, d * 0.5 - 0.5), fence)
	var wall := _mat("CONCRETE_BOARDFORM", Color("#9C988F"), 0.9)
	_shell(root, 5.0, 12.5, -12.0, -7.5, 3.0, wall, _mat("TPO_ROOF", Color("#D9D9D4")))
	_front(root, -7.5, 3.0, [[5.0, 7.0, false], [8.2, 12.5, true]], wall)
	box(root, Vector3(2.0, 1.0, 0.7), Vector3(10.0, 0.5, -10.0), _mat("counter", Color(0.3, 0.3, 0.32), 0.5))
	_person(root, Vector3(10.0, 0.05, -10.8), 0.0, 404)
	spot(root, Vector3(10.0, 1.0, -9.4), Vector3(2.4, 2.0, 1.0), "Impound clerk", _impound_actions, _impound_do)
	label(root, "CITY OF CATHEDRAL MOUNT · IMPOUND", Vector3(8.75, 3.4, -7.4), 0.007, Color("#F3F0E8"))
	lamp(root, Vector3(0, 6.0, 0), Color("#FFB765"), 2.0, 22.0)
	box(root, Vector3(0.2, 6.2, 0.2), Vector3(0, 3.1, -0.0), fence)


func impound_spot(id: String) -> Transform3D:
	var t: Transform3D = xf.get("impound", Transform3D(Basis.IDENTITY, Vector3(-512, -5, -100)))
	var n: int = abs(hash(id)) % 8
	return t * Transform3D(Basis(Vector3.UP, PI), Vector3(-10.0 + (n % 4) * 3.4, 0.15, -8.0 + (n / 4) * 7.0))


func _spawn_impound() -> void:
	if not _built:
		return
	for id in _impound_cars.keys():
		if not Vehicles.db.has(id) or str(Vehicles.db[id].get("status", "")) != "impounded":
			if is_instance_valid(_impound_cars[id]):
				_impound_cars[id].queue_free()
			_impound_cars.erase(id)
	for id in Vehicles.db:
		var r: Dictionary = Vehicles.db[id]
		if str(r.get("status", "")) == "impounded" and not _impound_cars.has(id):
			var c := Car.new()
			c.display = true
			c.setup(r)
			c.freeze = true
			c.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
			c.action_provider = func(_c, _a): return [{"id": "fee", "label": "Impounded: release costs %s at the office" % VPanel.money(Vehicles.impound_fee(id)), "enabled": false}]
			add_child(c)
			c.global_transform = impound_spot(id)
			_impound_cars[id] = c


func _impound_actions(_actor: Node) -> Array:
	var out := []
	for id in Vehicles.db:
		var r: Dictionary = Vehicles.db[id]
		if str(r.get("status", "")) == "impounded":
			out.append({"id": "release:" + id, "label": "Release %s (%s) for %s" % [VehicleCatalog.get_model(r.model).name, r.plate, VPanel.money(Vehicles.impound_fee(id))]})
	if out.is_empty():
		out.append({"id": "none", "label": "Nothing of yours here", "enabled": false})
	return out


func _impound_do(id: String, _actor: Node) -> void:
	if id.begins_with("release:"):
		var vid := id.substr(8)
		if _impound_cars.has(vid) and is_instance_valid(_impound_cars[vid]):
			_impound_cars[vid].queue_free()
			_impound_cars.erase(vid)
		Vehicles.release_from_impound(vid)


# ------------------------------------------------------------------------------------------ chop shop
func _build_chop(root: Node3D, s: Dictionary) -> void:
	var wall := _mat("BRICK_DOWNTOWN_C", Color("#6E3A2C"), 0.9)
	_shell(root, -6.0, 6.0, -7.5, 0.5, 4.2, wall, _mat("ASPHALT_SHINGLE", Color("#3F3E3C")))
	_front(root, 0.5, 4.2, [[-6.0, -3.0, false], [3.0, 6.0, false]], wall)
	var door := box(root, Vector3(6.0, 1.2, 0.1), Vector3(0, 3.4, 0.5), _mat("rollup", Color(0.35, 0.36, 0.34), 0.6, 0.4), false)
	door.name = "RollUp"
	label(root, "NO QUESTIONS AUTO", Vector3(0, 4.6, 0.7), 0.008, Color("#FF3B2F"))
	lamp(root, Vector3(0, 3.6, -3.5), Color("#FFB765"), 1.0, 9.0)
	_person(root, Vector3(-4.5, 0.05, -5.5), 0.6, 505)
	_zones.append({"kind": "chop", "id": "chop", "center": root.transform * Vector3(0, 0, -3.0), "radius": 4.5})
	spot(root, Vector3(-4.5, 1.0, -4.8), Vector3(1.4, 2.0, 1.4), "Vic", _chop_actions, _chop_do)


func _chop_car() -> Car:
	var z: Dictionary = _zones.filter(func(z): return z.kind == "chop")[0]
	for id in Vehicles.nodes:
		var c = Vehicles.nodes[id]
		if is_instance_valid(c) and c.driver == null and c.global_position.distance_to(z.center) < float(z.radius) + 2.0:
			return c
	return null


func _chop_actions(_actor: Node) -> Array:
	var c := _chop_car()
	if c == null:
		return [{"id": "hint", "label": "Vic: \"Bring me something hot. Park it inside.\""}]
	if c.owned_by_player:
		return [{"id": "hint", "label": "Vic: \"That one's got your name on the title. Not interested.\""}]
	return [{"id": "sell", "label": "Sell the %s for %s, no questions" % [c.model.name, VPanel.money(chop_price(c.rec))]}]


func chop_price(r: Dictionary) -> float:
	return roundf(VehicleCatalog.market_value(r) * 0.14 * clampf(float(r.get("body", 100.0)) / 100.0, 0.3, 1.0) / 10.0) * 10.0


func _chop_do(id: String, _actor: Node) -> void:
	if id != "sell":
		return
	var c := _chop_car()
	if c == null or c.owned_by_player:
		return
	var price := chop_price(c.rec)
	Vehicles.credit(price, "Cash from No Questions Auto", "income")
	var rid := c.record_id
	if rid != "" and Vehicles.db.has(rid):
		Vehicles.despawn(rid)
		Vehicles.db.erase(rid)
	elif is_instance_valid(c):
		c.queue_free()
	UI.notify("Vic counts out %s. The car is in pieces by morning." % VPanel.money(price), 5.0)
	var life := get_node_or_null("/root/Life")
	if life and life.has_method("set_flag"):
		life.set_flag("vehicle.sold_hot_car", true)


# ------------------------------------------------------------------------------------------ garages
func _build_decks() -> void:
	for b in CityData.buildings:
		if str(b.get("typology", "")) != "parking":
			continue
		var fp: Array = b.footprintCm
		var t: Transform3D = CityData.building_transform(str(b.id))
		var entry := t * Vector3(float(fp[0]) / 200.0, 0, -5.0)
		entry.y = _ground(Vector3(entry.x, 60.0, entry.z))
		var yaw := t.basis.get_euler().y + PI
		var root := Node3D.new()
		root.name = "Deck_" + str(b.id)
		root.transform = Transform3D(Basis(Vector3.UP, yaw), entry)
		add_child(root)
		var gid := "deck:" + str(b.id)
		_garage_zone(root, gid, str(b.get("name", "Parking deck")), "PUBLIC PARKING  $%d/HR" % int(DECK_RATE))
		_public[gid] = ({"id": gid, "name": str(b.get("name", "Parking deck")), "position": entry, "yaw": yaw, "capacity": 6,
			"kind": "deck", "fee_hour": DECK_RATE, "cap": DECK_CAP, "private": false})


func _garage_zone(root: Node3D, gid: String, name_: String, sign: String) -> void:
	box(root, Vector3(5.0, 0.02, 7.0), Vector3(0, 0.03, 0), _mat("garage_zone", Color(0.2, 0.45, 0.75, 1.0), 0.6), false)
	box(root, Vector3(0.6, 1.3, 0.4), Vector3(3.2, 0.65, -2.5), _mat("GALV_STEEL", Color("#8E9396"), 0.4, 0.6))
	var l := label(root, sign + "\nDRIVE IN · PRESS E TO STORE", Vector3(0, 3.0, -3.6), 0.008, Color("#F3F0E8"))
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	spot(root, Vector3(3.2, 1.0, -2.5), Vector3(1.0, 2.0, 1.0), name_ + " kiosk", _garage_actions.bind(gid), _garage_do.bind(gid))
	_zones.append({"kind": "garage", "id": gid, "center": root.global_transform.origin if root.is_inside_tree() else root.transform.origin, "radius": 4.5})


func _build_property_garages() -> void:
	for k in _garage_markers:
		if is_instance_valid(_garage_markers[k]):
			_garage_markers[k].queue_free()
	_garage_markers.clear()
	_zones = _zones.filter(func(z): return not (z.kind == "garage" and not str(z.id).begins_with("deck:")))
	var prop := get_node_or_null("/root/Property")
	if prop == null or not prop.has_method("garages"):
		return
	for g in prop.garages():
		var gid := str(g.id)
		if gid.begins_with("deck:"):
			continue
		var pos: Vector3 = g.get("position", Vector3.ZERO)
		var root := Node3D.new()
		root.name = "Garage_" + gid.validate_node_name()
		root.transform = Transform3D(Basis(Vector3.UP, float(g.get("yaw", 0.0))), pos)
		add_child(root)
		_garage_zone(root, gid, str(g.get("name", "Your garage")), str(g.get("name", "YOUR GARAGE")).to_upper())
		_garage_markers[gid] = root


func public_garages() -> Array:
	return _public.values()


func garage_zone_at(p: Vector3) -> String:
	for z in _zones:
		if z.kind == "garage" and Vector2(p.x - z.center.x, p.z - z.center.z).length() < float(z.radius) and absf(p.y - z.center.y) < 4.0:
			return str(z.id)
	return ""


func garage_exit(gid: String, pos: Vector3, yaw: float) -> Transform3D:
	for z in _zones:
		if z.kind == "garage" and str(z.id) == gid:
			return Transform3D(Basis(Vector3.UP, yaw + PI), z.center + Vector3.UP * 0.2)
	return Transform3D(Basis(Vector3.UP, yaw), pos + Vector3.UP * 0.2)


func _garage_actions(_actor: Node, gid: String) -> Array:
	var out := []
	for id in Vehicles.cars_in_garage(gid):
		var r: Dictionary = Vehicles.db[id]
		out.append({"id": "out:" + id, "label": "Take out the %s (%s)" % [VehicleCatalog.get_model(r.model).name, r.plate]})
	if out.is_empty():
		out.append({"id": "none", "label": "No cars stored here. Drive onto the blue pad and press E.", "enabled": false})
	return out


func _garage_do(id: String, _actor: Node, _gid: String) -> void:
	if id.begins_with("out:"):
		var c := Vehicles.retrieve_from_garage(id.substr(4))
		if c:
			UI.notify("Your %s rolls out." % c.model.name)


func paid_lot_at(_p: Vector3) -> Dictionary:
	return {}


## Customer parking on any vehicle site is free and legal.
func free_lot_at(p: Vector3) -> bool:
	for sid in xf:
		var t: Transform3D = xf[sid]
		var l := t.affine_inverse() * p
		var s: Dictionary = site_by_id[sid]
		if absf(l.x) < float(s.w) * 0.5 + 1.0 and absf(l.z) < float(s.d) * 0.5 + 1.0 and absf(l.y) < 3.0:
			return true
	return false


# ------------------------------------------------------------------------------------------ map, days, save
func map_markers() -> Array:
	var out := []
	var cols := {"dealer": Color("#80B4D9"), "used": Color("#E8B923"), "customs": Color("#FF4FA3"), "gas": Color("#7E9C5B"),
		"impound": Color("#A8322A"), "chop": Color("#6E3A2C")}
	for s in SITES:
		if not xf.has(s.id):
			continue
		var o := (xf[s.id] as Transform3D).origin
		var lbl: String = s.name
		if s.kind == "gas":
			lbl += " $%.2f" % float(fuel_prices.get(s.id, 3.0))
		out.append({"pos": Vector2(o.x, o.z), "label": lbl, "color": cols.get(s.kind, Color.WHITE), "kind": s.kind})
	for g in public_garages():
		var p: Vector3 = g.position
		out.append({"pos": Vector2(p.x, p.z), "label": "P " + str(g.name), "color": Color("#4FC3FF"), "kind": "garage"})
	return out


func on_day() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = GameClock.day * 31
	for s in SITES:
		if s.kind == "gas":
			fuel_prices[s.id] = snappedf(clampf(float(s.price) + r.randf_range(-0.18, 0.22), 2.6, 4.2), 0.01)
	_update_price_signs()
	if used_week != _week():
		_restock_used()
		_spawn_used()


func reset_inventory() -> void:
	used_inventory.clear()
	used_week = -1
	gas_cans = 0
	if _built:
		_restock_used()
		_spawn_used()


func save_data() -> Dictionary:
	return {"used": used_inventory.duplicate(true), "used_week": used_week, "fuel": fuel_prices.duplicate(),
		"cans": gas_cans, "insulted": insulted_day}


func load_data(d: Dictionary) -> void:
	used_inventory = d.get("used", [])
	used_week = int(d.get("used_week", -1))
	fuel_prices.merge(d.get("fuel", {}), true)
	gas_cans = int(d.get("cans", 0))
	insulted_day = int(d.get("insulted", -10))
	if _built:
		_spawn_used()
		_update_price_signs()
