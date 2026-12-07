class_name EconUI
extends RefCounted
## Small builders shared by the economy panels (same theme as the rest of the game: UI.theme).

const GREEN := UiStyle.GOOD
const RED := UiStyle.BAD
const MUTED := UiStyle.TEXT_DIM
const GOLD := UiStyle.GOLD


static func label(parent: Node, text: String, size: int = 0, color: Color = Color(0, 0, 0, 0)) -> Label:
	var l := Label.new()
	l.text = text
	if size > 0:
		l.add_theme_font_size_override("font_size", size)
	if color.a > 0.0:
		l.add_theme_color_override("font_color", color)
	# Wrapping labels inside containers report a tiny width and grow very tall, so only long
	# text wraps, at a fixed width that fits every economy panel.
	if text.length() > 60:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 560
	parent.add_child(l)
	return l


static func header(parent: Node, text: String) -> Label:
	var l := label(parent, text)
	l.theme_type_variation = "HeaderMedium"
	return l


static func button(parent: Node, text: String, cb: Callable, disabled_reason: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	if disabled_reason != "":
		b.disabled = true
		b.tooltip_text = disabled_reason
	parent.add_child(b)
	return b


static func hbox(parent: Node, sep: int = 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	parent.add_child(h)
	return h


static func vbox(parent: Node, sep: int = 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	parent.add_child(v)
	return v


static func scroll(parent: Node, min_h: float = 360.0) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, min_h)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	sc.add_child(v)
	return v


## "Label ........ value" row.
static func kv(parent: Node, key: String, value: String, value_color: Color = Color(0, 0, 0, 0)) -> Label:
	var h := hbox(parent)
	var k := label(h, key, 0, MUTED)
	k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	k.autowrap_mode = TextServer.AUTOWRAP_OFF
	var v := label(h, value, 0, value_color)
	v.autowrap_mode = TextServer.AUTOWRAP_OFF
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return v


static func card(parent: Node, tint: Color = Color(1, 1, 1, 0.05)) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.theme_type_variation = "Card"
	if tint != Color(1, 1, 1, 0.05):
		var sb := UiStyle.card_box()
		sb.bg_color = UiStyle.SURFACE_2.lerp(Color(tint, 1.0), clampf(tint.a * 2.0, 0.0, 0.6))
		pc.add_theme_stylebox_override("panel", sb)
	parent.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	pc.add_child(v)
	return v


static func clear(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()


## A horizontal bar for a share (0..1).
static func bar(parent: Node, frac: float, color: Color, width: float = 220.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(width, 10)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.draw.connect(func():
		var r := Rect2(Vector2.ZERO, c.size)
		var bg := UiStyle.box(Color(1, 1, 1, 0.08), 4, 0)
		c.draw_style_box(bg, r)
		var w := c.size.x * clampf(frac, 0.0, 1.0)
		if w >= 2.0:
			c.draw_style_box(UiStyle.box(color, 4, 0), Rect2(Vector2.ZERO, Vector2(w, c.size.y))))
	parent.add_child(c)
	return c


static func money(amount: float) -> String:
	var bank = Engine.get_main_loop().root.get_node_or_null("Bank")
	return bank.fmt(amount) if bank else "$%.2f" % amount


static func day_label(day: int) -> String:
	var names := ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
	return "Day %d (%s)" % [day, names[(day - 1) % 7]]


## A modal-ish panel shell: title, body VBox, Close button. Returns [panel, body].
static func shell(title: String, min_size: Vector2 = Vector2(760, 560)) -> Array:
	var pc := PanelContainer.new()
	pc.custom_minimum_size = min_size
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	pc.add_child(outer)
	var top := hbox(outer)
	var t := header(top, title)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := Button.new()
	close.text = "Close  Esc"
	close.theme_type_variation = "GhostButton"
	close.pressed.connect(func(): close_owner(pc))
	top.add_child(close)
	var body := VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	outer.add_child(body)
	return [pc, body]


## Close whichever open panel contains `c` (it may be embedded in the pause menu or the phone).
static func close_owner(c: Control) -> void:
	var n: Node = c
	while n.get_parent() != null and n.get_parent() != UI._panel_host:
		n = n.get_parent()
	if n.get_parent() == UI._panel_host:
		UI.close_panel(n as Control)
