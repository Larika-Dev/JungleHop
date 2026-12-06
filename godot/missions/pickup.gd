## A mission or collectible item lying in the world: a small mesh the player can look at and pick up (E).
## Emits picked(item_key). Shapes: box (parcel), bag, phone, letter, medallion, flyer, wallet, bike_lock.
extends Area3D

signal picked(item_key: String)

var item_key := ""
var item_name := "Item"
var shape_kind := "box"
var tint := Color("#B98A5A")
var verb := "Pick up"
var _mesh: MeshInstance3D
var _t := 0.0
var _snapped := false
var spin := false


static func make(p_key: String, p_name: String, pos: Vector3, p_shape := "box", p_tint := Color("#B98A5A")) -> Area3D:
	var a: Area3D = load("res://missions/pickup.gd").new()
	a.item_key = p_key
	a.item_name = p_name
	a.shape_kind = p_shape
	a.tint = p_tint
	a.position = pos
	return a


func _ready() -> void:
	add_to_group("mission_pickup")
	collision_layer = 1 << 2   # interact layer: the look ray hits it, the player walks through
	collision_mask = 0
	monitoring = false
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.7, 0.6, 0.7)
	cs.shape = bs
	cs.position.y = 0.3
	add_child(cs)
	_mesh = MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.roughness = 0.7
	match shape_kind:
		"box":
			var m := BoxMesh.new()
			m.size = Vector3(0.45, 0.32, 0.36)
			_mesh.mesh = m
			_mesh.position.y = 0.16
		"bag":
			var m := CapsuleMesh.new()
			m.radius = 0.16
			m.height = 0.42
			_mesh.mesh = m
			_mesh.rotation_degrees.z = 90
			_mesh.position.y = 0.16
		"phone", "wallet", "letter", "flyer":
			var m := BoxMesh.new()
			m.size = Vector3(0.16, 0.02, 0.22) if shape_kind != "flyer" else Vector3(0.22, 0.01, 0.3)
			_mesh.mesh = m
			_mesh.position.y = 0.03
		"medallion":
			var m := CylinderMesh.new()
			m.top_radius = 0.09
			m.bottom_radius = 0.09
			m.height = 0.02
			_mesh.mesh = m
			_mesh.rotation_degrees.x = 90
			_mesh.position.y = 0.55
			mat.metallic = 0.9
			mat.roughness = 0.25
			mat.emission_enabled = true
			mat.emission = tint
			mat.emission_energy_multiplier = 0.6
			spin = true
		_:
			var m := SphereMesh.new()
			m.radius = 0.15
			m.height = 0.3
			_mesh.mesh = m
			_mesh.position.y = 0.15
	_mesh.material_override = mat
	add_child(_mesh)
	var it: Interactable = load("res://missions/pickup_interactable.gd").new()
	it.name = "Interactable"
	it.display_name = item_name
	it.default_action_id = "pickup"
	it.default_action_label = verb
	it.pickup = self
	add_child(it)


func _process(delta: float) -> void:
	_t += delta
	if spin and _mesh:
		_mesh.rotation.y = _t * 2.0
		_mesh.position.y = 0.55 + sin(_t * 2.5) * 0.06
	if not _snapped:
		var p := GameState.get_player()
		if p and p.global_position.distance_to(global_position) < 120.0:
			global_position.y = MissionLocations.ground_below(global_position, 3.0)
			_snapped = true


func take() -> void:
	picked.emit(item_key)
	queue_free()
