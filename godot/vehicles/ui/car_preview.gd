class_name CarPreview
extends SubViewportContainer
## A slowly turning car on a studio floor, for the dealer and garage panels.

var _vp: SubViewport
var _pivot: Node3D
var _car: Node3D


func _init() -> void:
	stretch = true
	custom_minimum_size = Vector2(460, 300)
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.size = Vector2i(460, 300)
	add_child(_vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#142B4E")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.78, 0.85)
	e.ambient_light_energy = 0.7
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	_vp.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation = Vector3(deg_to_rad(-45), deg_to_rad(30), 0)
	key.light_energy = 1.3
	key.shadow_enabled = true
	_vp.add_child(key)
	var floor := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 4.0
	cm.bottom_radius = 4.0
	cm.height = 0.1
	floor.mesh = cm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.2, 0.21, 0.24)
	fm.roughness = 0.3
	fm.metallic = 0.4
	floor.material_override = fm
	floor.position.y = -0.05
	_vp.add_child(floor)
	_pivot = Node3D.new()
	_vp.add_child(_pivot)
	var cam := Camera3D.new()
	cam.fov = 40.0
	_vp.add_child(cam)
	cam.transform = Transform3D.IDENTITY.looking_at(Vector3(0, 0.6, 0) - Vector3(0, 2.4, 8.2), Vector3.UP)
	cam.position = Vector3(0, 2.4, 8.2)
	cam.current = true


func show_car(model_id: String, color: Color, finish: String, wheels: String, rim: Color) -> void:
	if _car:
		_car.queue_free()
	var m := VehicleCatalog.get_model(model_id)
	_car = CarMesh.build(m, color, finish)
	var r := float(_car.get_meta("wheel_radius"))
	var wb := float(_car.get_meta("wheel_base"))
	var tr := float(_car.get_meta("track"))
	for k in 4:
		var w := CarMesh.wheel(r, 0.22, wheels, rim)
		w.position = Vector3(tr if k % 2 == 0 else -tr, r, wb * 0.5 if k < 2 else -wb * 0.5)
		_car.add_child(w)
	_pivot.add_child(_car)


func _process(delta: float) -> void:
	_pivot.rotation.y += delta * 0.45
