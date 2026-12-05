extends Node
## Vehicles end-to-end test in the real city, headless:
##   godot --headless --path godot res://vehicles/tests/vehicle_tests.tscn < /dev/null
## Buys a car at Mount Motors, drives it away on real physics, crashes, refuels, parks, gets towed,
## stores it in a deck, saves and loads, has it stolen and claimed, steals a parked street car,
## haggles at the used lot and opens every panel. Exit code 0 = pass.

var fails := 0
var passes := 0


func check(cond: bool, what: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + what)
	if cond:
		passes += 1
	else:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func cash() -> float:
	return Life.money.cash + Life.money.bank


func _ready() -> void:
	# Watchdog: a script error stops this coroutine; don't hang CI.
	get_tree().create_timer(900.0, true, false, true).timeout.connect(func():
		print("TIMEOUT")
		get_tree().quit(2))
	await get_tree().process_frame
	_catalog()
	GameState.player_profile = GameState.default_profile()
	var city: Node3D = load("res://world/city.tscn").instantiate()
	get_tree().root.add_child.call_deferred(city)
	await frames(90)
	var p: CharacterBody3D = GameState.get_player()
	check(p != null, "player spawned")
	var sites = Vehicles.sites
	check(sites != null and sites.xf.size() == 8, "8 vehicle sites built (%d)" % (sites.xf.size() if sites else 0))
	check(sites._display.size() == 14, "Mount Motors shows 14 cars (5 inside on turntables, 9 on the lot): %d" % sites._display.size())
	check(sites._used_cars.size() == 9, "used lot has 9 cars for sale: %d" % sites._used_cars.size())
	check(sites.public_garages().size() == 5, "5 parking decks are public garages")
	check(Vehicles.map_markers().size() >= 13, "map shows vehicle sites and decks: %d" % Vehicles.map_markers().size())
	# Pads sit on the ground: ray down from above the dealership lands on the pad top.
	var dxf: Transform3D = sites.xf.mount_motors
	var gh: float = city.ground_height(dxf * Vector3(0, 0, 10))
	check(absf(gh - dxf.origin.y) < 0.2, "dealer lot is walkable at pad height (%.2f vs %.2f)" % [gh, dxf.origin.y])

	for sid in sites.xf:
		var t: Transform3D = sites.xf[sid]
		var ground: float = city.ground_height(t * Vector3(0, 0, float(sites.site_by_id[sid].d) * 0.5 + 6.0) + Vector3.UP * 40.0)
		check(t.origin.y - ground < 2.5, "%s pad sits close to the ground (%.1f m above the road side)" % [sid, t.origin.y - ground])
	# Walk in, browse, buy.
	p.teleport(dxf * Vector3(0, 0.1, 8), dxf.basis.get_euler().y + PI)
	await frames(10)
	var disp: Car = sites._display[0]
	var acts: Array = disp.get_node("Interact").get_actions(p)
	check(acts.size() == 2 and str(acts[0].label).begins_with("Look at"), "display car offers browse + test drive")
	var dp: Control = load("res://vehicles/ui/dealer_panel.gd").new()
	dp.set("focus_model", "arden_civis")
	UI.open_panel(dp)
	await frames(5)
	check(dp.is_inside_tree(), "dealer panel opens with the turntable")
	UI.close_panel(dp)
	Life.money.add(250000.0, "test", true)
	var before := cash()
	var q: Dictionary = sites.quote("arden_civis", "metallic", "five_spoke")
	var res: Dictionary = sites.purchase("arden_civis", {"color": "Carolina Blue", "finish": "metallic", "wheels": "five_spoke", "insurance": "full", "pay": "auto"})
	check(res.get("ok", false), "bought an Arden Civis")
	check(absf(before - cash() - float(q.total)) < 1.0, "paid the quoted total %s" % q.total)
	var id: String = res.get("id", "")
	await frames(5)
	var car: Car = Vehicles.nodes.get(id)
	check(car != null and car.global_position.distance_to(sites.delivery_spot("mount_motors").origin) < 1.0, "new car waits at the delivery spot")
	var bank_node := get_node_or_null("/root/Bank")
	check(Life.money.bills.has("veh_ins_" + id) or (bank_node != null and bank_node.bills.has("veh_ins_" + id)), "full-coverage premium billed weekly")
	await frames(60)

	# Drive it away.
	Vehicles.enter_car(car, p)
	check(Vehicles.is_driving() and not p.visible, "player is in the driver's seat")
	var start := car.global_position
	var fuel0 := float(car.rec.fuel)
	Input.action_press("move_forward")
	await frames(170)
	var v := car.speed_mps()
	Input.action_release("move_forward")
	check(v > 6.0, "accelerates on real physics: %.1f m/s after 3 s" % v)
	check(car.global_position.distance_to(start) > 12.0, "drove %.1f m off the lot" % car.global_position.distance_to(start))
	check(float(car.rec.fuel) < fuel0 and float(car.rec.miles) > 0.0, "burns fuel and logs miles")
	check(float(car.rec.body) > 95.0 and float(car.rec.engine) > 95.0, "rolling off the pad onto the road does no damage (body %.0f, engine %.0f)" % [float(car.rec.body), float(car.rec.engine)])
	Input.action_press("move_back")
	var bf := 0
	while car.forward_speed() > 0.8 and bf < 240:
		await frames(1)
		bf += 1
	Input.action_release("move_back")
	check(car.speed_mps() < 1.5 and bf < 120, "brakes to a stop in %.1f s (S held again reverses)" % (bf / 60.0))
	await frames(30)
	# A real wall 14 m ahead: hitting it at speed must register as a crash.
	var wall := StaticBody3D.new()
	var wcs := CollisionShape3D.new()
	var wbox := BoxShape3D.new()
	wbox.size = Vector3(8, 3, 1)
	wcs.shape = wbox
	wall.add_child(wcs)
	get_tree().current_scene.add_child(wall)
	var fwd := car.global_transform.basis.z
	fwd.y = 0.0
	wall.global_transform = Transform3D(Basis.looking_at(fwd.normalized()), car.global_position + fwd.normalized() * 14.0 + Vector3(0, 1.2, 0))
	var wb0 := float(car.rec.body)
	Input.action_press("move_forward")
	var wf := 0
	while float(car.rec.body) >= wb0 and wf < 300:
		await frames(1)
		wf += 1
	Input.action_release("move_forward")
	check(float(car.rec.body) < wb0, "driving into a wall damages the car (body %.0f -> %.0f)" % [wb0, float(car.rec.body)])
	wall.queue_free()
	Input.action_press("move_back")
	await frames(20)
	Input.action_release("move_back")
	await frames(30)
	Vehicles.player_exit_request(car)
	await frames(3)
	check(not Vehicles.is_driving() and p.visible, "got out")
	check(p.global_position.distance_to(car.global_position) < 4.5, "standing beside the car")

	# Damage, dents, repair quote, customs.
	var body0 := float(car.rec.body)
	var dents0: int = car.rec.get("dents", []).size()
	car.apply_damage(30.0, Vector3(0.9, 0.6, 2.0))
	check(float(car.rec.body) < body0 and car.rec.dents.size() == dents0 + 1, "crash damage and a dent are recorded (%s)" % car.rec.dents.size())
	var rq: Dictionary = sites.repair_quote(car.rec)
	check(rq.body > 0 and rq.engine > 0, "customs quotes body %s and engine %s" % [rq.body, rq.engine])
	var cp: Control = load("res://vehicles/ui/customs_panel.gd").new()
	cp.set("car", car)
	UI.open_panel(cp)
	await frames(3)
	cp._repairs = {"body": true, "engine": true}
	car.rec["color"] = "Racing Red"
	cp._apply_preview()
	var c0 := cash()
	cp._checkout()
	await frames(3)
	check(float(car.rec.body) == 100.0 and float(car.rec.engine) == 100.0 and str(car.rec.color) == "Racing Red", "customs repaired and resprayed the car")
	check(cash() < c0, "customs charged %s" % (c0 - cash()))

	# Fuel at Summit Fuel.
	car.rec["fuel"] = 0.3
	var spent: float = sites.refuel(car, 5.0, "gas_summit")
	check(spent > 10.0 and float(car.rec.fuel) > 0.3, "bought 5 gallons for $%.2f" % spent)

	# Parking: a car left in a Hamilton St travel lane gets ticketed, then towed.
	Vehicles.enter_car(car, p)
	car.global_transform = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-150, city.ground_height(Vector3(-150, 5, 1.5)) + 0.3, 1.5))
	car.linear_velocity = Vector3.ZERO
	await frames(30)
	Vehicles.player_exit_request(car)
	check(str(Vehicles.db[id].parking.get("kind", "")) == "lane", "parking check: in a travel lane (%s)" % Vehicles.db[id].parking)
	p.teleport(Vector3(-300, city.ground_height(Vector3(-300, 5, 12)) + 0.1, 12), 0.0)
	GameClock.advance_minutes(140)
	await frames(3)
	check(str(Vehicles.db[id].status) == "impounded", "towed to the impound lot")
	check(Vehicles.unpaid_tickets(id).size() == 1, "got one parking ticket")
	var fee: float = Vehicles.impound_fee(id)
	c0 = cash()
	check(Vehicles.release_from_impound(id), "paid %s to release it" % fee)
	check(absf(c0 - cash() - fee) < 1.0 and str(Vehicles.db[id].status) == "parked", "released into the impound lot")

	# Garage: drive onto a deck's blue pad and store it, then take it out.
	var g: Dictionary = sites.public_garages()[0]
	p.teleport(Vehicles.location_of(id) + Vector3(3, 0.5, 0), 0.0)
	await frames(10)
	car = Vehicles.spawn(id)
	Vehicles.enter_car(car, p)
	var zl: Array = sites._zones.filter(func(z): return z.id == g.id)
	check(zl.size() == 1, "deck has a drive-in zone")
	var zone: Vector3 = zl[0].center if zl.size() > 0 else Vector3.ZERO
	car.global_position = zone + Vector3.UP * 0.4
	car.linear_velocity = Vector3.ZERO
	await frames(20)
	Vehicles.player_exit_request(car)
	await frames(3)
	check(str(Vehicles.db[id].status) == "stored" and Vehicles.cars_in_garage(g.id).has(id), "stored in %s" % g.name)
	GameClock.advance_minutes(125)
	c0 = cash()
	car = Vehicles.retrieve_from_garage(id)
	check(car != null and str(Vehicles.db[id].status) == "parked", "took it back out")
	check(absf(c0 - cash() - 9.0) < 0.5, "deck charged 3 hours at $3 (%s)" % (c0 - cash()))

	# Save and load round trip keeps everything.
	var snap: Dictionary = Vehicles.save_data()
	var snap_json := JSON.stringify(snap)
	Vehicles.load_data(JSON.parse_string(snap_json))
	check(Vehicles.db.has(id) and str(Vehicles.db[id].color) == "Racing Red" and Vehicles.db[id].upgrades is Dictionary, "save/load keeps the car and its paint")
	await frames(30)
	check(Vehicles.nodes.has(id) and is_instance_valid(Vehicles.nodes[id]), "car respawns where it was left after load")

	# Theft of your car, report, claim.
	Vehicles._stolen(id)
	check(str(Vehicles.db[id].status) == "stolen", "car stolen overnight")
	check(Vehicles.report_stolen(id), "reported to police")
	check(not Vehicles.file_claim(id).ok, "claim waits 3 days")
	Vehicles.db[id]["stolen_day"] = GameClock.day - 4
	c0 = cash()
	var cl: Dictionary = Vehicles.file_claim(id)
	check(cl.get("ok", false) and cash() > c0 and not Vehicles.db.has(id), "full coverage paid %s" % cl.get("payout", 0))

	# A parked street car becomes real; steal it.
	var sp = city.street_props
	var near: Array = sp.parked_cars_near(Vector3(-400, 0, 4.5), 200.0)
	check(near.size() > 0, "parked car props exist on Hamilton St")
	if near.size() > 0:
		var tgt: Dictionary = near[0]
		p.teleport(tgt.pos + Vector3(0, 0.3, 4.0), 0.0)
		await frames(90)
		check(Vehicles.ambient.active.size() > 0, "walking up swaps parked props for real cars: %d" % Vehicles.ambient.active.size())
		var real: Car = null
		for e in Vehicles.ambient.active:
			if e.pos.distance_to(tgt.pos) < 0.5:
				real = e.car
		check(real != null, "the prop next to you is now a real car")
		if real:
			var a2: Array = real.get_node("Interact").get_actions(p)
			check(str(a2[0].id) in ["break_in", "steal"], "street car offers break-in / steal")
			Vehicles.car_action(real, "steal", p)
			check(Vehicles.is_driving() and real.stolen and Vehicles.db.has(real.record_id), "stole and drove it; it's tracked as hot")
			Vehicles.player_exit_request(real)

	# Used lot: haggle and buy.
	var used: Dictionary = sites.used_inventory[0]
	var n0 := Vehicles.owned_ids().size()
	var hp: Control = load("res://vehicles/ui/haggle_panel.gd").new()
	hp.set("rec", used)
	hp.set("mode", "buy")
	UI.open_panel(hp)
	await frames(3)
	hp._offer = float(used.ask) * 0.9
	hp._make_offer()
	if not hp.done:
		hp._accept_counter()
	check(Vehicles.owned_ids().size() == n0 + 1, "haggled and bought a used %s" % VehicleCatalog.get_model(used.model).name)
	UI.close_all()

	# Vehicles panel and drive HUD draw without errors.
	var vp: Control = Vehicles.make_garage_panel()
	vp.set("standalone", true)
	UI.open_panel(vp)
	await frames(3)
	check(vp.is_inside_tree(), "vehicles panel lists %d cars" % Vehicles.owned().size())
	UI.close_all()
	print("\n%d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)


func _catalog() -> void:
	check(VehicleCatalog.ids().size() == 14, "14 models in the catalog")
	var ok := true
	for mid in VehicleCatalog.ids():
		var m := VehicleCatalog.get_model(mid)
		ok = ok and CarMesh.SHAPES.has(m.style) and float(m.price) > 0
	check(ok, "every model has a body shape and price")
	var a := Vehicles.make_record("arden_civis", {"miles": 10.0})
	var b := Vehicles.make_record("arden_civis", {"miles": 90000.0, "body": 60.0})
	check(VehicleCatalog.market_value(a) > VehicleCatalog.market_value(b), "value drops with miles and damage")
	check(Vehicles.premium(a, "full") > Vehicles.premium(a, "liability") and Vehicles.premium(a, "none") == 0.0, "full coverage costs more than liability")
	var sports := Vehicles.make_record("lumiere_vela", {})
	check(Vehicles.premium(sports, "full") > Vehicles.premium(Vehicles.make_record("lumiere_aria", {}), "full") * 0.9, "supercar insurance is steep")
