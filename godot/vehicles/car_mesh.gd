class_name CarMesh
extends RefCounted
## Builds a car body in code from a VehicleCatalog model with the same PropBuilder lofts as the city's
## parked cars (so a parked prop can turn into a real car without a visible change), painted by
## vehicles/car_body.gdshader. Front is +Z (VehicleBody3D drives along +Z). Origin = ground under the
## centre of the car.

## Body shapes, same parameters as PropModels._CAR (the parked cars), plus four styles of our own.
## [L, W, y0 sill, belt, roof, ws windshield base z, rf roof front z, rr roof rear z, rg rear glass base z,
##  tr tyre radius, hood front y, tail y]
const SHAPES := {
	"sedan": {"L": 4.75, "W": 1.82, "y0": 0.26, "belt": 0.98, "roof": 1.45, "ws": 0.85, "rf": 0.12, "rr": -0.95, "rg": -1.48, "tr": 0.32, "hood": 0.8, "tail": 0.98},
	"hatch": {"L": 4.15, "W": 1.77, "y0": 0.25, "belt": 0.96, "roof": 1.47, "ws": 0.78, "rf": 0.05, "rr": -1.5, "rg": -1.95, "tr": 0.31, "hood": 0.78, "tail": 1.02},
	"wagon": {"L": 4.85, "W": 1.83, "y0": 0.27, "belt": 0.98, "roof": 1.5, "ws": 0.9, "rf": 0.18, "rr": -2.05, "rg": -2.3, "tr": 0.32, "hood": 0.8, "tail": 1.0},
	"suv": {"L": 4.8, "W": 1.92, "y0": 0.38, "belt": 1.13, "roof": 1.76, "ws": 1.05, "rf": 0.38, "rr": -2.05, "rg": -2.3, "tr": 0.38, "hood": 1.0, "tail": 1.12},
	"van": {"L": 5.1, "W": 2.0, "y0": 0.36, "belt": 1.12, "roof": 2.05, "ws": 1.95, "rf": 1.3, "rr": -2.5, "rg": -2.55, "tr": 0.36, "hood": 1.05, "tail": 1.12},
	"pickup": {"L": 5.35, "W": 1.98, "y0": 0.42, "belt": 1.14, "roof": 1.85, "ws": 1.25, "rf": 0.55, "rr": -0.5, "rg": -0.6, "tr": 0.4, "hood": 1.08, "tail": 1.14},
	"compact": {"L": 3.65, "W": 1.68, "y0": 0.24, "belt": 0.94, "roof": 1.48, "ws": 0.72, "rf": 0.0, "rr": -1.35, "rg": -1.72, "tr": 0.29, "hood": 0.8, "tail": 1.0},
	"coupe": {"L": 4.4, "W": 1.8, "y0": 0.22, "belt": 0.9, "roof": 1.34, "ws": 0.75, "rf": -0.05, "rr": -0.95, "rg": -1.6, "tr": 0.33, "hood": 0.74, "tail": 0.92},
	"muscle": {"L": 4.8, "W": 1.92, "y0": 0.24, "belt": 0.94, "roof": 1.38, "ws": 0.7, "rf": -0.1, "rr": -0.9, "rg": -1.55, "tr": 0.35, "hood": 0.86, "tail": 0.95},
	"sports": {"L": 4.55, "W": 1.98, "y0": 0.18, "belt": 0.82, "roof": 1.2, "ws": 0.9, "rf": 0.15, "rr": -0.75, "rg": -1.7, "tr": 0.33, "hood": 0.62, "tail": 0.92},
}

static var _shape_cache := {}
static var _mats := {}


static func _shared(key: String, make: Callable) -> Material:
	if not _mats.has(key):
		_mats[key] = make.call()
	return _mats[key]


static func shape(model: Dictionary) -> Dictionary:
	return SHAPES.get(str(model.get("style", "sedan")), SHAPES.sedan)


static func paint_material(color: Color, finish: String, seed := 0.5) -> ShaderMaterial:
	var f: Dictionary = VehicleCatalog.FINISHES.get(finish, VehicleCatalog.FINISHES.gloss)
	var m := ShaderMaterial.new()
	m.shader = load("res://vehicles/car_body.gdshader")
	m.set_shader_parameter("paint_color", color)
	m.set_shader_parameter("paint_rough", float(f.rough))
	m.set_shader_parameter("paint_metal", float(f.metal))
	m.set_shader_parameter("clearcoat_amt", 0.0 if finish == "matte" else 0.8)
	m.set_shader_parameter("seed", seed)
	return m


static func _plain(c: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


## The body mesh for a style, shared until a car needs its own copy (dents).
static func body_mesh(style_id: String) -> ArrayMesh:
	if not _shape_cache.has(style_id):
		var g := PropBuilder.new()
		_car(g, SHAPES.get(style_id, SHAPES.sedan), style_id)
		_shape_cache[style_id] = g.commit({"solid": null, "glass": null})
	return _shape_cache[style_id]


## Build the visual car (no wheels: Car adds VehicleWheel3D nodes). Scaled to the model's length,
## width and height. Metas: paint_mat, glass_mat, head_mat, tail_mat, wheel_radius, wheel_base,
## track, belt, roof, seat_z, sill.
static func build(model: Dictionary, color: Color, finish := "gloss", tint := 0, plate := "") -> Node3D:
	var root := Node3D.new()
	root.name = "CarBody"
	var sid := str(model.get("style", "sedan"))
	var c := shape(model)
	var sc := Vector3(float(model.wid) / float(c.W), float(model.hgt) / float(c.roof), float(model.len) / float(c.L))
	var paint := paint_material(color, finish, randf())
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.06, 0.08, 0.09, [0.45, 0.72, 0.9][clampi(tint, 0, 2)])
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.04
	glass.metallic = 0.2
	glass.metallic_specular = 0.9
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = body_mesh(sid)
	body.scale = sc
	body.set_surface_override_material(0, paint)
	if body.mesh.get_surface_count() > 1:
		body.set_surface_override_material(1, glass)
	root.add_child(body)
	var L := float(model.len)
	var W := float(model.wid)
	var hw := W * 0.5
	var head := StandardMaterial3D.new()
	head.albedo_color = Color(0.95, 0.95, 0.9)
	head.emission_enabled = true
	head.emission = Color(1.0, 0.96, 0.85)
	head.emission_energy_multiplier = 0.0
	var tail := StandardMaterial3D.new()
	tail.albedo_color = Color(0.6, 0.04, 0.03)
	tail.emission_enabled = true
	tail.emission = Color(1.0, 0.05, 0.03)
	tail.emission_energy_multiplier = 0.3
	var hood := float(c.hood) * sc.y
	var tailh := float(c.tail) * sc.y
	for side in [-1.0, 1.0]:
		var hl := MeshInstance3D.new()
		var hm := BoxMesh.new()
		hm.size = Vector3(0.26 * sc.x, 0.1, 0.03)
		hl.mesh = hm
		hl.position = Vector3(side * hw * 0.82, hood - 0.24 * sc.y, L * 0.5 - 0.045)
		hl.material_override = head
		root.add_child(hl)
		var tl := MeshInstance3D.new()
		var tm := BoxMesh.new()
		tm.size = Vector3(0.3 * sc.x, 0.13, 0.03)
		tl.mesh = tm
		tl.position = Vector3(side * hw * 0.8, tailh - 0.21 * sc.y, -L * 0.5 + 0.075)
		tl.material_override = tail
		root.add_child(tl)
	if plate != "":
		var pl := Label3D.new()
		pl.text = plate
		pl.font_size = 36
		pl.pixel_size = 0.0022
		pl.modulate = Color(0.1, 0.12, 0.3)
		pl.outline_size = 0
		pl.position = Vector3(0, (float(c.y0) + 0.32) * sc.y, -L * 0.5 + 0.12 * sc.z)
		pl.rotation.y = PI
		root.add_child(pl)
	var tr := float(c.tr) * minf(sc.y, 1.1)
	root.set_meta("paint_mat", paint)
	root.set_meta("glass_mat", glass)
	root.set_meta("head_mat", head)
	root.set_meta("tail_mat", tail)
	root.set_meta("wheel_radius", tr)
	root.set_meta("wheel_base", (L * 0.6 * 0.5 + 0.1 * sc.z) * 2.0)
	root.set_meta("track", hw - 0.11 * sc.x)
	root.set_meta("belt", float(c.belt) * sc.y)
	root.set_meta("roof", float(c.roof) * sc.y)
	root.set_meta("sill", float(c.y0) * sc.y)
	root.set_meta("seat_z", lerpf(float(c.rr), float(c.rf), 0.6) * sc.z)
	root.set_meta("cabin", Vector2(float(c.rg) * sc.z, float(c.ws) * sc.z))
	return root


## A copy of PropModels._car (the parked cars), without wheels: Car adds real wheels.
static func _sec(w: float, y0: float, y1: float, bv: float) -> Array:
	var b := minf(bv, (y1 - y0) * 0.4)
	return [Vector2(w - b, y0), Vector2(w, y0 + b), Vector2(w, y1 - b * 1.5), Vector2(w - b * 1.5, y1),
		Vector2(-w + b * 1.5, y1), Vector2(-w, y1 - b * 1.5), Vector2(-w, y0 + b), Vector2(-w + b, y0)]


static func _car(g: PropBuilder, c: Dictionary, kind: String) -> void:
	var L: float = c.L
	var hw: float = c.W * 0.5
	var zf := L * 0.5
	var zr := -L * 0.5
	var belt: float = c.belt
	var y0: float = c.y0
	var tr: float = c.tr
	var pickup := kind == "pickup"
	var van := kind == "van"
	g.mat("car", Color(1, 1, 1), true)
	var tail: float = c.tail
	var st := []
	st.append([zr, _sec(hw * 0.92, y0 + 0.08, tail - 0.1, 0.1)])
	st.append([zr + 0.14, _sec(hw, y0, tail, 0.12)])
	st.append([c.rg - (0.04 if pickup else 0.0), _sec(hw, y0, belt, 0.12)])
	st.append([c.ws, _sec(hw, y0, belt - 0.02, 0.12)])
	st.append([zf - 0.35, _sec(hw * 0.985, y0, c.hood + 0.04, 0.12)])
	st.append([zf - 0.1, _sec(hw * 0.95, y0 + 0.02, c.hood - 0.04, 0.12)])
	st.append([zf, _sec(hw * 0.86, y0 + 0.1, c.hood - 0.16, 0.08)])
	if pickup:
		st = [[c.rg - 0.04, _sec(hw, y0, belt, 0.12)]] + st.slice(3)
	g.loft(st)
	var gw0 := hw - 0.05
	var gw1 := hw - 0.24
	var gs := func(h: float, bw: float, tw: float) -> Array:
		return [Vector2(bw, belt - 0.02), Vector2(tw, h), Vector2(-tw, h), Vector2(-bw, belt - 0.02)]
	var roof: float = c.roof
	g.mat("glass", Color.WHITE)
	if van:
		g.loft([[c.rf, gs.call(roof - 0.03, gw0, gw1)], [c.ws, gs.call(belt + 0.02, gw0, gw0 - 0.02)]], false)
		g.loft([[c.rf - 1.1, gs.call(roof - 0.25, hw + 0.002, hw - 0.04)], [c.rf - 0.05, gs.call(roof - 0.25, hw + 0.002, hw - 0.04)]], false)
	else:
		g.loft([[c.rg, gs.call(belt + 0.03, gw0, gw0 - 0.02)], [c.rr, gs.call(roof - 0.03, gw0 - 0.04, gw1)], [c.rf, gs.call(roof - 0.03, gw0 - 0.04, gw1)], [c.ws, gs.call(belt + 0.02, gw0, gw0 - 0.02)]], false)
	g.mat("car", Color(1, 1, 1), true)
	if van:
		g.loft([[zr + 0.05, _sec(hw, belt - 0.05, roof, 0.14)], [c.rf - 1.15, _sec(hw, belt - 0.05, roof, 0.14)], [c.rf, _sec(hw - 0.02, roof - 0.35, roof, 0.14)]])
		g.loft([[c.rf - 0.05, _sec(gw1 + 0.02, roof - 0.04, roof, 0.03)], [c.rf + 0.05, _sec(gw1, roof - 0.05, roof - 0.01, 0.03)]])
	else:
		g.loft([[c.rr - 0.06, _sec(gw1 + 0.03, roof - 0.05, roof + 0.01, 0.04)], [c.rf + 0.06, _sec(gw1 + 0.03, roof - 0.05, roof + 0.01, 0.04)]])
		for s in [-1.0, 1.0]:
			g.bar(Vector3(s * (gw0 - 0.01), belt, c.ws - 0.05), Vector3(s * (gw1 + 0.02), roof - 0.02, c.rf + 0.02), 0.035, 5)
			g.bar(Vector3(s * (gw0 - 0.01), belt, c.rg + 0.05), Vector3(s * (gw1 + 0.02), roof - 0.02, c.rr - 0.02), 0.05, 5)
			var zb := lerpf(c.rr, c.rf, 0.48)
			g.bar(Vector3(s * (gw0 - 0.005), belt, zb), Vector3(s * (gw1 + 0.03), roof - 0.02, zb), 0.035, 5)
			g.box(s * hw - 0.06 if s > 0 else -hw - 0.04, belt + 0.02, c.ws - 0.2, s * hw + 0.04 if s > 0 else -hw + 0.06, belt + 0.12, c.ws - 0.05)
	if kind in ["sports", "muscle"]:
		g.box(-hw * 0.8, tail, zr + 0.08, hw * 0.8, tail + 0.05, zr + 0.3)   # spoiler lip
	if pickup:
		var bz0 := zr + 0.05
		var bz1: float = c.rg - 0.1
		g.box(-hw, y0, bz0, hw, 0.82, bz1)
		g.box(-hw, 0.82, bz0, -hw + 0.06, belt, bz1); g.box(hw - 0.06, 0.82, bz0, hw, belt, bz1)
		g.box(-hw, 0.82, bz0, hw, belt, bz0 + 0.06)
		g.box(-hw, 0.82, bz1 - 0.06, hw, belt + 0.02, bz1)
	g.mat("plastic", Color(0.07, 0.07, 0.07))
	g.box(-hw * 0.95, y0 - 0.02, zf - 0.2, hw * 0.95, y0 + 0.2, zf + 0.04)
	g.box(-hw * 0.95, y0 - 0.02, zr - 0.04, hw * 0.95, y0 + 0.2, zr + 0.2)
	g.box(-hw - 0.01, y0, zr + 0.6, hw + 0.01, y0 + 0.07, zf - 0.6)
	g.box(-hw * 0.5, c.hood - 0.38, zf - 0.04, hw * 0.5, c.hood - 0.2, zf + 0.01)
	g.mat("chrome", Color(0.85, 0.86, 0.88))
	for s in [-1.0, 1.0]:
		for zz in [lerpf(c.rf, c.ws, 0.1), lerpf(c.rr, c.rf, 0.35)]:
			g.box(s * hw - 0.012, belt - 0.12, zz - 0.07, s * hw + 0.012, belt - 0.1, zz + 0.07)
	g.mat("paint", Color(0.92, 0.92, 0.88))
	g.box(-0.16, y0 + 0.24, zr + 0.13, 0.16, y0 + 0.4, zr + 0.14)
	g.box(-0.16, y0 + 0.04, zf + 0.04, 0.16, y0 + 0.16, zf + 0.05)
	var wb := L * 0.6 * 0.5 + 0.1
	g.mat("paint", Color(0.02, 0.02, 0.02))
	for z in [-wb, wb]:
		for s in [-1.0, 1.0]:
			g.push(); g.translate(s * (hw + 0.002), tr + 0.04, z); g.rotate_z(PI * 0.5)
			g.lathe([Vector2(tr + 0.035, 0.0), Vector2(tr + 0.035, 0.004)], 14, true)
			g.pop()


## One wheel: tyre + rim with spokes. Axle along X (VehicleWheel3D convention).
static func wheel(radius: float, width: float, style_id: String, rim: Color) -> Node3D:
	var w := Node3D.new()
	var tyre := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = width
	cm.radial_segments = 20
	cm.rings = 1
	tyre.mesh = cm
	tyre.rotation.z = PI * 0.5
	tyre.material_override = _shared("tyre", func(): return _plain(Color(0.06, 0.06, 0.06), 0.85))
	w.add_child(tyre)
	var rm := _plain(rim, 0.25, 0.85)
	var info: Dictionary = VehicleCatalog.WHEELS.get(style_id, VehicleCatalog.WHEELS.steel)
	for side in [-1.0, 1.0]:
		var disc := MeshInstance3D.new()
		var dm := CylinderMesh.new()
		dm.top_radius = radius * (0.66 if int(info.spokes) > 0 else 0.6)
		dm.bottom_radius = dm.top_radius
		dm.height = 0.02
		dm.radial_segments = 16
		disc.mesh = dm
		disc.rotation.z = PI * 0.5
		disc.position.x = side * (width * 0.5 + 0.002)
		disc.material_override = rm if int(info.spokes) == 0 else _shared("hub", func(): return _plain(Color(0.12, 0.12, 0.13), 0.5, 0.5))
		w.add_child(disc)
		var spokes := int(info.spokes)
		for i in spokes:
			var sp := MeshInstance3D.new()
			var sb := BoxMesh.new()
			sb.size = Vector3(0.025, radius * 0.62, 0.035 if spokes < 12 else 0.018)
			sp.mesh = sb
			sp.material_override = rm
			var ang := TAU * i / spokes
			sp.transform = Transform3D(Basis(Vector3.RIGHT, ang), Vector3(side * (width * 0.5 + 0.012), 0, 0) + Basis(Vector3.RIGHT, ang) * Vector3(0, radius * 0.33, 0))
			w.add_child(sp)
		if spokes > 0:
			var hub := MeshInstance3D.new()
			var hc := CylinderMesh.new()
			hc.top_radius = radius * 0.16
			hc.bottom_radius = radius * 0.16
			hc.height = 0.04
			hub.mesh = hc
			hub.rotation.z = PI * 0.5
			hub.position.x = side * (width * 0.5 + 0.02)
			hub.material_override = rm
			w.add_child(hub)
	return w
