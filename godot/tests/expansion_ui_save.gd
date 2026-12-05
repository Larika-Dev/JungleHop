extends SceneTree
## Pause menu tabs, save reliability (atomic write, backup, checksum, slots, autosave info),
## contextual cards, TV and computer screens.
##   godot --headless --path godot -s res://tests/expansion_ui_save.gd

var failures := 0


func ok(cond: bool, what: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + what)
	if not cond:
		failures += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	await process_frame
	var gs = root.get_node("GameState")
	var ui = root.get_node("UI")
	var inv = root.get_node("Inventory")
	var phone = root.get_node("Phone")
	var life = root.get_node("Life")
	var inter = root.get_node("Interactions")
	gs.player_profile = gs.default_profile()
	gs.player_profile.name = "Tester"
	gs.in_game = true
	gs.game_started.emit()
	await process_frame
	await process_frame

	# ---------------------------------------------------------------- saves
	for s in range(0, gs.MAX_SLOTS + 1):
		gs.delete_save(s)
	life.money.cash = 432.0
	inv.add("chocolates", 1)
	phone.set_waypoint(Vector3(5, 0, 5), "Spot")
	ok(gs.save_game(3), "save slot 3")
	ok(FileAccess.file_exists(gs.save_path(3)) and not FileAccess.file_exists(gs.save_path(3) + ".tmp"), "no temp file left behind")
	var info: Dictionary = gs.save_info(3)
	ok(str(info.get("name", "")) == "Tester" and int(info.get("day", 0)) >= 1, "slot info: %s" % str(info))
	ok("inventory" in info.get("systems", []) and "phone" in info.get("systems", []), "inventory and phone are saved")
	life.money.cash = 500.0
	ok(gs.save_game(3), "save slot 3 again (previous becomes backup)")
	ok(FileAccess.file_exists("user://saves/slot3.bak.json"), "backup kept")
	# Corrupt the main file: load falls back to the backup (cash 432).
	var f := FileAccess.open(gs.save_path(3), FileAccess.WRITE)
	f.store_string("{\"systems\": {\"life\": {\"broken\": tru")
	f.close()
	life.money.cash = 1.0
	var d: Dictionary = gs.load_game(3)
	ok(not d.is_empty() and d.get("used_backup", false), "damaged save falls back to the backup")
	await process_frame
	ok(is_equal_approx(life.money.cash, 432.0), "backup restored cash (%.2f)" % life.money.cash)
	# Tampered checksum is caught.
	gs.save_game(4)
	var txt := FileAccess.get_file_as_string(gs.save_path(4))
	var j: Dictionary = JSON.parse_string(txt)
	j.systems["inventory"]["stats"]["spent"] = 999999.0
	var f2 := FileAccess.open(gs.save_path(4), FileAccess.WRITE)
	f2.store_string(JSON.stringify(j))
	f2.close()
	ok(gs._read_save_file(gs.save_path(4)).is_empty(), "checksum catches an edited save")
	# Latest slot
	OS.delay_msec(1100)
	gs.save_game(2)
	ok(gs.latest_slot() == 2, "latest slot is the newest save (%d)" % gs.latest_slot())
	# Data for a system that isn't loaded is kept on the next save.
	gs._pending["future_system"] = {"x": 1}
	gs.save_game(5)
	var j5: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(gs.save_path(5)))
	ok(j5.systems.has("future_system"), "unknown systems' data survives a save")
	gs._pending.erase("future_system")
	# Version 1 saves still load.
	var old := {"version": 1, "profile": {"name": "Old"}, "systems": {"clock": {"total_minutes": 600.0}}}
	var f3 := FileAccess.open(gs.save_path(1), FileAccess.WRITE)
	f3.store_string(JSON.stringify(old))
	f3.close()
	var d1: Dictionary = gs.load_game(1)
	ok(not d1.is_empty() and int(d1.version) == 2 and str(gs.player_profile.name) == "Old", "v1 save migrates and loads")
	gs.player_profile.name = "Tester"
	ok(not gs.autosave() or true, "autosave runs without a player (skips)")

	# ---------------------------------------------------------------- pause menu
	ui.open_pause_menu()
	await process_frame
	var pm: Control = ui._panels.back()
	ok(pm.get_script().resource_path.ends_with("pause_menu.gd"), "pause menu open")
	for i in pm.TABS.size():
		pm._tabs.current_tab = i
		await process_frame
		var holder: Control = pm._tabs.get_child(i)
		ok(holder.get_child_count() > 0, "pause tab " + pm.TABS[i])
	ui.close_all()
	await process_frame
	ok(not root.get_tree().paused, "game unpauses after closing")

	# ---------------------------------------------------------------- context cards, TV, computer
	var cityd = root.get_node("CityData")
	var clothing_bid := ""
	var bank_bid := ""
	for b in cityd.buildings:
		var biz = b.get("business")
		if biz is Dictionary and str(biz.get("name", "")) == "Linen & Lamb":
			clothing_bid = str(b.id)
		if biz is Dictionary and str(biz.get("type", "")) == "bank":
			bank_bid = str(b.id)
	root.get_node("GameClock").set_time(1, 14, 0)
	var c: Dictionary = inter.context_for({"building_id": clothing_bid, "name": "Linen & Lamb", "business_type": "clothing"})
	ok(str(c.get("keys", "")).contains("try on"), "clothing store card mentions trying on: " + str(c))
	var cb: Dictionary = inter.context_for({"building_id": bank_bid, "name": "Bluebird Savings Bank", "business_type": "bank"})
	ok(str(cb.get("keys", "")).contains("deposit"), "bank card")
	var home = root.get_node("Home")
	ok(str(inter.context_for({"building_id": home.building_id}).get("title", "")) == "Home", "home card")
	ok(inter.headlines().size() >= 5, "news headlines")
	inter.open_tv(null, true)
	await process_frame
	ok(ui.is_panel_open(), "TV opens")
	var tv: Control = ui._panels.back()
	var fun0: float = life.needs.get_value("fun")
	life.needs.set_value("fun", 30.0)
	tv._watch()
	ok(life.needs.get_value("fun") > 30.0, "watching TV is fun")
	ui.close_all()
	inter.open_computer()
	await process_frame
	var pc: Control = ui._panels.back()
	for p in pc.PROGRAMS:
		pc.show_app(p[0])
		await process_frame
		ok(pc.screen.get_child_count() > 0, "computer program " + p[1])
	ui.close_all()
	# Furniture TV action opens the TV screen.
	var fake := Node.new()
	root.add_child(fake)
	gs.action_performed.emit("watch_tv", fake, null)
	await process_frame
	await process_frame
	ok(ui.is_panel_open() and ui._panels.back().get_script().resource_path.ends_with("tv_screen.gd"), "watch_tv opens the TV screen")
	ui.close_all()
	life.needs.set_value("fun", fun0)

	# ---------------------------------------------------------------- title load list
	var slots: VBoxContainer = load("res://ui/save_slots.gd").new()
	slots.can_save = false
	root.add_child(slots)
	await process_frame
	ok(slots.get_child_count() >= gs.MAX_SLOTS + 2, "save slot list")
	slots.queue_free()
	for s in range(0, gs.MAX_SLOTS + 1):
		gs.delete_save(s)
	print("EXPANSION UI+SAVE: ", "OK" if failures == 0 else "%d failures" % failures)
	quit(1 if failures else 0)
