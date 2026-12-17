extends PhysicalMinigame
## Research lab: follow the protocol card. Hold the pipette in a reagent tube
## to draw (the readout climbs in µL; let go at the volume the step asks for),
## then drop it on the right well of the plate to dispense. Wrong reagent,
## wrong well or a sloppy volume all count against the run.

const ROWS := ["A", "B", "C", "D"]
const COLS := 6
const REAGENTS := [["Buffer", Color(0.6, 0.8, 0.95)], ["Enzyme", Color(0.95, 0.75, 0.3)], ["Substrate", Color(0.6, 0.9, 0.55)], ["Stain", Color(0.75, 0.35, 0.85)]]
const DRAW_RATE := 40.0      # µL per second
const VOLUMES := [20, 40, 50, 75, 100]

var steps: Array = []        # {reagent, well, vol, done, err}
var step_i := 0
var loaded := ""
var drawn := 0.0
var readout: Label3D
var card: Label3D
var well_nodes: Dictionary = {}


func _setup() -> void:
	set_camera(Vector3(0, 1.0, 0.7), Vector3(0, 0, -0.08))
	WorkplaceSet.counter(self, "lab", Vector2(1.6, 1.0))
	add_box(Vector3(1.6, 0.02, 1.0), Color(0.2, 0.22, 0.24), Vector3(0, -0.02, 0))  # bench
	add_box(Vector3(0.62, 0.015, 0.44), Color(0.92, 0.92, 0.95), Vector3(0.12, 0, -0.08))  # plate
	for r in ROWS.size():
		for c in COLS:
			var w := "%s%d" % [ROWS[r], c + 1]
			var p := Vector3(-0.12 + c * 0.095, 0.015, -0.24 + r * 0.1)
			well_nodes[w] = add_cylinder(0.03, 0.004, Color(0.8, 0.82, 0.86), p)
			add_zone("well_" + w, p, 0.045)
		add_label(ROWS[r], Vector3(-0.2, 0.04, -0.24 + r * 0.1), 0.02)
	for c in COLS:
		add_label(str(c + 1), Vector3(-0.12 + c * 0.095, 0.04, -0.32), 0.02)
	for i in REAGENTS.size():
		var p := Vector3(-0.6, 0, -0.3 + i * 0.13)
		add_cylinder(0.03, 0.09, REAGENTS[i][1], p)
		add_label(REAGENTS[i][0], p + Vector3(0.0, 0.13, 0), 0.018)
		add_zone("tube_" + REAGENTS[i][0], p, 0.045)
	var pip := Node3D.new()
	world_root.add_child(pip)
	add_cylinder(0.012, 0.12, Color(0.9, 0.9, 0.92), Vector3.ZERO, pip, 0.004)
	add_item("pipette", pip, true, {"tool": true})
	items.pipette.node.position = Vector3(-0.35, 0, 0.3)
	items.pipette.home = items.pipette.node.position
	readout = add_label("", Vector3(-0.35, 0.2, 0.3), 0.026, null, Color(0.6, 1, 0.7))
	card = add_label("", Vector3(0.6, 0.3, 0.25), 0.019, null, Color(1, 1, 0.85))
	add_zone("waste", Vector3(-0.6, 0, 0.32), 0.05, {}, Color(0.4, 0.15, 0.15, 1))
	add_label("Waste", Vector3(-0.6, 0.04, 0.4), 0.018)


func _new_round() -> void:
	steps.clear()
	step_i = 0
	loaded = ""
	drawn = 0.0
	for w in well_nodes:
		well_nodes[w].material_override = mat(Color(0.8, 0.82, 0.86))
	var n := 2 + int(difficulty * 2)
	var used := []
	for i in n:
		var w := "%s%d" % [pick(ROWS), rng.randi_range(1, COLS)]
		while used.has(w):
			w = "%s%d" % [pick(ROWS), rng.randi_range(1, COLS)]
		used.append(w)
		steps.append({"reagent": pick(REAGENTS)[0], "well": w, "vol": pick(VOLUMES), "done": false, "err": 0.0, "ok": false})
	_update_card()
	items.pipette.node.position = items.pipette.home
	set_hint("Hold the pipette in the tube to draw, let go at the volume, then drop it on the well. Waste empties it.")


func _update_card() -> void:
	var s := "PROTOCOL  run %d\n" % round_index
	for i in steps.size():
		var st: Dictionary = steps[i]
		s += "%s %d. %d µL %s -> %s\n" % ["✓" if st.done else ">" if i == step_i else " ", i + 1, st.vol, st.reagent, st.well]
	card.text = s
	readout.text = "%s %.0f µL" % [loaded, drawn] if loaded != "" else "empty"


func _on_hover(id: String, zone: String, delta: float) -> void:
	if id != "pipette" or not zone.begins_with("tube_"):
		return
	var r := zone.substr(5)
	if loaded != "" and loaded != r:
		return  # still holding the other reagent: empty it first
	loaded = r
	drawn = minf(200.0, drawn + DRAW_RATE * delta)
	_update_card()


func _on_drop(id: String, zone: String) -> bool:
	if id != "pipette":
		return false
	if zone == "waste":
		loaded = ""
		drawn = 0.0
		_update_card()
		return false
	if zone.begins_with("well_") and loaded != "" and step_i < steps.size():
		var st: Dictionary = steps[step_i]
		var w := zone.substr(5)
		st.ok = (w == st.well and loaded == st.reagent)
		st.err = absf(drawn - float(st.vol)) / float(st.vol)
		st.done = true
		well_nodes[w].material_override = mat(REAGENTS.filter(func(x): return x[0] == loaded)[0][1])
		loaded = ""
		drawn = 0.0
		step_i += 1
		_update_card()
		if step_i >= steps.size():
			_finish()
	return false


func _finish() -> void:
	var total := 0.0
	var good := 0
	for st in steps:
		var v := 1.0 if st.err <= 0.05 else clampf(1.0 - (st.err - 0.05) * 2.0, 0.0, 1.0)
		if st.ok:
			good += 1
			total += 0.6 + 0.4 * v
	var s := total / steps.size()
	finish_round(s * time_factor(6.0 + steps.size() * 5.0), "%d/%d steps clean" % [good, steps.size()])


func simulate_round(perfect: bool) -> float:
	var before := scores.size()
	for st in steps.duplicate():
		var r: String = st.reagent if perfect else REAGENTS[(REAGENTS.map(func(x): return x[0]).find(st.reagent) + 1) % REAGENTS.size()][0]
		var secs := float(st.vol) / DRAW_RATE * (1.0 if perfect else 1.8)
		hold_over("pipette", "tube_" + r, secs, 0.025)
		release()
		move_item_to_zone("pipette", "well_" + st.well)
	var s: float = scores[before] if scores.size() > before else 0.0
	_start_round()
	return s
