extends Node3D
## Renders every catalog car in a row: xvfb-run godot --path godot res://vehicles/tests/car_gallery.tscn -- out.png

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://car_gallery.png"
	get_window().size = Vector2i(1600, 900)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.7, 0.75, 0.8)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.62, 0.65)
	e.ambient_light_energy = 0.6
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-50), deg_to_rad(-35), 0)
	sun.shadow_enabled = true
	add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(200, 200)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.35, 0.35, 0.36)
	ground.material_override = gm
	add_child(ground)
	var ids := VehicleCatalog.ids()
	var cols := VehicleCatalog.COLORS.keys()
	var wheels := VehicleCatalog.WHEELS.keys()
	for i in ids.size():
		var m := VehicleCatalog.get_model(ids[i])
		var body := CarMesh.build(m, VehicleCatalog.color_of(cols[i % cols.size()]), ["gloss", "metallic", "pearl", "matte"][i % 4], 0, "CM-%04d" % i)
		var row := i / 5
		var col := i % 5
		body.position = Vector3((col - 2) * 6.0, 0, row * -7.0)
		body.rotation.y = deg_to_rad(35)
		add_child(body)
		var r := float(body.get_meta("wheel_radius"))
		var wb := float(body.get_meta("wheel_base"))
		var tr := float(body.get_meta("track"))
		for k in 4:
			var w := CarMesh.wheel(r, 0.22, wheels[(i + k / 4) % wheels.size()], Color(0.8, 0.8, 0.82))
			w.position = Vector3(tr if k % 2 == 0 else -tr, r, wb * 0.5 if k < 2 else -wb * 0.5)
			body.add_child(w)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 9, 13)
	cam.look_at_from_position(cam.position, Vector3(0, 0, -6))
	cam.fov = 55
	add_child(cam)
	cam.make_current()
	for f in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	get_tree().quit()
