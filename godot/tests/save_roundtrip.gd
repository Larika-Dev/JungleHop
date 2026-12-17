extends SceneTree
## Saves a game with state in every system, scrambles it, loads, and checks it came back.
##   godot --headless --path godot -s res://tests/save_roundtrip.gd

var failures := 0


func check(cond: bool, what: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + what)
	if not cond:
		failures += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	await process_frame
	var r := root
	var gs = r.get_node("GameState")
	var life = r.get_node("Life")
	var edu = r.get_node("Education")
	var js = r.get_node("JobSystem")
	var law = r.get_node("Law")
	var dlg = r.get_node("Dialogue")
	var GameClock = r.get_node("GameClock")
	gs.player_profile = gs.default_profile()
	gs.game_started.emit()
	await process_frame
	await process_frame
	# State
	life.money.cash = 777.0
	for n in life.needs.ids():
		life.needs.set_value(n, 60.0)
	life.needs.set_value("hunger", 33.0)
	life.relationships.register_npc("npc_42", {"name": "Test Person"})
	life.relationships.change("npc_42", 25.0, 0.0) if life.relationships.has_method("change") else null
	var f0: float = float(life.relationships.get_rel("npc_42").get("friendship", 0.0))
	edu.free_mode = true
	edu.enroll("CHEM 101")
	var hired := ""
	for b in js.employer_buildings():
		for jid in js.jobs_at_building(b):
			if js.can_apply(jid) == "":
				js.apply(jid)
				hired = jid
				break
		if hired != "":
			break
	law.commit("littering", {"success": true})
	var rec0 := str(law.record.to_save()) if law.get("record") and law.record.has_method("to_save") else str(law.save_data())
	dlg.set_personality("npc_42", dlg.personality_ids()[3])
	# A partner moves in
	var npcs = r.get_node("NPCs")
	npcs.ensure_ready()   # --script runs skip the background generation
	while not npcs.ready_state:
		await process_frame
	var home0 = r.get_node("Home")
	var partner: String = str(npcs.population[123].npc_id)
	await process_frame
	home0.add_to_household(partner)
	await process_frame
	check(str(npcs.get_record(partner).home) == home0.building_id, "partner's home is now yours")
	# Rent lives in Bank bills ("rent:<unit>") once the Property autoload runs the lease.
	var prop = r.get_node_or_null("Property")
	var bank = r.get_node_or_null("Bank")
	if prop and bank and str(prop.home_pid) != "" and bank.bills.has("rent:" + str(prop.home_pid)):
		var full: float = float(prop.holdings[prop.home_pid].weekly_rent)
		var amt: float = float(bank.bills["rent:" + str(prop.home_pid)].amount)
		check(is_equal_approx(amt, snappedf(full / 2.0, 0.01)), "rent split (%.2f of %.2f)" % [amt, full])
	elif life.money.bills.has("rent"):
		check(is_equal_approx(float(life.money.bills.rent.amount), home0.WEEKLY_RENT / 2.0), "rent split (%.2f)" % float(life.money.bills.rent.amount))
	else:
		print("NOTE  no rent bill to split (home is not a lease)")
	GameClock.set_time(3, 14, 25)
	print("NOTE  energy at save ", life.needs.get_value("energy"))
	check(gs.save_game(7), "saved")
	# Scramble
	life.money.cash = 1.0
	life.needs.set_value("hunger", 90.0)
	edu.drop("CHEM 101")
	if hired != "":
		js.quit(hired)
	dlg.set_personality("npc_42", dlg.personality_ids()[5])
	GameClock.set_time(9, 1, 0)
	# Load
	life.passed_out.connect(func(): print("NOTE  passed out at ", GameClock.time_string()))
	GameClock.time_set.connect(func(t): print("NOTE  time_set ", t))
	var d: Dictionary = gs.load_game(7)
	print("NOTE  right after load ", GameClock.time_string(), " hunger ", life.needs.get_value("hunger"))
	await process_frame
	check(not d.is_empty(), "loaded")
	check(is_equal_approx(life.money.cash, 777.0), "cash restored (%.2f)" % life.money.cash)
	check(absf(life.needs.get_value("hunger") - 33.0) < 1.0, "hunger restored (%.1f)" % life.needs.get_value("hunger"))
	check(is_equal_approx(float(life.relationships.get_rel("npc_42").get("friendship", 0.0)), f0), "relationship restored")
	check(edu.status("CHEM 101") == "enrolled", "enrollment restored (%s)" % edu.status("CHEM 101"))
	check(hired == "" or js.is_employed(hired), "job restored (%s)" % hired)
	var rec1 := str(law.record.to_save()) if law.get("record") and law.record.has_method("to_save") else str(law.save_data())
	check(rec0 == rec1, "criminal record restored")
	check(dlg.get_personality_id("npc_42") == dlg.personality_ids()[3], "personality override restored")
	var home = r.get_node("Home")
	check(home.room_id != "", "home assigned on new game (%s)" % home.room_id)
	var prop1 = r.get_node_or_null("Property")
	var bank1 = r.get_node_or_null("Bank")
	var has_rent: bool = life.money.bills.has("rent") or (prop1 != null and bank1 != null and bank1.bills.has("rent:" + str(prop1.home_pid)))
	check(has_rent, "weekly rent bill")
	check(home.household.has(partner), "household restored")
	check(GameClock.day == 3 and GameClock.hour == 14, "clock restored (%s day %d)" % [GameClock.time_string(), GameClock.day])
	print("SAVE ROUNDTRIP: ", "OK" if failures == 0 else "%d failures" % failures)
	quit(1 if failures else 0)
