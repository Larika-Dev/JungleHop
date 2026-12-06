extends VPanel
## Haggling with Ray at Columbia Auto Exchange. mode "buy": make offers on a lot car; he counters,
## holds firm after three rounds, and an insulting lowball ends talks for the day. mode "sell": he
## opens low on your car and you push him up.

var rec: Dictionary = {}
var mode := "buy"
var choices: Array = []
var _round := 0
var _counter := 0.0
var _limit := 0.0
var _offer := 0.0
var _slider: HSlider
var _offer_l: Label
var _say: Label
var done := false


func _ready() -> void:
	custom_minimum_size = Vector2(620, 0)
	_setup()
	super._ready()


func _charm() -> int:
	var life := get_node_or_null("/root/Life")
	if life and life.get("skills") != null and life.skills.has_method("level"):
		return int(life.skills.level("charm"))
	return 0


func _setup() -> void:
	var value := VehicleCatalog.market_value(rec)
	if mode == "buy":
		_counter = float(rec.get("ask", value))
		_limit = float(rec.get("floor", value)) * (1.0 - 0.01 * _charm())
		_offer = roundf(_counter * 0.88 / 50.0) * 50.0
	else:
		_counter = Vehicles.sites.used_offer_for(rec)
		_limit = roundf(value * (0.82 + 0.008 * _charm()) / 50.0) * 50.0
		_offer = roundf(_counter * 1.15 / 50.0) * 50.0
	_round = 0
	_build()


func _build() -> void:
	clear()
	var m := VehicleCatalog.get_model(rec.model)
	if mode == "buy":
		title("Make an offer: %s" % m.name, Vehicles.condition_text(rec))
		if not Vehicles.sites.used_seller_mood_ok():
			text("Ray: \"We're done for today. Come back tomorrow.\"")
			button("Leave", close)
			return
	else:
		title("Sell your %s" % m.name, Vehicles.condition_text(rec))
		if choices.size() > 1:
			var r := row()
			text("Which car", r)
			option(choices.map(func(c): return "%s (%s)" % [VehicleCatalog.get_model(c.model).name, c.plate]), choices.find(rec), func(i): rec = choices[i]; _setup(), r)
	_say = text("Ray: \"%s\"" % ("I'm asking %s. It's a good car." % VPanel.money(_counter) if mode == "buy" else "Best I can do is %s." % VPanel.money(_counter)))
	var r2 := row()
	text("Your number", r2)
	_slider = HSlider.new()
	_slider.custom_minimum_size.x = 300
	_slider.step = 50.0
	if mode == "buy":
		_slider.min_value = roundf(_counter * 0.55 / 50.0) * 50.0
		_slider.max_value = _counter
	else:
		_slider.min_value = _counter
		_slider.max_value = roundf(VehicleCatalog.market_value(rec) * 1.2 / 50.0) * 50.0
	_slider.value = clampf(_offer, _slider.min_value, _slider.max_value)
	_slider.value_changed.connect(func(v): _offer = v; _offer_l.text = VPanel.money(v))
	r2.add_child(_slider)
	_offer_l = text(VPanel.money(_slider.value), r2)
	_offer = _slider.value
	var r3 := row()
	button("Make the offer" if mode == "buy" else "Ask for it", _make_offer, r3)
	button("Take %s" % VPanel.money(_counter), _accept_counter, r3)
	button("Walk away", close, r3)
	_recenter.call_deferred()


func _make_offer() -> void:
	if done:
		return
	_round += 1
	if mode == "buy":
		if _offer >= _limit or _offer >= _counter:
			_deal(_offer)
			return
		if _offer < float(rec.get("ask", _counter)) * 0.7:
			Vehicles.sites.insulted_day = GameClock.day
			_say.text = "Ray: \"Is that a joke? Get off my lot. Come back tomorrow.\""
			_slider.editable = false
			return
		if _round >= 3:
			_counter = maxf(_limit, _counter)
			_say.text = "Ray: \"%s. That's my final number.\"" % VPanel.money(_counter)
		else:
			_counter = maxf(_limit, roundf((_counter + _offer) * 0.5 / 50.0) * 50.0)
			_say.text = "Ray: \"I can come down to %s.\"" % VPanel.money(_counter)
	else:
		if _offer <= _counter:
			_deal(_offer)
			return
		if _offer > _limit * 1.25:
			_say.text = "Ray: \"Ha. No. %s, take it or leave it.\"" % VPanel.money(_counter)
			_round = 3
			return
		if _offer <= _limit:
			_deal(_offer)
			return
		_counter = minf(_limit, roundf((_counter + _offer) * 0.5 / 50.0) * 50.0)
		_say.text = ("Ray: \"%s, final.\"" if _round >= 3 else "Ray: \"Alright, %s.\"") % VPanel.money(_counter)


func _accept_counter() -> void:
	_deal(_counter)


func _deal(price: float) -> void:
	if done:
		return
	var m := VehicleCatalog.get_model(rec.model)
	if mode == "buy":
		var res: Dictionary = Vehicles.sites.buy_used(rec, price)
		if not res.get("ok", false):
			_say.text = str(res.reason)
			return
		done = true
		clear()
		title("Deal!", "You bought the %s for %s plus tax. It's parked at the front of the lot." % [m.name, VPanel.money(price)])
	else:
		done = true
		Vehicles.sites.sell_to_lot(str(rec.id), price)
		clear()
		title("Sold", "Ray pays you %s for the %s." % [VPanel.money(price), m.name])
	button("Done", close)
	_recenter.call_deferred()
