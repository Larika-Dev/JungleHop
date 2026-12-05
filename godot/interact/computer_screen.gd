extends PanelContainer
## A desktop computer: a sidebar of programs and a big window. Job board, Mount Market,
## online banking, email (employer, school, bank threads), the social site, homework and
## games. Program pages reuse the phone's app builders at desktop size; this node provides
## the same small interface PhoneApps expects (screen, _title, show_app, refresh).

const PROGRAMS := [
	["jobs", "CM Job Board"], ["shop", "Mount Market"], ["bank", "Bluebird Online Banking"], ["email", "Email"],
	["social", "Hilltop"], ["calendar", "Calendar"], ["homework", "ONSU Student Portal"], ["games", "Games"],
]

var screen: VBoxContainer
var _title: Label
var _current := "jobs"
var _scroll: ScrollContainer


func _ready() -> void:
	custom_minimum_size = Vector2(1240, 760)
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("#1B2230")
	frame.set_corner_radius_all(8)
	frame.set_content_margin_all(0)
	add_theme_stylebox_override("panel", frame)
	var outer := UiKit.vbox(0)
	add_child(outer)
	# Title bar
	var bar := PanelContainer.new()
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color("#2B3A55")
	bsb.set_content_margin_all(8)
	bar.add_theme_stylebox_override("panel", bsb)
	outer.add_child(bar)
	var bh := UiKit.hbox()
	bar.add_child(bh)
	bh.add_child(UiKit.label("Desktop  ·  %s" % str(GameState.player_profile.get("name", "")), 17))
	bh.add_child(UiKit.spacer())
	bh.add_child(UiKit.label(GameClock.time_string(), 17))
	bh.add_child(UiKit.button("Shut down", func(): UI.close_panel(self)))
	var body := UiKit.hbox(0)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(body)
	var side := PanelContainer.new()
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = Color("#141A26")
	ssb.set_content_margin_all(10)
	side.add_theme_stylebox_override("panel", ssb)
	side.custom_minimum_size.x = 250
	body.add_child(side)
	var sv := UiKit.vbox(6)
	side.add_child(sv)
	for p in PROGRAMS:
		var id: String = p[0]
		var b := UiKit.button(p[1], func(): show_app(id))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		sv.add_child(b)
	var win := PanelContainer.new()
	var wsb := StyleBoxFlat.new()
	wsb.bg_color = Color("#F1EFEA").darkened(0.85)
	wsb.set_content_margin_all(18)
	win.add_theme_stylebox_override("panel", wsb)
	win.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(win)
	var wv := UiKit.vbox(8)
	win.add_child(wv)
	_title = UiKit.header("", "HeaderMedium")
	wv.add_child(_title)
	screen = UiKit.vbox(6)
	_scroll = UiKit.scroll(screen)
	wv.add_child(_scroll)
	show_app("jobs")
	await get_tree().process_frame
	UI.center(self)


func on_back() -> void:
	UI.close_panel(self)


func show_app(app: String, arg = null, _push: bool = true) -> void:
	_current = app
	UiKit.clear(screen)
	_title.text = app
	for p in PROGRAMS:
		if p[0] == app:
			_title.text = p[1]
	match app:
		"email":
			_email(arg)
		"homework":
			_homework()
		"games":
			_games()
		"shop":
			screen.add_child(UiKit.label("Order groceries, books, clothes and household goods. Delivered to your home in about two hours. Prices run a little higher than in town.", 18))
			screen.add_child(UiKit.button("Open the store", func():
				UI.close_panel(self)
				(func(): Inventory.open_shop(Inventory.online_store())).call_deferred()))
		_:
			if app == "thread":
				_title.text = "Email"
			PhoneApps.build(self, app, arg)


func refresh() -> void:
	var keep := _scroll.scroll_vertical
	show_app(_current, null)
	_scroll.scroll_vertical = keep


func _email(_arg) -> void:
	var any := false
	for th in Phone.threads_sorted():
		if str(th.kind) != "service":
			continue
		any = true
		var box := UiKit.vbox(2)
		box.add_child(UiKit.header(str(th.name)))
		for m in th.messages.slice(maxi(th.messages.size() - 6, 0)):
			box.add_child(UiKit.label("%s  %s" % [UiKit.when(float(m.t)), str(m.text)], 16, UiKit.MUTED if m.get("from", "") == "me" else Color(1, 1, 1, 0.92)))
		var id := str(th.id)
		box.add_child(UiKit.button("Open", func(): _open_thread(id)))
		screen.add_child(UiKit.card(box))
	if not any:
		screen.add_child(UiKit.label("Inbox empty.", 18, UiKit.MUTED))


func _open_thread(id: String) -> void:
	UiKit.clear(screen)
	_title.text = "Email"
	PhoneApps.build(self, "thread", id)


func _homework() -> void:
	var edu := get_node_or_null("/root/Education")
	if edu == null:
		screen.add_child(UiKit.label("The student portal is down.", 18, UiKit.MUTED))
		return
	var act: Array = edu.active_courses() if edu.has_method("active_courses") else []
	screen.add_child(UiKit.label(("Enrolled in: " + ", ".join(act)) if not act.is_empty() else "You aren't enrolled in any course.", 18))
	if edu.has_method("gpa"):
		screen.add_child(UiKit.label("GPA %.2f" % float(edu.gpa()), 17, UiKit.MUTED))
	if edu.has_method("open_homework"):
		screen.add_child(UiKit.button("Do homework", func(): UI.close_panel(self); edu.open_homework.call_deferred(), act.is_empty()))
	if edu.has_method("open_registrar"):
		screen.add_child(UiKit.button("Registrar: enroll, majors, transcript", func(): UI.close_panel(self); edu.open_registrar.call_deferred()))


func _games() -> void:
	var life := get_node_or_null("/root/Life")
	for g in [["Minesweeper-ish (20 min)", 20, 8.0, "logic", 3.0], ["Online shooter (45 min)", 45, 22.0, "gaming", 10.0], ["City builder (60 min)", 60, 18.0, "logic", 6.0]]:
		var mins: int = g[1]
		var fun: float = g[2]
		var sk: String = g[3]
		var xp: float = g[4]
		screen.add_child(UiKit.button(str(g[0]), func():
			if life:
				life.clock.advance_minutes(mins)
				life.needs.change("fun", fun)
				life.needs.change("energy", -2.0)
				life.skills.add_xp(sk, xp)
				life.skills.add_xp("gaming", xp * 0.5)
			UI.notify("You play for %d minutes." % mins)))
