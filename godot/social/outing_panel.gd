extends Control
## The date / hangout screen. The NPC stands in front of you, left of centre; their line and your
## choices sit in a column on the right (click or press 1-9), under a card that shows how it's
## going: the chemistry meter, the round and time, and what you know they love or can't stand.

var director: OutingDirector
var _name_label: Label
var _line_label: RichTextLabel
var _note_label: Label
var _options_box: VBoxContainer
var _buttons: Array[Button] = []
var _meter: ProgressBar
var _mood: Label
var _round: Label
var _known: Label
var _venue: Label


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var scrim := TextureRect.new()
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(UiStyle.BG, 0.0), Color(UiStyle.BG, 0.0), Color(UiStyle.BG, 0.6)])
	g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_to = Vector2(1, 0)
	scrim.texture = gt
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	add_child(scrim)

	# Right column, bottom-aligned: their line, what it did, your choices.
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_box(8))
	panel.anchor_left = 0.53
	panel.anchor_right = 0.975
	panel.anchor_top = 0.97
	panel.anchor_bottom = 0.97
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	panel.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	margin.add_child(v)
	_name_label = Label.new()
	_name_label.theme_type_variation = "HeaderMedium"
	_name_label.add_theme_font_size_override("font_size", 32)
	_name_label.add_theme_color_override("font_color", UiStyle.ACCENT)
	v.add_child(_name_label)
	_line_label = RichTextLabel.new()
	_line_label.fit_content = true
	_line_label.custom_minimum_size = Vector2(0, 36)
	_line_label.add_theme_font_size_override("normal_font_size", 21)
	_line_label.add_theme_font_override("normal_font", load(UiStyle.F_MEDIUM))
	v.add_child(_line_label)
	_note_label = Label.new()
	_note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note_label.add_theme_font_size_override("font_size", 18)
	v.add_child(_note_label)
	_options_box = VBoxContainer.new()
	_options_box.add_theme_constant_override("separation", 6)
	v.add_child(_options_box)

	# Top right: how it's going.
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiStyle.panel_box(8))
	card.anchor_left = 1.0
	card.anchor_right = 1.0
	card.offset_left = -400
	card.offset_right = -28
	card.offset_top = 28
	card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(card)
	var cm := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		cm.add_theme_constant_override("margin_" + side, 16)
	card.add_child(cm)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 6)
	cm.add_child(cv)
	_venue = Label.new()
	_venue.theme_type_variation = "HeaderSmall"
	_venue.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cv.add_child(_venue)
	_round = Label.new()
	_round.add_theme_font_size_override("font_size", 16)
	_round.add_theme_color_override("font_color", UiStyle.TEXT_DIM)
	cv.add_child(_round)
	_mood = Label.new()
	_mood.add_theme_font_size_override("font_size", 18)
	cv.add_child(_mood)
	_meter = ProgressBar.new()
	_meter.max_value = 100.0
	_meter.show_percentage = false
	_meter.custom_minimum_size = Vector2(340, 14)
	cv.add_child(_meter)
	_known = Label.new()
	_known.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_known.custom_minimum_size.x = 340
	_known.add_theme_font_size_override("font_size", 15)
	_known.add_theme_color_override("font_color", UiStyle.TEXT_DIM)
	cv.add_child(_known)


func _ready() -> void:
	var s := director.session
	_name_label.text = s.name
	var vname := str(s.venue.get("name", ""))
	_venue.text = ("Date at %s" if s.kind == "date" else "Hanging out at %s") % (vname if vname != "" else "town")
	var opener := ""
	if has_node("/root/Dialogue"):
		var ctx := "date_talk" if s.kind == "date" else "smalltalk"
		opener = str(Dialogue.get_line(s.npc_id, ctx))
	if opener == "" or opener == "...":
		opener = "Hey! You made it." if s.kind == "hangout" else "Hi. You look nice."
	_show_line(opener, "%s shows up right on time." % s.name, 0.0)
	_refresh()


func _show_line(text: String, note: String, delta: float) -> void:
	_line_label.text = "\"%s\"" % text if text != "" else ""
	_note_label.text = note
	var col := UiStyle.TEXT_DIM
	if delta >= 3.0:
		col = UiStyle.GOOD
	elif delta <= -3.0:
		col = UiStyle.BAD
	_note_label.add_theme_color_override("font_color", col)


func _refresh() -> void:
	var s := director.session
	_meter.value = s.chemistry
	var fill := UiStyle.GOOD if s.chemistry >= 62.0 else (UiStyle.GOLD if s.chemistry >= 40.0 else UiStyle.BAD)
	_meter.add_theme_stylebox_override("fill", UiStyle.box(fill, 4, 0))
	_mood.text = s.mood_label()
	_mood.add_theme_color_override("font_color", fill)
	var when := ""
	if has_node("/root/GameClock"):
		when = "  ·  " + UiKit.clock(float(GameClock.total_minutes))
	_round.text = ("Saying goodbye" if s.is_over() else "Round %d of %d" % [s.round_i + 1, s.max_rounds]) + when
	var likes: Array = []
	var nope: Array = []
	var tp := OutingSession.topics()
	for t in s.known:
		var lbl := str(tp.get(t, {}).get("label", t)).to_lower()
		if int(s.known[t]) > 0:
			likes.append(lbl)
		else:
			nope.append(lbl)
	var k := "Loves: " + (", ".join(likes) if not likes.is_empty() else "?")
	k += "\nCan't stand: " + (", ".join(nope) if not nope.is_empty() else "?")
	_known.text = k
	for b in _buttons:
		b.queue_free()
	_buttons.clear()
	if s.finished:
		var close := Button.new()
		close.text = "Done"
		close.theme_type_variation = "PrimaryButton"
		close.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		close.pressed.connect(func(): director.close())
		_options_box.add_child(close)
		_buttons.append(close)
		return
	var i := 1
	for o in s.options:
		var b := _choice(i, str(o.label))
		b.disabled = bool(o.get("disabled", false))
		var oid: String = o.id
		b.pressed.connect(func(): _pick(oid))
		_options_box.add_child(b)
		_buttons.append(b)
		i += 1


func _pick(oid: String) -> void:
	var r := director.play(oid)
	if r.is_empty():
		return
	if r.get("end", false):
		var bits: Array = [str(r.get("note", ""))]
		var ch := "Friendship %+d" % int(round(float(r.friendship)))
		if director.session.kind == "date":
			ch += "  ·  Romance %+d" % int(round(float(r.romance)))
		if float(r.get("spent", 0.0)) > 0.0:
			ch += "  ·  Spent %s" % UiKit.money(float(r.spent))
		bits.append(ch)
		_show_line(str(r.text), "\n".join(bits), float(r.friendship))
	else:
		_show_line(str(r.get("text", "")), str(r.get("note", "")), float(r.get("delta", 0.0)))
	_refresh()


## A choice row: number key cap on the left, the line after it.
func _choice(n: int, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.y = 44
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		var sb := UiStyle.box(UiStyle.SURFACE_2 if st in ["normal", "disabled"] else UiStyle.SURFACE_3, UiStyle.RADIUS_SM, 10, UiStyle.LINE)
		sb.content_margin_left = 58
		if st == "hover" or st == "focus":
			sb.border_color = Color(UiStyle.ACCENT, 0.7)
		b.add_theme_stylebox_override(st, sb)
	var k := Label.new()
	k.text = str(n)
	k.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	k.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	k.add_theme_font_override("font", load(UiStyle.F_BOLD))
	k.add_theme_font_size_override("font_size", 15)
	k.add_theme_color_override("font_color", UiStyle.BG)
	k.add_theme_stylebox_override("normal", UiStyle.box(UiStyle.ACCENT, 5, 0))
	k.position = Vector2(14, 9)
	k.size = Vector2(28, 26)
	k.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(k)
	return b


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var n: int = event.keycode - KEY_1
		if n >= 0 and n < _buttons.size() and not _buttons[n].disabled:
			_buttons[n].pressed.emit()
			get_viewport().set_input_as_handled()


func on_back() -> void:
	pass   # no walking out mid-date with Esc; pick "Wrap it up"
