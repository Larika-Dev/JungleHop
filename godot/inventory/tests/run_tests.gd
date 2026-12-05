extends SceneTree
## Inventory, consumables, clothing, cooking, gifts, shops and the phone, headless.
##   godot --headless --path godot -s res://inventory/tests/run_tests.gd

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
	var inv = root.get_node("Inventory")
	var life = root.get_node("Life")
	var phone = root.get_node("Phone")
	var clock = root.get_node("GameClock")
	gs.player_profile = gs.default_profile()
	gs.player_profile.age = 22
	gs.in_game = true
	gs.game_started.emit()
	await process_frame
	await process_frame
	life.set_flag("age", 22)

	# --- catalog and new game
	ok(inv.items.size() >= 100, "catalog has %d items" % inv.items.size())
	ok(inv.has("phone") and inv.has("wallet") and inv.has("backpack"), "starts with phone, wallet, backpack")
	ok(inv.worn.has("top") and inv.worn.has("bottom") and inv.worn.has("shoes"), "starts dressed")
	ok(inv.capacity_kg() > inv.BASE_CARRY_KG, "backpack raises capacity (%.0f kg)" % inv.capacity_kg())
	ok(inv.storage().size() > 0, "starter groceries at home (%s)" % inv.home_storage_id())

	# --- eating changes needs; spoilage
	life.needs.set_value("hunger", 20.0)
	var h0: float = life.needs.get_value("hunger")
	var r: Dictionary = inv.use("granola_bar")
	ok(r.get("ok", false) and life.needs.get_value("hunger") > h0, "eating raises hunger (%.0f -> %.0f)" % [h0, life.needs.get_value("hunger")])
	inv.add("yogurt", 1)
	var y: Dictionary = {}
	for e in inv.carried:
		if e.id == "yogurt":
			y = e
	ok(not y.is_empty() and float(y.exp) > clock.total_minutes, "yogurt has an expiry")
	y.exp = clock.total_minutes - 1.0
	ok(inv.is_spoiled(y) and inv.freshness_text(y) == "Spoiled", "spoiled food is marked")
	ok(inv.discard_spoiled() >= 1 and not inv.has("yogurt"), "spoiled food can be tossed")

	# --- weight limit
	var before: float = inv.carry_kg()
	var n: int = inv.add("potatoes", 50)
	ok(n < 50 and inv.carry_kg() <= inv.capacity_kg() + 0.01, "bag refuses what doesn't fit (%d of 50 potatoes, %.1f kg)" % [n, inv.carry_kg()])
	inv.remove("potatoes", n)
	ok(absf(inv.carry_kg() - before) < 0.01, "remove restores weight")

	# --- storage moves keep freshness fair (fridge lasts longer)
	inv.add("milk", 1)
	var idx := -1
	for i in inv.carried.size():
		if inv.carried[i].id == "milk":
			idx = i
	var left_bag: float = float(inv.carried[idx].exp) - clock.total_minutes
	inv.move(idx, 1, "carried", inv.home_storage_id())
	var milk_home: Dictionary = {}
	for e in inv.storage():
		if e.id == "milk" and float(e.exp) - clock.total_minutes > left_bag * 2.5:
			milk_home = e
	ok(not milk_home.is_empty(), "fridge triples remaining shelf life")

	# --- alcohol is 21+ and makes you drunk
	gs.player_profile.age = 19
	inv.add("beer_6", 1, {"force": true})
	ok(inv.can_use("beer_6") != "", "under 21 can't drink")
	gs.player_profile.age = 25
	inv.use("beer_6")
	ok(float(inv.status.get("drunk", 0.0)) > 0.0 and life.get_flag("status.drunk", 0.0) > 0.0, "drinking sets drunk status")

	# --- clothing: outfit stats, formality, look, saved outfits
	var f0: float = inv.outfit_formality()
	var shirt: int = inv.add_clothing("dress_shirt", 2)
	var slacks: int = inv.add_clothing("slacks", 5)
	var shoes: int = inv.add_clothing("oxfords_shoes", 9)
	var blazer: int = inv.add_clothing("blazer", 1)
	for u in [shirt, slacks, shoes, blazer]:
		inv.wear(u)
	ok(inv.outfit_formality() > 0.85 and inv.outfit_formality() > f0, "suit is formal (%.2f > %.2f)" % [inv.outfit_formality(), f0])
	ok(inv.dress_word() == "formal", "dress word formal")
	ok(absf(float(life.body.outfit_quality) - inv.outfit_quality()) < 0.001, "Life outfit quality follows what you wear")
	ok(int(gs.player_profile.shirt_color) == 1 and int(gs.player_profile.pants_color) == 5, "profile colors follow the outfit")
	ok(str(gs.player_profile.outfit.top.mesh) == "oxford_white", "profile outfit carries garment meshes")
	ok(inv.save_outfit("Work"), "save outfit")
	inv.wear_outfit(0)
	ok(inv.outfit_formality() < 0.6, "wear the Everyday outfit again")
	inv.wear_outfit(inv.outfits.size() - 1)
	ok(inv.dress_word() == "formal", "and back to Work")
	ok(not inv.discard_clothing(shirt), "can't donate what you're wearing")

	# --- cooking
	inv.add("pasta", 1, {"to": inv.home_storage_id()})
	inv.add("pasta_sauce", 1, {"to": inv.home_storage_id()})
	var stat_ok := false
	for st in inv.recipe_status():
		if st.recipe.id == "pasta_marinara":
			stat_ok = true
	ok(stat_ok, "recipes listed")
	# has_kitchen needs home; fake it by teleporting place
	var home = root.get_node("Home")
	life.auto_place = false
	life.set_place({"id": home.building_id, "building_id": home.building_id, "room_id": home.room_id, "room_type": "apartment_bed"})
	ok(inv.is_at_home(), "at home when Life.place is the home building")
	var cooked: Dictionary = inv.cook("pasta_marinara")
	ok(cooked.get("ok", false), "cook pasta: %s" % str(cooked.get("message", cooked.get("reason", ""))))
	var meal := str(cooked.get("item", ""))
	ok(inv.count(meal) + inv.count(meal, inv.home_storage_id()) == 3, "3 servings of %s" % meal)
	ok(life.skills.xp("cooking") > 0.0, "cooking xp")

	# --- stores and prices
	var clothing := ""
	var grocery := ""
	var convenience := ""
	for b in root.get_node("CityData").buildings:
		var st: Dictionary = inv.store_for_building(str(b.id))
		if st.is_empty():
			continue
		if st.profile == "clothing_lux" and clothing == "":
			clothing = str(b.id)
		if st.profile == "grocery" and grocery == "":
			grocery = str(b.id)
		if st.profile == "convenience" and convenience == "":
			convenience = str(b.id)
	ok(clothing != "" and grocery != "" and convenience != "", "found boutique, grocery and convenience stores")
	var g: Dictionary = inv.store_for_building(grocery)
	var c: Dictionary = inv.store_for_building(convenience)
	ok(inv.price_at(c, "chips") > inv.price_at(g, "chips"), "convenience store costs more (%.2f vs %.2f)" % [inv.price_at(c, "chips"), inv.price_at(g, "chips")])
	clock.set_time(clock.day, 12, 0)
	life.money.cash = 100.0
	life.money.bank = 0.0
	var res: Dictionary = inv.buy(g, [{"id": "eggs", "qty": 2}, {"id": "chicken", "qty": 1}], "card")
	ok(not res.ok, "card declined with an empty account")
	res = inv.buy(g, [{"id": "eggs", "qty": 2}, {"id": "chicken", "qty": 1}], "cash")
	ok(res.ok and life.money.cash < 100.0 and inv.has("chicken"), "cash purchase: %s" % str(res.get("message", res.get("reason", ""))))
	clock.set_time(clock.day, 3, 0)
	ok(not inv.buy(g, [{"id": "eggs", "qty": 1}], "cash").ok, "grocery closed at 3 AM")
	ok(inv.buy(c, [{"id": "soda", "qty": 1}], "cash").ok, "convenience open at 3 AM")
	clock.set_time(clock.day, 13, 0)
	life.money.cash = 2000.0
	var boutique: Dictionary = inv.store_for_building(clothing)
	var wcount: int = inv.wardrobe.size()
	res = inv.buy(boutique, [{"id": "wool_coat", "qty": 1, "color": 9}], "cash")
	ok(res.ok and inv.wardrobe.size() == wcount + 1, "bought a coat into the wardrobe")
	var pv: Dictionary = inv.preview("cashmere", 0)
	ok(not pv.is_empty() and inv.wardrobe.size() == wcount + 2, "fitting room preview")
	inv.end_preview()
	ok(inv.wardrobe.size() == wcount + 1, "preview undone")
	life.money.bank = 500.0
	res = inv.buy(inv.online_store(), [{"id": "rice", "qty": 2}], "card")
	ok(res.ok and inv.deliveries.size() == 1, "online order placed")
	clock.advance_minutes(130)
	await process_frame
	ok(inv.deliveries.is_empty() and inv.count("rice", inv.home_storage_id()) >= 2, "delivery arrived at home")

	# --- gifts
	life.relationships.register_npc("npc_gift", {"name": "Gift Friend", "age": 22, "interests": ["sweet"]})
	life.relationships.meet("npc_gift")
	inv.add("cookie_box", 1)
	var f1: float = life.relationships.friendship("npc_gift")
	var gr: Dictionary = inv.give_gift("npc_gift", "cookie_box")
	ok(gr.ok and life.relationships.friendship("npc_gift") > f1 + 3.0, "gift matching an interest helps (%+.1f)" % (life.relationships.friendship("npc_gift") - f1))
	inv.add("roses", 1)
	var f2: float = life.relationships.friendship("npc_gift")
	inv.give_gift("npc_gift", "roses")
	ok(life.relationships.friendship("npc_gift") < f2, "roses to a new acquaintance backfire")

	# --- save / load roundtrip of inventory
	var snap: Dictionary = inv.save_data()
	inv.carried.clear()
	inv.wardrobe.clear()
	inv.load_data(JSON.parse_string(JSON.stringify(snap)))
	await process_frame
	ok(inv.has("chicken") and inv.wardrobe.size() == wcount + 1, "inventory survives a JSON roundtrip")
	ok(inv.items.has(meal), "homemade meal item restored")

	# ===================================================================== phone
	life.relationships.register_npc("npc_p", {"name": "Pat Phone", "age": 23, "traits": {"outgoing": 0.9, "kind": 0.8}})
	life.relationships.meet("npc_p")
	life.relationships.change("npc_p", 50.0, 0.0)
	life.relationships.add_flag("npc_p", "has_number")
	ok(phone.contacts().any(func(x): return x.id == "npc_p"), "contact appears once you have their number")
	ok(phone.contacts()[0].id == "mom", "Mom is a contact")
	var places: Array = phone.meet_places(Vector3.ZERO, 5)
	ok(places.size() == 5, "meet places near you")
	phone.rng.seed = 7
	var plan: Dictionary = phone.add_plan("npc_p", "hangout", places[0], clock.total_minutes + 60.0)
	ok(phone.upcoming_plans().size() == 1, "plan made")
	ok(phone.agenda(2).any(func(e): return e.kind == "plan"), "plan on the calendar")
	clock.advance_minutes(140)
	await process_frame
	ok(plan.status == "missed", "missing the plan marks it missed")
	ok(phone.thread("npc_p").messages.size() > 0, "they text you about it")
	var p2: Dictionary = phone.add_plan("npc_p", "date", places[0], clock.total_minutes + 5.0)
	p2.reliable = true
	var fr0: float = life.relationships.friendship("npc_p")
	var hr: Dictionary = phone.finish_hangout(p2, "talk")
	ok(hr.ok and life.relationships.friendship("npc_p") > fr0, "hanging out raises friendship")
	phone.text_npc("npc_p", "chat")
	ok(phone._pending_replies.size() >= 1, "texting queues a reply")
	clock.advance_minutes(24 * 60)
	await process_frame
	var last: Dictionary = phone.thread("npc_p").messages.back()
	ok(last.from == "them", "they replied: " + str(last.text))
	# Choices
	phone.send_message("npc_p", "Want to hang out?", {"kind": "invite", "choices": [{"label": "Yes", "accept": true}, {"label": "No", "accept": false}],
		"data": {"place": places[1], "start": clock.total_minutes + 120.0, "date": false}})
	var th: Dictionary = phone.thread("npc_p")
	phone.answer("npc_p", th.messages.size() - 1, 0)
	ok(phone.upcoming_plans().size() >= 1, "accepting an invite makes a plan")
	# Calls
	phone.start_call("mom")
	var call: Dictionary = phone.resolve_call()
	ok(call.state in ["connected", "no_answer"], "call resolves (%s)" % call.state)
	if call.state == "connected":
		ok(phone.call_topics().size() >= 2, "call topics")
		phone.call_topic("mom_chat")
		phone.call_topic("hang_up")
	ok(phone.call_log.size() >= 1 or call.state != "connected", "call logged")
	# Notifications, feed, waypoint, reminders
	phone.notify("bank", "Test", "body")
	ok(phone.unread_count("bank") >= 1, "notification unread")
	phone.mark_read("bank")
	ok(phone.unread_count("bank") == 0, "mark read")
	phone._generate_post()
	ok(phone.feed.size() > 0, "social feed")
	var mp: Dictionary = phone.make_post(0)
	ok(phone.posts_made == 1 and mp.has("likes"), "post")
	phone.set_waypoint(Vector3(10, 0, 10), "Test")
	ok(phone.has_waypoint(), "waypoint set")
	phone.add_reminder(clock.total_minutes + 2.0, "Ping")
	clock.advance_minutes(3)
	await process_frame
	ok(phone.notifications.any(func(x): return x.title == "Reminder"), "reminder fires")
	var psnap: Dictionary = phone.save_data()
	phone.threads.clear()
	phone.load_data(JSON.parse_string(JSON.stringify(psnap)))
	ok(phone.threads.has("npc_p") and phone.has_waypoint(), "phone survives a JSON roundtrip")

	# --- UI screens build without errors
	var ui = root.get_node("UI")
	for path in ["res://inventory/ui/inventory_panel.gd", "res://inventory/ui/wardrobe_panel.gd", "res://inventory/ui/kitchen_panel.gd"]:
		var cpanel: Control = load(path).new()
		ui.open_panel(cpanel)
		await process_frame
		ok(is_instance_valid(cpanel) and cpanel.get_child_count() > 0, "opens " + path.get_file())
		ui.close_all()
	var shop: Control = load("res://inventory/ui/shop_panel.gd").new()
	shop.store = boutique
	ui.open_panel(shop)
	await process_frame
	ok(shop.get_child_count() > 0, "opens shop_panel")
	ui.close_all()
	phone.open()
	await process_frame
	for app in ["home", "messages", "phone", "map", "jobs", "bank", "calendar", "missions", "social", "shop", "home_app", "settings", "notifications"]:
		phone._ui.show_app(app)
		await process_frame
		ok(phone._ui.screen.get_child_count() > 0, "phone app " + app)
	phone._ui.show_app("thread", "npc_p")
	await process_frame
	ok(phone._ui.screen.get_child_count() > 3, "phone thread view")
	phone._ui.show_app("plan", {"npc": "npc_p", "kind": "hangout", "via": "text"})
	await process_frame
	ok(phone._ui.screen.get_child_count() > 2, "phone plan picker")
	phone.close()
	await process_frame
	print("INVENTORY+PHONE TESTS: ", "OK" if failures == 0 else "%d failures" % failures)
	quit(1 if failures else 0)
