extends PanelContainer
## Homes (H): your homes (move in, give notice, sell, rent out, parking) and this week's listings
## (filter, details, tour, lease application, offers, closing with cash or a mortgage).

const K := preload("res://economy/ui/ui_kit.gd")

var prop: Node
var bank: Node
var tabs: TabContainer
var _filter := {"kind": "", "mode": "rent"}
var _detail_pid := ""
var _offer_state: Dictionary = {}   # {pid, price, result, message}
var _note := ""


func _ready() -> void:
	prop = get_node("/root/Property")
	bank = get_node("/root/Bank")
	custom_minimum_size = Vector2(900, 660)
	var outer := K.vbox(self, 10)
	var top := K.hbox(outer)
	var t := K.header(top, "Homes")
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	K.button(top, "Close (Esc)", func(): K.close_owner(self))
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(tabs)
	for n in ["My homes", "Listings"]:
		var sc := ScrollContainer.new()
		sc.name = n
		sc.custom_minimum_size = Vector2(0, 470)
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_theme_constant_override("separation", 8)
		sc.add_child(v)
		tabs.add_child(sc)
	tabs.tab_changed.connect(func(_i): refresh())
	if prop.holdings.size() <= 1:
		tabs.current_tab = 1
	refresh()


func show_listing(pid: String) -> void:
	_detail_pid = pid
	if tabs:
		tabs.current_tab = 1
		refresh()


func on_back() -> void:
	if _detail_pid != "":
		_detail_pid = ""
		_offer_state = {}
		refresh()
	else:
		K.close_owner(self)


func refresh() -> void:
	var v: VBoxContainer = tabs.get_child(tabs.current_tab).get_child(0)
	K.clear(v)
	if _note != "":
		K.label(v, _note, 17, K.GOLD)
	if tabs.current_tab == 0:
		_mine(v)
	elif _detail_pid != "":
		_detail(v, _detail_pid)
	else:
		_list(v)


func _set_note(t: String) -> void:
	_note = t
	refresh()


func _mine(v: VBoxContainer) -> void:
	var list: Array = prop.owned()
	if list.is_empty():
		K.label(v, "You don't have a place. Find one in Listings.", 0, K.MUTED)
	for h in list:
		var pid := str(h.id)
		var c := K.card(v, Color(0.3, 0.6, 0.35, 0.14) if h.is_home else Color(1, 1, 1, 0.05))
		var r := K.hbox(c)
		var l := K.label(r, "%s  ·  %s%s" % [h.name, h.kind_name, "  ·  HOME" if h.is_home else ""], 19)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		K.label(r, "Owned" if h.tenure == "owned" else "Renting", 16, K.GOLD)
		K.kv(c, "Size", "%d bed, %d bath, %d m² (%d sq ft)" % [int(h.bedrooms), maxi(int(h.baths), 1), int(h.area_m2), int(float(h.area_m2) * 10.764)])
		if h.tenure == "lease":
			K.kv(c, "Rent", "%s / week (deposit held %s)" % [bank.fmt(float(h.weekly_rent)), bank.fmt(float(h.deposit))])
			if h.get("evict_notice", false):
				K.label(c, "EVICTION NOTICE: pay the overdue rent now (Finances, B).", 16, K.RED)
		else:
			K.kv(c, "Market value", bank.fmt(float(h.value)))
			K.kv(c, "You paid", bank.fmt(float(h.price_paid)))
			K.kv(c, "Equity", bank.fmt(float(h.equity)), K.GREEN)
			if not (h.get("tenant", {}) as Dictionary).is_empty():
				var tn: Dictionary = h.tenant
				K.kv(c, "Tenant", ("%s, %s / week" % [tn.name, bank.fmt(float(tn.weekly))]) if str(tn.name) != "" else "advertised, waiting for a tenant")
			if not (h.get("for_sale", {}) as Dictionary).is_empty():
				K.kv(c, "For sale", "asking %s" % bank.fmt(float(h.for_sale.asking)))
		var gar: int = int(h.garage_capacity)
		if gar > 0:
			K.kv(c, "Garage", "%d car%s" % [gar, "s" if gar > 1 else ""])
		elif not (h.get("parking", {}) as Dictionary).is_empty():
			K.kv(c, "Parking", "permit at %s, spot %d" % [CityData.building(str(h.parking.deck)).get("name", "deck"), int(h.parking.spot)])
		var bar := K.hbox(c)
		if not h.is_home:
			K.button(bar, "Move in here", func():
				prop.move_in(pid)
				refresh())
		K.button(bar, "Go there", func():
			var home := get_node_or_null("/root/Home")
			K.close_owner(self)
			if home: home.travel_to(prop.entry_position(pid), str(h.name)))
		if h.tenure == "lease":
			K.button(bar, "Give notice and move out", func():
				var why: String = prop.give_notice(pid)
				_set_note("You handed in the keys. Your deposit came back." if why == "" else why))
		else:
			if (h.get("for_sale", {}) as Dictionary).is_empty():
				for pct in [0.97, 1.0, 1.05]:
					var ask: float = round(float(h.value) * pct / 1000.0) * 1000.0
					K.button(bar, "Sell at %s" % bank.fmt(ask), func():
						var why: String = prop.list_for_sale(pid, ask)
						_set_note(why if why != "" else "Listed for %s. Buyers usually show up within a few days." % bank.fmt(ask)))
			else:
				K.button(bar, "Take off the market", func():
					prop.cancel_sale(pid)
					refresh())
			if not h.is_home:
				var renting := not (h.get("tenant", {}) as Dictionary).is_empty()
				K.button(bar, "Stop renting it out" if renting else "Rent it out (%s/wk)" % bank.fmt(prop.rent_of(pid)), func():
					var why: String = prop.rent_out(pid, not renting)
					_set_note(why if why != "" else ("Advertised. A property manager finds a tenant for an 8% cut." if not renting else "Your tenant moves out.")))
		if gar == 0 and (h.get("parking", {}) as Dictionary).is_empty():
			K.button(bar, "Buy a deck parking permit (%s/wk)" % bank.fmt(prop.PARKING_PERMIT_WEEKLY), func():
				var why: String = prop.buy_parking_permit(pid)
				_set_note(why if why != "" else "Permit bought. Your spot shows on the map."))
		elif gar == 0:
			K.button(bar, "Cancel parking permit", func():
				prop.cancel_parking_permit(pid)
				refresh())


func _list(v: VBoxContainer) -> void:
	var r := K.hbox(v)
	var mode := OptionButton.new()
	mode.add_item("For rent")
	mode.add_item("For sale")
	mode.select(0 if _filter.mode == "rent" else 1)
	mode.item_selected.connect(func(i):
		_filter.mode = "rent" if i == 0 else "sale"
		refresh())
	r.add_child(mode)
	var kinds := ["", "apartment", "condo", "house", "luxury"]
	var kind := OptionButton.new()
	for k in kinds:
		kind.add_item("All types" if k == "" else prop.KIND_NAMES[k])
	kind.select(kinds.find(_filter.kind))
	kind.item_selected.connect(func(i):
		_filter.kind = kinds[i]
		refresh())
	r.add_child(kind)
	K.label(r, "Market changes every Monday.", 14, K.MUTED)
	var f := {"kind": _filter.kind}
	f["for_rent" if _filter.mode == "rent" else "for_sale"] = true
	var list: Array = prop.listings(f)
	K.label(v, "%d listings" % list.size(), 15, K.MUTED)
	for e in list:
		var c := K.card(v)
		var h := K.hbox(c)
		var l := K.label(h, "%s  ·  %s" % [e.name, e.kind_name], 18)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		K.label(h, ("%s / wk" % bank.fmt(float(e.rent_weekly))) if _filter.mode == "rent" else bank.fmt(float(e.price)), 18, K.GREEN)
		var h2 := K.hbox(c)
		var d := K.label(h2, "%s  ·  %d bed  ·  %d m²%s" % [str(e.district).capitalize().replace("_", " "), int(e.bedrooms), int(e.area_m2),
			("  ·  %d-car garage" % int(e.garage_capacity)) if int(e.garage_capacity) > 0 else ""], 15, K.MUTED)
		d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var pid := str(e.id)
		K.button(h2, "Details", func(): show_listing(pid))


func _detail(v: VBoxContainer, pid: String) -> void:
	var e: Dictionary = prop.listing(pid)
	K.button(v, "← Back to listings", func(): on_back())
	K.header(v, "%s" % e.name)
	K.label(v, "%s in %s" % [e.kind_name, str(e.district).capitalize().replace("_", " ")], 17, K.MUTED)
	var c := K.card(v)
	K.kv(c, "Bedrooms / baths", "%d / %d" % [int(e.bedrooms), maxi(int(e.baths), 1)])
	K.kv(c, "Floor area", "%d m² (%d sq ft)%s" % [int(e.area_m2), int(float(e.area_m2) * 10.764), ", %d floors" % int(e.floors) if int(e.floors) > 1 else ""])
	K.kv(c, "Garage / parking", ("%d-car garage" % int(e.garage_capacity)) if int(e.garage_capacity) > 0 else "street, or a deck permit (%s/wk)" % bank.fmt(prop.PARKING_PERMIT_WEEKLY))
	K.kv(c, "Utilities (estimate)", "%s / week" % bank.fmt(float(e.utilities_weekly)))
	if float(e.hoa_weekly) > 0.0:
		K.kv(c, "HOA dues", "%s / week" % bank.fmt(float(e.hoa_weekly)))
	if e.for_rent:
		K.kv(c, "Rent", "%s / week, deposit %s" % [bank.fmt(float(e.rent_weekly)), bank.fmt(float(e.rent_weekly) * prop.DEPOSIT_WEEKS)], K.GREEN)
	if e.for_sale:
		K.kv(c, "Asking price", bank.fmt(float(e.price)), K.GREEN)
		K.kv(c, "Property tax", "%s / week" % bank.fmt(prop.property_tax_of(pid)))
	var bar := K.hbox(v)
	K.button(bar, "Go see it (walk there)", func():
		var home := get_node_or_null("/root/Home")
		K.close_owner(self)
		if home: home.travel_to(prop.entry_position(pid), str(e.name)))
	if e.status != "listed":
		K.label(v, "This place is no longer on the market." if e.status != "yours" else "This is yours.", 0, K.MUTED)
		return
	if e.for_rent:
		var why: String = prop.lease_check(pid)
		K.button(bar, "Sign the lease and move in", func():
			var r: String = prop.sign_lease(pid)
			if r == "":
				_detail_pid = ""
				tabs.current_tab = 0
				_set_note("Lease signed. The keys are yours.")
			else:
				_set_note(r), why)
		if why != "":
			K.label(v, "Landlord: " + why, 15, K.RED)
	if e.for_sale:
		_offer_ui(v, pid, e)


func _offer_ui(v: VBoxContainer, pid: String, e: Dictionary) -> void:
	K.header(v, "Make an offer")
	var r := K.hbox(v)
	var offer := SpinBox.new()
	offer.min_value = round(float(e.price) * 0.7)
	offer.max_value = round(float(e.price) * 1.2)
	offer.step = 500
	offer.prefix = "$"
	offer.value = _offer_state.get("price", round(float(e.price) * 0.95 / 500.0) * 500.0)
	offer.custom_minimum_size.x = 200
	r.add_child(offer)
	K.button(r, "Submit offer", func():
		var res: Dictionary = prop.make_offer(pid, offer.value)
		_offer_state = {"pid": pid, "price": res.price if res.result != "rejected" else offer.value, "result": res.result, "message": res.message}
		refresh())
	if _offer_state.get("pid", "") == pid:
		K.label(v, str(_offer_state.message), 17, K.GOLD)
		if _offer_state.result == "countered":
			K.button(v, "Accept the counteroffer (%s)" % bank.fmt(float(_offer_state.price)), func():
				_offer_state.result = "accepted"
				refresh())
		if _offer_state.result == "accepted":
			_closing(v, pid, float(_offer_state.price))


func _closing(v: VBoxContainer, pid: String, price: float) -> void:
	var q: Dictionary = prop.purchase_quote(pid, price)
	var c := K.card(v, Color(0.9, 0.75, 0.3, 0.1))
	K.label(c, "Closing", 19)
	K.kv(c, "Price", bank.fmt(price))
	K.kv(c, "Closing costs (2%)", bank.fmt(float(q.closing)))
	K.kv(c, "You have (cash + checking + savings)", bank.fmt(bank.cash() + bank.checking() + bank.savings()))
	var mq: Dictionary = q.mortgage_quote
	K.kv(c, "Minimum down payment", bank.fmt(float(q.down_min)))
	if mq.ok:
		K.kv(c, "Mortgage", "%s at %.2f%% APR: %s / week for 30 years" % [bank.fmt(price - float(q.down)), float(mq.apr) * 100.0, bank.fmt(float(mq.weekly))])
	else:
		K.kv(c, "Mortgage", "not approved: %s" % mq.reason, K.RED)
	var r := K.hbox(c)
	K.button(r, "Pay cash (%s)" % bank.fmt(float(q.cash_needed_cash)), func(): _buy(pid, price, "cash"))
	K.button(r, "Mortgage, %s down + closing" % bank.fmt(float(q.down_min)), func(): _buy(pid, price, "mortgage"),
		"" if mq.ok else str(mq.reason))


func _buy(pid: String, price: float, how: String) -> void:
	var why: String = prop.buy(pid, price, how)
	if why == "":
		_offer_state = {}
		_detail_pid = ""
		tabs.current_tab = 0
		_set_note("Congratulations! %s is yours." % prop.get_unit(pid).name)
	else:
		_set_note(why)
