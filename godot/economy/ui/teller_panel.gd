extends PanelContainer
## The teller window at Bluebird Savings: cash deposits and withdrawals of any size, savings,
## card service, personal loans and mortgage pre-approval, paying overdue bills.

const K := preload("res://economy/ui/ui_kit.gd")

var bank: Node
var teller_name := "Dana"
var _body: VBoxContainer
var _section := "accounts"
var _note := ""
var _amount: SpinBox
var _loan_quote: Dictionary = {}


func _ready() -> void:
	bank = get_node("/root/Bank")
	custom_minimum_size = Vector2(820, 600)
	var outer := K.vbox(self, 10)
	var top := K.hbox(outer)
	var t := K.header(top, "%s  ·  Teller window" % bank.BANK_NAME)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	K.button(top, "Leave (Esc)", func(): K.close_owner(self))
	var nav := K.hbox(outer)
	for pair in [["accounts", "Deposit / withdraw"], ["savings", "Savings"], ["card", "Card service"], ["loans", "Loans"], ["mortgage", "Mortgage"], ["bills", "Bills"]]:
		var key: String = pair[0]
		K.button(nav, pair[1], func():
			_section = key
			_note = ""
			_draw())
	_body = K.vbox(outer, 8)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_draw()


func _say(text: String) -> void:
	_note = "%s: \"%s\"" % [teller_name, text]
	_draw()


func _amount_box(parent: Node, max_v: float, step: float = 10.0) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = 0
	s.max_value = maxf(max_v, step)
	s.step = step
	s.prefix = "$"
	s.custom_minimum_size.x = 180
	parent.add_child(s)
	return s


func _draw() -> void:
	K.clear(_body)
	var sum := K.card(_body)
	K.kv(sum, "Cash on you", bank.fmt(bank.cash()))
	K.kv(sum, "Checking", bank.fmt(bank.checking()))
	K.kv(sum, "Savings", bank.fmt(bank.savings()) if bank.has_savings else "no account")
	K.kv(sum, "Credit score", "%d (%s)" % [bank.credit_score, bank.credit_band()])
	if _note != "":
		K.label(_body, _note, 18, K.GOLD)
	match _section:
		"accounts":
			K.label(_body, "No limits at the window. Deposits clear right away.", 15, K.MUTED)
			var r := K.hbox(_body)
			_amount = _amount_box(r, maxf(bank.cash(), bank.checking()), 1.0)
			K.button(r, "Deposit", func():
				if bank.transfer("cash", "checking", _amount.value): _say("All set, %s is in checking." % bank.fmt(_amount.value))
				else: _say("You don't have that much cash on you."))
			K.button(r, "Withdraw", func():
				if bank.transfer("checking", "cash", _amount.value): _say("Here you go, %s." % bank.fmt(_amount.value))
				else: _say("Your checking account doesn't cover that."))
			K.button(r, "Deposit all cash", func():
				var a: float = bank.cash()
				if bank.transfer("cash", "checking", a): _say("Deposited %s." % bank.fmt(a))
				else: _say("You don't have any cash."))
		"savings":
			if not bank.has_savings:
				K.label(_body, "Savings earns %.1f%% a year, paid every week. No fees, no minimum." % (bank.SAVINGS_APY * 100.0))
				K.button(_body, "Open a savings account", func():
					bank.open_savings()
					_say("Your savings account is open."))
			else:
				var r := K.hbox(_body)
				_amount = _amount_box(r, maxf(bank.checking(), bank.savings()), 1.0)
				K.button(r, "Checking → savings", func():
					if bank.transfer("checking", "savings", _amount.value): _say("Moved to savings.")
					else: _say("Not enough in checking."))
				K.button(r, "Savings → checking", func():
					if bank.transfer("savings", "checking", _amount.value): _say("Moved to checking.")
					else: _say("Not enough in savings."))
		"card":
			K.label(_body, "Debit card ····%s is %s." % [bank.card.last4, bank.card.status])
			if bank.card.status == "frozen":
				K.button(_body, "Unfreeze my card", func():
					bank.freeze_card(false)
					_say("It's working again."))
			if bank.card.status == "lost" or bank.card.status == "frozen":
				K.button(_body, "Replace my card (%s)" % bank.fmt(bank.CARD_REPLACEMENT_FEE), func():
					if bank.replace_card(): _say("Here's your new card, ····%s. Pick a PIN at any ATM." % bank.card.last4)
					else: _say("The fee is %s." % bank.fmt(bank.CARD_REPLACEMENT_FEE)))
			K.button(_body, "Reset my PIN", func():
				bank.card.pin = ""
				_say("Done. The next ATM will ask you to choose a new one."))
		"loans":
			K.label(_body, "Personal loans up to $15,000. We look at your credit score, your income over the last 4 weeks and what you already pay each week.", 15, K.MUTED)
			var r := K.hbox(_body)
			_amount = _amount_box(r, 15000.0, 250.0)
			_amount.value = 1000.0
			var term := OptionButton.new()
			for w in [26, 52, 104, 156]:
				term.add_item("%d weeks" % w)
			term.select(1)
			r.add_child(term)
			K.button(r, "Get a quote", func():
				_loan_quote = bank.quote_loan("personal", _amount.value, [26, 52, 104, 156][term.selected])
				if _loan_quote.ok: _say("You qualify: %s a week at %.2f%% APR." % [bank.fmt(_loan_quote.weekly), _loan_quote.apr * 100.0])
				else: _say("I'm sorry. %s." % _loan_quote.reason))
			if not _loan_quote.is_empty() and _loan_quote.ok:
				var c := K.card(_body)
				K.kv(c, "Amount", bank.fmt(_loan_quote.amount))
				K.kv(c, "Term", "%d weeks" % int(_loan_quote.weeks))
				K.kv(c, "Weekly payment", bank.fmt(_loan_quote.weekly))
				K.kv(c, "Total repaid", bank.fmt(float(_loan_quote.weekly) * int(_loan_quote.weeks)))
				K.button(c, "Sign and take the loan", func():
					var r2: Dictionary = bank.request_loan(_loan_quote.amount, _loan_quote.weeks, "Personal loan", "personal")
					_loan_quote = {}
					_say("The money is in your checking account." if r2.ok else "It didn't go through: %s." % r2.reason))
		"mortgage":
			var income: float = bank.income_last(28) / 4.0
			var existing := 0.0
			for l in bank.loan_list():
				existing += float(l.weekly)
			var room := maxf(0.0, income * 0.45 - existing)
			var apr: float = bank.apr_for("mortgage")
			var r := apr / 52.0
			var max_loan := room * (1.0 - pow(1.0 + r, -1560)) / r if r > 0.0 else 0.0
			var c := K.card(_body)
			K.kv(c, "Your weekly income (4-week average)", bank.fmt(income))
			K.kv(c, "Rate today", "%.2f%% APR, 30 years" % (apr * 100.0))
			K.kv(c, "Pre-approved up to", bank.fmt(floorf(max_loan / 1000.0) * 1000.0) if bank.credit_score >= 600 else "not eligible (score under 600)", K.GREEN)
			K.label(_body, "Down payment: 5% for condos, 10% for houses, 20% for luxury homes, plus 2% closing costs. Make an offer on a listing (H), then choose a mortgage at closing.", 15, K.MUTED)
		"bills":
			var any := false
			for b in bank.bills_due():
				if float(b.overdue) <= 0.0:
					continue
				any = true
				var h := K.hbox(_body)
				var l := K.label(h, "%s: %s overdue" % [b.memo, bank.fmt(float(b.overdue))])
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				var id := str(b.id)
				K.button(h, "Pay", func():
					if bank.pay_bill(id): _say("That's paid.")
					else: _say("You don't have enough for that one."))
			if not any:
				K.label(_body, "Nothing overdue. Nice.", 0, K.MUTED)
