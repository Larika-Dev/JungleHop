## Traffic stop: the officer at your window. Pay the ticket now, sign for it (pay later, adds to
## unpaid fines), try to talk your way out (charm), offer a bribe, or floor it.
extends PanelContainer

var force: Node
var stop: Dictionary
var _done := false


func setup(p_force: Node, p_stop: Dictionary) -> void:
	force = p_force
	stop = p_stop


func _ready() -> void:
	custom_minimum_size = Vector2(720, 0)
	UiStyle.anchor(self, Control.PRESET_CENTER, Vector2(-360, -260))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#F3F0E8")
	sb.border_color = Color("#142B4E")
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(26)
	add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	var head := Label.new()
	head.text = "CATHEDRAL MOUNT POLICE DEPT.  ·  UNIFORM TRAFFIC CITATION"
	head.add_theme_color_override("font_color", Color("#142B4E"))
	head.add_theme_font_override("font", load(UiStyle.F_HEADING))
	head.add_theme_font_size_override("font_size", 22)
	v.add_child(head)
	var o: Node = stop.get("officer")
	var who := Label.new()
	who.text = "Issued by %s" % (str(o.display_name) if o and is_instance_valid(o) else "an officer")
	who.add_theme_color_override("font_color", Color("#18191A"))
	v.add_child(who)
	var law := get_node("/root/Law")
	var total := 0.0
	for vid in stop.get("violations", []):
		var c: Dictionary = law.Catalog.find(vid)
		total += float(c.get("fine", 0))
		var l := Label.new()
		l.text = "  •  %s   $%d" % [str(c.get("name", vid)), int(c.get("fine", 0))]
		l.add_theme_color_override("font_color", Color("#8E3B2E"))
		v.add_child(l)
	var line := Label.new()
	var tail := "  (DUI: you will be booked)" if "drunk_driving" in stop.get("violations", []) else ""
	line.text = "Total due: $%d%s" % [int(total), tail]
	line.add_theme_color_override("font_color", Color("#18191A"))
	line.add_theme_font_size_override("font_size", 24)
	v.add_child(line)
	var quote := Label.new()
	quote.text = "\"License and registration. Do you know why I pulled you over?\""
	quote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quote.add_theme_color_override("font_color", Color("#3A3C3E"))
	v.add_child(quote)
	_btn(v, "1. Pay $%d now" % int(total), func(): _pick("pay"))
	_btn(v, "2. Sign the ticket (pay later)", func(): _pick("sign"))
	_btn(v, "3. \"I'm so sorry, officer. It won't happen again.\" [Charm]", func(): _pick("talk"))
	_btn(v, "4. Slip a folded bill under your license [Bribe]", func(): _pick("bribe"))
	_btn(v, "5. Floor it", func(): _pick("flee"))


func _btn(v: VBoxContainer, t: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = t
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_stylebox_override("normal", UiStyle.box(Color("#142B4E"), UiStyle.RADIUS_SM, 10))
	b.add_theme_stylebox_override("hover", UiStyle.box(Color("#22477D"), UiStyle.RADIUS_SM, 10))
	b.pressed.connect(cb)
	v.add_child(b)


func _pick(choice: String) -> void:
	if _done:
		return
	_done = true
	var talked := false
	if choice == "talk":
		var life := get_node_or_null("/root/Life")
		var lvl: int = int(life.skills.level("charm")) if life and life.get("skills") else 0
		var p := 0.25 + 0.06 * lvl
		if "drunk_driving" in stop.get("violations", []):
			p = 0.0
		talked = randf() < p
		if not talked:
			UI.notify("\"Save it.\" The officer keeps writing.")
	UI.close_panel(self)
	force.resolve_stop(choice, talked)


func on_back() -> void:
	_pick("sign")


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode >= KEY_1 and e.keycode <= KEY_5:
		_pick(["pay", "sign", "talk", "bribe", "flee"][e.keycode - KEY_1])
		get_viewport().set_input_as_handled()
