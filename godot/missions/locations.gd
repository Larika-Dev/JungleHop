## Turns location specs from mission data into world positions on the existing map.
##
## Specs (Dictionaries) used in missions/data/*.json:
##   {"landmark": "Student Union"}             map-labels.json landmark
##   {"district": "Hamilton Strip"}            district label
##   {"building": "HAM_N_001"}                 the street door of a building
##   {"business": "cafe", "near": "player"}    nearest building whose business.type matches (or any of a list)
##   {"typology": "house", "near": "home", "min": 60, "max": 400}   a random building of a typology
##   {"home": true}                            the player's home door (Home autoload)
##   {"station": true}                         the police station door
##   {"pos": [x, z]}                           a raw point (y from the ground)
##   {"road": "Hamilton St", "t": 0.4}         a point along a named road (sidewalk side)
##   {"near_player": [30, 60]}                 a random point on a road 30-60 m from the player
## Any spec may add "offset": [dx, dz]. Resolution is deterministic for a given rng.
class_name MissionLocations
extends RefCounted

const STATION_BUILDING := "CHU_0955"


static func labels() -> Dictionary:
	return CityData.labels if CityData.labels is Dictionary else {}


static func landmark(name: String) -> Dictionary:
	for l in labels().get("landmarks", []):
		if str(l.get("name", "")).to_lower() == name.to_lower():
			return l
	return {}


## Street door of a building: just outside the front (local -z is the street side).
static func building_door(bid: String) -> Vector3:
	var b: Dictionary = CityData.building(bid)
	if b.is_empty():
		return Vector3.ZERO
	var fp: Array = b.get("footprintCm", [0, 0])
	return CityData.building_transform(bid) * Vector3(float(fp[0]) / 200.0, 0.2, -1.5)


static func building_name(bid: String) -> String:
	var b: Dictionary = CityData.building(bid)
	if b.is_empty():
		return bid
	var biz: Variant = b.get("business")
	if biz is Dictionary and str(biz.get("name", "")) != "":
		return str(biz.name)
	return str(b.get("name", bid))


static func business_type(bid: String) -> String:
	var biz: Variant = CityData.building(bid).get("business")
	return str(biz.get("type", "")) if biz is Dictionary else ""


static func home_pos() -> Vector3:
	var home := _node("Home")
	if home and home.has_method("home_position") and str(home.get("room_id")) != "":
		var p: Vector3 = home.home_position()
		if p != Vector3.ZERO:
			return p
	return Vector3(-6, 0, 6)


static func player_pos() -> Vector3:
	var p: Node3D = GameState.get_player() if GameState.has_method("get_player") else null
	return p.global_position if p else Vector3(-6, 0, 6)


static func anchor(name: String, actors: Dictionary = {}) -> Vector3:
	match name:
		"home":
			return home_pos()
		"station":
			return building_door(STATION_BUILDING)
		"", "player":
			return player_pos()
	if actors.has(name):
		return actors[name].get("pos", player_pos())
	return player_pos()


## Returns {pos: Vector3, label: String, building: String}. pos is Vector3.ZERO when it can't resolve.
static func resolve(spec: Variant, rng: RandomNumberGenerator, actors: Dictionary = {}) -> Dictionary:
	var out := {"pos": Vector3.ZERO, "label": "", "building": ""}
	if spec is String:
		spec = {"landmark": spec}
	if not (spec is Dictionary):
		return out
	var s: Dictionary = spec
	if s.has("landmark"):
		var l := landmark(str(s.landmark))
		if not l.is_empty():
			out.pos = Vector3(float(l.x), float(l.get("y", 0.0)), float(l.z))
			out.label = str(l.name)
			# Prefer the matching building's door so the marker is reachable.
			var bid := _building_named(str(l.name), out.pos)
			if bid != "":
				out.building = bid
				out.pos = building_door(bid)
	elif s.has("district"):
		for d in labels().get("districts", []):
			if str(d.name).to_lower() == str(s.district).to_lower():
				out.pos = _snap_to_road(Vector3(float(d.x), float(d.get("y", 0.0)), float(d.z)))
				out.label = str(d.name)
	elif s.has("building"):
		out.building = str(s.building)
		out.pos = building_door(out.building)
		out.label = building_name(out.building)
	elif s.has("business"):
		var kinds: Array = s.business if s.business is Array else [s.business]
		var from := anchor(str(s.get("near", "player")), actors)
		var best := ""
		var cands: Array = []
		for b in CityData.buildings:
			var biz: Variant = b.get("business")
			if biz is Dictionary and str(biz.get("type", "")) in kinds:
				var d := Vector2(float(b.transform.x) - from.x, float(b.transform.z) - from.z).length()
				if d >= float(s.get("min", 0.0)) and d <= float(s.get("max", 1e9)):
					cands.append([d, str(b.id)])
		cands.sort_custom(func(a, b): return a[0] < b[0])
		if not cands.is_empty():
			# "pick": "nearest" (default) or "random" among the closest few.
			var i := 0
			if str(s.get("pick", "nearest")) == "random":
				i = rng.randi_range(0, mini(cands.size(), 6) - 1)
			best = cands[i][1]
		if best != "":
			out.building = best
			out.pos = building_door(best)
			out.label = building_name(best)
	elif s.has("typology"):
		var from := anchor(str(s.get("near", "player")), actors)
		var lo := float(s.get("min", 0.0))
		var hi := float(s.get("max", 1e9))
		var cands: Array = []
		for b in CityData.buildings:
			if str(b.get("typology", "")) == str(s.typology) and str(b.id) != _home_building():
				var d := Vector2(float(b.transform.x) - from.x, float(b.transform.z) - from.z).length()
				if d >= lo and d <= hi:
					cands.append(str(b.id))
		if not cands.is_empty():
			cands.sort()
			out.building = cands[rng.randi_range(0, cands.size() - 1)]
			out.pos = building_door(out.building)
			out.label = address_of(out.building)
	elif s.get("home", false):
		out.pos = home_pos()
		out.label = "Home"
		out.building = _home_building()
	elif s.get("station", false):
		out.building = STATION_BUILDING
		out.pos = building_door(STATION_BUILDING)
		out.label = "Cathedral Mount Police"
	elif s.has("pos"):
		var p: Array = s.pos
		out.pos = Vector3(float(p[0]), 0.0, float(p[1]))
		out.label = str(s.get("label", "Marked spot"))
	elif s.has("road"):
		out.pos = road_point(str(s.road), float(s.get("t", rng.randf())), float(s.get("side", 6.0)))
		out.label = str(s.road)
	elif s.has("near_player"):
		var r: Array = s.near_player
		out.pos = random_road_point_near(player_pos(), float(r[0]), float(r[1]), rng)
		out.label = "Nearby"
	elif s.has("actor"):
		out.pos = anchor(str(s.actor), actors)
		out.label = str(s.actor)
	if s.has("offset") and out.pos != Vector3.ZERO:
		var o: Array = s.offset
		out.pos += Vector3(float(o[0]), 0.0, float(o[1]))
	if s.has("label"):
		out.label = str(s.label)
	return out


static func address_of(bid: String) -> String:
	var b: Dictionary = CityData.building(bid)
	var name := str(b.get("name", ""))
	if name != "" and name != bid:
		return name
	var p := building_door(bid)
	var road := nearest_road(p)
	var num := 100 + absi(hash(bid)) % 800
	return "%d %s" % [num, road.get("name", "Cathedral Mount")]


static func _home_building() -> String:
	var home := _node("Home")
	if home == null or str(home.get("room_id")) == "":
		return ""
	return str(CityData.room(str(home.room_id)).get("buildingId", ""))


static func _building_named(name: String, near: Vector3) -> String:
	var best := ""
	var bd := 1e9
	for b in CityData.buildings:
		var n := str(b.get("name", ""))
		if n == name or n.begins_with(name):
			var d := Vector2(float(b.transform.x) - near.x, float(b.transform.z) - near.z).length()
			if d < bd:
				bd = d
				best = str(b.id)
	return best if bd < 120.0 else ""


# --- Roads ---------------------------------------------------------------------------------

static func roads() -> Array:
	return labels().get("roads", [])


## Nearest road segment to p: {name, kind, a: Vector2, b: Vector2, t, dist, point: Vector2}
static func nearest_road(p: Vector3) -> Dictionary:
	var q := Vector2(p.x, p.z)
	var best := {}
	var bd := 1e18
	for r in roads():
		var pts: Array = r.get("pts", [])
		for i in pts.size() - 1:
			var a := Vector2(float(pts[i][0]), float(pts[i][1]))
			var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
			var c := Geometry2D.get_closest_point_to_segment(q, a, b)
			var d := c.distance_squared_to(q)
			if d < bd:
				bd = d
				best = {"name": str(r.get("name", "")), "kind": str(r.get("kind", "secondary")), "a": a, "b": b,
					"dist": sqrt(d), "point": c, "road": r, "seg": i}
	return best


static func road_point(name: String, t: float, side := 6.0) -> Vector3:
	for r in roads():
		if str(r.get("name", "")) != name:
			continue
		var pts: Array = r.get("pts", [])
		if pts.size() < 2:
			continue
		var total := 0.0
		for i in pts.size() - 1:
			total += Vector2(pts[i][0], pts[i][1]).distance_to(Vector2(pts[i + 1][0], pts[i + 1][1]))
		var want := clampf(t, 0.0, 1.0) * total
		for i in pts.size() - 1:
			var a := Vector2(float(pts[i][0]), float(pts[i][1]))
			var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
			var l := a.distance_to(b)
			if want <= l or i == pts.size() - 2:
				var c := a.lerp(b, clampf(want / maxf(l, 0.01), 0.0, 1.0))
				var n := (b - a).normalized().orthogonal() * side
				return Vector3(c.x + n.x, 0.0, c.y + n.y)
			want -= l
	return Vector3.ZERO


static func random_road_point_near(center: Vector3, rmin: float, rmax: float, rng: RandomNumberGenerator) -> Vector3:
	for _i in 24:
		var ang := rng.randf() * TAU
		var r := rng.randf_range(rmin, rmax)
		var p := center + Vector3(cos(ang) * r, 0.0, sin(ang) * r)
		var nr := nearest_road(p)
		if nr.is_empty():
			return p
		var c: Vector2 = nr.point
		var dir: Vector2 = (nr.b - nr.a).normalized()
		var side := 5.5 if rng.randf() < 0.5 else -5.5
		var q := c + dir.orthogonal() * side
		var d := Vector2(center.x, center.z).distance_to(q)
		if d >= rmin * 0.7 and d <= rmax * 1.3:
			return Vector3(q.x, 0.0, q.y)
	return center + Vector3(rmin, 0, 0)


static func _snap_to_road(p: Vector3) -> Vector3:
	var nr := nearest_road(p)
	if nr.is_empty() or float(nr.dist) > 120.0:
		return p
	var c: Vector2 = nr.point
	var n: Vector2 = (nr.b - nr.a).normalized().orthogonal() * 5.5
	return Vector3(c.x + n.x, p.y, c.y + n.y)


## Ground height under a point (city raycast when a world exists).
static func ground(p: Vector3) -> float:
	var w = GameState.world
	if w and is_instance_valid(w) and w.has_method("ground_height"):
		return float(w.ground_height(p))
	return p.y


## Ground under a point starting a little above it (works under ceilings and indoors).
static func ground_below(p: Vector3, up := 1.5) -> float:
	var w = GameState.world
	if w == null or not is_instance_valid(w) or not (w is Node3D) or not w.is_inside_tree():
		return p.y
	var space: PhysicsDirectSpaceState3D = w.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * up, p + Vector3.DOWN * 30.0, 1)
	var hit := space.intersect_ray(q)
	return hit.position.y if hit else ground(p)


static func on_ground(p: Vector3) -> Vector3:
	return Vector3(p.x, ground(p), p.z)


static func _node(n: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(n) if tree else null
