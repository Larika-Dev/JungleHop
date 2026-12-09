extends Control
## Full-screen city map (M): roads, every building, districts, landmarks, you, and
## your workplace(s). Mouse wheel zooms, drag pans, M / Esc closes.

# Night-mode navigation look: dark slate ground, light roads with dark casings, buildings as
# low-contrast blocks so labels and markers carry the colour.
const BG := Color("#0E151D")
const GRID := Color(1, 1, 1, 0.025)
const BUILDING := Color("#273343")
const BUILDING_EDGE := Color("#3B4B5F")
const CASING := Color("#070B10")
const ROAD := {"hamilton": [Color("#F0D9A8"), 16.0], "main": [Color("#C9D3DE"), 11.0],
	"secondary": [Color("#9AA8B8"), 8.0], "campus": [Color("#93A68E"), 7.0],
	"lane": [Color("#7C8999"), 5.0], "alley": [Color("#5C6878"), 4.0]}
const WORK := Color("#E8B923")
const YOU := Color("#FFFFFF")

## Set before adding to embed the map in another screen (pause menu tab): it then keeps its
## parent's layout and ignores M / Esc.
var embedded := false
var _zoom := 0.55        # pixels per meter
var _center := Vector2.ZERO   # world x,z at the screen center
var _drag := false
var _font: Font
var _polys: Array = []   # [PackedVector2Array world x,z]
var _work: Array = []    # [{name, pos}]
var _head_font: Font
var _title_font: Font


func _ready() -> void:
	if not embedded:
		set_anchors_preset(Control.PRESET_FULL_RECT)
	else:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		custom_minimum_size = Vector2(600, 400)
		clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_font = load(UiStyle.F_MEDIUM)
	_head_font = UiStyle.font(UiStyle.F_HEADING, 3)
	_title_font = load(UiStyle.F_DISPLAY)
	for b in CityData.buildings:
		var fp: Array = b.get("footprintCm", [])
		if fp.size() < 2:
			continue
		var w := float(fp[0]) / 100.0
		var d := float(fp[1]) / 100.0
		var xf: Transform3D = CityData.building_transform(str(b.id))
		var poly := PackedVector2Array()
		for c in [Vector3(0, 0, 0), Vector3(w, 0, 0), Vector3(w, 0, d), Vector3(0, 0, d)]:
			var p: Vector3 = xf * c
			poly.append(Vector2(p.x, p.z))
		_polys.append(poly)
	var js := get_node_or_null("/root/JobSystem")
	if js and "employment" in js:
		for jid in js.employment:
			var j: Dictionary = js.get_job(jid)
			var b := str(j.get("building", ""))
			if b != "":
				var p: Vector3 = CityData.building_transform(b).origin
				_work.append({"name": js.place_name(jid, b) if js.has_method("place_name") else b, "pos": Vector2(p.x, p.z)})
	var pl := GameState.get_player()
	if pl:
		_center = Vector2(pl.global_position.x, pl.global_position.z)
	grab_focus()


func _screen() -> Vector2:
	return size if embedded else get_viewport_rect().size


func _process(_d: float) -> void:
	# Fill the screen whatever the parent's layout; redraw so the "you" arrow stays live.
	if not embedded and (position != Vector2.ZERO or size != _screen()):
		position = Vector2.ZERO
		size = _screen()
	queue_redraw()


func _to_screen(w: Vector2) -> Vector2:
	return _screen() * 0.5 + (w - _center) * _zoom


var _queue: Array = []


## Queue a point label; _flush_labels() draws them by priority and drops any that would
## overlap one already drawn, so dense spots (Hamilton Strip) stay readable.
func _q(p: Vector2, t: String, size: int, col: Color, prio: int) -> void:
	_queue.append([prio, p, t, size, col])


func _flush_labels() -> void:
	_queue.sort_custom(func(a, b): return a[0] > b[0])
	var used: Array[Rect2] = []
	for e in _queue:
		var w: float = _font.get_string_size(e[2], HORIZONTAL_ALIGNMENT_LEFT, -1, e[3]).x
		var r := Rect2(e[1] - Vector2(2, e[3]), Vector2(w + 4, e[3] * 1.3))
		var hit := false
		for u in used:
			if u.intersects(r):
				hit = true
				break
		if hit:
			continue
		used.append(r)
		draw_string_outline(_font, e[1], e[2], HORIZONTAL_ALIGNMENT_LEFT, -1, e[3], 4, Color(BG, 0.9))
		draw_string(_font, e[1], e[2], HORIZONTAL_ALIGNMENT_LEFT, -1, e[3], e[4])
	_queue.clear()


func _draw() -> void:
	_queue.clear()
	var ss := _screen()
	draw_rect(Rect2(Vector2.ZERO, ss), BG)
	# 100 m grid
	var step := 100.0 * _zoom
	if step > 18.0:
		var o := _to_screen(Vector2.ZERO)
		var x := fposmod(o.x, step)
		while x < ss.x:
			draw_line(Vector2(x, 0), Vector2(x, ss.y), GRID, 1.0)
			x += step
		var y := fposmod(o.y, step)
		while y < ss.y:
			draw_line(Vector2(0, y), Vector2(ss.x, y), GRID, 1.0)
			y += step
	var roads: Array = CityData.labels.get("roads", [])
	var road_pts: Array = []
	for r in roads:
		var st: Array = ROAD.get(str(r.get("kind", "secondary")), ROAD.secondary)
		var pts := PackedVector2Array()
		for p in r.get("pts", []):
			pts.append(_to_screen(Vector2(float(p[0]), float(p[1]))))
		if pts.size() >= 2:
			road_pts.append([pts, st])
			draw_polyline(pts, CASING, maxf(1.5, float(st[1]) * _zoom) + 3.0, true)
	for rp in road_pts:
		draw_polyline(rp[0], rp[1][0], maxf(1.5, float(rp[1][1]) * _zoom), true)
	for poly in _polys:
		var sp := PackedVector2Array()
		for p in poly:
			sp.append(_to_screen(p))
		draw_colored_polygon(sp, BUILDING)
		if _zoom > 0.8:
			var closed := sp.duplicate()
			closed.append(sp[0])
			draw_polyline(closed, BUILDING_EDGE, 1.0)
	var fs := 19
	for d in CityData.labels.get("districts", []):
		var s := _to_screen(Vector2(float(d.x), float(d.z)))
		var t := str(d.name).to_upper()
		var w := _head_font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string_outline(_head_font, s - Vector2(w * 0.5, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(BG, 0.85))
		draw_string(_head_font, s - Vector2(w * 0.5, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(UiStyle.TEXT, 0.72))
	if _zoom > 0.4:
		for l in CityData.labels.get("landmarks", []):
			var s := _to_screen(Vector2(float(l.x), float(l.z)))
			draw_circle(s, 5.5, BG)
			draw_circle(s, 4.0, UiStyle.ACCENT)
			_q(s + Vector2(9, 5), str(l.name), 14, Color("#CFE1F0"), 0)
	for w in _work:
		var s := _to_screen(w.pos)
		draw_rect(Rect2(s - Vector2(6, 6), Vector2(12, 12)), WORK)
		_q(s + Vector2(10, -8), "Work: " + str(w.name), 15, WORK, 3)
	var home := get_node_or_null("/root/Home")
	if home and home.room_id != "":
		var hp: Vector3 = home.home_position()
		var s := _to_screen(Vector2(hp.x, hp.z))
		draw_circle(s, 7.0, Color("#4F9A5A"))
		_q(s + Vector2(10, 5), "Home", 15, Color("#B8E0BE"), 3)
	var phone := get_node_or_null("/root/Phone")
	if phone:
		for p in phone.upcoming_plans():
			var pp: Vector3 = phone._plan_pos(p)
			var s := _to_screen(Vector2(pp.x, pp.z))
			draw_circle(s, 6.0, Color("#B8577A"))
			_q(s + Vector2(10, 5), "%s (%s)" % [p.place, p.name], 14, Color("#F2C6DA"), 2)
		if phone.has_waypoint():
			var wp: Vector3 = phone.waypoint
			var s := _to_screen(Vector2(wp.x, wp.z))
			draw_colored_polygon(PackedVector2Array([s + Vector2(0, -16), s + Vector2(8, -4), s + Vector2(0, 4), s + Vector2(-8, -4)]), Color("#FFD27A"))
			_q(s + Vector2(12, -6), "GPS: " + str(phone.waypoint_label), 15, Color("#FFD27A"), 4)
	# Markers from any node in group "map_markers" with get_map_markers() -> [{pos: Vector3, label,
	# color, shape: circle|square|diamond, min_zoom}] (banks, ATMs, your homes, listings...).
	for n in get_tree().get_nodes_in_group("map_markers"):
		if not n.has_method("get_map_markers"):
			continue
		for m in n.get_map_markers():
			if _zoom < float(m.get("min_zoom", 0.0)):
				continue
			var mp: Vector3 = m.pos
			var s := _to_screen(Vector2(mp.x, mp.z))
			var col: Color = m.get("color", Color.WHITE)
			match str(m.get("shape", "circle")):
				"square": draw_rect(Rect2(s - Vector2(5, 5), Vector2(10, 10)), col)
				"diamond": draw_colored_polygon(PackedVector2Array([s + Vector2(0, -7), s + Vector2(7, 0), s + Vector2(0, 7), s + Vector2(-7, 0)]), col)
				_: draw_circle(s, 5.0, col)
			var txt := str(m.get("label", ""))
			if txt != "":
				_q(s + Vector2(9, 5), txt, 14, col.lightened(0.35), 1)
	# Other systems' map points (missions, events, police): nodes in group "map_overlay" with
	# map_points() -> [{pos: Vector3, color: Color, label: String}].
	for ov in get_tree().get_nodes_in_group("map_overlay"):
		if not ov.has_method("map_points"):
			continue
		for mp in ov.map_points():
			var mpos: Vector3 = mp.get("pos", Vector3.ZERO)
			var ms := _to_screen(Vector2(mpos.x, mpos.z))
			var mc: Color = mp.get("color", Color.WHITE)
			draw_circle(ms, 8.0, Color.BLACK)
			draw_circle(ms, 6.0, mc)
			var ml := str(mp.get("label", ""))
			if ml != "":
				_q(ms + Vector2(11, 5), ml, 15, mc, 2)
	# Other systems' markers (Vehicles: your cars, dealerships, gas, garages, impound).
	for sys in ["Vehicles"]:
		var node := get_node_or_null("/root/" + sys)
		if node and node.has_method("map_markers"):
			for mk in node.map_markers():
				var s := _to_screen(mk.pos)
				var col: Color = mk.get("color", Color.WHITE)
				if str(mk.get("kind", "")) == "car":
					draw_rect(Rect2(s - Vector2(7, 4), Vector2(14, 8)), col)
				else:
					draw_circle(s, 6.0, col)
				if _zoom > 0.35 or str(mk.get("kind", "")) == "car":
					_q(s + Vector2(9, 5), str(mk.label), 13, col.lightened(0.3), 1)
	_flush_labels()
	var pl := GameState.get_player()
	if pl:
		var s := _to_screen(Vector2(pl.global_position.x, pl.global_position.z))
		var fwd := -pl.global_transform.basis.z
		var dir := Vector2(fwd.x, fwd.z).normalized()
		var side := Vector2(-dir.y, dir.x)
		draw_circle(s, 22.0, Color(UiStyle.ACCENT, 0.16))
		draw_circle(s, 12.0, Color(UiStyle.ACCENT, 0.35))
		var tri := PackedVector2Array([s + dir * 13.0, s - dir * 7.0 + side * 8.0, s - dir * 3.0, s - dir * 7.0 - side * 8.0])
		draw_colored_polygon(tri, YOU)
	# Chrome: title top-left, controls bar bottom-left.
	if not embedded:
		draw_string(_title_font, Vector2(48, 88), "CATHEDRAL MOUNT", HORIZONTAL_ALIGNMENT_LEFT, -1, 54, UiStyle.TEXT)
		draw_string(_head_font, Vector2(50, 116), "CITY MAP", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiStyle.ACCENT)
	var help := "Scroll  zoom      Drag  pan      Right-click  set GPS" + ("" if embedded else "      M / Esc  close")
	var hw := _font.get_string_size(help, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var hr := Rect2(Vector2(24, ss.y - 58), Vector2(hw + 32, 36))
	draw_style_box(UiStyle.box(Color(UiStyle.SURFACE, 0.9), 18, 0, UiStyle.LINE_STRONG), hr)
	draw_string(_font, hr.position + Vector2(16, 24), help, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UiStyle.TEXT_DIM)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom = minf(_zoom * 1.15, 6.0)
			queue_redraw()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom = maxf(_zoom / 1.15, 0.15)
			queue_redraw()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_drag = event.pressed
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			var phone := get_node_or_null("/root/Phone")
			if phone:
				var w: Vector2 = (event.position - _screen() * 0.5) / _zoom + _center
				phone.set_waypoint(Vector3(w.x, 0.0, w.y), "Marked spot")
				queue_redraw()
	elif event is InputEventMouseMotion and _drag:
		_center -= event.relative / _zoom
		queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if embedded:
		return
	if event.is_action_pressed("map") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		UI.close_panel(self)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
