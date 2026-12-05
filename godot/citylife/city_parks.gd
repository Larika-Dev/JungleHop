## Open spaces people go to: the quads, the Quarry plaza, Carrburg's town
## commons and a pocket park. Each has an elliptical area; spots are picked
## inside it and outside every building footprint.
class_name CityParks
extends RefCounted

const PARKS := [
	{"id": "north_quad", "name": "North Quad", "center": Vector3(190, -2.1, 150), "rx": 42.0, "rz": 100.0, "busy": 1.0},
	{"id": "founders_quad", "name": "Founders' Quad", "center": Vector3(190, -6.2, 470), "rx": 45.0, "rz": 85.0, "busy": 1.0},
	{"id": "quarry", "name": "The Quarry", "center": Vector3(52, -8.6, 592), "rx": 16.0, "rz": 14.0, "busy": 0.8},
	{"id": "carrburg_commons", "name": "Carrburg Town Commons", "center": Vector3(-700, -10.1, -62), "rx": 22.0, "rz": 16.0, "busy": 0.7},
	{"id": "cameron_park", "name": "Cameron Pocket Park", "center": Vector3(-322, -4.4, 236), "rx": 16.0, "rz": 14.0, "busy": 0.4},
]

static var _spot_cache := {}


## A walkable spot in park k, stable for (k, seed). Falls back to the center.
static func spot(k: int, seed_value: int, buildings: Array) -> Vector3:
	var key := Vector2i(k, seed_value % 64)
	if _spot_cache.has(key):
		var base: Vector3 = _spot_cache[key]
		var jr := RandomNumberGenerator.new()
		jr.seed = seed_value
		return base + Vector3(jr.randf_range(-1.5, 1.5), 0, jr.randf_range(-1.5, 1.5))
	var p: Dictionary = PARKS[clampi(k, 0, PARKS.size() - 1)]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([k, seed_value % 64, "park"])
	var c: Vector3 = p.center
	for attempt in 12:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 0.9
		var x := c.x + cos(a) * r * float(p.rx)
		var z := c.z + sin(a) * r * float(p.rz)
		if not CityPlaces.inside_any(buildings, x, z, 2.0):
			var out := Vector3(x, c.y, z)
			_spot_cache[key] = out
			return out
	_spot_cache[key] = c
	return c


static func nearest(p: Vector3) -> int:
	var best := 0
	var bd := INF
	for k in PARKS.size():
		var d := (PARKS[k].center as Vector3).distance_squared_to(p)
		if d < bd:
			bd = d
			best = k
	return best


static func name_of(k: int) -> String:
	return str(PARKS[clampi(k, 0, PARKS.size() - 1)].name)
