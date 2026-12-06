extends VPanel
## Pump or charger: choose how much, see the price, pay by card or cash.

var car: Car
var site_id := ""
var price := 3.0
var _units := 0.0
var _max := 0.0
var _l: Label
var _method := 0


func _ready() -> void:
	var ev := VehicleCatalog.is_electric(str(car.rec.model))
	var cap := float(car.model.get("kwh", 60.0)) if ev else float(car.model.tank)
	_max = snappedf((1.0 - car.fuel_fraction()) * cap, 0.1)
	_units = _max
	var unit := "kWh" if ev else "gal"
	title(("Charge" if ev else "Fill up") + ": " + car.model.name, "%s at $%.2f/%s. %s %d%% full." % ["Charging" if ev else "Regular", price, unit, "Battery" if ev else "Tank", roundi(car.fuel_fraction() * 100.0)])
	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = maxf(_max, 0.1)
	sl.step = 0.1
	sl.value = _units
	sl.custom_minimum_size.x = 420
	sl.value_changed.connect(func(v): _units = v; _upd(unit))
	body.add_child(sl)
	_l = text("")
	var r := row()
	text("Pay with", r)
	option(["Card or cash", "Debit card", "Cash"], 0, func(i): _method = i, r)
	var r2 := row()
	button("Pay at the pump", _pay, r2, _max > 0.05)
	button("Cancel", close, r2)
	_upd(unit)
	super._ready()


func _upd(unit: String) -> void:
	_l.text = "%.1f %s  =  $%.2f" % [_units, unit, _units * price]


func _pay() -> void:
	var cost: float = Vehicles.sites.refuel(car, _units, site_id, ["auto", "debit", "cash"][_method])
	if cost <= 0.0:
		_l.text = "Payment declined."
		return
	UI.notify("Paid $%.2f. Tank %d%% full." % [cost, roundi(car.fuel_fraction() * 100.0)])
	close()
