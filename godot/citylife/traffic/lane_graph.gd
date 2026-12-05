## Driving lanes built from the road network (citylife/data/roads.json, exported
## from src/roads/network.ts). Every road between two intersections becomes two
## directed edges, one per direction, driven on the right. Intersections keep
## their signal flag; dead ends become their own vertices so cars can U-turn.
##
##   var g := LaneGraph.shared()
##   g.lane_point(edge, d)   -> Vector3 on the lane centre, d meters along the edge
##   g.nearest_lane(pos)     -> {edge, d, distance, limit_mps, heading, road}
class_name LaneGraph
extends RefCounted

const PATH := "res://citylife/data/roads.json"
const DRIVEN := ["hamilton", "main", "secondary", "campus"]
const PRIORITY := {"hamilton": 4, "main": 3, "secondary": 2, "campus": 1, "lane": 0}
const MERGE_DIST := 9.0

var ok := false
var roads := {}          # id -> {id, name, kind, lane_w, half, limit, len, step, pts: PackedVector3Array}
var vertices: Array = [] # {id, pos: Vector3, signal: bool, node: int, edges_out: [], roads: []}
var edges: Array = []    # {id, road, s0, s1, dir, from, to, len, limit}
var _grid := {}          # Vector2i(cell) -> [edge ids]
const CELL := 40.0

static var _shared: LaneGraph


static func shared() -> LaneGraph:
	if _shared == null:
		_shared = LaneGraph.new()
		_shared.load_data(PATH)
	return _shared


func load_data(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (d is Dictionary):
		return false
	for r in d.roads:
		if not (str(r.kind) in DRIVEN):
			continue
		var pts := PackedVector3Array()
		for p in r.pts:
			pts.append(Vector3(p[0], p[1], p[2]))
		roads[str(r.id)] = {"id": str(r.id), "name": str(r.name), "kind": str(r.kind), "lane_w": float(r.lane_w),
			"half": float(r.half), "limit": float(r.limit_mps), "len": float(r.length),
			"step": float(r.length) / maxf(1.0, float(pts.size() - 1)), "pts": pts}
	# Stations along each road: intersections, plus the two ends.
	var stations := {}   # road -> Array of [s, vertex]
	for n in d.nodes:
		var arm_roads := {}
		for a in n.arms:
			if roads.has(str(a.road)):
				arm_roads[str(a.road)] = float(a.s)
		if arm_roads.is_empty():
			continue
		var v := vertices.size()
		var first_road: String = arm_roads.keys()[0]
		vertices.append({"id": v, "pos": point(first_road, arm_roads[first_road]), "signal": bool(n.signal) and arm_roads.size() >= 2,
			"node": int(n.id), "edges_out": [], "roads": arm_roads.keys()})
		for rid in arm_roads:
			stations.get_or_add(rid, []).append([arm_roads[rid], v])
	for rid in roads:
		var list: Array = stations.get(rid, [])
		list.sort_custom(func(a, b): return a[0] < b[0])
		var L: float = roads[rid].len
		if list.is_empty() or float(list[0][0]) > MERGE_DIST:
			list.push_front([0.0, _end_vertex(rid, 0.0)])
		if float(list[list.size() - 1][0]) < L - MERGE_DIST:
			list.append([L, _end_vertex(rid, L)])
		for k in list.size() - 1:
			var s0: float = list[k][0]
			var s1: float = list[k + 1][0]
			if s1 - s0 < 4.0:
				continue
			_add_edge(rid, s0, s1, 1, list[k][1], list[k + 1][1])
			_add_edge(rid, s1, s0, -1, list[k + 1][1], list[k][1])
	for e in edges:
		var r: Dictionary = roads[e.road]
		var n := int(ceil(e.len / 10.0))
		for k in n + 1:
			var p := lane_point(e.id, e.len * k / n)
			var c := Vector2i(int(floor(p.x / CELL)), int(floor(p.z / CELL)))
			var arr: Array = _grid.get_or_add(c, [])
			if not arr.has(e.id):
				arr.append(e.id)
	ok = not edges.is_empty()
	return ok


func _end_vertex(rid: String, s: float) -> int:
	var v := vertices.size()
	vertices.append({"id": v, "pos": point(rid, s), "signal": false, "node": -1, "edges_out": [], "roads": [rid], "dead_end": true})
	return v


func _add_edge(rid: String, s0: float, s1: float, dir: int, from: int, to: int) -> void:
	var e := {"id": edges.size(), "road": rid, "s0": s0, "s1": s1, "dir": dir, "from": from, "to": to,
		"len": absf(s1 - s0), "limit": float(roads[rid].limit), "priority": int(PRIORITY.get(roads[rid].kind, 1))}
	edges.append(e)
	vertices[from].edges_out.append(e.id)


## Road centreline at station s.
func point(rid: String, s: float) -> Vector3:
	var r: Dictionary = roads[rid]
	var pts: PackedVector3Array = r.pts
	var f := clampf(s / float(r.step), 0.0, float(pts.size() - 1) - 0.0001)
	var k := int(f)
	return pts[k].lerp(pts[mini(k + 1, pts.size() - 1)], f - k)


func tangent(rid: String, s: float) -> Vector3:
	var a := point(rid, s - 1.0)
	var b := point(rid, s + 1.0)
	var t := b - a
	t.y = 0.0
	return t.normalized() if t.length_squared() > 1e-6 else Vector3.FORWARD


## Travel direction on an edge at distance d.
func edge_dir(e_id: int, d: float) -> Vector3:
	var e: Dictionary = edges[e_id]
	return tangent(e.road, float(e.s0) + float(e.dir) * d) * float(e.dir)


## Lane centre (right-hand traffic) on edge at distance d along it.
func lane_point(e_id: int, d: float, extra_offset := 0.0) -> Vector3:
	var e: Dictionary = edges[e_id]
	var r: Dictionary = roads[e.road]
	var s := float(e.s0) + float(e.dir) * d
	var t := tangent(e.road, s) * float(e.dir)
	var right := Vector3(-t.z, 0.0, t.x)
	return point(e.road, s) + right * (float(r.lane_w) * 0.5 + extra_offset)


## Distance from the vertex at which cars stop / begin turning.
func stop_back(e_id: int) -> float:
	var e: Dictionary = edges[e_id]
	var v: Dictionary = vertices[e.to]
	if v.get("dead_end", false):
		return 2.0
	var w := 0.0
	for rid in v.roads:
		if rid != e.road:
			w = maxf(w, float(roads[rid].half))
	return clampf(w + 1.5, 3.0, 9.0)


## Edges a car can take on from the end of e_id (no U-turns unless a dead end).
func next_edges(e_id: int) -> Array:
	var e: Dictionary = edges[e_id]
	var out: Array = []
	for n in vertices[e.to].edges_out:
		var ne: Dictionary = edges[n]
		if ne.road == e.road and ne.dir != e.dir and ne.to == e.from:
			continue
		out.append(n)
	if out.is_empty():
		for n in vertices[e.to].edges_out:
			out.append(n)
	return out


## Signal phase at a vertex for travel direction dir: "green", "yellow" or "red".
## Two phases: east-west roads, then north-south; 24 s green, 4 s yellow, 2 s all red.
func signal_state(v_id: int, dir: Vector3, t_seconds: float) -> String:
	var v: Dictionary = vertices[v_id]
	if not v.signal:
		return "none"
	var cycle := 60.0
	var t := fposmod(t_seconds + float(v_id) * 7.3, cycle)
	var ew := absf(dir.x) >= absf(dir.z)
	var phase_t := t if ew else fposmod(t - 30.0, cycle)
	if phase_t < 24.0: return "green"
	if phase_t < 28.0: return "yellow"
	return "red"


## Should a car on e_id stop at the end and give way (stop sign)?
func must_yield(e_id: int) -> bool:
	var e: Dictionary = edges[e_id]
	var v: Dictionary = vertices[e.to]
	if v.signal or v.get("dead_end", false) or v.roads.size() < 2:
		return false
	var top := 0
	for rid in v.roads:
		top = maxi(top, int(PRIORITY.get(roads[rid].kind, 1)))
	return int(e.priority) < top


func nearest_lane(p: Vector3, max_dist := 30.0) -> Dictionary:
	var c := Vector2i(int(floor(p.x / CELL)), int(floor(p.z / CELL)))
	var best := {}
	var bd := max_dist
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			for eid in _grid.get(c + Vector2i(dx, dz), []):
				var e: Dictionary = edges[eid]
				var n := int(ceil(e.len / 4.0))
				var prev := lane_point(eid, 0.0)
				for k in range(1, n + 1):
					var d1: float = e.len * k / n
					var q := lane_point(eid, d1)
					# Closest point on the segment prev..q (in plan).
					var ab := Vector2(q.x - prev.x, q.z - prev.z)
					var ap := Vector2(p.x - prev.x, p.z - prev.z)
					var f := clampf(ap.dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
					var dist := (ap - ab * f).length()
					if dist < bd:
						bd = dist
						var d: float = e.len * (k - 1 + f) / n
						var t := edge_dir(eid, d)
						best = {"edge": eid, "d": d, "distance": dist, "limit_mps": e.limit, "road": e.road,
							"road_name": roads[e.road].name, "heading": atan2(-t.x, -t.z), "direction": t}
					prev = q
	return best


func edges_near(p: Vector3, radius: float) -> Array:
	var out := {}
	var r := int(ceil(radius / CELL))
	var c := Vector2i(int(floor(p.x / CELL)), int(floor(p.z / CELL)))
	for dx in range(-r, r + 1):
		for dz in range(-r, r + 1):
			for eid in _grid.get(c + Vector2i(dx, dz), []):
				out[eid] = true
	return out.keys()
