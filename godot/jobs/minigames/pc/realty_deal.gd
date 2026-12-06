extends PCMinigame
## Real estate: a client's brief comes in. Search the MLS for the one listing
## that fits (type its ID), then work the deal: the seller's floor is in the
## listing notes and the buyer tells you how far over budget they'll stretch.
## Type the highest offer the buyer will sign, rounded down to $1,000. If it
## clears the seller's floor, the sale closes and your commission is booked.

const KINDS := ["house", "condo", "apartment", "luxury"]

var listings: Array = []
var deal: Dictionary = {}


func _app_name() -> String:
	return "%s  ·  MLS" % company_name("Realty")


func _pool() -> Array:
	if jobs and jobs.has_method("sale_listings"):
		var l: Array = jobs.sale_listings()
		if l.size() >= 6:
			return l
	var out := []
	var districts := ["Residential North", "Cameron Heights", "Toadstool Hill", "Rosemary Row", "Carrburg", "Hamilton Strip"]
	var streets := ["Glebe St", "Manor Dr", "Miller's Run Rd", "Cameron Ave", "Rosemary St", "Tanner's Alley", "Founders Rd"]
	for i in 40:
		var kind: String = KINDS[i % KINDS.size()]
		var beds := 1 + (i * 7) % 4 + (1 if kind == "luxury" else 0)
		var base: int = {"house": 310000, "condo": 240000, "apartment": 180000, "luxury": 780000}[kind]
		out.append({"id": "L%04d" % (1200 + i * 37 % 900), "name": "%d %s" % [100 + i * 14, streets[i % streets.size()]],
			"kind": kind, "district": districts[(i * 3) % districts.size()], "bedrooms": beds,
			"price": float(base + beds * 45000 + (i * 7919) % 90000)})
	return out


func _make_task() -> Dictionary:
	var pool := _pool()
	var target: Dictionary = pick(pool)
	var fits := func(l: Dictionary) -> bool:
		return l.kind == target.kind and l.district == target.district and int(l.bedrooms) >= int(target.bedrooms)
	var pick6 := [target]
	var idx := range(pool.size())
	idx.shuffle()
	for i in idx:
		if pick6.size() >= 6:
			break
		var l: Dictionary = pool[i]
		if l.id != target.id and not fits.call(l):
			pick6.append(l)
	pick6.shuffle()
	var budget := snappedf(float(target.price) * rng.randf_range(0.93, 1.0), 5000.0)
	var stretch: int = [3, 5, 8][rng.randi_range(0, 2)]
	var buyer_max := floorf(budget * (1.0 + stretch / 100.0) / 1000.0) * 1000.0
	var floor_price := snappedf(float(target.price) * rng.randf_range(0.9, 0.97), 1000.0)
	if floor_price > buyer_max:
		floor_price = buyer_max - 5000.0
	var client := person_name()
	deal = {"listing": target, "price": buyer_max, "floor": floor_price, "client": client}
	var floors := {}
	for l in pick6:
		floors[l.id] = floor_price if l.id == target.id else snappedf(float(l.price) * rng.randf_range(0.9, 0.97), 1000.0)
	var s := "[b]Client:[/b] %s\nLooking for a [b]%s[/b] in [b]%s[/b], at least [b]%d bed%s[/b].\nBudget $%s, \"can stretch %d%% if it's the one.\"\n\n[code]ID     Address                 Type       Beds  District           Asking\n" % [
		client, target.kind, target.district, int(target.bedrooms), "" if int(target.bedrooms) == 1 else "s", _comma(budget), stretch]
	for l in pick6:
		s += "%-6s %-23s %-10s %-5d %-18s $%s\n" % [l.id, String(l.name).left(23), l.kind, int(l.bedrooms), String(l.district).left(18), _comma(float(l.price))]
	s += "[/code]"
	var notes := "[b]Seller floors[/b] (agent eyes only)\n"
	for l in pick6:
		notes += "%s  $%s\n" % [l.id, _comma(float(floors[l.id]))]
	par_seconds = 30.0
	return {"screen": s, "side": "[b]Close the deal[/b]\n1. Listing ID that fits\n2. Highest offer your buyer signs, rounded down to $1,000\n\n%s\nCommission %.1f%% of the sale." % [notes, _rate() * 100.0],
		"fields": [{"label": "Listing ID", "answer": target.id, "kind": "text"},
			{"label": "Offer price", "answer": buyer_max, "kind": "money"}]}


func _rate() -> float:
	if jobs and job_id != "" and jobs.has_method("get_job"):
		return float(jobs.get_job(job_id).get("commission", 0.025))
	return 0.025


func _check_field(f: Dictionary, text: String) -> float:
	if f.label == "Offer price":
		var t := text.strip_edges().replace("$", "").replace(",", "")
		if not t.is_valid_float():
			return 0.0
		var v := t.to_float()
		if v > float(deal.price) + 0.5:
			return 0.0      # buyer walks
		if v < float(deal.floor) - 0.5:
			return 0.0      # seller says no
		return clampf(1.0 - (float(deal.price) - v) / maxf(1.0, float(deal.price) - float(deal.floor)) * 0.6, 0.4, 1.0)
	return super._check_field(f, text)


func submit_text(text: String) -> float:
	var last: bool = field_index == task.fields.size() - 1
	var s := super.submit_text(text)
	if last and s > 0.0 and field_scores.size() >= 2 and field_scores[0] >= 0.99:
		var t := text.strip_edges().replace("$", "").replace(",", "")
		var price := t.to_float()
		if jobs and jobs.has_method("report_commission"):
			jobs.report_commission(price * _rate(), deal.listing, price, deal.client)
	return s


func _comma(v: float) -> String:
	var s := str(int(v))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return s + out
