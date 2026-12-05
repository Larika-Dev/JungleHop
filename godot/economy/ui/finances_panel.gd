extends PanelContainer
## Finances (B): overview, transactions, bills, loans, pay stubs, card. Also embeddable
## (Bank.make_finances_panel()) in the phone or the pause menu.

const K := preload("res://economy/ui/ui_kit.gd")
const CAT_COLORS := {"housing": Color("#80B4D9"), "food": Color("#E6C36A"), "utilities": Color("#9BD08A"),
	"insurance": Color("#B39DDB"), "shopping": Color("#F48FB1"), "loan": Color("#E08A7A"), "fees": Color("#FF7043"),
	"vehicle_purchase": Color("#4DB6AC"), "fuel": Color("#A1887F"), "entertainment": Color("#FFB74D")}

var bank: Node
var tabs: TabContainer
var _tx_filter := ""


func _ready() -> void:
	bank = get_node("/root/Bank")
	custom_minimum_size = Vector2(860, 620)
	var outer := K.vbox(self, 10)
	var top := K.hbox(outer)
	var t := K.header(top, "Finances  ·  %s" % bank.BANK_NAME)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	K.button(top, "Close (Esc)", func(): K.close_owner(self))
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(tabs)
	for n in ["Overview", "Transactions", "Bills", "Loans", "Pay stubs", "Card"]:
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
	bank.changed.connect(_on_changed)
	refresh()


var _dirty := false


func _on_changed() -> void:
	if not _dirty:
		_dirty = true
		(func():
			_dirty = false
			if is_inside_tree():
				refresh()).call_deferred()


func _page(i: int) -> VBoxContainer:
	return tabs.get_child(i).get_child(0)


func refresh() -> void:
	var i := tabs.current_tab
	var v := _page(i)
	K.clear(v)
	match i:
		0: _overview(v)
		1: _transactions(v)
		2: _bills(v)
		3: _loans(v)
		4: _stubs(v)
		5: _card(v)


func _overview(v: VBoxContainer) -> void:
	var row := K.hbox(v, 14)
	for pair in [["Cash", bank.cash()], ["Checking", bank.checking()], ["Savings", bank.savings() if bank.has_savings else -1.0], ["Debt", bank.debt_total()]]:
		var c := K.card(row)
		c.custom_minimum_size.x = 190
		K.label(c, pair[0], 15, K.MUTED)
		K.label(c, "—" if pair[1] < 0.0 else bank.fmt(pair[1]), 26, K.RED if pair[0] == "Debt" and pair[1] > 0.0 else K.GREEN)
	var c2 := K.card(v)
	K.kv(c2, "Net worth (incl. home equity)", bank.fmt(bank.net_worth()), K.GOLD)
	K.kv(c2, "Credit score", "%d  (%s)" % [bank.credit_score, bank.credit_band()])
	var income: float = bank.income_last(7)
	var spent: Dictionary = bank.spending_by_category(7)
	var total_spent := 0.0
	for k in spent:
		total_spent += float(spent[k])
	K.kv(c2, "Money in, last 7 days", bank.fmt(income), K.GREEN)
	K.kv(c2, "Money out, last 7 days", bank.fmt(total_spent), K.RED)
	K.kv(c2, "Bills and loan payments per week", bank.fmt(bank.weekly_bills_total()))
	var prop := get_node_or_null("/root/Property")
	if prop and prop.home_pid != "":
		K.kv(c2, "Home", str(prop.get_unit(prop.home_pid).get("name", "")))
	K.header(v, "Spending by category (7 days)")
	if spent.is_empty():
		K.label(v, "Nothing spent yet this week.", 0, K.MUTED)
	var keys := spent.keys()
	keys.sort_custom(func(a, b): return float(spent[a]) > float(spent[b]))
	for k in keys:
		var h := K.hbox(v)
		var l := K.label(h, str(k).capitalize().replace("_", " "))
		l.custom_minimum_size.x = 200
		K.bar(h, float(spent[k]) / maxf(total_spent, 1.0), CAT_COLORS.get(k, Color("#90A4AE")), 360)
		K.label(h, bank.fmt(float(spent[k])))
	var nxt: Array = bank.bills_due()
	if not nxt.is_empty():
		K.header(v, "Coming up")
		for b in nxt.slice(0, 4):
			K.kv(v, "%s  ·  %s" % [b.memo, K.day_label(int(b.due_day))], bank.fmt(float(b.amount)) + ("  OVERDUE" if float(b.overdue) > 0.0 else ""),
				K.RED if float(b.overdue) > 0.0 else Color(0, 0, 0, 0))


func _transactions(v: VBoxContainer) -> void:
	var h := K.hbox(v)
	K.label(h, "Show:")
	var opt := OptionButton.new()
	var cats := ["", "income", "housing", "food", "shopping", "utilities", "insurance", "loan", "fees", "transfer", "fines", "education", "fuel", "vehicle_repair", "vehicle_insurance", "vehicle_purchase", "parking", "other"]
	for c in cats:
		opt.add_item("All" if c == "" else c.capitalize().replace("_", " "))
	opt.select(maxi(cats.find(_tx_filter), 0))
	opt.item_selected.connect(func(i):
		_tx_filter = cats[i]
		refresh())
	h.add_child(opt)
	var list: Array = bank.transactions(120, _tx_filter)
	if list.is_empty():
		K.label(v, "No transactions yet.", 0, K.MUTED)
	for e in list:
		var r := K.hbox(v)
		var d := K.label(r, "D%d %02d:%02d" % [int(e.day), int(e.minute) / 60, int(e.minute) % 60], 14, K.MUTED)
		d.custom_minimum_size.x = 110
		d.autowrap_mode = TextServer.AUTOWRAP_OFF
		var m := K.label(r, "%s  ·  %s" % [e.memo, str(e.method)], 15)
		m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var amt := float(e.amount)
		var a := K.label(r, ("+" if amt > 0.0 else "") + bank.fmt(amt) if absf(amt) > 0.001 else "—", 15, K.GREEN if amt > 0.0 else (K.RED if amt < 0.0 else K.MUTED))
		a.custom_minimum_size.x = 120
		a.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func _bills(v: VBoxContainer) -> void:
	K.label(v, "Bills come every 7 days. Autopay draws checking, then cash. Unpaid bills get a %s late fee after %d days and hurt your credit." % [bank.fmt(bank.LATE_FEE), bank.GRACE_DAYS], 15, K.MUTED)
	var list: Array = bank.bills_due()
	if list.is_empty():
		K.label(v, "No bills.", 0, K.MUTED)
	for b in list:
		var c := K.card(v, Color(0.9, 0.3, 0.2, 0.12) if float(b.overdue) > 0.0 else Color(1, 1, 1, 0.05))
		var r := K.hbox(c)
		var l := K.label(r, str(b.memo), 18)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		K.label(r, bank.fmt(float(b.amount)) + " / %d days" % int(b.every_days))
		var r2 := K.hbox(c)
		var due := K.label(r2, "Next due %s" % K.day_label(int(b.due_day)), 14, K.MUTED)
		due.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if float(b.overdue) > 0.0:
			K.label(r2, "Overdue %s (%d days late)%s" % [bank.fmt(float(b.overdue)), int(b.days_late), ", in collections" if b.collections else ""], 14, K.RED)
		var cb := CheckBox.new()
		cb.text = "Autopay"
		cb.button_pressed = bool(b.autopay)
		var id := str(b.id)
		cb.toggled.connect(func(on): bank.set_autopay(id, on))
		r2.add_child(cb)
		K.button(r2, "Pay overdue" if float(b.overdue) > 0.0 else "Pay early", func():
			if not bank.pay_bill(id):
				UI.notify("Not enough money."))


func _loans(v: VBoxContainer) -> void:
	K.label(v, "Apply for loans in person at %s on Hamilton Street. Payments come out of checking every 7 days." % bank.BANK_NAME, 15, K.MUTED)
	var list: Array = bank.loan_list()
	if list.is_empty():
		K.label(v, "No loans.", 0, K.MUTED)
	for l in list:
		var c := K.card(v)
		K.label(c, str(l.memo), 18)
		K.kv(c, "Balance", bank.fmt(float(l.balance)))
		K.kv(c, "Rate", "%.2f%% APR" % (float(l.apr) * 100.0))
		K.kv(c, "Weekly payment", bank.fmt(float(l.weekly)))
		K.kv(c, "Next payment", K.day_label(int(l.next_day)))
		var id := str(l.id)
		var r := K.hbox(c)
		for amt in [100.0, 1000.0, float(l.balance)]:
			K.button(r, "Pay %s" % ("it off" if amt == float(l.balance) else bank.fmt(amt)), func():
				if bank.pay_loan(id, amt) <= 0.0:
					UI.notify("Not enough in checking."))


func _stubs(v: VBoxContainer) -> void:
	if bank.stubs.is_empty():
		K.label(v, "No pay stubs yet. Paychecks from your job are deposited straight into checking.", 0, K.MUTED)
	for i in range(bank.stubs.size() - 1, -1, -1):
		var s: Dictionary = bank.stubs[i]
		var c := K.card(v)
		K.label(c, "%s  ·  paid %s" % [s.get("employer", "Employer"), K.day_label(int(s.get("day", 1)))], 18)
		if s.has("period_start_day"):
			K.kv(c, "Pay period", "Day %d to %d" % [int(s.period_start_day), int(s.get("period_end_day", s.period_start_day))])
		if s.has("hours"):
			K.kv(c, "Hours", "%.1f" % float(s.hours))
		K.kv(c, "Gross", bank.fmt(float(s.gross)))
		if s.has("title"):
			K.kv(c, "Position", str(s.title))
		if float(s.get("commission", 0.0)) > 0.0:
			K.kv(c, "Commission", bank.fmt(float(s.commission)))
		for pair in [["federal", "Federal income tax"], ["fica", "Social Security + Medicare"], ["state", "State income tax"]]:
			if s.has(pair[0]):
				K.kv(c, pair[1], bank.fmt(float(s[pair[0]])), K.RED)
		K.kv(c, "Taxes withheld (total)", bank.fmt(float(s.tax)), K.RED)
		K.kv(c, "Net (deposited)", bank.fmt(float(s.net)), K.GREEN)


func _card(v: VBoxContainer) -> void:
	var c := K.card(v)
	K.label(c, "%s Debit  ····%s" % [bank.BANK_NAME, bank.card.last4], 22, K.GOLD)
	K.kv(c, "Status", str(bank.card.status).capitalize(), K.GREEN if bank.card.status == "active" else K.RED)
	K.kv(c, "PIN", "set" if str(bank.card.pin) != "" else "not set yet (choose one at any ATM)")
	K.kv(c, "ATM limit", "%s a day; %s fee at other banks' ATMs" % [bank.fmt(bank.ATM_DAILY_LIMIT), bank.fmt(bank.ATM_FEE_OTHER)])
	var r := K.hbox(c)
	if bank.card.status == "active":
		K.button(r, "Freeze card", func(): bank.freeze_card(true))
	elif bank.card.status == "frozen":
		K.button(r, "Unfreeze card", func(): bank.freeze_card(false))
	if bank.card.status != "lost":
		K.button(r, "Report lost or stolen", func(): bank.report_card_lost())
	else:
		K.label(r, "Get a replacement card from a teller at the bank.", 0, K.MUTED)
	K.header(v, "Paying in shops")
	var opt := OptionButton.new()
	opt.add_item("Card first, cash if the card can't pay")
	opt.add_item("Cash first, card if you're short")
	opt.select(0 if bank.pay_preference == "card" else 1)
	opt.item_selected.connect(func(i): bank.pay_preference = "card" if i == 0 else "cash")
	v.add_child(opt)
	K.label(v, "Some small places (food trucks, bars, the record shop) only take cash.", 15, K.MUTED)
