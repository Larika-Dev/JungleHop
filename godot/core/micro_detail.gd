extends Node
## Millimetre surface detail for every StandardMaterial3D in the game (furniture GLBs, code-built
## props, car trim, job and event props). None of those meshes carry UVs, so each untextured
## material gets the baked micro maps (assets/textures/micro, see tools/bake_micro_maps.py) in
## object-space triplanar mapping: normal relief, roughness variation and cavity occlusion from the
## same RGBA map. The map is chosen from the material's name (oak -> wood grain, fabric -> weave,
## brushed_steel -> brushing, ...) or, for unnamed materials, from metallic / roughness.
## Shader-based surfaces (ground, facades, interiors, props, cars, people) sample the same maps
## through world/shaders/micro.gdshaderinc.

const TILE_M := 0.2   # metres covered by one map; must match MICRO_TILE in micro.gdshaderinc
const KINDS := ["stone", "wood", "fabric", "metal", "plastic", "leather", "skin"]

## Name keywords -> map. First match wins, so the more specific words come first.
const NAME_KINDS := [
	["leather", "leather"], ["rubber", "leather"], ["tire", "leather"], ["tyre", "leather"],
	["fabric", "fabric"], ["linen", "fabric"], ["mattress", "fabric"], ["cushion", "fabric"],
	["carpet", "fabric"], ["rug", "fabric"], ["cloth", "fabric"], ["towel", "fabric"], ["canvas", "fabric"],
	["velvet", "fabric"], ["wool", "fabric"], ["felt", "fabric"], ["curtain", "fabric"],
	["ply", "wood"], ["oak", "wood"], ["walnut", "wood"], ["maple", "wood"], ["pine", "wood"],
	["cherry", "wood"], ["birch", "wood"], ["teak", "wood"], ["wood", "wood"], ["bamboo", "wood"],
	["marble", "stone"], ["granite", "stone"], ["stone", "stone"], ["concrete", "stone"],
	["ceramic", "plastic"], ["porcelain", "plastic"], ["brick", "stone"], ["plaster", "stone"],
	["steel", "metal"], ["alumin", "metal"], ["iron", "metal"], ["brass", "metal"], ["copper", "metal"],
	["metal", "metal"], ["zinc", "metal"], ["bronze", "metal"],
	["lam", "plastic"], ["plastic", "plastic"], ["paint", "plastic"], ["vinyl", "plastic"],
]
## Keep these smooth: mirror-polished, transparent or light-emitting surfaces.
const SKIP_WORDS := ["glass", "mirror", "chrome", "led", "screen", "water", "light", "bulb", "lens"]

var _maps := {}
var _done := {}   # material instance id -> true
var _normal_fixed := {}   # mesh instance id -> mesh with normals


func _ready() -> void:
	for k in KINDS:
		_maps[k] = load("res://assets/textures/micro/%s.png" % k)
	get_tree().node_added.connect(_on_node_added)


func _on_node_added(n: Node) -> void:
	if n is MeshInstance3D:
		patch_mesh_instance(n)
	elif n is MultiMeshInstance3D:
		var mm: MultiMesh = (n as MultiMeshInstance3D).multimesh
		if n.material_override:
			patch(n.material_override)
		if mm and mm.mesh:
			for s in mm.mesh.get_surface_count():
				patch(mm.mesh.surface_get_material(s))


func patch_mesh_instance(mi: MeshInstance3D) -> void:
	if mi.material_override:
		patch(mi.material_override)
	if mi.mesh == null:
		# meshes assigned later (code builders often add the node first) are caught on the next frame
		_late.call_deferred(mi)
		return
	if mi.mesh is ArrayMesh:
		mi.mesh = with_normals(mi.mesh)
	for s in mi.mesh.get_surface_count():
		patch(mi.get_surface_override_material(s))
		patch(mi.mesh.surface_get_material(s))


## The furniture GLBs carry positions only. glTF says such meshes are flat shaded, but the importer
## leaves them without normals, so every face was lit the same and nothing could be mapped by its
## orientation. Rebuild them once per shared mesh with flat normals.
func with_normals(mesh: ArrayMesh) -> ArrayMesh:
	var id := mesh.get_instance_id()
	if _normal_fixed.has(id):
		return _normal_fixed[id]
	var missing := false
	for s in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(s) == Mesh.PRIMITIVE_TRIANGLES and (mesh.surface_get_format(s) & Mesh.ARRAY_FORMAT_NORMAL) == 0:
			missing = true
	if not missing:
		_normal_fixed[id] = mesh
		return mesh
	var out := ArrayMesh.new()
	out.resource_name = mesh.resource_name
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		if (mesh.surface_get_format(s) & Mesh.ARRAY_FORMAT_NORMAL) == 0 and mesh.surface_get_primitive_type(s) == Mesh.PRIMITIVE_TRIANGLES:
			arr = _flat(arr)
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(s), arr)
		out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(s))
		out.surface_set_name(out.get_surface_count() - 1, mesh.surface_get_name(s))
	_normal_fixed[id] = out
	_normal_fixed[out.get_instance_id()] = out
	return out


func _late(mi: MeshInstance3D) -> void:
	if is_instance_valid(mi) and mi.mesh:
		patch_mesh_instance(mi)


## Kind of micro map for a material, or "" to leave it alone.
func kind_for(m: StandardMaterial3D) -> String:
	if m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and m.albedo_color.a < 0.99:
		return ""
	if m.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED or m.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED:
		return ""
	if m.albedo_texture or m.normal_enabled or m.uv1_triplanar or m.detail_enabled:
		return ""   # already textured / mapped by its author
	var nm := m.resource_name.to_lower()
	for w in SKIP_WORDS:
		if nm.contains(w):
			return ""
	if m.emission_enabled and m.emission_energy_multiplier > 0.5:
		return ""
	for pair in NAME_KINDS:
		if nm.contains(pair[0]):
			return pair[1]
	if m.metallic > 0.5:
		return "" if m.roughness < 0.12 else "metal"
	if m.roughness < 0.08:
		return ""
	return "plastic" if m.roughness < 0.7 else "stone"


func patch(mat: Material) -> void:
	var m := mat as StandardMaterial3D
	if m == null:
		return
	var id := m.get_instance_id()
	if _done.has(id):
		return
	_done[id] = true
	var kind := kind_for(m)
	if kind == "":
		return
	var tex: Texture2D = _maps[kind]
	m.uv1_triplanar = true
	m.uv1_world_triplanar = false   # object space: detail stays glued to things that move
	m.uv1_scale = Vector3.ONE / TILE_M
	m.uv1_triplanar_sharpness = 4.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.normal_enabled = true
	m.normal_texture = tex
	m.normal_scale = 0.6 if kind == "metal" else 1.0
	m.roughness_texture = tex
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_ALPHA
	m.roughness = clampf(m.roughness / 0.95, 0.0, 1.0)   # the map averages 0.95
	m.ao_enabled = true
	m.ao_texture = tex
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	m.ao_light_affect = 0.6
	m.set_meta("micro_kind", kind)


## Unindexed copy of a triangle surface with one normal per face (positions, colours, UVs kept).
static func _flat(arr: Array) -> Array:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var count := idx.size() if idx.size() > 0 else v.size()
	var pv := PackedVector3Array()
	var pn := PackedVector3Array()
	var pt := PackedFloat32Array()   # any tangent in the face plane: triplanar mapping overrides it
	pv.resize(count)
	pn.resize(count)
	pt.resize(count * 4)
	var col: PackedColorArray = arr[Mesh.ARRAY_COLOR] if arr[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var pc := PackedColorArray()
	var pu := PackedVector2Array()
	if col.size() > 0:
		pc.resize(count)
	if uv.size() > 0:
		pu.resize(count)
	for t in range(0, count - 2, 3):
		var i0 := idx[t] if idx.size() > 0 else t
		var i1 := idx[t + 1] if idx.size() > 0 else t + 1
		var i2 := idx[t + 2] if idx.size() > 0 else t + 2
		# Godot's front faces wind clockwise, so the outward normal is (b - a) x (c - a) negated
		var n := (v[i2] - v[i0]).cross(v[i1] - v[i0]).normalized()
		var tg := (v[i1] - v[i0]).normalized()
		for k in 3:
			var src: int = [i0, i1, i2][k]
			pv[t + k] = v[src]
			pn[t + k] = n
			pt[(t + k) * 4] = tg.x
			pt[(t + k) * 4 + 1] = tg.y
			pt[(t + k) * 4 + 2] = tg.z
			pt[(t + k) * 4 + 3] = 1.0
			if col.size() > 0:
				pc[t + k] = col[src]
			if uv.size() > 0:
				pu[t + k] = uv[src]
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = pv
	out[Mesh.ARRAY_NORMAL] = pn
	out[Mesh.ARRAY_TANGENT] = pt
	if col.size() > 0:
		out[Mesh.ARRAY_COLOR] = pc
	if uv.size() > 0:
		out[Mesh.ARRAY_TEX_UV] = pu
	return out
