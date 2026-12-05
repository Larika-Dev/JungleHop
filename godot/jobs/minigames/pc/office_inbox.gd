extends PCMinigame
## Office inbox: each round is one email. Invoices need a total, meeting
## requests need the first free slot on your calendar, spreadsheets need the
## row that doesn't reconcile, and anything else gets routed to the right team.

const VENDORS := ["Hilltop Hardware", "Red Clay Roasters", "Loomhouse Co-op Market", "Bluebird Savings Bank", "Pamlico Inn & Tavern", "Piedmont Parcel"]
const ITEMS := [["Printer paper (case)", 42.5], ["Toner cartridge", 89.0], ["Coffee (5 lb)", 38.75], ["Desk chair", 189.0], ["Shipping labels", 24.0],
	["Whiteboard markers", 12.5], ["Monitor arm", 64.0], ["Courier run", 18.0], ["Catering tray", 95.0]]
const ROUTES := [
	["My paycheck was short two hours last week.", "Payroll"], ["The VPN keeps dropping when I work from home.", "IT"],
	["A client wants a quote for 40 units by Friday.", "Sales"], ["I'd like to report a hostile comment in a meeting.", "HR"],
	["Our vendor invoice was charged twice.", "Billing"], ["The badge reader on the 3rd floor is broken.", "Facilities"],
	["New hire starts Monday and needs a laptop.", "IT"], ["Question about my health plan deductible.", "HR"],
	["Customer says the March statement is wrong.", "Billing"], ["Can we get the conference room projector fixed?", "Facilities"],
]


func _app_name() -> String:
	return "%s  ·  Mail" % company_name("Office")


func _make_task() -> Dictionary:
	var sender := person_name()
	match rng.randi_range(0, 3):
		0:
			return _invoice(sender)
		1:
			return _meeting(sender)
		2:
			return _sheet(sender)
		_:
			var r: Array = pick(ROUTES)
			par_seconds = 10.0
			return {"screen": "[b]From:[/b] %s\n[b]Subject:[/b] Quick question\n\n%s\n\nThanks,\n%s" % [sender, r[0], first_name(sender)],
				"side": "[b]Route to[/b]\nPayroll\nIT\nSales\nHR\nBilling\nFacilities",
				"fields": [{"label": "Forward to team", "answer": r[1], "kind": "text"}]}


func _invoice(sender: String) -> Dictionary:
	var n := 2 + int(difficulty * 2) + rng.randi_range(0, 1)
	var total := 0.0
	var s := "[b]From:[/b] %s (%s)\n[b]Subject:[/b] Invoice #%d\n\n[code]" % [sender, pick(VENDORS), rng.randi_range(2000, 9999)]
	for i in n:
		var it: Array = pick(ITEMS)
		var q := rng.randi_range(1, 4)
		total += q * float(it[1])
		s += "%-22s %d x %8.2f\n" % [it[0], q, it[1]]
	var tax := snappedf(total * 0.0475, 0.01)
	s += "\nSales tax 4.75%\n[/code]"
	par_seconds = 20.0 + n * 6.0
	return {"screen": s, "side": "[b]Approve invoice[/b]\nType the subtotal, then the amount due with tax (to the cent).", "fields": [
		{"label": "Subtotal", "answer": snappedf(total, 0.01), "kind": "money"},
		{"label": "Amount due", "answer": snappedf(total + tax, 0.01), "kind": "money"},
	]}


func _meeting(sender: String) -> Dictionary:
	var busy := []
	var free := []
	for h in range(9, 17):
		if h == 12 or rng.randf() < 0.55:
			busy.append(h)
		else:
			free.append(h)
	if free.is_empty():
		busy.erase(15)
		free.append(15)
	var after := 9 + rng.randi_range(0, 3)
	var cand := free.filter(func(h): return h >= after)
	if cand.is_empty():
		after = 9
		cand = free
	var first: int = cand[0]
	var s := "[b]From:[/b] %s\n[b]Subject:[/b] Can we meet tomorrow?\n\nAny hour from %d:00 on works for me. Send me the first slot you have free.\n\n[code]" % [sender, after]
	for h in range(9, 17):
		s += "%02d:00  %s\n" % [h, "busy" if busy.has(h) else "-"]
	s += "[/code]"
	par_seconds = 14.0
	return {"screen": s, "side": "[b]Calendar[/b]\nType the hour as HH:00.", "fields": [
		{"label": "First free slot", "answer": "%02d:00" % first, "answers": ["%02d:00" % first, "%d:00" % first, str(first)], "kind": "text"}]}


func _sheet(sender: String) -> Dictionary:
	var n := 5 + int(difficulty * 3)
	var bad := rng.randi_range(1, n)
	var diff := 0.0
	var s := "[b]From:[/b] %s\n[b]Subject:[/b] Reconcile Q3 deposits\n\nOne row doesn't match the bank. Which one, and by how much?\n\n[code]Row  Ledger      Bank\n" % sender
	for i in range(1, n + 1):
		var v := snappedf(rng.randf_range(200, 4000), 0.01)
		var b := v
		if i == bad:
			diff = snappedf(rng.randi_range(1, 90) * (10.0 if rng.randf() < 0.5 else 1.0), 0.01)
			b = snappedf(v - diff, 0.01)
		s += "%-4d %10.2f  %10.2f\n" % [i, v, b]
	s += "[/code]"
	par_seconds = 12.0 + n * 2.0
	return {"screen": s, "side": "[b]Spreadsheet[/b]\nRow number, then the difference (ledger minus bank).", "fields": [
		{"label": "Row", "answer": bad, "kind": "number"},
		{"label": "Difference", "answer": diff, "kind": "money"},
	]}
