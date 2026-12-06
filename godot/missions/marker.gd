## World marker: a soft light column with a floating diamond and a ground ring, GTA-style.
## kind picks the color: main (gold), side (blue), job (green), request (pink), delivery (orange),
## encounter (red), event (purple), giver (white letter column).
extends Node3D

const COLORS := {
	"main": Color("#F2C14E"), "side": Color("#6FB7FF"), "job": Color("#6CCB7A"),
	"request": Color("#F28DB2"), "delivery": Color("#F29A4A"), "encounter": Color("#E5534B"),
	"event": Color("#B48CF2"), "objective": Color("#F2C14E"), "collectible": Color("#7FE3D6"),
}

var kind := "objective"
var radius := 2.5
var label := ""
var show_column := true
var _diamond: MeshInstance3D
var _ring: MeshInstance3D
var _column: MeshInstance3D
var _t := 0.0
var _snap_t := 0.0


static func make(p_kind: String, pos: Vector3, p_radius := 2.5, p_label := "") -> Node3D:
	var m: Node3D = load("res://missions/marker.gd").new()
	m.kind = p_kind
	m.radius = p_radius
	m.label = p_label
	m.position = pos
	return m


func color() -> Color:
	return COLORS.get(kind, COLORS.objective)


func _ready() -> void:
	add_to_group("mission_marker")
	var c := color()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(c, 0.22)
	mat.no_depth_test = false
	if show_column:
		var col := CylinderMesh.new()
		col.top_radius = 0.55
		col.bottom_radius = 0.7
		col.height = 14.0
		col.radial_segments = 16
		col.cap_top = false
		col.cap_bottom = false
		_column = MeshInstance3D.new()
		_column.mesh = col
		_column.material_override = mat
		_column.position.y = 7.0
		_column.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_column)
	var dm := PrismMesh.new()
	dm.size = Vector3(0.55, 0.5, 0.55)
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = c
	dmat.emission_enabled = true
	dmat.emission = c
	dmat.emission_energy_multiplier = 1.6
	_diamond = MeshInstance3D.new()
	_diamond.mesh = dm
	_diamond.material_override = dmat
	_diamond.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_diamond.rotation_degrees.x = 180.0
	_diamond.position.y = 2.6
	add_child(_diamond)
	var rm := TorusMesh.new()
	rm.inner_radius = maxf(radius - 0.12, 0.3)
	rm.outer_radius = radius
	rm.rings = 48
	var rmat := mat.duplicate()
	rmat.albedo_color = Color(c, 0.65)
	_ring = MeshInstance3D.new()
	_ring.mesh = rm
	_ring.material_override = rmat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.position.y = 0.06
	add_child(_ring)


func _process(delta: float) -> void:
	_t += delta
	if _diamond:
		_diamond.position.y = 2.6 + sin(_t * 2.2) * 0.15
		_diamond.rotation.y = _t * 1.4
	if _ring:
		var s := 1.0 + 0.04 * sin(_t * 3.0)
		_ring.scale = Vector3(s, 1, s)
	_snap_t -= delta
	if _snap_t <= 0.0:
		_snap_t = 1.0
		var p := GameState.get_player()
		# Only snap to the ground near the player, where collision exists.
		if p and p.global_position.distance_to(global_position) < 150.0:
			global_position.y = MissionLocations.ground_below(global_position, 3.0)
		# Fade the column up close so it doesn't block the view.
		if _column and p:
			_column.visible = p.global_position.distance_to(global_position) > radius + 2.0
