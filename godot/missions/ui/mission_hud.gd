## Mission HUD: objective tracker (top right), waypoint arrow with distance and timer, the mission
## title card on start, and the MISSION PASSED / MISSION FAILED banner (Y retries from checkpoint).
extends CanvasLayer

var _root: Control
var _tracker: PanelContainer
var _t_title: Label
var _t_obj: Label
var _t_timer: Label
var _arrow: Control
var _arrow_label: Label
var _card: Label
var _banner: VBoxContainer
var _retry_id := ""
var _banner_t := 0.0


func _ready() -> void:
	layer = 11
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UI.theme
	add_child(_root)
	_tracker = PanelContainer.new()
	_tracker.add_theme_stylebox_override("panel", UiStyle.stripe_box(UiStyle.GOLD, Color(UiStyle.BG, 0.66), 14))
	UiStyle.anchor(_tracker, Control.PRESET_TOP_RIGHT, Vector2(-388, 150))
	_tracker.custom_minimum_size = Vector2(360, 0)
	_tracker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_tracker)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_tracker.add_child(v)
	_t_title = Label.new()
	_t_title.uppercase = true
	_t_title.theme_type_variation = "HeaderSmall"
	_t_title.add_theme_color_override("font_color", UiStyle.GOLD)
	v.add_child(_t_title)
	_t_obj = Label.new()
	_t_obj.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_t_obj.custom_minimum_size.x = 320
	_t_obj.theme_type_variation = "Strong"
	_t_obj.add_theme_font_size_override("font_size", 17)
	v.add_child(_t_obj)
	_t_timer = Label.new()
	_t_timer.add_theme_font_override("font", load(UiStyle.F_SEMIBOLD))
	_t_timer.add_theme_color_override("font_color", UiStyle.BAD)
	v.add_child(_t_timer)
	var hint := Label.new()
	hint.text = "J  journal"
	hint.theme_type_variation = "Caption"
	v.add_child(hint)
	_arrow = Control.new()
	_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arrow.draw.connect(_draw_arrow)
	_root.add_child(_arrow)
	_arrow_label = Label.new()
	_arrow_label.add_theme_font_override("font", load(UiStyle.F_SEMIBOLD))
	_arrow_label.add_theme_font_size_override("font_size", 17)
	_arrow_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	_arrow_label.add_theme_constant_override("outline_size", 5)
	_root.add_child(_arrow_label)
	_card = Label.new()
	UiStyle.anchor(_card, Control.PRESET_CENTER, Vector2(-600, -220))
	_card.custom_minimum_size = Vector2(1200, 0)
	_card.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.add_theme_font_override("font", UI.title_font)
	_card.add_theme_font_size_override("font_size", 92)
	_card.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	_card.add_theme_constant_override("outline_size", 8)
	_card.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	_card.add_theme_constant_override("shadow_offset_y", 4)
	_card.modulate.a = 0.0
	_root.add_child(_card)
	_banner = VBoxContainer.new()
	UiStyle.anchor(_banner, Control.PRESET_CENTER, Vector2(-600, -160))
	_banner.custom_minimum_size = Vector2(1200, 0)
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.visible = false
	# A dark band across the whole screen behind MISSION PASSED / FAILED.
	_banner.draw.connect(func():
		var w: float = _root.size.x
		var x0: float = -_banner.position.x
		_banner.draw_rect(Rect2(x0, -28, w, _banner.size.y + 56), Color(0, 0, 0, 0.55))
		_banner.draw_rect(Rect2(x0, -28, w, 2), Color(1, 1, 1, 0.12))
		_banner.draw_rect(Rect2(x0, _banner.size.y + 26, w, 2), Color(1, 1, 1, 0.12)))
	_root.add_child(_banner)
	UI.panel_opened.connect(func(_p): _root.visible = false)
	UI.panel_closed.connect(func(): _root.visible = true)


func show_title(title: String, kind: String) -> void:
	_card.text = title.to_upper()
	_card.add_theme_color_override("font_color", UiStyle.GOLD if kind == "main" else UiStyle.TEXT)
	var tw := _card.create_tween()
	_card.modulate.a = 0.0
	tw.tween_property(_card, "modulate:a", 1.0, 0.5)
	tw.tween_interval(2.5)
	tw.tween_property(_card, "modulate:a", 0.0, 0.8)


func show_result(passed: bool, title: String, rewards: Dictionary, reason: String, retry_id: String) -> void:
	for c in _banner.get_children():
		c.queue_free()
	var big := Label.new()
	big.text = "MISSION PASSED" if passed else "MISSION FAILED"
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	big.add_theme_font_override("font", UI.title_font)
	big.add_theme_font_size_override("font_size", 86)
	big.add_theme_color_override("font_color", UiStyle.GOLD if passed else UiStyle.BAD)
	big.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.5))
	big.add_theme_constant_override("outline_size", 6)
	_banner.add_child(big)
	var sub := Label.new()
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_override("font", load(UiStyle.F_MEDIUM))
	sub.add_theme_font_size_override("font_size", 22)
	var lines: Array[String] = [title]
	if passed:
		lines.append(reward_text(rewards))
		if str(rewards.get("outcome", "")) != "":
			lines.append(str(rewards.outcome))
	else:
		lines.append(reason)
		if retry_id != "":
			lines.append("Press Y to retry from the last checkpoint  (or later from the journal, J)")
	sub.text = "\n".join(lines)
	_banner.add_child(sub)
	_banner.visible = true
	_banner.modulate.a = 1.0
	_retry_id = retry_id
	_banner_t = 9.0 if passed else 14.0


static func reward_text(rw: Dictionary) -> String:
	var parts: Array[String] = []
	if float(rw.get("money", 0)) > 0:
		parts.append("+$%d" % int(rw.money))
	if int(rw.get("reputation", 0)) > 0:
		parts.append("+%d reputation" % int(rw.reputation))
	for s in rw.get("skills", {}):
		parts.append("%s XP" % str(s).capitalize())
	if not (rw.get("rel", {}) as Dictionary).is_empty():
		parts.append("friendship up")
	return "  ·  ".join(parts)


func _process(delta: float) -> void:
	var m := get_node_or_null("/root/Missions")
	var r: RefCounted = m.tracked_run() if m else null
	_tracker.visible = r != null
	if r:
		_t_title.text = str(r.def.get("title", "")).to_upper()
		_t_obj.text = r.current_text()
		var tl: float = r.timer_left()
		_t_timer.visible = tl > 0.0
		if tl > 0.0:
			_t_timer.text = "%d:%02d" % [int(tl) / 60, int(tl) % 60]
	_arrow.queue_redraw()
	if _banner.visible:
		_banner_t -= delta
		if _banner_t < 1.0:
			_banner.modulate.a = maxf(_banner_t, 0.0)
		if _banner_t <= 0.0:
			_banner.visible = false
			_retry_id = ""


func _unhandled_input(e: InputEvent) -> void:
	if _retry_id != "" and e is InputEventKey and e.pressed and e.keycode == KEY_Y:
		var m := get_node_or_null("/root/Missions")
		if m and m.retry(_retry_id):
			_banner.visible = false
			_retry_id = ""
			get_viewport().set_input_as_handled()


func _draw_arrow() -> void:
	_arrow_label.visible = false
	var m := get_node_or_null("/root/Missions")
	var cam := get_viewport().get_camera_3d()
	if m == null or cam == null:
		return
	var wp: Dictionary = m.waypoint()
	if wp.is_empty():
		return
	var target: Vector3 = wp.pos + Vector3(0, 1.6, 0)
	var vs := _root.get_viewport_rect().size
	var pl := GameState.get_player()
	var dist := pl.global_position.distance_to(wp.pos) if pl else 0.0
	var col := Color("#F2C14E")
	var on_screen := not cam.is_position_behind(target)
	var sp := cam.unproject_position(target) if on_screen else Vector2.ZERO
	var margin := 60.0
	if on_screen and Rect2(Vector2(margin, margin), vs - Vector2(margin, margin) * 2).has_point(sp):
		# Diamond over the target with the distance below.
		var d := 12.0
		_arrow.draw_colored_polygon(PackedVector2Array([sp + Vector2(0, -d), sp + Vector2(d, 0), sp + Vector2(0, d), sp + Vector2(-d, 0)]), col)
		_arrow_label.text = _dist_text(dist)
		_arrow_label.position = sp + Vector2(-30, 14)
		_arrow_label.visible = true
		return
	# Off screen: an arrow on the edge pointing toward it.
	var c := vs * 0.5
	var local := cam.global_transform.affine_inverse() * target
	var dir := Vector2(local.x, -local.y)
	if local.z > 0.0:
		dir = -dir if dir.length() > 0.001 else Vector2(0, 1)
		dir.y = absf(dir.y) + 0.001
	dir = dir.normalized()
	var half := c - Vector2(margin, margin)
	var t := minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
	var p := c + dir * t
	var side := dir.orthogonal()
	_arrow.draw_colored_polygon(PackedVector2Array([p + dir * 20.0, p - dir * 10.0 + side * 14.0, p - dir * 10.0 - side * 14.0]), col)
	_arrow_label.text = _dist_text(dist)
	_arrow_label.position = p - dir * 48.0 - Vector2(30, 10)
	_arrow_label.visible = true


static func _dist_text(d: float) -> String:
	return "%d m" % int(d) if d < 1000.0 else "%.1f km" % (d / 1000.0)
