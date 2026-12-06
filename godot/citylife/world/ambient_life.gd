## How the NPCs near the player behave, on top of where their routines put them:
##   - people eating, in class, studying, at the bar, on a date, at the movies or
##     at a concert sit down on real furniture when there is a free seat;
##   - people at the same place chat in pairs (gestures and speech bubbles about
##     the weather, the game, classes, work), friends wave as they pass;
##   - event crowds face the busker, rally or stage, cheer at the game;
##   - everyone reacts to the player by what they remember: a warm hello by
##     name, a nod, a wary look or "stay away from me"; bumping into someone or
##     standing in their face gets a reaction and is remembered; when the player
##     is wanted, people get nervous and back away.
## Runs after NpcStreamer each frame so its seat positions win.
class_name AmbientLife
extends Node3D

const SIT_ACTS := ["eat", "class", "study", "leisure", "date", "cinema", "event_concert", "game", "jobhunt"]
const CHAT_ACTS := ["eat", "leisure", "party", "park", "date", "visit", "event_food_truck", "tailgate", "market", "game", "study", "home", "class"]
const GREET_RADIUS := 4.5
const SMALL_TALK := {
	"any": ["How's your week going?", "Did you see that?", "I can't believe it's already %s.", "We should get lunch sometime.",
		"I need more coffee.", "Have you tried %s?", "My landlord still hasn't fixed the sink.", "Long day.", "Ha! No way."],
	"rain": ["This rain, huh?", "Forgot my umbrella again.", "It's pouring out there."],
	"hot": ["It's way too hot today.", "I'm melting."],
	"cold": ["It's freezing!", "Should've brought a heavier coat."],
	"student": ["Did you finish the problem set?", "I have a midterm Thursday.", "That lecture was so long.", "Are you going to the party Friday?"],
	"worker": ["Work was rough today.", "My boss wants it all by Friday.", "Can't wait for the weekend."],
	"game": ["Go Pitch Soles!", "Earl University doesn't stand a chance!", "Billram! Billram!"],
	"party": ["This song!", "Who invited that guy?", "Grab me a drink?"],
}

var _seated := {}        # npc index -> {pos, rot, piece}
var _taken := {}         # furniture placement index -> npc index
var _chats := {}         # npc index -> partner index
var _chat_until := {}
var _greeted := {}       # npc index -> real time last greeted
var _bubbles := {}       # npc index -> Label3D
var _bubble_global := 0.0
var _tick := 0.0
var _bump_cool := {}
var _cl: Node
var _npcs: Node


func _ready() -> void:
	process_priority = 50
	_cl = get_node_or_null("/root/CityLife")
	_npcs = get_node_or_null("/root/NPCs")
	if _npcs and _npcs.has_signal("npc_unloaded"):
		_npcs.npc_unloaded.connect(_on_unloaded)


func _streamer() -> NpcStreamer:
	return _npcs.streamer if _npcs and _npcs.get("streamer") else null


func _process(delta: float) -> void:
	var st := _streamer()
	if st == null or _cl == null or _cl.routines == null:
		return
	_bubble_global -= delta
	_tick -= delta
	var think := _tick <= 0.0
	if think:
		_tick = 0.4
	var player := _player()
	var ppos := player.global_position if player else Vector3.INF
	var wanted := _wanted()
	var sim: NpcSimulation = _npcs.sim
	for i in st.loaded:
		var body: NpcBody = st.loaded[i]
		if body == null or not is_instance_valid(body) or body.has_meta("talking"):
			continue
		var at_place := sim.state[i] == NpcSimulation.AT_PLACE
		var act := sim.activity_of(i) if at_place else ""
		# Seats
		if _seated.has(i):
			if not at_place or not (act in SIT_ACTS) or wanted >= 2:
				_stand(i, body)
			else:
				var s: Dictionary = _seated[i]
				body.global_position = s.pos
				body.rotation.y = s.rot
		elif think and at_place and act in SIT_ACTS and body.lod < 2:
			_try_sit(i, body)
		# Events: face the action
		if at_place and act.begins_with("event_"):
			_event_pose(i, body, act)
		elif at_place and act == "game":
			body.set_pose("cheer" if hash([i, int(Time.get_ticks_msec() / 4000)]) % 3 == 0 else "")
		# Chats
		if think:
			_update_chat(i, body, at_place, act)
		# Player reactions
		if player and ppos.distance_squared_to(body.global_position) < 100.0:
			_react_to_player(i, body, player, ppos, wanted, delta, at_place)
		elif not _seated.has(i) and not _chats.has(i) and not act.begins_with("event_") and body.pose in ["wave", "listen"]:
			body.set_pose("")
	if think:
		_cleanup_bubbles()


func _player() -> Node3D:
	var gs := get_node_or_null("/root/GameState")
	return gs.get_player() if gs else null


func _wanted() -> int:
	var law := get_node_or_null("/root/Law")
	return int(law.wanted()) if law and law.has_method("wanted") else 0


func _npc_id(i: int) -> String:
	return str(_npcs.population[i].npc_id)


# ----------------------------------------------------------------------------- sitting

func _try_sit(i: int, body: NpcBody) -> void:
	var fm := get_node_or_null("/root/Furniture")
	if fm == null or not fm.has_method("placements_near"):
		return
	var spots: Array = fm.placements_near(body.global_position, 6.0, "sit")
	var best := {}
	var bd := INF
	for sp in spots:
		var p: Vector3 = sp.position
		if absf(p.y - body.global_position.y) > 1.2:
			continue    # another floor
		var seats: Array = fm.model(int(sp.model_id)).get("seats", [[0.0, 0.45, 0.0]])
		var rot: float = float(sp.rot_y)
		for k in seats.size():
			var key := "%d:%d" % [sp.index, k]
			if _taken.has(key):
				continue
			var sl: Array = seats[k]
			var local := Vector3(float(sl[0]), 0.0, float(sl[2]))
			var wp := p + local.rotated(Vector3.UP, rot)
			var dd := wp.distance_squared_to(body.global_position)
			if dd < bd:
				bd = dd
				best = {"key": key, "pos": wp, "rot": rot}
	if best.is_empty():
		return
	_taken[best.key] = i
	# Seats face the piece's +Z; NPC bodies face -Z.
	_seated[i] = {"pos": best.pos, "rot": float(best.rot) + PI, "piece": best.key}
	body.set_pose("sit")


func _stand(i: int, body: NpcBody) -> void:
	var s: Dictionary = _seated[i]
	_taken.erase(s.piece)
	_seated.erase(i)
	if body.pose == "sit":
		body.set_pose("")


func _on_unloaded(i: int) -> void:
	if _seated.has(i):
		_taken.erase(_seated[i].piece)
		_seated.erase(i)
	var partner = _chats.get(i)
	_chats.erase(i)
	if partner != null:
		_chats.erase(partner)
	if _bubbles.has(i):
		var b: Label3D = _bubbles[i]
		if is_instance_valid(b): b.queue_free()
		_bubbles.erase(i)


# ----------------------------------------------------------------------------- events

func _event_pose(i: int, body: NpcBody, act: String) -> void:
	var e: Dictionary = _cl.events.event_of(i)
	if e.is_empty():
		return
	var c: Vector3 = e.center
	if i == int(e.get("performer", -1)):
		body.set_pose("guitar")
		return
	if not _seated.has(i):
		body.face_toward(c)
		match act:
			"event_rally": body.set_pose("cheer" if (hash([i, int(Time.get_ticks_msec() / 3000)]) % 4 == 0) else "listen")
			"event_busker", "event_concert": body.set_pose("listen")
			"event_fire_alarm": body.set_pose("phone" if i % 3 == 0 else "")
			_: pass


# ----------------------------------------------------------------------------- NPC to NPC

func _update_chat(i: int, body: NpcBody, at_place: bool, act: String) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if _chats.has(i):
		var j: int = _chats[i]
		var st := _streamer()
		var other: NpcBody = st.loaded.get(j) if st else null
		if not at_place or other == null or now > float(_chat_until.get(i, 0.0)) or other.global_position.distance_to(body.global_position) > 4.0:
			_end_chat(i)
			return
		if not _seated.has(i):
			body.face_toward(other.global_position)
		# Take turns talking.
		var turn := int(now / 3.5) % 2 == (0 if i < j else 1)
		body.set_pose("talk" if turn else "listen")
		if turn and randf() < 0.05:
			_say(i, body, _small_talk(i, act), 3.0)
		return
	if not at_place or not (act in CHAT_ACTS) or body.lod >= 2:
		return
	if hash([i, int(now / 20.0)]) % 4 != 0:
		return
	var st2 := _streamer()
	for j in st2.loaded:
		if j == i or _chats.has(j):
			continue
		var ob: NpcBody = st2.loaded[j]
		if ob == null or ob.global_position.distance_to(body.global_position) > 3.2:
			continue
		if _npcs.sim.state[j] != NpcSimulation.AT_PLACE:
			continue
		var social: Dictionary = _npcs.population[i].social
		var tied: bool = j in social.get("friends", []) or j in social.get("household", []) or j in social.get("coworkers", []) \
			or j in social.get("classmates", []) or int(social.get("partner", -1)) == j
		if tied or act in ["party", "event_food_truck", "tailgate", "leisure"] or randf() < 0.25:
			_chats[i] = j
			_chats[j] = i
			var until := now + randf_range(12.0, 30.0)
			_chat_until[i] = until
			_chat_until[j] = until
			if tied and randf() < 0.5:
				_say(i, body, "Hey, " + str(_npcs.population[j].first).split(" ")[0] + "!", 2.5)
			return


func _end_chat(i: int) -> void:
	var j = _chats.get(i)
	_chats.erase(i)
	var st := _streamer()
	for k in [i, j]:
		if k == null: continue
		_chats.erase(k)
		var b: NpcBody = st.loaded.get(k) if st else null
		if b and b.pose in ["talk", "listen"]:
			b.set_pose("sit" if _seated.has(k) else "")


func _small_talk(i: int, act: String) -> String:
	var rec: Dictionary = _npcs.population[i]
	var w: Dictionary = _cl.weather_now()
	var pools: Array = ["any"]
	if float(w.rain) > 0.2: pools.append("rain")
	if float(w.temp_f) > 88.0: pools.append("hot")
	if float(w.temp_f) < 40.0: pools.append("cold")
	if rec.role == "student": pools.append("student")
	if rec.role == "worker": pools.append("worker")
	if act in ["game", "tailgate"]: pools = ["game"]
	if act == "party": pools = ["party", "any"]
	var pool: Array = SMALL_TALK[pools[randi() % pools.size()]]
	var line: String = pool[randi() % pool.size()]
	if line.contains("%s"):
		if line.begins_with("Have you tried"):
			var fav := int(rec.get("life", {}).get("prefs", {}).get("food", -1))
			var nm := "the new taco place"
			if fav >= 0:
				var b: Dictionary = _npcs.buildings[fav]
				if b.get("business_name"): nm = str(b.business_name)
			line = line % nm
		else:
			line = line % CityCalendar.MONTHS[int(_cl.today().month) - 1]
	return line


# ----------------------------------------------------------------------------- the player

func _react_to_player(i: int, body: NpcBody, player: Node3D, ppos: Vector3, wanted: int, delta: float, at_place: bool) -> void:
	var d := ppos.distance_to(body.global_position)
	var npc_id := _npc_id(i)
	var now := Time.get_ticks_msec() / 1000.0
	# Bumped into: the player walks into them.
	var pv: Vector3 = player.get("velocity") if "velocity" in player else Vector3.ZERO
	if d < 0.75 and pv.length() > 2.5 and now > float(_bump_cool.get(i, 0.0)):
		_bump_cool[i] = now + 6.0
		_cl.remember(npc_id, "bumped")
		_say(i, body, ["Hey, watch it!", "Excuse you!", "Whoa!", "Ow, seriously?"][randi() % 4], 2.0, true)
		body.face_toward(ppos)
		return
	if wanted >= 1 and d < 9.0:
		if now > float(_greeted.get(i, -99.0)) + 12.0:
			_greeted[i] = now
			_say(i, body, ["Somebody call the cops!", "Stay back!", "Oh no, oh no...", "That's them! The one from the news!"][randi() % 4] if wanted >= 2 else ["Uh... hi.", "I don't want any trouble."][randi() % 2], 2.5, true)
		if not _seated.has(i) and at_place:
			body.face_toward(ppos)
			body.set_pose("phone" if wanted >= 2 and i % 2 == 0 else "")
		return
	if d > GREET_RADIUS or _chats.has(i):
		return
	if now < float(_greeted.get(i, -99.0)) + 45.0:
		return
	# Only greet if the player is roughly facing them or they cross paths.
	var to_npc := (body.global_position - ppos).normalized()
	var p_fwd := -player.global_transform.basis.z
	if p_fwd.dot(to_npc) < 0.3 and d > 2.0:
		return
	_greeted[i] = now
	var mood: String = _cl.mood_toward_player(npc_id)
	var pname := _player_first_name()
	var line := ""
	match mood:
		"warm": line = ["%s! Good to see you!", "Hey %s! How've you been?", "There's my favorite person. Hi %s!"][randi() % 3] % pname
		"friendly": line = ["Hey %s!", "Oh hey, %s.", "Hi %s! What's up?"][randi() % 3] % pname
		"neutral": line = ["Hey.", "Oh, hi.", "Hello again."][randi() % 3]
		"wary": line = ["...", "Oh. It's you.", "Hm."][randi() % 3]
		"hostile": line = ["Stay away from me.", "Don't even talk to me.", "Get lost."][randi() % 3]
		_:
			if randf() < 0.35:
				line = ["Morning." if _cl.now_hours() - floor(_cl.now_hours() / 24.0) * 24.0 < 12.0 else "Evening.", "Hi.", "Excuse me.", "Nice day." if float(_cl.weather_now().cloud) < 0.5 else ""][randi() % 4]
	if line != "":
		_say(i, body, line, 2.5)
	if not _seated.has(i) and at_place and mood in ["warm", "friendly"]:
		body.face_toward(ppos)
		body.set_pose("wave")
		get_tree().create_timer(2.0).timeout.connect(func(): if is_instance_valid(body) and body.pose == "wave": body.set_pose(""))
	elif mood == "hostile" and at_place and not _seated.has(i):
		var away := body.global_position - ppos
		body.rotation.y = atan2(-away.x, -away.z)


func _player_first_name() -> String:
	var gs := get_node_or_null("/root/GameState")
	var n := ""
	if gs and gs.get("player_profile") is Dictionary:
		n = str(gs.player_profile.get("name", ""))
	return n.split(" ")[0] if n != "" else "you"


# ----------------------------------------------------------------------------- bubbles

func _say(i: int, body: NpcBody, text: String, secs: float, urgent := false) -> void:
	if text == "" or (_bubble_global > 0.0 and not urgent):
		return
	_bubble_global = 0.8
	var b: Label3D = _bubbles.get(i)
	if b == null or not is_instance_valid(b):
		b = Label3D.new()
		b.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		b.font_size = 36
		b.pixel_size = 0.005
		b.outline_size = 9
		b.outline_modulate = Color(0, 0, 0, 0.8)
		b.no_depth_test = false
		b.fixed_size = false
		body.add_child(b)
		_bubbles[i] = b
	b.position = Vector3(0, float(_npcs.population[i].height_cm) / 100.0 + 0.35, 0)
	b.text = text
	b.visible = true
	b.set_meta("until", Time.get_ticks_msec() / 1000.0 + secs)


func _cleanup_bubbles() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for i in _bubbles.keys():
		var b: Label3D = _bubbles[i]
		if not is_instance_valid(b):
			_bubbles.erase(i)
		elif b.visible and now > float(b.get_meta("until", 0.0)):
			b.visible = false


## For tests and debugging.
func stats() -> Dictionary:
	return {"seated": _seated.size(), "chatting": _chats.size() / 2, "bubbles": _bubbles.size()}
