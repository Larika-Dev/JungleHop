extends RefCounted
## Payroll: wages build up while you work and are paid by direct deposit on
## payday, with a pay stub. Hourly jobs pay every Friday morning; salaried
## jobs every other Friday. Commission is added to the next check. Tips are
## the one thing paid in cash on the spot (JobSystem handles those).
##
## Deposits go to Bank.direct_deposit(net, payer, memo, stub) when the Bank
## autoload exists, else into Life.money's bank balance, else JobSystem's
## fallback wallet.

const PAYDAY_WEEKDAY := 4      # Friday (day 0 is a Monday)
const PAYDAY_HOUR := 9
const FICA := 0.0765
const STATE_TAX := 0.0425
const STANDARD_DEDUCTION := 14600.0
const BRACKETS := [[11600.0, 0.10], [47150.0, 0.12], [100525.0, 0.22], [191950.0, 0.24], [243725.0, 0.32], [609350.0, 0.35], [INF, 0.37]]
const STUBS_MAX := 104

var js: Node
## job_id -> {gross, hours, commission, start_day, employer, title, pay_type}
var pending: Dictionary = {}
var stubs: Array = []
var last_payday := -1


func _init(job_system: Node) -> void:
	js = job_system


func pay_type(job_id: String) -> String:
	return String(js.jobs.get(job_id, {}).get("pay_type", "hourly"))


func _entry(job_id: String) -> Dictionary:
	if not pending.has(job_id):
		var j: Dictionary = js.jobs.get(job_id, {})
		pending[job_id] = {"gross": 0.0, "hours": 0.0, "commission": 0.0, "start_day": js.day_index(),
			"employer": String(j.get("place", job_id)), "title": js.title_of(job_id), "pay_type": pay_type(job_id)}
	return pending[job_id]


## Wages for `minutes` worked at the current rate (called every game minute on shift).
func accrue(job_id: String, minutes: float) -> float:
	var amt: float = js.wage_of(job_id) * minutes / 60.0
	var e := _entry(job_id)
	e.gross = float(e.gross) + amt
	e.hours = float(e.hours) + minutes / 60.0
	e.title = js.title_of(job_id) if js.is_employed(job_id) else e.title
	return amt


func add_commission(job_id: String, amount: float, memo := "") -> void:
	var e := _entry(job_id)
	e.commission = float(e.commission) + amount
	e.gross = float(e.gross) + amount


func add_bonus(job_id: String, amount: float) -> void:
	var e := _entry(job_id)
	e.gross = float(e.gross) + amount


func pending_for(job_id: String) -> float:
	return snappedf(float(pending.get(job_id, {}).get("gross", 0.0)), 0.01)


func total_pending() -> float:
	var t := 0.0
	for id in pending:
		t += float(pending[id].gross)
	return snappedf(t, 0.01)


## Days until the next payday for this job (0 = today, before 9 AM).
func next_payday(job_id: String) -> int:
	for i in 15:
		var d: int = js.day_index() + i
		if i == 0 and js.hour_f() >= PAYDAY_HOUR:
			continue
		if _is_payday(job_id, d):
			return d
	return js.day_index() + 7


func _is_payday(job_id: String, day: int) -> bool:
	if day % 7 != PAYDAY_WEEKDAY:
		return false
	if pay_type(job_id) == "salary":
		return (day / 7) % 2 == 1
	return true


## Withholding for one check: FICA, state and federal (annualised brackets).
func withholding(gross: float, periods_per_year: int) -> Dictionary:
	var annual := gross * periods_per_year
	var taxable := maxf(0.0, annual - STANDARD_DEDUCTION)
	var fed := 0.0
	var low := 0.0
	for b in BRACKETS:
		var top: float = b[0]
		if taxable > low:
			fed += (minf(taxable, top) - low) * float(b[1])
		low = top
	var federal := snappedf(fed / periods_per_year, 0.01)
	var fica := snappedf(gross * FICA, 0.01)
	var state := snappedf(maxf(0.0, annual - 12750.0) * STATE_TAX / periods_per_year, 0.01)
	return {"federal": federal, "fica": fica, "state": state, "total": snappedf(federal + fica + state, 0.01)}


## Called every game minute by JobSystem; pays out on payday morning.
func tick() -> void:
	var day: int = js.day_index()
	if js.hour_f() < PAYDAY_HOUR or last_payday == day:
		return
	if day % 7 != PAYDAY_WEEKDAY:
		return
	last_payday = day
	for job_id in pending.keys():
		if _is_payday(job_id, day) or not js.is_employed(job_id):
			pay(job_id)


## Issue the check for one job now. Returns the stub ({} if nothing owed).
func pay(job_id: String) -> Dictionary:
	if not pending.has(job_id):
		return {}
	var e: Dictionary = pending[job_id]
	var gross := snappedf(float(e.gross), 0.01)
	if gross < 0.01:
		pending.erase(job_id)
		return {}
	var periods := 26 if String(e.pay_type) == "salary" else 52
	var tax := withholding(gross, periods)
	var net := snappedf(gross - float(tax.total), 0.01)
	var stub := {
		"job_id": job_id, "employer": e.employer, "company": e.employer, "title": e.title, "period_start_day": int(e.start_day),
		"period_end_day": js.day_index(), "pay_day": js.day_index(), "hours": snappedf(float(e.hours), 0.01),
		"gross": gross, "commission": snappedf(float(e.commission), 0.01), "tax": tax.total, "federal": tax.federal,
		"fica": tax.fica, "state": tax.state, "net": net, "pay_type": e.pay_type,
	}
	pending.erase(job_id)
	_deposit(net, String(e.employer), "Direct deposit: %s payroll" % e.employer, stub)
	stubs.append(stub)
	if stubs.size() > STUBS_MAX:
		stubs.pop_front()
	return stub


func _deposit(net: float, payer: String, memo: String, stub: Dictionary) -> void:
	var bank: Node = js._svc("Bank")
	if bank and bank.has_method("direct_deposit"):
		bank.direct_deposit(net, payer, memo, stub)
		return
	var life: Node = js._life()
	if life and life.get("money") != null and life.money.has_method("add"):
		life.money.add(net, memo, true)
		return
	js.fallback_cash += net


func to_save() -> Dictionary:
	return {"pending": pending.duplicate(true), "stubs": stubs.duplicate(true), "last_payday": last_payday}


func from_save(d: Dictionary) -> void:
	pending = d.get("pending", {}).duplicate(true)
	stubs = d.get("stubs", []).duplicate(true)
	last_payday = int(d.get("last_payday", -1))
