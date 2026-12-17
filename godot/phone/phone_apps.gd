class_name PhoneApps
extends RefCounted
## Every phone app screen. PhoneApps.build(ui, app, arg) fills ui.screen.
## Apps read sibling systems when present (JobSystem, Bank, Property, Vehicles, Missions)
## and say so plainly when they're not available yet.

const APPS := [
	["messages", "Messages", "#4F9A5A", "✉"], ["phone", "Phone", "#2E8B57", "☎"], ["map", "Maps", "#4C7A8C", "⌖"],
	["jobs", "Jobs", "#E0B341", "$"], ["bank", "Bluebird Bank", "#142B4E", "B"], ["calendar", "Calendar", "#A8322A", "▦"],
	["missions", "Missions", "#6B1F1A", "!"], ["social", "Hilltop", "#B8577A", "#"], ["shop", "Mount Market", "#C7522A", "⌂"],
	["vehicles", "Garage", "#5F646A", "◉"], ["home_app", "Home", "#7E9C5B", "⌂"], ["settings", "Settings", "#3A3C3E", "⚙"],
]
const NAMES := {"thread": "Messages", "call": "Call", "contact": "Contact", "new_message": "New message", "plan": "Make plans",
	"notifications": "Notifications", "police": "Police", "school": "School", "calendar_add": "New reminder"}


static func app_name(app: String) -> String:
	for a in APPS:
		if a[0] == app:
			return a[1]
	return NAMES.get(app, app.capitalize())


static func app_color(app: String) -> Color:
	for a in APPS:
		if a[0] == app:
			return Color(a[2])
	return {"police": Color("#4FC3FF"), "school": Color("#80B4D9"), "messages": Color("#4F9A5A")}.get(app, Color("#80B4D9"))


static func build(ui, app: String, arg) -> void:
	match app:
		"home": _home(ui)
		"messages": _messages(ui)
		"thread": _thread(ui, str(arg))
		"new_message": _new_message(ui)
		"phone": _phone(ui)
		"contact": _contact(ui, str(arg))
		"call": _call(ui)
		"plan": _plan(ui, arg)
		"map": _map(ui)
		"jobs": _jobs(ui)
		"bank": _bank(ui)
		"calendar": _calendar(ui)
		"calendar_add": _calendar_add(ui)
		"missions": _missions(ui)
		"social": _social(ui)
		"shop": _shop(ui)
		"vehicles": _vehicles(ui)
		"home_app": _home_app(ui)
		"settings": _settings(ui)
		"notifications": _notifications(ui)
		_: ui.screen.add_child(UiKit.label("Nothing here.", 0, UiKit.MUTED))


static func _s(ui) -> VBoxContainer:
	return ui.screen


static func _empty(ui, text: String) -> void:
	_s(ui).add_child(UiKit.label(text, 17, UiKit.MUTED))


static func _row_button(text: String, sub: String, cb: Callable, badge: int = 0) -> Control:
	var b := Button.new()
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = text + ("   (%d)" % badge if badge > 0 else "") + ("\n" + sub if sub != "" else "")
	b.pressed.connect(cb)
	b.clip_text = true
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_constant_override("line_spacing", 4)
	return b


# ------------------------------------------------------------------------ home
static func _home(ui) -> void:
	var s := _s(ui)
	var clock := UiKit.header(Phone.time_text(GameClock.total_minutes), "HeaderLarge")
	clock.add_theme_font_size_override("font_size", 84)
	clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.add_child(clock)
	var date := UiKit.label(GameClock.date_string(), 17, UiKit.MUTED)
	date.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.add_child(date)
	if Phone.is_dead():
		s.add_child(UiKit.label("Battery empty. Charge at home.", 20, UiKit.RED))
		return
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	s.add_child(grid)
	for a in APPS:
		var id: String = a[0]
		if id == "vehicles" and not ui.has_node("/root/Vehicles"):
			continue
		var cell := UiKit.vbox(2)
		var b := Button.new()
		b.custom_minimum_size = Vector2(76, 76)
		b.text = str(a[3])
		b.add_theme_font_size_override("font_size", 30)
		b.add_theme_color_override("font_color", Color.WHITE)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(a[2])
		sb.set_corner_radius_all(22)
		sb.anti_aliasing = true
		sb.border_color = Color(1, 1, 1, 0.18)
		sb.border_width_top = 1
		var hov := sb.duplicate()
		hov.bg_color = Color(a[2]).lightened(0.2)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", hov)
		b.add_theme_stylebox_override("pressed", hov)
		b.add_theme_stylebox_override("focus", hov)
		b.pressed.connect(func(): ui.show_app(id))
		cell.add_child(b)
		var badge := Phone.unread_messages() if id == "messages" else Phone.unread_count(id)
		if badge > 0:
			var bd := Label.new()
			bd.text = str(badge) if badge < 100 else "99+"
			bd.add_theme_font_size_override("font_size", 13)
			bd.add_theme_color_override("font_color", Color.WHITE)
			bd.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			bd.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			var bsb := StyleBoxFlat.new()
			bsb.bg_color = UiStyle.BAD
			bsb.set_corner_radius_all(11)
			bsb.content_margin_left = 6
			bsb.content_margin_right = 6
			bd.add_theme_stylebox_override("normal", bsb)
			bd.custom_minimum_size = Vector2(22, 22)
			UiStyle.anchor(bd, Control.PRESET_TOP_RIGHT, Vector2(-20, -8))
			b.add_child(bd)
		var l := UiKit.label(str(a[1]), 13, Color(1, 1, 1, 0.85))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 82
		cell.add_child(l)
		grid.add_child(cell)
	var up := Phone.upcoming_plans()
	if not up.is_empty():
		var p: Dictionary = up[0]
		s.add_child(UiKit.card(UiKit.label("Next: %s with %s at %s, %s" % ["Date" if p.kind == "date" else "Hang out", p.name, p.place, UiKit.when(float(p.start))], 16, UiKit.GOLD)))
	var edu: Node = ui.get_node_or_null("/root/Education")
	if edu and edu.has_method("next_class"):
		var nc: Dictionary = edu.next_class()
		if not nc.is_empty():
			s.add_child(UiKit.card(UiKit.label("Class: %s %s, %s" % [nc.course_id, nc.when, nc.place], 16, UiKit.MUTED)))
	var h := UiKit.hbox()
	h.add_child(UiKit.header("Notifications"))
	h.add_child(UiKit.spacer())
	h.add_child(UiKit.button("All", func(): ui.show_app("notifications")))
	s.add_child(h)
	var shown := 0
	for n in Phone.notifications:
		if shown >= 5:
			break
		shown += 1
		var c := UiKit.vbox(0)
		c.add_child(UiKit.label("%s · %s · %s" % [app_name(str(n.app)), str(n.title), UiKit.clock(float(n.t))], 14, app_color(str(n.app)).lightened(0.35)))
		if str(n.body) != "":
			c.add_child(UiKit.label(str(n.body), 16))
		s.add_child(UiKit.card(c))
	if shown == 0:
		_empty(ui, "You're all caught up.")


static func _notifications(ui) -> void:
	var s := _s(ui)
	s.add_child(UiKit.button("Mark all read", func(): Phone.mark_read(""); ui.refresh()))
	for n in Phone.notifications:
		var c := UiKit.vbox(0)
		c.add_child(UiKit.label("%s%s · %s · %s" % ["● " if not n.read else "", app_name(str(n.app)), str(n.title), UiKit.when(float(n.t))], 14, app_color(str(n.app)).lightened(0.35)))
		if str(n.body) != "":
			c.add_child(UiKit.label(str(n.body), 16))
		s.add_child(UiKit.card(c))
	if Phone.notifications.is_empty():
		_empty(ui, "No notifications.")


# ------------------------------------------------------------------------ messages
static func _messages(ui) -> void:
	var s := _s(ui)
	s.add_child(UiKit.button("✎ New message", func(): ui.show_app("new_message")))
	for th in Phone.threads_sorted():
		var last: Dictionary = th.messages.back() if not th.messages.is_empty() else {}
		var preview := ("You: " if last.get("from", "") == "me" else "") + str(last.get("text", ""))
		var id := str(th.id)
		s.add_child(_row_button(str(th.name), preview.left(44) + ("…" if preview.length() > 44 else ""), func(): ui.show_app("thread", id), int(th.unread)))
	if Phone.threads.is_empty():
		_empty(ui, "No messages yet. Ask people for their number when you talk to them.")


static func _new_message(ui) -> void:
	var s := _s(ui)
	var any := false
	for c in Phone.contacts():
		var id := str(c.id)
		any = true
		s.add_child(_row_button(str(c.name), str(c.tier).replace("_", " "), func(): ui.show_app("thread", id)))
	if not any:
		_empty(ui, "No contacts.")


static func _thread(ui, id: String) -> void:
	var s := _s(ui)
	var th := Phone.thread(id)
	th.unread = 0
	ui._title.text = str(th.name)
	if th.kind == "npc":
		var life: Node = ui.get_node_or_null("/root/Life")
		if life:
			s.add_child(UiKit.label("%s  ·  friendship %d%s" % [str(life.relationships.tier(id)).replace("_", " ").capitalize(),
				int(life.relationships.friendship(id)), ("  ·  " + str(life.relationships.romance_tier(id))) if str(life.relationships.romance_tier(id)) != "none" else ""], 14, UiKit.MUTED))
		var top := UiKit.hbox(4)
		top.add_child(UiKit.button("☎ Call", func(): Phone.start_call(id); ui.show_app("call")))
		var p := Phone._plan_with(id)
		if not p.is_empty():
			top.add_child(UiKit.label("Plans: %s %s" % [p.place, UiKit.when(float(p.start))], 14, UiKit.GOLD))
		s.add_child(top)
	elif id == "mom":
		s.add_child(UiKit.button("☎ Call Mom", func(): Phone.start_call("mom"); ui.show_app("call")))
	var msgs: Array = th.messages
	for i in msgs.size():
		var m: Dictionary = msgs[i]
		var mine: bool = m.get("from", "") == "me"
		var row := UiKit.hbox()
		if mine:
			row.add_child(UiKit.spacer())
		var bubble := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("#2F6FB0") if mine else Color(1, 1, 1, 0.12)
		sb.set_corner_radius_all(14)
		sb.set_content_margin_all(10)
		bubble.add_theme_stylebox_override("panel", sb)
		var bl := UiKit.label(str(m.text), 17)
		bl.custom_minimum_size.x = 220
		bubble.add_child(bl)
		bubble.custom_minimum_size.x = 0
		row.add_child(bubble)
		if not mine:
			row.add_child(UiKit.spacer())
		s.add_child(row)
		var ts := UiKit.label(UiKit.when(float(m.t)), 12, UiKit.MUTED)
		ts.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if mine else HORIZONTAL_ALIGNMENT_LEFT
		s.add_child(ts)
		if not mine and m.has("choices") and not m.get("answered", true):
			for ci in m.choices.size():
				var c: Dictionary = m.choices[ci]
				var mi := i
				var cidx: int = ci
				var b := UiKit.button("↳ " + str(c.label), func(): Phone.answer(id, mi, cidx); ui.refresh())
				b.alignment = HORIZONTAL_ALIGNMENT_LEFT
				s.add_child(b)
	if th.kind == "npc" and not Phone.is_dead():
		s.add_child(HSeparator.new())
		s.add_child(UiKit.label("Send:", 15, UiKit.MUTED))
		for o in Phone.opener_options(id):
			var oid := str(o.id)
			var b := UiKit.button(str(o.label), func():
				if oid in ["hangout", "date"]:
					ui.show_app("plan", {"npc": id, "kind": oid, "via": "text"})
				else:
					Phone.text_npc(id, oid)
					ui.refresh(), not o.ok, str(o.reason))
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			s.add_child(b)


## Pick a place and a time for a hangout or date (by text or during a call).
static func _plan(ui, arg) -> void:
	var s := _s(ui)
	var a: Dictionary = arg if arg is Dictionary else {}
	var nid := str(a.get("npc", ""))
	ui._title.text = "%s with %s" % ["Date" if a.get("kind", "") == "date" else "Hang out", Phone.first_name(nid)]
	if not a.has("place"):
		s.add_child(UiKit.label("Where?", 18))
		for p in Phone.meet_places():
			var place: Dictionary = p
			s.add_child(_row_button(str(p.name), "%s · %d m away" % [str(p.type).capitalize(), int(p.d)], func():
				var b: Dictionary = a.duplicate()
				b["place"] = place
				ui.show_app("plan", b)))
		return
	s.add_child(UiKit.label("%s. When?" % a.place.name, 18))
	for t in Phone.meet_times():
		var tm: float = float(t.t)
		s.add_child(_row_button(str(t.label), UiKit.when(tm), func():
			if str(a.get("via", "")) == "call":
				var r: Dictionary = Phone.call_topic("call_" + str(a.kind), a.place, tm)
				ui.set_meta("call_line", str(r.text))
				ui.show_app("call", null, false)
			else:
				Phone.text_npc(nid, str(a.kind), a.place, tm)
				ui.show_app("thread", nid, false)))


# ------------------------------------------------------------------------ phone / calls
static func _phone(ui) -> void:
	var s := _s(ui)
	s.add_child(UiKit.header("Contacts"))
	for c in Phone.contacts():
		var id := str(c.id)
		var r := UiKit.hbox(4)
		var l := UiKit.label("%s\n%s" % [c.name, str(c.tier).replace("_", " ")], 17)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(l)
		r.add_child(UiKit.button("☎", func(): Phone.start_call(id); ui.show_app("call")))
		r.add_child(UiKit.button("✉", func(): ui.show_app("thread", id)))
		s.add_child(UiKit.card(r))
	s.add_child(UiKit.header("Recent"))
	for c in Phone.call_log.slice(0, 12):
		var col := UiKit.RED if str(c.dir) in ["missed", "no answer"] else UiKit.MUTED
		s.add_child(UiKit.label("%s  ·  %s  ·  %s%s" % [c.name, str(c.dir), UiKit.when(float(c.t)), ("  ·  %d min" % int(c.minutes)) if int(c.minutes) > 0 else ""], 15, col))
	if Phone.call_log.is_empty():
		_empty(ui, "No calls yet.")


static func _contact(ui, id: String) -> void:
	_thread(ui, id)


static func _call(ui) -> void:
	var s := _s(ui)
	var c: Dictionary = Phone.current_call
	if c.is_empty():
		_empty(ui, "Call ended.")
		s.add_child(UiKit.button("Back to contacts", func(): ui.show_app("phone", null, false)))
		return
	var name := UiKit.header(str(c.name), "HeaderMedium")
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.add_child(name)
	match str(c.state):
		"ringing":
			s.add_child(UiKit.label("Calling…", 20, UiKit.MUTED))
			s.add_child(UiKit.button("Hang up", func(): Phone.current_call = {}; ui.show_app("phone", null, false)))
			var t: SceneTreeTimer = ui.get_tree().create_timer(2.2, true)
			t.timeout.connect(func():
				if is_instance_valid(ui) and Phone.current_call.get("state", "") == "ringing":
					Phone.resolve_call()
					ui.refresh())
		"no_answer":
			s.add_child(UiKit.label("No answer. They might call you back.", 18, UiKit.MUTED))
			var id := str(c.id)
			s.add_child(UiKit.button("Send a text instead", func(): Phone.current_call = {}; ui.show_app("thread", id, false)))
			s.add_child(UiKit.button("Close", func(): Phone.current_call = {}; ui.show_app("phone", null, false)))
		"connected", "incoming":
			if str(c.state) == "incoming":
				Phone.current_call.state = "connected"
			s.add_child(UiKit.label("Connected  ·  %d min" % int(c.get("minutes", 0)), 16, UiKit.GREEN))
			var line := str(ui.get_meta("call_line", ""))
			if line != "":
				s.add_child(UiKit.card(UiKit.label(line, 18)))
				ui.set_meta("call_line", "")
			for tp in Phone.call_topics():
				var tid := str(tp.id)
				var b := UiKit.button(str(tp.label), func():
					if tid in ["call_hangout", "call_date"]:
						ui.show_app("plan", {"npc": str(c.id), "kind": tid.substr(5), "via": "call"})
						return
					var r: Dictionary = Phone.call_topic(tid)
					if r.get("ended", false):
						ui.show_app("phone", null, false)
					else:
						ui.set_meta("call_line", str(r.text))
						ui.refresh(), not tp.ok, str(tp.reason))
				b.alignment = HORIZONTAL_ALIGNMENT_LEFT
				s.add_child(b)
		_:
			_empty(ui, "Call ended.")


# ------------------------------------------------------------------------ map
static func _map(ui) -> void:
	var s := _s(ui)
	s.add_child(UiKit.button("Open the city map", func(): Phone.close(); UI.open_map.call_deferred()))
	if Phone.has_waypoint():
		s.add_child(UiKit.card(UiKit.label("GPS: %s" % Phone.waypoint_label, 17, UiKit.GOLD)))
		s.add_child(UiKit.button("Clear GPS", func(): Phone.clear_waypoint(); ui.refresh()))
	s.add_child(UiKit.header("Set GPS to"))
	var dests: Array = []
	var home: Node = ui.get_node_or_null("/root/Home")
	if home and str(home.room_id) != "":
		dests.append(["Home", home.home_position()])
	var js: Node = ui.get_node_or_null("/root/JobSystem")
	if js and "employment" in js:
		for jid in js.employment:
			var b := str(js.get_job(jid).get("building", ""))
			if b != "":
				dests.append(["Work: " + str(js.place_name(jid)), Phone._door(b)])
	for p in Phone.upcoming_plans():
		dests.append(["%s with %s" % [p.place, p.name], Phone._plan_pos(p)])
	var ms: Node = ui.get_node_or_null("/root/Missions")
	if ms and ms.has_method("active"):
		for m in ms.active():
			if m.get("location") is Vector3:
				dests.append(["Mission: " + str(m.get("title", "")), m.location])
	var pl := GameState.get_player()
	var near: Vector3 = pl.global_position if pl else Vector3.ZERO
	for kind in [["bank", "Bank"], ["grocery", "Grocery store"], ["clothing", "Clothing store"], ["cafe", "Cafe"], ["bar", "Bar"], ["cinema", "Cinema"]]:
		var best := ""
		var bd := INF
		for b in CityData.buildings:
			var biz: Variant = b.get("business")
			if not (biz is Dictionary):
				continue
			var t := str(biz.get("type", ""))
			var ok: bool = t == kind[0]
			if kind[0] == "grocery":
				ok = t == "retail" and str(biz.get("name", "")).contains("Mercantile")
			if not ok:
				continue
			var d := Phone._door(str(b.id)).distance_to(near)
			if d < bd:
				bd = d
				best = str(b.id)
		if best != "":
			dests.append(["Nearest %s: %s (%d m)" % [str(kind[1]).to_lower(), str(CityData.building(best).business.name), int(bd)], Phone._door(best)])
	for d in dests:
		var label: String = d[0]
		var pos: Vector3 = d[1]
		s.add_child(_row_button(label, "", func(): Phone.set_waypoint(pos, label.split(" (")[0]); UI.notify("GPS set: " + label); ui.refresh()))


# ------------------------------------------------------------------------ jobs
static func _jobs(ui) -> void:
	var s := _s(ui)
	var js: Node = ui.get_node_or_null("/root/JobSystem")
	if js == null:
		_empty(ui, "Job listings aren't available.")
		return
	if "employment" in js and not js.employment.is_empty():
		s.add_child(UiKit.header("Your jobs"))
		for jid in js.employment:
			var line := "%s at %s · %s/h" % [str(js.title_of(jid)), str(js.place_name(jid)), UiKit.money(float(js.wage_of(jid)))]
			if js.has_method("next_shift_text"):
				line += "\nNext: " + str(js.next_shift_text(jid))
			s.add_child(UiKit.card(UiKit.label(line, 16)))
	if js.has_method("applications"):
		var apps: Array = js.applications()
		if not apps.is_empty():
			s.add_child(UiKit.header("Applications"))
			for a in apps:
				var st := str(a.get("status", ""))
				var txt := "%s · %s" % [str(js.title_of(str(a.job_id))) if js.has_method("title_of") else str(a.job_id), st]
				if st == "interview":
					txt += " · " + UiKit.when(float(a.get("interview_min", 0)))
				var row := UiKit.hbox(4)
				var l := UiKit.label(txt, 16, UiKit.GOLD if st in ["interview", "offered"] else Color(1, 1, 1, 0.9))
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				row.add_child(l)
				if st == "offered" and js.has_method("accept_offer"):
					var aid = a.get("app_id", "")
					row.add_child(UiKit.button("Accept", func(): js.accept_offer(aid); ui.refresh()))
				s.add_child(UiKit.card(row))
	if js.has_method("paystubs"):
		var stubs: Array = js.paystubs()
		if not stubs.is_empty():
			s.add_child(UiKit.header("Paystubs"))
			for st in stubs.slice(maxi(stubs.size() - 5, 0)):
				s.add_child(UiKit.label("%s · %s" % [str(st.get("company", st.get("job_id", ""))), UiKit.money(float(st.get("net", st.get("amount", 0))))], 15, UiKit.MUTED))
	s.add_child(UiKit.header("Openings"))
	var rows: Array = []
	if js.has_method("listings"):
		for l in js.listings():
			rows.append({"job_id": str(l.job_id), "title": str(l.get("title", "")), "place": str(l.get("place", l.get("company", ""))),
				"pay": str(l.get("salary", "")) if str(l.get("pay_type", "")) == "salary" else UiKit.money(float(l.get("wage", 0))) + "/h",
				"open": bool(l.get("open", true)), "reason": str(l.get("reason", ""))})
	else:
		for b in js.employer_buildings():
			for jid in js.jobs_at_building(b):
				if js.is_employed(jid):
					continue
				var why: String = js.can_apply(jid)
				rows.append({"job_id": str(jid), "title": str(js.title_of(jid)), "place": str(js.place_name(jid)),
					"pay": UiKit.money(float(js.wage_of(jid))) + "/h", "open": why == "", "reason": why})
	rows.sort_custom(func(a, b): return int(a.open) > int(b.open))
	for r in rows.slice(0, 40):
		var jid: String = r.job_id
		var row := UiKit.vbox(2)
		row.add_child(UiKit.label("%s · %s" % [r.title, r.pay], 17))
		row.add_child(UiKit.label(r.place + ("" if r.open else "  ·  " + r.reason), 14, UiKit.MUTED if r.open else UiKit.RED))
		var hb := UiKit.hbox(4)
		hb.add_child(UiKit.button("Apply", func():
			var res: Variant = js.submit_application(jid) if js.has_method("submit_application") else js.apply(jid)
			var ok: bool = res is Dictionary and res.get("ok", false)
			UI.notify("Application sent." if ok and js.has_method("submit_application") else ("Hired!" if ok else str(res.get("reason", "Couldn't apply")) if res is Dictionary else "Couldn't apply"))
			ui.refresh(), not r.open, r.reason))
		var b := str(js.get_job(jid).get("building", "")) if js.has_method("get_job") else ""
		if b != "":
			hb.add_child(UiKit.button("GPS", func(): Phone.set_waypoint(Phone._door(b), str(r.place)); UI.notify("GPS set: " + str(r.place))))
		row.add_child(hb)
		s.add_child(UiKit.card(row))


# ------------------------------------------------------------------------ bank
static func _bank(ui) -> void:
	var s := _s(ui)
	var bank: Node = ui.get_node_or_null("/root/Bank")
	var life: Node = ui.get_node_or_null("/root/Life")
	if bank and bank.has_method("checking"):
		s.add_child(UiKit.card(UiKit.label("Checking %s\nSavings %s\nCash %s\nDebt %s%s" % [UiKit.money(float(bank.checking())),
			UiKit.money(float(bank.savings())) if bank.has_method("savings") else "-", UiKit.money(float(bank.cash())) if bank.has_method("cash") else "-",
			UiKit.money(float(bank.debt_total())) if bank.has_method("debt_total") else "-",
			("\nCredit score %d" % int(bank.credit_score)) if bank.get("credit_score") != null else ""], 19)))
		if bank.has_method("transfer"):
			var h := UiKit.hbox(4)
			h.add_child(UiKit.button("$100 → savings", func(): UI.notify("Moved $100 to savings." if bank.transfer("checking", "savings", 100.0) else "Not enough."); ui.refresh()))
			h.add_child(UiKit.button("$100 → checking", func(): UI.notify("Moved $100 to checking." if bank.transfer("savings", "checking", 100.0) else "Not enough."); ui.refresh()))
			s.add_child(h)
		if bank.has_method("bills_due"):
			s.add_child(UiKit.header("Bills"))
			for b in bank.bills_due():
				var bid = b.get("id", "")
				var row := UiKit.hbox(4)
				var l := UiKit.label("%s %s · due day %d%s" % [str(b.get("memo", "")), UiKit.money(float(b.get("amount", 0))), int(b.get("due_day", 0)), "  OVERDUE" if b.get("overdue", false) else ""], 15, UiKit.RED if b.get("overdue", false) else Color(1, 1, 1, 0.9))
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				row.add_child(l)
				if bank.has_method("pay_bill"):
					row.add_child(UiKit.button("Pay", func(): UI.notify("Paid." if bank.pay_bill(bid) else "Couldn't pay."); ui.refresh()))
				s.add_child(row)
		if bank.has_method("transactions"):
			s.add_child(UiKit.header("Activity"))
			for t in bank.transactions(25):
				var amt := float(t.get("amount", 0))
				s.add_child(UiKit.label("%s  %s  ·  %s" % [UiKit.money(amt), str(t.get("memo", "")), str(t.get("method", ""))], 14, UiKit.GREEN if amt > 0 else UiKit.MUTED))
		return
	if life == null:
		_empty(ui, "Banking isn't available.")
		return
	var m = life.money
	s.add_child(UiKit.card(UiKit.label("Account %s\nCash %s\nDebt %s" % [UiKit.money(m.bank), UiKit.money(m.cash), UiKit.money(m.debt)], 20)))
	s.add_child(UiKit.label("Deposit and withdraw cash at the bank or an ATM.", 14, UiKit.MUTED))
	if m.debt > 0.0:
		s.add_child(UiKit.button("Pay $100 toward debt", func(): m.repay(100.0); ui.refresh()))
	s.add_child(UiKit.header("Bills"))
	for id in m.bills:
		var b: Dictionary = m.bills[id]
		s.add_child(UiKit.label("%s %s every %d days · next day %d" % [str(b.get("reason", id)), UiKit.money(float(b.amount)), int(b.every_days), int(b.next_day)], 15))
	s.add_child(UiKit.header("Activity"))
	var led: Array = m.ledger.duplicate()
	led.reverse()
	for e in led.slice(0, 25):
		var d := float(e.delta)
		s.add_child(UiKit.label("%s  %s  ·  %s" % [UiKit.money(d), str(e.reason), UiKit.when(float(e.t))], 14, UiKit.GREEN if d > 0 else UiKit.MUTED))


# ------------------------------------------------------------------------ calendar
static func _calendar(ui) -> void:
	var s := _s(ui)
	s.add_child(UiKit.button("+ Add a reminder", func(): ui.show_app("calendar_add")))
	var items := Phone.agenda(7)
	var day := -1
	for e in items:
		var d := int(float(e.t) / 1440.0)
		if d != day:
			day = d
			var wd: String = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"][d % 7]
			s.add_child(UiKit.header("%s · day %d%s" % [wd, d + 1, "  (today)" if d == int(GameClock.total_minutes / 1440.0) else ""]))
		var col: Color = {"work": UiKit.GOLD, "plan": Color("#B8E0BE"), "bill": UiKit.RED, "event": Color("#D9B3E6"), "school": Color("#80B4D9")}.get(str(e.kind), Color(1, 1, 1, 0.9))
		s.add_child(UiKit.card(UiKit.label("%s  %s%s" % [UiKit.clock(float(e.t)), str(e.title), ("\n" + str(e.where)) if str(e.where) != "" else ""], 16, col)))
	if items.is_empty():
		_empty(ui, "Nothing scheduled this week.")


static func _calendar_add(ui) -> void:
	var s := _s(ui)
	var line := LineEdit.new()
	line.placeholder_text = "What? (e.g. Call Mom)"
	s.add_child(line)
	for t in [["In 1 hour", 60.0], ["In 3 hours", 180.0], ["Tomorrow 8 AM", -1.0], ["Tomorrow 6 PM", -2.0]]:
		var off: float = t[1]
		s.add_child(UiKit.button(str(t[0]), func():
			var now := GameClock.total_minutes
			var at := now + off
			if off == -1.0:
				at = floorf(now / 1440.0) * 1440.0 + 1440.0 + 480.0
			elif off == -2.0:
				at = floorf(now / 1440.0) * 1440.0 + 1440.0 + 1080.0
			Phone.add_reminder(at, line.text.strip_edges() if line.text.strip_edges() != "" else "Reminder")
			ui.show_app("calendar", null, false)))


# ------------------------------------------------------------------------ missions
static func _missions(ui) -> void:
	var s := _s(ui)
	var ms: Node = ui.get_node_or_null("/root/Missions")
	if ms == null:
		_empty(ui, "No missions yet. People around town will ask for favors.")
		return
	for group in [["Active", "active"], ["Available", "available"], ["Done", "history"]]:
		if not ms.has_method(group[1]):
			continue
		var list: Array = ms.call(group[1])
		if list.is_empty():
			continue
		s.add_child(UiKit.header(group[0]))
		for m in list.slice(0, 15):
			var mid := str(m.get("id", ""))
			var box := UiKit.vbox(2)
			box.add_child(UiKit.label("%s  ·  %s" % [str(m.get("title", mid)), str(m.get("kind", ""))], 17))
			if str(m.get("objective", "")) != "":
				box.add_child(UiKit.label(str(m.objective), 14, UiKit.MUTED))
			var hb := UiKit.hbox(4)
			if group[1] == "available":
				if ms.has_method("accept"):
					hb.add_child(UiKit.button("Accept", func(): ms.accept(mid); ui.refresh()))
				if ms.has_method("decline"):
					hb.add_child(UiKit.button("Decline", func(): ms.decline(mid); ui.refresh()))
			elif group[1] == "active":
				if ms.has_method("track"):
					hb.add_child(UiKit.button("Track", func(): ms.track(mid); UI.notify("Tracking " + str(m.get("title", "")))))
				if m.get("location") is Vector3:
					var loc: Vector3 = m.location
					hb.add_child(UiKit.button("GPS", func(): Phone.set_waypoint(loc, str(m.get("title", "")))))
			elif group[1] == "history" and str(m.get("status", "")) == "failed" and ms.has_method("retry"):
				hb.add_child(UiKit.button("Retry", func(): ms.retry(mid); ui.refresh()))
			box.add_child(hb)
			s.add_child(UiKit.card(box))


# ------------------------------------------------------------------------ social
static func _social(ui) -> void:
	var s := _s(ui)
	s.add_child(UiKit.label("@%s  ·  %d followers  ·  %d posts" % [Phone.player_name().to_lower().replace(" ", "_"), Phone.followers, Phone.posts_made], 15, UiKit.MUTED))
	var post := UiKit.hbox(4)
	var opts := OptionButton.new()
	for p in PhoneTexts.MY_POSTS:
		opts.add_item(str(p[0]))
	opts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	post.add_child(opts)
	post.add_child(UiKit.button("Post", func():
		var r: Dictionary = Phone.make_post(opts.selected)
		UI.notify("Posted. %d likes so far." % int(r.get("likes", 0)))
		ui.refresh()))
	s.add_child(post)
	for p in Phone.feed.slice(0, 30):
		var pid := str(p.id)
		var box := UiKit.vbox(2)
		box.add_child(UiKit.label("%s  ·  %s" % [p.author, UiKit.when(float(p.t))], 14, Color("#E6A3C4")))
		box.add_child(UiKit.label(str(p.text), 17))
		var hb := UiKit.hbox(4)
		hb.add_child(UiKit.label("♥ %d" % int(p.likes), 15, UiKit.MUTED))
		if not p.liked and str(p.author_id) != "me":
			hb.add_child(UiKit.button("Like", func(): Phone.like_post(pid)))
		box.add_child(hb)
		s.add_child(UiKit.card(box))


# ------------------------------------------------------------------------ shop / home / vehicles
static func _shop(ui) -> void:
	var s := _s(ui)
	s.add_child(UiKit.label("Groceries, books, clothes and household goods, delivered to your home in about two hours.", 16))
	s.add_child(UiKit.button("Browse Mount Market", func():
		Phone.close()
		(func(): Inventory.open_shop(Inventory.online_store())).call_deferred()))
	if not Inventory.deliveries.is_empty():
		s.add_child(UiKit.header("On the way"))
		for d in Inventory.deliveries:
			s.add_child(UiKit.label("%d item(s), arriving %s" % [d.lines.size(), UiKit.when(float(d.arrive))], 15, UiKit.GOLD))


static func _home_app(ui) -> void:
	var s := _s(ui)
	var prop: Node = ui.get_node_or_null("/root/Property")
	var home: Node = ui.get_node_or_null("/root/Home")
	if prop and prop.has_method("home"):
		var h: Variant = prop.home()
		if h is Dictionary and not h.is_empty():
			s.add_child(UiKit.card(UiKit.label("%s\n%s" % [str(h.get("name", "Home")), str(h.get("address", h.get("kind", "")))], 18)))
	elif home and str(home.room_id) != "":
		s.add_child(UiKit.card(UiKit.label("%s\nRent %s a week%s" % [home.place_name(), UiKit.money(float(home.WEEKLY_RENT) / float(1 + home.household.size())),
			"\nLiving with %d" % home.household.size() if not home.household.is_empty() else ""], 18)))
	if home and str(home.room_id) != "":
		s.add_child(UiKit.button("GPS home", func(): Phone.set_waypoint(home.home_position(), "Home"); UI.notify("GPS set: Home")))
	var n := 0
	for e in Inventory.storage():
		n += int(e.qty)
	s.add_child(UiKit.label("%d items in storage at home." % n, 16, UiKit.MUTED))
	var spoil := 0
	for e in Inventory.storage():
		if Inventory.is_spoiled(e):
			spoil += int(e.qty)
	if spoil > 0:
		s.add_child(UiKit.label("%d items in the fridge have gone bad." % spoil, 16, UiKit.RED))


static func _vehicles(ui) -> void:
	var s := _s(ui)
	var vs: Node = ui.get_node_or_null("/root/Vehicles")
	if vs == null or not vs.has_method("owned"):
		_empty(ui, "You don't own a vehicle.")
		return
	var list: Array = vs.owned()
	if list.is_empty():
		_empty(ui, "You don't own a vehicle. Dealerships are on the map.")
	for v in list:
		var vid = v.get("id", "")
		var box := UiKit.vbox(2)
		box.add_child(UiKit.label("%s · %s" % [str(v.get("name", "")), str(v.get("plate", ""))], 17))
		box.add_child(UiKit.label("%s · fuel %d%% · condition %d%%%s" % [str(v.get("status", "")), int(float(v.get("fuel", 0)) * 100), int(float(v.get("condition", 0)) * 100), " · insured" if v.get("insured", false) else ""], 14, UiKit.MUTED))
		var hb := UiKit.hbox(4)
		if v.get("location") is Vector3:
			var loc: Vector3 = v.location
			hb.add_child(UiKit.button("GPS", func(): Phone.set_waypoint(loc, str(v.get("name", "Car")))))
		if vs.has_method("request_delivery") and str(v.get("status", "")) in ["parked", "stored"]:
			hb.add_child(UiKit.button("Bring it to me", func(): UI.notify("On its way." if vs.request_delivery(vid) else "Can't right now.")))
		box.add_child(hb)
		s.add_child(UiKit.card(box))


# ------------------------------------------------------------------------ settings
static func _settings(ui) -> void:
	var s := _s(ui)
	s.add_child(UiKit.label("Battery %d%%. Charges while you're at home." % int(Phone.battery), 16, UiKit.MUTED))
	s.add_child(UiKit.header("Wallpaper"))
	var wp := UiKit.hbox(4)
	for i in Phone.WALLPAPERS.size():
		var idx := i
		var b := Button.new()
		b.custom_minimum_size = Vector2(40, 40)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Phone.WALLPAPERS[i]
		sb.set_corner_radius_all(8)
		if int(Phone.settings.wallpaper) == i:
			sb.border_color = Color.WHITE
			sb.set_border_width_all(3)
		b.add_theme_stylebox_override("normal", sb)
		b.pressed.connect(func(): Phone.settings.wallpaper = idx; Phone.close(); Phone.open.call_deferred("settings"))
		wp.add_child(b)
	s.add_child(wp)
	for opt in [["ringtone", "Ringtone"], ["dnd", "Do not disturb"], ["h24", "24-hour clock"]]:
		var key: String = opt[0]
		var cb := CheckButton.new()
		cb.text = opt[1]
		cb.button_pressed = bool(Phone.settings.get(key, false))
		cb.toggled.connect(func(on): Phone.settings[key] = on)
		s.add_child(cb)
	s.add_child(UiKit.header("Notifications"))
	for app in Phone.settings.notify:
		var key: String = app
		var cb := CheckButton.new()
		cb.text = app_name(key)
		cb.button_pressed = bool(Phone.settings.notify[key])
		cb.toggled.connect(func(on): Phone.settings.notify[key] = on)
		s.add_child(cb)
	s.add_child(UiKit.button("Game settings", func():
		Phone.close()
		(func(): UI.open_panel(load("res://ui/settings_menu.gd").new())).call_deferred()))
