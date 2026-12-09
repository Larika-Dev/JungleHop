extends PanelContainer
## Job listings grouped by company. From a staff terminal it shows that
## building's employers; from the "Browse job listings" action it shows every
## company in town with an industry filter and an "open to me" toggle.

var only_building := ""
var text: RichTextLabel
var industry := OptionButton.new()
var open_only := CheckBox.new()


var career := false


func with_building(b: String) -> Control:
	only_building = b
	return self


## "My career": jobs, reviews, pay stubs and applications.
func with_career() -> Control:
	career = true
	return self


func _ready() -> void:
	custom_minimum_size = Vector2(1040, 720)
	UiStyle.anchor(self, Control.PRESET_CENTER, -custom_minimum_size * 0.5)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 16)
	v.add_child(top)
	var title := Label.new()
	title.text = "My career" if career else "Companies here" if only_building != "" else "Job listings"
	title.add_theme_font_size_override("font_size", 26)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var js := _js()
	if only_building == "" and js and not career:
		industry.add_item("All industries")
		var inds := {}
		for c in js.company_order:
			inds[js.companies[c].industry] = true
		var keys := inds.keys()
		keys.sort()
		for k in keys:
			industry.add_item(k)
		industry.item_selected.connect(func(_i): refresh())
		top.add_child(industry)
		open_only.text = "Only jobs I can get"
		open_only.toggled.connect(func(_b): refresh())
		top.add_child(open_only)
	var scroll := Pager.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 14)
	scroll.add_child(_list)
	text = RichTextLabel.new()   # kept for callers that read the board text
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(on_back)
	v.add_child(close)
	refresh()
	close.grab_focus()


func _js() -> Node:
	return get_node_or_null("/root/JobSystem")


var _list: VBoxContainer


## One block per company, so pages break between companies, never inside one.
func refresh() -> void:
	var all := build_text()
	text.text = all
	if _list == null:
		return
	for ch in _list.get_children():
		ch.queue_free()
	var marker := "[b][font_size=22]"
	var parts := all.split(marker)
	for i in parts.size():
		var part: String = parts[i]
		if part.strip_edges() == "":
			continue
		var rt := RichTextLabel.new()
		rt.bbcode_enabled = true
		rt.fit_content = true
		rt.scroll_active = false
		rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rt.text = (marker if i > 0 else "") + part.strip_edges(false, true)
		_list.add_child(rt)


const PERK_TEXT := {"free_meal": "free staff meal", "tip_pool": "shared tip pool (+30% tips)", "staff_discount": "staff discount",
	"health_plan": "health plan", "signing_bonus": "$150 signing bonus", "flex_shifts": "flexible clock-in", "paid_breaks": "paid breaks"}


func build_text() -> String:
	var js := _js()
	if js == null:
		return "Job system not loaded."
	if career:
		return career_text(js)
	var want_ind := "" if only_building != "" or industry.selected <= 0 else industry.get_item_text(industry.selected)
	var s := ""
	var shown := 0
	for cid in js.company_order:
		var c: Dictionary = js.companies[cid]
		if want_ind != "" and c.industry != want_ind:
			continue
		if only_building != "" and not c.buildings.has(only_building):
			continue
		var posts: Array = js.job_order.filter(func(id): return js.jobs[id].company == cid and (only_building == "" or js.jobs[id].buildings.has(only_building)))
		if open_only.button_pressed:
			posts = posts.filter(func(id): return js.can_apply(id) == "")
		if posts.is_empty():
			continue
		shown += 1
		var perks := PackedStringArray(c.get("perks", []).map(func(p): return PERK_TEXT.get(p, p)))
		s += "[b][font_size=22]%s[/font_size][/b]  ·  %s  ·  %s★  ·  est. %d  ·  %d staff%s\n" % [c.name, c.industry, str(c.rating), int(c.founded),
			int(c.employees), "  ·  %d locations" % c.buildings.size() if c.buildings.size() > 1 else ""]
		s += "[i]%s[/i]  Manager: %s.  Pay %s.%s\n" % [c.get("tagline", ""), c.manager,
			"above average" if c.pay_scale > 1.03 else "below average" if c.pay_scale < 0.97 else "about average",
			(" Perks: " + ", ".join(perks) + ".") if not perks.is_empty() else ""]
		if c.get("chain", false):
			s += "Branches: %s\n" % ", ".join(PackedStringArray(c.branch_names.values()))
		for id in posts:
			s += _posting_text(js, id)
		s += "\n"
	if shown == 0:
		s = "No openings match."
	return s


func _posting_text(js: Node, id: String) -> String:
	var j: Dictionary = js.jobs[id]
	var mine: bool = js.is_employed(id)
	var s := "  [b]%s[/b] (%s)%s\n" % [j.name, "PC work" if j.kind == "pc" else "hands-on", "  [color=#7fd88a]you work here[/color]" if mine else ""]
	var sh := PackedStringArray()
	for x in j.shifts:
		sh.append("%s %02d:00-%02d:00" % [x.name, int(x.start), int(x.end) % 24])
	s += "    Shifts: %s\n" % ", ".join(sh)
	var ladder := PackedStringArray()
	for r in j.ranks.size():
		var rk: Dictionary = j.ranks[r]
		var req := PackedStringArray()
		if rk.has("education_any"):
			req.append(" or ".join(PackedStringArray(rk.education_any)))
		if rk.has("education_tags"):
			req.append(", ".join(PackedStringArray(rk.education_tags)))
		ladder.append("%s%s %s%s" % ["> " if mine and js.rank_of(id) == r else "", rk.title, js.pay_text(id, r), (" [" + "; ".join(req) + "]") if not req.is_empty() else ""])
	s += "    " + "  →  ".join(ladder) + "\n"
	if not mine:
		var why: String = js.can_apply(id)
		s += "    [color=%s]%s[/color]\n" % ["#7fd88a" if why == "" else "#f2a03d", ("Walk in and ask for %s: interviews on the spot." % j.manager_name if js.hiring.walk_in(id) else "Apply at the staff terminal or from your phone; interviews by appointment.") if why == "" else why]
	return s


func career_text(js: Node) -> String:
	var s := ""
	if js.employment.is_empty():
		s += "You're not working anywhere right now.\n\n"
	for id in js.employment:
		var e: Dictionary = js.employment[id]
		var j: Dictionary = js.jobs[id]
		s += "[b][font_size=22]%s, %s[/font_size][/b]\n" % [js.title_of(id), j.place]
		s += "Pay %s.  Next shift %s.  Manager %s.\n" % [js.pay_text(id), js.next_shift_text(id), j.manager_name]
		s += "Hours here %.1f (%.1f at this rank).  Running score %d%%.  Strikes %d.  Warnings %d.\n" % [float(e.hours_total), float(e.hours_rank),
			roundi(float(e.perf) * 100), e.strikes.size(), e.get("warnings", []).size()]
		var gap: String = js.promotion_gap(id)
		s += "Next promotion: %s\n" % ("eligible now, ask your manager" if gap == "" else gap)
		s += "On your next paycheck (%s): $%.2f\n" % [js.day_name(js.payroll.next_payday(id)), js.pending_pay(id)]
		var revs: Array = e.get("reviews", [])
		for r in revs.slice(maxi(0, revs.size() - 4)):
			s += "   Review day %d: %.1f/5, %d/%d shifts, %d late, outcome %s\n" % [int(r.day) + 1, float(r.rating), int(r.worked), int(r.scheduled), int(r.late), r.outcome]
		s += "\n"
	var stubs: Array = js.paystubs()
	if not stubs.is_empty():
		s += "[b]Pay stubs[/b]\n"
		for st in stubs.slice(maxi(0, stubs.size() - 8)):
			s += "   Day %d  %s  %.1f h  gross $%.2f%s  taxes $%.2f  net [b]$%.2f[/b]\n" % [int(st.pay_day) + 1, st.employer, float(st.hours), float(st.gross),
				("  (commission $%.2f)" % float(st.commission)) if float(st.get("commission", 0.0)) > 0 else "", float(st.tax), float(st.net)]
		s += "\n"
	var apps: Array = js.applications()
	if not apps.is_empty():
		s += "[b]Applications[/b]\n"
		for a in apps.slice(maxi(0, apps.size() - 8)):
			var line := "   %s at %s: %s" % [js.roles[js.jobs[a.job_id].role].name, js.jobs[a.job_id].place, a.status]
			if a.status == "interview":
				line += " (%s)" % ("now" if a.walk_in else js.time_text(a.interview_min))
			s += line + "\n"
	for h in js.history.slice(maxi(0, js.history.size() - 5)):
		s += "   Former: %s at %s, left day %d (%s)\n" % [h.title, h.place, int(h.left_day) + 1, h.reason]
	return s


func on_back() -> void:
	var ui := get_node_or_null("/root/UI")
	if ui:
		ui.close_panel(self)
	else:
		queue_free()
