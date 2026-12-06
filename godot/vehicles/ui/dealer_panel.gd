extends VPanel
## Mount Motors: browse every model on a turntable, spec it (colour, finish, wheels), pick insurance
## and how to pay (cash, debit card, or finance with a down payment and term), then buy.

var focus_model := ""
var display_car: Car = null
var _model := ""
var _color := "Silver"
var _finish := "gloss"
var _wheels := "steel"
var _rim := "Silver"
var _ins := "liability"
var _pay := 0
var _down := 0.2
var _weeks := 104
var _preview: CarPreview
var _cfg: VBoxContainer
var _summary: Label
var _msg: Label
const PAY := ["Auto (card, then cash)", "Debit card", "Cash", "Finance"]
const TERMS := [52, 104, 156, 208, 260]


func _ready() -> void:
	custom_minimum_size = Vector2(1040, 0)
	_model = focus_model if focus_model != "" else "pellham_strand"
	if display_car and is_instance_valid(display_car):
		_color = str(display_car.rec.get("color", "Silver"))
	_build()
	super._ready()


func _build() -> void:
	clear()
	title("Mount Motors", "Every model in stock. Pick one, spec it, and drive it off the lot.")
	var h := row()
	var left := VBoxContainer.new()
	h.add_child(left)
	_preview = CarPreview.new()
	left.add_child(_preview)
	var list := ScrollContainer.new()
	list.custom_minimum_size = Vector2(460, 200)
	var lv := VBoxContainer.new()
	list.add_child(lv)
	left.add_child(list)
	for id in VehicleCatalog.ids():
		var m := VehicleCatalog.get_model(id)
		var b := Button.new()
		b.text = "%s   %s   %s" % [m.name, str(m.get("class", "")).capitalize(), VPanel.money(float(m.price))]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.toggle_mode = true
		b.button_pressed = id == _model
		b.pressed.connect(func(): _model = id; _build())
		lv.add_child(b)
	_cfg = VBoxContainer.new()
	_cfg.custom_minimum_size = Vector2(540, 0)
	_cfg.add_theme_constant_override("separation", 6)
	h.add_child(_cfg)
	var m := VehicleCatalog.get_model(_model)
	var spec := text("%s %s" % [m.brand, m.name], _cfg)
	spec.theme_type_variation = "HeaderSmall"
	var elec := VehicleCatalog.is_electric(_model)
	text("%s  ·  %d seats  ·  top speed %d mph  ·  %s  ·  0-60 in about %.1f s" % [str(m.style).capitalize(), int(m.seats), roundi(float(m.top) * 0.621),
		("%d mi range" % roundi(float(m.kwh) * float(m.mpkwh))) if elec else ("%d mpg" % int(m.mpg)),
		26.8 / (float(m.power) / float(m.mass) * 0.92)], _cfg, true)
	text(str(m.desc), _cfg, true)
	text("Paint: " + _color, _cfg)
	var sw := HFlowContainer.new()
	sw.custom_minimum_size.x = 520
	_cfg.add_child(sw)
	for cname in VehicleCatalog.COLORS:
		swatch(VehicleCatalog.COLORS[cname], func(): _color = cname; _refresh(), sw, 28.0, cname)
	var r1 := row(_cfg)
	text("Finish", r1)
	var fins := VehicleCatalog.FINISHES.keys()
	option(fins.map(func(f): return "%s (+%s)" % [f.capitalize(), VPanel.money(float(VehicleCatalog.FINISHES[f].price))]), fins.find(_finish), func(i): _finish = fins[i]; _refresh(), r1)
	text("Wheels", r1)
	var wh := VehicleCatalog.WHEELS.keys()
	option(wh.map(func(w): return "%s (+%s)" % [VehicleCatalog.WHEELS[w].name, VPanel.money(float(VehicleCatalog.WHEELS[w].price))]), wh.find(_wheels), func(i): _wheels = wh[i]; _refresh(), r1)
	var r2 := row(_cfg)
	text("Insurance", r2)
	var tiers := Vehicles.INSURANCE.keys()
	var probe := Vehicles.make_record(_model, {})
	option(tiers.map(func(t): return "%s%s" % [Vehicles.INSURANCE[t].name, ("  %s/wk" % VPanel.money(Vehicles.premium(probe, t))) if t != "none" else ""]), tiers.find(_ins), func(i): _ins = tiers[i]; _refresh(), r2)
	var r3 := row(_cfg)
	text("Pay with", r3)
	option(PAY, _pay, func(i): _pay = i; _build(), r3)
	if _pay == 3:
		var r4 := row(_cfg)
		text("Down", r4)
		var sl := HSlider.new()
		sl.min_value = 0.1
		sl.max_value = 0.9
		sl.step = 0.05
		sl.value = _down
		sl.custom_minimum_size.x = 160
		sl.value_changed.connect(func(v): _down = v; _refresh())
		r4.add_child(sl)
		text("Term", r4)
		option(TERMS.map(func(w): return "%d years" % (w / 52)), TERMS.find(_weeks), func(i): _weeks = TERMS[i]; _refresh(), r4)
	_summary = text("", _cfg)
	_msg = text("", _cfg)
	_msg.modulate = Color("#E8B923")
	var r5 := row(_cfg)
	button("Buy it", _buy, r5)
	button("Test drive", func():
		close()
		Vehicles.sites.start_test_drive(_model, _color, "mount_motors"), r5, Vehicles.sites != null and Vehicles.sites.test_drive.is_empty())
	button("Close", close, r5)
	_refresh()


func _refresh() -> void:
	_preview.show_car(_model, VehicleCatalog.color_of(_color), _finish, _wheels, VehicleCatalog.color_of(_rim))
	if display_car and is_instance_valid(display_car) and str(display_car.rec.model) == _model:
		display_car.rec["color"] = _color
		display_car.rec["finish"] = _finish
		display_car.rec["wheels"] = _wheels
		display_car.rebuild_body()
	var q: Dictionary = Vehicles.sites.quote(_model, _finish, _wheels) if Vehicles.sites else {"base": 0, "options": 0, "tax": 0, "fees": 0, "total": 0}
	var t := "Price %s  +  options %s  +  3%% highway-use tax %s  +  doc fee %s\nTotal %s" % [VPanel.money(q.base), VPanel.money(q.options), VPanel.money(q.tax), VPanel.money(q.fees), VPanel.money(q.total)]
	if _pay == 3:
		var down := roundf(float(q.total) * _down)
		var fin := float(q.total) - down
		var weekly := _estimate_weekly(fin, _weeks)
		t += "\nDown %s today, then about %s a week for %d years" % [VPanel.money(down), VPanel.money(weekly), _weeks / 52]
	var ins := Vehicles.premium(Vehicles.make_record(_model, {}), _ins)
	if ins > 0.0:
		t += "\nInsurance %s a week (%s)" % [VPanel.money(ins), Vehicles.INSURANCE[_ins].name]
	_summary.text = t


func _estimate_weekly(amount: float, weeks: int) -> float:
	var bank := get_node_or_null("/root/Bank")
	if bank and bank.has_method("quote_loan"):
		var qd = bank.quote_loan("auto", amount, weeks)
		if qd is Dictionary and qd.has("weekly"):
			return float(qd.weekly)
	return amount * (1.0 + 0.079 * weeks / 52.0) / weeks


func _buy() -> void:
	if Vehicles.sites == null:
		return
	var q: Dictionary = Vehicles.sites.quote(_model, _finish, _wheels)
	var pay: String = ["auto", "debit", "cash", "finance"][_pay]
	var res: Dictionary = Vehicles.sites.purchase(_model, {"color": _color, "finish": _finish, "wheels": _wheels, "rim": _rim,
		"insurance": _ins, "pay": pay, "down": roundf(float(q.total) * _down), "weeks": _weeks})
	if not res.get("ok", false):
		_msg.text = str(res.get("reason", "That didn't go through."))
		return
	var id: String = res.id
	clear()
	var m := VehicleCatalog.get_model(_model)
	title("Congratulations!", "Dana hands you the keys to your new %s %s. It's parked out front, plate %s." % [_color.to_lower(), m.name, Vehicles.db[id].plate])
	var r := row()
	button("Drive it away", func():
		close()
		var c: Car = Vehicles.nodes.get(id)
		if c == null:
			c = Vehicles.spawn(id)
		Vehicles.enter_car(c, GameState.get_player()), r)
	button("Walk out to it", close, r)
	_recenter.call_deferred()
