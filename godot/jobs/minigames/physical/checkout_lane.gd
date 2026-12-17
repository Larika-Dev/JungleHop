extends PhysicalMinigame
## Grocery checkout lane: pull each item off the belt over the scanner (produce
## goes on the scale instead), bag heavy things before fragile ones, then
## count the customer's change out of the drawer and hand over the receipt.

const GOODS := [
	# name, price, kind (scan|produce), weight (heavy|normal|fragile), color, $/lb for produce
	["Canned beans", 1.29, "scan", "heavy", Color(0.7, 0.2, 0.2), 0.0],
	["Gallon of milk", 3.79, "scan", "heavy", Color(0.95, 0.95, 0.95), 0.0],
	["Laundry soap", 11.49, "scan", "heavy", Color(0.2, 0.45, 0.8), 0.0],
	["Rice, 5 lb", 6.99, "scan", "heavy", Color(0.92, 0.88, 0.75), 0.0],
	["Cereal", 4.49, "scan", "normal", Color(0.9, 0.6, 0.15), 0.0],
	["Pasta", 1.79, "scan", "normal", Color(0.85, 0.75, 0.3), 0.0],
	["Coffee", 8.99, "scan", "normal", Color(0.35, 0.22, 0.12), 0.0],
	["Cheddar", 4.29, "scan", "normal", Color(0.98, 0.75, 0.25), 0.0],
	["Eggs, dozen", 3.49, "scan", "fragile", Color(0.93, 0.87, 0.75), 0.0],
	["Bread", 3.29, "scan", "fragile", Color(0.8, 0.6, 0.35), 0.0],
	["Potato chips", 3.99, "scan", "fragile", Color(0.95, 0.85, 0.2), 0.0],
	["Bananas", 0.0, "produce", "normal", Color(0.98, 0.85, 0.25), 0.59],
	["Apples", 0.0, "produce", "normal", Color(0.8, 0.15, 0.15), 1.49],
	["Sweet potatoes", 0.0, "produce", "heavy", Color(0.75, 0.4, 0.25), 1.19],
	["Peaches", 0.0, "produce", "fragile", Color(0.98, 0.65, 0.45), 2.29],
]
const MONEY := [["$20", 20.0], ["$10", 10.0], ["$5", 5.0], ["$1", 1.0], ["25¢", 0.25], ["10¢", 0.1], ["5¢", 0.05], ["1¢", 0.01]]

var order: Array = []        # [{id, name, price, kind, weight, scanned, bagged}]
var rang := 0.0              # what the register charged
var bag_order: Array = []    # weights in the order bagged
var double_scans := 0
var paid := 0.0
var change_given := 0.0
var phase := "scan"
var customer := ""
var receipt: Label3D
var _n := 0


func _setup() -> void:
	set_camera(Vector3(0, 1.1, 0.75), Vector3(0, 0, -0.05))
	WorkplaceSet.counter(self, "retail", Vector2(1.7, 1.0))
	add_box(Vector3(1.7, 0.03, 1.0), Color(0.36, 0.37, 0.38), Vector3(0, -0.03, 0))
	add_box(Vector3(0.6, 0.01, 0.22), Color(0.12, 0.12, 0.13), Vector3(-0.5, 0, -0.2))  # belt
	add_label("Belt", Vector3(-0.5, 0.05, -0.34), 0.025)
	add_box(Vector3(0.16, 0.01, 0.16), Color(0.2, 0.25, 0.3), Vector3(-0.05, 0, -0.18))
	add_label("Scanner", Vector3(-0.05, 0.05, -0.3), 0.024)
	add_zone("scanner", Vector3(-0.05, 0, -0.18), 0.08)
	add_box(Vector3(0.16, 0.02, 0.16), Color(0.7, 0.72, 0.74), Vector3(-0.05, 0, 0.05))
	add_label("Scale", Vector3(-0.05, 0.06, 0.15), 0.024)
	add_zone("scale", Vector3(-0.05, 0, 0.05), 0.08)
	add_box(Vector3(0.22, 0.14, 0.18), Color(0.85, 0.78, 0.6), Vector3(0.3, 0, -0.18))
	add_label("Bag", Vector3(0.3, 0.2, -0.18), 0.026)
	add_zone("bag", Vector3(0.3, 0, -0.18), 0.12)
	add_box(Vector3(0.12, 0.01, 0.1), Color(0.75, 0.75, 0.7), Vector3(0.62, 0, -0.1))
	add_label("Customer", Vector3(0.62, 0.06, -0.2), 0.024)
	add_zone("customer", Vector3(0.62, 0, -0.1), 0.08)
	add_box(Vector3(0.5, 0.03, 0.2), Color(0.18, 0.18, 0.2), Vector3(0.3, 0, 0.3))  # drawer
	for i in MONEY.size():
		var x := 0.1 + (i % 4) * 0.12
		var z := 0.25 + (i / 4) * 0.1
		var m: Array = MONEY[i]
		add_source("cash_" + m[0], Vector3(x, 0.03, z), _cash_maker(m[0], m[1]), {"value": m[1]})
	add_box(Vector3(0.14, 0.01, 0.12), Color(0.55, 0.45, 0.3), Vector3(-0.3, 0, 0.3))
	add_label("Change tray", Vector3(-0.3, 0.05, 0.38), 0.022)
	add_zone("tray", Vector3(-0.3, 0, 0.3), 0.08)
	receipt = add_label("", Vector3(0.64, 0.2, 0.1), 0.02, null, Color(0.9, 1, 0.9))  # right of the scale, clear of the belt


func _cash_maker(label: String, value: float) -> Callable:
	return func():
		var n := Node3D.new()
		world_root.add_child(n)
		if value >= 1.0:
			add_box(Vector3(0.07, 0.003, 0.035), Color(0.55, 0.7, 0.5), Vector3.ZERO, n)
		else:
			add_cylinder(0.012 + value * 0.02, 0.004, Color(0.75, 0.75, 0.72), Vector3.ZERO, n)
		add_label(label, Vector3(0, 0.02, 0), 0.016, n)
		return n


func _new_round() -> void:
	for id in items.keys():
		if not items[id].data.has("_source"):
			remove_item(id)
	order.clear()
	bag_order.clear()
	rang = 0.0
	double_scans = 0
	change_given = 0.0
	phase = "scan"
	customer = person_name()
	var n := 4 + int(difficulty * 3) + rng.randi_range(0, 1)
	for i in n:
		var g: Array = pick(GOODS)
		_n += 1
		var price: float = g[1]
		var lbs := 0.0
		if g[2] == "produce":
			lbs = snappedf(0.5 + rng.randf() * 2.5, 0.01)
			price = snappedf(g[5] * lbs, 0.01)
		var node := Node3D.new()
		world_root.add_child(node)
		var sz := Vector3(0.06, 0.07 if g[3] == "heavy" else 0.05, 0.05)
		add_box(sz, g[4], Vector3.ZERO, node)
		add_label(g[0], Vector3(0, 0.1, 0), 0.016, node)
		node.position = Vector3(-0.74 + i * 0.075, 0.0, -0.2)
		var id := "g%d" % _n
		add_item(id, node, true, {"good": g[0], "price": price, "kind": g[2], "weight": g[3], "lbs": lbs})
		order.append({"id": id, "price": price, "kind": g[2], "weight": g[3], "scanned": 0, "bagged": false})
	_update_receipt()
	set_hint("Scan or weigh every item, bag heavy before fragile, then make change for %s." % first_name(customer))


func _total() -> float:
	var t := 0.0
	for o in order:
		t += o.price
	return snappedf(t, 0.01)


func _update_receipt() -> void:
	var s := "Lane 3  ·  %s\n" % company_name("Co-op")
	for o in order:
		if o.scanned > 0:
			s += "%s  $%.2f%s\n" % [items[o.id].data.good if items.has(o.id) else "item", o.price, " x%d" % o.scanned if o.scanned > 1 else ""]
	s += "TOTAL  $%.2f" % rang
	if phase == "pay":
		s += "\nPAID   $%.2f\nCHANGE DUE  $%.2f\nIn tray     $%.2f" % [paid, snappedf(paid - rang, 0.01), change_given]
	receipt.text = s


func _entry(id: String) -> Dictionary:
	for o in order:
		if o.id == id:
			return o
	return {}


func _on_drop(id: String, zone: String) -> bool:
	if not items.has(id):
		return false
	var d: Dictionary = items[id].data
	if d.has("value"):
		if zone == "tray" and phase == "pay":
			change_given = snappedf(change_given + float(d.value), 0.01)
			remove_item(id)
			_update_receipt()
			return true
		return false
	if d.has("receipt"):
		if zone == "customer":
			remove_item(id)
			_finish()
			return true
		return false
	var o := _entry(id)
	if o.is_empty():
		return false
	if (zone == "scanner" and o.kind == "scan") or (zone == "scale" and o.kind == "produce"):
		o.scanned += 1
		if o.scanned > 1:
			double_scans += 1
		rang = snappedf(rang + o.price, 0.01)
		_update_receipt()
		return true
	if zone == "bag":
		o.bagged = true
		bag_order.append(o.weight)
		remove_item(id)
		if order.all(func(x): return x.bagged):
			_start_payment()
		return true
	return false


func _start_payment() -> void:
	phase = "pay"
	var due := rang
	var bills := [5.0, 10.0, 20.0, 50.0, 100.0]
	paid = due
	for b in bills:
		if b >= due + 0.01:
			paid = b
			break
	if paid < due:
		paid = ceilf(due)
	_update_receipt()
	var n := Node3D.new()
	world_root.add_child(n)
	add_box(Vector3(0.05, 0.003, 0.09), Color(1, 1, 1), Vector3.ZERO, n)
	add_label("Receipt", Vector3(0, 0.02, 0), 0.016, n, Color(0.2, 0.2, 0.2))
	n.position = Vector3(0.62, 0, 0.1)
	add_item("receipt", n, true, {"receipt": true})
	set_hint("%s pays $%.2f. Put $%.2f change in the tray, then hand over the receipt." % [first_name(customer), paid, paid - rang])


func _finish() -> void:
	var total := _total()
	var scanned := order.filter(func(o): return o.scanned > 0).size()
	var scan_score := float(scanned) / maxf(1, order.size()) - 0.15 * double_scans
	# Fragile before heavy squashes it.
	var squashed := 0
	for i in bag_order.size():
		if bag_order[i] == "fragile":
			for k in range(i + 1, bag_order.size()):
				if bag_order[k] == "heavy":
					squashed += 1
					break
	var bag_score := 1.0 - float(squashed) / maxf(1, bag_order.filter(func(w): return w == "fragile").size())
	var due := snappedf(paid - rang, 0.01)
	var change_score := 1.0 if absf(change_given - due) < 0.005 else clampf(1.0 - absf(change_given - due) / maxf(1.0, due), 0.0, 0.6)
	var charge_ok := 1.0 if absf(rang - total) < 0.005 else 0.5
	var s := (scan_score * 0.35 + bag_score * 0.2 + change_score * 0.35 + charge_ok * 0.1) * time_factor(8.0 + order.size() * 3.0)
	finish_round(s, "$%.2f rung, change %s" % [rang, "exact" if change_score >= 1.0 else "off by $%.2f" % absf(change_given - due)])


## Fewest coins and bills for an amount, as MONEY labels.
func make_change(amount: float) -> Array:
	var out := []
	var left := roundi(amount * 100)
	for m in MONEY:
		var c := roundi(float(m[1]) * 100)
		while left >= c:
			out.append(m[0])
			left -= c
	return out


func simulate_round(perfect: bool) -> float:
	var before := scores.size()
	var ids: Array = order.map(func(o): return o.id)
	if perfect:
		ids.sort_custom(func(a, b): return ["heavy", "normal", "fragile"].find(_entry(a).weight) < ["heavy", "normal", "fragile"].find(_entry(b).weight))
	else:
		ids.sort_custom(func(a, b): return ["heavy", "normal", "fragile"].find(_entry(a).weight) > ["heavy", "normal", "fragile"].find(_entry(b).weight))
	for i in ids.size():
		var o := _entry(ids[i])
		if perfect or i % 2 == 0:
			move_item_to_zone(ids[i], "scanner" if o.kind == "scan" else "scale")
		if not perfect and i == 0:
			move_item_to_zone(ids[i], "scanner" if o.kind == "scan" else "scale")
	for id in ids:
		move_item_to_zone(id, "bag")
	var due := snappedf(paid - rang, 0.01)
	for lab in make_change(due if perfect else due + 3.0):
		take_to_zone("cash_" + lab, "tray")
	move_item_to_zone("receipt", "customer")
	var s: float = scores[before] if scores.size() > before else 0.0
	_start_round()
	return s
