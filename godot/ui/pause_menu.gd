extends PanelContainer
## Pause menu (Esc): a full-screen tabbed menu in the beta's navy and heaven-blue style.
## Tabs: Map, Stats, Finances, Inventory, Vehicles, Properties, Jobs, Missions, People,
## Settings, Game (save slots, load, quit). Each tab reads its system and says plainly when
## that system isn't in this build; the economy, property, vehicle and mission threads can
## hand over ready-made panels (Bank.make_finances_panel(), Property.make_properties_panel(),
## Vehicles.make_garage_panel(), Missions.make_journal_control()).

const TABS := ["Map", "Stats", "Finances", "Inventory", "Vehicles", "Properties", "Jobs", "Missions", "People", "Settings", "Game"]

var start_tab := ""
var _tabs: TabContainer
var _status: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = 48
	offset_top = 36
	offset_right = -48
	offset_bottom = -36
	add_theme_stylebox_override("panel", UiStyle.panel_box(28))
	var v := UiKit.vbox(14)
	add_child(v)
	# Header: who/when on the left, money and Resume on the right. Every label here is
	# single-line (no autowrap) so the row can never collapse.
	var head := UiKit.hbox(18)
	v.add_child(head)
	var title := UiKit.header("Paused", "HeaderMedium")
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title)
	var vs := VSeparator.new()
	head.add_child(vs)
	var who := UiKit.vbox(0)
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var nm := UiStyle.label(str(GameState.player_profile.get("name", "")), 20)
	nm.theme_type_variation = "Strong"
	who.add_child(nm)
	var when := UiStyle.label("%s  ·  %s" % [GameClock.date_string(), GameClock.time_string()])
	when.theme_type_variation = "Muted"
	who.add_child(when)
	head.add_child(who)
	head.add_child(UiKit.spacer())
	var life := get_node_or_null("/root/Life")
	if life:
		head.add_child(_chip("Cash", UiKit.money(life.money.cash)))
		var bank := get_node_or_null("/root/Bank")
		var bal: float = bank.checking() if bank and bank.has_method("checking") else float(life.money.bank)
		head.add_child(_chip("Bank", UiKit.money(bal)))
	var resume := UiKit.button("Resume   Esc", func(): UI.close_panel(self))
	resume.theme_type_variation = "PrimaryButton"
	resume.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(resume)
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tabs.clip_tabs = false
	v.add_child(_tabs)
	for t in TABS:
		var holder := MarginContainer.new()
		holder.name = t
		_tabs.add_child(holder)
	_tabs.tab_changed.connect(_fill)
	var foot := UiKit.hbox(12)
	_status = UiStyle.label("", 0, UiStyle.GOLD)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(_status)
	var hint := UiStyle.label("[  ]  switch tabs     Esc  resume")
	hint.theme_type_variation = "Caption"
	foot.add_child(hint)
	v.add_child(foot)
	var idx := TABS.find(start_tab)
	_tabs.current_tab = idx if idx >= 0 else 1
	_fill(_tabs.current_tab)
	resume.grab_focus()


## A small labelled value ("CASH  $1,003.56") in a card.
func _chip(k: String, val: String) -> Control:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UiStyle.box(UiStyle.SURFACE_2, UiStyle.RADIUS_SM, 10, UiStyle.LINE))
	pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var h := UiKit.hbox(10)
	var kl := UiStyle.label(k.to_upper())
	kl.theme_type_variation = "HeaderSmall"
	kl.add_theme_color_override("font_color", UiStyle.TEXT_FAINT)
	kl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(kl)
	var vl := UiStyle.label(val)
	vl.theme_type_variation = "Money"
	h.add_child(vl)
	pc.add_child(h)
	return pc


func on_back() -> void:
	UI.close_panel(self)


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_pressed() and not event.is_echo() and event is InputEventKey:
		if event.keycode == KEY_BRACKETLEFT:
			_tabs.current_tab = posmod(_tabs.current_tab - 1, TABS.size())
		elif event.keycode == KEY_BRACKETRIGHT:
			_tabs.current_tab = posmod(_tabs.current_tab + 1, TABS.size())


func _fill(i: int) -> void:
	var holder: Control = _tabs.get_child(i)
	UiKit.clear(holder)
	var c: Control
	match TABS[i]:
		"Map": c = _map()
		"Stats": c = _stats()
		"Finances": c = _finances()
		"Inventory": c = _inventory()
		"Vehicles": c = _vehicles()
		"Properties": c = _properties()
		"Jobs": c = _jobs()
		"Missions": c = _missions()
		"People": c = _people()
		"Settings": c = _settings()
		"Game": c = _game()
	if c:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		holder.add_child(c)
		_embed(c)


## Panels borrowed from other systems (finances, homes, garage, journal) are built to stand
## alone: drop their own frame and Close button so they sit flush inside this tab.
func _embed(c: Control) -> void:
	if c is PanelContainer:
		c.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	c.custom_minimum_size = Vector2.ZERO
	c.set_anchors_preset(Control.PRESET_TOP_LEFT)
	c.offset_left = 0
	c.offset_top = 0
	c.grow_horizontal = Control.GROW_DIRECTION_END
	c.grow_vertical = Control.GROW_DIRECTION_END
	# Lists inside the pause menu share the screen with its header and tabs.
	for pg in c.find_children("*", "Pager", true, false):
		pg.max_fraction = 0.55
	for b in c.find_children("*", "Button", true, false):
		var t: String = (b as Button).text
		if t.begins_with("Close") or t.begins_with("Leave") or t == "Done":
			(b as Button).visible = false


func _sys(n: String) -> Node:
	return get_node_or_null("/root/" + n)


func _missing(text: String) -> Control:
	var v := UiKit.vbox()
	v.add_child(UiKit.label(text, 20, UiKit.MUTED))
	return v


# --------------------------------------------------------------------------- tabs
func _map() -> Control:
	var v := UiKit.vbox(6)
	var m: Control = load("res://ui/map_screen.gd").new()
	m.embedded = true
	v.add_child(m)
	var legend := UiKit.hbox(16)
	legend.add_child(UiKit.label("● you   ■ work   ● home   ◆ GPS   ● plans", 16, UiKit.MUTED))
	legend.add_child(UiKit.spacer())
	var phone := _sys("Phone")
	if phone and phone.has_waypoint():
		legend.add_child(UiKit.button("Clear GPS", func(): phone.clear_waypoint(); _fill(0)))
	v.add_child(legend)
	return v


func _stats() -> Control:
	var life := _sys("Life")
	if life == null:
		return _missing("No life stats in this build.")
	var grid := UiKit.hbox(16)
	# Column 1: you and your needs
	var a := UiKit.vbox(6)
	var p: Dictionary = GameState.player_profile
	a.add_child(UiKit.header("You"))
	var h_cm := float(p.get("height_cm", 175))
	var inches := int(round(h_cm / 2.54))
	a.add_child(UiKit.label("%s, %d  ·  %d'%d\" (%d cm)  ·  %d lb" % [str(p.get("name", "")), int(p.get("age", 20)), inches / 12, inches % 12, int(h_cm),
		int(round(float(life.body.weight_kg) / 0.45359237))], 18))
	a.add_child(UiKit.label("BMI %.1f (%s)  ·  muscle %.1f/10  ·  grooming %.0f/10" % [life.body.bmi(), life.body.bmi_category(), float(life.body.muscle), life.body.grooming()], 16, UiKit.MUTED))
	var inv := _sys("Inventory")
	if inv:
		a.add_child(UiKit.label("Dressed %s, style %d/10" % [inv.dress_word(), int(round(inv.outfit_quality() * 10))], 16, UiKit.MUTED))
		var st: Array = inv.status_lines()
		if not st.is_empty():
			a.add_child(UiKit.label(", ".join(st), 17, UiKit.RED))
	a.add_child(HSeparator.new())
	a.add_child(UiKit.header("Needs  ·  mood: %s" % life.needs.mood_label()))
	for n in life.needs.ids():
		var row := UiKit.hbox(8)
		var l := UiKit.label(str(life.needs.label(n)), 17)
		l.custom_minimum_size.x = 110
		row.add_child(l)
		var val: float = life.needs.get_value(n)
		row.add_child(UiKit.bar(val, 100.0, UiKit.GREEN if val > 50.0 else (UiKit.GOLD if val > 25.0 else UiKit.RED), 220))
		row.add_child(UiKit.label("%d" % int(val), 16, UiKit.MUTED))
		a.add_child(row)
	grid.add_child(_col(a))
	# Column 2: skills
	var b := UiKit.vbox(6)
	b.add_child(UiKit.header("Skills"))
	var skills: Array = life.skills.ids() if life.skills.has_method("ids") else ["charm", "fitness", "cooking", "logic", "creativity", "music", "mechanics", "athletics", "stealth", "writing", "gaming", "knowledge"]
	for s in skills:
		var row := UiKit.hbox(8)
		var l := UiKit.label(str(s).capitalize(), 17)
		l.custom_minimum_size.x = 120
		row.add_child(l)
		var lvl: int = life.skills.level(s)
		row.add_child(UiKit.bar(lvl, 10.0, Color("#80B4D9"), 160))
		row.add_child(UiKit.label("%d" % lvl, 16, UiKit.MUTED))
		b.add_child(row)
	grid.add_child(_col(b))
	# Column 3: standing, record, school, totals
	var c := UiKit.vbox(6)
	c.add_child(UiKit.header("Life so far"))
	var lines: Array = []
	if life.get("standing") and life.standing.has_method("reputation"):
		lines.append("Reputation %d" % int(life.standing.reputation()))
	lines.append("People you know: %d" % life.relationships.people().size())
	for f in ["dating", "partner", "married"]:
		var ppl: Array = life.relationships.people(f)
		if not ppl.is_empty():
			lines.append("%s: %s" % [f.capitalize(), ", ".join(ppl.map(func(x): return life.relationships.display_name(str(x))))])
	var edu := _sys("Education")
	if edu and edu.has_method("gpa"):
		lines.append("GPA %.2f  ·  %d courses passed" % [float(edu.gpa()), edu.passed_courses().size()])
	var law := _sys("Law")
	if law:
		if law.has_method("wanted"):
			lines.append("Wanted level: %d" % int(law.wanted()))
		if law.get("stats") is Dictionary:
			lines.append("Arrests %d  ·  crimes %d" % [int(law.stats.get("arrests", 0)), int(law.stats.get("committed", 0))])
	if inv:
		lines.append("Meals cooked %d  ·  gifts given %d  ·  spent shopping %s" % [int(inv.stats.meals_cooked), int(inv.stats.gifts_given), UiKit.money(float(inv.stats.spent))])
	var phone := _sys("Phone")
	if phone:
		lines.append("Hilltop followers %d" % int(phone.followers))
	var pt := int(GameState.playtime_s)
	lines.append("Played %dh %02dm" % [pt / 3600, (pt / 60) % 60])
	for l in lines:
		c.add_child(UiKit.label(str(l), 17))
	grid.add_child(_col(c))
	return UiKit.scroll(grid)


## A stats column: a card that shares the row width evenly.
func _col(c: Control) -> Control:
	var pc := PanelContainer.new()
	pc.theme_type_variation = "Card"
	pc.add_theme_stylebox_override("panel", UiStyle.card_box(20))
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc.add_child(c)
	return pc


func _finances() -> Control:
	var bank := _sys("Bank")
	if bank and bank.has_method("make_finances_panel"):
		return bank.make_finances_panel()
	var life := _sys("Life")
	if life == null:
		return _missing("No finances in this build.")
	var m = life.money
	var v := UiKit.vbox(6)
	v.add_child(UiKit.label("Cash %s   ·   Bank %s   ·   Debt %s   ·   Net %s" % [UiKit.money(m.cash), UiKit.money(m.bank), UiKit.money(m.debt), UiKit.money(m.cash + m.bank - m.debt)], 22))
	var cols := UiKit.hbox(30)
	var a := UiKit.vbox(4)
	a.add_child(UiKit.header("Recurring bills"))
	for id in m.bills:
		var b: Dictionary = m.bills[id]
		a.add_child(UiKit.label("%s  %s every %d days  ·  next on day %d" % [str(b.get("reason", id)), UiKit.money(float(b.amount)), int(b.every_days), int(b.next_day)], 17))
	if m.bills.is_empty():
		a.add_child(UiKit.label("None.", 17, UiKit.MUTED))
	# Income and spending by day (last 7 days)
	a.add_child(UiKit.header("Last 7 days"))
	var today := int(GameClock.total_minutes / 1440.0)
	for d in range(maxi(today - 6, 0), today + 1):
		var inc := 0.0
		var out := 0.0
		for e in m.ledger:
			if int(float(e.t) / 1440.0) == d:
				if float(e.delta) > 0.0:
					inc += float(e.delta)
				else:
					out -= float(e.delta)
		var row := UiKit.hbox(8)
		var l := UiKit.label("Day %d" % (d + 1), 16)
		l.custom_minimum_size.x = 70
		row.add_child(l)
		row.add_child(UiKit.bar(inc, maxf(inc + out, 1.0), UiKit.GREEN, 140))
		row.add_child(UiKit.label("+%s / -%s" % [UiKit.money(inc), UiKit.money(out)], 15, UiKit.MUTED))
		a.add_child(row)
	cols.add_child(a)
	var b2 := UiKit.vbox(2)
	b2.add_child(UiKit.header("Transactions"))
	var led: Array = m.ledger.duplicate()
	led.reverse()
	for e in led.slice(0, 60):
		var d2 := float(e.delta)
		b2.add_child(UiKit.label("%s   %s   ·   %s" % [UiKit.money(d2), str(e.reason), UiKit.when(float(e.t))], 15, UiKit.GREEN if d2 > 0 else Color(1, 1, 1, 0.85)))
	cols.add_child(UiKit.scroll(b2, Vector2(520, 0)))
	v.add_child(cols)
	return v


func _inventory() -> Control:
	var inv := _sys("Inventory")
	if inv == null:
		return _missing("No inventory in this build.")
	var p: Control = load("res://inventory/ui/inventory_panel.gd").new()
	p.embedded = true
	p.theme_type_variation = "Flat"
	p.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	return p


func _vehicles() -> Control:
	var vs := _sys("Vehicles")
	if vs == null:
		return _missing("You don't own a vehicle yet.")
	if vs.has_method("make_garage_panel"):
		return vs.make_garage_panel()
	var v := UiKit.vbox(6)
	for c in vs.owned() if vs.has_method("owned") else []:
		v.add_child(UiKit.card(UiKit.label("%s  ·  %s  ·  %s  ·  fuel %d%%  ·  condition %d%%" % [str(c.get("name", "")), str(c.get("plate", "")),
			str(c.get("status", "")), int(float(c.get("fuel", 0)) * 100), int(float(c.get("condition", 0)) * 100)], 18)))
	if v.get_child_count() == 0:
		v.add_child(UiKit.label("You don't own a vehicle yet.", 20, UiKit.MUTED))
	return v


func _properties() -> Control:
	var prop := _sys("Property")
	if prop and prop.has_method("make_properties_panel"):
		return prop.make_properties_panel()
	var home := _sys("Home")
	var v := UiKit.vbox(6)
	if home == null or str(home.room_id) == "":
		v.add_child(UiKit.label("You don't have a home.", 20, UiKit.MUTED))
		return v
	v.add_child(UiKit.header(home.place_name()))
	v.add_child(UiKit.label("A rented room. Rent %s a week%s." % [UiKit.money(float(home.WEEKLY_RENT) / float(1 + home.household.size())),
		", split with %d" % home.household.size() if not home.household.is_empty() else ""], 18))
	var inv := _sys("Inventory")
	if inv:
		var n := 0
		for e in inv.storage():
			n += int(e.qty)
		v.add_child(UiKit.label("%d items stored, %d pieces of clothing in the closet." % [n, inv.wardrobe.size()], 17, UiKit.MUTED))
	var phone := _sys("Phone")
	if phone:
		v.add_child(UiKit.button("Set GPS home", func(): phone.set_waypoint(home.home_position(), "Home"); _status.text = "GPS set to home."))
	return v


func _jobs() -> Control:
	var js := _sys("JobSystem")
	if js == null:
		return _missing("No jobs in this build.")
	var v := UiKit.vbox(8)
	v.add_child(UiKit.header("Employment"))
	if js.employment.is_empty():
		v.add_child(UiKit.label("You're unemployed. Use the phone's Jobs app or walk into a business to apply.", 18, UiKit.MUTED))
	for jid in js.employment:
		var box := UiKit.vbox(2)
		box.add_child(UiKit.label("%s  ·  %s" % [str(js.title_of(jid)), str(js.place_name(jid))], 20))
		var bits: Array = ["%s/h" % UiKit.money(float(js.wage_of(jid)))]
		if js.has_method("next_shift_text"):
			bits.append("next shift " + str(js.next_shift_text(jid)))
		var e: Dictionary = js.employment[jid] if js.employment[jid] is Dictionary else {}
		if e.has("strikes"):
			bits.append("strikes %d/%d" % [(e.strikes as Array).size() if e.strikes is Array else int(e.strikes), int(js.strikes_to_fire)])
		if e.has("rating"):
			bits.append("rating %.0f%%" % (float(e.rating) * 100.0 if float(e.rating) <= 1.0 else float(e.rating)))
		if js.has_method("promotion_gap"):
			var gap: String = js.promotion_gap(jid)
			bits.append("promotion: " + ("ready, ask your manager" if gap == "" else gap))
		box.add_child(UiKit.label("  ·  ".join(bits), 16, UiKit.MUTED))
		v.add_child(UiKit.card(box))
	if not js.history.is_empty():
		v.add_child(UiKit.header("Past jobs"))
		for h in js.history:
			v.add_child(UiKit.label("%s  ·  left day %d (%s)" % [str(h.get("title", h.get("job_id", ""))), int(h.get("left_day", 0)), str(h.get("reason", ""))], 16, UiKit.MUTED))
	var edu := _sys("Education")
	if edu and edu.has_method("active_courses"):
		v.add_child(UiKit.header("School"))
		var act: Array = edu.active_courses()
		v.add_child(UiKit.label(("Enrolled: " + ", ".join(act)) if not act.is_empty() else "Not enrolled in any course.", 17))
	return UiKit.scroll(v)


func _missions() -> Control:
	var ms := _sys("Missions")
	if ms and ms.has_method("make_journal_control"):
		return ms.make_journal_control()
	var v := UiKit.vbox(6)
	if ms:
		for group in [["Active", "active"], ["Available", "available"], ["History", "history"]]:
			if ms.has_method(group[1]):
				v.add_child(UiKit.header(group[0]))
				for m in ms.call(group[1]):
					v.add_child(UiKit.label("%s  ·  %s" % [str(m.get("title", "")), str(m.get("objective", m.get("status", "")))], 17))
	else:
		v.add_child(UiKit.label("No missions yet.", 20, UiKit.MUTED))
	var phone := _sys("Phone")
	if phone and not phone.upcoming_plans().is_empty():
		v.add_child(UiKit.header("Plans"))
		for p in phone.upcoming_plans():
			v.add_child(UiKit.label("%s with %s at %s, %s" % ["Date" if p.kind == "date" else "Hang out", p.name, p.place, UiKit.when(float(p.start))], 17))
	return UiKit.scroll(v)


func _people() -> Control:
	if not ResourceLoader.exists("res://life/ui/relationships_panel.gd"):
		return _missing("No relationships in this build.")
	return load("res://life/ui/relationships_panel.gd").new()


func _settings() -> Control:
	var v := UiKit.vbox(10)
	v.add_child(UiKit.button("Graphics, audio and controls", func(): UI.open_panel(load("res://ui/settings_menu.gd").new())))
	var auto := CheckButton.new()
	auto.text = "Autosave (every few minutes, after sleeping, and when you close the game)"
	auto.button_pressed = GameState.autosave_enabled
	auto.toggled.connect(func(on): GameState.autosave_enabled = on)
	v.add_child(auto)
	var needs := CheckButton.new()
	var life := _sys("Life")
	if life:
		needs.text = "Needs (hunger, energy...) change over time"
		needs.button_pressed = bool(life.needs.enabled)
		needs.toggled.connect(func(on): life.needs.enabled = on)
		v.add_child(needs)
	v.add_child(UiKit.header("Keys"))
	var keys := "Esc pause  ·  P phone  ·  I inventory  ·  M map  ·  Q things to do  ·  R people  ·  E interact (hold for options)  ·  C camera  ·  [ ] switch tabs here"
	v.add_child(UiKit.label(keys, 17, UiKit.MUTED))
	return v


func _game() -> Control:
	var v := UiKit.vbox(10)
	var slots: VBoxContainer = load("res://ui/save_slots.gd").new()
	slots.can_save = true
	v.add_child(slots)
	var row := UiKit.hbox(10)
	row.add_child(UiKit.button("Quick save (slot 1)", func():
		_status.text = "Saved." if GameState.save_game(1) else "Save failed: " + GameState.last_save_error
		_fill(_tabs.current_tab)))
	if ResourceLoader.exists("res://npc/generator/npc_generator.gd"):
		row.add_child(UiKit.button("NPC generator", func(): UI.open_panel(load("res://npc/generator/npc_generator.gd").new())))
	row.add_child(UiKit.spacer())
	row.add_child(UiKit.button("Quit to title", func():
		GameState.save_game(GameState.AUTOSAVE_SLOT)
		UI.close_all()
		GameState.in_game = false
		GameClock.paused = true
		get_tree().change_scene_to_file("res://ui/title_screen.tscn")))
	row.add_child(UiKit.button("Quit to desktop", func():
		GameState.save_game(GameState.AUTOSAVE_SLOT)
		get_tree().quit()))
	v.add_child(row)
	v.add_child(UiKit.label("Quitting saves to the autosave slot first.", 15, UiKit.MUTED))
	return UiKit.scroll(v)
