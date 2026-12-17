extends Node
## Screenshots of a date played out in the city (v1.10): the NPC in front of you, a few rounds,
## the goodbye. Also checks the conversation "hang out now" path starts an outing.
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path godot res://tests/outing_shots.tscn -- <outdir>

var out := "/tmp/outing"
var p: Node3D
var fails := 0


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func wait_s(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func snap(name: String, n: int = 25) -> void:
	await frames(n)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("SHOT ", name)


func check(c: bool, what: String) -> void:
	print(("PASS  " if c else "FAIL  ") + what)
	if not c:
		fails += 1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ph := Node.new()
	get_tree().root.add_child.call_deferred(ph)
	await get_tree().process_frame
	get_tree().current_scene = ph
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	Settings.fullscreen = false
	Settings.apply()
	get_window().size = Vector2i(1600, 900)
	get_tree().set_meta("shown_controls_hint", true)
	await _run()
	print("OUTING SHOTS: ", "OK" if fails == 0 else "%d failures" % fails)
	get_tree().quit(0 if fails == 0 else 1)


func _run() -> void:
	var prof: Dictionary = GameState.default_profile()
	prof["name"] = "Alex Rivera"
	prof["age"] = 21
	TitleScreen.start_new(prof)
	await wait_s(4.0)
	p = GameState.get_player()
	for i in 80:
		if NPCs.ready_state:
			break
		await wait_s(0.5)
	GameClock.set_time(GameClock.day, 17, 30)
	GameClock.paused = true
	# A café to meet at, and someone to meet.
	var places: Array = Phone.meet_places(Vector3.ZERO, 30)
	var cafe: Dictionary = places[0]
	for pl in places:
		if str(pl.type) == "cafe":
			cafe = pl
			break
	var rec: Dictionary = {}
	for r in NPCs.sim.population:
		if int(r.get("age", 0)) >= 20 and int(r.get("age", 0)) <= 26 and str(r.get("sex", "")) == "female":
			rec = r
			break
	var id := str(rec.get("npc_id", ""))
	print("date with ", id, " ", rec.get("first", ""), " at ", cafe.name, " likes ", rec.get("interests", []))
	Life.relationships.register_npc(id, {"name": str(rec.get("first", "")), "interests": rec.get("interests", []), "traits": rec.get("traits", {})})
	Life.relationships.change(id, 40.0, 25.0)
	Life.relationships.add_flag(id, "dating")
	# Stand outside the café, looking along the facade.
	var a: Array = cafe.pos
	var door := Vector3(float(a[0]), 0.0, float(a[2]))
	var center := CityData.building_transform(str(cafe.building_id)).origin
	var to_b := center - door
	to_b.y = 0.0
	var look := to_b.normalized().rotated(Vector3.UP, PI * 0.5)
	var stand_at := door - to_b.normalized() * 2.5
	var y: float = GameState.world.ground_height(Vector3(stand_at.x, 80.0, stand_at.z)) + 0.1
	p.flying = false
	p.teleport(Vector3(stand_at.x, y, stand_at.z), atan2(-look.x, -look.z) + 0.5)
	p._set_view(false)
	p._pitch = -0.05
	await wait_s(3.0)
	var venue := {"name": str(cafe.name), "type": str(cafe.type), "building_id": str(cafe.building_id), "pos": cafe.pos}
	var d := OutingDirector.begin(id, "date", venue)
	check(d != null and d.actor != null, "the date shows up in person")
	check(d.panel != null, "the date screen opens")
	await wait_s(2.0)
	await snap("01-date-start", 40)
	# Play a few rounds: ask, the café's coffee, a liked topic if one shows.
	d.panel._pick("ask")
	await snap("02-date-ask", 10)
	d.panel._pick("venue")
	var liked := ""
	for o in d.session.options:
		if o.kind == "topic" and str(o.topic) in d.session.interests:
			liked = o.id
	d.panel._pick(liked if liked != "" else d.session.options[0].id)
	await snap("03-date-topic", 10)
	while not d.session.is_over():
		d.panel._pick("compliment" if d.session.options.any(func(o): return o.id == "compliment") and d.session.used.get("compliment", 0) < 1 else d.session.options[0].id)
	await snap("04-date-goodbye", 10)
	d.panel._pick("end:kiss")
	await snap("05-date-result", 10)
	check(Life.relationships.known_topics(id).size() > 0, "learned something about them")
	d.close()
	await wait_s(1.5)
	check(UI._panels.is_empty(), "screen closes")
	await snap("06-walks-off", 30)
	await wait_s(10.0)
	check(OutingDirector.active() == null, "outing cleaned up")
	# The in-person path: ask a friend to hang out right now.
	var id2 := ""
	for r in NPCs.sim.population:
		if str(r.get("npc_id", "")) != id and int(r.get("age", 0)) >= 20:
			id2 = str(r.get("npc_id", ""))
			break
	Life.relationships.change(id2, 45.0, 0.0)
	var panel: Control = Dialogue.open_conversation(id2, {"stage": "friend", "accept": true})
	await frames(5)
	Dialogue._convos[id2].options = Dialogue.available_options(id2, {"stage": "friend"})
	var st: Dictionary = Dialogue.choose(id2, "hang_out_now")
	check(st.has("outing"), "friend says yes to hanging out now")
	await snap("07-hang-out-now", 10)
	panel._start_outing(st.outing)
	UI.close_panel(panel)
	await frames(5)
	var d2 := OutingDirector.active()
	check(d2 != null and d2.session.kind == "hangout", "hangout starts from the conversation")
	await snap("08-hangout", 30)
