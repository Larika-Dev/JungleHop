## Pedestrian network that NPCs walk on: sidewalks along both sides of every
## street, crossings at intersections and mid-block crosswalks, lanes, alleys,
## park and quad paths, and a link from each building's front door.
## Data: res://data/walkways.json, written by tools/godot/export-godot-walkways.ts.
##
## Routing uses AStar3D (native). Door-to-door routes are cached because most
## trips repeat (home <-> work, class, food).
class_name NpcWalkways
extends RefCounted

const PATH := "res://data/walkways.json"
const CACHE_MAX := 6000

var astar := AStar3D.new()
var nodes := PackedVector3Array()
var crossing := {}          # "i,j" (i < j) -> true for street crossings
var door_node := {}         # building id -> node index
var _adj: Array = []        # node -> PackedInt32Array of neighbours
var _cache := {}
var ok := false

static var _shared: NpcWalkways


## One shared instance (the data is about 1 MB of JSON; parse it once).
static func shared() -> NpcWalkways:
	if _shared == null:
		_shared = NpcWalkways.new()
		_shared.load_data(PATH)
	return _shared


func load_data(path: String) -> bool:
	if not FileAccess.file_exists(path):
		push_warning("NpcWalkways: %s missing, NPCs walk in straight lines" % path)
		return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return false
	var raw: Array = data.nodes
	nodes.resize(raw.size())
	_adj.resize(raw.size())
	astar.reserve_space(raw.size())
	for i in raw.size():
		var p: Array = raw[i]
		nodes[i] = Vector3(p[0], p[1], p[2])
		astar.add_point(i, nodes[i])
		_adj[i] = PackedInt32Array()
	for e in data.edges:
		var a := int(e[0])
		var b := int(e[1])
		astar.connect_points(a, b, true)
		_adj[a].append(b)
		_adj[b].append(a)
		if int(e[2]) == 1:
			crossing["%d,%d" % [mini(a, b), maxi(a, b)]] = true
	for id in data.doors:
		door_node[id] = int(data.doors[id][0])
	ok = true
	return true


func node_for_building(id: String) -> int:
	return door_node.get(id, -1)


func closest_node(p: Vector3) -> int:
	return astar.get_closest_point(p) if ok else -1


## World points from node a to node b along the network (both ends included).
## Empty when they are not connected.
func route_nodes(a: int, b: int) -> PackedVector3Array:
	if not ok or a < 0 or b < 0:
		return PackedVector3Array()
	if a == b:
		return PackedVector3Array([nodes[a]])
	var key := a * 1048576 + b
	var hit = _cache.get(key)
	if hit != null:
		return hit
	var ids := astar.get_id_path(a, b)
	var out := PackedVector3Array()
	out.resize(ids.size())
	for k in ids.size():
		out[k] = nodes[ids[k]]
	if _cache.size() >= CACHE_MAX:
		_cache.clear()
	_cache[key] = out
	return out


## A loop for an NPC out for a stroll: wander from `start` over neighbouring
## nodes, about `length` meters, never straight back unless at a dead end.
## Deterministic for a given seed.
func stroll_path(start: int, length: float, seed_value: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	if not ok or start < 0:
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var cur := start
	var prev := -1
	var walked := 0.0
	out.append(nodes[cur])
	var guard := 0
	while walked < length and guard < 400:
		guard += 1
		var nb: PackedInt32Array = _adj[cur]
		if nb.is_empty():
			break
		var choices: Array = []
		for n in nb:
			if n != prev and not crossing.has("%d,%d" % [mini(cur, n), maxi(cur, n)]):
				choices.append(n)
		if choices.is_empty():
			choices = [prev] if prev >= 0 else Array(nb)
		var nxt: int = choices[rng.randi() % choices.size()]
		walked += nodes[cur].distance_to(nodes[nxt])
		prev = cur
		cur = nxt
		out.append(nodes[cur])
	return out


# --- polyline helpers ----------------------------------------------------------

static func cumulative(path: PackedVector3Array) -> PackedFloat32Array:
	var cum := PackedFloat32Array()
	cum.resize(path.size())
	var acc := 0.0
	for k in path.size():
		if k > 0:
			acc += path[k - 1].distance_to(path[k])
		cum[k] = acc
	return cum


## Point and travel direction (xz) at distance s along the path.
static func sample(path: PackedVector3Array, cum: PackedFloat32Array, s: float) -> Array:
	var n := path.size()
	if n == 0:
		return [Vector3.ZERO, Vector3.FORWARD]
	if n == 1 or s <= 0.0:
		return [path[0], (path[1] - path[0]) if n > 1 else Vector3.FORWARD]
	if s >= cum[n - 1]:
		return [path[n - 1], path[n - 1] - path[n - 2]]
	var k := cum.bsearch(s, true)   # first index with cum >= s
	k = clampi(k, 1, n - 1)
	var seg := cum[k] - cum[k - 1]
	var f := (s - cum[k - 1]) / seg if seg > 1e-5 else 0.0
	return [path[k - 1].lerp(path[k], f), path[k] - path[k - 1]]
