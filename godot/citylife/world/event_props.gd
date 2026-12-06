## What random street events look and sound like when the player is near:
## a food truck with a menu board, the busker's guitar and amp, a rally banner,
## stage lights and music at the Grove, a fire alarm ringing with a strobe.
class_name EventProps
extends Node3D

const SHOW_RADIUS := 220.0
const TRUCK_MENUS := ["TACO TIME", "BILLRAM BBQ", "LOMEIN-ON-WHEELS", "WAFFLE WAGON", "DUMPLING DEPOT"]

var _props := {}   # event id -> Node3D


func _process(_d: float) -> void:
	var cl := get_node_or_null("/root/CityLife")
	if cl == null or cl.events == null:
		return
	var cam := get_viewport().get_camera_3d()
	var focus: Vector3 = cam.global_position if cam else Vector3.ZERO
	var t: float = cl.now_hours()
	var live := {}
	for e in cl.events.active:
		var c: Vector3 = e.center
		if t < float(e.start) - 0.25 or c.distance_to(focus) > SHOW_RADIUS:
			continue
		live[e.id] = true
		if not _props.has(e.id):
			var n := _build(e)
			if n:
				add_child(n)
				n.global_position = _ground(c)
				_props[e.id] = n
	for id in _props.keys():
		if not live.has(id):
			_props[id].queue_free()
			_props.erase(id)


func _ground(p: Vector3) -> Vector3:
	if not is_inside_tree():
		return p
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 30, 0), p - Vector3(0, 30, 0), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position if hit else p


func _build(e: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Event_" + str(e.id)
	match str(e.kind):
		"food_truck":
			var van := MeshInstance3D.new()
			var m := CarModel.meshes("van")
			van.mesh = m.body
			van.material_override = CarModel.paint(Color("#E0B341"))
			van.position = Vector3(0, 0, -3.5)
			van.rotation.y = PI * 0.5
			root.add_child(van)
			var awning := MeshInstance3D.new()
			var bm := BoxMesh.new(); bm.size = Vector3(3.2, 0.06, 1.2)
			awning.mesh = bm
			var am := StandardMaterial3D.new(); am.albedo_color = Color("#A8322A")
			awning.material_override = am
			awning.position = Vector3(0, 2.2, -2.3)
			root.add_child(awning)
			root.add_child(_sign(TRUCK_MENUS[hash(e.id) % TRUCK_MENUS.size()] + "\\nTacos $4  Bowls $9  Drinks $2", Vector3(0, 2.9, -2.4), 64))
		"busker":
			var amp := MeshInstance3D.new()
			var ab := BoxMesh.new(); ab.size = Vector3(0.45, 0.4, 0.3)
			amp.mesh = ab
			var mm := StandardMaterial3D.new(); mm.albedo_color = Color(0.1, 0.1, 0.1)
			amp.material_override = mm
			amp.position = Vector3(0.7, 0.2, 0.3)
			root.add_child(amp)
			var case_ := MeshInstance3D.new()
			var cb := BoxMesh.new(); cb.size = Vector3(1.0, 0.12, 0.38)
			case_.mesh = cb
			var cm := StandardMaterial3D.new(); cm.albedo_color = Color(0.25, 0.12, 0.06)
			case_.material_override = cm
			case_.position = Vector3(-0.2, 0.06, 0.9)
			root.add_child(case_)
			root.add_child(_audio(CityAudioBank.busker(), -6.0, 25.0))
		"rally":
			root.add_child(_sign("SAVE THE OAKS!\\nNO PARKING DECK ON THE QUAD", Vector3(0, 2.6, -2.0), 80))
		"concert":
			for k in 4:
				var l := OmniLight3D.new()
				l.light_color = [Color("#FF4FA3"), Color("#4FC3FF"), Color("#FFD27A"), Color("#FF3B2F")][k]
				l.light_energy = 4.0
				l.omni_range = 14.0
				l.position = Vector3(-6.0 + k * 4.0, 5.0, -4.0)
				root.add_child(l)
			root.add_child(_audio(CityAudioBank.concert(), 0.0, 90.0))
		"fire_alarm":
			var strobe := OmniLight3D.new()
			strobe.light_color = Color(1, 0.2, 0.15)
			strobe.omni_range = 8.0
			strobe.position = Vector3(0, 3.0, 0)
			strobe.set_script(null)
			root.add_child(strobe)
			var tw := root.create_tween().set_loops()
			tw.tween_property(strobe, "light_energy", 6.0, 0.05)
			tw.tween_property(strobe, "light_energy", 0.0, 0.45)
			root.add_child(_audio(CityAudioBank.alarm(), -4.0, 40.0))
		_:
			return null
	return root


func _sign(text: String, pos: Vector3, size: int) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.006
	l.outline_size = 12
	l.position = pos
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	return l


func _audio(stream: AudioStream, db: float, max_d: float) -> AudioStreamPlayer3D:
	var a := AudioStreamPlayer3D.new()
	a.stream = stream
	a.volume_db = db
	a.max_distance = max_d
	a.unit_size = 6.0
	a.autoplay = true
	return a
