extends VPanel
## Ridgeline Customs: repairs, service, paint (colour + finish), wheels (style + rim colour) and
## upgrades (engine, brakes, suspension, armour, alarm/tracker, tint). Changes preview live on the
## car in the bay; you pay for the cart at the end or walk away and everything reverts.

var car: Car
var _orig: Dictionary
var _tab := "repair"
var _repairs := {}            # body/engine/tires/service/wash -> bool
var _use_insurance := false
var _cart: Label
var _msg: Label
var _angle := 0.6


func _ready() -> void:
	custom_minimum_size = Vector2(560, 0)
	_orig = car.rec.duplicate(true)
	if Vehicles.sites:
		Vehicles.sites.bay_camera(car, true)
		Vehicles.sites.orbit_bay_camera(car, _angle)
	_build()
	super._ready()
	position.x = 30


func _recenter() -> void:
	if is_inside_tree():
		reset_size()
		position = Vector2(30, (get_viewport_rect().size.y - size.y) * 0.5)


func _build() -> void:
	clear()
	var m := car.model
	title("Ridgeline Customs", "%s  ·  %s" % [m.name, car.plate])
	var tabs := row()
	for t in [["repair", "Repair"], ["paint", "Paint"], ["wheels", "Wheels"], ["perf", "Upgrades"]]:
		var b := button(t[1], func(): _tab = t[0]; _build(), tabs)
		b.toggle_mode = true
		b.button_pressed = _tab == t[0]
	sep()
	match _tab:
		"repair": _repair_tab()
		"paint": _paint_tab()
		"wheels": _wheel_tab()
		"perf": _perf_tab()
	sep()
	var cam := row()
	button("<  Turn", func(): _angle -= 0.6; Vehicles.sites.orbit_bay_camera(car, _angle), cam)
	button("Turn  >", func(): _angle += 0.6; Vehicles.sites.orbit_bay_camera(car, _angle), cam)
	_cart = text("")
	_msg = text("")
	_msg.modulate = Color("#E8B923")
	var r := row()
	button("Pay and finish", _checkout, r)
	button("Leave without changes", _cancel, r)
	_update_cart()
	_recenter.call_deferred()


func _repair_tab() -> void:
	var q: Dictionary = Vehicles.sites.repair_quote(_orig)
	text(Vehicles.condition_text(_orig), null, true)
	var labels := {"body": "Body and paint repair", "engine": "Engine repair", "tires": "Replace flat tires", "service": "Oil change and service", "wash": "Hand wash"}
	for k in ["body", "engine", "tires", "service", "wash"]:
		if float(q[k]) <= 0.0:
			continue
		var cb := CheckBox.new()
		cb.text = "%s  %s" % [labels[k], VPanel.money(float(q[k]))]
		cb.button_pressed = _repairs.get(k, false)
		cb.toggled.connect(func(on): _repairs[k] = on; _apply_preview(); _update_cart())
		body.add_child(cb)
	if q.body + q.engine + q.tires + q.service + q.wash <= 0.0:
		text("Nothing to fix. She's in perfect shape.")
	if Vehicles.covers(_orig, "repairs") and (q.body + q.engine) > Vehicles.DEDUCTIBLE:
		var ins := CheckBox.new()
		ins.text = "Claim body and engine work on insurance (you pay the %s deductible; premium rises)" % VPanel.money(Vehicles.DEDUCTIBLE)
		ins.button_pressed = _use_insurance
		ins.toggled.connect(func(on): _use_insurance = on; _update_cart())
		body.add_child(ins)


func _paint_tab() -> void:
	text("Colour: %s" % car.rec.color)
	var sw := HFlowContainer.new()
	sw.custom_minimum_size.x = 520
	body.add_child(sw)
	for cname in VehicleCatalog.COLORS:
		swatch(VehicleCatalog.COLORS[cname], func(): car.rec["color"] = cname; _apply_preview(); _build(), sw, 30.0, cname)
	var r := row()
	text("Finish", r)
	var fins := VehicleCatalog.FINISHES.keys()
	option(fins.map(func(f): return f.capitalize()), fins.find(str(car.rec.finish)), func(i): car.rec["finish"] = fins[i]; _apply_preview(); _update_cart(), r)
	text("A full respray costs $1,200 plus the finish. A respray also cools off a stolen car.", null, true)


func _wheel_tab() -> void:
	var r := row()
	text("Style", r)
	var wh := VehicleCatalog.WHEELS.keys()
	option(wh.map(func(w): return "%s  %s" % [VehicleCatalog.WHEELS[w].name, VPanel.money(float(VehicleCatalog.WHEELS[w].price))]), wh.find(str(car.rec.wheels)), func(i): car.rec["wheels"] = wh[i]; _apply_preview(); _update_cart(), r)
	text("Rim colour: %s" % car.rec.rim)
	var sw := HFlowContainer.new()
	sw.custom_minimum_size.x = 520
	body.add_child(sw)
	for cname in ["Silver", "Midnight Black", "Graphite", "Bronze", "Arctic White", "Sunburst Yellow", "Racing Red", "Carolina Blue"]:
		swatch(VehicleCatalog.color_of(cname), func(): car.rec["rim"] = cname; _apply_preview(); _build(), sw, 30.0, cname)


func _perf_tab() -> void:
	var ups: Dictionary = car.rec.get("upgrades", {})
	for k in VehicleCatalog.UPGRADES:
		var u: Dictionary = VehicleCatalog.UPGRADES[k]
		var r := row()
		var l := text(u.name, r)
		l.custom_minimum_size.x = 190
		var levels: Array = u.levels
		var have := int(_orig.get("upgrades", {}).get(k, 0))
		var items := []
		for i in levels.size():
			items.append("Stock" if i == 0 else ("Level %d  %s" % [i, VPanel.money(float(levels[i])) if i > have else "owned"]))
		option(items, int(ups.get(k, 0)), func(i):
			var u2: Dictionary = car.rec.get("upgrades", {}).duplicate()
			u2[k] = i
			car.rec["upgrades"] = u2
			_apply_preview()
			_update_cart(), r)
	text("Engine: more power. Brakes: shorter stops. Suspension: grip. Armor: less crash damage. Alarm level 2 adds a GPS tracker that finds the car if it's stolen.", null, true)


## What changed against the car as it came in, and what it costs.
func _cart_lines() -> Array:
	var out := []
	var q: Dictionary = Vehicles.sites.repair_quote(_orig)
	var labels := {"body": "Body repair", "engine": "Engine repair", "tires": "Tires", "service": "Service", "wash": "Wash"}
	var claim := 0.0
	for k in _repairs:
		if _repairs[k] and float(q.get(k, 0.0)) > 0.0:
			if _use_insurance and (k == "body" or k == "engine"):
				claim += float(q[k])
			else:
				out.append([labels[k], float(q[k])])
	if claim > 0.0:
		out.append(["Insurance deductible", minf(claim, Vehicles.DEDUCTIBLE)])
	if str(car.rec.color) != str(_orig.color) or str(car.rec.finish) != str(_orig.finish):
		out.append(["Respray (%s %s)" % [car.rec.color, car.rec.finish], 1200.0 + float(VehicleCatalog.FINISHES[car.rec.finish].price)])
	if str(car.rec.wheels) != str(_orig.wheels):
		out.append(["Wheels: " + VehicleCatalog.WHEELS[car.rec.wheels].name, maxf(250.0, float(VehicleCatalog.WHEELS[car.rec.wheels].price))])
	if str(car.rec.rim) != str(_orig.rim):
		out.append(["Rim powder coat", 400.0])
	var ups: Dictionary = car.rec.get("upgrades", {})
	var had: Dictionary = _orig.get("upgrades", {})
	for k in ups:
		var lv := int(ups[k])
		var old := int(had.get(k, 0))
		if lv > old:
			var levels: Array = VehicleCatalog.UPGRADES[k].levels
			var cost := 0.0
			for i in range(old + 1, lv + 1):
				cost += float(levels[i])
			out.append(["%s level %d" % [VehicleCatalog.UPGRADES[k].name, lv], cost])
		elif lv < old:
			out.append(["%s back to level %d" % [VehicleCatalog.UPGRADES[k].name, lv], 150.0])
	return out


func _update_cart() -> void:
	if _cart == null:
		return
	var lines := _cart_lines()
	var total := 0.0
	var t := ""
	for l in lines:
		t += "%s  %s\n" % [l[0], VPanel.money(l[1])]
		total += float(l[1])
	_cart.text = (t + "Total  " + VPanel.money(total)) if lines.size() > 0 else "Nothing in the cart yet."


func _apply_preview() -> void:
	var tmp := car.rec
	var q: Dictionary = Vehicles.sites.repair_quote(_orig)
	tmp["body"] = 100.0 if _repairs.get("body", false) and q.body > 0 else float(_orig.body)
	tmp["dents"] = [] if _repairs.get("body", false) and q.body > 0 else _orig.get("dents", []).duplicate(true)
	tmp["tires"] = 15 if _repairs.get("tires", false) else int(_orig.tires)
	tmp["dirt"] = 0.0 if _repairs.get("wash", false) or str(tmp.color) != str(_orig.color) else float(_orig.get("dirt", 0.0))
	car.rebuild_body()


func _checkout() -> void:
	var lines := _cart_lines()
	var total := 0.0
	for l in lines:
		total += float(l[1])
	if total > 0.0 and not Vehicles.charge(total, "Ridgeline Customs: %s" % car.model.name, "vehicle_repair"):
		_msg.text = "Not enough money for %s." % VPanel.money(total)
		return
	var r := car.rec
	if _repairs.get("engine", false):
		r["engine"] = 100.0
	if _repairs.get("service", false):
		r["service"] = 100.0
	if _use_insurance and (_repairs.get("body", false) or _repairs.get("engine", false)):
		r["claims"] = int(r.get("claims", 0)) + 1
		if str(r.insurance) != "none" and car.record_id != "":
			Vehicles.set_insurance(car.record_id, str(r.insurance))
	if str(r.color) != str(_orig.color) and r.get("stolen_by_player", false):
		r["stolen_by_player"] = false
		car.stolen = false
		UI.notify("Fresh paint and new plates. Nobody's looking for this car anymore.", 5.0)
		r["plate"] = Vehicles.new_plate()
		car.plate = r.plate
	car.locked = false
	car.rebuild_body()
	_finish_up()
	if total > 0.0:
		UI.notify("Mo: \"All done. %s.\"" % VPanel.money(total))


func _cancel() -> void:
	for k in _orig:
		car.rec[k] = _orig[k]
	car.rebuild_body()
	_finish_up()


func _finish_up() -> void:
	if Vehicles.sites:
		Vehicles.sites.bay_camera(car, false)
	Vehicles.vehicles_changed.emit()
	close()


func on_back() -> void:
	_cancel()
