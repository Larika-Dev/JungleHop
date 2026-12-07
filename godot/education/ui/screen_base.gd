extends Control
## Shared look and plumbing for the education screens (built in code, no
## theme resources). Colors come from the project palette keys.

const CATALOG := preload("res://education/catalog.gd")

const PALETTE := {
	"ONSU_NAVY": Color("#142B4E"), "HEAVEN_BLUE": Color("#80B4D9"), "ONSU_WHITE": Color("#FFFFFF"),
	"TRIM_WHITE": Color("#F3F0E8"), "PLASTER_IVORY": Color("#F2EDE1"), "WALNUT_DARK": Color("#4F3524"),
	"WILLOW_OAK_LEAF": Color("#6B7A35"), "COPPER_PATINA": Color("#5E9C8C"), "PAINT_HOSPITAL_ACCENT": Color("#9CC7C2"),
	"BRASS": Color("#B08D57"), "BRICK_CAMPUS_A": Color("#8E3B2E"), "BIKE_LANE_GREEN": Color("#4F9A5A"),
	"CURB_PAINT_RED": Color("#A8322A"), "MARKING_YELLOW": Color("#E8B923"), "SHUTTER_BLACK": Color("#1E1F1F"),
}

var edu: Node
var opts: Dictionary = {}
var title_label: Label
var sub_label: Label
var body: VBoxContainer
var footer: HBoxContainer
var accent: Color = PALETTE.HEAVEN_BLUE

func setup(p_opts: Dictionary) -> void:
	opts = p_opts
	edu = opts.get("education", null)
	if edu == null and is_inside_tree():
		edu = get_tree().root.get_node_or_null("Education")
	_start()

func _start() -> void:
	pass

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(UiStyle.BG, 0.82)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 48)
	add_child(margin)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_box(28))
	margin.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.add_child(col)
	var kick := UiStyle.section("Old North State University")
	col.add_child(kick)
	title_label = Label.new()
	title_label.theme_type_variation = "HeaderMedium"
	col.add_child(title_label)
	sub_label = Label.new()
	sub_label.theme_type_variation = "Muted"
	sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(sub_label)
	col.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	scroll.add_child(body)
	footer = HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	col.add_child(footer)

func clear_body() -> void:
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()
	for c in footer.get_children():
		footer.remove_child(c)
		c.queue_free()

func add_text(text: String, size: int = 18, color: Color = UiStyle.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	body.add_child(l)
	return l

func make_button(text: String, cb: Callable, enabled: bool = true, tint: Color = Color(0, 0, 0, 0)) -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = not enabled
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 44)
	b.add_theme_font_size_override("font_size", 17)
	var sb := UiStyle.stripe_box(accent, tint if tint.a > 0.0 else UiStyle.SURFACE_2, 12)
	sb.set_corner_radius_all(UiStyle.RADIUS_SM)
	b.add_theme_stylebox_override("normal", sb)
	var hover: StyleBoxFlat = sb.duplicate()
	hover.bg_color = UiStyle.SURFACE_3
	b.add_theme_stylebox_override("hover", hover)
	var dis: StyleBoxFlat = sb.duplicate()
	dis.bg_color = Color(UiStyle.SURFACE_2, 0.5)
	dis.border_color = Color(accent, 0.35)
	b.add_theme_stylebox_override("disabled", dis)
	b.pressed.connect(cb)
	return b

func add_button(text: String, cb: Callable, enabled: bool = true, tint: Color = Color(0, 0, 0, 0)) -> Button:
	var b := make_button(text, cb, enabled, tint)
	body.add_child(b)
	return b

func add_footer(text: String, cb: Callable) -> Button:
	var b := make_button(text, cb)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(160, 44)
	b.theme_type_variation = "PrimaryButton" if footer.get_child_count() == 0 else "Button"
	for st in ["normal", "hover", "focus", "disabled"]:
		b.remove_theme_stylebox_override(st)
	footer.add_child(b)
	return b

func subject_accent(subject: String) -> Color:
	var key: String = CATALOG.SUBJECTS.get(subject, {}).get("color", "HEAVEN_BLUE")
	return PALETTE.get(key, PALETTE.HEAVEN_BLUE)

func close() -> void:
	if edu and edu.has_method("close_screen"):
		edu.close_screen(self)
	else:
		queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
