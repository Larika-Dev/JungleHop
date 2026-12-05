## Missions: the mission and quest framework (autoload).
##
##   Missions="*res://missions/missions.gd"
##
## Hand-written missions live in res://missions/data/*.json (main story, side missions, job missions);
## procedural ones (NPC requests, courier gigs, random encounters) come from procedural.gd at run
## time and use the same format. See missions/INTERFACES.md for the data format and the API the
## phone, pause menu and other systems use.
extends Node

const Run = preload("res://missions/mission_run.gd")
const Loc = preload("res://missions/locations.gd")
const Procedural = preload("res://missions/procedural.gd")
const DATA_DIR := "res://missions/data"
const MAX_ACTIVE := 3
const GIVER_SPAWN_M := 80.0

signal mission_available(id: String)
signal mission_started(id: String)
signal objective_changed(id: String, text: String)
signal mission_completed(id: String, rewards: Dictionary)
signal mission_failed(id: String, reason: String)
signal mission_abandoned(id: String)
signal tracked_changed(id: String)
## An NPC asks the player a favor (phone text, call). Accept with Missions.accept(mission_id).
signal npc_request(npc_id: String, mission_id: String, text: String)

var defs := {}              # id -> def (data files + procedural)
var runs := {}              # id -> Run (active)
var completed := {}         # id -> times completed
var history: Array = []     # [{id, title, kind, result, day, time, reason, rewards, attempts, outcome}]
var offers := {}            # id -> {npc_id, name, pos: Vector3, record, day}
var failed_runs := {}       # id -> Run kept for "retry from checkpoint"
var tracked := ""
var flags := {}
var rng := RandomNumberGenerator.new()
var hooks := {}             # name -> Callable(run) for "call" effects
var procedural: RefCounted
var _world_root: Node3D
var _giver_nodes := {}      # id -> actor node
var _giver_markers := {}    # id -> marker
var _tick_acc := 0.0
var _hud: CanvasLayer
var _last_minute := -1
var _dialogue_open := false


func _ready() -> void:
	rng.randomize()
	add_to_group("map_overlay")
	_load_defs()
	procedural = Procedural.new()
	procedural.setup(self)
	_hook_up.call_deferred()
	if not InputMap.has_action("journal"):
		InputMap.add_action("journal")
		var ev := InputEventKey.new()
		ev.keycode = KEY_J
		InputMap.action_add_event("journal", ev)


func _hook_up() -> void:
	GameState.register_saveable("missions", self)
	GameState.world_ready.connect(_on_world_ready)
	if GameState.has_signal("game_started"):
		GameState.game_started.connect(_on_game_started)
	var life := get_node_or_null("/root/Life")
	if life and life.get("actions") and life.actions.has_signal("action_finished"):
		life.actions.action_finished.connect(func(aid, _t, res):
			event("action", {"id": str(aid), "success": bool(res.get("success", true)) if res is Dictionary else true}))
	var law := get_node_or_null("/root/Law")
	if law:
		law.crime_committed.connect(func(cid, _o): event("crime", {"id": str(cid)}))
		law.npc_harmed.connect(func(nid, _h, _c):
			for r in runs.values():
				r.on_npc_harmed(str(nid)))
	var js := get_node_or_null("/root/JobSystem")
	if js:
		if js.has_signal("shift_ended"):
			js.shift_ended.connect(func(jid, summary):
				var role := str(js.get_job(jid).get("role", "")) if js.has_method("get_job") else ""
				event("shift_ended", {"job_id": jid, "role": role, "summary": summary}))
		if js.has_signal("hired"):
			js.hired.connect(func(jid, _r): event("hired", {"job_id": jid}))
		if js.has_signal("promoted"):
			js.promoted.connect(func(jid, _r, _t): event("promoted", {"job_id": jid}))
	if GameClock.has_signal("minute_passed"):
		GameClock.minute_passed.connect(_on_minute)
	if life and life.get("actions"):
		_register_life_actions(life)


func _register_life_actions(life: Node) -> void:
	life.actions.register({"id": "check_delivery_gigs", "name": "Check delivery gigs", "category": "work", "target": "place",
		"place": ["takeout", "pizza", "tacos", "deli"], "minutes": 0, "message": "You check the delivery board."})
	life.actions.set_handler("check_delivery_gigs", func(_def, _t, result):
		var bid := str(life.place.get("building_id", ""))
		procedural.make_courier_gig.call_deferred(bid)
		return result)
	life.actions.register({"id": "mission_journal", "name": "Mission journal", "category": "self", "target": "self", "minutes": 0})
	life.actions.set_handler("mission_journal", func(_def, _t, result):
		open_journal.call_deferred()
		return result)


func _on_game_started() -> void:
	pass


func _on_world_ready(world: Node3D) -> void:
	_world_root = Node3D.new()
	_world_root.name = "Missions"
	world.add_child(_world_root)
	_giver_nodes.clear()
	_giver_markers.clear()
	if DisplayServer.get_name() != "headless" or OS.has_feature("missions_hud"):
		_ensure_hud()


func _ensure_hud() -> void:
	if _hud and is_instance_valid(_hud):
		return
	_hud = load("res://missions/ui/mission_hud.gd").new()
	_hud.name = "MissionHUD"
	add_child(_hud)


## Map screen points: the tracked objective, other active objectives, and mission givers.
func map_points() -> Array:
	var out: Array = []
	var mk: Script = load("res://missions/marker.gd")
	for id in runs:
		var wp: Dictionary = runs[id].waypoint()
		if not wp.is_empty():
			out.append({"pos": wp.pos, "color": mk.COLORS.get(str(runs[id].def.kind), Color.WHITE),
				"label": ("> " if id == tracked else "") + str(runs[id].def.title)})
	for id in offers:
		var d := def_of(id)
		out.append({"pos": offers[id].pos, "color": mk.COLORS.get(str(d.get("kind", "side")), Color.WHITE), "label": str(d.get("title", id))})
	return out


func world_root() -> Node3D:
	if _world_root and is_instance_valid(_world_root):
		return _world_root
	return null


# --------------------------------------------------------------------------------------------
# Data
# --------------------------------------------------------------------------------------------

func _load_defs() -> void:
	var dir := DirAccess.open(DATA_DIR)
	if dir == null:
		return
	for f in dir.get_files():
		if not f.ends_with(".json"):
			continue
		var txt := FileAccess.get_file_as_string(DATA_DIR + "/" + f)
		var data: Variant = JSON.parse_string(txt)
		if data == null:
			push_error("Missions: bad JSON in " + f)
			continue
		var list: Array = data if data is Array else data.get("missions", [])
		for m in list:
			register(m)


## Add a mission definition at run time (other systems, procedural content).
func register(d: Dictionary) -> void:
	if not d.has("id"):
		return
	if not d.has("kind"):
		d["kind"] = "side"
	defs[str(d.id)] = d


## For the jobs thread: a mission tied to a job role becomes available while the player holds that job.
func register_job_mission(job_role: String, d: Dictionary) -> void:
	d["kind"] = "job"
	var req: Dictionary = d.get("requires", {})
	req["job_role"] = job_role
	d["requires"] = req
	register(d)


func def_of(id: String) -> Dictionary:
	return defs.get(id, {})


# --------------------------------------------------------------------------------------------
# Public API (phone, pause menu, other systems)
# --------------------------------------------------------------------------------------------

func active() -> Array:
	var out: Array = []
	for id in runs:
		out.append(_summary(id))
	return out


func available() -> Array:
	var out: Array = []
	for id in defs:
		if is_available(id):
			out.append(_summary(id))
	out.sort_custom(func(a, b): return _kind_rank(a.kind) < _kind_rank(b.kind))
	return out


func history_list() -> Array:
	return history.duplicate()


## Phone/UI alias.
func history_entries() -> Array:
	return history_list()


func is_active(id: String) -> bool:
	return runs.has(id)


func is_completed(id: String) -> bool:
	return completed.has(id)


func run_of(id: String) -> RefCounted:
	return runs.get(id)


func track(id: String) -> void:
	if runs.has(id):
		tracked = id
		tracked_changed.emit(id)


## Waypoint to a mission giver (from the journal or phone).
var tracked_offer := ""


func track_offer(id: String) -> void:
	tracked_offer = id
	tracked_changed.emit(id)


## What the HUD arrow points at: the tracked mission's objective, else a tracked offer.
func waypoint() -> Dictionary:
	var r := tracked_run()
	if r:
		return r.waypoint()
	if offers.has(tracked_offer):
		var o: Dictionary = offers[tracked_offer]
		if Vector2(o.pos.x, o.pos.z).distance_to(Vector2(Loc.player_pos().x, Loc.player_pos().z)) < 3.0:
			tracked_offer = ""
			return {}
		return {"pos": o.pos, "label": "Talk to " + str(o.name)}
	return {}


func tracked_run() -> RefCounted:
	if runs.has(tracked):
		return runs[tracked]
	for id in runs:
		tracked = id
		return runs[id]
	return null


## Start a mission now (phone accept, debug, tests). Missions with a giver normally start from
## the briefing conversation; this skips it.
func accept(id: String) -> bool:
	if runs.has(id) or not defs.has(id):
		return false
	var why := blocked_reason(id)
	if why != "":
		UI.notify(why)
		return false
	_start(id)
	return true


func decline(id: String) -> void:
	var d := def_of(id)
	if d.get("procedural", false):
		defs.erase(id)
	offers.erase(id)
	_free_giver(id)


func abandon(id: String) -> void:
	if not runs.has(id):
		return
	var r: RefCounted = runs[id]
	r.abandon()


## Retry a failed mission from its last checkpoint.
func retry(id: String) -> bool:
	if not failed_runs.has(id) or runs.size() >= MAX_ACTIVE:
		return false
	var r: RefCounted = failed_runs[id]
	failed_runs.erase(id)
	runs[id] = r
	r.restore_checkpoint()
	tracked = id
	UI.notify("Retrying: " + str(r.def.title))
	mission_started.emit(id)
	return true


## Opens the J journal.
func open_journal() -> void:
	if UI.is_panel_open():
		return
	UI.open_panel(make_journal_control())


func make_journal_control() -> Control:
	return load("res://missions/ui/journal.gd").new()


func blocked_reason(id: String) -> String:
	var d := def_of(id)
	if d.is_empty():
		return "Unknown mission"
	if runs.size() >= MAX_ACTIVE:
		return "You already have %d missions going. Finish or drop one (J)." % MAX_ACTIVE
	if str(d.kind) == "main":
		for rid in runs:
			if str(runs[rid].def.kind) == "main":
				return "Finish the current story mission first."
	var law := get_node_or_null("/root/Law")
	if law and int(law.wanted()) > 0 and not d.get("allow_wanted", false):
		return "Not while the police are after you."
	return ""


func is_available(id: String) -> bool:
	if runs.has(id) or failed_runs.has(id):
		return false
	var d := def_of(id)
	if d.is_empty() or d.get("hidden", false):
		return false
	if completed.has(id) and not d.get("repeatable", false):
		return false
	if d.get("repeatable", false) and completed.has(id):
		var cd := int(d.get("cooldown_days", 1))
		var last := int(_last_history_day(id))
		if GameClock.day - last < cd:
			return false
	return requirements_met(d.get("requires", {}))


func requirements_met(req: Dictionary) -> bool:
	for m in req.get("missions", []):
		if not completed.has(str(m)):
			return false
	for m in req.get("not_missions", []):
		if completed.has(str(m)):
			return false
	for f in req.get("flags", {}):
		if get_flag(str(f)) != req.flags[f]:
			return false
	if req.has("min_day") and GameClock.day < int(req.min_day):
		return false
	if req.has("weekdays") and not (GameClock.weekday in req.weekdays):
		return false
	var life := get_node_or_null("/root/Life")
	if req.has("min_reputation") and life and life.get("standing"):
		if int(life.standing.reputation()) < int(req.min_reputation):
			return false
	var js := get_node_or_null("/root/JobSystem")
	if req.has("employed"):
		var emp: bool = js != null and not (js.get("employment") as Dictionary if js.get("employment") is Dictionary else {}).is_empty()
		if emp != bool(req.employed):
			return false
	if req.has("job_role"):
		if js == null or not _holds_role(js, str(req.job_role)):
			return false
	return true


func _holds_role(js: Node, role: String) -> bool:
	var emp: Variant = js.get("employment")
	if not (emp is Dictionary):
		return false
	for jid in emp:
		if str(js.get_job(jid).get("role", "")) == role or str(jid).ends_with(":" + role):
			return true
	return false


func _summary(id: String) -> Dictionary:
	var d := def_of(id)
	var s := {"id": id, "title": str(d.get("title", id)), "kind": str(d.get("kind", "side")),
		"description": str(d.get("description", "")), "giver": "", "objective": "", "location": Vector3.ZERO,
		"rewards": d.get("rewards", {}), "active": runs.has(id), "tracked": tracked == id}
	if runs.has(id):
		var r: RefCounted = runs[id]
		s.objective = r.current_text()
		s.location = r.waypoint().get("pos", Vector3.ZERO)
		s.clues = r.clues
		s.giver = r.actor_name(str(d.get("giver", ""))) if d.has("giver") else ""
	elif offers.has(id):
		s.giver = str(offers[id].name)
		s.location = offers[id].pos
		s.objective = "Talk to %s" % s.giver
	return s


static func _kind_rank(k: String) -> int:
	return ["main", "side", "job", "request", "delivery", "encounter"].find(k)


# --------------------------------------------------------------------------------------------
# Running missions
# --------------------------------------------------------------------------------------------

func _start(id: String) -> RefCounted:
	var d := def_of(id)
	var r: RefCounted = Run.new()
	r.setup(d, self, hash(id) ^ GameClock.day ^ rng.randi())
	# A giver who was standing around for the offer keeps their identity and spot.
	if offers.has(id) and d.has("giver"):
		var o: Dictionary = offers[id]
		r.actors[str(d.giver)] = {"npc_id": o.npc_id, "name": o.name, "pos": o.pos, "behavior": "idle",
			"record": o.record, "spawned": true, "spawn_stage": "", "place": o.get("place", "")}
	offers.erase(id)
	_free_giver(id)
	runs[id] = r
	r.objective_changed.connect(func(t): objective_changed.emit(id, t))
	r.finished.connect(func(passed, reason): _on_run_finished(id, passed, reason))
	tracked = id
	mission_started.emit(id)
	if _hud:
		_hud.show_title(str(d.get("title", id)), str(d.get("kind", "side")))
	r.start()
	return r


func _on_run_finished(id: String, passed: bool, reason: String) -> void:
	var r: RefCounted = runs.get(id)
	runs.erase(id)
	if tracked == id:
		tracked = ""
		tracked_run()
	var d := def_of(id)
	var entry := {"id": id, "title": str(d.get("title", id)), "kind": str(d.get("kind", "side")),
		"day": GameClock.day, "time": GameClock.time_string(), "attempts": r.attempts if r else 1,
		"result": "passed" if passed else ("abandoned" if reason == "Abandoned" else "failed"),
		"reason": reason, "rewards": {}, "outcome": ""}
	if passed:
		var rw := _rewards_for(d, r)
		_grant(rw, r)
		entry.rewards = rw
		entry.outcome = str(rw.get("outcome", ""))
		completed[id] = int(completed.get(id, 0)) + 1
		history.push_front(entry)
		if d.has("on_pass_hook") and r:
			call_hook(str(d.on_pass_hook), r)
		mission_completed.emit(id, rw)
		if _hud:
			_hud.show_result(true, str(d.get("title", id)), rw, "", id)
		for u in rw.get("unlock", []):
			if is_available(str(u)):
				mission_available.emit(str(u))
	else:
		history.push_front(entry)
		if reason == "Abandoned":
			mission_abandoned.emit(id)
			if d.get("procedural", false):
				defs.erase(id)
		else:
			if float(d.get("on_fail_money", 0)) != 0.0:
				give_money(float(d.on_fail_money), str(d.get("title", id)))
			mission_failed.emit(id, reason)
			var can_retry: bool = not d.get("no_retry", false) and r != null
			if can_retry:
				failed_runs[id] = r
			elif d.get("procedural", false):
				defs.erase(id)
			if _hud:
				_hud.show_result(false, str(d.get("title", id)), {}, reason, id if can_retry else "")
	if history.size() > 200:
		history.resize(200)


## Retry window closed without retrying: the mission becomes available again from the start.
func give_up_retry(id: String) -> void:
	failed_runs.erase(id)
	if def_of(id).get("procedural", false):
		defs.erase(id)


func _rewards_for(d: Dictionary, r: RefCounted) -> Dictionary:
	var rw: Dictionary = (d.get("rewards", {}) as Dictionary).duplicate(true)
	var by: Dictionary = d.get("rewards_by", {})
	if not by.is_empty() and r:
		var v := str(r.vars.get(str(by.get("var", "")), ""))
		var extra: Dictionary = by.get("cases", {}).get(v, {})
		for k in extra:
			if k in ["money", "reputation"]:
				rw[k] = float(rw.get(k, 0)) + float(extra[k])
			elif extra[k] is Dictionary and rw.get(k) is Dictionary:
				var m: Dictionary = rw[k]
				m.merge(extra[k], true)
			elif extra[k] is Array and rw.get(k) is Array:
				(rw[k] as Array).append_array(extra[k])
			else:
				rw[k] = extra[k]
	# Timed deliveries pay a bonus for time left.
	if r and r.vars.has("_time_bonus"):
		rw["money"] = float(rw.get("money", 0)) + float(r.vars._time_bonus)
	return rw


func _grant(rw: Dictionary, r: RefCounted) -> void:
	var life := get_node_or_null("/root/Life")
	if float(rw.get("money", 0)) != 0.0:
		give_money(float(rw.money), "Mission: " + str(r.def.title) if r else "Mission")
	if int(rw.get("reputation", 0)) != 0:
		add_reputation(int(rw.reputation))
	if life:
		for s in rw.get("skills", {}):
			if life.get("skills"):
				life.skills.add_xp(str(s), float(rw.skills[s]))
		for n in rw.get("needs", {}):
			life.apply_need_delta(str(n), float(rw.needs[n]))
		for st in rw.get("standing", {}):
			if life.get("standing"):
				life.standing.change(str(st), float(rw.standing[st]))
	if r:
		for k in rw.get("rel", {}):
			change_rel(str(r.actors.get(k, {}).get("npc_id", "")), float(rw.rel[k]), 0.0, str(r.def.title))
	for f in rw.get("flags", {}):
		set_flag(str(f), rw.flags[f])
	for it in rw.get("items", []):
		inventory_add(str(it), str(it))


# --------------------------------------------------------------------------------------------
# Events and ticking
# --------------------------------------------------------------------------------------------

## Forward a game event to every active mission. kind: action | crime | shift_ended | hired |
## promoted | event_attended | activity. Other systems may call this directly too.
func event(kind: String, data: Dictionary) -> void:
	for r in runs.values().duplicate():
		r.on_event(kind, data)


func _process(delta: float) -> void:
	if GameState.get("in_game") == false:
		return
	if UI.is_panel_open() and _dialogue_open:
		return
	for r in runs.values().duplicate():
		r.process(delta)
	_tick_acc += delta
	if _tick_acc >= 0.5:
		_tick_acc = 0.0
		_update_givers()


func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("journal") and GameState.get("in_game") and not UI.is_panel_open():
		open_journal()
		get_viewport().set_input_as_handled()


func _on_minute(_t) -> void:
	var m := int(GameClock.total_minutes)
	if m == _last_minute:
		return
	_last_minute = m
	if procedural:
		procedural.tick_minute()
	if GameClock.minute == 0:
		_refresh_offers()


# --------------------------------------------------------------------------------------------
# Givers and offers (markers in the world for available missions)
# --------------------------------------------------------------------------------------------

func _refresh_offers() -> void:
	for id in defs:
		var d: Dictionary = defs[id]
		if not d.has("giver") or not is_available(id):
			if offers.has(id) and not runs.has(id) and not is_available(id):
				offers.erase(id)
				_free_giver(id)
			continue
		if offers.has(id):
			continue
		var spec: Dictionary = d.get("actors", {}).get(str(d.giver), {})
		var orng := RandomNumberGenerator.new()
		orng.seed = hash(str(id)) ^ GameClock.day
		var rec := cast_actor(spec, orng, {})
		var at := Loc.resolve(spec.get("at", {"near_player": [30, 60]}), orng, {})
		if at.pos == Vector3.ZERO:
			continue
		offers[id] = {"npc_id": str(rec.get("npc_id", "")), "name": str(rec.get("display_name", "Someone")),
			"pos": at.pos, "record": rec, "day": GameClock.day, "place": at.label}
		mission_available.emit(id)


func _update_givers() -> void:
	if offers.is_empty() and _giver_nodes.is_empty():
		_refresh_offers()
	var root := world_root()
	if root == null:
		return
	var pp := Loc.player_pos()
	for id in offers.keys():
		var o: Dictionary = offers[id]
		var d := def_of(id)
		if not _hours_ok(d.get("giver_hours", [0, 24])):
			_free_giver(id)
			continue
		var dist := Vector2(pp.x - o.pos.x, pp.z - o.pos.z).length()
		if not _giver_markers.has(id) and dist < 400.0:
			var mk: Node3D = load("res://missions/marker.gd").make(str(d.get("kind", "side")), o.pos + Vector3(0, 0, 0), 1.2, str(d.title))
			root.add_child(mk)
			_giver_markers[id] = mk
		elif _giver_markers.has(id) and dist > 480.0:
			_giver_markers[id].queue_free()
			_giver_markers.erase(id)
		if not _giver_nodes.has(id) and dist < GIVER_SPAWN_M:
			var a: Node3D = load("res://missions/mission_actor.gd").make("giver", o.record, o.pos, id)
			root.add_child(a)
			var mid := str(id)
			a.talk_handler = func(_act): _brief(mid)
			a.talk_label = str(d.get("talk_label", "Talk: " + str(d.title)))
			_giver_nodes[id] = a
		elif _giver_nodes.has(id) and dist > GIVER_SPAWN_M + 40.0:
			_giver_nodes[id].queue_free()
			_giver_nodes.erase(id)


func _free_giver(id: String) -> void:
	if _giver_nodes.has(id):
		if is_instance_valid(_giver_nodes[id]):
			_giver_nodes[id].queue_free()
		_giver_nodes.erase(id)
	if _giver_markers.has(id):
		if is_instance_valid(_giver_markers[id]):
			_giver_markers[id].queue_free()
		_giver_markers.erase(id)


func _hours_ok(h: Array) -> bool:
	var hr := int(GameClock.hour)
	var a := int(h[0])
	var b := int(h[1])
	return (hr >= a and hr < b) if a <= b else (hr >= a or hr < b)


## The briefing conversation with a giver: options with "accept": true start the mission.
func _brief(id: String) -> void:
	var d := def_of(id)
	var why := blocked_reason(id)
	var o: Dictionary = offers.get(id, {})
	var giver_name := str(o.get("name", "Someone"))
	var nodes: Dictionary = d.get("dialogue", {})
	if not nodes.has("brief"):
		nodes = nodes.duplicate()
		nodes["brief"] = {"speaker": "giver", "text": str(d.get("description", "Can you help me out?")),
			"options": [{"text": "I'm in.", "accept": true}, {"text": "Not right now.", "decline": true}]}
	if why != "":
		UI.notify(why)
		return
	var names := {"giver": giver_name, str(d.get("giver", "giver")): giver_name}
	open_dialogue(nodes, "brief", names, func(res: Dictionary):
		if res.get("accept", false):
			var r := _start(id)
			if r:
				for k in res.get("vars", {}):
					r.vars[k] = res.vars[k]
				r.run_effects(res.get("effects", [])))


# --------------------------------------------------------------------------------------------
# Dialogue
# --------------------------------------------------------------------------------------------

## Player talks to a mission actor: the open talk/deliver objective for that actor decides the
## conversation. Without one, the actor says a short line.
func talk_to_actor(r: RefCounted, key: String) -> void:
	var node_id := ""
	for ob in r.objectives:
		if ob.done:
			continue
		if ob.type == "talk" and str(ob.def.get("actor", "")) == key:
			node_id = str(ob.def.get("node", ""))
			if node_id == "":
				node_id = "_auto"
			break
		if ob.type == "deliver" and str(ob.get("actor_target", "")) == key:
			if r.items.has(str(ob.def.item)):
				node_id = str(ob.def.get("node", "_auto_deliver"))
			else:
				UI.notify("You don't have the %s yet." % str(ob.def.get("item_name", "item")).to_lower())
				return
			break
	if node_id == "":
		var idle_line := str(r.def.get("actors", {}).get(key, {}).get("idle_line", "Let's keep going."))
		UI.notify("%s: \"%s\"" % [r.actor_name(key), r._fill(idle_line)])
		return
	var nodes: Dictionary = r.def.get("dialogue", {})
	if node_id.begins_with("_auto"):
		nodes = nodes.duplicate()
		var txt := "Thanks, that's it." if node_id == "_auto_deliver" else "Okay, let's do this."
		nodes[node_id] = {"speaker": key, "text": txt, "options": [{"text": "Sure.", "end": true}]}
	var names := {}
	for k in r.actors:
		names[k] = r.actor_name(k)
	r.paused_dialogue = true
	open_dialogue(nodes, node_id, names, func(res: Dictionary):
		for k in res.get("vars", {}):
			r.vars[k] = res.vars[k]
		r.run_effects(res.get("effects", []))
		r.on_dialogue_done(key, node_id, res), r)


## Opens the mission conversation panel. on_done(result) gets
## {accept, decline, vars: {}, effects: [], fail, fail_reason, path: [node ids]}.
func open_dialogue(nodes: Dictionary, start: String, names: Dictionary, on_done: Callable, run: RefCounted = null) -> Control:
	var panel: Control = load("res://missions/ui/mission_dialogue.gd").new()
	panel.setup(nodes, start, names, run)
	_dialogue_open = true
	panel.done.connect(func(res):
		_dialogue_open = false
		on_done.call(res))
	if get_node_or_null("/root/UI"):
		UI.open_panel(panel)
	else:
		add_child(panel)
	return panel


# --------------------------------------------------------------------------------------------
# Casting actors from the population
# --------------------------------------------------------------------------------------------

## spec.pick: {"npc_id": id} | {"worker_at": business type | building id} | {"resident_near": "home"}
## | {"role": "student"} | {"custom": {name, sex, age, ...}} | {} (random adult).
func cast_actor(spec: Dictionary, r: RandomNumberGenerator, cast: Dictionary) -> Dictionary:
	var pick: Dictionary = spec.get("pick", {})
	var taken := {}
	for k in cast:
		taken[str(cast[k].get("npc_id", ""))] = true
	for id in runs:
		for k in runs[id].actors:
			taken[str(runs[id].actors[k].npc_id)] = true
	for oid in offers:
		taken[str(offers[oid].npc_id)] = true
	var rec := {}
	if pick.has("flag_npc") and str(get_flag(str(pick.flag_npc), "")) != "":
		var fid := str(get_flag(str(pick.flag_npc)))
		rec = record_for(fid) if fid.begins_with("npc_") else {}
		if rec.is_empty() and pick.has("custom"):
			rec = _custom_record(pick.custom, r)
	if not rec.is_empty():
		pass
	elif pick.has("custom"):
		rec = _custom_record(pick.custom, r)
	else:
		var npcs := get_node_or_null("/root/NPCs")
		if npcs and npcs.has_method("ensure_ready"):
			npcs.ensure_ready()
		var pop: Array = npcs.population if npcs else []
		var cands: Array = []
		if pick.has("npc_id") and npcs:
			var x: Dictionary = npcs.get_record(pick.npc_id)
			if not x.is_empty():
				cands = [x]
		elif pick.has("worker_at") and npcs:
			var bt := str(pick.worker_at)
			for b in CityData.buildings:
				var biz: Variant = b.get("business")
				if str(b.id) == bt or (biz is Dictionary and str(biz.get("type", "")) == bt):
					cands.append_array(npcs.workers_at(str(b.id)))
				if cands.size() > 30:
					break
		elif pick.has("resident_near") and npcs:
			var anchor := Loc.anchor(str(pick.resident_near), cast)
			for b in CityData.buildings_near(anchor, 120.0):
				cands.append_array(npcs.residents_of(str(b)))
		if cands.is_empty():
			for _i in 60:
				if pop.is_empty():
					break
				var x: Dictionary = pop[r.randi_range(0, pop.size() - 1)]
				var age := int(x.get("age", 30))
				if pick.has("role") and str(x.get("role", "")) != str(pick.role):
					continue
				if age >= int(pick.get("min_age", 18)) and age <= int(pick.get("max_age", 80)):
					cands.append(x)
					if cands.size() >= 8:
						break
		cands = cands.filter(func(x): return not taken.has(str(x.get("npc_id", ""))) and int(x.get("age", 30)) >= int(pick.get("min_age", 18)))
		if pick.has("sex"):
			var f := cands.filter(func(x): return str(x.get("sex", "")) == str(pick.sex))
			if not f.is_empty():
				cands = f
		if not cands.is_empty():
			rec = cands[r.randi_range(0, cands.size() - 1)]
		else:
			rec = _custom_record({"name": "Stranger"}, r)
	rec = rec.duplicate(true)
	if not rec.has("display_name"):
		rec["display_name"] = str(rec.get("name", "Someone"))
	if spec.has("name"):
		rec["display_name"] = str(spec.name)
	if spec.has("title"):
		rec["display_name"] = "%s %s" % [str(spec.title), str(rec.display_name).get_slice(" ", 1) if " " in str(rec.display_name) else str(rec.display_name)]
	return rec


func record_for(npc_id: String) -> Dictionary:
	var npcs := get_node_or_null("/root/NPCs")
	if npcs == null:
		return {"npc_id": npc_id, "display_name": npc_id}
	var x: Dictionary = npcs.get_record(npc_id)
	var rec := x.duplicate(true)
	if not rec.has("display_name"):
		rec["display_name"] = str(rec.get("name", npc_id))
	return rec


func _custom_record(c: Dictionary, r: RandomNumberGenerator) -> Dictionary:
	var prof := {"sex": str(c.get("sex", "male" if r.randf() < 0.5 else "female")),
		"height_cm": float(c.get("height_cm", r.randf_range(160, 188))), "build": float(c.get("build", r.randf_range(0.3, 0.7))),
		"skin": int(c.get("skin", r.randi_range(0, 5))), "hair_style": int(c.get("hair_style", r.randi_range(0, 7))),
		"hair_color": int(c.get("hair_color", r.randi_range(0, 4))), "muscle": int(c.get("muscle", 5)),
		"name": str(c.get("name", "Stranger")), "age": int(c.get("age", 35))}
	var rec := {}
	if ResourceLoader.exists("res://npc/npc_appearance.gd"):
		rec = load("res://npc/npc_appearance.gd").record_from_profile(prof)
	rec["npc_id"] = "mission_%s" % str(c.get("id", str(abs(hash(prof.name)) % 100000)))
	rec["display_name"] = prof.name
	rec["name"] = prof.name
	rec["age"] = prof.age
	if c.has("wardrobe"):
		rec["wardrobe"] = c.wardrobe
	if c.has("wardrobe_tint"):
		var t := {}
		for k in c.wardrobe_tint:
			t[k] = Color(str(c.wardrobe_tint[k]))
		rec["wardrobe_tint"] = t
	return rec


# --------------------------------------------------------------------------------------------
# Glue to other systems (all optional)
# --------------------------------------------------------------------------------------------

func give_money(amount: float, reason: String) -> void:
	var life := get_node_or_null("/root/Life")
	if life == null:
		return
	if amount >= 0.0:
		life.money.add(amount, reason)
	else:
		life.money.spend(-amount, reason)


func add_reputation(n: int) -> void:
	var life := get_node_or_null("/root/Life")
	if life and life.get("standing") and life.standing.has_method("add_reputation"):
		life.standing.add_reputation(n)


func change_rel(npc_id: String, friendship: float, romance: float, reason: String) -> void:
	var life := get_node_or_null("/root/Life")
	if life == null or npc_id == "" or life.get("relationships") == null:
		return
	life.relationships.change(npc_id, friendship, romance, reason)


func set_flag(k: String, v: Variant) -> void:
	flags[k] = v
	var life := get_node_or_null("/root/Life")
	if life:
		life.set_flag("missions." + k, v)


func get_flag(k: String, default: Variant = null) -> Variant:
	return flags.get(k, default)


func advance_minutes(n: int) -> void:
	var life := get_node_or_null("/root/Life")
	if life and life.get("clock"):
		life.clock.advance_minutes(n)
	else:
		GameClock.advance_minutes(n)


func inventory_add(key: String, item_id: String) -> void:
	var inv := get_node_or_null("/root/Inventory")
	if inv and item_id != "" and inv.has_method("add"):
		inv.add(item_id, 1)


func inventory_remove(key: String, item_id: String) -> void:
	var inv := get_node_or_null("/root/Inventory")
	if inv and item_id != "" and inv.has_method("remove"):
		inv.remove(item_id, 1)


func add_hook(name: String, c: Callable) -> void:
	hooks[name] = c


func call_hook(name: String, r: RefCounted) -> void:
	if hooks.has(name):
		hooks[name].call(r)
	elif procedural and procedural.has_method("hook_" + name):
		procedural.call("hook_" + name, r)


func _last_history_day(id: String) -> int:
	for h in history:
		if h.id == id and h.result == "passed":
			return int(h.day)
	return -9999


# --------------------------------------------------------------------------------------------
# Save
# --------------------------------------------------------------------------------------------

func save_data() -> Dictionary:
	var rs := {}
	for id in runs:
		rs[id] = runs[id].to_save()
	var proc_defs := {}
	for id in defs:
		if defs[id].get("procedural", false):
			proc_defs[id] = defs[id]
	var off := {}
	for id in offers:
		var o: Dictionary = offers[id]
		off[id] = {"npc_id": o.npc_id, "name": o.name, "pos": [o.pos.x, o.pos.y, o.pos.z], "day": o.day, "place": o.get("place", ""),
			"custom": o.record if not str(o.npc_id).begins_with("npc_") else {}}
	return {"runs": rs, "completed": completed, "history": history, "tracked": tracked, "flags": flags,
		"procedural_defs": proc_defs, "offers": off, "procedural": procedural.to_save() if procedural else {}}


func load_data(d: Dictionary) -> void:
	for r in runs.values():
		r.clear_world()
	runs.clear()
	failed_runs.clear()
	for id in offers.keys():
		_free_giver(id)
	offers.clear()
	completed = d.get("completed", {})
	history = d.get("history", [])
	flags = d.get("flags", {})
	for id in d.get("procedural_defs", {}):
		defs[id] = d.procedural_defs[id]
	for id in d.get("offers", {}):
		var o: Dictionary = d.offers[id]
		var rec: Dictionary = o.get("custom", {})
		if str(o.npc_id).begins_with("npc_"):
			rec = record_for(str(o.npc_id))
		offers[id] = {"npc_id": o.npc_id, "name": o.name, "pos": Vector3(float(o.pos[0]), float(o.pos[1]), float(o.pos[2])),
			"day": int(o.get("day", 0)), "record": rec, "place": o.get("place", "")}
	if procedural:
		procedural.from_save(d.get("procedural", {}))
	for id in d.get("runs", {}):
		if not defs.has(id):
			continue
		var r: RefCounted = Run.new()
		r.setup(defs[id], self, int(d.runs[id].get("seed", 1)))
		runs[id] = r
		r.objective_changed.connect(func(t): objective_changed.emit(id, t))
		r.finished.connect(func(passed, reason): _on_run_finished(id, passed, reason))
		r.from_save(d.runs[id])
	tracked = str(d.get("tracked", ""))
