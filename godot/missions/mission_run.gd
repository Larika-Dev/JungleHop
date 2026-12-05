## One mission in progress: stages of objectives, actors, items, branching vars, checkpoints.
## Created and ticked by the Missions autoload; everything it shows in the world lives under
## Missions.world_root(). Pure state (to_save/from_save) is kept separate from the nodes so a
## save can be loaded and the world rebuilt from it.
extends RefCounted

const Loc = preload("res://missions/locations.gd")

signal objective_changed(text: String)
signal finished(passed: bool, reason: String)

var def: Dictionary
var id := ""
var stage_i := 0
var objectives: Array = []      # [{def, done, progress, timer, pos, label, ...}] for the current stage
var vars := {}
var items: Array = []           # item keys the player carries for this mission
var clues: Array = []           # notes shown in the journal
var actors := {}                # key -> {npc_id, name, pos: Vector3, behavior, record}
var attempts := 1
var started_day := 0
var checkpoint := {}            # {stage_i, vars, items, clues}
var rng := RandomNumberGenerator.new()
var ended := false
var paused_dialogue := false

var _nodes := {}                # "actor:key" / "marker:i" / "pickup:i:j" -> Node
var _missions: Node             # the autoload
var _away_t := 0.0              # follow: seconds the escort has been far away
var _last_text := ""


func setup(p_def: Dictionary, missions: Node, seed_value: int) -> void:
	def = p_def
	id = str(def.id)
	_missions = missions
	rng.seed = seed_value
	vars = (def.get("vars", {}) as Dictionary).duplicate(true)
	started_day = _day()


# --------------------------------------------------------------------------------------------
# Lifecycle
# --------------------------------------------------------------------------------------------

func start() -> void:
	_cast_actors()
	_enter_stage(0)


func stages() -> Array:
	return def.get("stages", [])


func stage() -> Dictionary:
	var s := stages()
	return s[stage_i] if stage_i >= 0 and stage_i < s.size() else {}


func _cast_actors() -> void:
	for key in def.get("actors", {}):
		if actors.has(key):
			continue
		var spec: Dictionary = def.actors[key]
		var rec: Dictionary = _missions.cast_actor(spec, rng, actors)
		var at := Loc.resolve(spec.get("at", {"near_player": [12, 25]}), rng, actors)
		var pos: Vector3 = at.pos if at.pos != Vector3.ZERO else Loc.player_pos() + Vector3(4, 0, 4)
		actors[key] = {"npc_id": str(rec.get("npc_id", "")), "name": str(rec.get("display_name", key)),
			"pos": pos, "behavior": str(spec.get("behavior", "idle")), "record": rec,
			"spawned": not spec.has("spawn_stage"), "spawn_stage": str(spec.get("spawn_stage", "")),
			"place": str(at.label)}


func _enter_stage(i: int) -> void:
	stage_i = i
	var st := stage()
	if st.is_empty():
		_finish(true, "")
		return
	if st.get("checkpoint", false) or i == 0:
		checkpoint = {"stage_i": i, "vars": vars.duplicate(true), "items": items.duplicate(), "clues": clues.duplicate()}
	for k in actors:
		if str(actors[k].spawn_stage) == str(st.get("id", "")):
			actors[k].spawned = true
	_clear_stage_nodes()
	objectives.clear()
	for o in st.get("objectives", []):
		objectives.append(_make_objective(o))
	run_effects(st.get("on_start", []))
	if ended:
		return
	_sync_world()
	_emit_text()


func _make_objective(o: Dictionary) -> Dictionary:
	var ob := {"def": o, "type": str(o.get("type", "goto")), "done": false, "progress": 0,
		"timer": float(o.get("time_limit", 0.0)), "pos": Vector3.ZERO, "label": "", "spawned": []}
	match ob.type:
		"goto", "deliver", "follow", "wait_at":
			var spec: Variant = o.get("at", o.get("to", {}))
			if spec is Dictionary and spec.has("actor"):
				ob["actor_target"] = str(spec.actor)
			else:
				var r := Loc.resolve(spec, rng, actors)
				ob.pos = r.pos
				ob.label = r.label
				ob["building"] = r.building
		"pickup", "collect":
			var specs: Array = o.get("at_list", [])
			if specs.is_empty():
				for n in int(o.get("count", 1)):
					specs.append(o.get("at", {"near_player": [25, 70]}))
			var pts: Array = []
			for s in specs:
				var r := Loc.resolve(s, rng, actors)
				pts.append(r.pos)
				if ob.label == "":
					ob.label = r.label
			ob["points"] = pts
			ob["need"] = int(o.get("need", pts.size()))
		"tail":
			var route: Array = []
			for s in o.get("route", []):
				route.append(Loc.resolve(s, rng, actors).pos)
			ob["route"] = route
	return ob


func abandon() -> void:
	_finish(false, "Abandoned")


func fail(reason: String) -> void:
	if not ended:
		_finish(false, reason)


func _finish(passed: bool, reason: String) -> void:
	if ended:
		return
	ended = true
	clear_world()
	finished.emit(passed, reason)


## Back to the last checkpoint after a failure.
func restore_checkpoint() -> void:
	ended = false
	attempts += 1
	vars = (checkpoint.get("vars", vars) as Dictionary).duplicate(true)
	items = (checkpoint.get("items", []) as Array).duplicate()
	clues = (checkpoint.get("clues", []) as Array).duplicate()
	# Actors go back to where they started (a fled suspect returns to their spot).
	for k in actors:
		var spec: Dictionary = def.get("actors", {}).get(k, {})
		actors[k].behavior = str(spec.get("behavior", "idle"))
		actors[k].spawned = not spec.has("spawn_stage") or _stage_index(str(spec.spawn_stage)) <= int(checkpoint.get("stage_i", 0))
		if actors[k].has("start_pos"):
			actors[k].pos = actors[k].start_pos
	_enter_stage(int(checkpoint.get("stage_i", 0)))


func _stage_index(sid: String) -> int:
	var s := stages()
	for i in s.size():
		if str(s[i].get("id", "")) == sid:
			return i
	return -1


# --------------------------------------------------------------------------------------------
# Per-frame and per-minute
# --------------------------------------------------------------------------------------------

func process(delta: float) -> void:
	if ended:
		return
	_sync_world()
	var player_pos := Loc.player_pos()
	for ob in objectives:
		if ob.done:
			continue
		if float(ob.timer) > 0.0 and not paused_dialogue:
			ob.timer = float(ob.timer) - delta
			if float(ob.timer) <= 0.0:
				_on_objective_failed(ob, str(ob.def.get("fail_text", "You ran out of time.")))
				return
		match ob.type:
			"goto":
				var tp := _target_pos(ob)
				var r := float(ob.def.get("radius", 4.0))
				var inside_ok: bool = ob.def.get("inside", false) and str(ob.get("building", "")) != "" \
					and _player_building() == str(ob.building)
				if inside_ok or (tp != Vector3.ZERO and _flat_dist(player_pos, tp) <= r):
					if _hours_ok(ob.def):
						_complete(ob)
			"follow":
				var key := str(ob.def.actor)
				var a := actor_node(key)
				var tp := _target_pos(ob)
				if a and _flat_dist(a.global_position, tp) <= float(ob.def.get("radius", 5.0)) \
						and _flat_dist(player_pos, tp) <= float(ob.def.get("radius", 5.0)) + 3.0:
					_complete(ob)
				elif a and a.dist_to_player() > float(ob.def.get("lose_m", 45.0)):
					_away_t += delta
					if _away_t > 25.0:
						_on_objective_failed(ob, "%s lost track of you." % actor_name(key))
						return
				else:
					_away_t = 0.0
			"employed":
				var js := _node("JobSystem")
				if js and js.get("employment") is Dictionary and not (js.employment as Dictionary).is_empty():
					_complete(ob)
			"lose_wanted":
				var law := _node("Law")
				if law == null or int(law.wanted()) == 0:
					_complete(ob)
			"money":
				var life := _node("Life")
				var cash: float = float(life.money.cash) if life and life.get("money") else 0.0
				if cash >= float(ob.def.get("amount", 0)):
					if ob.def.get("pay", false):
						life.money.spend(float(ob.def.amount), str(def.title))
					_complete(ob)
			"wait":
				if _hours_ok({"hours": [int(ob.def.get("until_hour", 0)), int(ob.def.get("until_hour", 0)) + 1]}):
					_complete(ob)
			"wait_at":
				var tp := _target_pos(ob)
				if _flat_dist(player_pos, tp) <= float(ob.def.get("radius", 6.0)):
					if _hours_ok(ob.def):
						_complete(ob)
		if ended:
			return
	_check_fail_conditions()


func _check_fail_conditions() -> void:
	for c in def.get("fail_if", []) + stage().get("fail_if", []):
		var cs := str(c)
		if cs.begins_with("wanted>="):
			var law := _node("Law")
			if law and int(law.wanted()) >= int(cs.substr(8)):
				fail("The police got involved.")
				return
		elif cs == "in_jail":
			var law := _node("Law")
			if law and bool(law.get("in_jail")):
				fail("You were arrested.")
				return
		elif cs.begins_with("after_hour:"):
			var h := int(cs.substr(11))
			if _hour() >= h:
				fail("It got too late.")
				return
		elif cs.begins_with("actor_harmed:"):
			var k := cs.substr(13)
			if actors.has(k) and bool(actors[k].get("harmed", false)):
				fail("%s got hurt." % actor_name(k))
				return


func _hours_ok(o: Dictionary) -> bool:
	if not o.has("hours"):
		return true
	var h: Array = o.hours
	var hr := _hour()
	var a := int(h[0])
	var b := int(h[1])
	return (hr >= a and hr < b) if a <= b else (hr >= a or hr < b)


# --------------------------------------------------------------------------------------------
# Events from the game (forwarded by the autoload)
# --------------------------------------------------------------------------------------------

func on_event(kind: String, data: Dictionary) -> void:
	if ended:
		return
	for ob in objectives:
		if ob.done:
			continue
		var o: Dictionary = ob.def
		match ob.type:
			"action":
				if kind == "action":
					var ids: Array = o.get("ids", [o.get("id", "")])
					if str(data.id) in ids and bool(data.get("success", true)):
						if o.has("place") and not _place_ok(o.place):
							continue
						if o.has("hours") and not _hours_ok(o):
							UI.notify("Not now. " + str(o.get("text", "")))
							continue
						ob.progress = int(ob.progress) + 1
						if ob.progress >= int(o.get("count", 1)):
							_complete(ob)
						else:
							_emit_text()
			"crime":
				if kind == "crime" and (str(data.id) == str(o.get("id", "")) or o.get("id", "") == "any"):
					_complete(ob)
			"shift":
				if kind == "shift_ended":
					if o.has("role") and str(data.get("role", "")) != str(o.role):
						continue
					ob.progress = int(ob.progress) + 1
					if ob.progress >= int(o.get("count", 1)):
						_complete(ob)
			"hired", "employed":
				if kind == "hired":
					_complete(ob)
			"promoted":
				if kind == "promoted":
					_complete(ob)
			"attend":
				if kind == "event_attended" and (str(o.get("event", "any")) in ["any", str(data.get("kind", ""))]):
					_complete(ob)
			"activity":
				if kind == "activity" and str(data.get("id", "")) == str(o.get("id", "")):
					if float(data.get("score", 0.0)) >= float(o.get("min_score", 0.0)):
						_complete(ob)
					elif o.get("must_win", false):
						_on_objective_failed(ob, str(o.get("fail_text", "You lost.")))
						return
		if ended:
			return


func on_dialogue_done(actor_key: String, node_id: String, result: Dictionary) -> void:
	paused_dialogue = false
	if ended:
		return
	if result.get("fail", false):
		fail(str(result.get("fail_reason", "It didn't go well.")))
		return
	for ob in objectives:
		if ob.done:
			continue
		if ob.type == "talk" and str(ob.def.get("actor", "")) == actor_key:
			_complete(ob)
		elif ob.type == "deliver" and str(ob.get("actor_target", "")) == actor_key and _has_item(str(ob.def.item)):
			items.erase(str(ob.def.item))
			_missions.inventory_remove(str(ob.def.item), str(ob.def.get("inventory_item", "")))
			_complete(ob)
		if ended:
			return
	_sync_world()


func on_pickup(ob_index: int, point_index: int) -> void:
	if ended or ob_index >= objectives.size():
		return
	var ob: Dictionary = objectives[ob_index]
	if ob.done:
		return
	(ob.spawned as Array).append(point_index)
	ob.progress = int(ob.progress) + 1
	var key := str(ob.def.get("item", "item"))
	if ob.type == "pickup":
		items.append(key)
		_missions.inventory_add(key, str(ob.def.get("inventory_item", "")))
	if ob.def.has("clue_each"):
		var ce: Array = ob.def.clue_each
		if point_index < ce.size():
			add_clue(str(ce[point_index]))
	UI.notify("%s (%d/%d)" % [str(ob.def.get("item_name", "Picked up")), int(ob.progress), int(ob.need)])
	if int(ob.progress) >= int(ob.need):
		_complete(ob)
	else:
		_emit_text()


func on_actor_signal(kind: String, key: String) -> void:
	if ended:
		return
	for ob in objectives:
		if ob.done:
			continue
		var k := str(ob.def.get("actor", ""))
		if k != key:
			continue
		match [ob.type, kind]:
			["chase", "caught"]:
				actors[key].behavior = "idle"
				_complete(ob)
			["chase", "escaped"]:
				_on_objective_failed(ob, str(ob.def.get("fail_text", "%s got away." % actor_name(key))))
			["tail", "reached"]:
				_complete(ob)
			["tail", "noticed"]:
				_on_objective_failed(ob, str(ob.def.get("fail_text", "%s spotted you." % actor_name(key))))
			["escort_reach", "reached"]:
				_complete(ob)
		if ended:
			return


func on_npc_harmed(npc_id: String) -> void:
	for k in actors:
		if str(actors[k].npc_id) == npc_id:
			actors[k]["harmed"] = true


func _complete(ob: Dictionary) -> void:
	if ob.done:
		return
	ob.done = true
	_clear_objective_nodes(objectives.find(ob))
	run_effects(ob.def.get("on_complete", []))
	if ended:
		return
	var st := stage()
	var all_done := true
	var any_done := false
	for o in objectives:
		all_done = all_done and bool(o.done)
		any_done = any_done or bool(o.done)
	if all_done or (st.get("any", false) and any_done):
		run_effects(st.get("on_complete", []))
		if ended:
			return
		_next_stage()
	else:
		_emit_text()
		_sync_world()


func _on_objective_failed(ob: Dictionary, reason: String) -> void:
	# An objective may branch on failure instead of failing the mission.
	if ob.def.has("on_fail_goto"):
		ob.done = true
		run_effects(ob.def.get("on_fail", []))
		var i := _stage_index(str(ob.def.on_fail_goto))
		if i >= 0:
			_enter_stage(i)
			return
	run_effects(ob.def.get("on_fail", []))
	fail(reason)


func _next_stage() -> void:
	var st := stage()
	var nxt: Variant = st.get("next", null)
	var target := stage_i + 1
	if nxt is String:
		target = _stage_index(nxt) if nxt != "end" else stages().size()
	elif nxt is Dictionary:
		var v := str(vars.get(str(nxt.get("var", "")), ""))
		var cases: Dictionary = nxt.get("cases", {})
		var sid := str(cases.get(v, nxt.get("default", "")))
		if sid == "end":
			target = stages().size()
		elif sid != "":
			target = _stage_index(sid)
	if st.get("end", false):
		target = stages().size()
	_enter_stage(target)


# --------------------------------------------------------------------------------------------
# Effects (stage on_start/on_complete, dialogue options)
# --------------------------------------------------------------------------------------------

func run_effects(effects: Array) -> void:
	for e in effects:
		if ended:
			return
		if not (e is Dictionary):
			continue
		for k in e:
			var v = e[k]
			match k:
				"say":
					var a := actor_node(str(v[0]))
					if a:
						a.say(_fill(str(v[1])))
					else:
						UI.notify("%s: \"%s\"" % [actor_name(str(v[0])), _fill(str(v[1]))], 4.0)
				"notify":
					UI.notify(_fill(str(v)), 5.0)
				"behavior":
					var key := str(v[0])
					if actors.has(key):
						actors[key].behavior = str(v[1])
						var a := actor_node(key)
						if a:
							_apply_behavior(key, a)
				"set":
					for vk in v:
						vars[vk] = v[vk]
				"money":
					_missions.give_money(float(v), str(def.title))
				"spawn":
					if actors.has(str(v)):
						actors[str(v)].spawned = true
				"despawn":
					if actors.has(str(v)):
						actors[str(v)].spawned = false
						_free_node("actor:" + str(v))
				"move_actor":
					if actors.has(str(v[0])):
						actors[str(v[0])].pos = Loc.resolve(v[1], rng, actors).pos
						_free_node("actor:" + str(v[0]))
				"give_item":
					items.append(str(v))
					_missions.inventory_add(str(v), "")
				"take_item":
					items.erase(str(v))
				"clue":
					add_clue(_fill(str(v)))
				"rel":
					_missions.change_rel(actors.get(str(v[0]), {}).get("npc_id", ""), float(v[1]), 0.0, str(def.title))
				"flag":
					for fk in v:
						_missions.set_flag(str(fk), v[fk])
				"crime":
					var law := _node("Law")
					if law:
						law.commit(str(v), {})
				"advance_minutes":
					_missions.advance_minutes(int(v))
				"fail":
					fail(_fill(str(v)))
				"goto_stage":
					var i := _stage_index(str(v))
					if i >= 0:
						_enter_stage(i)
						return
				"call":
					_missions.call_hook(str(v), self)
				"reputation":
					_missions.add_reputation(int(v))
				"remember_actor":
					# Keep who this actor is for later missions: pick {"flag_npc": flag}.
					_missions.set_flag(str(v[1]), str(actors.get(str(v[0]), {}).get("npc_id", "")))


func add_clue(text: String) -> void:
	if not clues.has(text):
		clues.append(text)
		UI.notify("New lead: " + text, 5.0)


func _fill(t: String) -> String:
	var s := t
	for k in actors:
		s = s.replace("{%s}" % k, str(actors[k].name))
		s = s.replace("{%s_place}" % k, str(actors[k].get("place", "")))
	for k in vars:
		s = s.replace("{$%s}" % k, str(vars[k]))
	var life := _node("Life")
	s = s.replace("{player}", str(GameState.player_profile.get("name", "you")) if GameState.get("player_profile") is Dictionary else "you")
	if life:
		pass
	for i in objectives.size():
		s = s.replace("{at%d}" % i, str(objectives[i].label))
	return s


# --------------------------------------------------------------------------------------------
# Objective text and position (tracker, waypoint, map)
# --------------------------------------------------------------------------------------------

func current_text() -> String:
	var parts: Array[String] = []
	for ob in objectives:
		if ob.done:
			continue
		var t := _fill(str(ob.def.get("text", _default_text(ob))))
		if ob.type in ["action", "collect", "pickup", "shift"] and int(ob.def.get("count", ob.get("need", 1))) > 1:
			t += " (%d/%d)" % [int(ob.progress), int(ob.def.get("count", ob.get("need", 1)))]
		parts.append(t)
		if stage().get("any", false):
			break
	return "\n".join(parts)


func _default_text(ob: Dictionary) -> String:
	match ob.type:
		"goto": return "Go to %s" % ob.label
		"talk": return "Talk to {%s}" % str(ob.def.get("actor", ""))
		"pickup": return "Pick up the %s" % str(ob.def.get("item_name", "item")).to_lower()
		"deliver": return "Deliver it"
		"follow": return "Take {%s} to %s" % [str(ob.def.get("actor", "")), ob.label]
		"chase": return "Catch {%s}!" % str(ob.def.get("actor", ""))
		"tail": return "Follow {%s} without being seen" % str(ob.def.get("actor", ""))
		"lose_wanted": return "Lose the police"
		"collect": return "Find them all"
		"shift": return "Work a shift"
		"wait": return "Wait until %d:00" % int(ob.def.get("until_hour", 0))
	return str(ob.type)


func _emit_text() -> void:
	var t := current_text()
	if t != _last_text:
		_last_text = t
		objective_changed.emit(t)


## Where the waypoint points: the first open objective with a place.
func waypoint() -> Dictionary:
	for ob in objectives:
		if ob.done:
			continue
		var p := _target_pos(ob)
		if ob.type in ["pickup", "collect"]:
			p = _nearest_point(ob)
		if p != Vector3.ZERO:
			return {"pos": p, "label": _fill(str(ob.def.get("text", ""))), "timer": float(ob.timer)}
	return {}


func timer_left() -> float:
	for ob in objectives:
		if not ob.done and float(ob.timer) > 0.0:
			return float(ob.timer)
	return 0.0


func _target_pos(ob: Dictionary) -> Vector3:
	match ob.type:
		"talk", "chase", "tail":
			return actor_pos(str(ob.def.get("actor", "")))
	if ob.has("actor_target"):
		return actor_pos(str(ob.actor_target))
	return ob.pos


func _nearest_point(ob: Dictionary) -> Vector3:
	var best := Vector3.ZERO
	var bd := 1e18
	var pp := Loc.player_pos()
	var pts: Array = ob.get("points", [])
	for i in pts.size():
		if i in ob.spawned:
			continue
		var d := _flat_dist(pp, pts[i])
		if d < bd:
			bd = d
			best = pts[i]
	return best


# --------------------------------------------------------------------------------------------
# World nodes
# --------------------------------------------------------------------------------------------

func actor_node(key: String) -> Node3D:
	var n: Node = _nodes.get("actor:" + key)
	return n if n and is_instance_valid(n) else null


func actor_pos(key: String) -> Vector3:
	var a := actor_node(key)
	if a:
		return a.global_position
	return actors.get(key, {}).get("pos", Vector3.ZERO)


func actor_name(key: String) -> String:
	return str(actors.get(key, {}).get("name", key))


func _sync_world() -> void:
	var root: Node3D = _missions.world_root()
	if root == null:
		return
	var pp := Loc.player_pos()
	# Actors: spawned within 90 m, despawned (position remembered) beyond 140 m.
	for key in actors:
		var a: Dictionary = actors[key]
		var n := actor_node(key)
		if not bool(a.spawned):
			if n:
				_free_node("actor:" + key)
			continue
		if n:
			a.pos = n.global_position
			if _flat_dist(pp, n.global_position) > 140.0 and a.behavior in ["idle", "wander", "goto"]:
				_free_node("actor:" + key)
		elif _flat_dist(pp, a.pos) < 90.0:
			if not a.has("start_pos"):
				a["start_pos"] = a.pos
			var node: Node3D = load("res://missions/mission_actor.gd").make(key, a.record, a.pos, id)
			root.add_child(node)
			_nodes["actor:" + key] = node
			node.talk_handler = func(act): _missions.talk_to_actor(self, str(act.key))
			node.talk_label = str(def.get("actors", {}).get(key, {}).get("talk_label", "Talk"))
			node.reached.connect(func(k): on_actor_signal("reached", k))
			node.caught.connect(func(k): on_actor_signal("caught", k))
			node.escaped.connect(func(k): on_actor_signal("escaped", k))
			node.noticed_player.connect(func(k): on_actor_signal("noticed", k))
			_apply_behavior(key, node)
	# Markers for open objectives (not for actors: they carry their own marker above the head).
	for i in objectives.size():
		var ob: Dictionary = objectives[i]
		if ob.done:
			continue
		var mk := "marker:%d" % i
		var want_marker: bool = ob.type in ["goto", "follow", "wait_at"] or (ob.type == "deliver" and not ob.has("actor_target"))
		if ob.type in ["talk", "chase", "deliver", "tail"] and ob.type != "tail":
			var akey := str(ob.def.get("actor", ob.get("actor_target", "")))
			_ensure_actor_marker(akey)
		if want_marker and not _nodes.has(mk) and ob.pos != Vector3.ZERO:
			var m: Node3D = load("res://missions/marker.gd").make(_marker_kind(), ob.pos, float(ob.def.get("radius", 4.0)) * 0.8, ob.label)
			root.add_child(m)
			_nodes[mk] = m
		if ob.type in ["pickup", "collect"]:
			var pts: Array = ob.points
			for j in pts.size():
				var pk := "pickup:%d:%d" % [i, j]
				if j in ob.spawned or _nodes.has(pk):
					continue
				if _flat_dist(pp, pts[j]) > 160.0:
					continue
				var shape := str(ob.def.get("shape", "box"))
				var tint := Color(str(ob.def.get("color", "#B98A5A")))
				var pu: Area3D = load("res://missions/pickup.gd").make(str(ob.def.get("item", "item")), str(ob.def.get("item_name", "Item")), pts[j], shape, tint)
				pu.verb = str(ob.def.get("verb", "Pick up"))
				root.add_child(pu)
				_nodes[pk] = pu
				var oi := i
				var pj := j
				pu.picked.connect(func(_k): _nodes.erase("pickup:%d:%d" % [oi, pj]); on_pickup(oi, pj))
				var m: Node3D = load("res://missions/marker.gd").make(_marker_kind(), pts[j], 0.9)
				m.show_column = ob.type == "pickup"
				root.add_child(m)
				_nodes[pk + ":m"] = m


func _ensure_actor_marker(key: String) -> void:
	var a := actor_node(key)
	if a == null or a.has_node("MissionMarker"):
		return
	var m: Node3D = load("res://missions/marker.gd").make(_marker_kind(), Vector3.ZERO, 0.6)
	m.name = "MissionMarker"
	m.show_column = false
	a.add_child(m)
	m.position = Vector3(0, 0.6, 0)


func _apply_behavior(key: String, a: Node3D) -> void:
	var b := str(actors[key].behavior)
	var opts := {}
	for ob in objectives:
		if ob.done:
			continue
		if ob.type == "tail" and str(ob.def.get("actor", "")) == key:
			b = "route"
			opts.route = ob.route
		elif ob.type == "chase" and str(ob.def.get("actor", "")) == key:
			b = "flee"
			opts.speed = float(ob.def.get("speed", 1.0))
		elif ob.type == "follow" and str(ob.def.get("actor", "")) == key:
			b = "follow"
	if b == "goto" and actors[key].has("goto"):
		opts.target = actors[key].goto
	a.set_behavior(b, opts)


func _marker_kind() -> String:
	return str(def.get("kind", "side")) if def.get("kind", "") != "main" else "main"


func _clear_objective_nodes(i: int) -> void:
	for k in _nodes.keys():
		var ks := str(k)
		if ks == "marker:%d" % i or ks.begins_with("pickup:%d:" % i):
			_free_node(ks)
	for key in actors:
		var a := actor_node(key)
		if a and a.has_node("MissionMarker"):
			a.get_node("MissionMarker").queue_free()


func _clear_stage_nodes() -> void:
	for k in _nodes.keys():
		if not str(k).begins_with("actor:"):
			_free_node(str(k))
	for key in actors:
		var a := actor_node(key)
		if a:
			if a.has_node("MissionMarker"):
				a.get_node("MissionMarker").free()
			_apply_behavior(key, a)


func clear_world() -> void:
	for k in _nodes.keys():
		_free_node(str(k))


func _free_node(k: String) -> void:
	var n: Node = _nodes.get(k)
	if n and is_instance_valid(n):
		n.queue_free()
	_nodes.erase(k)


# --------------------------------------------------------------------------------------------
# Helpers and save
# --------------------------------------------------------------------------------------------

func _has_item(k: String) -> bool:
	return items.has(k)


func _place_ok(tags: Array) -> bool:
	var life := _node("Life")
	return life == null or life.place_matches(tags)


func _player_building() -> String:
	var life := _node("Life")
	return str(life.place.get("building_id", "")) if life else ""


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _hour() -> int:
	return int(GameClock.hour)


func _day() -> int:
	return int(GameClock.day)


func _node(n: String) -> Node:
	return _missions.get_node_or_null("/root/" + n) if _missions else null


static func _v3(v: Variant) -> Variant:
	if v is Vector3:
		return [v.x, v.y, v.z]
	return v


static func _from_v3(v: Variant) -> Vector3:
	if v is Array and v.size() == 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return Vector3.ZERO


func to_save() -> Dictionary:
	var acts := {}
	for k in actors:
		var a: Dictionary = actors[k]
		acts[k] = {"npc_id": a.npc_id, "name": a.name, "pos": _v3(a.pos), "behavior": a.behavior,
			"spawned": a.spawned, "spawn_stage": a.spawn_stage, "place": a.get("place", ""),
			"start_pos": _v3(a.get("start_pos", a.pos)), "custom": a.record if not str(a.npc_id).begins_with("npc_") else {}}
	var cp := checkpoint.duplicate(true)
	return {"id": id, "stage_i": stage_i, "vars": vars, "items": items, "clues": clues, "actors": acts,
		"attempts": attempts, "started_day": started_day, "checkpoint": cp, "seed": rng.seed,
		"progress": objectives.map(func(o): return {"done": o.done, "progress": o.progress, "spawned": o.spawned})}


func from_save(d: Dictionary) -> void:
	vars = d.get("vars", {})
	items = d.get("items", [])
	clues = d.get("clues", [])
	attempts = int(d.get("attempts", 1))
	started_day = int(d.get("started_day", 0))
	checkpoint = d.get("checkpoint", {})
	rng.seed = int(d.get("seed", rng.seed))
	for k in d.get("actors", {}):
		var a: Dictionary = d.actors[k]
		var rec: Dictionary = a.get("custom", {})
		if str(a.npc_id).begins_with("npc_"):
			rec = _missions.record_for(str(a.npc_id))
		actors[k] = {"npc_id": a.npc_id, "name": a.name, "pos": _from_v3(a.pos), "behavior": a.behavior,
			"spawned": a.spawned, "spawn_stage": a.get("spawn_stage", ""), "place": a.get("place", ""),
			"start_pos": _from_v3(a.get("start_pos", a.pos)), "record": rec}
	# Resume at the start of the saved stage (simpler and robust): objectives restart, done ones re-check.
	var saved_progress: Array = d.get("progress", [])
	_enter_stage(int(d.get("stage_i", 0)))
	for i in mini(saved_progress.size(), objectives.size()):
		var sp: Dictionary = saved_progress[i]
		objectives[i].progress = int(sp.get("progress", 0))
		objectives[i].spawned = sp.get("spawned", [])
		if bool(sp.get("done", false)):
			objectives[i].done = true
	_emit_text()
