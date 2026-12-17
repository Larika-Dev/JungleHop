extends PhysicalMinigame
## Retail floor: fold each return on the folding table (hold it there), hang
## or shelve it in its rack's size slot, then fetch exactly what the waiting
## customer asks for and bring it to the counter.

const TYPES := [["Tee", Color(0.85, 0.3, 0.3)], ["Hoodie", Color(0.25, 0.4, 0.7)], ["Jeans", Color(0.2, 0.25, 0.45)]]
const SIZES := ["S", "M", "L", "XL"]
const FOLD_TIME := 0.8

var returns: Array = []
var placed_right := 0
var placed_total := 0
var unfolded := 0
var request: Dictionary = {}   # {type, size, customer}
var fetched_right := -1
var stock: Dictionary = {}     # slot -> item id on the rack
var _n := 0


func _setup() -> void:
	set_camera(Vector3(0, 1.25, 0.8), Vector3(0, 0, -0.1))
	WorkplaceSet.ground(self, Color("#9E9A8F"), Color("#3B3A38"), 0.305)  # VCT_B aisles
	add_box(Vector3(1.7, 0.01, 1.1), Color(0.64, 0.48, 0.31), Vector3(0, -0.01, 0))
	for t in TYPES.size():
		var z := -0.42 + t * 0.2
		add_box(Vector3(0.95, 0.02, 0.14), Color(0.35, 0.35, 0.37), Vector3(-0.2, 0, z))
		add_label(TYPES[t][0], Vector3(-0.75, 0.05, z), 0.026)
		for s in SIZES.size():
			var x := -0.55 + s * 0.24
			add_label(SIZES[s], Vector3(x, 0.08, z - 0.06), 0.02)
			add_zone("%s:%s" % [TYPES[t][0], SIZES[s]], Vector3(x, 0, z), 0.08)
	add_box(Vector3(0.3, 0.02, 0.2), Color(0.85, 0.83, 0.78), Vector3(0.55, 0, 0.0))
	add_label("Folding table", Vector3(0.55, 0.05, 0.12), 0.022)
	add_zone("fold", Vector3(0.55, 0, 0.0), 0.12)
	add_box(Vector3(0.3, 0.06, 0.14), Color(0.31, 0.21, 0.14), Vector3(0.55, 0, -0.38))
	add_label("Counter", Vector3(0.55, 0.12, -0.38), 0.024)
	add_zone("counter", Vector3(0.55, 0, -0.38), 0.12)
	add_box(Vector3(0.36, 0.05, 0.2), Color(0.45, 0.45, 0.47), Vector3(0.0, 0, 0.36))
	add_label("Returns bin", Vector3(0.0, 0.1, 0.44), 0.022)
	# Rack stock: one of each on the floor to start.
	for t in TYPES:
		for s in SIZES:
			_put_on_rack(t[0], s)


func _garment(type: String, size: String, folded: bool) -> Node3D:
	var c: Color = TYPES.filter(func(x): return x[0] == type)[0][1]
	var n := Node3D.new()
	world_root.add_child(n)
	add_box(Vector3(0.07, 0.02, 0.06) if folded else Vector3(0.11, 0.008, 0.1), c, Vector3.ZERO, n)
	add_label("%s %s" % [type, size], Vector3(0, 0.04, 0), 0.015, n)
	return n


func _put_on_rack(type: String, size: String) -> void:
	_n += 1
	var slot := "%s:%s" % [type, size]
	var z: Dictionary = zones[slot]
	var n := _garment(type, size, true)
	n.position = z.pos
	var id := "r%d" % _n
	add_item(id, n, true, {"type": type, "size": size, "folded": true, "on_rack": slot})
	stock[slot] = id


func _new_round() -> void:
	for id in returns:
		remove_item(id)
	returns.clear()
	placed_right = 0
	placed_total = 0
	unfolded = 0
	fetched_right = -1
	var n := 3 + int(difficulty * 2)
	for i in n:
		_n += 1
		var t: Array = pick(TYPES)
		var s: String = pick(SIZES)
		var g := _garment(t[0], s, false)
		g.position = Vector3(-0.12 + i * 0.07, 0.05, 0.36)
		var id := "ret%d" % _n
		add_item(id, g, true, {"type": t[0], "size": s, "folded": false, "fold_t": 0.0})
		returns.append(id)
	var avail := stock.keys()
	var slot: String = pick(avail)
	request = {"type": slot.split(":")[0], "size": slot.split(":")[1], "customer": person_name()}
	set_hint("Fold the %d returns and put each in its size slot. %s is waiting for a %s %s at the counter." % [n, first_name(request.customer), request.size, request.type.to_lower()])


func _on_hover(id: String, zone: String, delta: float) -> void:
	if zone == "fold" and items.has(id) and not items[id].data.folded:
		items[id].data.fold_t = float(items[id].data.fold_t) + delta
		if items[id].data.fold_t >= FOLD_TIME:
			items[id].data.folded = true
			var d: Dictionary = items[id].data
			var pos: Vector3 = items[id].node.position
			var g := _garment(d.type, d.size, true)
			g.position = pos
			items[id].node.queue_free()
			items[id].node = g


func _on_drop(id: String, zone: String) -> bool:
	if not items.has(id):
		return false
	var d: Dictionary = items[id].data
	if zone == "fold":
		return true
	if zone == "counter":
		if d.has("on_rack"):
			fetched_right = 1 if d.type == request.type and d.size == request.size else 0
			stock.erase(d.on_rack)
			remove_item(id)
			_put_on_rack(d.type, d.size)  # restocked from the back
			_maybe_finish()
			return true
		return false
	if zone.contains(":") and returns.has(id):
		placed_total += 1
		if zone == "%s:%s" % [d.type, d.size]:
			placed_right += 1
		if not d.folded:
			unfolded += 1
		returns.erase(id)
		remove_item(id)
		_maybe_finish()
		return true
	return false


func _maybe_finish() -> void:
	if not returns.is_empty() or fetched_right < 0 or _waiting_next:
		return
	var put := float(placed_right) / maxf(1, placed_total)
	var fold := 1.0 - float(unfolded) / maxf(1, placed_total)
	var s := (put * 0.5 + fold * 0.2 + float(fetched_right) * 0.3) * time_factor(6.0 + placed_total * 4.0)
	finish_round(s, "%d/%d shelved, %s" % [placed_right, placed_total, "right item" if fetched_right == 1 else "wrong item"])


func simulate_round(perfect: bool) -> float:
	var before := scores.size()
	for id in returns.duplicate():
		var d: Dictionary = items[id].data
		if perfect:
			hold_over(id, "fold", FOLD_TIME + 0.1)
			release()
			move_item_to_zone(id, "%s:%s" % [d.type, d.size])
		else:
			move_item_to_zone(id, "%s:%s" % [d.type, SIZES[(SIZES.find(d.size) + 1) % SIZES.size()]])
	var slot := "%s:%s" % [request.type, request.size]
	if not perfect:
		slot = "%s:%s" % [request.type, SIZES[(SIZES.find(request.size) + 2) % SIZES.size()]]
	move_item_to_zone(stock[slot], "counter")
	var s: float = scores[before] if scores.size() > before else 0.0
	_start_round()
	return s
