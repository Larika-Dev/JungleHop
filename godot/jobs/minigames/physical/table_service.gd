extends PhysicalMinigame
## Server: a top-down dining room. Click a table with a raised hand to take
## its order (the ticket goes to the kitchen), carry each plate from the pass
## to the table it belongs to before the guests run out of patience, then
## drop the check. Tips follow how happy the tables are.

const TABLES := 6
const DISHES := ["Shrimp & grits", "Biscuit plate", "BBQ sandwich", "Cobb salad", "Fried chicken", "Veggie burger",
	"Waffle stack", "Pimento melt", "Hushpuppies", "Brisket plate", "Tomato pie", "Catfish basket"]

var tables: Array = []   # {pos, state: "empty"|"ready"|"waiting"|"eating"|"done", guest, dishes:[], served, patience, marker}
var plates_out := 0
var served_right := 0
var served_wrong := 0
var patience_sum := 0.0
var patience_n := 0
var to_seat := 0
var _plate_n := 0
var _kitchen: Array = []   # {table, dish, t}


func _setup() -> void:
	set_camera(Vector3(0, 1.6, 0.6), Vector3(0, 0, -0.05))
	WorkplaceSet.ground(self, Color("#8A6440"), Color("#2B2422"))  # dining room floor
	add_box(Vector3(1.6, 0.01, 1.1), Color(0.64, 0.48, 0.31), Vector3(0, -0.01, 0))  # OAK_FLOOR
	add_box(Vector3(1.2, 0.04, 0.1), Color(0.75, 0.75, 0.73), Vector3(0, 0, -0.48))  # pass
	add_label("Kitchen pass", Vector3(0, 0.1, -0.5), 0.03)
	add_zone("bus", Vector3(0.68, 0, -0.42), 0.07, {}, Color(0.3, 0.3, 0.35, 1))
	add_label("Bus tub", Vector3(0.68, 0.06, -0.42), 0.022)
	for i in TABLES:
		var p := Vector3(-0.5 + (i % 3) * 0.5, 0, -0.1 + (i / 3) * 0.38)
		add_cylinder(0.11, 0.03, Color(0.31, 0.21, 0.14), p)
		add_zone("T%d" % (i + 1), p, 0.12)
		var mk := add_label("T%d" % (i + 1), p + Vector3(0, 0.12, 0), 0.03)
		tables.append({"pos": p, "state": "empty", "guest": "", "dishes": [], "served": 0, "patience": 1.0, "marker": mk, "waited": 0.0})


func _new_round() -> void:
	for id in items.keys():
		remove_item(id)
	_kitchen.clear()
	plates_out = 0
	served_right = 0
	served_wrong = 0
	patience_sum = 0.0
	patience_n = 0
	for t in tables:
		t.state = "empty"
		t.dishes = []
		t.served = 0
		t.patience = 1.0
		t.waited = 0.0
	to_seat = 2 + int(difficulty * 2)
	for i in to_seat:
		_seat()
	set_hint("Click a table with ✋ to take its order. Carry plates from the pass to the matching table. Drop the check when they finish.")
	_refresh()


func _seat() -> void:
	var free := []
	for i in TABLES:
		if tables[i].state == "empty":
			free.append(i)
	if free.is_empty():
		return
	var t: Dictionary = tables[pick(free)]
	t.state = "ready"
	t.guest = person_name()
	t.patience = 1.0
	var n := rng.randi_range(1, 2 + int(difficulty))
	t.dishes = []
	for k in n:
		t.dishes.append(pick(DISHES))
	t.served = 0


func _refresh() -> void:
	for i in TABLES:
		var t: Dictionary = tables[i]
		var tag := ""
		match t.state:
			"ready": tag = " ✋"
			"waiting": tag = " %d/%d" % [t.served, t.dishes.size()]
			"eating": tag = " 🍽"
			"done": tag = " $"
		t.marker.text = "T%d%s%s" % [i + 1, tag, ("\n" + first_name(t.guest)) if t.state != "empty" else ""]
		t.marker.modulate = Color.WHITE.lerp(C_BAD, 1.0 - t.patience) if t.state != "empty" else Color(0.7, 0.7, 0.7)


func _on_click_ground(p: Vector3) -> void:
	var z := zone_at(p)
	if z.begins_with("T"):
		take_order(int(z.substr(1)) - 1)


func take_order(i: int) -> void:
	var t: Dictionary = tables[i]
	if t.state != "ready":
		return
	t.state = "waiting"
	for d in t.dishes:
		_kitchen.append({"table": i, "dish": d, "t": 1.5 + rng.randf() * 2.0})
	_refresh()


func _plate_up(table: int, dish: String) -> void:
	_plate_n += 1
	var n := Node3D.new()
	world_root.add_child(n)
	add_cylinder(0.035, 0.008, Color(0.96, 0.96, 0.94), Vector3.ZERO, n)
	add_label("T%d %s" % [table + 1, dish], Vector3(0, 0.04, 0), 0.016, n, Color(1, 0.95, 0.8))
	var slot := plates_out % 6
	n.position = Vector3(-0.5 + slot * 0.2, 0.04, -0.48)
	add_item("plate%d" % _plate_n, n, true, {"table": table, "dish": dish})
	plates_out += 1


func _spawn_check(i: int) -> void:
	var n := Node3D.new()
	world_root.add_child(n)
	add_box(Vector3(0.05, 0.004, 0.08), Color(0.12, 0.12, 0.12), Vector3.ZERO, n)
	add_label("Check T%d" % (i + 1), Vector3(0, 0.03, 0), 0.016, n)
	n.position = Vector3(0.55, 0, 0.42)
	add_item("check%d" % i, n, true, {"check": i})


func _on_drop(id: String, zone: String) -> bool:
	if not items.has(id):
		return false
	var d: Dictionary = items[id].data
	if d.has("check"):
		if zone == "T%d" % (int(d.check) + 1) and tables[d.check].state == "eating":
			var t: Dictionary = tables[d.check]
			t.state = "done"
			patience_sum += t.patience
			patience_n += 1
			remove_item(id)
			_bus(d.check)
			return true
		return false
	if d.has("table") and zone.begins_with("T"):
		var ti := int(zone.substr(1)) - 1
		var t: Dictionary = tables[ti]
		if ti == int(d.table) and t.state == "waiting":
			t.served += 1
			served_right += 1
			t.patience = minf(1.0, t.patience + 0.05)
			if t.served >= t.dishes.size():
				t.state = "eating"
				t.waited = 0.0
				_spawn_check(ti)
		else:
			served_wrong += 1
			if t.state != "empty":
				t.patience = maxf(0.0, t.patience - 0.25)
		remove_item(id)
		_refresh()
		_check_done()
		return true
	return false


func _bus(i: int) -> void:
	tables[i].state = "empty"
	_refresh()
	_check_done()


func _check_done() -> void:
	var busy := false
	for t in tables:
		if t.state in ["ready", "waiting", "eating"]:
			busy = true
	if busy or _waiting_next or patience_n == 0:
		return
	var dishes := served_right + served_wrong
	var accuracy := float(served_right) / maxf(1.0, dishes)
	var mood := patience_sum / maxf(1.0, patience_n)
	finish_round(clampf(accuracy * 0.6 + mood * 0.4, 0.0, 1.0), "%d plates right, %d wrong" % [served_right, served_wrong])


func _phys_process(delta: float) -> void:
	if _waiting_next:
		return
	for k in _kitchen.duplicate():
		k.t -= delta
		if k.t <= 0.0:
			_kitchen.erase(k)
			_plate_up(k.table, k.dish)
	var changed := false
	for t in tables:
		if t.state in ["ready", "waiting"]:
			t.patience = maxf(0.0, t.patience - delta / (40.0 - 12.0 * difficulty))
			changed = true
		elif t.state == "eating":
			t.waited += delta
	if changed and Engine.get_process_frames() % 15 == 0:
		_refresh()


func simulate_round(perfect: bool) -> float:
	var before := scores.size()
	for i in TABLES:
		take_order(i)
	for k in _kitchen.duplicate():
		_plate_up(k.table, k.dish)
	_kitchen.clear()
	for id in items.keys():
		if not items.has(id) or not items[id].data.has("table"):
			continue
		var ti: int = items[id].data.table
		if not perfect:
			ti = (ti + 1) % TABLES
			tables[ti].patience = 0.2
		move_item_to_zone(id, "T%d" % (ti + 1))
	if not perfect:
		for t in tables:
			t.patience = 0.1
			if t.state == "waiting":
				t.state = "eating"
				_spawn_check(tables.find(t))
	for id in items.keys():
		if items.has(id) and items[id].data.has("check"):
			move_item_to_zone(id, "T%d" % (int(items[id].data.check) + 1))
	var s: float = scores[before] if scores.size() > before else 0.0
	_start_round()
	return s
