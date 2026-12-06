## Procedural car bodies for NPC traffic: a side profile per class, extruded to
## the car's width with a narrower glasshouse, four wheels and light panels.
## Meshes are cached per class; paint is a per-car material.
class_name CarModel
extends RefCounted

## class -> [length, width, height, wheelbase, wheel radius, body profile (x, y as fractions)]
const CLASSES := {
	"economy": [3.9, 1.70, 1.48, 2.45, 0.30],
	"compact": [4.4, 1.80, 1.45, 2.65, 0.32],
	"sedan":   [4.85, 1.85, 1.45, 2.85, 0.33],
	"luxury":  [5.1, 1.92, 1.47, 3.05, 0.35],
	"sports":  [4.5, 1.90, 1.25, 2.6, 0.34],
	"suv":     [4.8, 1.95, 1.78, 2.85, 0.38],
	"pickup":  [5.6, 2.02, 1.88, 3.5, 0.40],
	"van":     [5.3, 2.0, 2.3, 3.3, 0.36],
	"bus":     [12.0, 2.55, 3.1, 6.0, 0.50],
}
## Side profile, front to back, (x 0..1 of length from the front, y 0..1 of height).
const BODY := {
	"default": [[0.0, 0.22], [0.02, 0.5], [0.25, 0.56], [0.78, 0.6], [0.98, 0.58], [1.0, 0.24], [0.97, 0.18], [0.03, 0.18]],
	"suv": [[0.0, 0.24], [0.02, 0.55], [0.18, 0.6], [0.98, 0.62], [1.0, 0.25], [0.97, 0.2], [0.03, 0.2]],
	"pickup": [[0.0, 0.24], [0.02, 0.55], [0.3, 0.58], [1.0, 0.56], [1.0, 0.22], [0.03, 0.2]],
	"van": [[0.0, 0.2], [0.03, 0.5], [0.1, 0.55], [1.0, 0.56], [1.0, 0.2], [0.03, 0.17]],
	"bus": [[0.0, 0.12], [0.0, 0.95], [0.02, 1.0], [0.98, 1.0], [1.0, 0.95], [1.0, 0.12], [0.98, 0.1], [0.02, 0.1]],
}
const GLASS := {
	"default": [[0.27, 0.56], [0.42, 0.97], [0.68, 0.98], [0.82, 0.6]],
	"sports": [[0.3, 0.56], [0.5, 0.97], [0.66, 0.97], [0.86, 0.6]],
	"suv": [[0.2, 0.6], [0.32, 0.98], [0.93, 0.98], [0.96, 0.62]],
	"pickup": [[0.31, 0.58], [0.4, 0.98], [0.58, 0.98], [0.6, 0.58]],
	"van": [[0.1, 0.55], [0.2, 0.92], [0.96, 0.95], [0.97, 0.56]],
	"bus": [[0.01, 0.45], [0.01, 0.9], [0.99, 0.9], [0.99, 0.45]],
}

static var _cache := {}
static var _glass_mat: StandardMaterial3D
static var _tire_mat: StandardMaterial3D
static var _light_mats := {}


static func dims(cls: String) -> Array:
	return CLASSES.get(cls, CLASSES.sedan)


## Body + glass meshes for a class: {body: ArrayMesh, glass: ArrayMesh, wheel: ArrayMesh}.
static func meshes(cls: String) -> Dictionary:
	if _cache.has(cls):
		return _cache[cls]
	var d := dims(cls)
	var L: float = d[0]
	var W: float = d[1]
	var H: float = d[2]
	var body_prof: Array = BODY.get(cls, BODY.default)
	var glass_prof: Array = GLASS.get(cls, GLASS.default)
	var body := _extrude(body_prof, L, H, W, 0.92)
	var glass := _extrude(glass_prof, L, H, W * 0.86, 0.85)
	var wheel := CylinderMesh.new()
	wheel.top_radius = d[4]
	wheel.bottom_radius = d[4]
	wheel.height = 0.22 if cls != "bus" else 0.3
	wheel.radial_segments = 14
	wheel.rings = 1
	var out := {"body": body, "glass": glass, "wheel": wheel}
	_cache[cls] = out
	return out


## Extrudes a side profile (x along -Z = forward) across the width, tapering
## the top edge in by `top_taper` for a rounded look. Origin: centre of the
## footprint on the ground; the car faces -Z.
static func _extrude(prof: Array, L: float, H: float, W: float, top_taper: float) -> ArrayMesh:
	var poly := PackedVector2Array()
	for p in prof:
		poly.append(Vector2((float(p[0]) - 0.5) * L, float(p[1]) * H))
	var tris := Geometry2D.triangulate_polygon(poly)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ymax := 0.0
	var ymin := INF
	for v in poly:
		ymax = maxf(ymax, v.y)
		ymin = minf(ymin, v.y)
	var half := func(y: float) -> float:
		var f := clampf((y - ymin) / maxf(0.01, ymax - ymin), 0.0, 1.0)
		return W * 0.5 * lerpf(1.0, top_taper, f * f)
	# Sides
	for side in [-1.0, 1.0]:
		for k in range(0, tris.size(), 3):
			var idx := [tris[k], tris[k + 1], tris[k + 2]]
			if side < 0:
				idx = [tris[k], tris[k + 2], tris[k + 1]]
			for j in idx:
				var v: Vector2 = poly[j]
				st.set_normal(Vector3(side, 0, 0))
				st.add_vertex(Vector3(side * half.call(v.y), v.y, -v.x))
	# Skin around the outline
	var n := poly.size()
	for k in n:
		var a: Vector2 = poly[k]
		var b: Vector2 = poly[(k + 1) % n]
		var ha: float = half.call(a.y)
		var hb: float = half.call(b.y)
		var p0 := Vector3(-ha, a.y, -a.x)
		var p1 := Vector3(ha, a.y, -a.x)
		var p2 := Vector3(hb, b.y, -b.x)
		var p3 := Vector3(-hb, b.y, -b.x)
		var nrm := (p1 - p0).cross(p3 - p0).normalized()
		if nrm.length_squared() < 0.5:
			nrm = Vector3.UP
		for v3 in [p0, p2, p1, p0, p3, p2]:
			st.set_normal(-nrm)
			st.add_vertex(v3)
	return st.commit()


static func paint(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = 0.55
	m.roughness = 0.28
	m.clearcoat_enabled = true
	m.clearcoat = 0.8
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func glass_mat() -> StandardMaterial3D:
	if _glass_mat == null:
		_glass_mat = StandardMaterial3D.new()
		_glass_mat.albedo_color = Color(0.08, 0.1, 0.12, 0.85)
		_glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass_mat.metallic = 0.6
		_glass_mat.roughness = 0.05
		_glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _glass_mat


static func tire_mat() -> StandardMaterial3D:
	if _tire_mat == null:
		_tire_mat = StandardMaterial3D.new()
		_tire_mat.albedo_color = Color(0.06, 0.06, 0.065)
		_tire_mat.roughness = 0.9
	return _tire_mat


## Light panel material: kind "head", "tail", "brake", "signal".
static func light_mat(kind: String, on: bool) -> StandardMaterial3D:
	var key := kind + ("1" if on else "0")
	if _light_mats.has(key):
		return _light_mats[key]
	var m := StandardMaterial3D.new()
	var c: Color = {"head": Color(1.0, 0.96, 0.86), "tail": Color(0.75, 0.05, 0.04), "brake": Color(1.0, 0.08, 0.05), "signal": Color(1.0, 0.6, 0.1)}[kind]
	m.albedo_color = c.darkened(0.5)
	if on:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 3.0 if kind != "tail" else 1.2
	m.roughness = 0.2
	_light_mats[key] = m
	return m
