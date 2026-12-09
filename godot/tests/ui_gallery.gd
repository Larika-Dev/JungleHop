extends Node
## Screenshot gallery of every UI screen, fast: the 3D view is switched off and a still image is
## drawn behind the UI instead, so a full pass takes minutes, not hours, on a software renderer.
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path godot --rendering-driver vulkan \
##     res://tests/ui_gallery.tscn -- <outdir> [--bg=/path/to/backdrop.png] [--live] [shot names...]
## --live keeps the 3D world rendering (slow) instead of the still backdrop.

var out := "/tmp/ui_gallery"
var only: Array = []
var bg_path := ""
var live := false
var win_size := Vector2i(1920, 1080)
var shots := true
var report: FileAccess
var issue_count := 0


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func wait_s(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func want(n: String) -> bool:
	return only.is_empty() or only.has(n)


func snap(n: String, f: int = 12) -> void:
	await frames(f)
	_audit(n)
	if shots:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join(n + ".png"))
	await _audit_tabs(n)
	print("SHOT ", n)


func _audit(n: String) -> void:
	if OS.get_environment("PAGER_DEBUG") != "":
		for pg in get_tree().root.find_children("*", "Pager", true, false):
			if (pg as Control).is_visible_in_tree():
				var vis: Array = []
				for it in pg._items():
					if it.visible:
						vis.append(int(it.get_global_rect().end.y))
				report.store_line("  DBG pager %s bar %s vis %s pages %s list %s" % [pg.get_global_rect(), pg._bar.get_global_rect(), vis, pg._pages.size(), pg._list])
	var issues := UiAudit.audit(get_tree().root)
	issue_count += issues.size()
	report.store_line("== %s  (%d issues, %d texts checked)" % [n, issues.size(), UiAudit.checked])
	for i in issues:
		report.store_line("  " + i)
	report.flush()


## Every tab of every tab strip on screen gets audited too (sub-tabs of finances, settings...).
func _audit_tabs(n: String) -> void:
	var tcs: Array = []
	for tc in get_tree().root.find_children("*", "TabContainer", true, false):
		if (tc as TabContainer).is_visible_in_tree():
			tcs.append(tc)
	for tc in tcs:
		var t := tc as TabContainer
		if not is_instance_valid(t) or t.get_tab_count() >= 8:
			continue
		var was := t.current_tab
		for i in t.get_tab_count():
			if i == was:
				continue
			t.current_tab = i
			await frames(2)   # strict: a tab must look right within 2 frames of opening
			var tag := "%s [%s]" % [n, t.get_tab_title(i)]
			_audit(tag)
			if shots and only.size() > 0:
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(out.path_join(n + "-" + t.get_tab_title(i).to_lower().replace(" ", "-") + ".png"))
		if is_instance_valid(t):
			t.current_tab = was
			await frames(2)


func close() -> void:
	UI.close_all()
	get_tree().paused = false
	await frames(3)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ph := Node.new()
	get_tree().root.add_child.call_deferred(ph)
	await get_tree().process_frame
	get_tree().current_scene = ph
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bg="):
			bg_path = a.substr(5)
		elif a == "--live":
			live = true
		elif a.begins_with("--size="):
			var p := a.substr(7).split("x")
			win_size = Vector2i(int(p[0]), int(p[1]))
		elif a == "--noshot":
			shots = false
		elif out == "/tmp/ui_gallery" and not a.begins_with("-") and a.contains("/"):
			out = a
		else:
			only.append(a)
	DirAccess.make_dir_recursive_absolute(out)
	report = FileAccess.open(out.path_join("audit-%dx%d.txt" % [win_size.x, win_size.y]), FileAccess.WRITE)
	Settings.fullscreen = false
	Settings.apply()
	get_window().size = win_size
	get_tree().set_meta("shown_controls_hint", true)
	await _run()
	report.store_line("TOTAL ISSUES %d" % issue_count)
	report.close()
	print("UI GALLERY DONE, issues: ", issue_count, " viewport ", get_viewport().get_visible_rect().size)
	get_tree().quit()


func _backdrop() -> void:
	if live:
		return
	get_viewport().disable_3d = true
	var layer := CanvasLayer.new()
	layer.layer = -20
	var tr := TextureRect.new()
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	if bg_path != "" and FileAccess.file_exists(bg_path):
		tr.texture = ImageTexture.create_from_image(Image.load_from_file(bg_path))
	layer.add_child(tr)
	get_tree().root.add_child(layer)


func _run() -> void:
	if want("01-title"):
		var title: Node = load("res://ui/title_screen.tscn").instantiate()
		get_tree().root.add_child(title)
		await snap("01-title", 90)
		title.queue_free()
		await frames(2)
	if want("01b-creator"):
		var cc: Control = load("res://ui/character_creator.gd").new()
		UI.open_panel(cc)
		await snap("01b-creator", 30)
		await close()
	if only.size() == 1 and (only[0] == "01-title" or only[0] == "01b-creator"):
		return
	_backdrop()
	var prof: Dictionary = GameState.default_profile()
	prof["name"] = "Alex Rivera"
	prof["age"] = 21
	TitleScreen.start_new(prof)
	await wait_s(4.0)
	for i in 80:
		if NPCs.ready_state:
			break
		await wait_s(0.5)
	GameClock.paused = true
	GameClock.set_time(GameClock.day, 15, 30)
	Bank.direct_deposit(612.40, "Pamlico Coffee House", "", {"gross": 760.0, "tax": 147.6, "net": 612.4, "hours": 38.0, "period_start_day": 1, "period_end_day": 7})
	Bank.charge(6.25, "Buy a coffee at Pamlico Coffee House", "food")
	Bank.charge(48.0, "Buy groceries", "food")
	Bank.credit(30000.0, "Savings from home", "income")
	Inventory.add("chocolates", 2)
	Inventory.add("water_bottle", 1)
	UI.notify("Welcome to Cathedral Mount. Press P for your phone.")
	if want("02-hud"):
		await snap("02-hud", 30)
	if want("03-conversation"):
		var bodies: Array = NPCs.loaded_bodies()
		if bodies.size() > 0:
			Dialogue.open_conversation(bodies[0])
			await snap("03-conversation", 20)
		await close()
	if want("04-job-shift"):
		var hired := ""
		for jid in JobSystem.jobs:
			if str(JobSystem.jobs[jid].get("minigame", "")) == "barista_bar" and JobSystem.can_apply(jid) == "":
				var r: Dictionary = JobSystem.apply(jid)
				if r.get("ok", true):
					hired = jid
					break
		if hired != "":
			var win: Dictionary = JobSystem.shift_window(hired, GameClock.day)
			var d := GameClock.day
			while win.is_empty() and d < GameClock.day + 7:
				d += 1
				win = JobSystem.shift_window(hired, d)
			if win.has("start"):
				var m: int = int(win.start) + 10
				GameClock.set_time(m / 1440, (m % 1440) / 60, m % 60)
			JobSystem.start_shift(hired, true)
			await snap("04-job-shift", 40)
			JobSystem.end_shift()
		await close()
		GameClock.set_time(GameClock.day, 15, 30)
	if want("04b-job-board"):
		var jb: Control = load("res://jobs/ui/job_board.gd").new()
		UI.open_panel(jb)
		await snap("04b-job-board", 20)
		await close()
	if want("06-atm-screen"):
		var s: Control = load("res://economy/ui/atm_screen.gd").new()
		UI.open_panel(s)
		UI.center(s)
		Bank.set_pin("1234")
		await frames(5)
		s._go("menu")
		await snap("06-atm-screen", 20)
		await close()
	if want("06b-teller"):
		var tp: Control = load("res://economy/ui/teller_panel.gd").new()
		UI.open_panel(tp)
		await snap("06b-teller", 20)
		await close()
	if want("08-finances"):
		Bank.open_finances()
		await snap("08-finances", 20)
		await close()
	if want("08b-properties"):
		Property.open_properties()
		await snap("08b-properties", 20)
		await close()
	if want("12-phone"):
		Phone.open()
		await snap("12-phone", 20)
		for app in ["messages", "contacts", "jobs", "bank", "map"]:
			if want("12-phone-" + app) or only.is_empty():
				if Phone._ui and Phone._ui.has_method("show_app"):
					Phone._ui.show_app(app)
					await snap("12-phone-" + app, 12)
		await close()
		Phone._ui = null
	if want("13-inventory"):
		Inventory.open_inventory()
		await snap("13-inventory", 20)
		await close()
	if want("13b-shop"):
		var stores: Dictionary = Inventory.store_profiles
		for k in stores:
			var st = stores[k]
			if st is Dictionary:
				Inventory.open_shop(st)
				break
		await snap("13b-shop", 20)
		await close()
	if want("13c-wardrobe"):
		Inventory.open_wardrobe()
		await snap("13c-wardrobe", 20)
		await close()
	for tab in ["Map", "Stats", "Finances", "Inventory", "Vehicles", "Properties", "Jobs", "Missions", "People", "Settings", "Game"]:
		var n: String = "14-pause-" + str(tab).to_lower()
		if want(n) or (want("14-pause") and only.size() > 0):
			var pm: Control = load("res://ui/pause_menu.gd").new()
			pm.start_tab = tab
			UI.open_panel(pm, true)
			await snap(n, 20)
			await close()
	if want("15-map"):
		UI.open_map()
		await snap("15-map", 20)
		await close()
	if want("16-mission"):
		var av: Array = Missions.available()
		if av.size() > 0:
			var mid = av[0].get("id", "")
			Missions.accept(str(mid))
			Missions.track(str(mid))
		await frames(10)
		if want("16a-mission-hud"):
			await snap("16a-mission-hud", 20)
		Missions.open_journal()
		await snap("16-mission", 20)
		await close()
	if want("17-life-menu"):
		UI.open_life_menu()
		await snap("17-life-menu", 20)
		await close()
	if want("17b-people"):
		UI.open_people()
		await snap("17b-people", 20)
		await close()
	if want("17c-action-menu"):
		var bodies2: Array = NPCs.loaded_bodies()
		if bodies2.size() > 0:
			var it = bodies2[0].get_node_or_null("Interactable")
			if it == null:
				for ch in bodies2[0].find_children("*", "Interactable", true, false):
					it = ch
					break
			if it:
				UI.open_action_menu(it, GameState.get_player())
				await snap("17c-action-menu", 20)
		await close()
	if want("18-settings"):
		UI.open_panel(load("res://ui/settings_menu.gd").new())
		await snap("18-settings", 20)
		await close()
	if want("19-homework"):
		Education.open_registrar()
		await snap("19-homework", 20)
		await close()
	if want("20-police"):
		Law.commit("robbery", {"success": true, "witnesses": [{"id": "officer_test", "kind": "police", "distance": 5.0, "sees": true}]})
		GameClock.paused = false
		await wait_s(2.0)
		GameClock.paused = true
		await snap("20-police", 20)
		await close()

	await _extras()


func _open(n: String, c: Control, f: int = 20) -> void:
	if not want(n) or c == null:
		return
	UI.open_panel(c)
	await snap(n, f)
	await close()


func _extras() -> void:
	# Phone: every app.
	if want("12-phone-all"):
		Phone.open()
		await frames(10)
		for a in PhoneApps.APPS:
			if Phone._ui and Phone._ui.has_method("show_app"):
				Phone._ui.show_app(str(a[0]))
				await snap("12-phone-" + str(a[0]), 10)
		for a in ["notifications", "new_message", "calendar_add", "school", "police"]:
			if Phone._ui:
				Phone._ui.show_app(a)
				await snap("12-phone-" + a, 10)
		await close()
		Phone._ui = null
	for t in ["catalog", "mine", "degrees", "transcript", "loans"]:
		if want("19b-registrar-" + t):
			Education.open_registrar(t)
			await snap("19b-registrar-" + t, 16)
			await close()
	if want("19c-homework"):
		Education.open_homework()
		await snap("19c-homework", 16)
		await close()
	if want("19d-cert-exams"):
		Education.open_cert_exams()
		await snap("19d-cert-exams", 16)
		await close()
	if want("21-tv"):
		Interactions.open_tv()
		await snap("21-tv", 20)
		await close()
	if want("21b-computer"):
		Interactions.open_computer()
		await snap("21b-computer", 20)
		await close()
	var dp: Control = load("res://vehicles/ui/dealer_panel.gd").new()
	dp.set("focus_model", "")
	await _open("22-dealer", dp)
	await _open("22b-garage", Vehicles.make_garage_panel())
	await _open("23-record", load("res://crime/ui/record_panel.gd").new())
	var tk: Control = load("res://crime/ui/ticket_panel.gd").new()
	tk.setup(null, {"violations": ["speeding", "running_red_light"]})
	await _open("23b-ticket", tk)
	var pid := ""
	for k in Property.holdings:
		pid = str(k)
		break
	if pid != "":
		var sp: Control = load("res://economy/ui/safe_panel.gd").new()
		sp.set("pid", pid)
		await _open("24-safe", sp)
		var fs: Control = load("res://economy/ui/furniture_shop.gd").new()
		fs.set("pid", pid)
		await _open("24b-furniture-shop", fs)
	if want("25-kitchen"):
		Inventory.open_kitchen()
		await snap("25-kitchen", 20)
		await close()
	if want("25b-gift"):
		var b3: Array = NPCs.loaded_bodies()
		if b3.size() > 0:
			Inventory.open_gift_picker(str(b3[0].get("npc_id") if b3[0].get("npc_id") != null else ""))
			await snap("25b-gift", 20)
		await close()
	for jid in JobSystem.jobs:
		var ap: Control = load("res://jobs/ui/application_panel.gd").new().for_job(str(jid))
		await _open("26-application", ap)
		break
	if want("27-darts"):
		Activities.open_throw_game("darts", 5.0)
		await snap("27-darts", 20)
		await close()
	if want("27b-workout"):
		Activities.open_workout()
		await snap("27b-workout", 20)
		await close()
	if want("28-save-slots"):
		var ss = load("res://ui/save_slots.gd")
		if ss:
			ss.open_as_panel(true)
			await snap("28-save-slots", 20)
		await close()
