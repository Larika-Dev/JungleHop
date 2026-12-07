extends Node
## Fresh screenshot tour of the current build (not committed).
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path godot --rendering-driver vulkan res://tests/latest_shots.tscn -- <outdir> [only...]

var out := "/tmp/latest"
var only: Array = []
var p: Node3D


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func wait_s(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func want(name: String) -> bool:
	return only.is_empty() or only.has(name)


func snap(name: String, n: int = 25) -> void:
	await frames(n)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("SHOT ", name)


## Stand at ground (x, z), face yaw, eye pitch, third-person camera behind the player.
func stand(x: float, z: float, yaw: float, pitch: float, third := true) -> void:
	var y: float = GameState.world.ground_height(Vector3(x, 80.0, z)) + 0.1
	p.flying = false
	p.teleport(Vector3(x, y, z), yaw)
	p._set_view(third)
	p.appearance.visible = true
	p._pitch = pitch
	await frames(10)


func look_from(from: Vector3, target: Vector3) -> void:
	var d := target - from
	p.flying = true
	p.teleport(from - Vector3(0, 1.62, 0), atan2(-d.x, -d.z))
	p._set_view(false)
	p.appearance.visible = false
	p._pitch = atan2(d.y, Vector2(d.x, d.z).length())
	await frames(12)


func set_hour(h: float) -> void:
	GameClock.set_time(GameClock.day, int(h), int(fmod(h, 1.0) * 60.0))


## Pull up to `count` loaded NPC bodies into a loose group in front of the player.
func gather_npcs(count: int, dist: float) -> Array:
	var bodies: Array = NPCs.loaded_bodies()
	var fwd: Vector3 = -p.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	var right := Vector3(-fwd.z, 0, fwd.x)
	var used: Array = []
	for i in mini(count, bodies.size()):
		var b: Node3D = bodies[i]
		var off: Vector3 = fwd * (dist + (i % 3) * 2.5) + right * ((i % 5) - 2) * 1.6
		var pos: Vector3 = p.global_position + off
		pos.y = GameState.world.ground_height(Vector3(pos.x, 80.0, pos.z))
		b.set_meta("talking", true)
		b.global_position = pos
		b.rotation.y = randf() * TAU
		b.set_lod(0)
		used.append(b)
	return used


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ph := Node.new()
	get_tree().root.add_child.call_deferred(ph)
	await get_tree().process_frame
	get_tree().current_scene = ph
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	for i in range(1, args.size()):
		only.append(args[i])
	DirAccess.make_dir_recursive_absolute(out)
	Settings.fullscreen = false
	Settings.apply()
	get_window().size = Vector2i(1600, 900)
	get_tree().set_meta("shown_controls_hint", true)
	await _run()
	print("LATEST SHOTS DONE")
	get_tree().quit()


func _run() -> void:
	var title: Node = load("res://ui/title_screen.tscn").instantiate()
	get_tree().root.add_child.call_deferred(title)
	if want("01-title"):
		await snap("01-title", 60)
	title.queue_free()
	await frames(2)
	var prof: Dictionary = GameState.default_profile()
	prof["name"] = "Alex Rivera"
	prof["age"] = 21
	TitleScreen.start_new(prof)
	await wait_s(4.0)
	p = GameState.get_player()
	for i in 80:
		if NPCs.ready_state:
			break
		await wait_s(0.5)
	GameClock.paused = true

	# Streets and people
	if want("02-hamilton-street"):
		set_hour(15.5)
		await stand(-190.0, 8.2, PI * 0.5 + 0.25, -0.12)
		await wait_s(3.0)
		gather_npcs(10, 6.0)
		await snap("02-hamilton-street", 40)
	if want("03-conversation"):
		set_hour(14.0)
		await stand(-6.0, 7.5, PI * 0.5, -0.2, false)
		await wait_s(2.0)
		var bodies: Array = NPCs.loaded_bodies()
		if bodies.size() > 0:
			var near: Node3D = bodies[0]
			var pos: Vector3 = p.global_position + (-p.global_transform.basis.z * 2.3)
			pos.y = GameState.world.ground_height(Vector3(pos.x, 80.0, pos.z))
			near.set_meta("talking", true)
			near.set_lod(0)
			near.global_position = pos
			near.look_at(p.global_position * Vector3(1, 0, 1) + Vector3(0, pos.y, 0), Vector3.UP, false)
			Dialogue.open_conversation(near)
			await snap("03-conversation", 40)
			UI.close_all()
			await frames(3)

	# Job / career
	if want("04-job-shift"):
		var hired := ""
		for jid in JobSystem.jobs:
			if str(JobSystem.jobs[jid].get("minigame", "")) == "barista_bar" and JobSystem.can_apply(jid) == "":
				var r: Dictionary = JobSystem.apply(jid)
				if r.get("ok", true):
					hired = jid
					break
		print("hired: ", hired)
		if hired != "":
			var win: Dictionary = JobSystem.shift_window(hired, GameClock.day)
			var d := GameClock.day
			while win.is_empty() and d < GameClock.day + 7:
				d += 1
				win = JobSystem.shift_window(hired, d)
			if win.has("start"):
				var m: int = int(win.start) + 10
				GameClock.set_time(m / 1440, (m % 1440) / 60, m % 60)
			print("start shift: ", JobSystem.start_shift(hired, true))
			await snap("04-job-shift", 60)
			for i in 4:
				JobSystem.report_round(1.0)
			JobSystem.end_shift()
			UI.close_all()
			await frames(3)
		if JobSystem.has_method("open_career_panel"):
			pass

	# Bank
	var w: Node = GameState.world.get_node_or_null("EconomyWorld")
	set_hour(13.0)
	if w and want("05-bank-atm"):
		var atm: Dictionary = w.atms[0]
		var ap: Vector3 = atm.pos
		var fwd: Vector3 = -(atm.node as Node3D).global_basis.z
		await look_from(ap + fwd * 2.4 + Vector3(0.8, 1.6, 0), ap + Vector3(0, 1.2, 0))
		await snap("05-bank-atm", 30)
	if want("06-atm-screen"):
		var s: Control = load("res://economy/ui/atm_screen.gd").new()
		UI.open_panel(s)
		UI.center(s)
		Bank.set_pin("1234")
		await frames(5)
		s._go("menu")
		await snap("06-atm-screen", 20)
		UI.close_all()
	Bank.direct_deposit(612.40, "Pamlico Coffee House", "", {"gross": 760.0, "tax": 147.6, "net": 612.4, "hours": 38.0, "period_start_day": 1, "period_end_day": 7})
	Bank.charge(6.25, "Buy a coffee at Pamlico Coffee House", "food")
	Bank.charge(48.0, "Buy groceries", "food")
	Bank.credit(30000.0, "Savings from home", "income")

	# Apartment
	if want("07-apartment"):
		var apt: String = str(Property.listings({"kind": "apartment"})[0].id)
		print("lease: ", Property.sign_lease(apt))
		await frames(5)
		var ep: Vector3 = Property.entry_position(apt)
		var rc: Vector3 = CityData.room_world_center(CityData.room_at(ep + Vector3(0, 0.3, 0)).get("roomId", ""))
		Property.holdings[apt].storage.append(1)
		var dm: Node = GameState.world.get_node_or_null("DecorManager")
		await look_from(ep + Vector3(0, 1.6, 0), Vector3(rc.x, ep.y + 0.9, rc.z))
		if dm:
			dm.start(apt)
			await frames(10)
			dm._place()
			dm.stop()
		await snap("07-apartment", 40)
	if want("08-finances"):
		Bank.open_finances()
		await snap("08-finances", 20)
		UI.close_all()

	# Dealership and driving
	set_hour(15.5)
	if want("09-dealership"):
		var xf: Transform3D = Vehicles.sites.xf["mount_motors"]
		await look_from(xf * Vector3(-14, 2.4, 28), xf * Vector3(0, 2.0, -6))
		await snap("09-dealership", 40)
	if want("10-showroom"):
		var xf2: Transform3D = Vehicles.sites.xf["mount_motors"]
		await look_from(xf2 * Vector3(12, 2.0, -3), xf2 * Vector3(-6, 0.8, -10))
		await snap("10-showroom", 40)
	if want("11-driving"):
		p.flying = false
		Life.money.add(80000.0, "shots", true)
		var res: Dictionary = Vehicles.sites.purchase("corva_sprint", {"color": "Carolina Blue", "finish": "pearl", "wheels": "split_ten", "pay": "auto"})
		print("purchase: ", res)
		await get_tree().physics_frame
		if res.get("ok", false):
			var car: Node3D = Vehicles.nodes.get(res.id)
			if car == null:
				car = Vehicles.spawn(res.id)
			var road: Dictionary = Vehicles.nearest_road(car.global_position)
			if not road.is_empty():
				var d2: Vector2 = road.dir
				var dir := Vector3(d2.x, 0, d2.y)
				var rp: Vector2 = road.point
				var sp = GameState.world.get("street_props")
				var lane: Vector3 = Vector3(rp.x, 0, rp.y) + Vector3(-dir.z, 0, dir.x) * 1.8 - dir * 12.0
				for k in [-12.0, 25.0, -35.0, 45.0, -60.0, 70.0]:
					var cand: Vector3 = Vector3(rp.x, 0, rp.y) + Vector3(-dir.z, 0, dir.x) * 1.8 + dir * k
					var blocked := false
					if sp:
						for e in sp.parked_cars_near(cand, 7.0):
							if not e.hidden:
								blocked = true
					for v in get_tree().get_nodes_in_group("vehicle"):
						if (v as Node3D).global_position.distance_to(cand + Vector3(0, (v as Node3D).global_position.y, 0)) < 7.0:
							blocked = true
					print("lane cand ", k, " blocked ", blocked)
					if not blocked:
						lane = cand
						break
				lane.y = GameState.world.ground_height(Vector3(lane.x, 50.0, lane.z)) + 0.4
				p.teleport(lane + Vector3(-dir.z, 0, dir.x) * 4.0, 0.0)
				await get_tree().physics_frame
				var c2: Node3D = Vehicles.place(res.id, lane, atan2(dir.x, dir.z))
				if c2:
					car = c2
				for i in 10:
					await get_tree().physics_frame
			p.appearance.visible = true
			p.teleport(car.global_position + Vector3(3, 0, 0), 0.0)
			Vehicles.enter_car(car, p)
			GameClock.paused = false
			Input.action_press("move_forward")
			for i in 150:
				await get_tree().physics_frame
			Input.action_release("move_forward")
			await snap("11-driving", 20)
			GameClock.paused = true
			if Vehicles.current:
				var cc = Vehicles.current
				if cc.exit_car():
					Vehicles._after_exit(cc)
			await frames(5)

	# Phone, inventory, pause, map, journal, back on the street
	await stand(-40.0, 7.5, PI * 0.5 + 0.1, -0.08)
	if want("12-phone"):
		Phone.open()
		await snap("12-phone", 30)
		UI.close_all()
		Phone._ui = null
	if want("13-inventory"):
		Inventory.add("chocolates", 2)
		Inventory.add("water_bottle", 1)
		Inventory.open_inventory()
		await snap("13-inventory", 30)
		UI.close_all()
	if want("14-pause-menu"):
		UI.open_pause_menu()
		await snap("14-pause-menu", 30)
		UI.close_all()
		get_tree().paused = false
	if want("15-map"):
		UI.open_map()
		await snap("15-map", 30)
		UI.close_all()

	# Mission
	if want("16-mission"):
		var av: Array = Missions.available()
		print("missions available: ", av.size())
		if av.size() > 0:
			var mid = av[0].get("id", "")
			print("accept ", mid, ": ", Missions.accept(str(mid)))
			Missions.track(str(mid))
		await frames(10)
		Missions.open_journal()
		await snap("16-mission", 30)
		UI.close_all()
		get_tree().paused = false

	# Police
	if want("17-police"):
		set_hour(16.0)
		await stand(-120.0, 8.0, PI * 0.5, -0.05)
		Law.commit("robbery", {"success": true, "witnesses": [{"id": "officer_test", "kind": "police", "distance": 5.0, "sees": true}]})
		GameClock.paused = false
		await wait_s(4.0)
		var officers: Array = get_tree().get_nodes_in_group("police")
		if Law.force and Law.force.get("officers") != null:
			officers = Law.force.officers
		print("officers: ", officers.size(), " wanted ", Law.wanted())
		var i := 0
		for o in officers:
			if is_instance_valid(o) and i < 3:
				var pos: Vector3 = p.global_position + (-p.global_transform.basis.z * (5.0 + i * 1.5)) + Vector3(i - 1, 0, 0) * 1.5
				pos.y = GameState.world.ground_height(Vector3(pos.x, 80.0, pos.z))
				(o as Node3D).global_position = pos
				i += 1
		GameClock.paused = true
		await snap("17-police", 20)
		if Law.has_method("surrender_now"):
			Law.surrender_now()
		if Law.has_method("serve_sentence"):
			Law.serve_sentence()
		UI.close_all()
		get_tree().paused = false

	# Night
	if want("18-night"):
		set_hour(21.5)
		await stand(-20.0, 7.5, PI * 0.5 + 0.1, -0.06)
		gather_npcs(6, 8.0)
		await wait_s(2.0)
		await snap("18-night", 50)
	if want("19-campus"):
		set_hour(10.5)
		await stand(-120.0, 320.5, PI * 0.5 + 0.15, -0.08)
		gather_npcs(8, 7.0)
		await snap("19-campus", 40)
