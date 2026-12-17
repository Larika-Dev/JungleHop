extends PhysicalMinigame
## Fast-food line: read the ticket, cook patties on the flat-top, build the
## sandwich on the tray in the ticket's order, add fries and a filled drink,
## then slap the ticket on the pass to serve.

const LAYERS := {
	"bun_bottom": ["Bottom bun", Color(0.82, 0.6, 0.32), 0.018],
	"patty": ["Patty", Color(0.36, 0.2, 0.12), 0.016],
	"cheese": ["Cheese", Color(0.98, 0.78, 0.2), 0.004],
	"lettuce": ["Lettuce", Color(0.42, 0.7, 0.3), 0.006],
	"tomato": ["Tomato", Color(0.85, 0.2, 0.15), 0.006],
	"onion": ["Onion", Color(0.92, 0.88, 0.95), 0.005],
	"pickles": ["Pickles", Color(0.45, 0.55, 0.2), 0.004],
	"bun_top": ["Top bun", Color(0.85, 0.62, 0.32), 0.026],
}
const TOPPINGS := ["cheese", "lettuce", "tomato", "onion", "pickles"]
const MENU := ["Summit Burger", "Ridge Double", "Billram Stack", "Quad Classic", "Late Night Melt"]
const COOK_MIN := 4.0
const COOK_MAX := 7.5
const RAW := Color(0.78, 0.38, 0.38)

var ticket: Dictionary = {}   # {name, layers:[...], fries:bool, drink:String}
var stack: Array = []         # [{layer, cook}]
var fries_on := false
var drink_on := ""
var drink_fill := 0.0
var cooking: Dictionary = {}  # item id -> seconds on grill
var stack_root: Node3D
var ticket_label: Label3D
var _patty_quality: Array = []


func _setup() -> void:
	set_camera(Vector3(0, 1.05, 0.8), Vector3(0, 0, -0.08))
	WorkplaceSet.counter(self, "kitchen", Vector2(1.6, 0.95))
	add_box(Vector3(1.6, 0.03, 0.95), Color(0.62, 0.64, 0.65), Vector3(0, -0.03, 0))  # steel counter
	add_box(Vector3(0.42, 0.02, 0.3), Color(0.15, 0.15, 0.16), Vector3(-0.5, 0, -0.22))  # flat-top
	add_label("Grill", Vector3(-0.5, 0.06, -0.38), 0.03)
	add_zone("grill", Vector3(-0.5, 0, -0.22), 0.2)
	add_box(Vector3(0.34, 0.01, 0.26), Color(0.72, 0.18, 0.15), Vector3(0.05, 0, 0.12))  # tray
	add_label("Tray", Vector3(0.05, 0.05, 0.28), 0.03)
	add_zone("tray", Vector3(0.05, 0, 0.12), 0.16)
	add_box(Vector3(0.3, 0.12, 0.2), Color(0.55, 0.56, 0.58), Vector3(0.52, 0, -0.25))  # soda tower
	add_label("Soda", Vector3(0.52, 0.2, -0.25), 0.03)
	add_zone("soda", Vector3(0.52, 0, -0.12), 0.08)
	add_box(Vector3(0.5, 0.02, 0.12), Color(0.85, 0.85, 0.82), Vector3(0.05, 0.12, -0.45))  # pass shelf
	add_label("Pass (drop the ticket here to serve)", Vector3(0.05, 0.2, -0.45), 0.024)
	add_zone("pass", Vector3(0.05, 0, -0.4), 0.12)
	add_zone("trash", Vector3(0.68, 0, 0.32), 0.07, {}, Color(0.2, 0.2, 0.2, 1))
	add_label("Trash", Vector3(0.68, 0.04, 0.32), 0.022)
	stack_root = Node3D.new()
	stack_root.position = Vector3(0.05, 0.01, 0.12)
	world_root.add_child(stack_root)
	ticket_label = add_label("", Vector3(-0.45, 0.36, -0.45), 0.024, null, Color(1, 0.95, 0.75))
	var bins := ["bun_bottom", "patty", "cheese", "lettuce", "tomato", "onion", "pickles", "bun_top"]
	for i in bins.size():
		var x := -0.66 + i * 0.13
		var key: String = bins[i]
		add_box(Vector3(0.11, 0.015, 0.1), Color(0.3, 0.3, 0.32), Vector3(x, 0, 0.36))
		add_label(LAYERS[key][0], Vector3(x, 0.06, 0.42), 0.017)
		add_source(key, Vector3(x, 0.015, 0.36), _maker(key), {"layer": key})
	add_source("fries", Vector3(-0.32, 0.0, 0.16), func(): return _box_node(Vector3(0.06, 0.08, 0.04), Color(0.9, 0.2, 0.15)), {"side": "fries"})
	add_label("Fries", Vector3(-0.32, 0.12, 0.2), 0.02)
	for k in 2:
		var size: String = ["Small", "Large"][k]
		add_source("cup_" + size, Vector3(0.36 + k * 0.1, 0.0, 0.05), func(): return _cup_node(0.025 + k * 0.008), {"cup": size})
		add_label("%s cup" % size, Vector3(0.36 + k * 0.1, 0.12, 0.09), 0.018)


func _maker(key: String) -> Callable:
	return func():
		var c: Color = RAW if key == "patty" else LAYERS[key][1]
		return _box_node(Vector3(0.09, LAYERS[key][2], 0.09), c)


func _box_node(size: Vector3, c: Color) -> Node3D:
	var n := Node3D.new()
	world_root.add_child(n)
	add_box(size, c, Vector3.ZERO, n)
	return n


func _cup_node(r: float) -> Node3D:
	var n := Node3D.new()
	world_root.add_child(n)
	add_cylinder(r, 0.08, Color(0.95, 0.95, 0.95), Vector3.ZERO, n, r * 1.2)
	return n


func _new_round() -> void:
	for c in stack_root.get_children():
		c.queue_free()
	stack.clear()
	_patty_quality.clear()
	fries_on = false
	drink_on = ""
	drink_fill = 0.0
	for id in items.keys():
		if not items[id].data.has("_source") and (items[id].data.has("layer") or items[id].data.has("cup") or items[id].data.has("side")):
			remove_item(id)
	cooking.clear()
	var layers := ["bun_bottom"]
	var patties := 1 + (1 if rng.randf() < 0.3 + difficulty * 0.4 else 0)
	var tops := TOPPINGS.duplicate()
	var n_top := 1 + rng.randi_range(0, 1 + int(difficulty * 2))
	for i in patties:
		layers.append("patty")
		if i == 0 and rng.randf() < 0.6:
			layers.append("cheese")
			tops.erase("cheese")
	for i in n_top:
		var t: String = pick(tops)
		tops.erase(t)
		layers.append(t)
	layers.append("bun_top")
	ticket = {"name": pick(MENU), "layers": layers, "fries": rng.randf() < 0.65,
		"drink": pick(["", "Small", "Large"]) if rng.randf() < 0.8 else "", "customer": person_name()}
	var lines := PackedStringArray()
	for i in range(layers.size() - 1, -1, -1):
		lines.append(LAYERS[layers[i]][0])
	ticket_label.text = "#%d %s for %s\n%s\n%s%s" % [round_index, ticket.name, first_name(ticket.customer), "\n".join(lines),
		"+ Fries\n" if ticket.fries else "", ("+ %s soda" % ticket.drink) if ticket.drink != "" else ""]
	set_hint("Cook patties on the grill (pink -> brown, don't burn them), stack top to bottom as listed, then drop the ticket on the pass.")
	_spawn_ticket()


func _spawn_ticket() -> void:
	var n := Node3D.new()
	world_root.add_child(n)
	add_box(Vector3(0.07, 0.003, 0.1), Color(1, 1, 0.94), Vector3.ZERO, n)
	add_label("TICKET", Vector3(0, 0.02, 0), 0.016, n, Color(0.2, 0.2, 0.2))
	n.position = Vector3(-0.2, 0, -0.3)
	add_item("ticket", n, true, {"ticket": true})


func _on_drop(id: String, zone: String) -> bool:
	if not items.has(id):
		return false
	var d: Dictionary = items[id].data
	if zone == "trash" and not d.has("ticket"):
		remove_item(id)
		return true
	if d.has("ticket"):
		if zone == "pass":
			_serve()
			return true
		return false
	if d.has("layer"):
		if zone == "grill" and d.layer == "patty":
			cooking[id] = float(cooking.get(id, 0.0))
			return true
		if zone == "tray":
			var cook := float(cooking.get(id, -1.0))
			cooking.erase(id)
			_add_layer(d.layer, cook)
			remove_item(id)
			return true
		cooking.erase(id)
		return false
	if d.has("side") and zone == "tray":
		fries_on = true
		items[id].node.position = Vector3(-0.08, 0, 0.18)
		items[id].draggable = false
		return true
	if d.has("cup"):
		if zone == "tray":
			drink_on = d.cup if float(d.get("fill", 0.0)) >= 0.9 else d.cup + " (empty)"
			items[id].node.position = Vector3(0.18, 0, 0.18)
			items[id].draggable = false
			return true
		return zone == "soda"
	return false


func _on_hover(id: String, zone: String, delta: float) -> void:
	if zone == "soda" and items.has(id) and items[id].data.has("cup"):
		items[id].data.fill = minf(1.0, float(items[id].data.get("fill", 0.0)) + delta / 1.2)


func _add_layer(layer: String, cook: float) -> void:
	var h := 0.0
	for s in stack:
		h += LAYERS[s.layer][2]
	var c: Color = LAYERS[layer][1]
	if layer == "patty":
		c = _patty_color(maxf(cook, 0.0))
		_patty_quality.append(_doneness_score(cook))
	add_box(Vector3(0.09, LAYERS[layer][2], 0.09), c, Vector3(0, h, 0), stack_root)
	stack.append({"layer": layer, "cook": cook})


func _patty_color(t: float) -> Color:
	if t < COOK_MIN:
		return RAW.lerp(LAYERS.patty[1], t / COOK_MIN)
	if t <= COOK_MAX:
		return LAYERS.patty[1]
	return LAYERS.patty[1].lerp(Color(0.08, 0.06, 0.05), clampf((t - COOK_MAX) / 4.0, 0.0, 1.0))


func _doneness_score(t: float) -> float:
	if t < 0.0:
		return 0.0  # never cooked
	if t < COOK_MIN:
		return clampf(t / COOK_MIN, 0.0, 1.0) * 0.4
	if t <= COOK_MAX:
		return 1.0
	return clampf(1.0 - (t - COOK_MAX) / 4.0, 0.1, 1.0)


func _phys_process(delta: float) -> void:
	for id in cooking.keys():
		if not items.has(id):
			cooking.erase(id)
			continue
		if held == id:
			continue
		cooking[id] = float(cooking[id]) + delta
		items[id].node.get_child(0).material_override = mat(_patty_color(cooking[id]))


func advance_grill(seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		_phys_process(0.1)
		t += 0.1


func _serve() -> void:
	remove_item("ticket")
	var want: Array = ticket.layers
	var got: Array = stack.map(func(s): return s.layer)
	var match_n := 0
	for i in mini(want.size(), got.size()):
		if want[i] == got[i]:
			match_n += 1
	var order := float(match_n) / maxf(want.size(), got.size())
	var cook := 1.0
	for q in _patty_quality:
		cook = minf(cook, q)
	if _patty_quality.is_empty():
		cook = 0.0
	var sides := 1.0
	if fries_on != bool(ticket.fries):
		sides -= 0.5
	if drink_on != String(ticket.drink):
		sides -= 0.5
	var score := (order * 0.55 + cook * 0.3 + maxf(sides, 0.0) * 0.15) * time_factor(18.0 + want.size() * 2.0)
	var note := "%s: %d/%d layers right%s" % [first_name(ticket.customer), match_n, want.size(), "" if cook >= 0.99 else ", patty " + ("raw" if cook < 0.5 else "off")]
	finish_round(score, note)


func simulate_round(perfect: bool) -> float:
	var before := scores.size()
	var want: Array = ticket.layers.duplicate()
	if not perfect:
		want.reverse()
		want.pop_back()
	for layer in want:
		if layer == "patty":
			var pid := source_item("patty")
			move_item_to_zone(pid, "grill")
			advance_grill(5.5 if perfect else 1.0)
			move_item_to_zone(pid, "tray")
		else:
			take_to_zone(layer, "tray")
	if perfect:
		if ticket.fries:
			take_to_zone("fries", "tray")
		if ticket.drink != "":
			var cup := source_item("cup_" + String(ticket.drink))
			hold_over(cup, "soda", 1.5)
			release()
			move_item_to_zone(cup, "tray")
	move_item_to_zone("ticket", "pass")
	var s: float = scores[before] if scores.size() > before else 0.0
	_start_round()
	return s
