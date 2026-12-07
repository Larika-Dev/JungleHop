## Mission journal (J): Active (track, abandon, retry), Available (set waypoint / start),
## History (every mission passed, failed or dropped, with rewards). Also embeddable in the
## pause menu or phone through Missions.make_journal_control().
extends PanelContainer

var _tabs: TabContainer


func _ready() -> void:
	custom_minimum_size = Vector2(1100, 700)
	if get_parent() and get_parent().get_class() == "Control" and get_parent().name.begins_with("@"):
		pass
	UiStyle.anchor(self, Control.PRESET_CENTER, Vector2(-550, -350))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var title := Label.new()
	title.text = "Missions"
	title.theme_type_variation = "HeaderMedium"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := Button.new()
	close.text = "Close  Esc"
	close.theme_type_variation = "GhostButton"
	close.pressed.connect(func(): UI.close_panel(self))
	head.add_child(close)
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_tabs)
	_build()


func _build() -> void:
	for c in _tabs.get_children():
		c.queue_free()
	var m := get_node("/root/Missions")
	_tabs.add_child(_page("Active", _active_rows(m)))
	_tabs.add_child(_page("Available", _available_rows(m)))
	_tabs.add_child(_page("History", _history_rows(m)))


func _page(name: String, rows: Array) -> Control:
	var sc := ScrollContainer.new()
	sc.name = name
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 12)
	sc.add_child(v)
	if rows.is_empty():
		var l := Label.new()
		l.text = "Nothing here yet."
		l.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
		v.add_child(l)
	for r in rows:
		v.add_child(r)
	return sc


func _card(title: String, kind: String, body: String, buttons: Array) -> Control:
	var pc := PanelContainer.new()
	var mk: Script = load("res://missions/marker.gd")
	var kc: Color = mk.COLORS.get(kind, UiStyle.ACCENT)
	var sb := UiStyle.stripe_box(kc, UiStyle.SURFACE_2, 16)
	sb.set_corner_radius_all(UiStyle.RADIUS_SM + 2)
	pc.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	pc.add_child(h)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	var k := Label.new()
	k.text = _kind_name(kind)
	k.uppercase = true
	k.theme_type_variation = "HeaderSmall"
	k.add_theme_color_override("font_color", kc)
	v.add_child(k)
	var t := Label.new()
	t.text = title
	t.theme_type_variation = "Strong"
	t.add_theme_font_size_override("font_size", 20)
	v.add_child(t)
	var b := Label.new()
	b.text = body
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.theme_type_variation = "Muted"
	b.add_theme_font_size_override("font_size", 16)
	v.add_child(b)
	var bv := VBoxContainer.new()
	bv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(bv)
	for i in buttons.size():
		var bt: Array = buttons[i]
		var btn := Button.new()
		btn.text = bt[0]
		btn.custom_minimum_size.x = 150
		if i == 0:
			btn.theme_type_variation = "PrimaryButton"
		btn.pressed.connect(bt[1])
		bv.add_child(btn)
	return pc


static func _kind_name(k: String) -> String:
	return {"main": "Story", "side": "Side mission", "job": "Job", "request": "Favor", "delivery": "Courier gig",
		"encounter": "Encounter"}.get(k, k.capitalize())


func _active_rows(m: Node) -> Array:
	var rows: Array = []
	for s in m.active():
		var id := str(s.id)
		var body := str(s.objective)
		if not (s.get("clues", []) as Array).is_empty():
			body += "\n\nLeads:\n- " + "\n- ".join(s.clues)
		var btns := [["Track" if not s.tracked else "Tracked", func(): m.track(id); _build()],
			["Abandon", func(): m.abandon(id); _build()]]
		rows.append(_card(str(s.title), str(s.kind), body, btns))
	for id in m.failed_runs:
		var d: Dictionary = m.def_of(id)
		var fid := str(id)
		rows.append(_card(str(d.get("title", id)), str(d.get("kind", "side")), "Failed. Retry from the last checkpoint?",
			[["Retry", func(): m.retry(fid); UI.close_panel(self)], ["Give up", func(): m.give_up_retry(fid); _build()]]))
	return rows


func _available_rows(m: Node) -> Array:
	var rows: Array = []
	for s in m.available():
		var id := str(s.id)
		var d: Dictionary = m.def_of(id)
		var body := str(s.description)
		if str(s.giver) != "":
			body += "\nTalk to %s." % s.giver
		var rw: String = load("res://missions/ui/mission_hud.gd").reward_text(s.rewards)
		if rw != "":
			body += "\nReward: " + rw
		var btns: Array = []
		if s.location != Vector3.ZERO:
			btns.append(["Set waypoint", func(): m.track_offer(id); UI.close_panel(self)])
		if not d.has("giver"):
			btns.append(["Start", func():
				if m.accept(id):
					UI.close_panel(self)])
		rows.append(_card(str(s.title), str(s.kind), body, btns))
	return rows


func _history_rows(m: Node) -> Array:
	var rows: Array = []
	var hud: Script = load("res://missions/ui/mission_hud.gd")
	for h in m.history_list():
		var res := str(h.result)
		var body := "Day %d, %s  ·  %s" % [int(h.day), str(h.time), res.capitalize()]
		if res == "passed":
			var rt: String = hud.reward_text(h.get("rewards", {}))
			if rt != "":
				body += "  ·  " + rt
			if str(h.get("outcome", "")) != "":
				body += "\n" + str(h.outcome)
		elif str(h.get("reason", "")) != "":
			body += "  ·  " + str(h.reason)
		if int(h.get("attempts", 1)) > 1:
			body += "  ·  %d attempts" % int(h.attempts)
		rows.append(_card(str(h.title), str(h.kind), body, []))
	return rows


func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("journal") and is_visible_in_tree():
		UI.close_panel(self)
		get_viewport().set_input_as_handled()
