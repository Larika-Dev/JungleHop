extends Control
## Conversation window: the NPC's line on top, the player's choices below
## (click, or press 1-9). Opened by Dialogue.open_conversation(npc, extra).
## Closes itself when the conversation ends (and calls UI.close_panel if UI exists).

var npc
var npc_id := ""
var _name_label: Label
var _line_label: RichTextLabel
var _options_box: VBoxContainer
var _buttons: Array[Button] = []


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Cinematic bottom scrim so the panel reads over any scene, then the panel itself.
	var scrim := TextureRect.new()
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(UiStyle.BG, 0.0), Color(UiStyle.BG, 0.0), Color(UiStyle.BG, 0.72)])
	g.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_to = Vector2(0, 1)
	scrim.texture = gt
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	add_child(scrim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_box(8))
	panel.anchor_left = 0.2
	panel.anchor_right = 0.8
	# Pinned to the bottom of the screen and growing upward, so every choice stays visible.
	panel.anchor_top = 0.97
	panel.anchor_bottom = 0.97
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	panel.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	margin.add_child(v)
	_name_label = Label.new()
	_name_label.theme_type_variation = "HeaderMedium"
	_name_label.add_theme_font_size_override("font_size", 40)
	_name_label.add_theme_color_override("font_color", UiStyle.ACCENT)
	v.add_child(_name_label)
	_line_label = RichTextLabel.new()
	_line_label.fit_content = true
	_line_label.bbcode_enabled = false
	_line_label.custom_minimum_size = Vector2(0, 40)
	_line_label.add_theme_font_size_override("normal_font_size", 23)
	_line_label.add_theme_font_override("normal_font", load(UiStyle.F_MEDIUM))
	v.add_child(_line_label)
	var gap := Control.new()
	gap.custom_minimum_size.y = 6
	v.add_child(gap)
	_options_box = VBoxContainer.new()
	_options_box.add_theme_constant_override("separation", 6)
	v.add_child(_options_box)


func begin(target, extra: Dictionary = {}) -> void:
	npc = target
	npc_id = Dialogue._npc_id(target)
	var display := npc_id
	if target is Object and "display_name" in target:
		display = str(target.display_name)
	_name_label.text = display
	Dialogue.conversation_updated.connect(_on_updated)
	Dialogue.start_conversation(target, extra)


func _on_updated(id: String, state: Dictionary) -> void:
	if id != npc_id:
		return
	var text: String = state.npc_line
	if state.get("npc_followup", "") != "":
		text += "\n" + state.npc_followup
	_line_label.text = "\"%s\"" % text if text != "..." else "..."
	for b in _buttons:
		b.queue_free()
	_buttons.clear()
	if state.ended:
		var close := Button.new()
		close.text = "Leave"
		if state.has("outing"):
			close.text = "Let's go" if state.outing.kind == "hangout" else "Let's go (date)"
			var o: Dictionary = state.outing
			close.pressed.connect(func(): _start_outing.call_deferred(o))
		close.theme_type_variation = "PrimaryButton"
		close.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		close.pressed.connect(_close)
		_options_box.add_child(close)
		_buttons.append(close)
		return
	var i := 1
	for o in state.options:
		var b := _choice(i, str(o.label))
		var oid: String = o.id
		b.pressed.connect(func(): Dialogue.choose(npc, oid))
		_options_box.add_child(b)
		_buttons.append(b)
		i += 1


## A reply row: number key cap on the left, the line after it.
func _choice(n: int, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.y = 46
	for st in ["normal", "hover", "pressed", "focus"]:
		var sb := UiStyle.box(UiStyle.SURFACE_2 if st == "normal" else UiStyle.SURFACE_3, UiStyle.RADIUS_SM, 10, UiStyle.LINE)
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
	k.position = Vector2(14, 10)
	k.size = Vector2(28, 26)
	k.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(k)
	return b


func _start_outing(o: Dictionary) -> void:
	var p := GameState.get_player()
	var near: Vector3 = p.global_position if p else Vector3.ZERO
	OutingDirector.begin(str(o.npc_id), str(o.kind), Dialogue.outing_venue(near))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var n: int = event.keycode - KEY_1
		if n >= 0 and n < _buttons.size():
			_buttons[n].pressed.emit()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE:
			_close()
			get_viewport().set_input_as_handled()


func _close() -> void:
	if Dialogue.conversation_updated.is_connected(_on_updated):
		Dialogue.conversation_updated.disconnect(_on_updated)
	Dialogue.end_conversation(npc)
	var ui := get_node_or_null("/root/UI")
	if ui and ui.has_method("close_panel"):
		ui.close_panel()
	queue_free()
