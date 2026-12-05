extends SceneTree
## Headless tests for Bank and Property.
##   godot --headless --path godot -s res://economy/tests/run_tests.gd

var failures := 0
var passes := 0
var bank: Node
var prop: Node
var life: Node
var gs: Node
var clock: Node
var CityData: Node


func _initialize() -> void:
	_run.call_deferred()


func ok(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("PASS  " + what)
	else:
		failures += 1
		printerr("FAIL  " + what)


func near(a: float, b: float, eps: float = 0.011) -> bool:
	return absf(a - b) <= eps


func days(n: int) -> void:
	clock.advance_minutes(n * 1440.0)


func _run() -> void:
	await process_frame
	await process_frame
	bank = root.get_node("Bank")
	prop = root.get_node("Property")
	life = root.get_node("Life")
	gs = root.get_node("GameState")
	clock = root.get_node("GameClock")
	CityData = root.get_node("CityData")
	var home = root.get_node("Home")
	gs.player_profile = gs.default_profile()
	gs.game_started.emit()
	await process_frame
	await process_frame
	await process_frame

	# --- New game ---------------------------------------------------------------------------
	ok(near(bank.cash(), 1000.0), "new game: $1,000 cash (%s)" % bank.cash())
	ok(near(bank.checking(), 0.0), "new game: empty checking")
	ok(home.room_id != "", "Home assigned a starter room")
	ok(prop.home_pid.begins_with("roomshare:"), "starter room is a roomshare holding (%s)" % prop.home_pid)
	ok(bank.bills.has("rent:" + prop.home_pid), "starter rent is a Bank bill")
	ok(not life.money.bills.has("rent"), "Life.money no longer bills rent")
	ok(near(float(bank.bills["rent:" + prop.home_pid].amount), 150.0), "starter rent $150/week")

	# --- Catalogue ------------------------------------------------------------------------------
	var counts := {}
	for pid in prop.catalog:
		var k: String = prop.catalog[pid].kind
		counts[k] = int(counts.get(k, 0)) + 1
	print("catalog: ", counts)
	for k in ["apartment", "condo", "house", "luxury"]:
		ok(int(counts.get(k, 0)) > 5, "catalog has %ss (%d)" % [k, int(counts.get(k, 0))])
		var l: Array = prop.listings({"kind": k})
		ok(not l.is_empty(), "listings this week include %ss (%d)" % [k, l.size()])
	var condo: Dictionary = prop.listings({"kind": "condo", "for_sale": true})[0]
	var house: Dictionary = prop.listings({"kind": "house", "for_sale": true})[0]
	var lux: Dictionary = prop.listings({"kind": "luxury"})[0]
	print("cheapest condo %s, house %s, luxury %s" % [condo.price, house.price, lux.price])
	ok(condo.price > 80000 and condo.price < 600000, "condo price plausible (%s)" % condo.price)
	ok(house.price > 150000 and house.price < 1500000, "house price plausible (%s)" % house.price)
	ok(lux.price > house.price, "luxury costs more than the cheapest house")
	var apt: Dictionary = prop.listings({"kind": "apartment"})[0]
	ok(apt.rent_weekly > 100 and apt.rent_weekly < 800, "apartment rent plausible (%s/wk)" % apt.rent_weekly)
	ok(prop.entry_position(apt.id) != Vector3.ZERO, "apartment has an entry position inside")
	ok(CityData.room_at(prop.entry_position(apt.id)).get("roomId", "") in prop.get_unit(apt.id).rooms, "entry position is inside the unit")

	# --- Paying -----------------------------------------------------------------------------
	bank.pay_preference = "card"
	ok(not bank.charge(5.0, "Coffee", "food", "debit"), "debit declined with empty checking")
	ok(bank.charge(5.0, "Coffee", "food"), "auto falls back to cash")
	ok(near(bank.cash(), 995.0), "cash paid")
	ok(bank.transfer("cash", "checking", 500.0), "deposit cash to checking")
	ok(bank.charge(20.0, "Lunch", "food"), "card payment")
	ok(near(bank.checking(), 480.0) and near(bank.cash(), 495.0), "card drew checking, not cash")
	ok(bank.charge(10.0, "Tacos", "food", "auto", true) and near(bank.cash(), 485.0), "cash-only place takes cash")
	ok(not bank.charge(100000.0, "Too much", "shopping"), "can't overspend")
	ok(bank.transactions(10)[0].memo == "Tacos", "history newest first")
	var before: int = bank.history.size()
	life.money.add(12.0, "Found money")
	ok(bank.history.size() == before + 1, "outside Life.money changes are recorded too")

	# --- Price tiers --------------------------------------------------------------------------
	var tiers := {}
	for b in CityData.buildings:
		if b.get("business") is Dictionary:
			tiers[bank.price_tier(str(b.id)).tier] = true
	ok(tiers.size() >= 3, "businesses span price tiers (%s)" % str(tiers.keys()))
	var cafe := ""
	for b in CityData.buildings:
		if b.get("business") is Dictionary and str(b.business.get("type", "")) == "cafe" and bank.price_tier(str(b.id)).tier != "standard":
			cafe = str(b.id)
			break
	if cafe != "":
		var def: Dictionary = life.actions.defs.get("buy_coffee", {})
		var p: float = bank.life_price(def, {"building_id": cafe})
		ok(not near(p, float(def.cost)), "coffee price differs at a %s cafe (%s vs %s)" % [bank.price_tier(cafe).tier, p, def.cost])
		life.place = {"building_id": cafe}
		ok(near(life.price_of(def), p), "Life.price_of uses the tier")

	# --- ATM ------------------------------------------------------------------------------
	ok(bank.set_pin("4321") and bank.check_pin("4321") and not bank.check_pin("0000"), "PIN set and checked")
	var c0: float = bank.cash()
	ok(bank.atm_withdraw(40.0, true) == "" and near(bank.cash(), c0 + 40.0), "in-network ATM withdrawal, no fee")
	var k0: float = bank.checking()
	ok(bank.atm_withdraw(20.0, false) == "" and near(bank.checking(), k0 - 23.0), "other bank's ATM charges $3")
	bank.credit(2000.0, "Test", "income")
	ok(bank.atm_withdraw(600.0, true) != "", "daily ATM limit enforced")
	bank.freeze_card(true)
	ok(bank.atm_withdraw(20.0, true) != "" and not bank.charge(1.0, "x", "food", "debit"), "frozen card can't be used")
	bank.freeze_card(false)

	# --- Direct deposit --------------------------------------------------------------------
	var k1: float = bank.checking()
	bank.direct_deposit(812.5, "Pamlico Coffee House", "", {"gross": 1000.0, "tax": 187.5, "net": 812.5, "hours": 40.0, "period_start_day": 1, "period_end_day": 7})
	ok(near(bank.checking(), k1 + 812.5), "direct deposit lands in checking")
	ok(bank.stubs.size() == 1 and near(float(bank.stubs[0].tax), 187.5), "pay stub kept")

	# --- Savings ---------------------------------------------------------------------------
	ok(bank.open_savings() and bank.transfer("checking", "savings", 1000.0) and near(bank.savings(), 1000.0), "savings account")

	# --- Bills, late fees, credit ------------------------------------------------------------
	bank.add_recurring("test_bill", 50.0, 7, "Test bill", "utilities", true, 1)
	var k2: float = bank.checking()
	days(1)
	ok(near(bank.checking(), k2 - 50.0 - (float(bank.bills["rent:" + prop.home_pid].amount) if int(bank.bills["rent:" + prop.home_pid].due_day) - 7 <= clock.day else 0.0), 200.0), "autopay ran")
	ok(float(bank.bills["test_bill"].overdue) == 0.0, "autopaid bill not overdue")
	bank.set_autopay("test_bill", false)
	var cs: int = bank.credit_score
	days(7)
	ok(float(bank.bills["test_bill"].overdue) >= 50.0, "manual bill goes overdue")
	days(4)
	ok(float(bank.bills["test_bill"].overdue) >= 75.0, "late fee after the grace period (%s)" % bank.bills["test_bill"].overdue)
	ok(bank.credit_score < cs, "credit score dropped (%d -> %d)" % [cs, bank.credit_score])
	ok(bank.pay_bill("test_bill") and float(bank.bills["test_bill"].overdue) == 0.0, "pay overdue bill")
	bank.remove_recurring("test_bill")

	# --- Loans -----------------------------------------------------------------------------
	var q: Dictionary = bank.quote_loan("personal", 3000.0, 52)
	ok(q.ok, "personal loan approved with income (%s)" % q.reason)
	var r: Dictionary = bank.request_loan(3000.0, 52, "Test loan")
	ok(r.ok and bank.loans.has(r.loan_id), "loan opened")
	var bal: float = bank.loans[r.loan_id].balance
	days(7)
	ok(bank.loans.has(r.loan_id) and float(bank.loans[r.loan_id].balance) < bal, "weekly loan payment reduces balance")
	bank.credit(5000.0, "Test", "income")
	bank.pay_loan(r.loan_id, 99999.0)
	ok(not bank.loans.has(r.loan_id), "loan paid off")
	var big: Dictionary = bank.quote_loan("personal", 50000.0, 52)
	ok(not big.ok, "oversized personal loan refused")

	# --- Leasing an apartment ----------------------------------------------------------------
	var lease_pid: String = str(prop.listings({"kind": "apartment"})[0].id)
	bank.credit(8000.0, "Test", "income")
	var why: String = prop.lease_check(lease_pid)
	ok(why == "", "lease approved (%s)" % why)
	var old_home: String = prop.home_pid
	var avail: float = bank.cash() + bank.checking() + bank.savings()
	ok(prop.sign_lease(lease_pid) == "", "lease signed")
	ok(prop.home_pid == lease_pid and home.room_id == prop.get_unit(lease_pid).bed_room, "moved in: Home points at the new bedroom")
	ok(bank.bills.has("rent:" + lease_pid) and bank.bills.has("utilities:" + lease_pid) and bank.bills.has("insurance:" + lease_pid), "rent, utilities and insurance billed")
	var rent: float = prop.rent_of(lease_pid)
	ok(near(avail - (bank.cash() + bank.checking() + bank.savings()), rent * 3.0, 0.05), "paid deposit + first week")
	ok(prop.holdings.has(old_home), "old room kept until notice")
	ok(prop.give_notice(old_home) == "" and not bank.bills.has("rent:" + old_home), "notice on the old room stops its rent")
	ok(not prop.is_listed(lease_pid), "your place is off the market")

	# --- Buying a condo -----------------------------------------------------------------------
	var buy_pid: String = str(prop.listings({"kind": "condo", "for_sale": true})[0].id)
	var asking: float = prop.value_of(buy_pid)
	var offer: Dictionary = prop.make_offer(buy_pid, asking * 0.5)
	ok(offer.result == "rejected", "lowball offer rejected")
	offer = prop.make_offer(buy_pid, asking)
	ok(offer.result == "accepted", "full-price offer accepted")
	var pq: Dictionary = prop.purchase_quote(buy_pid, asking)
	bank.credit(float(pq.cash_needed_mortgage) + 1000.0, "Test", "income")
	# Mortgage needs income: put a few big paychecks in the record.
	for i in 4:
		bank.direct_deposit(asking * 0.004, "Test Employer", "", {})
	var res: String = prop.buy(buy_pid, asking, "mortgage", -1.0, false)
	ok(res == "", "condo bought with a mortgage (%s)" % res)
	if res == "":
		var h: Dictionary = prop.holdings[buy_pid]
		ok(h.tenure == "owned" and bank.loans.has(str(h.loan_id)), "ownership + mortgage recorded")
		ok(bank.bills.has("tax:" + buy_pid) and bank.bills.has("hoa:" + buy_pid), "property tax and HOA billed")
		ok(prop.equity_of(buy_pid) > 0.0, "equity is positive (%s)" % prop.equity_of(buy_pid))
		ok(prop.home_pid == lease_pid, "bought without moving in")
		ok(prop.rent_out(buy_pid, true) == "", "advertised for tenants")
		days(4)
		ok(str(prop.holdings[buy_pid].tenant.get("name", "")) != "", "a tenant signed")
		ok(prop.buy_parking_permit(buy_pid) == "" and prop.garages().size() >= 1, "deck parking permit gives a garage spot")

	# --- Houses have garages ----------------------------------------------------------------
	var hp: String = str(prop.listings({"kind": "house", "for_rent": true})[0].id)
	bank.credit(20000.0, "Test", "income")
	ok(prop.sign_lease(hp, false) == "", "house leased")
	var hg: Array = prop.garages().filter(func(g): return g.property_id == hp)
	ok(hg.size() == 1 and int(hg[0].capacity) >= 1, "house comes with a garage")

	# --- Eviction -------------------------------------------------------------------------------
	bank.transfer("checking", "cash", bank.checking())
	bank.transfer("savings", "cash", bank.savings())
	life.money.lose_cash(life.money.cash, "Test: broke")
	days(7 + prop.EVICTION_DAYS + 1)
	ok(not prop.holdings.has(hp), "evicted from the house after unpaid rent")

	# --- Safe -------------------------------------------------------------------------------------
	bank.credit(300.0, "Test", "income", "cash")
	var sp: String = prop.holdings.keys()[0]
	ok(prop.safe_deposit(sp, 200.0) and near(float(prop.holdings[sp].safe), 200.0), "cash into the safe")

	# --- Save round trip --------------------------------------------------------------------------
	var bsave: Dictionary = JSON.parse_string(JSON.stringify(bank.save_data()))
	var psave: Dictionary = JSON.parse_string(JSON.stringify(prop.save_data()))
	var cs2: int = bank.credit_score
	var hold_keys: Array = prop.holdings.keys()
	var home_pid: String = prop.home_pid
	var hist: int = bank.history.size()
	bank.reset()
	prop.holdings.clear()
	bank.load_data(bsave)
	prop.load_data(psave)
	ok(bank.credit_score == cs2 and bank.history.size() == hist and bank.has_savings, "bank state restored")
	ok(prop.holdings.keys() == hold_keys and prop.home_pid == home_pid, "holdings restored")
	ok(near(float(prop.holdings[sp].safe), 200.0), "safe restored")
	ok(typeof(prop.holdings[prop.holdings.keys()[0]].since_day) == TYPE_INT, "int fields stay ints")

	# --- UI builds ---------------------------------------------------------------------------------
	for path in ["res://economy/ui/finances_panel.gd", "res://economy/ui/properties_panel.gd", "res://economy/ui/teller_panel.gd", "res://economy/ui/atm_screen.gd", "res://economy/ui/furniture_shop.gd", "res://economy/ui/safe_panel.gd"]:
		var c: Control = load(path).new()
		root.add_child(c)
		await process_frame
		if c.has_method("refresh") and c.get("tabs"):
			for i in c.tabs.get_tab_count():
				c.tabs.current_tab = i
				await process_frame
		ok(is_instance_valid(c) and c.get_child_count() > 0, "UI builds: %s" % path.get_file())
		c.queue_free()
	var pp: Control = load("res://economy/ui/properties_panel.gd").new()
	root.add_child(pp)
	await process_frame
	pp.show_listing(str(prop.listings({"for_sale": true})[0].id))
	await process_frame
	ok(true, "listing detail builds")
	pp.queue_free()

	print("\n%d passed, %d failed" % [passes, failures])
	quit(1 if failures > 0 else 0)
