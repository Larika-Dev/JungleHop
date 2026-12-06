extends Node
## Screenshots of the economy features in the real city:
##   xvfb-run godot --path godot res://economy/tests/econ_shots.tscn -- <outdir>

var out := "/tmp/econ"
var p: Node3D


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	Settings.fullscreen = false
	Settings.apply()
	get_window().size = Vector2i(1280, 720)
	GameState.player_profile = GameState.default_profile()
	var city: Node3D = load("res://world/city.tscn").instantiate()
	get_tree().root.add_child.call_deferred(city)
	for i in 20:
		await get_tree().process_frame
	GameClock.set_time(1, 13, 0)
	p = GameState.get_player()
	var bank := get_node("/root/Bank")
	var prop := get_node("/root/Property")
	var w: Node = GameState.world.get_node("EconomyWorld")
	# 1. ATM on the bank's facade.
	var atm: Dictionary = w.atms[0]
	var ap: Vector3 = atm.pos
	var fwd: Vector3 = -(atm.node as Node3D).global_basis.z
	await look_at_from(ap + fwd * 2.2 + Vector3(0.8, 0, 0), ap + Vector3(0, 1.2, 0))
	await shot("01-bank-atm")
	# 2. Teller counter in the banking hall.
	var t: Node3D = w.teller
	await look_at_from(t.global_position + t.global_basis.z * 4.5, t.global_position + Vector3(0, 1.3, 0))
	await shot("02-teller-window")
	# 3. ATM screen.
	var s: Control = load("res://economy/ui/atm_screen.gd").new()
	UI.open_panel(s)
	UI.center(s)
	bank.set_pin("1234")
	await frames(5)
	s._go("menu")
	await shot("03-atm-screen")
	UI.close_all()
	# Fill some history.
	bank.direct_deposit(612.40, "Pamlico Coffee House", "", {"gross": 760.0, "tax": 147.6, "net": 612.4, "hours": 38.0, "period_start_day": 1, "period_end_day": 7})
	bank.charge(6.25, "Buy a coffee at Pamlico Coffee House", "food")
	bank.charge(48.0, "Buy groceries", "food")
	bank.charge(54.0, "Linen & Lamb", "shopping")
	bank.open_savings()
	bank.transfer("checking", "savings", 200.0)
	# 4. Lease an apartment and look at a for-rent sign near a listed house.
	var house: Dictionary = {}
	for l in prop.listings({"kind": "house"}):
		house = l
		break
	var hb: String = house.building_id
	var front: Vector3 = prop.front_of(hb, 9.0)
	await look_at_from(front + Vector3(0, 0.1, 0), prop.front_of(hb, 1.0) + Vector3(0, 1.5, 0))
	await frames(30)
	await shot("04-listing-sign")
	# 5. Homes panel, listing detail.
	prop.open_properties(str(house.id))
	await shot("05-listing-detail")
	UI.close_all()
	# 6. Rent an apartment, buy a sofa, place it.
	bank.credit(9000.0, "Savings from home", "income")
	var apt: String = str(prop.listings({"kind": "apartment"})[0].id)
	print("lease: ", prop.sign_lease(apt))
	await frames(5)
	var ep: Vector3 = prop.entry_position(apt)
	var rc: Vector3 = CityData.room_world_center(CityData.room_at(ep + Vector3(0, 0.3, 0)).get("roomId", ""))
	await look_at_from(ep, Vector3(rc.x, ep.y, rc.z))
	await frames(20)
	prop.holdings[apt].storage.append(1)
	prop.holdings[apt].storage.append(4)
	var dm: Node = GameState.world.get_node("DecorManager")
	dm.start(apt)
	await frames(10)
	p._pitch = -0.75
	await frames(10)
	await shot("06-decorate")
	dm._place()
	dm.stop()
	await frames(10)
	await shot("07-placed-sofa")
	# 7. Finances.
	bank.open_finances()
	await shot("08-finances")
	UI.close_all()
	print("done")
	get_tree().quit()


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func look_at_from(from: Vector3, target: Vector3) -> void:
	var d := target - from
	p.teleport(from, atan2(-d.x, -d.z))
	p.appearance.visible = false
	p._pitch = -0.12
	await frames(12)


func shot(name: String) -> void:
	await frames(10)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("shot ", name)
