## Road network helpers for policing: nearest road, speed limits, signalized intersections and
## patrol beats, from the map's road polylines (CityData.labels.roads, x/z in meters).
extends RefCounted

## Speed limits in m/s by road kind (25 mph = 11.2 m/s).
const LIMITS := {"hamilton": 11.2, "main": 15.6, "secondary": 11.2, "campus": 6.7, "lane": 6.7, "alley": 4.5}
const MPH := 2.23694
## A full signal cycle in real seconds (1 game minute = 1 s): green 26, yellow 4, then red.
const CYCLE := 60.0
const GREEN := 26.0
const YELLOW := 4.0

var roads: Array = []
var intersections: Array = []   # [{pos: Vector2, a: road index, b: road index, camera: bool}]


func setup(p_roads: Array) -> void:
	roads = p_roads
	intersections.clear()
	for i in roads.size():
		for j in range(i + 1, roads.size()):
			if str(roads[i].get("name", "")) == str(roads[j].get("name", "")):
				continue
			for p in _cross(roads[i].get("pts", []), roads[j].get("pts", [])):
				var major := _major(i) and _major(j)
				intersections.append({"pos": p, "a": i, "b": j, "camera": major})


func _major(i: int) -> bool:
	return str(roads[i].get("kind", "")) in ["hamilton", "main"]


func _cross(pa: Array, pb: Array) -> Array:
	var out: Array = []
	for i in pa.size() - 1:
		var a0 := Vector2(float(pa[i][0]), float(pa[i][1]))
		var a1 := Vector2(float(pa[i + 1][0]), float(pa[i + 1][1]))
		for j in pb.size() - 1:
			var b0 := Vector2(float(pb[j][0]), float(pb[j][1]))
			var b1 := Vector2(float(pb[j + 1][0]), float(pb[j + 1][1]))
			var hit: Variant = Geometry2D.segment_intersects_segment(a0, a1, b0, b1)
			if hit != null:
				out.append(hit)
	return out


## {index, name, kind, dist, dir: Vector2 (segment direction), limit}
func nearest(p: Vector3) -> Dictionary:
	var q := Vector2(p.x, p.z)
	var best := {}
	var bd := 1e18
	for ri in roads.size():
		var pts: Array = roads[ri].get("pts", [])
		for i in pts.size() - 1:
			var a := Vector2(float(pts[i][0]), float(pts[i][1]))
			var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
			var c := Geometry2D.get_closest_point_to_segment(q, a, b)
			var d := c.distance_squared_to(q)
			if d < bd:
				bd = d
				var kind := str(roads[ri].get("kind", "secondary"))
				best = {"index": ri, "name": str(roads[ri].get("name", "")), "kind": kind, "dist": sqrt(d),
					"dir": (b - a).normalized(), "point": c, "limit": float(LIMITS.get(kind, 11.2))}
	return best


## Direction of road ri's segment nearest to p.
func dir_on(ri: int, p: Vector3) -> Vector2:
	var q := Vector2(p.x, p.z)
	var pts: Array = roads[ri].get("pts", [])
	var best := Vector2.RIGHT
	var bd := 1e18
	for i in pts.size() - 1:
		var a := Vector2(float(pts[i][0]), float(pts[i][1]))
		var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
		var d := Geometry2D.get_closest_point_to_segment(q, a, b).distance_squared_to(q)
		if d < bd:
			bd = d
			best = (b - a).normalized()
	return best


func limit_at(p: Vector3) -> float:
	var n := nearest(p)
	return float(n.get("limit", 11.2)) if not n.is_empty() and float(n.dist) < 14.0 else 15.6


## Signal state for travel along road `ri` at intersection k: "green" | "yellow" | "red".
## Road a of the pair runs the first half of the cycle, road b the second.
func signal_for(k: int, ri: int, t: float) -> String:
	var x: Dictionary = intersections[k]
	var phase := fmod(t + float(k) * 7.0, CYCLE)
	var a_first: bool = ri == int(x.a)
	var local := phase if a_first else fmod(phase + CYCLE * 0.5, CYCLE)
	if local < GREEN:
		return "green"
	if local < GREEN + YELLOW:
		return "yellow"
	return "red"


func nearest_intersection(p: Vector3, within: float) -> int:
	var q := Vector2(p.x, p.z)
	var best := -1
	var bd := within
	for k in intersections.size():
		var d: float = (intersections[k].pos as Vector2).distance_to(q)
		if d < bd:
			bd = d
			best = k
	return best


## A walking beat: sidewalk points along the road nearest to `near`, 30-50 m apart.
func beat_near(near: Vector3, rng: RandomNumberGenerator, length := 160.0) -> Array:
	var n := nearest(near)
	if n.is_empty():
		return []
	var pts: Array = roads[int(n.index)].get("pts", [])
	var side := 6.0 if rng.randf() < 0.5 else -6.0
	var out: Array = []
	var start: Vector2 = n.point
	var dir: Vector2 = n.dir * (1.0 if rng.randf() < 0.5 else -1.0)
	var off := dir.orthogonal() * side
	var steps := int(length / 40.0)
	for s in steps + 1:
		var c := start + dir * (40.0 * s - length * 0.5)
		out.append(Vector3(c.x + off.x, 0.0, c.y + off.y))
	# Walk there and back.
	var back := out.duplicate()
	back.reverse()
	out.append_array(back.slice(1, back.size() - 1))
	return out
