extends Node
## Macro close-ups of every material family, a few centimetres to 40 cm from the surface, to check
## millimetre surface detail. Builds its own small scene (no city load), so it is quick under lavapipe.
## xvfb-run -a godot --path godot --rendering-driver vulkan res://tests/micro_shots.tscn -- <outdir> [shot...]

const FAR := Vector3(1480.0, 0.0, 1210.0)   # far from the origin: proves world-space detail stays stable

var cam: Camera3D
var shots: Array = []


func _lin(hex: String) -> Color:
	return Color(hex).srgb_to_linear()


func _quad(at: Vector3, size: Vector2, col: Color, mat: Material, vertical := false, uv := Vector2.ZERO, uv2 := Vector2.ZERO) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 24
	for j in n:
		for i in n:
			for c in [Vector2(i, j), Vector2(i + 1, j), Vector2(i + 1, j + 1), Vector2(i, j), Vector2(i + 1, j + 1), Vector2(i, j + 1)]:
				var u: float = (c.x / n - 0.5) * size.x
				var v: float = (c.y / n - 0.5) * size.y
				st.set_color(col)
				st.set_uv(uv)
				st.set_uv2(uv2)
				if vertical:
					st.set_normal(Vector3(0, 0, 1))
					st.add_vertex(Vector3(u, -v + size.y * 0.5, 0))
				else:
					st.set_normal(Vector3.UP)
					st.add_vertex(Vector3(u, 0, v))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	add_child(mi)
	mi.global_position = at
	return mi


func _shader(path: String, params := {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


func _ready() -> void:
	var args: Array = OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://micro"
	DirAccess.make_dir_recursive_absolute(out)
	get_window().size = Vector2i(1280, 720)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.ssao_enabled = true
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-32, 40, 0)   # low afternoon sun rakes across the surfaces
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	add_child(sun)
	cam = Camera3D.new()
	cam.fov = 50
	cam.near = 0.01
	add_child(cam)

	var g := "res://world/shaders/ground.gdshader"
	var road := _shader(g, {"lift": 0.015})
	var terr := _shader(g)
	var fac := _shader("res://world/shaders/facade.gdshader")
	# ground: asphalt, concrete sidewalk, brick pavers, lawn (palette colours, linear as in the map)
	_quad(FAR, Vector2(4, 4), _lin("#4A4B4D"), road)
	_quad(FAR + Vector3(6, 0, 0), Vector2(4, 4), _lin("#A6A29A"), road)
	_quad(FAR + Vector3(12, 0, 0), Vector2(4, 4), _lin("#9A4F3A"), road)
	_quad(FAR + Vector3(18, 0, 0), Vector2(4, 4), _lin("#5E7F3A"), terr)
	# walls: campus brick and painted stucco (alpha 1.0 = classify by colour)
	var bc := _lin("#8E3B2E"); bc.a = 1.0
	var wc := _lin("#E9E4D8"); wc.a = 1.0
	_quad(FAR + Vector3(0, 0, 20), Vector2(4, 3), bc, fac, true)
	_quad(FAR + Vector3(6, 0, 20), Vector2(4, 3), wc, fac, true)
	# interiors: oak floor, painted wall
	var wood := _shader("res://world/shaders/interior.gdshader", {"albedo": Color("#A47A4F"), "pattern": 1, "base_rough": 0.5})
	var paint := _shader("res://world/shaders/interior.gdshader", {"albedo": Color("#EFE8D8"), "pattern": 0})
	_quad(Vector3(-40, 0, 40), Vector2(4, 4), Color.WHITE, wood)
	_quad(Vector3(-34, 0, 40), Vector2(4, 3), Color.WHITE, paint, true)
	# street prop (painted iron, sRGB vertex colour, UV = roughness/metal) and a car body
	_quad(Vector3(-40, 0, 60), Vector2(2, 2), Color("#1F3A2E"), _shader("res://world/shaders/prop.gdshader", {"instanced": false}), true, Vector2(0.55, 0.0))
	var car: Node3D = CarMesh.build(VehicleCatalog.get_model("arden_civis"), Color("#7a1c22"))
	add_child(car)
	car.global_position = Vector3(-60, 0, 60)
	# furniture: sofa (walnut + fabric), kitchen island (laminate, steel, marble)
	var sofa: Node3D = load("res://furniture/models/001_three_seat_sofa.glb").instantiate()
	add_child(sofa)
	sofa.global_position = Vector3(-80, 0, 0)
	var isl: Node3D = load("res://furniture/models/020_kitchen_island.glb").instantiate()
	add_child(isl)
	isl.global_position = Vector3(-90, 0, 0)
	var floor_q := _quad(Vector3(-85, -0.001, 0), Vector2(20, 20), Color.WHITE, _shader("res://world/shaders/interior.gdshader", {"albedo": Color("#9D9A93"), "pattern": 4}))
	# a person: face and clothes
	var pop: Array = NpcPopulation.generate(12)
	var b := NpcBody.new()
	add_child(b)
	b.apply_record(pop[3])
	b.set_lod(0)
	b.set_meta("talking", true)
	b.global_position = Vector3(40, 0, -40)
	var hm: float = b._height_m

	var sofa_ab := _aabb(sofa)
	var isl_ab := _aabb(isl)
	shots = [
		["asphalt", FAR + Vector3(0, 0.22, 0.32), FAR + Vector3(0, 0, 0.0)],
		["concrete", FAR + Vector3(6, 0.2, 0.3), FAR + Vector3(6, 0, 0.0)],
		["pavers", FAR + Vector3(12, 0.25, 0.32), FAR + Vector3(12, 0, 0.0)],
		["grass", FAR + Vector3(18, 0.25, 0.32), FAR + Vector3(18, 0, 0.0)],
		["brick_wall", FAR + Vector3(0.25, 1.45, 20.3), FAR + Vector3(0.05, 1.35, 20)],
		["stucco_wall", FAR + Vector3(6.25, 1.45, 20.28), FAR + Vector3(6.05, 1.35, 20)],
		["wood_floor", Vector3(-40, 0.2, 40.28), Vector3(-40, 0, 40.0)],
		["painted_wall", Vector3(-33.8, 1.45, 40.25), Vector3(-34, 1.35, 40)],
		["painted_metal", Vector3(-39.8, 1.05, 60.22), Vector3(-40, 1.0, 60)],
		["car_paint", Vector3(-60.0 + 0.35, 1.2, 60.0 + 2.2), Vector3(-60.0, 0.75, 60.0 + 1.4)],
		["sofa_fabric", sofa_ab.get_center() + Vector3(0.05, 0.2, 0.42), sofa_ab.get_center() + Vector3(0, 0.0, 0.2)],
		["island", isl_ab.get_center() + Vector3(0.15, isl_ab.size.y * 0.5 + 0.18, isl_ab.size.z * 0.5 + 0.18), isl_ab.get_center() + Vector3(0, isl_ab.size.y * 0.5, isl_ab.size.z * 0.4)],
		["face", Vector3(40.06, 0.935 * hm, -40 - 0.26), Vector3(40, 0.925 * hm, -40)],
		["shirt", Vector3(40.05, 0.7 * hm, -40 - 0.3), Vector3(40, 0.68 * hm, -40)],
	]
	var want: Array = args.slice(1)
	if not want.is_empty():
		shots = shots.filter(func(s): return s[0] in want)
	for i in 8:
		await get_tree().process_frame
	for s in shots:
		cam.global_position = s[1]
		cam.look_at(s[2])
		for i in 6:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var p: String = out.path_join(s[0] + ".png")
		get_viewport().get_texture().get_image().save_png(p)
		print("saved ", p)
	get_tree().quit()


func _aabb(n: Node) -> AABB:
	var box := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box
