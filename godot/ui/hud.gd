extends CanvasLayer
## In-game HUD: clock and date, money (from Life.money when that autoload exists), district,
## crosshair, interaction prompt, FPS. Other systems can add widgets with add_widget().

var _clock: Label
var _date: Label
var _money: Label
var _district: Label
var _prompt: Label
var _fps: Label
var _cross: Control
var _right: VBoxContainer
var _player: Node
var _bars := {}
var _mood: Label
var _activity: Label
var _activity_bar: ProgressBar


var _prompt_box: PanelContainer
var _prompt_key: Label
var _weather: Label


func _ready() -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	# Top-left status card: clock, date and weather, money, district, needs.
	var box := PanelContainer.new()
	box.theme_type_variation = "HudPanel"
	box.add_theme_stylebox_override("panel", UiStyle.hud_box(16))
	box.position = Vector2(28, 24)
	box.custom_minimum_size.x = 300
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	box.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	v.add_child(top)
	_clock = Label.new()
	_clock.theme_type_variation = "HudTitle"
	_clock.add_theme_font_size_override("font_size", 60)
	top.add_child(_clock)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", -2)
	dv.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_child(dv)
	_date = Label.new()
	_date.uppercase = true
	_date.theme_type_variation = "HeaderSmall"
	_date.add_theme_color_override("font_color", UiStyle.TEXT)
	dv.add_child(_date)
	_weather = Label.new()
	_weather.theme_type_variation = "Muted"
	dv.add_child(_weather)
	_money = Label.new()
	_money.theme_type_variation = "Money"
	_money.add_theme_font_size_override("font_size", 17)
	v.add_child(_money)
	_district = Label.new()
	_district.uppercase = true
	_district.theme_type_variation = "HeaderSmall"
	_district.add_theme_font_size_override("font_size", 15)
	v.add_child(_district)
	_build_needs(v)
	_right = VBoxContainer.new()
	_right.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_right.offset_left = -388
	_right.offset_right = -28
	_right.offset_top = 24
	_right.add_theme_constant_override("separation", 10)
	_right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_right)
	_fps = Label.new()
	_fps.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_fps.theme_type_variation = "Caption"
	_right.add_child(_fps)
	_cross = Control.new()
	_cross.set_anchors_preset(Control.PRESET_CENTER)
	_cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cross.draw.connect(func():
		_cross.draw_circle(Vector2.ZERO, 3.5, Color(0, 0, 0, 0.35))
		_cross.draw_circle(Vector2.ZERO, 2.2, Color(1, 1, 1, 0.9)))
	root.add_child(_cross)
	# Interaction prompt: a pill with a key cap, bottom centre ("[E] Talk" -> [E] + "Talk").
	var pc := CenterContainer.new()
	pc.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	pc.offset_left = -600
	pc.offset_right = 600
	pc.offset_top = -200
	pc.offset_bottom = -140
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(pc)
	_prompt_box = PanelContainer.new()
	var psb := UiStyle.box(Color(UiStyle.BG, 0.78), 22, 0, Color(1, 1, 1, 0.1))
	psb.content_margin_left = 8
	psb.content_margin_right = 20
	psb.content_margin_top = 7
	psb.content_margin_bottom = 7
	_prompt_box.add_theme_stylebox_override("panel", psb)
	_prompt_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_box.visible = false
	pc.add_child(_prompt_box)
	var ph := HBoxContainer.new()
	ph.add_theme_constant_override("separation", 12)
	_prompt_box.add_child(ph)
	_prompt_key = Label.new()
	_prompt_key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_key.custom_minimum_size = Vector2(34, 30)
	_prompt_key.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt_key.add_theme_font_override("font", load(UiStyle.F_BOLD))
	_prompt_key.add_theme_font_size_override("font_size", 16)
	_prompt_key.add_theme_color_override("font_color", UiStyle.BG)
	var ksb := UiStyle.box(UiStyle.TEXT, 15, 0)
	ksb.content_margin_left = 9
	ksb.content_margin_right = 9
	_prompt_key.add_theme_stylebox_override("normal", ksb)
	ph.add_child(_prompt_key)
	_prompt = Label.new()
	_prompt.add_theme_font_override("font", load(UiStyle.F_MEDIUM))
	_prompt.add_theme_font_size_override("font_size", 20)
	_prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ph.add_child(_prompt)
	# Life's messages (action results, "You passed out", warnings) show as toasts.
	var life := get_node_or_null("/root/Life")
	if life and life.has_signal("notify") and not life.notify.is_connected(UI.notify):
		life.notify.connect(UI.notify)
	UI.panel_opened.connect(func(_p): root.visible = false)
	UI.panel_closed.connect(func(): root.visible = true)


## Shows "[E] Talk to Silas" as a key cap + text; plain text without a [key] shows alone.
func _set_prompt(t: String) -> void:
	_prompt_box.visible = t != ""
	var key := ""
	var rest := t
	if t.begins_with("["):
		var close := t.find("]")
		if close > 0 and close <= 12:
			key = t.substr(1, close - 1)
			rest = t.substr(close + 1).strip_edges()
	_prompt_key.visible = key != ""
	_prompt_key.text = key
	_prompt.text = rest


## Add a Control to the right-hand HUD column (needs bars, job timer, objectives...).
func add_widget(c: Control) -> void:
	_right.add_child(c)


func _process(_d: float) -> void:
	_clock.text = GameClock.time_string()
	var cl := get_node_or_null("/root/CityLife")
	_date.text = GameClock.date_string()
	_weather.text = cl.weather_string() if cl else ""
	_weather.visible = _weather.text != ""
	var life := get_node_or_null("/root/Life")
	if life and "money" in life:
		var m = life.money
		if m is Object and "cash" in m:
			m = m.cash
		_money.text = "$%s" % _commas(m) if (m is int or m is float) else str(m)
		var bank := get_node_or_null("/root/Bank")
		if bank and m is float:
			_money.text = "$%s cash    $%s bank" % [_commas(m), _commas(bank.checking())]
	else:
		_money.text = ""
	if _player == null:
		_player = GameState.get_player()
		if _player and _player.has_signal("focus_changed"):
			_player.focus_changed.connect(_on_focus)
	if _player:
		_district.text = _nearest_district(_player.global_position)
		if _player.get("sitting"):
			_set_prompt("[E] Stand up")
		elif _player.get("focus") == null:
			_set_prompt("")
	_update_needs(life)
	_fps.visible = Settings.show_fps
	_fps.text = "%d FPS" % Engine.get_frames_per_second()


func _on_focus(it: Interactable) -> void:
	_set_prompt(it.get_prompt(_player) if it else "")


var _dist_cache := ""
var _dist_t := 0.0
func _nearest_district(p: Vector3) -> String:
	_dist_t -= get_process_delta_time()
	if _dist_t > 0.0:
		return _dist_cache
	_dist_t = 1.0
	var best := INF
	for d in CityData.labels.get("districts", []):
		var dd := Vector2(d["x"] - p.x, d["z"] - p.z).length()
		if dd < best:
			best = dd
			_dist_cache = d["name"]
	return _dist_cache


static func _commas(v) -> String:
	var s := str(int(v))
	var out := ""
	var n := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		n += 1
		if n % 3 == 0 and i > 0 and s[i - 1] != "-":
			out = "," + out
	return out


# --- Needs ------------------------------------------------------------------

func _build_needs(v: VBoxContainer) -> void:
	var life := get_node_or_null("/root/Life")
	if life == null or not ("needs" in life) or life.needs == null:
		return
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 6)
	v.add_child(sep)
	_mood = Label.new()
	_mood.theme_type_variation = "Strong"
	_mood.add_theme_font_size_override("font_size", 16)
	v.add_child(_mood)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 5)
	v.add_child(grid)
	for id in life.needs.ids():
		var l := Label.new()
		l.text = life.needs.label(id)
		l.custom_minimum_size = Vector2(76, 0)
		l.theme_type_variation = "Muted"
		l.add_theme_font_size_override("font_size", 14)
		grid.add_child(l)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(180, 6)
		bar.show_percentage = false
		bar.max_value = 100
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.add_theme_stylebox_override("fill", UiStyle.box(UiStyle.GOOD, 3, 0))
		bar.add_theme_stylebox_override("background", UiStyle.box(Color(1, 1, 1, 0.12), 3, 0))
		grid.add_child(bar)
		_bars[id] = bar
	_activity = Label.new()
	_activity.add_theme_color_override("font_color", UiStyle.ACCENT)
	_activity.visible = false
	v.add_child(_activity)
	_activity_bar = ProgressBar.new()
	_activity_bar.custom_minimum_size = Vector2(214, 6)
	_activity_bar.max_value = 1.0
	_activity_bar.show_percentage = false
	_activity_bar.visible = false
	v.add_child(_activity_bar)


func _update_needs(life: Node) -> void:
	if life == null or _bars.is_empty():
		return
	_mood.text = "Mood: %s" % life.needs.mood_label() if life.needs.enabled else "Needs off"
	for id in _bars:
		var val: float = life.needs.get_value(id)
		var bar: ProgressBar = _bars[id]
		bar.value = val
		var col := UiStyle.BAD if val < 20.0 else (UiStyle.WARN if val < 45.0 else UiStyle.GOOD)
		var fill := bar.get_theme_stylebox("fill") as StyleBoxFlat
		if fill and fill.bg_color != col:
			fill.bg_color = col
	var busy: bool = life.actions.busy()
	_activity.visible = busy
	_activity_bar.visible = busy
	if busy:
		_activity.text = str(life.actions.get_def(life.actions.current.id).get("name", ""))
		_activity_bar.value = life.actions.progress()
