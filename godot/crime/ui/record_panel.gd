## Your police record: active charges and warrants, unpaid tickets, convictions on file and the
## investigations you know about (public ones and any you've been questioned about).
extends PanelContainer


func _ready() -> void:
	custom_minimum_size = Vector2(900, 620)
	set_anchors_preset(Control.PRESET_CENTER)
	position = Vector2(-450, -310)
	var law := get_node("/root/Law")
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	var t := Label.new()
	t.text = "POLICE RECORD"
	t.theme_type_variation = "HeaderLarge"
	v.add_child(t)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sc)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(body)
	_section(body, "Status")
	var st: Array[String] = []
	st.append("Wanted: %s" % ("none" if law.wanted() == 0 else "%d star(s)" % law.wanted()))
	st.append("Warrant: %s" % ("none" if law.warrant.is_empty() else ", ".join(law.warrant.map(func(c): return str(law.Catalog.find(c).name)))))
	st.append("Unpaid tickets: $%d" % int(law.unpaid_fines))
	if float(law.bac) > 0.0:
		st.append("Blood alcohol: %.2f%s" % [law.bac, "  (over the limit)" if law.bac >= 0.08 else ""])
	_line(body, "\n".join(st))
	_section(body, "Convictions on file")
	if law.record.convictions.is_empty():
		_line(body, "Clean record.")
	for c in law.record.convictions:
		_line(body, "Day %d  ·  %s  ·  %s" % [int(c.get("day", 1)), str(c.get("name", "?")), str(c.get("class", "")).capitalize()])
	_section(body, "Investigations")
	var any := false
	for c in law.cases():
		if not (bool(c.get("public", false)) or bool(c.get("interviewed", false))):
			continue
		any = true
		var heat := "cold" if c.status == "cold" else ("closed" if c.status != "open" and c.status != "solved" else ("solved" if c.status == "solved" else ("hot" if float(c.suspicion) > 0.6 else ("warm" if float(c.suspicion) > 0.3 else "quiet"))))
		_line(body, "%s  ·  %s  ·  %s" % [str(c.title), str(c.detective), heat])
	if not any:
		_line(body, "Nothing you've heard about.")
	var close := Button.new()
	close.text = "Close (Esc)"
	close.pressed.connect(func(): UI.close_panel(self))
	v.add_child(close)


func _section(v: VBoxContainer, t: String) -> void:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", Color("#80B4D9"))
	v.add_child(l)


func _line(v: VBoxContainer, t: String) -> void:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 18)
	v.add_child(l)
