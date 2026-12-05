extends Node
## Vehicles autoload: the persistent ownership database, driving, garages, parking, fuel, damage,
## insurance, theft and recovery, tickets and the impound lot. Sites (dealerships, customs shop,
## gas stations, impound, chop shop, parking decks) live in vehicles/vehicle_sites.gd and are built
## into the city on GameState.world_ready. Contract: vehicles/INTERFACES.md.

signal vehicles_changed
signal vehicle_purchased(id: String)
signal vehicle_sold(id: String)
signal driving_started(car: Car)
signal driving_stopped(car: Car)
signal vehicle_stolen(id: String)
signal vehicle_recovered(id: String)
signal vehicle_impounded(id: String, reason: String)
signal parking_ticket(id: String, amount: float, reason: String)

const STREAM_IN := 200.0
const STREAM_OUT := 260.0
const TOW_FEE := 185.0
const IMPOUND_DAILY := 30.0
const DELIVERY_FEE := 75.0
const DEDUCTIBLE := 500.0
const TOW_SERVICE := 120.0
## Road half widths (m) by map-label kind, same as the map's road widths.
const ROAD_HALF := {"hamilton": 8.0, "main": 5.5, "secondary": 4.0, "campus": 3.5, "lane": 2.6, "alley": 2.2}
const SPEED_LIMIT_MPH := {"hamilton": 25, "main": 35, "secondary": 25, "campus": 20, "lane": 15, "alley": 10}
## Weekly premium as a share of the car's value.
const INSURANCE := {
	"none": {"name": "No insurance", "rate": 0.0, "covers": []},
	"liability": {"name": "Liability", "rate": 0.0012, "covers": ["others"]},
	"full": {"name": "Full coverage", "rate": 0.0032, "covers": ["others", "repairs", "theft", "total_loss"]},
}
const METER_ROADS := ["hamilton", "main"]
const METER_RATE := 2.0

var db := {}                  # id -> record (see INTERFACES.md)
var nodes := {}               # id -> Car spawned in the world
var tickets: Array = []       # {id, car, amount, reason, day, paid}
var current: Car = null
var sites: Node3D = null
var ambient: Node = null
var hud: CanvasLayer = null
var stats := {"miles": 0.0, "bought": 0, "sold": 0, "stolen_from_you": 0, "cars_stolen": 0, "tickets": 0, "crashes": 0}
var rng := RandomNumberGenerator.new()
var _seq := 1
var _t := 0.0
var _loaded := false
var _last_min := 0.0
var _hit: Dictionary = {}     # pending hit-and-run: {t, pos, victim}


func _ready() -> void:
	rng.randomize()
	_add_inputs()
	GameState.register_saveable("vehicles", self)
	GameState.world_ready.connect(_on_world_ready)
	GameState.game_started.connect(_on_game_started)
	GameClock.minute_passed.connect(_on_minute)
	GameClock.hour_passed.connect(_on_hour)
	GameClock.day_passed.connect(_on_day)
	_hook_bank.call_deferred()


## Miss three weekly payments on an auto loan and the lender repossesses the car.
func _hook_bank() -> void:
	var bank := get_node_or_null("/root/Bank")
	if bank and bank.has_signal("bill_overdue"):
		bank.bill_overdue.connect(_on_bill_overdue)


func _on_bill_overdue(bill_id: String, _amount: float, days_late: int) -> void:
	for id in db.keys():
		var r: Dictionary = db[id]
		if str(r.get("loan_id", "")) != "" and str(r.loan_id) == bill_id:
			if days_late >= 21:
				alert("Repossessed", "The lender took back your %s after three missed payments." % VehicleCatalog.get_model(r.model).name)
				remove_vehicle(id)
			elif days_late >= 7:
				alert("Payment overdue", "Your auto loan for the %s is %d days late. Three missed weeks and it's repossessed." % [VehicleCatalog.get_model(r.model).name, days_late])
			return


func _add_inputs() -> void:
	for a in [["veh_lights", KEY_L], ["veh_horn", KEY_H]]:
		if not InputMap.has_action(a[0]):
			InputMap.add_action(a[0])
			var e := InputEventKey.new()
			e.physical_keycode = a[1]
			InputMap.action_add_event(a[0], e)


func _on_game_started() -> void:
	if not _loaded:
		db.clear()
		tickets.clear()
		_seq = 1
		stats = {"miles": 0.0, "bought": 0, "sold": 0, "stolen_from_you": 0, "cars_stolen": 0, "tickets": 0, "crashes": 0}
		if sites and sites.has_method("reset_inventory"):
			sites.reset_inventory()
	_loaded = false
	vehicles_changed.emit()


func _on_world_ready(world: Node3D) -> void:
	nodes.clear()
	current = null
	sites = load("res://vehicles/vehicle_sites.gd").new()
	sites.name = "VehicleSites"
	world.add_child(sites)
	ambient = load("res://vehicles/ambient_cars.gd").new()
	ambient.name = "AmbientCars"
	world.add_child(ambient)
	hud = load("res://vehicles/ui/drive_hud.gd").new()
	hud.name = "DriveHud"
	world.add_child(hud)
	world.tree_exiting.connect(func():
		_sync_all()
		nodes.clear()
		current = null
		sites = null
		ambient = null
		hud = null)
	# A save made while driving puts the player back behind the wheel.
	call_deferred("_resume_driving")


func _resume_driving() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	for id in db:
		var r: Dictionary = db[id]
		if r.get("driving", false):
			r.erase("driving")
			var c := spawn(id)
			var p := _player()
			if c and p:
				enter_car(c, p)
			break


# ------------------------------------------------------------------------------------------ money
## Charge through the Bank autoload when it exists (cash/debit/auto), else Life's wallet.
func charge(amount: float, memo: String, category: String, method := "auto") -> bool:
	if amount <= 0.0:
		return true
	var bank := get_node_or_null("/root/Bank")
	if bank and bank.has_method("charge"):
		return bool(bank.charge(amount, memo, category, method))
	var life := get_node_or_null("/root/Life")
	if life and life.get("money") != null:
		return bool(life.money.spend(amount, memo, method != "cash"))
	return false


func credit(amount: float, memo: String, category: String) -> void:
	if amount <= 0.0:
		return
	var bank := get_node_or_null("/root/Bank")
	if bank and bank.has_method("credit"):
		bank.credit(amount, memo, category)
		return
	var life := get_node_or_null("/root/Life")
	if life and life.get("money") != null:
		life.money.add(amount, memo, true)


func can_afford(amount: float, method := "auto") -> bool:
	var bank := get_node_or_null("/root/Bank")
	if bank and bank.has_method("can_afford"):
		return bool(bank.can_afford(amount, method))
	var life := get_node_or_null("/root/Life")
	if life and life.get("money") != null:
		return bool(life.money.can_afford(amount, method != "cash"))
	return false


func add_recurring(id: String, amount: float, every_days: int, memo: String, category: String) -> void:
	var bank := get_node_or_null("/root/Bank")
	if bank and bank.has_method("add_recurring"):
		bank.add_recurring(id, amount, every_days, memo, category)
		return
	var life := get_node_or_null("/root/Life")
	if life and life.get("money") != null:
		life.money.add_bill(id, amount, every_days, memo)


func remove_recurring(id: String) -> void:
	var bank := get_node_or_null("/root/Bank")
	if bank and bank.has_method("remove_recurring"):
		bank.remove_recurring(id)
		return
	var life := get_node_or_null("/root/Life")
	if life and life.get("money") != null:
		life.money.remove_bill(id)


## Auto loan for a purchase: Bank.request_loan when it exists, else a simple dealer loan billed weekly.
## The financed amount goes to the seller: callers charge only the down payment.
func request_loan(amount: float, weeks: int, memo: String) -> Dictionary:
	var bank := get_node_or_null("/root/Bank")
	if bank and bank.has_method("request_loan"):
		var res: Dictionary = bank.request_loan(amount, weeks, "Auto loan: " + memo, "auto", "", false)
		if not res.has("weekly_payment"):
			res["weekly_payment"] = float(res.get("weekly", 0.0))
		return res
	var apr := 0.079 + (0.06 if _has_felony() else 0.0)
	var total := amount * (1.0 + apr * weeks / 52.0)
	var weekly := ceilf(total / weeks * 100.0) / 100.0
	var lid := "veh_loan_%d" % _seq
	_seq += 1
	add_recurring(lid, weekly, 7, "Auto loan payment: " + memo, "loan")
	return {"ok": true, "loan_id": lid, "weekly_payment": weekly, "apr": apr, "reason": ""}


func _has_felony() -> bool:
	var life := get_node_or_null("/root/Life")
	return life != null and life.has_method("get_flag") and bool(life.get_flag("crime.has_felony", false))


func alert(title: String, body: String) -> void:
	var phone := get_node_or_null("/root/Phone")
	if phone and phone.has_method("notify"):
		phone.notify("vehicles", title, body)
	else:
		UI.notify("%s: %s" % [title, body], 6.0)


# ------------------------------------------------------------------------------------------ database
func new_plate() -> String:
	const L := "ABCDEFGHJKLMNPRSTUVWXYZ"
	var s := ""
	for i in 3:
		s += L[rng.randi() % L.length()]
	return "%s-%04d" % [s, rng.randi_range(1, 9999)]


## A fresh record. Overrides are merged in (model, color, finish, wheels, rim, miles, body, engine...).
func make_record(model_id: String, over := {}) -> Dictionary:
	var r := {"id": "", "model": model_id, "color": "Silver", "finish": "gloss", "wheels": "steel", "rim": "Silver",
		"upgrades": {}, "plate": new_plate(), "fuel": 1.0, "body": 100.0, "engine": 100.0, "tires": 15, "dents": [],
		"miles": 0.0, "service": 100.0, "dirt": 0.05, "status": "parked", "pos": [0.0, 0.0, 0.0], "yaw": 0.0,
		"garage": "", "insurance": "none", "claims": 0, "price_paid": 0.0, "bought_day": GameClock.day,
		"used": false, "owned": true, "locked": true, "parking": {}, "loan_id": ""}
	r.merge(over, true)
	return r


## Add a car to the player's database. Returns the id.
func add_vehicle(r: Dictionary) -> String:
	var id := "veh_%d" % _seq
	_seq += 1
	r["id"] = id
	r["owned"] = true
	db[id] = r
	vehicles_changed.emit()
	return id


func get_record(id: String) -> Dictionary:
	return db.get(id, {})


func owned_ids() -> Array:
	return db.keys().filter(func(k): return db[k].get("owned", false) and db[k].get("status", "") != "sold")


## For the phone and pause menu: one summary row per owned car.
func owned() -> Array:
	var out := []
	for id in owned_ids():
		var r: Dictionary = db[id]
		_sync(id)
		var st := str(r.get("status", "parked"))
		out.append({"id": id, "name": VehicleCatalog.get_model(r.model).name, "plate": r.plate, "color": r.color,
			"fuel": float(r.fuel), "condition": (float(r.body) * 0.4 + float(r.engine) * 0.6) / 100.0,
			"location": location_of(id), "status": st, "insured": str(r.insurance) != "none",
			"insurance": r.insurance, "place": place_name(id), "value": VehicleCatalog.market_value(r)})
	return out


func location_of(id: String) -> Vector3:
	var r: Dictionary = db.get(id, {})
	if nodes.has(id) and is_instance_valid(nodes[id]) and nodes[id].is_inside_tree():
		return nodes[id].global_position
	var p: Array = r.get("pos", [0, 0, 0])
	return Vector3(p[0], p[1], p[2])


func place_name(id: String) -> String:
	var r: Dictionary = db.get(id, {})
	match str(r.get("status", "")):
		"stored":
			var g := garage(str(r.get("garage", "")))
			return "In " + str(g.get("name", "a garage"))
		"impounded":
			return "Impound lot"
		"stolen":
			return "Stolen" + (" (reported)" if r.get("reported", false) else "")
		"destroyed":
			return "Written off"
	if current and current.record_id == id:
		return "Driving"
	return "Parked near " + district_name(location_of(id))


func district_name(p: Vector3) -> String:
	var best := ""
	var bd := INF
	for d in CityData.labels.get("districts", []):
		var dd := Vector2(float(d.x) - p.x, float(d.z) - p.z).length()
		if dd < bd:
			bd = dd
			best = str(d.name)
	return best


func _sync(id: String) -> void:
	var c = nodes.get(id)
	if c == null or not is_instance_valid(c) or not c.is_inside_tree():
		return
	var r: Dictionary = db[id]
	r["pos"] = [c.global_position.x, c.global_position.y, c.global_position.z]
	r["yaw"] = c.global_rotation.y


func _sync_all() -> void:
	for id in nodes.keys():
		if db.has(id):
			_sync(id)


# ------------------------------------------------------------------------------------------ spawning
func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0 or GameState.world == null:
		return
	_t = 0.5
	var p := _player()
	if p == null:
		return
	var pp := p.global_position
	for id in db:
		var r: Dictionary = db[id]
		if str(r.get("status", "")) != "parked":
			continue
		var live = nodes.get(id)
		var lp := location_of(id)
		var d := Vector2(lp.x - pp.x, lp.z - pp.z).length()
		if (live == null or not is_instance_valid(live)) and d < STREAM_IN:
			spawn(id)
		elif live and is_instance_valid(live) and d > STREAM_OUT and live != current:
			despawn(id)
	_check_hit_and_run(pp)


func spawn(id: String) -> Car:
	if nodes.has(id) and is_instance_valid(nodes[id]):
		return nodes[id]
	var r: Dictionary = db.get(id, {})
	if r.is_empty() or GameState.world == null:
		return null
	var c := Car.new()
	c.setup(r)
	GameState.world.add_child(c)
	var p := location_of(id)
	c.global_position = p + Vector3.UP * 0.05
	c.global_rotation = Vector3(0, float(r.get("yaw", 0.0)), 0)
	nodes[id] = c
	return c


func despawn(id: String) -> void:
	var c = nodes.get(id)
	if c and is_instance_valid(c):
		_sync(id)
		c.queue_free()
	nodes.erase(id)


## Place a car record at a spot and show it if the player is near.
func place(id: String, pos: Vector3, yaw: float) -> Car:
	var r: Dictionary = db[id]
	despawn(id)
	r["pos"] = [pos.x, pos.y, pos.z]
	r["yaw"] = yaw
	r["status"] = "parked"
	r["garage"] = ""
	r["parking"] = {}
	vehicles_changed.emit()
	var p := _player()
	if p and p.global_position.distance_to(pos) < STREAM_IN:
		return spawn(id)
	return null


func _player() -> Node3D:
	return GameState.get_player()


# ------------------------------------------------------------------------------------------ on-foot actions
func car_actions(c: Car, actor: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if c.driver != null:
		return out
	var r := c.rec
	if c.owned_by_player or r.get("stolen_by_player", false):
		var wrecked := c.is_wrecked()
		out.append({"id": "drive", "label": "Drive" if not wrecked else "Drive (engine dead)", "enabled": not wrecked})
		if c.owned_by_player:
			out.append({"id": "toggle_lock", "label": "Unlock" if c.locked else "Lock"})
			out.append({"id": "inspect", "label": "Check condition"})
			if c.fuel_fraction() < 0.2 and sites and sites.gas_cans > 0 and not VehicleCatalog.is_electric(str(r.model)):
				out.append({"id": "gas_can", "label": "Pour in a gas can (%d left)" % sites.gas_cans})
			if wrecked or c.fuel_fraction() <= 0.0:
				out.append({"id": "tow", "label": "Call a tow to the customs shop ($%d)" % int(TOW_SERVICE)})
		if r.get("stolen_by_player", false) and sites:
			out.append({"id": "inspect", "label": "Look it over"})
	else:
		if c.locked:
			out.append({"id": "break_in", "label": "Break in and hotwire (crime)"})
		else:
			out.append({"id": "steal", "label": "Get in and drive off (crime)"})
		out.append({"id": "peek", "label": "Look through the window"})
	return out


func car_action(c: Car, id: String, actor: Node) -> void:
	match id:
		"drive":
			if c.owned_by_player and c.locked:
				c.locked = false
				c.rec["locked"] = false
			enter_car(c, actor as Node3D)
		"gas_can":
			if sites:
				sites.pour_gas_can(c)
		"toggle_lock":
			c.locked = not c.locked
			c.rec["locked"] = c.locked
			UI.notify("Locked." if c.locked else "Unlocked.")
		"inspect":
			UI.notify(condition_text(c.rec), 7.0)
		"tow":
			if sites and charge(TOW_SERVICE, "Tow truck", "vehicle_repair"):
				var spot: Transform3D = sites.customs_drop_spot()
				place(c.record_id, spot.origin, spot.basis.get_euler().y)
				alert("Tow truck", "Your %s was towed to the customs shop." % c.model.name)
			else:
				UI.notify("You can't afford a tow.")
		"break_in":
			_break_in(c, actor)
		"steal":
			_steal(c, actor, false)
		"peek":
			var m := c.model
			UI.notify("A %s %s. %s" % [str(c.rec.get("color", "")).to_lower(), m.name, "Doors locked." if c.locked else "The door is unlocked."])


func condition_text(r: Dictionary) -> String:
	var m := VehicleCatalog.get_model(r.model)
	var flats := 4 - _bits(int(r.get("tires", 15)))
	var fuel_word := "Charge" if VehicleCatalog.is_electric(r.model) else "Fuel"
	var t := "%s  |  %s %d%%  |  Body %d%%  |  Engine %d%%  |  %s mi" % [m.name, fuel_word, roundi(float(r.fuel) * 100.0),
		roundi(float(r.body)), roundi(float(r.engine)), _commas(float(r.get("miles", 0.0)))]
	if flats > 0:
		t += "  |  %d flat tire%s" % [flats, "s" if flats > 1 else ""]
	if float(r.get("service", 100.0)) < 20.0:
		t += "  |  Service due"
	return t


static func _bits(n: int) -> int:
	var c := 0
	for i in 4:
		if n & (1 << i):
			c += 1
	return c


static func _commas(v: float) -> String:
	var s := str(int(roundf(v)))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out


func _law() -> Node:
	return get_node_or_null("/root/Law")


func _break_in(c: Car, actor: Node) -> void:
	var law := _law()
	var ok := true
	if law and law.has_method("commit"):
		var res: Dictionary = law.commit("car_theft", {"position": c.global_position})
		if not res.get("ok", true):
			UI.notify(str(res.get("reason", "You can't do that now.")))
			return
		ok = bool(res.get("success", true))
	if not ok:
		UI.notify("The lock won't give and the alarm goes off.")
		c._honk()
		return
	_steal(c, actor, true)


func _steal(c: Car, actor: Node, already_reported: bool) -> void:
	if not already_reported:
		var law := _law()
		if law and law.has_method("commit"):
			var res: Dictionary = law.commit("car_theft", {"position": c.global_position, "success": true})
			if not res.get("ok", true):
				return
	c.locked = false
	c.stolen = true
	c.rec["stolen_by_player"] = true
	c.rec["locked"] = false
	stats.cars_stolen += 1
	# Stolen cars get a record (not owned) so they stay where you leave them until the police find them.
	if c.record_id == "" or not db.has(c.record_id):
		var r := c.rec
		r["owned"] = false
		r["status"] = "parked"
		r["stolen_day"] = GameClock.day
		var id := "hot_%d" % _seq
		_seq += 1
		r["id"] = id
		c.record_id = id
		db[id] = r
		nodes[id] = c
		if ambient and ambient.has_method("release"):
			ambient.release(c)
	var life := get_node_or_null("/root/Life")
	if life and life.has_method("set_flag"):
		life.set_flag("vehicle.stolen_car", true)
	enter_car(c, actor as Node3D)


# ------------------------------------------------------------------------------------------ driving
func enter_car(c: Car, p: Node3D) -> void:
	if c == null or p == null or c.driver != null:
		return
	if current and current != c and current.driver:
		return
	c.enter(p)
	current = c
	if hud:
		hud.attach(c)
	if c.record_id != "" and db.has(c.record_id):
		db[c.record_id]["status"] = "parked"
		_collect_parking(db[c.record_id])
	driving_started.emit(c)


## E while driving: store in a garage when inside a garage zone, else get out and park.
func player_exit_request(c: Car) -> void:
	if sites and sites.has_method("garage_zone_at") and c.owned_by_player:
		var gid: String = sites.garage_zone_at(c.global_position)
		if gid != "" and c.speed_mps() < 3.0:
			store_in_garage(c, gid)
			return
	if sites and sites.has_method("customs_zone_at") and c.owned_by_player and c.speed_mps() < 3.0 and sites.customs_zone_at(c.global_position):
		if c.exit_car():
			_after_exit(c)
		sites.open_customs(c)
		return
	if c.exit_car():
		_after_exit(c)


func _after_exit(c: Car) -> void:
	current = null
	if hud:
		hud.detach()
	if c.record_id != "" and db.has(c.record_id):
		var r: Dictionary = db[c.record_id]
		_sync(c.record_id)
		r["parking"] = parking_check(c.global_position)
		r["parking"]["since"] = GameClock.total_minutes
		var kind := str(r.parking.get("kind", "ok"))
		if c.owned_by_player:
			match kind:
				"lane":
					UI.notify("You're parked in a travel lane. Expect a ticket and a tow.", 5.0)
				"sidewalk":
					UI.notify("Parked on the sidewalk. That's a ticket if a meter maid comes by.", 5.0)
				"meter":
					UI.notify("Metered parking: $%d/hour, charged when you come back." % int(r.parking.get("rate", METER_RATE)), 4.0)
				"lot":
					UI.notify("%s: $%d/hour, charged when you come back." % [r.parking.get("name", "Paid lot"), int(r.parking.get("rate", 3))], 4.0)
	driving_stopped.emit(c)
	vehicles_changed.emit()


func current_car() -> Car:
	return current if is_instance_valid(current) else null


func is_driving() -> bool:
	return current_car() != null and current.is_player_driving()


func open_vehicle_menu(_c: Car) -> void:
	if UI.is_panel_open():
		return
	var p := make_garage_panel()
	p.set("standalone", true)
	UI.open_panel(p)


func make_garage_panel() -> Control:
	return load("res://vehicles/ui/vehicles_panel.gd").new()


# ------------------------------------------------------------------------------------------ roads & parking
## Nearest road to a point: {name, kind, dist, half, point: Vector2, dir: Vector2}.
func nearest_road(p: Vector3) -> Dictionary:
	var best := {}
	var bd := INF
	var q := Vector2(p.x, p.z)
	for r in CityData.labels.get("roads", []):
		var pts: Array = r.get("pts", [])
		for i in pts.size() - 1:
			var a := Vector2(float(pts[i][0]), float(pts[i][1]))
			var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
			var ab := b - a
			var u := clampf((q - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
			var c := a + ab * u
			var d := q.distance_to(c)
			if d < bd:
				bd = d
				best = {"name": str(r.get("name", "")), "kind": str(r.get("kind", "secondary")), "dist": d,
					"half": float(ROAD_HALF.get(str(r.get("kind", "secondary")), 4.0)), "point": c, "dir": ab.normalized()}
	return best


func speed_limit_mph(p: Vector3) -> int:
	var tr := get_node_or_null("/root/Traffic")
	if tr and tr.has_method("speed_limit_at"):
		var v = tr.speed_limit_at(p)
		if v != null and float(v) > 0.0:
			return roundi(float(v) * 2.23694)
	var r := nearest_road(p)
	if r.is_empty() or float(r.dist) > float(r.half) + 6.0:
		return 0
	return int(SPEED_LIMIT_MPH.get(r.kind, 25))


## Where a car is parked: ok (driveway, lot, grass), meter, lot (paid), lane (blocking traffic),
## sidewalk, or garage. Paid lots and decks come from the sites.
func parking_check(p: Vector3) -> Dictionary:
	if sites and sites.has_method("paid_lot_at"):
		var lot: Dictionary = sites.paid_lot_at(p)
		if not lot.is_empty():
			return {"kind": "lot", "name": lot.name, "rate": float(lot.rate), "cap": float(lot.get("cap", 20.0))}
		if sites.has_method("free_lot_at") and sites.free_lot_at(p):
			return {"kind": "ok"}
	var r := nearest_road(p)
	if r.is_empty():
		return {"kind": "ok"}
	var d := float(r.dist)
	var hw := float(r.half)
	if d < hw - 2.4:
		return {"kind": "lane", "road": r.name}
	if d <= hw + 0.4:
		if r.kind in METER_ROADS and absf(p.x) < 480.0 and absf(p.z) < 460.0:
			return {"kind": "meter", "road": r.name, "rate": METER_RATE}
		return {"kind": "ok", "road": r.name}
	if d <= hw + 3.2 and r.kind != "alley" and r.kind != "lane":
		return {"kind": "sidewalk", "road": r.name}
	return {"kind": "ok"}


## Meters and paid lots charge when you come back to the car.
func _collect_parking(r: Dictionary) -> void:
	var pk: Dictionary = r.get("parking", {})
	var kind := str(pk.get("kind", "ok"))
	if kind != "meter" and kind != "lot":
		r["parking"] = {}
		return
	var hours := ceilf(maxf(0.0, GameClock.total_minutes - float(pk.get("since", GameClock.total_minutes))) / 60.0)
	var fee := hours * float(pk.get("rate", METER_RATE))
	if kind == "lot":
		var days := floorf(hours / 24.0)
		fee = minf(fee, (days + 1.0) * float(pk.get("cap", 20.0)))
	r["parking"] = {}
	if fee <= 0.0:
		return
	if charge(fee, "Parking (%s)" % str(pk.get("name", pk.get("road", "meter"))), "parking"):
		UI.notify("Parking: $%d for %d hour%s." % [int(fee), int(hours), "" if hours == 1 else "s"])
	else:
		issue_ticket(str(r.id), 45.0, "Unpaid parking meter")


func issue_ticket(id: String, amount: float, reason: String) -> void:
	tickets.append({"id": "tk_%d" % _seq, "car": id, "amount": amount, "reason": reason, "day": GameClock.day, "paid": false})
	_seq += 1
	stats.tickets += 1
	var r: Dictionary = db.get(id, {})
	var nm: String = VehicleCatalog.get_model(str(r.get("model", ""))).name if not r.is_empty() else "car"
	alert("Parking ticket", "$%d on your %s: %s. Pay it from the Vehicles menu." % [int(amount), nm, reason])
	parking_ticket.emit(id, amount, reason)


func unpaid_tickets(car_id := "") -> Array:
	return tickets.filter(func(t): return not t.paid and (car_id == "" or t.car == car_id))


func unpaid_total(car_id := "") -> float:
	var s := 0.0
	for t in unpaid_tickets(car_id):
		s += float(t.amount) * (2.0 if GameClock.day - int(t.day) > 7 else 1.0)
	return s


func pay_tickets(car_id := "") -> bool:
	var total := unpaid_total(car_id)
	if total <= 0.0:
		return true
	if not charge(total, "Parking tickets", "fines"):
		return false
	for t in unpaid_tickets(car_id):
		t.paid = true
	vehicles_changed.emit()
	return true


## Every 15 game minutes: tickets and tows for bad parking.
func _enforce_parking() -> void:
	for id in db.keys():
		var r: Dictionary = db[id]
		if str(r.get("status", "")) != "parked" or not r.get("owned", false):
			continue
		if current and current.record_id == id:
			continue
		var pk: Dictionary = r.get("parking", {})
		var kind := str(pk.get("kind", "ok"))
		var mins := GameClock.total_minutes - float(pk.get("since", GameClock.total_minutes))
		match kind:
			"lane":
				if mins > 30.0 and not pk.get("ticketed", false):
					pk["ticketed"] = true
					issue_ticket(id, 90.0, "Parked in a travel lane")
				elif mins > 120.0:
					tow(id, "Blocking traffic")
			"sidewalk":
				if mins > 60.0 and not pk.get("ticketed", false) and rng.randf() < 0.35:
					pk["ticketed"] = true
					issue_ticket(id, 60.0, "Parked on the sidewalk")
				elif mins > 360.0 and pk.get("ticketed", false):
					tow(id, "Parked on the sidewalk")
		# Ignore tickets long enough and the city tows the car from any street spot.
		if kind != "ok" and unpaid_tickets(id).filter(func(t): return GameClock.day - int(t.day) > 7).size() >= 2:
			tow(id, "Unpaid tickets")


func tow(id: String, reason: String) -> void:
	var r: Dictionary = db.get(id, {})
	if r.is_empty() or str(r.get("status", "")) == "impounded":
		return
	despawn(id)
	r["status"] = "impounded"
	r["impound_day"] = GameClock.day
	r["impound_reason"] = reason
	r["parking"] = {}
	if sites:
		var spot: Transform3D = sites.impound_spot(id)
		r["pos"] = [spot.origin.x, spot.origin.y, spot.origin.z]
		r["yaw"] = spot.basis.get_euler().y
	alert("Towed", "Your %s was towed to the impound lot (%s)." % [VehicleCatalog.get_model(r.model).name, reason])
	vehicle_impounded.emit(id, reason)
	vehicles_changed.emit()


func impound_fee(id: String) -> float:
	var r: Dictionary = db.get(id, {})
	var days := maxi(0, GameClock.day - int(r.get("impound_day", GameClock.day)))
	return TOW_FEE + days * IMPOUND_DAILY + unpaid_total(id)


func release_from_impound(id: String) -> bool:
	var fee := impound_fee(id)
	if not charge(fee, "Impound release", "fines"):
		UI.notify("You need $%d to get it out." % int(fee))
		return false
	for t in unpaid_tickets(id):
		t.paid = true
	var r: Dictionary = db[id]
	r.erase("impound_reason")
	var p: Array = r.pos
	place(id, Vector3(p[0], p[1], p[2]), float(r.yaw))
	if r.get("recovered", false):
		r.erase("recovered")
	UI.notify("Released. Your %s is in the lot." % VehicleCatalog.get_model(r.model).name)
	return true


# ------------------------------------------------------------------------------------------ garages
## Every garage the player can use: Property's (houses, rented deck spots) plus the public decks.
func garages() -> Array:
	var out := []
	var prop := get_node_or_null("/root/Property")
	if prop and prop.has_method("garages"):
		for g in prop.garages():
			var gg: Dictionary = g.duplicate()
			gg["fee_hour"] = 0.0
			gg["private"] = true
			out.append(gg)
	if sites and sites.has_method("public_garages"):
		out.append_array(sites.public_garages())
	return out


func garage(id: String) -> Dictionary:
	for g in garages():
		if str(g.id) == id:
			return g
	return {}


func cars_in_garage(gid: String) -> Array:
	return db.keys().filter(func(k): return str(db[k].get("status", "")) == "stored" and str(db[k].get("garage", "")) == gid)


func store_in_garage(c: Car, gid: String) -> bool:
	var g := garage(gid)
	if g.is_empty():
		return false
	if cars_in_garage(gid).size() >= int(g.get("capacity", 1)):
		UI.notify("%s is full." % g.name)
		return false
	var id := c.record_id
	if not c.exit_car():
		return false
	_after_exit(c)
	var r: Dictionary = db[id]
	despawn(id)
	r["status"] = "stored"
	r["garage"] = gid
	r["stored_at"] = GameClock.total_minutes
	r["parking"] = {}
	UI.notify("Stored in %s." % g.name)
	vehicles_changed.emit()
	return true


## Take a car out of a garage to its exit spot. Public decks charge for the time.
func retrieve_from_garage(id: String) -> Car:
	var r: Dictionary = db.get(id, {})
	if str(r.get("status", "")) != "stored":
		return null
	var g := garage(str(r.garage))
	var fee := 0.0
	if float(g.get("fee_hour", 0.0)) > 0.0:
		var hours := ceilf((GameClock.total_minutes - float(r.get("stored_at", GameClock.total_minutes))) / 60.0)
		fee = minf(hours * float(g.fee_hour), (floorf(hours / 24.0) + 1.0) * float(g.get("cap", 20.0)))
	if fee > 0.0 and not charge(fee, "Parking: " + str(g.name), "parking"):
		UI.notify("You need $%d to pay for the parking." % int(fee))
		return null
	var pos: Vector3 = g.get("position", Vector3.ZERO)
	var yaw := float(g.get("yaw", 0.0))
	if sites and sites.has_method("garage_exit"):
		var xf: Transform3D = sites.garage_exit(str(r.garage), pos, yaw)
		pos = xf.origin
		yaw = xf.basis.get_euler().y
	return place(id, pos, yaw)


## Phone: bring a car to the nearest curb (not stolen, impounded or written off).
func request_delivery(id: String) -> bool:
	var r: Dictionary = db.get(id, {})
	if r.is_empty() or not (str(r.status) in ["parked", "stored"]):
		return false
	if current and current.record_id == id:
		return false
	var p := _player()
	if p == null:
		return false
	if not charge(DELIVERY_FEE, "Car delivery", "vehicle_repair"):
		UI.notify("Delivery costs $%d." % int(DELIVERY_FEE))
		return false
	var spot := curb_spot_near(p.global_position)
	place(id, spot.origin, spot.basis.get_euler().y)
	alert("Delivery", "Your %s is waiting at the curb." % VehicleCatalog.get_model(r.model).name)
	return true


## A legal curbside spot near a point, facing along the road (right-hand side).
func curb_spot_near(p: Vector3) -> Transform3D:
	var r := nearest_road(p)
	if r.is_empty():
		return Transform3D(Basis.IDENTITY, p + Vector3(3, 0, 0))
	var dir: Vector2 = r.dir
	var pt: Vector2 = r.point
	var side := Vector2(-dir.y, dir.x)
	if (Vector2(p.x, p.z) - pt).dot(side) < 0.0:
		side = -side
		dir = -dir
	var off := float(r.half) - 1.3
	var q := pt + side * off
	var y := p.y
	var w := GameState.world
	if w and w.has_method("ground_height"):
		y = w.ground_height(Vector3(q.x, p.y + 3.0, q.y))
	var yaw := atan2(dir.x, dir.y)
	return Transform3D(Basis(Vector3.UP, yaw), Vector3(q.x, y + 0.1, q.y))


# ------------------------------------------------------------------------------------------ insurance
func premium(r: Dictionary, tier: String) -> float:
	var rate := float(INSURANCE.get(tier, INSURANCE.none).rate)
	if rate <= 0.0:
		return 0.0
	var m := VehicleCatalog.get_model(r.model)
	var factor := float(VehicleCatalog.CLASS_INSURANCE.get(m.get("class", "midsize"), 1.0))
	factor *= 1.0 + 0.15 * int(r.get("claims", 0))
	var life := get_node_or_null("/root/Life")
	if life and life.has_method("get_flag"):
		var rec = life.get_flag("crime.record", {})
		if rec is Dictionary:
			factor *= 1.0 + 0.1 * int(rec.get("infractions", 0)) + 0.25 * int(rec.get("misdemeanors", 0)) + 0.5 * int(rec.get("felonies", 0))
	return ceilf(maxf(12.0, VehicleCatalog.market_value(r) * rate * factor))


func set_insurance(id: String, tier: String) -> void:
	var r: Dictionary = db.get(id, {})
	if r.is_empty() or not INSURANCE.has(tier):
		return
	remove_recurring("veh_ins_" + id)
	r["insurance"] = tier
	if tier != "none":
		var p := premium(r, tier)
		add_recurring("veh_ins_" + id, p, 7, "%s insurance: %s" % [INSURANCE[tier].name, VehicleCatalog.get_model(r.model).name], "vehicle_insurance")
	vehicles_changed.emit()


func covers(r: Dictionary, what: String) -> bool:
	return what in INSURANCE.get(str(r.get("insurance", "none")), INSURANCE.none).covers


## Stolen 3+ days or written off: full coverage pays the value less the deductible.
func file_claim(id: String) -> Dictionary:
	var r: Dictionary = db.get(id, {})
	var st := str(r.get("status", ""))
	if not covers(r, "theft" if st == "stolen" else "total_loss"):
		return {"ok": false, "reason": "Your policy doesn't cover this."}
	if st == "stolen" and GameClock.day - int(r.get("stolen_day", GameClock.day)) < 3:
		return {"ok": false, "reason": "Claims for stolen cars open after 3 days, in case police find it."}
	if st != "stolen" and st != "destroyed":
		return {"ok": false, "reason": "Nothing to claim."}
	var payout := maxf(0.0, VehicleCatalog.market_value(r) - DEDUCTIBLE)
	if st == "stolen":
		payout = maxf(0.0, VehicleCatalog.market_value(make_record(r.model, {"miles": r.miles, "used": true})) - DEDUCTIBLE)
	credit(payout, "Insurance claim: " + VehicleCatalog.get_model(r.model).name, "vehicle_insurance")
	remove_vehicle(id)
	return {"ok": true, "payout": payout}


func remove_vehicle(id: String) -> void:
	despawn(id)
	remove_recurring("veh_ins_" + id)
	db.erase(id)
	vehicles_changed.emit()


## Sell to a dealer: removes the car and pays out. Returns the price.
func sell(id: String, price: float, to: String) -> float:
	var r: Dictionary = db.get(id, {})
	if r.is_empty():
		return 0.0
	if current and current.record_id == id:
		return 0.0
	credit(price, "Sold %s to %s" % [VehicleCatalog.get_model(r.model).name, to], "vehicle_purchase")
	stats.sold += 1
	remove_vehicle(id)
	vehicle_sold.emit(id)
	return price


# ------------------------------------------------------------------------------------------ theft of your cars
func _theft_risk(p: Vector3) -> float:
	var d := district_name(p)
	match d:
		"Hamilton Strip", "The Summit", "Carrburg":
			return 1.6
		"ONSU Campus", "Founders' Quad", "ONSU North Quad":
			return 1.2
		"Residential North", "Cameron Heights", "Toadstool Hill":
			return 0.7
	return 1.0


func _on_hour(_day: int, hour: int) -> void:
	if not GameState.in_game:
		return
	var night := hour >= 22 or hour <= 4
	for id in db.keys():
		var r: Dictionary = db[id]
		if not r.get("owned", false) or str(r.get("status", "")) != "parked":
			continue
		if current and current.record_id == id:
			continue
		if night:
			var alarm := int(r.get("upgrades", {}).get("alarm", 0))
			var chance := 0.004 * _theft_risk(location_of(id)) * (1.0 - 0.35 * alarm)
			if not r.get("locked", true):
				chance *= 3.0
			if VehicleCatalog.market_value(r) > 60000.0:
				chance *= 1.5
			var p := _player()
			if p and p.global_position.distance_to(location_of(id)) < 40.0:
				chance = 0.0
			if rng.randf() < chance:
				_stolen(id)
	# Tracker pings and police recoveries.
	for id in db.keys():
		var r: Dictionary = db[id]
		if str(r.get("status", "")) == "stolen" and int(r.get("upgrades", {}).get("alarm", 0)) >= 2 and not r.get("tracked", false):
			if GameClock.total_minutes - float(r.get("stolen_at", 0.0)) > 180.0:
				_dump_found(id)


func _stolen(id: String) -> void:
	var r: Dictionary = db[id]
	despawn(id)
	r["status"] = "stolen"
	r["stolen_day"] = GameClock.day
	r["stolen_at"] = GameClock.total_minutes
	r["stolen_from"] = place_name(id)
	r["reported"] = false
	r["parking"] = {}
	stats.stolen_from_you += 1
	var tracked := int(r.get("upgrades", {}).get("alarm", 0)) >= 2
	alert("Car stolen", "Your %s was stolen overnight. %s" % [VehicleCatalog.get_model(r.model).name,
		"The tracker will ping its location soon." if tracked else "Report it to the police from the Vehicles menu."])
	vehicle_stolen.emit(id)
	vehicles_changed.emit()


## Thieves strip and dump it; a tracker (alarm level 2) shows where.
func _dump_found(id: String) -> void:
	var r: Dictionary = db[id]
	var roads: Array = CityData.labels.get("roads", [])
	var rr: Dictionary = roads[rng.randi() % roads.size()]
	var pts: Array = rr.pts
	var i := rng.randi() % maxi(1, pts.size() - 1)
	var a := Vector3(pts[i][0], 0, pts[i][1])
	var b := Vector3(pts[mini(i + 1, pts.size() - 1)][0], 0, pts[mini(i + 1, pts.size() - 1)][1])
	var spot := curb_spot_near(a.lerp(b, rng.randf()))
	r["tracked"] = true
	r["body"] = maxf(10.0, float(r.body) - rng.randf_range(10.0, 35.0))
	r["fuel"] = minf(float(r.fuel), 0.08)
	r["wheels"] = "steel" if rng.randf() < 0.5 else r.wheels
	place(id, spot.origin, spot.basis.get_euler().y)
	r["recovered"] = true
	alert("Tracker", "Your %s turned up near %s. Go get it before someone else does." % [VehicleCatalog.get_model(r.model).name, district_name(spot.origin)])
	vehicle_recovered.emit(id)


func report_stolen(id: String) -> bool:
	var r: Dictionary = db.get(id, {})
	if str(r.get("status", "")) != "stolen" or r.get("reported", false):
		return false
	r["reported"] = true
	UI.notify("Reported to the Cathedral Mount police. They'll call if they find it.")
	vehicles_changed.emit()
	return true


func _on_day(_day: int) -> void:
	for id in db.keys():
		var r: Dictionary = db[id]
		# Police recover reported cars, usually damaged, and they go to the impound lot (no tow fee).
		if str(r.get("status", "")) == "stolen" and r.get("reported", false) and rng.randf() < 0.3:
			r["body"] = maxf(15.0, float(r.body) - rng.randf_range(5.0, 30.0))
			r["status"] = "parked"
			tow(id, "Recovered by police")
			r["impound_day"] = GameClock.day + 1   # first day free
			vehicle_recovered.emit(id)
		# Police find the cars the player stole and take them back.
		elif not r.get("owned", false) and r.get("stolen_by_player", false) and GameClock.day - int(r.get("stolen_day", 0)) >= 2:
			if not (current and current.record_id == id) and rng.randf() < 0.5:
				despawn(id)
				db.erase(id)
	if sites and sites.has_method("on_day"):
		sites.on_day()


func _on_minute(total) -> void:
	if int(total) % 15 == 0:
		_enforce_parking()


# ------------------------------------------------------------------------------------------ crashes
func on_car_crash(c: Car, other: Node, impact: float) -> void:
	if not c.is_player_driving():
		return
	stats.crashes += 1
	if other and other.has_method("on_hit_by_vehicle"):
		other.on_hit_by_vehicle(c, impact)
	elif other and other.has_method("on_hit_by_player"):
		other.on_hit_by_player(c.linear_velocity * float(c.model.mass) * 0.1)
	var law := _law()
	if law and law.has_method("vehicle_collision"):
		law.vehicle_collision(c, other, impact)
		return
	if other and other.is_in_group("npc") and impact > 4.0 and law:
		_hit = {"t": GameClock.total_minutes, "pos": c.global_position, "victim": str(other.get("npc_id")) if other.get("npc_id") != null else ""}
	elif other and (other is Car or other.is_in_group("npc_car")) and impact > 9.0 and law:
		law.commit("reckless_driving", {"position": c.global_position})


## Hit someone and drive more than 80 m away within 2 game minutes without stopping: hit and run.
func _check_hit_and_run(pp: Vector3) -> void:
	if _hit.is_empty():
		return
	var law := _law()
	if current == null or law == null:
		_hit.clear()
		return
	if current.speed_mps() < 0.5 and pp.distance_to(_hit.pos) < 25.0:
		_hit.clear()   # stopped at the scene
		return
	if pp.distance_to(_hit.pos) > 80.0:
		law.commit("hit_and_run", {"position": _hit.pos, "victim_id": _hit.victim})
		_hit.clear()
	elif GameClock.total_minutes - float(_hit.t) > 5.0:
		_hit.clear()


# ------------------------------------------------------------------------------------------ map
## For the map screen: [{pos: Vector2, label, color, kind}].
func map_markers() -> Array:
	var out := []
	for id in owned_ids():
		var r: Dictionary = db[id]
		if str(r.status) in ["parked", "impounded"]:
			var p := location_of(id)
			out.append({"pos": Vector2(p.x, p.z), "label": "%s (%s)" % [VehicleCatalog.get_model(r.model).name, r.plate] + (" - impounded" if str(r.status) == "impounded" else ""),
				"color": Color("#4FD1FF"), "kind": "car"})
	if sites and sites.has_method("map_markers"):
		out.append_array(sites.map_markers())
	return out


# ------------------------------------------------------------------------------------------ save
func save_data() -> Dictionary:
	_sync_all()
	for id in db:
		db[id].erase("driving")
	if current and current.record_id != "" and db.has(current.record_id):
		db[current.record_id]["driving"] = true
	return {"db": db.duplicate(true), "tickets": tickets.duplicate(true), "seq": _seq, "stats": stats.duplicate(),
		"sites": sites.save_data() if sites and sites.has_method("save_data") else {}}


func load_data(d: Dictionary) -> void:
	_loaded = true
	for id in nodes.keys():
		despawn(id)
	db = d.get("db", {})
	for id in db:
		var r: Dictionary = db[id]
		r["tires"] = int(r.get("tires", 15))
		r["claims"] = int(r.get("claims", 0))
	tickets = d.get("tickets", [])
	_seq = int(d.get("seq", 1))
	stats.merge(d.get("stats", {}), true)
	set_meta("pending_sites", d.get("sites", {}))
	if sites and sites.has_method("load_data"):
		sites.load_data(d.get("sites", {}))
	vehicles_changed.emit()
