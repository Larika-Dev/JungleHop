extends PhysicalMinigame
## Warehouse pick-and-pack: read the pick list, take each SKU from its bin
## into the tote, pack the tote into the smallest box it fits, then push the
## box onto the outbound lane for the order's region.

const BINS_X := 4
const BINS_Z := 3
const PRODUCTS := [["Phone case", 1], ["Water bottle", 2], ["Hoodie", 3], ["Desk lamp", 4], ["Sneakers", 4], ["Notebooks", 1],
	["Headphones", 2], ["Coffee beans", 2], ["Board game", 3], ["Blender", 6], ["Throw pillow", 4], ["Charger", 1]]
const BOXES := [["Small", 4], ["Medium", 8], ["Large", 14]]
const REGIONS := ["Carrburg", "Hamilton", "Campus", "Northside"]

var bin_of: Dictionary = {}   # product -> bin label
var pick_list: Array = []     # products
var tote: Array = []
var region := ""
var packed_box := ""
var phase := "pick"
var list_label: Label3D
var tote_label: Label3D


func _setup() -> void:
	set_camera(Vector3(0, 1.25, 0.85), Vector3(0, 0, -0.1))
	WorkplaceSet.ground(self, Color("#8A8780"), Color("#2F3133"), 0.45)  # warehouse slab
	add_box(Vector3(1.8, 0.01, 1.2), Color(0.62, 0.61, 0.58), Vector3(0, -0.01, 0))  # SEALED_CONCRETE
	var labels := []
	for r in BINS_Z:
		for c in BINS_X:
			labels.append("%s%d" % [char(65 + r), c + 1])
	var prods := PRODUCTS.duplicate()
	for i in labels.size():
		var lab: String = labels[i]
		var p: Array = prods[i]
		bin_of[p[0]] = lab
		var pos := Vector3(-0.72 + (i % BINS_X) * 0.17, 0, -0.42 + (i / BINS_X) * 0.15)
		add_box(Vector3(0.15, 0.03, 0.13), Color(0.2, 0.35, 0.6), pos)
		add_label(lab, pos + Vector3(-0.05, 0.06, -0.05), 0.02)
		add_source("bin_" + lab, pos + Vector3(0, 0.03, 0.01), _product_maker(p[0], p[1]), {"product": p[0], "vol": p[1]})
	add_box(Vector3(0.22, 0.08, 0.16), Color(0.85, 0.55, 0.15), Vector3(0.25, 0, 0.0))
	add_label("Tote", Vector3(0.25, 0.14, 0.0), 0.024)
	add_zone("tote", Vector3(0.25, 0, 0.0), 0.11)
	tote_label = add_label("", Vector3(0.25, 0.22, 0.0), 0.016)
	for b in BOXES.size():
		var pos := Vector3(0.6, 0, -0.36 + b * 0.16)
		add_box(Vector3(0.1 + b * 0.03, 0.02, 0.1), Color(0.65, 0.5, 0.32), pos)
		add_label("%s box" % BOXES[b][0], pos + Vector3(0, 0.05, 0.05), 0.018)
		add_zone("box_" + BOXES[b][0], pos, 0.07)
	for i in REGIONS.size():
		var pos := Vector3(-0.6 + i * 0.32, 0, 0.42)
		add_box(Vector3(0.28, 0.01, 0.12), Color(0.15, 0.15, 0.15), pos)
		add_label("Lane: " + REGIONS[i], pos + Vector3(0, 0.05, 0.07), 0.018)
		add_zone("lane_" + REGIONS[i], pos, 0.12)
	list_label = add_label("", Vector3(0.62, 0.42, -0.35), 0.02, null, Color(1, 1, 0.85))


func _product_maker(name: String, vol: int) -> Callable:
	return func():
		var n := Node3D.new()
		world_root.add_child(n)
		var s := 0.03 + vol * 0.006
		add_box(Vector3(s, s * 0.7, s), Color(0.8, 0.75, 0.62), Vector3.ZERO, n)
		add_label(name, Vector3(0, 0.05, 0), 0.013, n)
		return n


func _new_round() -> void:
	for id in items.keys():
		if not items[id].data.has("_source"):
			remove_item(id)
	tote.clear()
	packed_box = ""
	phase = "pick"
	pick_list.clear()
	var n := 2 + int(difficulty * 2) + rng.randi_range(0, 1)
	for i in n:
		pick_list.append(pick(PRODUCTS)[0])
	region = pick(REGIONS)
	var lines := PackedStringArray()
	for p in pick_list:
		lines.append("%s  ->  bin %s" % [p, bin_of[p]])
	list_label.text = "ORDER %d  ·  ship to %s\n%s" % [10400 + round_index, region, "\n".join(lines)]
	tote_label.text = ""
	set_hint("Pick every line into the tote, pack it in the smallest box it fits, then send the box down the %s lane." % region)


func _vol(list: Array) -> int:
	var v := 0
	for p in list:
		for q in PRODUCTS:
			if q[0] == p:
				v += int(q[1])
	return v


func right_box(list: Array) -> String:
	var v := _vol(list)
	for b in BOXES:
		if v <= int(b[1]):
			return b[0]
	return BOXES[-1][0]


func _on_drop(id: String, zone: String) -> bool:
	if not items.has(id):
		return false
	var d: Dictionary = items[id].data
	if d.has("product") and zone == "tote" and phase == "pick":
		tote.append(d.product)
		remove_item(id)
		tote_label.text = "%d items" % tote.size()
		if tote.size() >= pick_list.size():
			_make_tote_item()
		return true
	if d.has("tote") and zone.begins_with("box_"):
		packed_box = zone.substr(4)
		remove_item(id)
		_make_box_item()
		return true
	if d.has("box") and zone.begins_with("lane_"):
		remove_item(id)
		_finish(zone.substr(5))
		return true
	return false


func _make_tote_item() -> void:
	phase = "pack"
	var n := Node3D.new()
	world_root.add_child(n)
	add_box(Vector3(0.12, 0.05, 0.09), Color(0.9, 0.6, 0.2), Vector3.ZERO, n)
	add_label("Packed tote", Vector3(0, 0.07, 0), 0.016, n)
	n.position = Vector3(0.25, 0.0, 0.14)
	add_item("tote_full", n, true, {"tote": true})


func _make_box_item() -> void:
	phase = "ship"
	var n := Node3D.new()
	world_root.add_child(n)
	add_box(Vector3(0.1, 0.07, 0.1), Color(0.7, 0.55, 0.35), Vector3.ZERO, n)
	add_label("%s box  ->  %s" % [packed_box, region], Vector3(0, 0.09, 0), 0.015, n)
	n.position = Vector3(0.45, 0, 0.2)
	add_item("box_out", n, true, {"box": true})


func _finish(lane: String) -> void:
	var want := pick_list.duplicate()
	var hits := 0
	for p in tote:
		if want.has(p):
			want.erase(p)
			hits += 1
	var pick_score := float(hits) / maxf(pick_list.size(), tote.size())
	var box_score := 1.0 if packed_box == right_box(pick_list) else 0.4 if BOXES.map(func(b): return b[0]).find(packed_box) > BOXES.map(func(b): return b[0]).find(right_box(pick_list)) else 0.0
	var lane_score := 1.0 if lane == region else 0.0
	var s := (pick_score * 0.5 + box_score * 0.2 + lane_score * 0.3) * time_factor(8.0 + pick_list.size() * 3.5)
	finish_round(s, "%d/%d picked, %s box, %s lane" % [hits, pick_list.size(), packed_box, lane])


func simulate_round(perfect: bool) -> float:
	var before := scores.size()
	for p in pick_list.duplicate():
		var prod: String = p if perfect else PRODUCTS[(PRODUCTS.map(func(x): return x[0]).find(p) + 1) % PRODUCTS.size()][0]
		take_to_zone("bin_" + bin_of[prod], "tote")
	move_item_to_zone("tote_full", "box_" + (right_box(pick_list) if perfect else "Small" if right_box(pick_list) != "Small" else "Large"))
	move_item_to_zone("box_out", "lane_" + (region if perfect else REGIONS[(REGIONS.find(region) + 1) % REGIONS.size()]))
	var s: float = scores[before] if scores.size() > before else 0.0
	_start_round()
	return s
