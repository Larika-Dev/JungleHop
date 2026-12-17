class_name OutingDirector
extends Node
## Runs a date or hangout in the world: puts the NPC's body in front of the player, opens the
## OutingPanel, plays the OutingSession round by round (time passes, the venue's bill is paid),
## then applies the outcome to Life (relationship, needs, memories, what you learned about them)
## and sends the NPC on their way.
##
##   OutingDirector.begin(npc_id, "date" | "hangout", venue)   # venue: {name, type, building_id, pos}
##   OutingDirector.active()                                    # the running one, or null

signal finished(result: Dictionary)

var session: OutingSession
var actor: Node3D
var panel: Control
var result: Dictionary = {}

static var _active: OutingDirector


static func active() -> OutingDirector:
	return _active if is_instance_valid(_active) else null


static func begin(npc_id: String, kind: String, venue: Dictionary, opts: Dictionary = {}) -> OutingDirector:
	if active():
		return null
	var tree := Engine.get_main_loop() as SceneTree
	var d: OutingDirector = load("res://social/outing_director.gd").new()
	d.name = "Outing"
	d.session = OutingSession.new()
	d.session.setup(kind, venue, context_for(npc_id, opts))
	_active = d
	tree.root.add_child(d)
	if not bool(opts.get("headless", false)):
		d._spawn_actor()
		d._open_panel()
	return d


## Everything the session needs to know, read from Life / NPCs when they exist.
static func context_for(npc_id: String, opts: Dictionary = {}) -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	var ctx := {"npc_id": npc_id, "name": npc_id}
	var npcs := tree.root.get_node_or_null("NPCs")
	if npcs and npcs.has_method("get_record"):
		var rec: Dictionary = npcs.get_record(npc_id)
		if not rec.is_empty():
			ctx.name = str(rec.get("first", rec.get("display_name", rec.get("name", npc_id)))).get_slice(" ", 0)
			ctx.interests = rec.get("interests", [])
			ctx.traits = rec.get("traits", {})
	var life := tree.root.get_node_or_null("Life")
	if life:
		var rel = life.relationships
		var inf: Dictionary = rel.npc_info(npc_id)
		if not ctx.has("interests") and inf.has("interests"):
			ctx.interests = inf.interests
		if not ctx.has("traits") and inf.has("traits"):
			ctx.traits = inf.traits
		if ctx.name == npc_id and inf.has("name"):
			ctx.name = str(inf.name).get_slice(" ", 0)
		ctx.friendship = rel.friendship(npc_id)
		ctx.romance = rel.romance(npc_id)
		ctx.known = rel.known_topics(npc_id)
		if life.get("body") and life.body.has_method("attractiveness"):
			ctx.attractiveness = life.body.attractiveness()
		if life.get("skills"):
			ctx.charm = life.skills.level("charm")
		ctx.money = life.money.total() if life.money.has_method("total") else 1000.0
	for k in opts:
		ctx[k] = opts[k]
	return ctx


func _exit_tree() -> void:
	if _active == self:
		_active = null


# ------------------------------------------------------------------------- world
func _player() -> Node3D:
	var gs := get_node_or_null("/root/GameState")
	return gs.get_player() if gs else null


func _spawn_actor() -> void:
	var player := _player()
	if player == null or not ResourceLoader.exists("res://missions/mission_actor.gd"):
		return
	var rec := {}
	var npcs := get_node_or_null("/root/NPCs")
	if npcs and npcs.has_method("get_record"):
		rec = Dictionary(npcs.get_record(session.npc_id)).duplicate(true)
	if rec.is_empty():
		return
	rec["npc_id"] = session.npc_id
	if not rec.has("display_name"):
		rec["display_name"] = ("%s %s" % [rec.get("first", ""), rec.get("last", "")]).strip_edges() if rec.has("first") else str(rec.get("name", session.name))
	# Stand about 1.8 m in front of the player and a little to the left (the choices sit on the
	# right of the screen), facing them.
	var fwd: Vector3 = -player.global_transform.basis.z
	var cam := get_viewport().get_camera_3d()
	if cam:
		fwd = -cam.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var right := fwd.cross(Vector3.UP).normalized()
	var pos: Vector3 = player.global_position + fwd * 1.8 - right * 0.75
	pos.y = player.global_position.y
	actor = load("res://missions/mission_actor.gd").make("outing", rec, pos, "outing")
	add_child(actor)
	actor.look_at(Vector3(player.global_position.x, actor.global_position.y, player.global_position.z), Vector3.UP, true)
	if actor.get("body") and actor.body.has_method("set_lod"):
		actor.body.set_lod(0)
	# Level the view so you look them in the eye.
	if "_pitch" in player:
		player.set("_pitch", -0.06)


func _open_panel() -> void:
	if not has_node("/root/UI"):
		return
	panel = load("res://social/outing_panel.gd").new()
	panel.director = self
	get_node("/root/UI").open_panel(panel)


## Called by the panel for every pick. Applies time and money as they happen.
func play(option_id: String) -> Dictionary:
	var r := session.choose(option_id)
	if r.is_empty():
		return r
	var life := get_node_or_null("/root/Life")
	if r.get("end", false):
		_apply_end(r)
		return r
	if life:
		var cost := float(r.get("cost", 0.0))
		if cost > 0.0 and not life.money.spend(cost, "%s at %s" % ["Date" if session.kind == "date" else "Hangout", session.venue.get("name", "")]):
			r.note = "Your card is declined. %s covers it, a little awkwardly." % session.name
			session.chemistry = maxf(0.0, session.chemistry - 4.0)
			session.spent -= cost
		var m := float(r.get("minutes", OutingSession.ROUND_MINUTES))
		if life.get("clock") and life.clock.has_method("advance_minutes"):
			life.clock.advance_minutes(m)
		if session.venue_type(session.venue) in ["pizza", "tacos", "diner", "breakfast", "deli", "takeout", "bakery"] and option_id == "venue":
			life.needs.change("hunger", 35.0)
		for t in r.get("learned", {}):
			life.relationships.learn_topic(session.npc_id, t, int(r.learned[t]))
	return r


func _apply_end(r: Dictionary) -> void:
	result = r
	var life := get_node_or_null("/root/Life")
	var id := session.npc_id
	var date := session.kind == "date"
	if life:
		var rel = life.relationships
		rel.meet(id)
		rel.change(id, float(r.friendship), float(r.romance) if date else 0.0, "outing_" + session.ending)
		for t in session.learned:
			rel.learn_topic(id, t, int(session.learned[t]))
		var how := "great" if session.chemistry >= 70.0 else ("nice" if session.chemistry >= 45.0 else "awkward")
		rel.remember(id, "a %s %s at %s" % [how, "date" if date else "hangout", str(session.venue.get("name", "town"))], float(r.friendship))
		if r.get("kiss", false):
			rel.remember(id, "our first kiss" if not rel.has_flag(id, "kissed") else "kissed goodnight", 6.0)
			rel.add_flag(id, "kissed")
		if r.get("dating", false) and not rel.has_flag(id, "dating") and not rel.has_flag(id, "partner") and not rel.has_flag(id, "married") and not rel.has_flag(id, "engaged"):
			rel.add_flag(id, "dating")
			r.note = str(r.note) + " You're officially dating now."
		var fun := clampf(session.chemistry / 2.5, 5.0, 40.0)
		life.needs.change("social", clampf(15.0 + session.chemistry / 2.0, 10.0, 60.0))
		life.needs.change("fun", fun)
		life.skills.add_xp("charm", 6.0 + session.history.size() * 1.5)
		if life.get("standing") and life.standing.has_method("note_interaction"):
			life.standing.note_interaction(id)
		if date and life.get("standing") and life.standing.has_method("change") and r.get("kiss", false):
			life.standing.change("romance_rep", 1.0)
	var cl := get_node_or_null("/root/CityLife")
	if cl and cl.has_method("remember"):
		cl.remember(id, "date" if date else "chat")
	var phone := get_node_or_null("/root/Phone")
	if phone:
		if r.get("again", false) and phone.has_method("add_plan") and phone.has_method("meet_times"):
			var times: Array = phone.meet_times()
			var t: float = float(times[times.size() - 1].t) if not times.is_empty() else 0.0
			var venue := session.venue.duplicate()
			phone.add_plan(id, session.kind, venue, t)
			r.note = str(r.note) + " (%s, %s)" % [str(venue.get("name", "")), UiKit.when(t)]
	finished.emit(r)


## Closes the outing: the NPC says bye and walks off, then everything is cleaned up.
func close() -> void:
	if panel and is_instance_valid(panel) and has_node("/root/UI"):
		get_node("/root/UI").close_panel(panel)
	panel = null
	if actor and is_instance_valid(actor):
		var away: Vector3 = actor.global_position + actor.global_transform.basis.z * 14.0
		var p := _player()
		if p:
			var dir: Vector3 = actor.global_position - p.global_position
			dir.y = 0.0
			away = actor.global_position + dir.normalized().rotated(Vector3.UP, 0.6) * 14.0
		actor.set_behavior("goto", {"target": away})
		get_tree().create_timer(9.0).timeout.connect(queue_free)
	else:
		queue_free()
