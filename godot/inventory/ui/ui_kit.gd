class_name UiKit
extends RefCounted
## Small builders shared by the inventory, shop, phone and pause screens so they
## all keep the beta's navy/heaven-blue look (UI.theme).

const GREEN := UiStyle.GOOD
const RED := UiStyle.BAD
const MUTED := UiStyle.TEXT_DIM
const GOLD := UiStyle.GOLD


static func label(text: String, size: int = 0, color: Color = Color(0, 0, 0, 0)) -> Label:
	var l := Label.new()
	l.text = text
	if size > 0:
		l.add_theme_font_size_override("font_size", size)
	if color.a > 0.0:
		l.add_theme_color_override("font_color", color)
	# Only long text wraps. A wrapping Label reports almost no minimum width, so inside an
	# HBox it collapses to one letter per line (the old pause-menu header bug).
	if text.length() > 56:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.custom_minimum_size.x = 240
	return l


static func header(text: String, variation: String = "HeaderSmall") -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	if variation == "HeaderSmall":
		l.uppercase = true
	return l


static func button(text: String, cb: Callable, disabled: bool = false, tooltip: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = disabled
	b.tooltip_text = tooltip
	b.pressed.connect(cb)
	return b


static func hbox(sep: int = 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func vbox(sep: int = 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


static func scroll(child: Control, min_size: Vector2 = Vector2.ZERO) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size = min_size
	child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(child)
	return s


## A soft card behind a row (lists of items, contacts, messages).
static func card(child: Control, tint: Color = Color(1, 1, 1, 0.05)) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.theme_type_variation = "Card"
	if tint != Color(1, 1, 1, 0.05):
		var sb := UiStyle.card_box()
		sb.bg_color = UiStyle.SURFACE_2.lerp(Color(tint, 1.0), clampf(tint.a * 2.0, 0.0, 0.6))
		pc.add_theme_stylebox_override("panel", sb)
	pc.add_child(child)
	return pc


static func bar(value: float, max_value: float = 100.0, color: Color = UiStyle.ACCENT, width: float = 160.0) -> ProgressBar:
	var p := ProgressBar.new()
	p.max_value = max_value
	p.value = value
	p.show_percentage = false
	p.custom_minimum_size = Vector2(width, 8)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := UiStyle.box(color, 4, 0)
	p.add_theme_stylebox_override("fill", fill)
	return p


static func money(v: float) -> String:
	var neg := v < 0.0
	var s := "%.2f" % absf(v)
	var parts := s.split(".")
	var whole := parts[0]
	var out := ""
	while whole.length() > 3:
		out = "," + whole.substr(whole.length() - 3) + out
		whole = whole.substr(0, whole.length() - 3)
	return ("-" if neg else "") + "$" + whole + out + "." + parts[1]


static func clear(c: Node) -> void:
	for ch in c.get_children():
		c.remove_child(ch)
		ch.queue_free()


static func swatch(color: Color, size: float = 22.0) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(size, size)
	return r


static func cloth_color(i: int) -> Color:
	var cs := [Color("#80B4D9"), Color("#142B4E"), Color("#F3F0E8"), Color("#2F3F33"), Color("#6B1F1A"), Color("#3A3C3E"), Color("#E0B341"), Color("#B8577A"), Color("#5F646A"), Color("#1A1A1A")]
	return cs[clampi(i, 0, cs.size() - 1)]


## Game minutes -> "Tue 3:05 PM" (Day 1 = Monday).
static func when(total_minutes: float) -> String:
	var t := int(total_minutes)
	var day := t / 1440 + 1
	var wd: String = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"][(day - 1) % 7]
	var h := (t % 1440) / 60
	var m := t % 60
	return "%s %d:%02d %s" % [wd, h % 12 if h % 12 != 0 else 12, m, "AM" if h < 12 else "PM"]


static func clock(total_minutes: float) -> String:
	var t := int(total_minutes)
	var h := (t % 1440) / 60
	return "%d:%02d %s" % [h % 12 if h % 12 != 0 else 12, t % 60, "AM" if h < 12 else "PM"]
