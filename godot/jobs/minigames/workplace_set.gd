class_name WorkplaceSet
extends RefCounted
## Dresses a PhysicalMinigame's SubViewport so a shift happens in a place, not in a void:
## a counter body down to the floor, a back wall with backsplash, shelves stocked with
## the workplace's things, pendant lights; or, for map/floor style games, ground that
## runs out to the horizon under matching fog.
##
## Everything here is decoration: no items, no zones, nothing the rules look at.
## Built from boxes and cylinders through the mini-game's own add_box/add_cylinder so
## materials are shared and the cost stays at a few dozen draw calls.

const FLOOR_Y := -0.92  # counter tops sit at y = 0, about 92 cm off the floor

## Per theme: wall, backsplash, floor, cabinet front, fog/backdrop tint.
const THEMES := {
	"cafe": {"wall": Color("#9DB0A3"), "splash": Color("#E6E0D2"), "floor": Color("#6E4E33"), "cab": Color("#4F3524"), "air": Color("#3A3029")},
	"bar": {"wall": Color("#6E3A2C"), "splash": Color("#2B2422"), "floor": Color("#2F3133"), "cab": Color("#2B2422"), "air": Color("#140F0E")},
	"kitchen": {"wall": Color("#DCD9D2"), "splash": Color("#F4F2EC"), "floor": Color("#7A3328"), "cab": Color("#8E9396"), "air": Color("#2A2C2E")},
	"lab": {"wall": Color("#C9D6D4"), "splash": Color("#E8E6E0"), "floor": Color("#9E9A8F"), "cab": Color("#F4F5F2"), "air": Color("#3A4148")},
	"retail": {"wall": Color("#D4C59A"), "splash": Color("#F1EFEA"), "floor": Color("#9E9A8F"), "cab": Color("#3A3C3E"), "air": Color("#3B3A38")},
}


## Counter workstation: `top` is the counter top size (x wide, z deep) centred at
## (cx, cz); the top surface is at y = 0.
static func counter(mg: PhysicalMinigame, theme: String, top: Vector2, cz := 0.0) -> void:
	var t: Dictionary = THEMES.get(theme, THEMES["retail"])
	var r := RandomNumberGenerator.new()
	r.seed = hash(theme)
	var root := Node3D.new()
	root.name = "WorkplaceSet"
	mg.world_root.add_child(root)
	_air(mg, t.air)
	var back_z := cz - top.y * 0.5 - 0.22  # a working gap between counter and back wall
	# floor and the cabinet under the counter (toe kick, doors, handles)
	mg.add_box(Vector3(8, 0.02, 8), t.floor, Vector3(0, FLOOR_Y - 0.02, 0), root)
	var cab_h := -0.05 - FLOOR_Y
	mg.add_box(Vector3(top.x - 0.04, cab_h - 0.1, top.y - 0.08), t.cab, Vector3(0, FLOOR_Y + 0.1, cz - 0.02), root)
	mg.add_box(Vector3(top.x - 0.1, 0.1, top.y - 0.16), Color(0.08, 0.08, 0.08), Vector3(0, FLOOR_Y, cz - 0.04), root)
	var doors := maxi(2, int(top.x / 0.45))
	var dw := (top.x - 0.06) / doors
	for i in doors:
		var dx := -top.x * 0.5 + 0.03 + dw * (i + 0.5)
		var door := mg.add_box(Vector3(dw - 0.012, cab_h - 0.14, 0.018), t.cab.lightened(0.06), Vector3(dx, FLOOR_Y + 0.12, cz + top.y * 0.5 - 0.06), root)
		door.material_override = mg.mat(t.cab.lightened(0.06), 0.55)
		mg.add_box(Vector3(minf(0.14, dw * 0.4), 0.014, 0.022), Color("#C9A86B"), Vector3(dx, -0.16, cz + top.y * 0.5 - 0.04), root).material_override = mg.mat(Color("#C9A86B"), 0.35, 0.8)
	# back wall, backsplash band and an upper shelf of stock
	mg.add_box(Vector3(6, 3.2, 0.1), t.wall, Vector3(0, FLOOR_Y, back_z - 0.12), root)
	# back counter in the working gap, a little lower than the main one
	mg.add_box(Vector3(top.x + 0.4, -0.08 - FLOOR_Y, 0.24), t.cab.darkened(0.1), Vector3(0, FLOOR_Y, back_z + 0.06), root)
	mg.add_box(Vector3(top.x + 0.42, 0.03, 0.26), t.cab.lightened(0.1), Vector3(0, -0.08, back_z + 0.06), root)
	mg.add_box(Vector3(top.x + 0.4, 0.5, 0.02), t.splash, Vector3(0, -0.02, back_z - 0.07), root).material_override = mg.mat(t.splash, 0.25)
	_tile_lines(mg, root, top.x + 0.4, back_z - 0.055, t.splash.darkened(0.12))
	# stock stands on the back counter, seen past the main counter (items are built
	# with their base at y + 0.012, so y is just under the back counter top)
	var shelf_y := -0.062
	# Stock goes on after the game has placed its own things (this runs from the top of
	# _setup), so nothing covers a station or a drop zone that reaches the back counter.
	_stock.call_deferred(mg, theme, root, r, top, cz, shelf_y, back_z)
	# pendant lamps over the counter (only the glowing shades show; real light comes from the key)
	for lx in [-top.x * 0.3, top.x * 0.3]:
		mg.add_cylinder(0.003, 0.6, Color("#1A1A1A"), Vector3(lx, 0.92, cz - 0.05), root)
		var shade := mg.add_cylinder(0.09, 0.08, Color("#1E1F1F"), Vector3(lx, 0.86, cz - 0.05), root, 0.03)
		shade.material_override = mg.mat(Color("#1E1F1F"), 0.4, 0.6)
		var bulb := mg.add_cylinder(0.075, 0.004, Color("#FFD9A0"), Vector3(lx, 0.858, cz - 0.05), root)
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Color("#FFD9A0")
		bm.emission_enabled = true
		bm.emission = Color("#FFD9A0")
		bm.emission_energy_multiplier = 3.0
		bulb.material_override = bm


static var _blocked: Array = []


static func _stock(mg: PhysicalMinigame, theme: String, root: Node3D, r: RandomNumberGenerator, top: Vector2, cz: float, shelf_y: float, back_z: float) -> void:
	if not is_instance_valid(root):
		return
	_blocked = []
	var edge := cz - top.y * 0.5 + 0.04
	for c in mg.world_root.get_children():
		if c == root or not (c is Node3D) or c is Camera3D or c is Light3D or c is WorldEnvironment:
			continue
		var p: Vector3 = c.position
		if p.z < edge and p.y > -0.1:
			_blocked.append(Vector2(p.x - 0.16, p.x + 0.16))
	match theme:
		"cafe":
			_stock_cafe(mg, root, r, top.x, shelf_y, back_z)
		"bar":
			_stock_bar(mg, root, r, top.x, shelf_y, back_z)
		"kitchen":
			_stock_kitchen(mg, root, r, top.x, shelf_y, back_z)
		"lab":
			_stock_lab(mg, root, r, top.x, shelf_y, back_z)
		_:
			_stock_retail(mg, root, r, top.x, shelf_y, back_z)


## True when a stock item spanning x0..x1 would sit behind one of the game's own things.
static func _taken(x0: float, x1: float) -> bool:
	for b in _blocked:
		if x1 > b.x and x0 < b.y:
			return true
	return false


## Floor or map style game: the play surface continues as ground to the horizon.
static func ground(mg: PhysicalMinigame, color: Color, air: Color, grid := 0.0) -> void:
	var root := Node3D.new()
	root.name = "WorkplaceSet"
	mg.world_root.add_child(root)
	_air(mg, air)
	# daylight-neutral key so floors and aprons keep their real colour instead of going cream
	for c in mg.world_root.get_children():
		if c is DirectionalLight3D and c.shadow_enabled:
			c.light_color = Color("#FFF4E5")  # SUN_NOON
			c.light_energy = 1.05
		elif c is WorldEnvironment:
			c.environment.ambient_light_energy = 0.4
			c.environment.tonemap_exposure = 1.0
	mg.add_box(Vector3(30, 0.02, 30), color, Vector3(0, -0.035, 0), root)
	if grid > 0.0:
		var line := color.darkened(0.15)
		var n := int(3.0 / grid)
		for i in range(-n, n + 1):
			var o := i * grid
			mg.add_box(Vector3(6, 0.002, 0.006), line, Vector3(0, -0.015, o), root)
			mg.add_box(Vector3(0.006, 0.002, 6), line, Vector3(o, -0.015, 0), root)


## Backdrop colour + depth fog so the set fades out instead of ending at a hard edge.
static func _air(mg: PhysicalMinigame, air: Color) -> void:
	for c in mg.world_root.get_children():
		if c is WorldEnvironment:
			var e: Environment = c.environment
			e.background_mode = Environment.BG_COLOR
			e.background_color = air
			e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			e.ambient_light_color = air.lerp(Color("#FFE8C8"), 0.55)
			e.ambient_light_energy = 0.5
			e.fog_enabled = true
			e.fog_light_color = air
			e.fog_mode = Environment.FOG_MODE_DEPTH
			e.fog_density = 1.0
			e.fog_depth_begin = 2.2
			e.fog_depth_end = 7.0
			e.fog_depth_curve = 1.4
			e.fog_sky_affect = 1.0


static func _tile_lines(mg: PhysicalMinigame, root: Node3D, w: float, z: float, c: Color) -> void:
	for k in range(1, 7):
		mg.add_box(Vector3(w, 0.002, 0.004), c, Vector3(0, -0.02 + k * 0.075, z), root)


static func _bottle(mg: PhysicalMinigame, root: Node3D, pos: Vector3, c: Color, h := 0.2, r := 0.03) -> void:
	var body := mg.add_cylinder(r, h * 0.7, c, pos, root)
	body.material_override = mg.mat(c, 0.15, 0.1)
	mg.add_cylinder(r * 0.35, h * 0.3, c.darkened(0.2), pos + Vector3(0, h * 0.7, 0), root, r * 0.3)


static func _stock_cafe(mg: PhysicalMinigame, root: Node3D, r: RandomNumberGenerator, w: float, y: float, bz0: float) -> void:
	var bz := bz0 + 0.06
	var x := -w * 0.5
	while x < w * 0.5 - 0.08:
		if _taken(x - 0.03, x + 0.16):
			x += 0.04
			continue
		match r.randi() % 3:
			0:  # glass jar of beans
				var jar := mg.add_cylinder(0.045, 0.14, Color(0.85, 0.9, 0.92, 0.45), Vector3(x + 0.05, y + 0.012, bz - 0.03), root)
				jar.material_override = mg.mat(Color(0.85, 0.9, 0.92, 0.45), 0.05)
				mg.add_cylinder(0.04, 0.09, Color("#3E2A1E"), Vector3(x + 0.05, y + 0.014, bz - 0.03), root)
				mg.add_cylinder(0.047, 0.02, Color("#4F3524"), Vector3(x + 0.05, y + 0.152, bz - 0.03), root)
				x += 0.12
			1:  # stack of cups
				for k in 4:
					mg.add_cylinder(0.032, 0.05, Color("#F3F0E8"), Vector3(x + 0.04, y + 0.012 + k * 0.022, bz - 0.03), root, 0.04)
				x += 0.1
			_:  # syrup bottles
				for k in 2:
					_bottle(mg, root, Vector3(x + 0.03 + k * 0.06, y + 0.012, bz - 0.03), [Color("#C9A86B"), Color("#B23A26"), Color("#6B4A2A")][r.randi() % 3], 0.22, 0.024)
				x += 0.14
	# chalk menu board
	mg.add_box(Vector3(0.62, 0.34, 0.02), Color("#4F3524"), Vector3(0, 0.2, bz0 - 0.06), root)
	mg.add_box(Vector3(0.58, 0.3, 0.022), Color("#22262A"), Vector3(0, 0.22, bz0 - 0.06), root)
	var menu := mg.add_label("ESPRESSO  2.75\nLATTE  4.50\nAMERICANO  3.25\nSYRUP  +0.75", Vector3(0, 0.37, bz0 - 0.04), 0.026, root, Color("#F2EDE1"))
	menu.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	menu.no_depth_test = false
	menu.outline_size = 0


static func _stock_bar(mg: PhysicalMinigame, root: Node3D, r: RandomNumberGenerator, w: float, y: float, bz0: float) -> void:
	var bz := bz0 + 0.06
	# walnut back-bar panel with a warm lit edge along the back counter
	mg.add_box(Vector3(w + 0.3, 0.42, 0.012), Color("#4F3524"), Vector3(0, y + 0.012, bz0 - 0.055), root)
	var strip := mg.add_box(Vector3(w + 0.3, 0.008, 0.02), Color("#FFB765"), Vector3(0, y + 0.43, bz0 - 0.05), root)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color("#FFB765")
	sm.emission_enabled = true
	sm.emission = Color("#FFB765")
	sm.emission_energy_multiplier = 2.5
	strip.material_override = sm
	# glassware racks (clear, so they never read as the bottles you pour from) and beer taps
	var glass := mg.mat(Color(0.86, 0.92, 0.95, 0.35), 0.05)
	var x := -w * 0.5 + 0.04
	while x < w * 0.5 - 0.04:
		if _taken(x - 0.03, x + 0.16):
			x += 0.04
			continue
		if r.randf() < 0.25:  # tap tower
			var steel := mg.mat(Color("#C0C4C6"), 0.2, 1.0)
			mg.add_box(Vector3(0.16, 0.03, 0.05), Color("#C0C4C6"), Vector3(x + 0.08, y + 0.17, bz - 0.03), root).material_override = steel
			mg.add_cylinder(0.012, 0.17, Color("#C0C4C6"), Vector3(x + 0.08, y + 0.012, bz - 0.03), root).material_override = steel
			for k in 3:
				mg.add_cylinder(0.008, 0.08, [Color("#142B4E"), Color("#B87333"), Color("#2F3F33")][k], Vector3(x + 0.03 + k * 0.05, y + 0.2, bz - 0.01), root)
			x += 0.2
		else:  # two rows of glasses
			for row in 2:
				for k in 3:
					var g := mg.add_cylinder(0.022, 0.06 + row * 0.03, Color.WHITE, Vector3(x + k * 0.05, y + 0.012, bz - 0.06 + row * 0.06), root, 0.026)
					g.material_override = glass
			x += 0.17


static func _stock_kitchen(mg: PhysicalMinigame, root: Node3D, r: RandomNumberGenerator, w: float, y: float, bz0: float) -> void:
	var bz := bz0 + 0.06
	var steel := Color("#C0C4C6")
	var x := -w * 0.5 + 0.06
	while x < w * 0.5 - 0.06:
		if _taken(x - 0.03, x + 0.16):
			x += 0.04
			continue
		match r.randi() % 3:
			0:  # stock pot
				var pot := mg.add_cylinder(0.07, 0.12, steel, Vector3(x + 0.04, y + 0.012, bz - 0.03), root)
				pot.material_override = mg.mat(steel, 0.3, 0.9)
				x += 0.17
			1:  # sauce bottles
				for k in 3:
					_bottle(mg, root, Vector3(x + k * 0.05, y + 0.012, bz - 0.03), [Color("#B3201B"), Color("#E8B923"), Color("#F3F0E8")][k], 0.17, 0.02)
				x += 0.17
			_:  # plates
				for k in 5:
					mg.add_cylinder(0.08, 0.008, Color("#F4F2EC"), Vector3(x + 0.05, y + 0.012 + k * 0.009, bz - 0.04), root)
				x += 0.18
	# ticket rail with order slips
	mg.add_box(Vector3(w * 0.8, 0.02, 0.03), steel, Vector3(0, 0.4, bz0 - 0.04), root).material_override = mg.mat(steel, 0.3, 0.9)
	for i in 5:
		var tx := -w * 0.3 + i * w * 0.15
		mg.add_box(Vector3(0.07, 0.1, 0.004), Color("#F2EDE1"), Vector3(tx, 0.31, bz0 - 0.03), root).rotation.z = r.randf_range(-0.08, 0.08)


static func _stock_lab(mg: PhysicalMinigame, root: Node3D, r: RandomNumberGenerator, w: float, y: float, bz0: float) -> void:
	var bz := bz0 + 0.06
	var x := -w * 0.5 + 0.05
	var cols := [Color("#9CC7C2"), Color("#E8B923"), Color("#80B4D9"), Color("#B8577A"), Color("#F4F5F2")]
	while x < w * 0.5 - 0.05:
		if _taken(x - 0.03, x + 0.16):
			x += 0.04
			continue
		if r.randf() < 0.6:  # reagent bottle with label
			var c: Color = cols[r.randi() % cols.size()]
			var b := mg.add_cylinder(0.03, 0.12, Color(0.6, 0.42, 0.25, 0.8), Vector3(x, y + 0.012, bz - 0.03), root)
			b.material_override = mg.mat(Color(0.6, 0.42, 0.25, 0.8), 0.08)
			mg.add_cylinder(0.031, 0.04, c, Vector3(x, y + 0.05, bz - 0.03), root)
			mg.add_cylinder(0.016, 0.025, Color("#1E1F1F"), Vector3(x, y + 0.132, bz - 0.03), root)
			x += 0.08
		else:  # tip boxes
			mg.add_box(Vector3(0.12, 0.07, 0.08), cols[r.randi() % cols.size()], Vector3(x + 0.04, y + 0.012, bz - 0.04), root)
			x += 0.15
	# upper cabinets
	var cab := Color("#F4F5F2")
	mg.add_box(Vector3(w + 0.2, 0.36, 0.3), cab, Vector3(0, 0.5, bz0 + 0.02), root)
	for i in 4:
		var cx := -w * 0.375 + i * w * 0.25
		mg.add_box(Vector3(0.01, 0.09, 0.015), Color("#8E9396"), Vector3(cx + 0.1, 0.53, bz0 + 0.175), root)
	# safety sign
	var sign := mg.add_label("GLOVES + EYEWEAR\nAT ALL TIMES", Vector3(w * 0.38, 0.32, bz0 - 0.04), 0.018, root, Color("#142B4E"))
	sign.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	sign.no_depth_test = false
	sign.outline_size = 0
	mg.add_box(Vector3(0.2, 0.08, 0.004), Color("#F4F2EC"), Vector3(w * 0.38, 0.28, bz0 - 0.05), root)


static func _stock_retail(mg: PhysicalMinigame, root: Node3D, r: RandomNumberGenerator, w: float, y: float, bz0: float) -> void:
	var bz := bz0 + 0.06
	var cols := [Color("#C7522A"), Color("#E0B341"), Color("#4C7A8C"), Color("#7E9C5B"), Color("#B8577A"), Color("#142B4E")]
	for row in 2:
		var sy := y + row * 0.13
		if row == 1:
			mg.add_box(Vector3(w + 0.2, 0.025, 0.2), Color("#3A3C3E"), Vector3(0, sy, bz - 0.02), root)
		var x := -w * 0.5 + 0.04
		while x < w * 0.5 - 0.06:
			if _taken(x - 0.03, x + 0.16):
				x += 0.04
				continue
			var bw := 0.035 + r.randf() * 0.03
			var bh := 0.05 + r.randf() * 0.05
			mg.add_box(Vector3(bw, bh, 0.06), cols[r.randi() % cols.size()], Vector3(x + bw * 0.5, sy + 0.012, bz - 0.04), root)
			x += bw + 0.01
	# price rail and a store sign
	mg.add_box(Vector3(w + 0.2, 0.022, 0.006), Color("#F3F0E8"), Vector3(0, y - 0.02, bz + 0.08), root)
