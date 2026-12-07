extends PanelContainer
## Light character customization: name, sex, height, build, skin, hair, clothes.
## Emits confirmed(profile) with a GameState.player_profile-shaped Dictionary.

signal confirmed(profile: Dictionary)

var profile: Dictionary = GameState.default_profile()
var _preview: CharacterAppearance
var _pivot: Node3D
var _height_label: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := UiStyle.box(UiStyle.BG, 0, 0)
	add_theme_stylebox_override("panel", bg)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 0)
	add_child(h)
	# preview
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.custom_minimum_size = Vector2(620, 0)
	svc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(svc)
	var sv := SubViewport.new()
	sv.own_world_3d = true
	sv.msaa_3d = Viewport.MSAA_4X
	svc.add_child(sv)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	# Photo-studio look: soft sky gradient, warm key, cool rim, a matte floor that fades out.
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color("#1B2A3C")
	sm.sky_horizon_color = Color("#3A4C61")
	sm.ground_horizon_color = Color("#2A3746")
	sm.ground_bottom_color = Color("#0E141C")
	sm.sun_angle_max = 0.0
	sky.sky_material = sm
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = sky
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.environment.ambient_light_energy = 1.1
	env.environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.environment.tonemap_exposure = 1.05
	env.environment.ssao_enabled = true
	sv.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-30, 35, 0)
	key.light_color = Color("#FFD9A8")
	key.light_energy = 1.5
	key.shadow_enabled = true
	sv.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-15, 200, 0)
	rim.light_color = Color("#9CC4E8")
	rim.light_energy = 0.9
	sv.add_child(rim)
	var floor := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.9
	pm.bottom_radius = 0.92
	pm.height = 0.05
	pm.radial_segments = 96
	floor.mesh = pm
	floor.position.y = -0.025
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color("#2A3542")
	fm.roughness = 0.55
	floor.material_override = fm
	sv.add_child(floor)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.905
	tm.outer_radius = 0.925
	ring.mesh = tm
	ring.position.y = 0.0
	var rm := StandardMaterial3D.new()
	rm.albedo_color = UiStyle.ACCENT
	rm.emission_enabled = true
	rm.emission = UiStyle.ACCENT
	rm.emission_energy_multiplier = 1.4
	ring.material_override = rm
	sv.add_child(ring)
	_pivot = Node3D.new()
	sv.add_child(_pivot)
	_preview = CharacterAppearance.new()
	_pivot.add_child(_preview)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.05, 3.6)
	cam.rotation_degrees.x = -4
	cam.fov = 36
	sv.add_child(cam)
	# options: a side sheet with a fixed header and footer, scrolling body
	var side := PanelContainer.new()
	side.custom_minimum_size = Vector2(640, 0)
	var ssb := UiStyle.box(UiStyle.SURFACE, 0, 0)
	ssb.border_color = UiStyle.LINE_STRONG
	ssb.border_width_left = 1
	side.add_theme_stylebox_override("panel", ssb)
	h.add_child(side)
	var sv2 := VBoxContainer.new()
	sv2.add_theme_constant_override("separation", 0)
	side.add_child(sv2)
	var head := MarginContainer.new()
	for m in ["left", "right"]:
		head.add_theme_constant_override("margin_" + m, 40)
	head.add_theme_constant_override("margin_top", 44)
	head.add_theme_constant_override("margin_bottom", 16)
	sv2.add_child(head)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 2)
	head.add_child(hv)
	hv.add_child(UiStyle.section("New game"))
	var t := Label.new()
	t.text = "Create your character"
	t.theme_type_variation = "HeaderMedium"
	t.add_theme_font_size_override("font_size", 56)
	hv.add_child(t)
	var cash := UiStyle.label("Everyone starts with $%s in cash. Your body, look and clothes change as you live." % str(GameState.STARTING_CASH), 0, UiStyle.TEXT_DIM, true)
	cash.theme_type_variation = "Muted"
	hv.add_child(cash)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sv2.add_child(scroll)
	var body := MarginContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for m in ["left", "right"]:
		body.add_theme_constant_override("margin_" + m, 40)
	body.add_theme_constant_override("margin_top", 8)
	body.add_theme_constant_override("margin_bottom", 24)
	scroll.add_child(body)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 12)
	body.add_child(v)
	v.add_child(UiStyle.section("Identity"))
	var name_edit := LineEdit.new()
	name_edit.text = profile["name"]
	name_edit.placeholder_text = "Name"
	name_edit.max_length = 24
	name_edit.text_changed.connect(func(s): profile["name"] = s)
	_row(v, "Name", name_edit)
	_choice(v, "Body", ["Male", "Female"], 0, func(i):
		profile["sex"] = ["male", "female"][i]
		_height_slider.value = 176 if i == 0 else 163
		_weight_slider.value = 72 if i == 0 else 60)
	v.add_child(HSeparator.new())
	v.add_child(UiStyle.section("Body"))
	_age_slider = _slider_row(v, "Age", 18, 80, 1, profile["age"], func(x): profile["age"] = int(x), func(x): return "%d" % int(x))
	_height_slider = _slider_row(v, "Height", 150, 200, 1, profile["height_cm"], func(x): profile["height_cm"] = int(x), func(x): return _fmt_height(int(x)))
	_weight_slider = _slider_row(v, "Weight", 40, 150, 1, profile["weight_kg"], func(x): profile["weight_kg"] = float(x), func(x): return "%d kg (%d lb)" % [int(x), int(round(x * 2.20462))])
	_choice(v, "Muscularity", MUSCLE_PRESETS.map(func(m): return m[0]), 1, func(i): profile["muscle"] = MUSCLE_PRESETS[i][1])
	_bmi_label = Label.new()
	_bmi_label.theme_type_variation = "Muted"
	_row(v, "", _bmi_label)
	v.add_child(HSeparator.new())
	v.add_child(UiStyle.section("Look"))
	_swatches(v, "Skin tone", CharacterAppearance.SKIN_TONES, "skin")
	_choice(v, "Hair style", CharacterAppearance.HAIR_STYLES, profile["hair_style"], func(i): profile["hair_style"] = i)
	_swatches(v, "Hair color", CharacterAppearance.HAIR_COLORS, "hair_color")
	_swatches(v, "Shirt", CharacterAppearance.CLOTH_COLORS, "shirt_color")
	_swatches(v, "Pants", CharacterAppearance.CLOTH_COLORS, "pants_color")
	var foot := PanelContainer.new()
	var fsb := UiStyle.box(UiStyle.SURFACE_2, 0, 0)
	fsb.border_color = UiStyle.LINE_STRONG
	fsb.border_width_top = 1
	fsb.content_margin_left = 40
	fsb.content_margin_right = 40
	fsb.content_margin_top = 20
	fsb.content_margin_bottom = 24
	foot.add_theme_stylebox_override("panel", fsb)
	sv2.add_child(foot)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	foot.add_child(row)
	var back := Button.new()
	back.text = "Back"
	back.theme_type_variation = "GhostButton"
	back.pressed.connect(on_back)
	row.add_child(back)
	row.add_child(UiKit.spacer())
	var go := Button.new()
	go.text = "Start life in Cathedral Mount"
	go.theme_type_variation = "PrimaryButton"
	go.custom_minimum_size.y = 48
	go.pressed.connect(func():
		if String(profile["name"]).strip_edges() == "":
			profile["name"] = "Alex"
		confirmed.emit(profile))
	row.add_child(go)
	_refresh()
	go.grab_focus()


var _height_slider: HSlider
var _weight_slider: HSlider
var _age_slider: HSlider
var _bmi_label: Label
const MUSCLE_PRESETS := [["Untrained", 2], ["Average", 4], ["Fit", 6], ["Athletic", 7], ["Very muscular", 9]]


func _slider_row(v: VBoxContainer, label: String, lo: float, hi: float, step: float, val: float, set_cb: Callable, fmt: Callable) -> HSlider:
	var sl := HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = step
	sl.value = val
	sl.custom_minimum_size.x = 260
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var l := Label.new()
	l.custom_minimum_size.x = 170
	l.text = fmt.call(val)
	sl.value_changed.connect(func(x):
		set_cb.call(x)
		l.text = fmt.call(x)
		_refresh())
	var hh := HBoxContainer.new()
	hh.add_child(sl)
	hh.add_child(l)
	_row(v, label, hh)
	return sl


func on_back() -> void:
	UI.close_panel(self)


func _process(delta: float) -> void:
	if _pivot:
		_pivot.rotation.y += delta * 0.5


static func _fmt_height(cm: int) -> String:
	var inches := cm / 2.54
	return "%d cm  (%d'%d\")" % [cm, int(inches / 12), int(round(fmod(inches, 12.0)))]


func _refresh() -> void:
	var bmi := GameState.bmi(profile)
	profile["build"] = clampf((bmi - 17.0) / 18.0, 0.0, 1.0)
	if _bmi_label:
		var cat := "underweight" if bmi < 18.5 else ("healthy" if bmi < 25.0 else ("overweight" if bmi < 30.0 else "obese"))
		_bmi_label.text = "BMI %.1f (%s)" % [bmi, cat]
	_preview.build(profile)
	_preview.set_first_person(false)


func _row(v: VBoxContainer, label: String, c: Control) -> void:
	var h := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size.x = 140
	l.theme_type_variation = "Muted"
	l.add_theme_font_size_override("font_size", 16)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(c)
	v.add_child(h)


func _choice(v: VBoxContainer, label: String, names: Array, sel: int, cb: Callable) -> void:
	var o := OptionButton.new()
	for n in names:
		o.add_item(n)
	o.selected = sel
	o.item_selected.connect(func(i):
		cb.call(i)
		_refresh())
	_row(v, label, o)


func _swatches(v: VBoxContainer, label: String, colors: Array, key: String) -> void:
	var h := HFlowContainer.new()
	h.add_theme_constant_override("h_separation", 8)
	h.add_theme_constant_override("v_separation", 8)
	var group := ButtonGroup.new()
	for i in colors.size():
		var b := Button.new()
		b.custom_minimum_size = Vector2(34, 34)
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = int(profile.get(key, 0)) == i
		b.tooltip_text = label
		var sb := StyleBoxFlat.new()
		sb.bg_color = colors[i]
		sb.set_corner_radius_all(17)
		sb.border_color = Color(1, 1, 1, 0.14)
		sb.set_border_width_all(1)
		sb.anti_aliasing = true
		b.add_theme_stylebox_override("normal", sb)
		var sbh: StyleBoxFlat = sb.duplicate()
		sbh.border_color = Color(1, 1, 1, 0.6)
		sbh.set_border_width_all(2)
		b.add_theme_stylebox_override("hover", sbh)
		var sbp: StyleBoxFlat = sb.duplicate()
		sbp.border_color = Color.WHITE
		sbp.set_border_width_all(3)
		sbp.expand_margin_left = 3
		sbp.expand_margin_right = 3
		sbp.expand_margin_top = 3
		sbp.expand_margin_bottom = 3
		b.add_theme_stylebox_override("pressed", sbp)
		b.add_theme_stylebox_override("hover_pressed", sbp)
		b.add_theme_stylebox_override("focus", UiStyle.box(Color(0, 0, 0, 0), 17, 0, UiStyle.ACCENT, 2))
		var idx := i
		b.pressed.connect(func():
			profile[key] = idx
			_refresh())
		h.add_child(b)
	_row(v, label, h)
