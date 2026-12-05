extends Node3D
## Economy objects in the city (added under GameState.world by the Property autoload):
## ATMs on storefronts (Bluebird Savings ones are free), the teller window and the listings board
## inside Bluebird Savings Bank, FOR RENT / FOR SALE signs in front of listed places near the
## player, garage pads at the player's homes, map markers, and the B (finances) / H (homes) keys.

const ATM_OPERATORS := [["Bluebird Savings", true], ["Piedmont Federal", false], ["Old Well Credit Union", false]]
const ATM_TYPES := ["cafe", "retail", "takeout", "deli", "bakery", "pizza", "bookstore", "clothing"]
const ATM_PER_DISTRICT := 3
const SIGN_RADIUS := 90.0
const GARAGE_RADIUS := 160.0
const BANK_HOURS := {0: [9, 17], 1: [9, 17], 2: [9, 17], 3: [9, 17], 4: [9, 17], 5: [9, 13]}

var atms: Array = []          # [{node, pos, operator, in_network, building}]
var teller: Node3D
var _signs: Dictionary = {}    # building id -> Node3D
var _garages: Dictionary = {}  # garage id -> Node3D
var _timer := 0.0
var _mat_cache: Dictionary = {}


func _ready() -> void:
	add_to_group("map_markers")
	_ensure_inputs()
	_place_atms()
	_place_bank_interior()
	var prop := get_node("/root/Property")
	prop.garages_changed.connect(_refresh_garages)
	prop.changed.connect(func(): _timer = 10.0)
	_refresh_garages.call_deferred()


static func _ensure_inputs() -> void:
	for pair in [["finances", KEY_B], ["homes", KEY_H]]:
		if not InputMap.has_action(pair[0]):
			InputMap.add_action(pair[0])
			var ev := InputEventKey.new()
			ev.physical_keycode = pair[1]
			InputMap.action_add_event(pair[0], ev)


func _unhandled_input(event: InputEvent) -> void:
	if not GameState.in_game or UI.is_panel_open() or not (event is InputEventKey):
		return
	if event.is_action_pressed("finances"):
		get_node("/root/Bank").open_finances()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("homes"):
		get_node("/root/Property").open_properties()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_timer += delta
	if _timer < 2.0:
		return
	_timer = 0.0
	_refresh_signs()


# --- Materials and meshes ----------------------------------------------------------------

func _mat(key: String, color: Color, emissive: float = 0.0, metal: float = 0.0) -> StandardMaterial3D:
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metal
	m.roughness = 0.45
	if emissive > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emissive
	_mat_cache[key] = m
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _label(parent: Node3D, text: String, pos: Vector3, size: int = 48, color: Color = Color.WHITE) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.004
	l.modulate = color
	l.outline_size = 10
	l.position = pos
	l.font = UI.title_font
	parent.add_child(l)
	return l


func _body(parent: Node3D, size: Vector3, center: Vector3, layer: int) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.collision_layer = layer
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position = center
	sb.add_child(cs)
	parent.add_child(sb)
	return sb


# --- ATMs --------------------------------------------------------------------------------

func _place_atms() -> void:
	var bank_id: String = get_node("/root/Bank").BANK_BUILDING
	if not CityData.building(bank_id).is_empty():
		var fp: Array = CityData.building(bank_id).get("footprintCm", [1800, 2400])
		_make_atm(bank_id, float(fp[0]) / 100.0 - 1.4, "Bluebird Savings", true)
	var per_district := {}
	var cands: Array = []
	for b in CityData.buildings:
		var biz: Variant = b.get("business")
		if not (biz is Dictionary) or str(biz.get("type", "")) not in ATM_TYPES:
			continue
		cands.append([absi(hash(str(b.id) + "atm")), b])
	cands.sort_custom(func(a, b): return a[0] < b[0])
	var i := 0
	for c in cands:
		var b: Dictionary = c[1]
		var d := str(b.district)
		if int(per_district.get(d, 0)) >= ATM_PER_DISTRICT:
			continue
		per_district[d] = int(per_district.get(d, 0)) + 1
		var op: Array = ATM_OPERATORS[i % ATM_OPERATORS.size()]
		i += 1
		_make_atm(str(b.id), 0.9, op[0], op[1])


func _make_atm(bid: String, x_local: float, operator: String, in_network: bool) -> void:
	var xf := CityData.building_transform(bid)
	var root := Node3D.new()
	root.name = "ATM_%s" % bid
	add_child(root)
	# Against the facade, screen toward the street (local -z).
	root.global_transform = xf * Transform3D(Basis.IDENTITY, Vector3(x_local, 0.0, -0.32))
	var body := _body(root, Vector3(0.75, 1.65, 0.6), Vector3(0, 0.825, 0), 1)
	var col := Color("#1C4E80") if in_network else (Color("#5B2333") if operator.begins_with("Piedmont") else Color("#2E5E3A"))
	_box(body, Vector3(0.75, 1.65, 0.6), Vector3(0, 0.825, 0), _mat("atm_body", Color("#55595E"), 0.0, 0.6))
	_box(body, Vector3(0.77, 0.28, 0.62), Vector3(0, 1.79, 0), _mat("atm_brand_" + operator, col, 1.2))
	_box(body, Vector3(0.5, 0.36, 0.02), Vector3(0, 1.28, -0.31), _mat("atm_screen", Color("#5FB6E8"), 2.0))
	_box(body, Vector3(0.6, 0.06, 0.24), Vector3(0, 1.0, -0.38), _mat("atm_shelf", Color("#2B2E31"), 0.0, 0.4))
	_box(body, Vector3(0.22, 0.03, 0.02), Vector3(0.15, 1.12, -0.31), _mat("atm_slot", Color("#101010")))
	var lab := _label(body, operator.to_upper(), Vector3(0, 1.79, -0.32), 28, Color.WHITE)
	lab.rotation.y = PI
	var it := AtmInteractable.new()
	it.operator = operator
	it.in_network = in_network
	it.display_name = "%s ATM" % operator
	body.add_child(it)
	atms.append({"node": root, "pos": root.global_position, "operator": operator, "in_network": in_network, "building": bid})


class AtmInteractable extends Interactable:
	var operator := ""
	var in_network := true

	func get_actions(_actor: Node) -> Array[Dictionary]:
		return [{"id": "use_atm", "label": "Use ATM" + ("" if in_network else " (fee $3)"), "minutes": 2}]

	func perform(action_id: String, actor: Node) -> void:
		var s: Control = load("res://economy/ui/atm_screen.gd").new()
		s.setup(operator, in_network)
		UI.open_panel(s)
		s.reset_size()
		UI.center(s)
		super.perform(action_id, actor)


# --- Inside the bank ----------------------------------------------------------------------

func _place_bank_interior() -> void:
	var bank_id: String = get_node("/root/Bank").BANK_BUILDING
	var hall: Dictionary = {}
	for r in CityData.rooms_for_building(bank_id):
		if str(r.roomType) == "banking_hall":
			hall = r
			break
	if hall.is_empty():
		return
	var rc: Array = hall.rect
	var y := float(hall.y)
	var door_z := float(rc[1])
	for o in hall.get("openings", []):
		if str(o.get("type", "")) == "door":
			door_z = float(o.position[2])
			break
	var far_z := float(rc[3]) if absf(door_z - float(rc[1])) < absf(door_z - float(rc[3])) else float(rc[1])
	var toward := signf(door_z - far_z)   # +1 if the door is at larger z
	var cx := (float(rc[0]) + float(rc[2])) * 0.5
	var w := (float(rc[2]) - float(rc[0])) * 0.6
	var xf := CityData.building_transform(bank_id)
	teller = Node3D.new()
	teller.name = "BankTeller"
	add_child(teller)
	teller.global_transform = xf * Transform3D(Basis(Vector3.UP, 0.0 if toward > 0 else PI), Vector3(cx, y, far_z + toward * 1.6))
	# Counter (the customer side faces local +z of this node, toward the door).
	var counter := _body(teller, Vector3(w, 1.1, 0.7), Vector3(0, 0.55, 0), 1)
	_box(counter, Vector3(w, 1.1, 0.7), Vector3(0, 0.55, 0), _mat("counter_wood", Color("#6B4A2F")))
	_box(counter, Vector3(w + 0.1, 0.05, 0.8), Vector3(0, 1.12, 0), _mat("counter_top", Color("#D8D2C4")))
	_box(counter, Vector3(w, 0.6, 0.02), Vector3(0, 1.45, 0.05), _mat("counter_glass", Color(0.8, 0.9, 1.0, 1.0), 0.15))
	var sign := _label(counter, "BLUEBIRD SAVINGS  ·  TELLERS", Vector3(0, 2.15, 0.3), 56, Color("#E6C36A"))
	sign.rotation.y = 0.0
	var hours := _label(counter, "Mon–Fri 9–5  ·  Sat 9–1", Vector3(0, 1.92, 0.3), 30, Color.WHITE)
	hours.rotation.y = 0.0
	var it := TellerInteractable.new()
	it.display_name = "Teller window"
	it.hours = BANK_HOURS
	counter.add_child(it)
	# Listings board by the entrance side.
	var board := _body(teller, Vector3(1.4, 1.8, 0.1), Vector3(0, 0.9, 0), 1)
	board.position = Vector3(-w * 0.5 - 0.9, 0, 2.2)
	_box(board, Vector3(1.4, 1.2, 0.06), Vector3(0, 1.3, 0), _mat("board", Color("#F3F0E8")))
	_box(board, Vector3(0.06, 0.8, 0.06), Vector3(0, 0.4, 0), _mat("atm_body", Color("#55595E"), 0.0, 0.6))
	_label(board, "HOMES FOR RENT\n& FOR SALE", Vector3(0, 1.45, 0.05), 40, Color("#142B4E")).outline_size = 0
	var bi := ListingsBoard.new()
	bi.display_name = "Listings board"
	board.add_child(bi)


class TellerInteractable extends Interactable:
	var hours := {}

	func is_open() -> bool:
		var h: Array = hours.get(GameClock.weekday, [])
		return not h.is_empty() and GameClock.hour_f >= float(h[0]) and GameClock.hour_f < float(h[1])

	func get_actions(_actor: Node) -> Array[Dictionary]:
		if not is_open():
			return [{"id": "teller_closed", "label": "Closed (use the ATM outside)"}]
		return [{"id": "talk_teller", "label": "Talk to the teller", "minutes": 5}]

	func perform(action_id: String, actor: Node) -> void:
		if action_id == "talk_teller" and is_open():
			var p: Control = load("res://economy/ui/teller_panel.gd").new()
			UI.open_panel(p)
			p.reset_size()
			UI.center(p)
		else:
			UI.notify("The bank is closed. Hours: Mon–Fri 9–5, Sat 9–1.")
		super.perform(action_id, actor)


class ListingsBoard extends Interactable:
	func get_actions(_actor: Node) -> Array[Dictionary]:
		return [{"id": "read_listings", "label": "Read the listings"}]

	func perform(action_id: String, actor: Node) -> void:
		(Engine.get_main_loop() as SceneTree).root.get_node("Property").open_properties()
		super.perform(action_id, actor)


# --- Listing signs ------------------------------------------------------------------------

func _refresh_signs() -> void:
	var pl := GameState.get_player()
	if pl == null:
		return
	var prop := get_node("/root/Property")
	var want := {}
	for bid in CityData.buildings_near(pl.global_position, SIGN_RADIUS):
		var listed: Array = prop.units_in_building(bid).filter(func(p): return prop.is_listed(p))
		if not listed.is_empty():
			want[bid] = listed
	for bid in _signs.keys():
		if not want.has(bid):
			_signs[bid].queue_free()
			_signs.erase(bid)
	for bid in want:
		var key := str(want[bid])
		if _signs.has(bid) and _signs[bid].get_meta("key", "") == key:
			continue
		if _signs.has(bid):
			_signs[bid].queue_free()
		_signs[bid] = _make_sign(bid, want[bid])
		_signs[bid].set_meta("key", key)


func _make_sign(bid: String, pids: Array) -> Node3D:
	var prop := get_node("/root/Property")
	var bank := get_node("/root/Bank")
	var root := Node3D.new()
	add_child(root)
	var xf := CityData.building_transform(bid)
	var fp: Array = CityData.building(bid).get("footprintCm", [800, 800])
	var house := str(CityData.building(bid).get("typology", "")) == "house"
	root.global_transform = xf * Transform3D(Basis(Vector3.UP, PI), Vector3(float(fp[0]) / 100.0 * (0.2 if house else 0.85), 0.0, -(2.2 if house else 0.6)))
	var body := _body(root, Vector3(0.9, 1.6, 0.2), Vector3(0, 0.8, 0), 4)
	_box(body, Vector3(0.06, 1.3, 0.06), Vector3(-0.38, 0.65, 0), _mat("post", Color("#F3F0E8")))
	_box(body, Vector3(0.06, 1.3, 0.06), Vector3(0.38, 0.65, 0), _mat("post", Color("#F3F0E8")))
	var first: Dictionary = prop.listing(pids[0])
	var sale: bool = first.for_sale and not first.for_rent
	_box(body, Vector3(0.9, 0.55, 0.04), Vector3(0, 1.15, 0), _mat("sign_sale" if sale else "sign_rent", Color("#8E3B2E") if sale else Color("#142B4E")))
	var text := ""
	if pids.size() == 1:
		text = ("FOR SALE\n%s" % bank.fmt(float(first.price)).split(".")[0]) if sale else ("FOR RENT\n%s/wk" % bank.fmt(float(first.rent_weekly)).split(".")[0])
	else:
		text = "%d UNITS\nAVAILABLE" % pids.size()
	var l := _label(body, text, Vector3(0, 1.15, -0.03), 34)
	l.rotation.y = PI
	var l2 := _label(body, text, Vector3(0, 1.15, 0.03), 34)
	l2.rotation.y = 0.0
	var it := SignInteractable.new()
	it.pid = str(pids[0])
	it.display_name = str(first.name)
	body.add_child(it)
	return root


class SignInteractable extends Interactable:
	var pid := ""

	func get_actions(_actor: Node) -> Array[Dictionary]:
		return [{"id": "view_listing", "label": "View listing"}]

	func perform(action_id: String, actor: Node) -> void:
		(Engine.get_main_loop() as SceneTree).root.get_node("Property").open_properties(pid)
		super.perform(action_id, actor)


# --- Garages ------------------------------------------------------------------------------

func _refresh_garages() -> void:
	var prop := get_node("/root/Property")
	var want := {}
	# The Vehicles system builds the garage zones (park, store, retrieve) when it exists.
	if get_node_or_null("/root/Vehicles") == null:
		for g in prop.garages():
			want[str(g.id)] = g
	for id in _garages.keys():
		if not want.has(id):
			_garages[id].queue_free()
			_garages.erase(id)
	for id in want:
		if _garages.has(id):
			continue
		var g: Dictionary = want[id]
		var root := Node3D.new()
		add_child(root)
		root.global_transform = Transform3D(Basis(Vector3.UP, float(g.yaw)), g.position)
		var w := 2.9 * int(g.capacity) if str(g.kind) == "house" else 2.6
		var pad := _box(root, Vector3(w, 0.02, 5.4), Vector3(0, 0.02, 0), _mat("garage_pad", Color(0.85, 0.85, 0.8, 1.0)))
		pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var body := _body(root, Vector3(0.3, 1.4, 0.3), Vector3(0, 0.7, -2.9), 4)
		_box(body, Vector3(0.08, 1.4, 0.08), Vector3(0, 0.7, -2.9), _mat("post", Color("#F3F0E8")))
		var l := _label(body, "YOUR %s" % ("GARAGE" if str(g.kind) == "house" else "SPOT"), Vector3(0, 1.55, -2.9), 36, Color("#9BD08A"))
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		var it := GarageInteractable.new()
		it.garage_id = str(id)
		it.display_name = str(g.name)
		body.add_child(it)
		_garages[id] = root


class GarageInteractable extends Interactable:
	var garage_id := ""

	func get_actions(_actor: Node) -> Array[Dictionary]:
		return [{"id": "open_garage", "label": "Garage"}]

	func perform(action_id: String, actor: Node) -> void:
		var v: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Vehicles")
		if v and v.has_method("open_garage"):
			v.open_garage(garage_id)
		else:
			UI.notify("Your garage. Park a car here to keep it safe.")
		super.perform(action_id, actor)


# --- Map ----------------------------------------------------------------------------------

func get_map_markers() -> Array:
	var out: Array = []
	var bank := get_node("/root/Bank")
	var prop := get_node("/root/Property")
	out.append({"pos": prop.front_of(bank.BANK_BUILDING), "label": bank.BANK_NAME, "color": Color("#E6C36A"), "shape": "diamond"})
	for a in atms:
		out.append({"pos": a.pos, "label": "ATM" if a.in_network else "", "color": Color("#7FB3E0") if a.in_network else Color("#9AA4AE"), "shape": "square", "min_zoom": 0.9})
	for pid in prop.holdings:
		if pid == prop.home_pid:
			continue   # the map already draws "Home"
		out.append({"pos": prop.entry_position(pid), "label": str(prop.get_unit(pid).name), "color": Color("#4F9A5A"), "shape": "circle"})
	if get_node_or_null("/root/Vehicles") == null:   # Vehicles draws garages itself
		for g in prop.garages():
			out.append({"pos": g.position, "label": "Garage" if str(g.kind) == "house" else "Parking", "color": Color("#9BD08A"), "shape": "square", "min_zoom": 0.7})
	return out
