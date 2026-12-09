extends CanvasLayer
## Global UI host. Autoload name: UI. See docs/INTERFACES.md.
## notify(text), open_panel(control), close_panel(), is_panel_open(), show_minigame(packed),
## open_action_menu(interactable, actor), open_pause_menu(). Also owns the shared Theme.

signal panel_opened(panel: Control)
signal panel_closed

# Kept for older callers; new code should use UiStyle tokens directly.
const NAVY := UiStyle.SURFACE
const BLUE := UiStyle.ACCENT
const BRICK := UiStyle.BRICK
const CREAM := UiStyle.TEXT
const INK := UiStyle.BG

var theme: Theme
var title_font: Font
var body_font: Font
var _toasts: VBoxContainer
var _panel_host: Control
var _panels: Array[Control] = []


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	title_font = load(UiStyle.F_DISPLAY)
	body_font = load(UiStyle.F_SEMIBOLD)
	theme = UiStyle.theme()
	_panel_host = Control.new()
	_panel_host.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel_host.theme = theme
	add_child(_panel_host)
	# Toasts stack top-centre, below the HUD's top edge, newest at the bottom.
	_toasts = VBoxContainer.new()
	_toasts.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_toasts.offset_left = -300
	_toasts.offset_right = 300
	_toasts.offset_top = 28
	_toasts.add_theme_constant_override("separation", 8)
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toasts.theme = theme
	add_child(_toasts)
	get_tree().node_added.connect(_on_node_added)
	get_viewport().size_changed.connect(func():
		for pc in _panels:
			if is_instance_valid(pc):
				fit_to_screen(pc))


# ------------------------------------------------------------------------------------- text guard
## No text is ever cut off: any label or button set to clip, trim with "..." or cap its lines is
## switched to wrap onto more lines instead (checked once, right after it enters the tree).
func _on_node_added(n: Node) -> void:
	if n is Label or n is Button:
		_guard_text.call_deferred(n)


static func guard_text(c: Control) -> void:
	if c is Label:
		var l := c as Label
		if l.clip_text or l.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING or l.max_lines_visible > 0:
			l.clip_text = false
			l.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
			l.max_lines_visible = -1
			if l.autowrap_mode == TextServer.AUTOWRAP_OFF and not l.text.contains("\n"):
				var f: Font = l.get_theme_font("font")
				var w := f.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x if f else 200.0
				l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				l.custom_minimum_size.x = maxf(l.custom_minimum_size.x, minf(w + 2.0, 240.0))
	elif c is Button:
		var b := c as Button
		if b.text != "" and (b.clip_text or b.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING):
			b.clip_text = false
			b.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
			if not (b.get_parent() is HBoxContainer):
				b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _guard_text(n: Node) -> void:
	if is_instance_valid(n) and n is Control:
		guard_text(n as Control)


# ---------------------------------------------------------------------------------- fit to screen
## Keeps a panel entirely inside the window: lists inside it get fewer rows per page until it
## fits, then it is nudged back on screen. Runs when a panel opens and when the window resizes.
func fit_to_screen(c: Control) -> void:
	if not is_instance_valid(c) or c.has_meta("_fitting"):
		return
	c.set_meta("_fitting", true)
	await _fit(c)
	if is_instance_valid(c):
		c.remove_meta("_fitting")


func _fit(c: Control) -> void:
	var tree := get_tree()
	for i in 10:
		await tree.process_frame
		await tree.process_frame
		if not is_instance_valid(c) or not c.is_inside_tree():
			return
		var vp := c.get_viewport_rect().grow(-12.0)
		var r := c.get_global_rect()
		var over := maxf(0.0, r.size.y - vp.size.y)
		if over > 1.0:
			var pagers: Array = []
			for pg in c.find_children("*", "Pager", true, false):
				if (pg as Control).is_visible_in_tree() and (pg as Control).size.y > 130.0:
					pagers.append(pg)
			if pagers.is_empty():
				break
			for pg in pagers:
				pg.max_px = maxf(120.0, (pg as Control).size.y - over / pagers.size() - 4.0)
			continue
		# Fits. If lists were shrunk earlier and there is now room, give it back once.
		var slack := vp.size.y - r.size.y
		if slack > 60.0 and not c.has_meta("_regrown"):
			var shrunk: Array = []
			for pg in c.find_children("*", "Pager", true, false):
				if (pg as Control).is_visible_in_tree() and pg.max_px < INF and pg.page_count > 1:
					shrunk.append(pg)
			if not shrunk.is_empty():
				c.set_meta("_regrown", true)
				for pg in shrunk:
					pg.max_px = pg.max_px + (slack - 30.0) / shrunk.size()
				continue
		# Make sure it sits inside the window.
		var d := Vector2.ZERO
		if r.position.y < vp.position.y:
			d.y = vp.position.y - r.position.y
		elif r.end.y > vp.end.y:
			d.y = vp.end.y - r.end.y
		if r.position.x < vp.position.x:
			d.x = vp.position.x - r.position.x
		elif r.end.x > vp.end.x:
			d.x = vp.end.x - r.end.x
		if d != Vector2.ZERO:
			c.offset_left += d.x
			c.offset_right += d.x
			c.offset_top += d.y
			c.offset_bottom += d.y
			continue
		break


# ------------------------------------------------------------------------------------------ toasts
func notify(text: String, seconds: float = 3.0) -> void:
	var pc := PanelContainer.new()
	pc.theme_type_variation = "Toast"
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 560
	pc.add_child(l)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toasts.add_child(pc)
	while _toasts.get_child_count() > 4:
		var old := _toasts.get_child(0)
		_toasts.remove_child(old)
		old.queue_free()
	pc.modulate.a = 0.0
	pc.create_tween().tween_property(pc, "modulate:a", 1.0, 0.18)
	var tw := pc.create_tween()
	tw.tween_interval(seconds)
	tw.tween_property(pc, "modulate:a", 0.0, 0.4)
	tw.tween_callback(pc.queue_free)


# ------------------------------------------------------------------------------------------ panels
## Shows a full-screen or centered Control. Frees the mouse and disables player input until closed.
func open_panel(c: Control, pause_game: bool = false) -> void:
	_panels.append(c)
	c.set_meta("pauses", pause_game)
	_panel_host.add_child(c)
	# Panels that don't place themselves (top-left anchored at 0,0) are centred once they have
	# a size, so nothing opens half off-screen.
	if c.anchor_left == 0.0 and c.anchor_right == 0.0 and c.anchor_top == 0.0 and c.anchor_bottom == 0.0 and c.position == Vector2.ZERO:
		_center_when_sized.call_deferred(c)
	fit_to_screen.call_deferred(c)
	c.resized.connect(func(): fit_to_screen.call_deferred(c))
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var p := GameState.get_player()
	if p and p.has_method("set_input_enabled"):
		p.set_input_enabled(false)
	if pause_game:
		get_tree().paused = true
		GameClock.paused = true
	panel_opened.emit(c)


## Closes the top panel (or a specific one).
func close_panel(c: Control = null) -> void:
	if _panels.is_empty():
		return
	if c == null:
		c = _panels.back()
	_panels.erase(c)
	if c.get_meta("pauses", false):
		get_tree().paused = false
		GameClock.paused = not GameState.in_game
	if is_instance_valid(c):
		c.queue_free()
	if _panels.is_empty():
		panel_closed.emit()
		if GameState.in_game:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			var p := GameState.get_player()
			if p and p.has_method("set_input_enabled"):
				p.set_input_enabled(true)


## Center a panel on screen (call after it has its size). Panels taller or wider than the
## screen are clamped so their header and close button stay visible.
func center(c: Control) -> void:
	c.reset_size()
	var vs: Vector2 = _panel_host.size
	c.position = ((vs - c.size) * 0.5).floor().max(Vector2(16, 16))


func _center_when_sized(c: Control) -> void:
	if not is_instance_valid(c) or not c.is_inside_tree():
		return
	if c.anchor_left == 0.0 and c.anchor_right == 0.0 and c.position == Vector2.ZERO:
		center(c)


func is_panel_open() -> bool:
	return not _panels.is_empty()


func close_all() -> void:
	while not _panels.is_empty():
		close_panel()


## Full-screen mini game host (jobs, classes). The mini game calls UI.close_panel() when done.
func show_minigame(packed: PackedScene) -> Node:
	var inst := packed.instantiate()
	var c: Control
	if inst is Control:
		c = inst
		c.set_anchors_preset(Control.PRESET_FULL_RECT)
	else:
		var svc := SubViewportContainer.new()
		svc.stretch = true
		svc.set_anchors_preset(Control.PRESET_FULL_RECT)
		var sv := SubViewport.new()
		sv.own_world_3d = true
		sv.add_child(inst)
		svc.add_child(sv)
		c = svc
	open_panel(c)
	return inst


# ------------------------------------------------------------------------------------------ menus
func open_action_menu(target: Interactable, actor: Node) -> void:
	if is_panel_open() or target == null:
		return
	var acts := target.get_actions(actor)
	var pc := PanelContainer.new()
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	pc.add_child(outer)
	var title := Label.new()
	title.theme_type_variation = "HeaderSmall"
	title.text = target.display_name
	outer.add_child(title)
	# Long lists (NPCs offer dozens of Life actions) scroll instead of running off screen.
	var scroll := Pager.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var vh: float = get_viewport().get_visible_rect().size.y
	scroll.custom_minimum_size = Vector2(460, minf(acts.size() * 46.0, vh * 0.62))
	outer.add_child(scroll)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(v)
	var first: Button
	for a in acts:
		var b := Button.new()
		var mins: float = a.get("minutes", 0.0)
		b.text = String(a.get("label", a["id"])) + ("   (%s)" % _dur(mins) if mins >= 1.0 else "")
		b.disabled = not a.get("enabled", true)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var id: String = a["id"]
		b.pressed.connect(func():
			close_panel(pc)
			if is_instance_valid(target):
				target.perform(id, actor))
		v.add_child(b)
		if first == null and not b.disabled:
			first = b
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(func(): close_panel(pc))
	outer.add_child(cancel)
	open_panel(pc)
	pc.reset_size()
	center(pc)
	(first if first else cancel).grab_focus()


static func _dur(m: float) -> String:
	if m < 60.0:
		return "%d min" % int(m)
	return "%.1f h" % (m / 60.0)


## Everything you can do by yourself or at this place (Life "self" and "place" actions):
## exercise, check your phone, shop, study, apply for a job here, shoplift...
func open_life_menu() -> void:
	if is_panel_open():
		return
	var life := get_node_or_null("/root/Life")
	if life == null:
		return
	var m: Control = load("res://life/ui/action_menu.gd").new()
	m.custom_minimum_size = Vector2(560, minf(760.0, get_viewport().get_visible_rect().size.y * 0.85))
	open_panel(m)
	m.open_for(null)
	m.reset_size()
	center(m)


## The people you know: relationship tier, friendship, romance.
func open_people() -> void:
	if is_panel_open():
		return
	var p: Control = load("res://life/ui/relationships_panel.gd").new()
	var wrap := PanelContainer.new()
	var v := VBoxContainer.new()
	wrap.add_child(v)
	v.add_child(p)
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(func(): close_panel(wrap))
	v.add_child(close)
	open_panel(wrap)
	wrap.reset_size()
	center(wrap)


func open_map() -> void:
	if is_panel_open():
		return
	open_panel(load("res://ui/map_screen.gd").new())


func open_pause_menu() -> void:
	if is_panel_open():
		return
	open_panel(load("res://ui/pause_menu.gd").new(), true)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel"):
		if is_panel_open():
			var top: Control = _panels.back()
			if top.has_method("on_back"):
				top.on_back()
			else:
				close_panel()
			get_viewport().set_input_as_handled()
		elif GameState.in_game:
			open_pause_menu()
			get_viewport().set_input_as_handled()
