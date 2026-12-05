extends "res://jobs/minigames/physical/delivery_ride.gd"
## Parcel driver: first load the van at the depot (each parcel onto the shelf
## for its stop number, so the next one is always by the door), then drive
## the route through the blocks (WASD) and hit the stops in order.

const STREETS := ["Hamilton St", "Rosemary St", "Cameron Ave", "Columbia St", "Founders Rd", "Miller's Run Rd", "Manor Dr",
	"Raleigh Pike", "Tanner's Alley", "Inkwell Lane", "Blue Lantern Way", "Glebe St"]

const DEPOT := Vector3(6, 0, 0)  # the loading dock sits off the map

var phase := "load"
var parcels: Array = []      # {id, stop}
var loaded_right := 0
var next_stop := 1
var in_order := 0
var depot: Node3D
var _pn := 0


func _setup() -> void:
	super._setup()
	depot = Node3D.new()
	depot.position = DEPOT
	world_root.add_child(depot)


func _new_round() -> void:
	super._new_round()
	phase = "load"
	loaded_right = 0
	next_stop = 1
	in_order = 0
	for p in parcels:
		remove_item(p.id)
	parcels.clear()
	for z in zones.keys():
		if z.begins_with("shelf"):
			zones.erase(z)
	for c in depot.get_children():
		c.queue_free()
	# Van shelves and the depot conveyor float above the map while loading.
	add_box(Vector3(1.0, 0.01, 0.5), Color(0.2, 0.2, 0.22), Vector3(0, 0, 0), depot)
	add_label("Van shelves: stop 1 by the door", Vector3(0, 0.08, -0.22), 0.026, depot)
	for i in drops.size():
		var x := -0.36 + i * (0.72 / maxf(1, drops.size() - 1))
		var sp := depot.position + Vector3(x, 0, -0.08)
		add_box(Vector3(0.12, 0.012, 0.12), Color(0.45, 0.45, 0.47), Vector3(x, 0, -0.08), depot)
		add_label("Stop %d" % (i + 1), Vector3(x, 0.05, -0.15), 0.02, depot)
		zones["shelf%d" % (i + 1)] = {"pos": Vector3(sp.x, 0, sp.z), "radius": 0.07, "node": null, "data": {"stop": i + 1}}
	var order := range(1, drops.size() + 1)
	order.shuffle()
	for k in order.size():
		_pn += 1
		var stop: int = order[k]
		var n := Node3D.new()
		world_root.add_child(n)
		add_box(Vector3(0.06, 0.04, 0.05), Color(0.62, 0.45, 0.28), Vector3.ZERO, n)
		var addr := "%d %s" % [100 + rng.randi_range(1, 89) * 2, pick(STREETS)]
		add_label("#%d  %s" % [stop, addr], Vector3(0, 0.06, 0), 0.015, n)
		n.position = DEPOT + Vector3(-0.36 + k * 0.12, 0, 0.14)
		var id := "parcel%d" % _pn
		add_item(id, n, true, {"stop": stop, "addr": addr})
		parcels.append({"id": id, "stop": stop})
		drops[stop - 1]["addr"] = addr
		drops[stop - 1]["label"] = add_label(str(stop), drops[stop - 1].pos + Vector3(0, 0.09, 0), 0.025)
	set_camera(DEPOT + Vector3(0, 1.0, 0.75), DEPOT + Vector3(0, 0.0, -0.05))
	scooter.visible = false
	set_hint("Load the van: put each parcel on the shelf for its stop number.")


func _on_drop(id: String, zone: String) -> bool:
	if phase != "load" or not items.has(id) or not zone.begins_with("shelf"):
		return false
	if int(zones[zone].data.stop) == int(items[id].data.stop):
		loaded_right += 1
	items[id].node.position = zones[zone].pos + Vector3(0, 0.012, 0)
	items[id].draggable = false
	zones.erase(zone)
	if parcels.all(func(p): return not items[p.id].draggable):
		_start_drive()
	return true


func _start_drive() -> void:
	phase = "drive"
	for p in parcels:
		items[p.id].node.visible = false
	scooter.visible = true
	set_camera(Vector3(0, 1.75, 0.55), Vector3(0, 0, -0.02))
	round_time = 0.0
	set_hint("Drive the route with WASD. Stop 1: %s" % drops[0].get("addr", ""))


func _phys_process(delta: float) -> void:
	if phase == "drive":
		super._phys_process(delta)


func _check_drops() -> void:
	if phase != "drive":
		return
	var left := 0
	for i in drops.size():
		var d: Dictionary = drops[i]
		if not d.done and scooter.position.distance_to(d.pos) < 0.05:
			d.done = true
			d.node.visible = false
			if d.has("label"):
				d.label.visible = false
			if i + 1 == next_stop:
				in_order += 1
			next_stop = i + 2
			if next_stop <= drops.size():
				set_hint("Next, stop %d: %s" % [next_stop, drops[next_stop - 1].get("addr", "")])
		if not d.done:
			left += 1
	if left == 0 and not drops.is_empty() and not _waiting_next:
		var load_score := float(loaded_right) / drops.size()
		var order_score := float(in_order) / drops.size()
		finish_round((load_score * 0.3 + order_score * 0.3 + 0.4 * time_factor(par)),
			"%d/%d loaded right, %d/%d in order, %.0f s" % [loaded_right, drops.size(), in_order, drops.size(), round_time])


func simulate_round(perfect: bool) -> float:
	var before := scores.size()
	for p in parcels.duplicate():
		var st: int = p.stop if perfect else (p.stop % drops.size()) + 1
		if zones.has("shelf%d" % st):
			move_item_to_zone(p.id, "shelf%d" % st)
		else:
			for z in zones.keys():
				if z.begins_with("shelf"):
					move_item_to_zone(p.id, z)
					break
	round_time = par * (0.8 if perfect else 4.0)
	var idx := range(drops.size())
	if not perfect:
		idx.reverse()
	for i in idx:
		scooter.position = drops[i].pos
		_check_drops()
	var s: float = scores[before] if scores.size() > before else 0.0
	_start_round()
	return s
