## Mission conversation panel: the speaker's line at the bottom of the screen, cinematic bars,
## and 2-4 numbered choices (keys 1-4 or click). Choices can branch, set mission vars, run
## effects, roll a skill check, cost or pay money, accept or decline the mission.
##
## Node: {speaker: actor key | "you", text: String | [String], options: [option]}
## Option: {text, next, set: {}, effects: [], accept, decline, end, fail: "reason",
##          check: {skill, dc}, next_success, next_fail, cost, pay, when: {var, eq | ne},
##          requires_cash, rel}
extends Control

signal done(result: Dictionary)

var nodes := {}
var names := {}
var run: RefCounted
var cur := ""
var result := {"accept": false, "decline": false, "vars": {}, "effects": [], "fail": false, "fail_reason": "", "path": []}
var _line_i := 0
var _lines: Array = []
var _name_l: Label
var _text_l: RichTextLabel
var _opts: VBoxContainer
var _hint: Label
var _rng := RandomNumberGenerator.new()
var _closing := false


func setup(p_nodes: Dictionary, start: String, p_names: Dictionary, p_run: RefCounted = null) -> void:
	nodes = p_nodes
	names = p_names
	run = p_run
	cur = start


func _ready() -> void:
	_rng.randomize()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	for top in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color(0, 0, 0, 0.85)
		bar.set_anchors_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
		bar.custom_minimum_size.y = 70
		if not top:
			bar.position.y = -70
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bar)
	var box := PanelContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	box.custom_minimum_size = Vector2(980, 0)
	box.position = Vector2(-490, -420)
	add_child(box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	box.add_child(v)
	_name_l = Label.new()
	_name_l.add_theme_color_override("font_color", Color("#F2C14E"))
	_name_l.add_theme_font_size_override("font_size", 26)
	v.add_child(_name_l)
	_text_l = RichTextLabel.new()
	_text_l.fit_content = true
	_text_l.bbcode_enabled = true
	_text_l.custom_minimum_size = Vector2(930, 60)
	_text_l.add_theme_font_size_override("normal_font_size", 24)
	v.add_child(_text_l)
	_opts = VBoxContainer.new()
	_opts.add_theme_constant_override("separation", 6)
	v.add_child(_opts)
	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 16)
	_hint.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	v.add_child(_hint)
	_show_node(cur)


func _show_node(id: String) -> void:
	if id == "" or not nodes.has(id):
		_finish()
		return
	cur = id
	(result.path as Array).append(id)
	var n: Dictionary = nodes[id]
	for e in n.get("effects", []):
		(result.effects as Array).append(e)
	if n.has("set"):
		for k in n.set:
			result.vars[k] = n.set[k]
	var t: Variant = n.get("text", "")
	_lines = t if t is Array else [t]
	_line_i = 0
	var sp := str(n.get("speaker", ""))
	_name_l.text = "You" if sp == "you" else str(names.get(sp, sp.capitalize()))
	_show_line()


func _show_line() -> void:
	_text_l.text = _fill(str(_lines[_line_i]))
	for c in _opts.get_children():
		c.queue_free()
	if _line_i < _lines.size() - 1:
		_add_btn(1, "Continue", func(): _line_i += 1; _show_line())
		_hint.text = "1 / Enter: continue"
		return
	var n: Dictionary = nodes[cur]
	var opts: Array = n.get("options", [])
	if opts.is_empty():
		_add_btn(1, "Okay.", func(): _show_node(str(n.get("next", ""))) if n.has("next") else _finish())
	var i := 1
	for o in opts:
		if not _visible(o):
			continue
		var label := _fill(str(o.get("text", "...")))
		var ok := true
		if o.has("check"):
			label += "  [%s]" % str(o.check.get("skill", "charm")).capitalize()
		if o.has("cost"):
			label += "  ($%d)" % int(o.cost)
			ok = _cash() >= float(o.cost)
		if o.has("requires_cash"):
			ok = ok and _cash() >= float(o.requires_cash)
		var opt: Dictionary = o
		var b := _add_btn(i, label, func(): _pick(opt))
		b.disabled = not ok
		i += 1
	_hint.text = "Number keys or click to answer"


func _add_btn(i: int, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = "%d.  %s" % [i, text]
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.pressed.connect(cb)
	_opts.add_child(b)
	if i == 1:
		b.grab_focus.call_deferred()
	return b


func _visible(o: Dictionary) -> bool:
	if not o.has("when"):
		return true
	var w: Dictionary = o.when
	var vname := str(w.get("var", ""))
	var val: Variant = result.vars.get(vname, run.vars.get(vname, null) if run else null)
	if w.has("eq"):
		return str(val) == str(w.eq)
	if w.has("ne"):
		return str(val) != str(w.ne)
	if w.has("has_item") and run:
		return run.items.has(str(w.has_item))
	return val != null


func _pick(o: Dictionary) -> void:
	if _closing:
		return
	if o.has("cost"):
		var life := get_node_or_null("/root/Life")
		if life and not life.money.spend(float(o.cost), "Paid in conversation"):
			return
	if o.has("pay"):
		var life := get_node_or_null("/root/Life")
		if life:
			life.money.add(float(o.pay), "Received")
	for k in o.get("set", {}):
		result.vars[k] = o.set[k]
	for e in o.get("effects", []):
		(result.effects as Array).append(e)
	if o.has("rel"):
		var sp := str(nodes[cur].get("speaker", ""))
		(result.effects as Array).append({"rel": [sp, float(o.rel)]})
	if o.get("accept", false):
		result.accept = true
	if o.get("decline", false):
		result.decline = true
	if o.has("fail"):
		result.fail = true
		result.fail_reason = _fill(str(o.fail))
	var nxt := str(o.get("next", ""))
	if o.has("check"):
		var passed := _roll(o.check)
		var skill := str(o.check.get("skill", "charm")).capitalize()
		UI.notify("%s check %s" % [skill, "passed" if passed else "failed"], 2.0)
		nxt = str(o.get("next_success" if passed else "next_fail", nxt))
		if passed and o.has("set_success"):
			for k in o.set_success:
				result.vars[k] = o.set_success[k]
	if o.get("end", false) or o.get("accept", false) or o.get("decline", false) or o.has("fail"):
		if nxt == "" or o.get("decline", false):
			_finish()
			return
	if nxt == "":
		_finish()
	else:
		_show_node(nxt)


## Skill check: 50% at a level equal to dc, 12% per level above or below, plus charisma for charm.
func _roll(c: Dictionary) -> bool:
	var life := get_node_or_null("/root/Life")
	var lvl := 0
	if life and life.get("skills"):
		lvl = int(life.skills.level(str(c.get("skill", "charm"))))
	var p := 0.5 + 0.12 * (lvl - int(c.get("dc", 2)))
	if str(c.get("skill", "")) == "charm" and life and life.get("standing"):
		p += (float(life.standing.get_score("charisma")) - 50.0) / 400.0
	if life and life.get("skills"):
		life.skills.add_xp(str(c.get("skill", "charm")), 5)
	return _rng.randf() < clampf(p, 0.08, 0.95)


func _cash() -> float:
	var life := get_node_or_null("/root/Life")
	return float(life.money.cash) if life and life.get("money") else 1e9


func _fill(t: String) -> String:
	if run:
		return run._fill(t)
	var s := t
	for k in names:
		s = s.replace("{%s}" % k, str(names[k]))
	return s


func _finish() -> void:
	if _closing:
		return
	_closing = true
	var ui := get_node_or_null("/root/UI")
	if ui and ui.is_panel_open():
		ui.close_panel(self)
	else:
		queue_free()
	done.emit(result)


func on_back() -> void:
	# Esc leaves the conversation; a briefing counts as "not now".
	result.decline = true
	_finish()


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		var k: int = e.keycode
		var idx := -1
		if k >= KEY_1 and k <= KEY_6:
			idx = k - KEY_1
		elif k == KEY_ENTER or k == KEY_KP_ENTER or k == KEY_SPACE:
			idx = 0
		if idx >= 0:
			var btns := _opts.get_children().filter(func(c): return c is Button and not c.is_queued_for_deletion())
			if idx < btns.size() and not btns[idx].disabled:
				btns[idx].pressed.emit()
				get_viewport().set_input_as_handled()
