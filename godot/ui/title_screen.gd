class_name TitleScreen
extends Node3D
## Title screen: the city at golden hour behind a slow orbiting camera, with the main menu.

const CITY_SCENE := "res://world/city.tscn"
const ORBIT_CENTER := Vector3(150.0, 20.0, 420.0)   # over Founders' Quad toward the Carillon Spire

var _cam: Camera3D
var _t := 0.0
var _menu: Control


const BACKDROPS := ["res://assets/ui/title_backdrop.jpg", "res://assets/ui/title_backdrop_2.jpg", "res://assets/ui/title_backdrop_3.jpg"]

var _art: TextureRect
var _art_i := 0
var _art_t := 0.0


func _ready() -> void:
	GameState.in_game = false
	GameClock.paused = true
	GameClock.set_time(1, 17, 40)   # golden hour backdrop
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# Key art: stills rendered from the real city, slowly drifting (Ken Burns) and cross-fading.
	# Falls back to the low-detail orbit when the stills aren't in the build.
	if not ResourceLoader.exists(BACKDROPS[0]):
		_orbit_backdrop()
	_build_menu()


func _orbit_backdrop() -> void:
	var map: Node3D = load("res://assets/map/city.glb").instantiate()
	add_child(map)
	for mi in map.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m: Material = mi.mesh.surface_get_material(s)
			if m is StandardMaterial3D:
				m = m.duplicate()
				m.vertex_color_use_as_albedo = true
				m.roughness = 0.9
				mi.set_surface_override_material(s, m)
	add_child(DayNight.new())
	_cam = Camera3D.new()
	_cam.far = 4000.0
	_cam.fov = 60.0
	add_child(_cam)
	_cam.make_current()


func _process(delta: float) -> void:
	_t += delta * 0.03
	if _cam:
		var p := ORBIT_CENTER + Vector3(cos(_t) * 420.0, 120.0, sin(_t) * 420.0)
		_cam.look_at_from_position(p, ORBIT_CENTER, Vector3.UP)
	if _art:
		_art_t += delta
		var k := fmod(_art_t, 18.0) / 18.0
		var s := 1.06 + 0.06 * k
		_art.scale = Vector2(s, s)
		_art.pivot_offset = _art.size * Vector2(0.62, 0.5)
		if _art_t >= 18.0:
			_art_t = 0.0
			_next_art()


func _next_art() -> void:
	var avail: Array = BACKDROPS.filter(func(p): return ResourceLoader.exists(p))
	if avail.size() < 2:
		return
	_art_i = (_art_i + 1) % avail.size()
	var tw := create_tween()
	tw.tween_property(_art, "modulate", Color(0, 0, 0), 0.6)
	tw.tween_callback(func(): _art.texture = load(avail[_art_i]))
	tw.tween_property(_art, "modulate", Color.WHITE, 0.9)


func _build_menu() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)
	if ResourceLoader.exists(BACKDROPS[0]):
		var clip := Control.new()
		clip.set_anchors_preset(Control.PRESET_FULL_RECT)
		clip.clip_contents = true
		root.add_child(clip)
		_art = TextureRect.new()
		_art.set_anchors_preset(Control.PRESET_FULL_RECT)
		_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_art.texture = load(BACKDROPS[0])
		clip.add_child(_art)
	# Left-to-right scrim so the menu reads over any backdrop, plus a soft bottom vignette.
	var shade := TextureRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.texture = _gradient_tex([Color(UiStyle.BG, 0.94), Color(UiStyle.BG, 0.80), Color(UiStyle.BG, 0.0)], [0.0, 0.34, 0.72], false)
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	root.add_child(shade)
	var bottom := TextureRect.new()
	bottom.set_anchors_preset(Control.PRESET_FULL_RECT)
	bottom.texture = _gradient_tex([Color(UiStyle.BG, 0.0), Color(UiStyle.BG, 0.0), Color(UiStyle.BG, 0.7)], [0.0, 0.62, 1.0], true)
	bottom.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bottom.stretch_mode = TextureRect.STRETCH_SCALE
	root.add_child(bottom)

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	col.offset_left = 120
	col.offset_right = 760
	col.offset_top = 0
	col.offset_bottom = 0
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 0)
	root.add_child(col)
	var kicker := UiStyle.section("Old North State University  ·  State of Pamlico")
	kicker.add_theme_color_override("font_color", UiStyle.GOLD)
	col.add_child(kicker)
	var t := Label.new()
	t.text = "CATHEDRAL\nMOUNT"
	t.theme_type_variation = "HeaderLarge"
	t.add_theme_font_size_override("font_size", 168)
	t.add_theme_constant_override("line_spacing", -44)
	col.add_child(t)
	var rule := ColorRect.new()
	rule.color = UiStyle.ACCENT
	rule.custom_minimum_size = Vector2(96, 4)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(rule)
	var gap0 := Control.new()
	gap0.custom_minimum_size.y = 18
	col.add_child(gap0)
	var sub := UiStyle.label("Life in a college town. Work, study, date, drive, and get into trouble.", 20, UiStyle.TEXT_DIM)
	col.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size.y = 56
	col.add_child(gap)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	col.add_child(v)
	var first: Button = null
	var latest := GameState.latest_slot()
	if latest >= 0:
		first = _btn(v, "Continue", func(): load_and_start(GameState.latest_slot()))
	var ng := _btn(v, "New Game", _new_game)
	if latest >= 0:
		_btn(v, "Load Game", func(): load("res://ui/save_slots.gd").open_as_panel(false))
	_btn(v, "Settings", func(): UI.open_panel(load("res://ui/settings_menu.gd").new()))
	if ResourceLoader.exists("res://npc/generator/npc_generator.gd"):
		_btn(v, "NPC Generator", func(): UI.open_panel(load("res://npc/generator/npc_generator.gd").new()))
	_btn(v, "Quit", func(): get_tree().quit())
	(first if first else ng).grab_focus()
	var foot := HBoxContainer.new()
	foot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	foot.offset_left = 120
	foot.offset_right = -80
	foot.offset_top = -72
	foot.offset_bottom = -40
	root.add_child(foot)
	var ver := UiStyle.label("v" + str(ProjectSettings.get_setting("application/config/version")))
	ver.theme_type_variation = "Caption"
	ver.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(ver)
	var keys := UiStyle.label("↑ ↓  choose      Enter  select")
	keys.theme_type_variation = "Caption"
	foot.add_child(keys)
	_menu = root


static func _gradient_tex(cols: Array, offs: Array, vertical: bool) -> GradientTexture2D:
	var g := Gradient.new()
	g.colors = PackedColorArray(cols)
	g.offsets = PackedFloat32Array(offs)
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 256
	gt.height = 256
	gt.fill_to = Vector2(0, 1) if vertical else Vector2(1, 0)
	return gt


func _btn(v: VBoxContainer, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text.to_upper()
	b.theme_type_variation = "MenuButtonBig"
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.x = 420
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.pressed.connect(cb)
	v.add_child(b)
	return b


func _new_game() -> void:
	var cc = load("res://ui/character_creator.gd").new()
	cc.confirmed.connect(func(profile: Dictionary):
		UI.close_all()
		start_new(profile))
	UI.open_panel(cc)


static func start_new(profile: Dictionary) -> void:
	GameState.player_profile = profile
	GameClock.set_time(1, GameClock.START_HOUR, 0)
	GameClock.speed = 1.0
	if GameState.has_meta("pending_player_pos"):
		GameState.remove_meta("pending_player_pos")
	GameState.get_tree().change_scene_to_file(CITY_SCENE)


static func load_and_start(slot: int) -> void:
	var data := GameState.load_game(slot)
	if data.is_empty():
		UI.notify(GameState.last_save_error if GameState.last_save_error != "" else "No save found.")
		return
	if data.has("player_pos"):
		GameState.set_meta("pending_player_pos", data["player_pos"])
	GameState.get_tree().paused = false
	GameState.get_tree().change_scene_to_file(CITY_SCENE)
