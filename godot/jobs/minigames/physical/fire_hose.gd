extends PhysicalMinigame
## Fire Rescue: a building front with burning windows. Hold the nozzle over a
## fire to knock it down (fires grow and spread to neighbours while you work),
## and swing the ladder to any window where someone is waving for help.

const COLS := 5
const ROWS := 3
const KNOCKDOWN := 1.2       # seconds of water to put out a full fire
const SPREAD_AT := 0.85      # intensity at which a fire spreads
const RESCUE_TIME := 0.9

var fire: Array = []         # intensity 0..1 per window
var burned: Array = []       # seconds each window burned at full intensity
var trapped: Array = []      # windows with a person
var rescued := 0
var lost := 0
var window_nodes: Array = []
var flame_nodes: Array = []
var people_nodes: Dictionary = {}
var time_limit := 45.0


func _setup() -> void:
	set_camera(Vector3(0, 0.95, 0.95), Vector3(0, 0.0, -0.15))
	WorkplaceSet.ground(self, Color("#3A3B3D"), Color("#1E2024"))  # ASPHALT_PATCH street
	add_box(Vector3(1.8, 0.01, 1.2), Color(0.29, 0.29, 0.3), Vector3(0, -0.01, 0))
	add_box(Vector3(1.2, 0.02, 0.62), Color(0.61, 0.31, 0.22), Vector3(0, 0, -0.18))  # facade laid flat (BRICK)
	for r in ROWS:
		for c in COLS:
			var i := r * COLS + c
			var p := _win_pos(i)
			window_nodes.append(add_box(Vector3(0.14, 0.004, 0.11), Color(0.15, 0.17, 0.2), p))
			var fl := add_cylinder(0.045, 0.01, Color(1, 0.45, 0.05), p + Vector3(0, 0.005, 0))
			flame_nodes.append(fl)
			add_zone("w%d" % i, p, 0.07)
	add_item("nozzle", _tool_node(Color(0.75, 0.15, 0.12), "Nozzle"), true, {"tool": "nozzle"})
	items.nozzle.node.position = Vector3(-0.3, 0, 0.35)
	items.nozzle.home = items.nozzle.node.position
	add_item("ladder", _tool_node(Color(0.85, 0.85, 0.8), "Ladder"), true, {"tool": "ladder"})
	items.ladder.node.position = Vector3(0.3, 0, 0.35)
	items.ladder.home = items.ladder.node.position


func _win_pos(i: int) -> Vector3:
	return Vector3(-0.48 + (i % COLS) * 0.24, 0.02, -0.38 + (i / COLS) * 0.2)


func _tool_node(c: Color, label: String) -> Node3D:
	var n := Node3D.new()
	world_root.add_child(n)
	add_box(Vector3(0.05, 0.03, 0.1), c, Vector3.ZERO, n)
	add_label(label, Vector3(0, 0.06, 0), 0.018, n)
	return n


func _new_round() -> void:
	var n := COLS * ROWS
	fire.clear()
	burned.clear()
	for i in n:
		fire.append(0.0)
		burned.append(0.0)
	for id in people_nodes:
		people_nodes[id].queue_free()
	people_nodes.clear()
	trapped.clear()
	rescued = 0
	lost = 0
	var starts := 2 + int(difficulty * 2)
	for k in starts:
		fire[rng.randi_range(0, n - 1)] = 0.5 + rng.randf() * 0.3
	var people := 1 + int(difficulty * 1.5)
	for k in people:
		var w := rng.randi_range(0, n - 1)
		if not trapped.has(w):
			trapped.append(w)
			people_nodes[w] = add_label("HELP!", _win_pos(w) + Vector3(0, 0.07, 0), 0.02, null, Color(1, 1, 0.6))
	time_limit = 40.0 + 10.0 * (1.0 - difficulty)
	items.nozzle.node.position = items.nozzle.home
	items.ladder.node.position = items.ladder.home
	set_hint("Hold the nozzle over each fire until it's out. Drag the ladder to anyone yelling HELP. Fires spread!")
	_draw()


func _draw() -> void:
	for i in fire.size():
		var f: float = fire[i]
		flame_nodes[i].visible = f > 0.02
		flame_nodes[i].scale = Vector3.ONE * (0.5 + f)
		window_nodes[i].material_override = mat(Color(0.15, 0.17, 0.2).lerp(Color(0.08, 0.06, 0.05), clampf(burned[i] / 8.0, 0.0, 1.0)))


func _neighbours(i: int) -> Array:
	var out := []
	var r := i / COLS
	var c := i % COLS
	if c > 0: out.append(i - 1)
	if c < COLS - 1: out.append(i + 1)
	if r > 0: out.append(i - COLS)
	if r < ROWS - 1: out.append(i + COLS)
	return out


func step_fire(delta: float) -> void:
	var grow := (0.05 + 0.05 * difficulty) * delta
	var spreads := []
	for i in fire.size():
		if fire[i] <= 0.0:
			continue
		fire[i] = minf(1.0, fire[i] + grow)
		if fire[i] >= 0.999:
			burned[i] += delta
		if fire[i] >= SPREAD_AT and rng.randf() < 0.25 * delta:
			spreads.append(pick(_neighbours(i)))
	for j in spreads:
		if fire[j] <= 0.0:
			fire[j] = 0.25
	for w in trapped.duplicate():
		if burned[w] > 6.0:
			trapped.erase(w)
			lost += 1
			people_nodes[w].text = "..."
	_draw()
	if round_time > time_limit:
		_finish()


func _on_hover(id: String, zone: String, delta: float) -> void:
	if not zone.begins_with("w") or not items.has(id):
		return
	var i := int(zone.substr(1))
	if items[id].data.tool == "nozzle" and fire[i] > 0.0:
		fire[i] = maxf(0.0, fire[i] - delta / KNOCKDOWN)
		_draw()
		_check_done()
	elif items[id].data.tool == "ladder" and trapped.has(i):
		var d: Dictionary = items[id].data
		d.rescue = float(d.get("rescue", 0.0)) + delta
		if d.rescue >= RESCUE_TIME:
			d.rescue = 0.0
			trapped.erase(i)
			rescued += 1
			people_nodes[i].text = "safe"
			people_nodes[i].modulate = C_GOOD
			_check_done()


func _on_grab(id: String) -> void:
	items[id].data.rescue = 0.0


func _check_done() -> void:
	if trapped.is_empty() and fire.all(func(f): return f <= 0.0):
		_finish()


func _finish() -> void:
	if _waiting_next:
		return
	var total_burn := 0.0
	for b in burned:
		total_burn += minf(b, 8.0) / 8.0
	var saved_building := 1.0 - total_burn / fire.size() * 3.0
	var still_burning := fire.filter(func(f): return f > 0.0).size()
	saved_building -= still_burning * 0.12
	var people := float(rescued) / maxf(1.0, rescued + lost + trapped.size())
	var s := clampf(saved_building, 0.0, 1.0) * 0.55 + people * 0.45
	finish_round(s * time_factor(time_limit * 0.5), "%d rescued, %d fires left" % [rescued, still_burning])


func _phys_process(delta: float) -> void:
	if not _waiting_next:
		step_fire(delta)


func simulate_round(perfect: bool) -> float:
	var before := scores.size()
	if perfect:
		for w in trapped.duplicate():
			hold_over("ladder", "w%d" % w, RESCUE_TIME + 0.1)
			release()
		for i in fire.size():
			if fire[i] > 0.0:
				hold_over("nozzle", "w%d" % i, KNOCKDOWN + 0.1)
				release()
	else:
		step_fire(0.0)
		for i in fire.size():
			if fire[i] > 0.0:
				burned[i] = 8.0
				fire[i] = 1.0
		for w in trapped:
			burned[w] = 8.0
		step_fire(0.01)
		round_time = time_limit + 1.0
		_finish()
	var s: float = scores[before] if scores.size() > before else 0.0
	_start_round()
	return s
