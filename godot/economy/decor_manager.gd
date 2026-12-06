extends Node3D
## Furniture you own in your homes: spawns the pieces you placed (when you're near), hides the
## original pieces you moved into storage, and runs Decorate mode.
##
## Decorate mode (Q menu at home > Decorate): walk around normally. Mouse wheel or [ ] picks a
## piece from storage, R / T rotate, left click places it where you look (inside your place only),
## X or right click puts the piece you look at into storage (yours or the original furniture),
## V or Esc ends.

const NEAR := 70.0

var prop: Node
var _spawned: Dictionary = {}   # pid -> Node3D holding that home's placed pieces
var _timer := 0.0
var active_pid := ""
var _sel := 0
var _rot := 0.0
var _ghost: Node3D
var _ghost_model := -1
var _hud: CanvasLayer
var _hud_label: Label
var _valid := false


func _ready() -> void:
	prop = get_node("/root/Property")
	var fm := get_node_or_null("/root/Furniture")
	if fm:
		fm.piece_loaded.connect(_on_piece_loaded)


func _process(delta: float) -> void:
	_timer += delta
	if _timer >= 2.0:
		_timer = 0.0
		_stream()
	if active_pid != "":
		_update_ghost()


# --- Streaming placed pieces --------------------------------------------------------------

func refresh() -> void:
	for pid in _spawned.keys():
		_spawned[pid].queue_free()
	_spawned.clear()
	_stream()
	_rehide_all()


func _stream() -> void:
	var pl := GameState.get_player()
	if pl == null:
		return
	for pid in _spawned.keys():
		if not prop.holdings.has(pid) or pl.global_position.distance_to(prop.entry_position(pid)) > NEAR + 20.0:
			_spawned[pid].queue_free()
			_spawned.erase(pid)
	for pid in prop.holdings:
		if _spawned.has(pid) or pl.global_position.distance_to(prop.entry_position(pid)) > NEAR:
			continue
		_spawn_home(pid)


func _spawn_home(pid: String) -> void:
	var holder := Node3D.new()
	holder.name = "Decor_" + pid.replace(":", "_")
	add_child(holder)
	_spawned[pid] = holder
	var placed: Array = prop.holdings[pid].decor.placed
	for i in placed.size():
		_spawn_one(pid, i)


func _spawn_one(pid: String, i: int) -> Node3D:
	var fm := get_node_or_null("/root/Furniture")
	if fm == null or not _spawned.has(pid):
		return null
	var p: Dictionary = prop.holdings[pid].decor.placed[i]
	var pos := Vector3(float(p.pos[0]), float(p.pos[1]), float(p.pos[2]))
	var room := CityData.room_at(pos + Vector3(0, 0.2, 0))
	var piece: Node3D = fm.spawn_piece(int(p.model), Transform3D(Basis(Vector3.UP, float(p.rot)), pos), _spawned[pid], str(room.get("roomId", "")))
	if piece:
		piece.set_meta("decor", [pid, i])
	return piece


# --- Hiding original furniture -------------------------------------------------------------

func _hidden_set() -> Dictionary:
	var s := {}
	for pid in prop.holdings:
		for idx in prop.holdings[pid].decor.hidden:
			s[int(idx)] = true
	return s


func _on_piece_loaded(piece: Node) -> void:
	if piece.placement_index >= 0 and _hidden_set().has(piece.placement_index):
		_hide_piece(piece)


func _rehide_all() -> void:
	var hidden := _hidden_set()
	for n in get_tree().get_nodes_in_group("furniture"):
		var piece = n.get("piece")
		if piece and piece.placement_index >= 0:
			if hidden.has(piece.placement_index):
				_hide_piece(piece)
			elif not piece.visible:
				_show_piece(piece)


static func _hide_piece(piece: Node) -> void:
	piece.visible = false
	piece.collision_layer = 0
	if piece.interactable:
		piece.interactable.enabled = false


static func _show_piece(piece: Node) -> void:
	piece.visible = true
	piece.collision_layer = 1
	if piece.interactable:
		piece.interactable.enabled = true


# --- Decorate mode -------------------------------------------------------------------------

func start(pid: String) -> void:
	if pid == "" or not prop.holdings.has(pid):
		return
	active_pid = pid
	_sel = 0
	_rot = 0.0
	if not _spawned.has(pid):
		_spawn_home(pid)
	_hud = CanvasLayer.new()
	_hud.layer = 20
	add_child(_hud)
	var pc := PanelContainer.new()
	pc.theme = UI.theme
	pc.position = Vector2(28, 300)
	pc.custom_minimum_size = Vector2(430, 0)
	_hud.add_child(pc)
	_hud_label = Label.new()
	_hud_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pc.add_child(_hud_label)
	_update_hud()


func stop() -> void:
	active_pid = ""
	if _ghost:
		_ghost.queue_free()
		_ghost = null
	_ghost_model = -1
	if _hud:
		_hud.queue_free()
		_hud = null
	prop.changed.emit()


func _storage() -> Array:
	return prop.holdings[active_pid].storage if prop.holdings.has(active_pid) else []


func _update_hud() -> void:
	if _hud_label == null:
		return
	var st := _storage()
	var fm := get_node_or_null("/root/Furniture")
	var cur := "storage is empty: buy furniture online (Q menu at home)"
	if not st.is_empty() and fm:
		_sel = posmod(_sel, st.size())
		cur = "%s  (%d/%d)" % [fm.model(int(st[_sel])).get("name", "?"), _sel + 1, st.size()]
	_hud_label.text = "DECORATE  ·  %s\nPiece: %s\n%s\nWheel or [ ]: choose   R / T: rotate\nLeft click: place   X / right click: store the piece you look at\nV or Esc: done" % [
		prop.get_unit(active_pid).get("name", ""), cur, "" if _valid or st.is_empty() else "Aim at the floor inside your place."]


func _input(event: InputEvent) -> void:
	if active_pid == "":
		return
	if UI.is_panel_open():
		return
	var handled := true
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_V, KEY_ESCAPE: stop()
			KEY_BRACKETRIGHT: _cycle(1)
			KEY_BRACKETLEFT: _cycle(-1)
			KEY_R: _rot += PI / 12.0
			KEY_T: _rot -= PI / 12.0
			KEY_X: _store_looked_at()
			_: handled = false
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP: _cycle(1)
			MOUSE_BUTTON_WHEEL_DOWN: _cycle(-1)
			MOUSE_BUTTON_LEFT: _place()
			MOUSE_BUTTON_RIGHT: _store_looked_at()
			_: handled = false
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()
		_update_hud()


func _cycle(d: int) -> void:
	_sel += d
	_update_hud()


func _ray(max_d: float = 7.0) -> Dictionary:
	var pl := GameState.get_player()
	if pl == null or pl.get("camera") == null:
		return {}
	var cam: Camera3D = pl.camera
	var from := cam.global_position
	var to := from - cam.global_transform.basis.z * max_d
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = [pl.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)


func _update_ghost() -> void:
	var st := _storage()
	var fm := get_node_or_null("/root/Furniture")
	if st.is_empty() or fm == null:
		if _ghost:
			_ghost.queue_free()
			_ghost = null
		return
	_sel = posmod(_sel, st.size())
	var mid := int(st[_sel])
	if _ghost_model != mid:
		if _ghost:
			_ghost.queue_free()
		_ghost_model = mid
		var packed: PackedScene = FurniturePiece.load_model(str(fm.model(mid).get("model", "")))
		_ghost = packed.instantiate() if packed else Node3D.new()
		add_child(_ghost)
		for mi in _ghost.find_children("*", "GeometryInstance3D", true, false):
			mi.transparency = 0.45
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var hit := _ray()
	var was := _valid
	_valid = false
	if not hit.is_empty() and (hit.normal as Vector3).y > 0.7:
		var p: Vector3 = hit.position
		_valid = prop.holding_at(p + Vector3(0, 0.2, 0)) == active_pid
		_ghost.visible = true
		_ghost.global_transform = Transform3D(Basis(Vector3.UP, _rot), p)
	else:
		_ghost.visible = false
	if was != _valid:
		_update_hud()


func _place() -> void:
	if not _valid or _ghost == null or not _ghost.visible:
		UI.notify("Aim at the floor inside your place.")
		return
	var st := _storage()
	var mid := int(st[_sel])
	st.remove_at(_sel)
	var pos := _ghost.global_position
	var placed: Array = prop.holdings[active_pid].decor.placed
	placed.append({"model": mid, "pos": [snappedf(pos.x, 0.001), snappedf(pos.y, 0.001), snappedf(pos.z, 0.001)], "rot": snappedf(_rot, 0.001)})
	_spawn_one(active_pid, placed.size() - 1)
	_ghost_model = -1


func _store_looked_at() -> void:
	var hit := _ray()
	if hit.is_empty():
		return
	var n: Node = hit.collider
	while n and not (n is FurniturePiece):
		n = n.get_parent()
	if n == null:
		return
	var piece: FurniturePiece = n
	if prop.holding_at(piece.global_position + Vector3(0, 0.2, 0)) != active_pid:
		UI.notify("That isn't in your place.")
		return
	var h: Dictionary = prop.holdings[active_pid]
	if piece.has_meta("decor"):
		var d: Array = piece.get_meta("decor")
		var i: int = d[1]
		h.storage.append(int(h.decor.placed[i].model))
		h.decor.placed.remove_at(i)
		# Indices shift: respawn this home's pieces.
		if _spawned.has(active_pid):
			_spawned[active_pid].queue_free()
			_spawned.erase(active_pid)
		_spawn_home(active_pid)
	elif piece.placement_index >= 0:
		h.decor.hidden.append(piece.placement_index)
		h.storage.append(piece.model_id)
		_hide_piece(piece)
	UI.notify("%s moved to storage." % piece.def.get("name", "Piece"))
