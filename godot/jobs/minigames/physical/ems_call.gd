extends PhysicalMinigame
## EMS call: the patient is on the cot with a monitor beside them. Read the
## report and vitals, then put the right equipment on the right part of the
## body in priority order: airway and breathing first, then major bleeding,
## then circulation, then everything else. Finish by loading for transport.

const GEAR := {
	"bvm": ["Bag-valve mask", Color(0.3, 0.6, 0.9)],
	"oxygen": ["O2 mask", Color(0.55, 0.85, 0.6)],
	"tourniquet": ["Tourniquet", Color(0.15, 0.15, 0.15)],
	"aed": ["AED pads", Color(0.95, 0.75, 0.2)],
	"collar": ["C-collar", Color(0.95, 0.55, 0.2)],
	"splint": ["Splint", Color(0.6, 0.6, 0.65)],
	"dressing": ["Burn dressing", Color(0.95, 0.95, 0.95)],
	"glucose": ["Oral glucose", Color(0.85, 0.3, 0.6)],
}
const SITES := {"airway": Vector3(0, 0, -0.34), "head": Vector3(0, 0, -0.27), "chest": Vector3(0, 0, -0.12),
	"left_arm": Vector3(-0.15, 0, -0.08), "right_arm": Vector3(0.15, 0, -0.08), "left_leg": Vector3(-0.06, 0, 0.18), "right_leg": Vector3(0.06, 0, 0.18)}
## problem id -> [gear, site or "" for a chosen limb, priority (lower first), report text, vitals hint]
const PROBLEMS := {
	"apnea": ["bvm", "airway", 0, "not breathing", "RR 0, SpO2 78%"],
	"hypoxia": ["oxygen", "airway", 1, "short of breath", "RR 28, SpO2 86%"],
	"bleed": ["tourniquet", "", 2, "bleeding heavily from the %s", "HR 128, BP 88/50"],
	"arrest": ["aed", "chest", 3, "no pulse", "HR 0, VF on monitor"],
	"neck": ["collar", "head", 4, "fell and has neck pain", "alert, neck tender"],
	"fracture": ["splint", "", 5, "has a deformed %s", "swelling, pulse present"],
	"burn": ["dressing", "", 6, "has a burn on the %s", "pain 8/10"],
	"hypoglycemia": ["glucose", "airway", 7, "is diabetic and confused", "glucose 42 mg/dL"],
}
const LIMBS := ["left_arm", "right_arm", "left_leg", "right_leg"]

var needs: Array = []     # [{problem, gear, site, prio, done}]
var applied: Array = []   # order of correct treatments by priority
var wrong := 0
var report: Label3D
var monitor: Label3D
var patient := ""


func _setup() -> void:
	set_camera(Vector3(0, 1.2, 0.75), Vector3(0, 0, -0.08))
	WorkplaceSet.ground(self, Color("#9DA3A8"), Color("#2A2E33"), 0.3)  # ambulance bay concrete
	add_box(Vector3(1.8, 0.01, 1.2), Color(0.85, 0.86, 0.84), Vector3(0, -0.01, 0))
	add_box(Vector3(0.36, 0.02, 0.86), Color(0.25, 0.3, 0.38), Vector3(0, 0, -0.06))  # cot
	add_box(Vector3(0.12, 0.03, 0.12), Color(0.85, 0.7, 0.6), SITES.head)  # head
	add_box(Vector3(0.22, 0.03, 0.28), Color(0.2, 0.35, 0.55), SITES.chest + Vector3(0, 0, 0.05))  # torso
	for l in LIMBS:
		add_box(Vector3(0.06, 0.025, 0.24), Color(0.2, 0.35, 0.55) if l.ends_with("arm") else Color(0.18, 0.2, 0.25), SITES[l])
	for s in SITES:
		add_zone(s, SITES[s], 0.06)
	add_box(Vector3(0.1, 0.02, 0.06), Color(0.6, 0.6, 0.6), Vector3(0.0, 0, 0.42))
	add_label("Load for transport", Vector3(0, 0.06, 0.46), 0.02)
	add_zone("transport", Vector3(0, 0, 0.42), 0.06)
	var keys := GEAR.keys()
	for i in keys.size():
		var g: String = keys[i]
		var pos := Vector3(-0.72 + (i % 2) * 0.14, 0, -0.38 + (i / 2) * 0.17)
		add_box(Vector3(0.12, 0.01, 0.12), Color(0.35, 0.35, 0.38), pos)
		add_label(GEAR[g][0], pos + Vector3(0, 0.06, 0.06), 0.015)
		add_source("gear_" + g, pos + Vector3(0, 0.01, 0), _gear_maker(g), {"gear": g})
	monitor = add_label("", Vector3(0.55, 0.3, -0.3), 0.024, null, Color(0.5, 1, 0.6))
	report = add_label("", Vector3(0.55, 0.15, 0.1), 0.02, null, Color(1, 1, 0.85))


func _gear_maker(g: String) -> Callable:
	return func():
		var n := Node3D.new()
		world_root.add_child(n)
		add_box(Vector3(0.05, 0.02, 0.05), GEAR[g][1], Vector3.ZERO, n)
		return n


func _new_round() -> void:
	for id in items.keys():
		if not items[id].data.has("_source"):
			remove_item(id)
	needs.clear()
	applied.clear()
	wrong = 0
	patient = person_name()
	var pool := PROBLEMS.keys()
	var n := 1 + int(difficulty * 1.5) + rng.randi_range(0, 1)
	var lines := PackedStringArray()
	var vit := PackedStringArray()
	for k in n:
		if pool.is_empty():
			break
		var p: String = pick(pool)
		pool.erase(p)
		if p == "apnea":
			pool.erase("hypoxia")
		if p == "hypoxia":
			pool.erase("apnea")
		var d: Array = PROBLEMS[p]
		var site: String = d[1] if d[1] != "" else pick(LIMBS)
		needs.append({"problem": p, "gear": d[0], "site": site, "prio": d[2], "done": false})
		lines.append(String(d[3]) % site.replace("_", " ") if String(d[3]).contains("%s") else String(d[3]))
		vit.append(d[4])
	report.text = "Dispatch: %s, %d,\n%s." % [patient, rng.randi_range(19, 84), ", and ".join(lines)]
	monitor.text = "\n".join(vit)
	set_hint("Treat in priority order: airway/breathing, bleeding, circulation, the rest. Then load the patient.")
	_spawn_cot_handle()


func _spawn_cot_handle() -> void:
	var n := Node3D.new()
	world_root.add_child(n)
	add_box(Vector3(0.14, 0.02, 0.03), Color(0.9, 0.2, 0.2), Vector3.ZERO, n)
	add_label("Cot handle", Vector3(0, 0.04, 0), 0.015, n)
	n.position = Vector3(0.3, 0, 0.36)
	add_item("cot", n, true, {"cot": true})


func _on_drop(id: String, zone: String) -> bool:
	if not items.has(id):
		return false
	var d: Dictionary = items[id].data
	if d.has("cot"):
		if zone == "transport":
			remove_item(id)
			_finish()
			return true
		return false
	if not d.has("gear") or zone == "" or zone == "transport":
		return false
	for nd in needs:
		if not nd.done and nd.gear == d.gear and nd.site == zone:
			nd.done = true
			applied.append(nd.prio)
			items[id].draggable = false
			return true
	wrong += 1
	remove_item(id)
	return true


func _finish() -> void:
	var done := needs.filter(func(n): return n.done).size()
	var treat := float(done) / maxf(1, needs.size())
	var in_order := 1.0
	for i in range(1, applied.size()):
		if applied[i] < applied[i - 1]:
			in_order -= 0.35
	var s := (treat * 0.6 + clampf(in_order, 0.0, 1.0) * 0.25 + 0.15) - 0.12 * wrong
	finish_round(clampf(s, 0.0, 1.0) * time_factor(10.0 + needs.size() * 5.0), "%d/%d treated%s" % [done, needs.size(), "" if in_order >= 1.0 else ", out of order"])


func simulate_round(perfect: bool) -> float:
	var before := scores.size()
	var order := needs.duplicate()
	order.sort_custom(func(a, b): return a.prio < b.prio if perfect else a.prio > b.prio)
	for nd in order:
		var site: String = nd.site if perfect else ("chest" if nd.site != "chest" else "head")
		take_to_zone("gear_" + nd.gear, site)
	move_item_to_zone("cot", "transport")
	var s: float = scores[before] if scores.size() > before else 0.0
	_start_round()
	return s
