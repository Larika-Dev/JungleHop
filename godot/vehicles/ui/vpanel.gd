class_name VPanel
extends PanelContainer
## Base for the vehicle panels: centred, Esc closes, small builders for rows and buttons.

var body: VBoxContainer


func _init() -> void:
	custom_minimum_size = Vector2(560, 0)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	add_child(body)


func _ready() -> void:
	_recenter.call_deferred()


func _recenter() -> void:
	if is_inside_tree():
		UI.center(self)


func close() -> void:
	UI.close_panel(self)


func clear() -> void:
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()


func title(text: String, sub := "") -> Label:
	var t := Label.new()
	t.text = text
	t.theme_type_variation = "HeaderMedium"
	body.add_child(t)
	if sub != "":
		var s := Label.new()
		s.text = sub
		s.modulate = Color(1, 1, 1, 0.75)
		s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		s.custom_minimum_size.x = 520
		body.add_child(s)
	return t


func text(t: String, parent: Control = null, dim := false) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 200
	if dim:
		l.modulate = Color(1, 1, 1, 0.7)
	(parent if parent else body).add_child(l)
	return l


func button(t: String, cb: Callable, parent: Control = null, enabled := true) -> Button:
	var b := Button.new()
	b.text = t
	b.disabled = not enabled
	b.pressed.connect(cb)
	(parent if parent else body).add_child(b)
	return b


func row(parent: Control = null) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	(parent if parent else body).add_child(h)
	return h


func sep() -> void:
	body.add_child(HSeparator.new())


func scroll(height := 360.0) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, height)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	sc.add_child(v)
	body.add_child(sc)
	return v


func option(items: Array, selected: int, cb: Callable, parent: Control = null) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(str(it))
	o.select(clampi(selected, 0, maxi(0, items.size() - 1)))
	o.item_selected.connect(cb)
	(parent if parent else body).add_child(o)
	return o


func swatch(c: Color, cb: Callable, parent: Control, size := 28.0, tip := "") -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(size, size)
	b.tooltip_text = tip
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(4)
	sb.border_color = Color(1, 1, 1, 0.4)
	sb.set_border_width_all(1)
	b.add_theme_stylebox_override("normal", sb)
	var hb := sb.duplicate()
	hb.border_color = Color.WHITE
	hb.set_border_width_all(3)
	b.add_theme_stylebox_override("hover", hb)
	b.add_theme_stylebox_override("pressed", hb)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


static func money(v: float) -> String:
	var s := str(int(roundf(absf(v))))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-$" if v < 0 else "$") + s + out
