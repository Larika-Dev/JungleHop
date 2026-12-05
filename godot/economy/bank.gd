extends Node
## Bank autoload: `Bank="*res://economy/bank.gd"`.
##
## The player's finances on top of Life.money (whose `cash` is the wallet and whose `bank`
## is the checking account, so every older system keeps working):
##   * checking (Life.money.bank) + a savings account that earns interest every week
##   * a Bluebird Savings debit card with a PIN; it can be frozen, lost and replaced
##   * one unified transaction history (every Life.money change is captured, with a category)
##   * direct deposit with pay stubs (the jobs system calls direct_deposit)
##   * recurring bills on a 7-day cycle: rent, utilities, insurance, phone, loan payments...
##     each with a due day, autopay, a grace period, late fees and credit score effects
##   * a credit score (300-850) that decides loan approval and interest rates
##   * loans: personal, auto and mortgages, paid weekly from checking
##   * price tiers per business (budget / standard / upscale / luxury) and cash-only places
## See economy/INTERFACES.md.

signal changed
signal transaction_recorded(entry: Dictionary)
signal paycheck_received(stub: Dictionary)
signal bill_issued(bill: Dictionary)
signal bill_paid(bill_id: String, amount: float)
## days_late grows each day a bill stays unpaid after its due day (Property evicts on rent).
signal bill_overdue(bill_id: String, amount: float, days_late: int)
signal loan_paid_off(loan_id: String)
signal credit_score_changed(score: int)

const BANK_NAME := "Bluebird Savings"
const BANK_BUILDING := "HAM_N_001"
## Every recurring bill and loan payment runs on this cycle (a game week = 2.8 real hours).
const CYCLE_DAYS := 7
const GRACE_DAYS := 3
const LATE_FEE := 25.0
const COLLECTIONS_DAYS := 21
const SAVINGS_APY := 0.045
const ATM_FEE_OTHER := 3.0
const ATM_DAILY_LIMIT := 600.0
const CARD_REPLACEMENT_FEE := 10.0
const HISTORY_MAX := 400
const STUBS_MAX := 60

const TIERS := {
	"budget":   {"name": "Budget",   "mult": 0.8},
	"standard": {"name": "Standard", "mult": 1.0},
	"upscale":  {"name": "Upscale",  "mult": 1.3},
	"luxury":   {"name": "Luxury",   "mult": 1.7},
}
## District price bias: weights for budget, standard, upscale, luxury.
const DISTRICT_TIERS := {
	"carrburg": [5, 4, 1, 0], "toadstool": [4, 4, 2, 0], "rosemary_row": [3, 5, 2, 0],
	"hamilton_strip": [1, 5, 3, 1], "cameron_heights": [0, 3, 5, 2], "residential_north": [2, 5, 2, 1],
	"north_quad": [2, 6, 2, 0], "founders_quad": [2, 6, 2, 0], "campus_generic": [2, 6, 2, 0],
	"carillon_south": [2, 6, 2, 0], "medical": [1, 5, 3, 1],
}
const CASH_ONLY_TYPES := ["takeout", "tacos", "bar", "pizza", "deli", "records", "tattoo"]

var Money: RefCounted   # Life.money (cash / bank / ledger); a local stand-in without Life
var savings_balance: float = 0.0
var has_savings := false
## Debit card: status active | frozen | lost; pin "" until the player chooses one at the first ATM.
var card := {"status": "active", "pin": "", "last4": "4821", "daily_withdrawn": 0.0, "withdraw_day": 0}
## "card" pays by debit first, "cash" uses the wallet first.
var pay_preference := "card"
var credit_score: int = 660
var history: Array = []
var stubs: Array = []
## id -> {id, memo, category, amount, every_days, due_day, autopay, overdue, days_late, collections}
var bills: Dictionary = {}
## id -> {id, kind, memo, principal, balance, apr, weekly, next_day, missed, collateral}
var loans: Dictionary = {}
var _loan_seq := 0
var _quiet := 0          # >0 while Bank itself changes Life.money (it records its own entries)
var _tier_cache: Dictionary = {}
var _last_category := ""


func _ready() -> void:
	var life := get_node_or_null("/root/Life")
	if life and life.get("money"):
		Money = life.money
	else:
		Money = preload("res://life/core/life_money.gd").new()
	Money.money_changed.connect(_on_money_changed)
	GameClock.day_passed.connect(_on_day)
	GameState.register_saveable("bank", self)
	GameState.game_started.connect(_on_game_started)
	_register_life_hooks.call_deferred()


var _loaded := false


func _on_game_started() -> void:
	if _loaded:
		_loaded = false
		return
	reset()
	# Everyone has a phone plan.
	add_recurring("phone_plan", 12.0, CYCLE_DAYS, "Phone plan (Piedmont Wireless)", "utilities")


## Fresh finances for a new life: $1,000 cash (Life seeds it), an empty checking account with an
## active debit card (no PIN yet), no savings, credit score 660.
func reset() -> void:
	savings_balance = 0.0
	has_savings = false
	card = {"status": "active", "pin": "", "last4": "%04d" % (1000 + randi() % 9000), "daily_withdrawn": 0.0, "withdraw_day": 0}
	pay_preference = "card"
	credit_score = 660
	history.clear()
	stubs.clear()
	bills.clear()
	loans.clear()
	_loan_seq = 0
	changed.emit()


# --- Balances ---------------------------------------------------------------------

func savings() -> float:
	return savings_balance


func cash() -> float:
	return Money.cash


func checking() -> float:
	return Money.bank


func debt_total() -> float:
	var t: float = Money.debt
	for id in loans:
		t += float(loans[id].balance)
	for id in bills:
		t += float(bills[id].overdue)
	return snappedf(t, 0.01)


## Cash + checking + savings + property equity - debts.
func net_worth() -> float:
	var nw := cash() + checking() + savings_balance
	var prop := get_node_or_null("/root/Property")
	if prop and prop.has_method("equity_total"):
		nw += prop.equity_total()
	var veh := get_node_or_null("/root/Vehicles")
	if veh and veh.has_method("owned"):
		for v in veh.owned():
			if v is Dictionary:
				nw += float(v.get("value", 0.0))
	return snappedf(nw - debt_total(), 0.01)


func card_usable() -> bool:
	return card.status == "active"


static func fmt(amount: float) -> String:
	var s := "%.2f" % absf(amount)
	var whole := s.split(".")[0]
	var out := ""
	while whole.length() > 3:
		out = "," + whole.right(3) + out
		whole = whole.left(whole.length() - 3)
	return ("-" if amount < -0.004 else "") + "$" + whole + out + "." + s.split(".")[1]


# --- History ------------------------------------------------------------------------

func _now() -> Array:
	return [GameClock.day, int(fmod(GameClock.total_minutes, 1440.0))]


func _record(amount: float, memo: String, category: String, method: String, account: String) -> Dictionary:
	var t := _now()
	var e := {"day": t[0], "minute": t[1], "amount": snappedf(amount, 0.01), "memo": memo,
		"category": category, "method": method, "account": account,
		"cash": snappedf(cash(), 0.01), "checking": snappedf(checking(), 0.01), "savings": snappedf(savings_balance, 0.01)}
	history.append(e)
	if history.size() > HISTORY_MAX:
		history.pop_front()
	transaction_recorded.emit(e)
	changed.emit()
	return e


## Life.money changed by someone else (jobs, crime, education, Life actions): record it too.
func _on_money_changed(_cash: float, _bank: float, delta: float, reason: String) -> void:
	if _quiet > 0 or absf(delta) < 0.005:
		if _quiet == 0:
			changed.emit()
		return
	var cat := _last_category if _last_category != "" else _guess_category(reason, delta)
	_last_category = ""
	_record(delta, reason, cat, "wallet", "cash/checking")


static func _guess_category(reason: String, delta: float) -> String:
	var r := reason.to_lower()
	if delta > 0.0:
		if "shift" in r or "pay" in r or "wage" in r or "tips" in r:
			return "income"
		if "stolen" in r:
			return "crime"
		return "income"
	for pair in [["rent", "housing"], ["fine", "fines"], ["bail", "fines"], ["tuition", "education"],
			["course", "education"], ["book", "shopping"], ["coffee", "food"], ["meal", "food"], ["buy", "shopping"]]:
		if pair[0] in r:
			return pair[1]
	return "other"


## Newest first.
func transactions(limit: int = 50, category: String = "") -> Array:
	var out: Array = []
	for i in range(history.size() - 1, -1, -1):
		if category == "" or history[i].category == category:
			out.append(history[i])
			if out.size() >= limit:
				break
	return out


## {category: total spent} over the last `days` days (positive numbers).
func spending_by_category(days: int = CYCLE_DAYS) -> Dictionary:
	var since := GameClock.day - days
	var out := {}
	for e in history:
		if int(e.day) > since and float(e.amount) < 0.0 and e.category != "transfer":
			out[e.category] = snappedf(float(out.get(e.category, 0.0)) - float(e.amount), 0.01)
	return out


func income_last(days: int = CYCLE_DAYS) -> float:
	var since := GameClock.day - days
	var t := 0.0
	for e in history:
		if int(e.day) > since and float(e.amount) > 0.0 and e.category != "transfer":
			t += float(e.amount)
	return snappedf(t, 0.01)


# --- Paying and getting paid --------------------------------------------------------

func can_afford(amount: float, method: String = "auto") -> bool:
	match method:
		"cash": return cash() + 0.0001 >= amount
		"debit": return card_usable() and checking() + 0.0001 >= amount
		"checking": return checking() + 0.0001 >= amount
	return cash() + (checking() if card_usable() else 0.0) + 0.0001 >= amount


## Which way a purchase would be paid: "debit", "cash" or "" (can't pay).
func choose_method(amount: float, method: String = "auto", cash_only: bool = false) -> String:
	if method == "card":
		method = "debit"
	if cash_only or method == "cash":
		return "cash" if can_afford(amount, "cash") else ""
	if method == "debit" or method == "checking":
		return method if can_afford(amount, method) else ""
	var card_ok := can_afford(amount, "debit")
	var cash_ok := can_afford(amount, "cash")
	if pay_preference == "cash":
		return "cash" if cash_ok else ("debit" if card_ok else "")
	return "debit" if card_ok else ("cash" if cash_ok else "")


## Pay for something. method: auto | cash | debit | checking (checking = bank draft, no card needed).
## Returns false and charges nothing when it can't be paid that way.
func charge(amount: float, memo: String, category: String = "other", method: String = "auto", cash_only: bool = false) -> bool:
	amount = snappedf(amount, 0.01)
	if amount <= 0.0:
		return true
	var m := choose_method(amount, method, cash_only)
	if m == "":
		return false
	_quiet += 1
	if m == "cash":
		Money.cash = snappedf(Money.cash - amount, 0.01)
	else:
		Money.bank = snappedf(Money.bank - amount, 0.01)
	Money._log(-amount, memo)
	_quiet -= 1
	_record(-amount, memo, category, m, "cash" if m == "cash" else "checking")
	return true


## Money in: to "checking" (default) or "cash".
func credit(amount: float, memo: String, category: String = "income", to: String = "checking") -> void:
	amount = snappedf(amount, 0.01)
	if amount <= 0.0:
		return
	_quiet += 1
	Money.add(amount, memo, to != "cash")
	_quiet -= 1
	_record(amount, memo, category, "deposit" if to != "cash" else "cash", to)


## Payday. stub keys (all optional): job_id, employer, period_start_day, period_end_day, hours,
## gross, tax, net. The net amount goes to checking and the stub is kept for the Paystubs tab.
func direct_deposit(amount: float, payer: String, memo: String = "", stub: Dictionary = {}) -> void:
	var s := stub.duplicate()
	s["employer"] = str(s.get("employer", payer))
	s["net"] = float(s.get("net", amount))
	s["gross"] = float(s.get("gross", amount))
	s["tax"] = float(s.get("tax", float(s.gross) - float(s.net)))
	s["day"] = GameClock.day
	stubs.append(s)
	if stubs.size() > STUBS_MAX:
		stubs.pop_front()
	credit(amount, memo if memo != "" else "Direct deposit: %s" % payer, "income")
	paycheck_received.emit(s)
	alert("Direct deposit", "%s from %s" % [fmt(amount), payer])


## Toast, and a Bank notification on the phone when the phone exists.
func alert(title: String, body: String, seconds: float = 5.0) -> void:
	UI.notify("%s: %s" % [title, body], seconds)
	var phone := get_node_or_null("/root/Phone")
	if phone and phone.has_method("notify"):
		phone.notify("bank", title, body)


# --- Accounts -----------------------------------------------------------------------

func open_savings() -> bool:
	if has_savings:
		return false
	has_savings = true
	_record(0.0, "Opened a %s savings account" % BANK_NAME, "transfer", "teller", "savings")
	return true


## Move money between "cash", "checking" and "savings". At an ATM or teller only (callers check).
func transfer(from: String, to: String, amount: float) -> bool:
	amount = snappedf(amount, 0.01)
	if amount <= 0.0 or from == to:
		return false
	if (from == "savings" or to == "savings") and not has_savings:
		return false
	var have: float = {"cash": cash(), "checking": checking(), "savings": savings_balance}.get(from, 0.0)
	if have + 0.0001 < amount:
		return false
	_quiet += 1
	match from:
		"cash": Money.cash = snappedf(Money.cash - amount, 0.01)
		"checking": Money.bank = snappedf(Money.bank - amount, 0.01)
		"savings": savings_balance = snappedf(savings_balance - amount, 0.01)
	match to:
		"cash": Money.cash = snappedf(Money.cash + amount, 0.01)
		"checking": Money.bank = snappedf(Money.bank + amount, 0.01)
		"savings": savings_balance = snappedf(savings_balance + amount, 0.01)
	Money.money_changed.emit(Money.cash, Money.bank, 0.0, "Transfer")
	_quiet -= 1
	var label := {"cash": "cash", "checking": "checking", "savings": "savings"}
	_record(0.0, "Transfer %s from %s to %s" % [fmt(amount), label[from], label[to]], "transfer", "transfer", from + ">" + to)
	return true


## ATM withdrawal from checking with the daily limit and the out-of-network fee.
## Returns "" on success or a reason.
func atm_withdraw(amount: float, in_network: bool) -> String:
	if not card_usable():
		return "Card %s" % card.status
	if int(card.withdraw_day) != GameClock.day:
		card.withdraw_day = GameClock.day
		card.daily_withdrawn = 0.0
	if float(card.daily_withdrawn) + amount > ATM_DAILY_LIMIT + 0.001:
		return "Daily ATM limit is %s (%s left today)" % [fmt(ATM_DAILY_LIMIT), fmt(ATM_DAILY_LIMIT - float(card.daily_withdrawn))]
	var fee := 0.0 if in_network else ATM_FEE_OTHER
	if checking() + 0.0001 < amount + fee:
		return "Insufficient funds"
	transfer("checking", "cash", amount)
	if fee > 0.0:
		charge(fee, "ATM fee (out of network)", "fees", "checking")
	card.daily_withdrawn = float(card.daily_withdrawn) + amount
	return ""


func set_pin(pin: String) -> bool:
	if pin.length() != 4 or not pin.is_valid_int():
		return false
	card.pin = pin
	return true


func check_pin(pin: String) -> bool:
	return card.pin != "" and pin == card.pin


func freeze_card(frozen: bool) -> void:
	if card.status == "lost":
		return
	card.status = "frozen" if frozen else "active"
	changed.emit()


## The wallet was stolen or the card lost (crime systems can call this).
func report_card_lost() -> void:
	card.status = "lost"
	changed.emit()


func replace_card() -> bool:
	if not charge(CARD_REPLACEMENT_FEE, "Replacement debit card", "fees", "checking"):
		if not charge(CARD_REPLACEMENT_FEE, "Replacement debit card", "fees", "cash"):
			return false
	card.status = "active"
	card.last4 = "%04d" % (1000 + randi() % 9000)
	card.pin = ""
	return true


# --- Credit score -------------------------------------------------------------------

func change_credit(delta: int, _why: String = "") -> void:
	var old := credit_score
	credit_score = clampi(credit_score + delta, 300, 850)
	if credit_score != old:
		credit_score_changed.emit(credit_score)
		changed.emit()


func credit_band() -> String:
	if credit_score >= 780: return "Excellent"
	if credit_score >= 720: return "Very good"
	if credit_score >= 660: return "Good"
	if credit_score >= 600: return "Fair"
	return "Poor"


## Annual rate for a loan kind at the current score.
func apr_for(kind: String) -> float:
	var base: float = {"mortgage": 0.062, "auto": 0.068, "personal": 0.115}.get(kind, 0.12)
	var adj := (700 - credit_score) * 0.0002   # 0.2 points per 10 score points
	return snappedf(clampf(base + adj, base - 0.015, base + 0.12), 0.0001)


# --- Bills --------------------------------------------------------------------------

## A recurring charge. The first one is due `first_due_in` days from today (default: one cycle).
func add_recurring(id: String, amount: float, every_days: int = CYCLE_DAYS, memo: String = "",
		category: String = "other", autopay: bool = true, first_due_in: int = -1) -> void:
	var old: Dictionary = bills.get(id, {})
	bills[id] = {
		"id": id, "memo": memo if memo != "" else id, "category": category,
		"amount": snappedf(amount, 0.01), "every_days": maxi(every_days, 1),
		"due_day": int(old.get("due_day", GameClock.day + (first_due_in if first_due_in >= 0 else maxi(every_days, 1)))),
		"autopay": bool(old.get("autopay", autopay)), "overdue": float(old.get("overdue", 0.0)),
		"days_late": int(old.get("days_late", 0)), "collections": bool(old.get("collections", false)),
	}
	bill_issued.emit(bills[id])
	changed.emit()


## Stops future charges. Anything overdue stays owed as debt.
func remove_recurring(id: String) -> void:
	if not bills.has(id):
		return
	var od := float(bills[id].overdue)
	if od > 0.0:
		Money.debt = snappedf(Money.debt + od, 0.01)
	bills.erase(id)
	changed.emit()


func set_autopay(id: String, on: bool) -> void:
	if bills.has(id):
		bills[id].autopay = on
		changed.emit()


## Sorted by due day: [{id, memo, category, amount, due_day, autopay, overdue, days_late}].
func bills_due() -> Array:
	var out: Array = []
	for id in bills:
		out.append(bills[id].duplicate())
	out.sort_custom(func(a, b): return int(a.due_day) < int(b.due_day))
	return out


func weekly_bills_total() -> float:
	var t := 0.0
	for id in bills:
		t += float(bills[id].amount) * CYCLE_DAYS / float(bills[id].every_days)
	for id in loans:
		t += float(loans[id].weekly)
	return snappedf(t, 0.01)


## Pay what is overdue on a bill, or the next statement early. From checking, else cash.
func pay_bill(id: String) -> bool:
	if not bills.has(id):
		return false
	var b: Dictionary = bills[id]
	var amt := float(b.overdue) if float(b.overdue) > 0.0 else float(b.amount)
	var how := "checking" if can_afford(amt, "checking") else "cash"
	if not charge(amt, "Bill: %s" % b.memo, b.category, how):
		return false
	if float(b.overdue) > 0.0:
		b.overdue = 0.0
		b.days_late = 0
		b.collections = false
	else:
		b.due_day = int(b.due_day) + int(b.every_days)
	bill_paid.emit(id, amt)
	return true


func _on_day(day: int) -> void:
	_process_bills(day)
	_process_loans(day)
	if day % CYCLE_DAYS == 1 and savings_balance > 0.0:
		var interest := snappedf(savings_balance * SAVINGS_APY * CYCLE_DAYS / 365.0, 0.01)
		if interest > 0.0:
			savings_balance += interest
			_record(interest, "Savings interest", "income", "interest", "savings")


func _process_bills(day: int) -> void:
	for id in bills.keys():
		if not bills.has(id):
			continue
		var b: Dictionary = bills[id]
		if day >= int(b.due_day):
			b.due_day = int(b.due_day) + int(b.every_days)
			var paid := false
			if b.autopay and float(b.overdue) <= 0.0:
				paid = charge(float(b.amount), "Autopay: %s" % b.memo, b.category, "checking")
				if not paid:
					paid = charge(float(b.amount), "Autopay: %s" % b.memo, b.category, "cash")
			if paid:
				bill_paid.emit(id, float(b.amount))
				if randi() % 3 == 0:
					change_credit(1, "on-time payment")
			else:
				b.overdue = snappedf(float(b.overdue) + float(b.amount), 0.01)
				if b.autopay:
					alert("Autopay failed", "%s: not enough money. Pay it at the bank or in Finances (F)." % b.memo, 6.0)
				else:
					alert("Bill due", "%s: %s" % [b.memo, fmt(float(b.amount))])
		if float(b.overdue) > 0.0:
			b.days_late = int(b.days_late) + 1
			if int(b.days_late) == GRACE_DAYS + 1:
				b.overdue = snappedf(float(b.overdue) + LATE_FEE, 0.01)
				change_credit(-18, "late payment")
				alert("Late fee", "%s (%s). Your credit score dropped." % [b.memo, fmt(LATE_FEE)], 6.0)
			if int(b.days_late) == COLLECTIONS_DAYS and not b.collections:
				b.collections = true
				change_credit(-45, "collections")
				alert("Collections", "%s went to collections." % b.memo, 6.0)
			bill_overdue.emit(id, float(b.overdue), int(b.days_late))
	changed.emit()


# --- Loans --------------------------------------------------------------------------

static func weekly_payment(principal: float, apr: float, weeks: int) -> float:
	var r := apr / 52.0
	if r <= 0.0:
		return snappedf(principal / maxf(weeks, 1), 0.01)
	return snappedf(principal * r / (1.0 - pow(1.0 + r, -weeks)), 0.01)


## Underwriting: {ok, apr, weekly, reason}. Looks at credit score, income over the last 4 weeks
## and existing payments (debt-to-income under 45%).
func quote_loan(kind: String, amount: float, weeks: int) -> Dictionary:
	var min_score: int = {"mortgage": 600, "auto": 560, "personal": 580}.get(kind, 600)
	var apr := apr_for(kind)
	var weekly := weekly_payment(amount, apr, weeks)
	var income := income_last(CYCLE_DAYS * 4) / 4.0
	var existing := 0.0
	for id in loans:
		existing += float(loans[id].weekly)
	var r := {"ok": true, "apr": apr, "weekly": weekly, "weeks": weeks, "amount": amount, "kind": kind, "reason": ""}
	if credit_score < min_score:
		r.ok = false
		r.reason = "Credit score %d is below %d" % [credit_score, min_score]
	elif kind == "personal" and amount > 15000.0:
		r.ok = false
		r.reason = "Personal loans go up to $15,000"
	elif income <= 0.0:
		r.ok = false
		r.reason = "No income on record in the last 4 weeks"
	elif (existing + weekly) > income * 0.45:
		r.ok = false
		r.reason = "Payments would be over 45% of your weekly income (%s)" % fmt(income)
	return r


## Takes the loan: money goes to checking unless `disburse` is false (a mortgage pays the seller).
## Returns the quote plus loan_id when approved.
func request_loan(amount: float, weeks: int, memo: String, kind: String = "personal", collateral: String = "", disburse: bool = true) -> Dictionary:
	var q := quote_loan(kind, amount, weeks)
	if not q.ok:
		return q
	_loan_seq += 1
	var id := "%s_%d" % [kind, _loan_seq]
	loans[id] = {"id": id, "kind": kind, "memo": memo, "principal": snappedf(amount, 0.01), "balance": snappedf(amount, 0.01),
		"apr": q.apr, "weekly": q.weekly, "next_day": GameClock.day + CYCLE_DAYS, "missed": 0, "collateral": collateral, "weeks": weeks}
	if disburse:
		credit(amount, "Loan: %s" % memo, "loan")
	else:
		_record(0.0, "Loan opened: %s (%s)" % [memo, fmt(amount)], "loan", "loan", "loan")
	change_credit(-5, "new credit")
	q["loan_id"] = id
	return q


## Extra payment toward a loan (from checking). Returns what was paid.
func pay_loan(id: String, amount: float) -> float:
	if not loans.has(id):
		return 0.0
	var l: Dictionary = loans[id]
	var pay := minf(amount, float(l.balance))
	if pay <= 0.0 or not charge(pay, "Loan payment: %s" % l.memo, "loan", "checking"):
		return 0.0
	l.balance = snappedf(float(l.balance) - pay, 0.01)
	if float(l.balance) <= 0.005:
		_close_loan(id)
	return pay


func _close_loan(id: String) -> void:
	var l: Dictionary = loans[id]
	loans.erase(id)
	change_credit(12, "loan paid off")
	alert("Loan paid off", str(l.memo))
	loan_paid_off.emit(id)


func _process_loans(day: int) -> void:
	for id in loans.keys():
		var l: Dictionary = loans[id]
		if day < int(l.next_day):
			continue
		l.next_day = int(l.next_day) + CYCLE_DAYS
		var interest := snappedf(float(l.balance) * float(l.apr) / 52.0, 0.01)
		var due := minf(float(l.weekly), float(l.balance) + interest)
		if charge(due, "Loan payment: %s" % l.memo, "loan", "checking") or charge(due, "Loan payment: %s" % l.memo, "loan", "cash"):
			l.balance = snappedf(float(l.balance) + interest - due, 0.01)
			l.missed = 0
			if float(l.balance) <= 0.005:
				_close_loan(id)
		else:
			l.balance = snappedf(float(l.balance) + interest + LATE_FEE, 0.01)
			l.missed = int(l.missed) + 1
			change_credit(-25, "missed loan payment")
			alert("Missed loan payment", "%s. Late fee %s." % [l.memo, fmt(LATE_FEE)], 6.0)
			bill_overdue.emit(id, due, int(l.missed) * CYCLE_DAYS)


func loan_list() -> Array:
	var out: Array = []
	for id in loans:
		out.append(loans[id].duplicate())
	return out


# --- Prices -------------------------------------------------------------------------

## Price tier of a business building: {tier, name, mult, cash_only}.
func price_tier(building_id: String) -> Dictionary:
	if building_id == "":
		return {"tier": "standard", "name": "Standard", "mult": 1.0, "cash_only": false}
	if _tier_cache.has(building_id):
		return _tier_cache[building_id]
	var b: Dictionary = CityData.building(building_id)
	var biz: Variant = b.get("business")
	var btype := str(biz.get("type", "")) if biz is Dictionary else ""
	var bname := str(biz.get("name", "")) if biz is Dictionary else str(b.get("name", ""))
	var weights: Array = DISTRICT_TIERS.get(str(b.get("district", "")), [2, 5, 2, 1])
	var h := absi(hash(building_id + bname))
	var total := 0
	for w in weights:
		total += int(w)
	var roll := h % maxi(total, 1)
	var keys := ["budget", "standard", "upscale", "luxury"]
	var tier := "standard"
	for i in 4:
		roll -= int(weights[i])
		if roll < 0:
			tier = keys[i]
			break
	var lower := bname.to_lower()
	for w in ["late night", "dollar", "cheap", "express", "hut"]:
		if w in lower:
			tier = "budget"
	for w in ["boutique", "bistro", "atelier", "fine", "reserve"]:
		if w in lower:
			tier = "upscale" if tier != "luxury" else tier
	var r := {"tier": tier, "name": TIERS[tier].name, "mult": float(TIERS[tier].mult),
		"cash_only": btype in CASH_ONLY_TYPES and (h / 7) % 4 == 0, "type": btype, "business": bname}
	_tier_cache[building_id] = r
	return r


## Price of something that costs `base` at a standard place, at this building.
func price_at(base: float, building_id: String) -> float:
	if base <= 0.0:
		return base
	var m: float = float(price_tier(building_id).mult)
	return maxf(1.0, round(base * m * 4.0) / 4.0) if base >= 1.0 else base


# --- Life integration ---------------------------------------------------------------

## Life's place actions (buy a coffee, a meal, clothes...) get the tier price and are paid by
## card or cash through charge(). See Life.price_of / Life.pay.
func _register_life_hooks() -> void:
	var life := get_node_or_null("/root/Life")
	if life == null:
		return
	# Money moved by Life's built-in bank actions still gets a category.
	if life.get("actions") and life.actions.has_signal("action_started"):
		life.actions.action_started.connect(func(id, _t):
			var def: Dictionary = life.actions.defs.get(id, {})
			_last_category = str(def.get("category", "")))


func life_price(def: Dictionary, place: Dictionary) -> float:
	var base := float(def.get("cost", 0))
	if base <= 0.0 or str(def.get("target", "")) != "place":
		return base
	return price_at(base, str(place.get("building_id", "")))


func life_pay(amount: float, memo: String, category: String, place: Dictionary) -> bool:
	var bid := str(place.get("building_id", ""))
	var tier: Dictionary = price_tier(bid) if bid != "" else {}
	var cat: String = {"food": "food", "shopping": "shopping", "rest": "housing", "school": "education",
		"looks": "personal care", "fun": "entertainment"}.get(category, category if category != "" else "other")
	var biz := str(tier.get("business", ""))
	return charge(amount, memo + (" at " + biz if biz != "" else ""), cat, "auto", bool(tier.get("cash_only", false)))


# --- UI entry points ----------------------------------------------------------------

func make_finances_panel() -> Control:
	return load("res://economy/ui/finances_panel.gd").new()


func open_finances() -> void:
	if UI.is_panel_open():
		return
	var p := make_finances_panel()
	UI.open_panel(p)
	p.reset_size()
	UI.center(p)


# --- Save ---------------------------------------------------------------------------

func save_data() -> Dictionary:
	return {"savings": savings_balance, "has_savings": has_savings, "card": card.duplicate(), "pay_preference": pay_preference,
		"credit_score": credit_score, "history": history.duplicate(true), "stubs": stubs.duplicate(true),
		"bills": bills.duplicate(true), "loans": loans.duplicate(true), "loan_seq": _loan_seq}


func load_data(d: Dictionary) -> void:
	_loaded = true
	savings_balance = float(d.get("savings", 0.0))
	has_savings = bool(d.get("has_savings", false))
	card = {"status": "active", "pin": "", "last4": "4821", "daily_withdrawn": 0.0, "withdraw_day": 0}
	card.merge(d.get("card", {}), true)
	card.withdraw_day = int(card.withdraw_day)
	card.pin = str(card.pin)
	pay_preference = str(d.get("pay_preference", "card"))
	credit_score = int(d.get("credit_score", 660))
	history = d.get("history", []).duplicate(true)
	stubs = d.get("stubs", []).duplicate(true)
	bills = d.get("bills", {}).duplicate(true)
	for id in bills:
		for k in ["every_days", "due_day", "days_late"]:
			bills[id][k] = int(bills[id].get(k, 0))
	loans = d.get("loans", {}).duplicate(true)
	for id in loans:
		for k in ["next_day", "missed", "weeks"]:
			loans[id][k] = int(loans[id].get(k, 0))
	_loan_seq = int(d.get("loan_seq", loans.size()))
	_tier_cache.clear()
	changed.emit()
