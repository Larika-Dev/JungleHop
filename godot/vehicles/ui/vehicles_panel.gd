extends VPanel
## Your vehicles: where each car is, fuel and condition, insurance, delivery, stolen-car reports and
## claims, parking tickets. Used as a standalone panel and embedded in the pause menu / phone.

var standalone := false


func _ready() -> void:
	custom_minimum_size = Vector2(760, 0)
	Vehicles.vehicles_changed.connect(_rebuild_later)
	_build()
	if standalone:
		super._ready()


func _rebuild_later() -> void:
	if is_inside_tree():
		_build.call_deferred()


func _build() -> void:
	clear()
	var ids := Vehicles.owned_ids()
	title("Vehicles", "%d car%s  ·  Gas cans: %d" % [ids.size(), "" if ids.size() == 1 else "s", Vehicles.sites.gas_cans if Vehicles.sites else 0])
	if ids.is_empty():
		text("You don't own a car yet. Mount Motors on Bobbin Rd sells new ones; Columbia Auto Exchange on Columbia St sells used.", null, true)
	var list := scroll(380)
	for row_ in Vehicles.owned():
		_car_row(list, row_)
	var due := Vehicles.unpaid_tickets()
	if due.size() > 0:
		sep()
		text("Unpaid parking tickets: %d, %s total (doubles after 7 days; ignore them and the city tows you)." % [due.size(), VPanel.money(Vehicles.unpaid_total())])
		button("Pay all tickets", func():
			if not Vehicles.pay_tickets():
				UI.notify("Not enough money."))
	var cur := Vehicles.current_car()
	if cur:
		sep()
		var r := row()
		text("Driving the %s." % cur.model.name, r)
		button("Headlights " + ("off" if cur.lights_on else "on"), func(): cur.lights_on = not cur.lights_on; _build(), r)
	if standalone:
		sep()
		button("Close", close)


func _car_row(parent: Control, d: Dictionary) -> void:
	var box := PanelContainer.new()
	var v := VBoxContainer.new()
	box.add_child(v)
	parent.add_child(box)
	var id: String = d.id
	var r: Dictionary = Vehicles.db[id]
	text("%s  ·  %s  ·  %s  ·  worth about %s" % [d.name, d.plate, str(r.color), VPanel.money(float(d.value))], v)
	text("%s  ·  fuel %d%%  ·  condition %d%%  ·  %s mi" % [d.place, roundi(float(d.fuel) * 100.0), roundi(float(d.condition) * 100.0), Vehicles._commas(float(r.get("miles", 0.0)))], v, true)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	v.add_child(h)
	var st: String = d.status
	var tiers := Vehicles.INSURANCE.keys()
	if st != "stolen" and st != "destroyed":
		option(tiers.map(func(t): return "%s %s" % [Vehicles.INSURANCE[t].name, ("%s/wk" % VPanel.money(Vehicles.premium(r, t))) if t != "none" else ""]), tiers.find(str(r.insurance)), func(i): Vehicles.set_insurance(id, tiers[i]), h)
	match st:
		"parked", "stored":
			var driving: bool = Vehicles.current_car() != null and Vehicles.current_car().record_id == id
			if not driving:
				button("Deliver to me (%s)" % VPanel.money(Vehicles.DELIVERY_FEE), func():
					if Vehicles.request_delivery(id) and standalone:
						close(), h)
			if Vehicles.sites and Vehicles.sites.gas_cans > 0 and Vehicles.nodes.has(id):
				var c: Car = Vehicles.nodes[id]
				if is_instance_valid(c) and GameState.get_player() and c.global_position.distance_to(GameState.get_player().global_position) < 8.0:
					button("Pour a gas can", func(): Vehicles.sites.pour_gas_can(c); _build(), h)
		"impounded":
			text("At the City Impound Lot on Miller's Run Rd: %s to release." % VPanel.money(Vehicles.impound_fee(id)), h)
		"stolen":
			button("Report stolen", func(): Vehicles.report_stolen(id), h, not r.get("reported", false))
			button("File insurance claim", func():
				var res := Vehicles.file_claim(id)
				UI.notify("Claim paid: %s" % VPanel.money(float(res.payout)) if res.get("ok", false) else str(res.reason), 5.0), h)
		"destroyed":
			button("File insurance claim", func():
				var res := Vehicles.file_claim(id)
				UI.notify("Claim paid: %s" % VPanel.money(float(res.payout)) if res.get("ok", false) else str(res.reason), 5.0), h)
