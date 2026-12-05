extends Node
## Vehicle screenshots: xvfb-run godot --path godot res://vehicles/tests/vehicle_shots.tscn -- <outdir>
## Views are in each site's local frame (+Z toward the road): [site, eye local pos, look-at local pos].

const VIEWS := [
	["01-mount-motors-front", "mount_motors", Vector3(-6, 3.2, 30), Vector3(0, 2.5, -6)],
	["02-showroom-inside", "mount_motors", Vector3(12, 2.0, -3), Vector3(-6, 0.8, -10)],
	["03-used-lot", "auto_exchange", Vector3(10, 3.0, 22), Vector3(-4, 1.0, -4)],
	["04-customs-bays", "ridgeline", Vector3(2, 2.6, 16), Vector3(0, 2.0, -4)],
	["05-gas-station", "gas_summit", Vector3(9, 2.4, 16), Vector3(-1, 1.6, 0)],
]


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var outdir: String = args[0] if args.size() > 0 else "user://vehicle_shots"
	DirAccess.make_dir_recursive_absolute(outdir)
	Settings.fullscreen = false
	Settings.apply()
	get_window().size = Vector2i(1600, 900)
	GameState.player_profile = GameState.default_profile()
	GameClock.set_time(1, 15, 30)
	GameClock.paused = true
	get_tree().set_meta("shown_controls_hint", true)
	var city: Node3D = load("res://world/city.tscn").instantiate()
	get_tree().root.add_child.call_deferred(city)
	for i in 20:
		await get_tree().physics_frame
	var p = GameState.get_player()
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = 1500.0
	city.add_child(cam)
	for v in VIEWS:
		if args.has("--drive-only"):
			break
		var xf: Transform3D = Vehicles.sites.xf[v[1]]
		GameClock.set_time(1, 15, 30)
		GameClock.paused = true
		p.teleport(xf * v[2], 0.0)
		cam.make_current()
		cam.look_at_from_position(xf * v[2], xf * v[3])
		for i in 40:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(outdir.path_join(v[0] + ".png"))
		print("saved ", v[0])
	# Buy a car and drive it off the lot: chase camera and HUD.
	Life.money.add(80000.0, "shots", true)
	var res: Dictionary = Vehicles.sites.purchase("corva_sprint", {"color": "Carolina Blue", "finish": "pearl", "wheels": "split_ten", "pay": "auto"})
	await get_tree().physics_frame
	if not res.get("ok", false):
		push_error("purchase failed: %s" % res)
		get_tree().quit(1)
		return
	var car: Car = Vehicles.nodes.get(res.id)
	if car == null:
		car = Vehicles.spawn(res.id)
	# Start out on the road in front of the dealership, in the right-hand lane.
	var road: Dictionary = Vehicles.nearest_road(car.global_position)
	if not road.is_empty():
		var d2: Vector2 = road.dir
		var dir := Vector3(d2.x, 0, d2.y)
		var rp: Vector2 = road.point
		var lane: Vector3 = Vector3(rp.x, 0, rp.y) + Vector3(-dir.z, 0, dir.x) * 1.8 - dir * 12.0
		lane.y = GameState.world.ground_height(Vector3(lane.x, 50.0, lane.z)) + 0.4
		p.teleport(lane + Vector3(-dir.z, 0, dir.x) * 4.0, 0.0)
		await get_tree().physics_frame
		car = Vehicles.place(res.id, lane, atan2(dir.x, dir.z))
		if car == null:
			car = Vehicles.spawn(res.id)
		for i in 10:
			await get_tree().physics_frame
	p.teleport(car.global_position + Vector3(3, 0, 0), 0.0)
	Vehicles.enter_car(car, p)
	GameClock.paused = false
	Input.action_press("move_forward")
	for i in 150:
		await get_tree().physics_frame
	Input.action_release("move_forward")
	for i in 20:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(outdir.path_join("06-driving-away.png"))
	print("saved 06-driving-away")
	get_tree().quit()
