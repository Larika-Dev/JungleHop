extends Node
## The player's smartphone. Autoload name: Phone. Open with P (rebindable).
##
## State it owns (saved through GameState as "phone"):
##   notifications, message threads (NPCs and services), call log, plans (meetups and dates
##   you arranged by text or call), reminders, a social feed, phone settings, battery, waypoint.
## It reads other systems when they exist and stubs gracefully when they don't:
##   Life (relationships, money, needs), NPCs (activity, position), JobSystem (listings,
##   applications, schedule, paystubs), Bank (balances, bills, transfers), Property, Vehicles,
##   Missions, Activities, Education, Law, Inventory (online shop, deliveries).
## API for other systems:
##   Phone.notify(app, title, body)          a notification (banner + list)
##   Phone.send_message(sender_id, text, opts) a text into a thread (sender = npc id or service id)
##   Phone.set_waypoint(pos, label)          GPS marker shown on the HUD and map
##   Phone.add_reminder(minute, text)        calendar reminder
##   Phone.open(app := "")                   open the phone (to an app)
## See phone/README.md.

signal notification_added(n: Dictionary)
signal messages_changed(thread_id: String)
signal call_incoming(call: Dictionary)
signal call_changed(call: Dictionary)
signal plans_changed
signal feed_changed
signal waypoint_changed(pos: Vector3, label: String)
signal battery_changed(level: float)

const NOTIF_MAX := 120
const THREAD_MAX := 80
const FEED_MAX := 60
const SERVICE_NAMES := {"mom": "Mom", "bank": "Bluebird Savings", "employer": "Work", "police": "Cathedral Mount PD",
	"school": "ONSU Registrar", "shop": "Mount Market", "missions": "Unknown number", "vehicles": "Mount Motors Service"}
const WALLPAPERS := [Color("#142B4E"), Color("#2F3F33"), Color("#6B1F1A"), Color("#3A3C3E"), Color("#4C7A8C"), Color("#B8577A")]
const MEET_RADIUS := 30.0

var notifications: Array = []     # [{id, app, title, body, t, read}]
var threads: Dictionary = {}      # id -> {id, name, kind: npc|service, messages: [{from, text, t, choices?, answered?, kind?}], unread}
var call_log: Array = []          # [{id, name, t, dir: out|in|missed, minutes}]
var plans: Array = []             # [{id, npc_id, name, kind: hangout|date, building_id, place, pos: [x,y,z], start, status}]
var reminders: Array = []         # [{id, t, text, fired}]
var feed: Array = []              # [{id, author_id, author, text, t, likes, liked}]
var settings := {"wallpaper": 0, "ringtone": true, "dnd": false, "h24": false,
	"notify": {"social": true, "bank": true, "jobs": true, "messages": true, "missions": true, "vehicles": true, "shop": true, "police": true}}
var battery: float = 100.0
var waypoint := Vector3.INF
var waypoint_label := ""
var followers := 0
var posts_made := 0
var current_call: Dictionary = {}
var _seq := 1
var _loaded := false
var _pending_replies: Array = []  # [{at, thread, text, choices, effects}]
var rng := RandomNumberGenerator.new()
var _layer: CanvasLayer
var _banner_box: VBoxContainer
var _gps: Label
var _ui: Control


func _ready() -> void:
	rng.randomize()
	process_mode = Node.PROCESS_MODE_ALWAYS
	if has_node("/root/GameState"):
		GameState.register_saveable("phone", self)
		GameState.game_started.connect(_on_game_started)
	if has_node("/root/GameClock"):
		GameClock.minute_passed.connect(_on_minute)
		GameClock.hour_passed.connect(_on_hour)
	_build_overlay()
	_hook_systems.call_deferred()


# ============================================================================ helpers
func now() -> float:
	return GameClock.total_minutes if has_node("/root/GameClock") else 0.0


func _life() -> Node:
	return get_node_or_null("/root/Life")


func _svc(n: String) -> Node:
	return get_node_or_null("/root/" + n)


func _id() -> String:
	_seq += 1
	return "p%d" % _seq


func player_name() -> String:
	return str(GameState.player_profile.get("name", "you")) if has_node("/root/GameState") else "you"


func npc_name(npc_id: String) -> String:
	var life := _life()
	if life and life.get("relationships"):
		var n: String = life.relationships.display_name(npc_id)
		if n != "" and n != npc_id:
			return n
	var npcs := _svc("NPCs")
	if npcs and npcs.has_method("get_record"):
		var r: Dictionary = npcs.get_record(npc_id)
		if not r.is_empty():
			return str(r.get("name", r.get("first_name", npc_id)))
	return npc_id


func first_name(npc_id: String) -> String:
	return npc_name(npc_id).split(" ")[0]


func is_dead() -> bool:
	return battery <= 0.0


func time_text(t: float) -> String:
	var mins := int(t) % 1440
	if settings.get("h24", false):
		return "%02d:%02d" % [mins / 60, mins % 60]
	return UiKit.clock(t)


# ============================================================================ notifications
func notify(app: String, title: String, body: String = "") -> Dictionary:
	var n := {"id": _id(), "app": app, "title": title, "body": body, "t": now(), "read": false}
	notifications.push_front(n)
	if notifications.size() > NOTIF_MAX:
		notifications.resize(NOTIF_MAX)
	notification_added.emit(n)
	var allowed: bool = settings.notify.get(app, true)
	if allowed and not settings.get("dnd", false) and not is_dead():
		_show_banner(n)
	return n


func unread_count(app: String = "") -> int:
	var c := 0
	for n in notifications:
		if not n.read and (app == "" or n.app == app):
			c += 1
	if app == "" or app == "messages":
		for t in threads.values():
			c += int(t.get("unread", 0)) if app == "messages" else 0
	return c


func unread_messages() -> int:
	var c := 0
	for t in threads.values():
		c += int(t.get("unread", 0))
	return c


func mark_read(app: String) -> void:
	for n in notifications:
		if app == "" or n.app == app:
			n.read = true


# ============================================================================ messages
func thread(id: String) -> Dictionary:
	if not threads.has(id):
		var service := SERVICE_NAMES.has(id) or id.begins_with("svc:")
		threads[id] = {"id": id, "name": SERVICE_NAMES.get(id, id.substr(4) if id.begins_with("svc:") else npc_name(id)),
			"kind": "service" if service else "npc", "messages": [], "unread": 0}
	return threads[id]


func threads_sorted() -> Array:
	var out: Array = threads.values()
	out.sort_custom(func(a, b): return _last_t(a) > _last_t(b))
	return out


func _last_t(t: Dictionary) -> float:
	return float(t.messages.back().t) if not t.messages.is_empty() else -1.0


## A text arrives (from an NPC or a service). opts: choices [{label, id}], silent, name.
func send_message(sender_id: String, text: String, opts: Dictionary = {}) -> Dictionary:
	var th := thread(sender_id)
	if opts.has("name"):
		th.name = str(opts.name)
	var m := {"from": "them", "text": text, "t": now()}
	if opts.has("choices"):
		m["choices"] = opts.choices
		m["answered"] = false
	if opts.has("kind"):
		m["kind"] = opts.kind
	if opts.has("data"):
		m["data"] = opts.data
	th.messages.append(m)
	if th.messages.size() > THREAD_MAX:
		th.messages.pop_front()
	th.unread = int(th.unread) + 1
	messages_changed.emit(sender_id)
	if not opts.get("silent", false):
		notify("messages", str(th.name), text)
	return m


func _my_message(thread_id: String, text: String) -> void:
	var th := thread(thread_id)
	th.messages.append({"from": "me", "text": text, "t": now()})
	messages_changed.emit(thread_id)


func open_thread(thread_id: String) -> void:
	if threads.has(thread_id):
		threads[thread_id].unread = 0
		messages_changed.emit(thread_id)


## Contacts: everyone whose number you have, plus services you've heard from.
func contacts() -> Array:
	var out: Array = []
	var life := _life()
	if life and life.get("relationships"):
		for id in life.relationships.people("has_number"):
			out.append({"id": str(id), "name": npc_name(str(id)), "kind": "npc", "tier": str(life.relationships.tier(str(id))),
				"romance": str(life.relationships.romance_tier(str(id)))})
		for flag in ["dating", "partner", "engaged", "married"]:
			for id in life.relationships.people(flag):
				if not out.any(func(c): return c.id == str(id)):
					out.append({"id": str(id), "name": npc_name(str(id)), "kind": "npc", "tier": str(life.relationships.tier(str(id))),
						"romance": str(life.relationships.romance_tier(str(id)))})
	out.sort_custom(func(a, b): return str(a.name) < str(b.name))
	out.push_front({"id": "mom", "name": "Mom", "kind": "service", "tier": "family", "romance": "none"})
	return out


func has_contact(npc_id: String) -> bool:
	for c in contacts():
		if c.id == npc_id:
			return true
	return false


## Options for texting someone first: [{id, label, ok, reason}]
func opener_options(npc_id: String) -> Array:
	var out: Array = []
	var life := _life()
	var R = life.relationships if life else null
	for o in PhoneTexts.OPENERS:
		var ok := true
		var reason := ""
		match str(o[2]):
			"crush":
				if R and (R.romance_tier(npc_id) == "none" or not R.is_adult(npc_id)):
					ok = false
					reason = "No spark yet"
			"negative":
				if R and R.friendship(npc_id) >= 0.0:
					ok = false
					reason = "Nothing to apologize for"
			"close_friend":
				if R and R.friendship(npc_id) < 60.0:
					ok = false
					reason = "Close friends only"
		if str(o[0]) in ["hangout", "date"] and _plan_with(npc_id) != {}:
			ok = false
			reason = "You already have plans"
		out.append({"id": str(o[0]), "label": str(o[1]), "ok": ok, "reason": reason})
	return out


## The player texts an NPC. For hangout/date pass place {building_id, name, pos} and start minute.
func text_npc(npc_id: String, opener: String, place: Dictionary = {}, start: float = -1.0) -> void:
	if is_dead():
		return
	var label := ""
	for o in PhoneTexts.OPENERS:
		if str(o[0]) == opener:
			label = str(o[1])
	if opener in ["hangout", "date"] and not place.is_empty():
		label += " %s at %s?" % [place.name, UiKit.when(start)]
	_my_message(npc_id, label)
	_drain(0.5)
	var delay := _reply_delay(npc_id)
	_pending_replies.append({"at": now() + delay, "npc": npc_id, "opener": opener, "place": place, "start": start})


func _reply_delay(npc_id: String) -> float:
	var act := _activity(npc_id)
	var h := GameClock.hour if has_node("/root/GameClock") else 12
	if act.contains("sleep") or h < 7:
		return maxf(float((7 - h + 24) % 24) * 60.0, 30.0) + rng.randf_range(0, 60)
	if act.contains("work") or act.contains("class"):
		return rng.randf_range(20, 90)
	return rng.randf_range(2, 25)


func _activity(npc_id: String) -> String:
	var npcs := _svc("NPCs")
	if npcs and npcs.has_method("activity_of") and npcs.get("ready_state"):
		return str(npcs.activity_of(npc_id))
	return ""


## How likely an NPC says yes: friendship, romance, traits, mood of the hour.
func _yes_chance(npc_id: String, opener: String) -> float:
	var life := _life()
	if life == null:
		return 0.5
	var R = life.relationships
	var f: float = R.friendship(npc_id)
	var r: float = R.romance(npc_id)
	var c := 0.35 + f / 160.0
	match opener:
		"date", "flirt":
			c = 0.1 + r / 90.0 + f / 400.0 + (life.body.attractiveness() - 5.0) * 0.04
		"apologize":
			c = 0.5 + R.trait_value(npc_id, "kind") * 0.35
		"favor":
			c = 0.2 + f / 140.0
		"hangout":
			c += R.trait_value(npc_id, "outgoing") * 0.15
	if R.has_flag(npc_id, "partner") or R.has_flag(npc_id, "married"):
		c += 0.3
	return clampf(c, 0.05, 0.95)


func _deliver_reply(p: Dictionary) -> void:
	var nid := str(p.npc)
	var life := _life()
	var R = life.relationships if life else null
	var opener := str(p.opener)
	var yes := rng.randf() < _yes_chance(nid, opener)
	var vars := {"me": player_name(), "name": first_name(nid), "place": str(p.get("place", {}).get("name", "")),
		"time": UiKit.when(float(p.get("start", 0.0)))}
	var text := ""
	var df := 0.0
	var dr := 0.0
	match opener:
		"chat":
			var act := PhoneTexts.activity_word(_activity(nid))
			vars["activity"] = act
			vars["activity_cap"] = act.capitalize()
			text = PhoneTexts.pick(PhoneTexts.CHAT_REPLY.good if yes or R == null or R.friendship(nid) > -20 else PhoneTexts.CHAT_REPLY.bad, rng)
			df = 2.0
		"share_news":
			text = PhoneTexts.pick(PhoneTexts.NEWS_REPLY, rng)
			df = 2.5
		"hangout", "date":
			if yes:
				text = PhoneTexts.pick(PhoneTexts.DATE_YES if opener == "date" else PhoneTexts.HANGOUT_YES, rng)
				add_plan(nid, opener, p.place, float(p.start))
				df = 2.0
				dr = 2.0 if opener == "date" else 0.0
			else:
				text = PhoneTexts.pick(PhoneTexts.DATE_NO if opener == "date" else PhoneTexts.HANGOUT_NO, rng)
				df = -1.0 if opener == "date" else 0.0
		"flirt":
			text = PhoneTexts.pick(PhoneTexts.FLIRT_YES if yes else PhoneTexts.FLIRT_NO, rng)
			dr = 4.0 if yes else -2.0
			df = 0.0 if yes else -2.0
		"apologize":
			text = PhoneTexts.pick(PhoneTexts.APOLOGY_YES if yes else PhoneTexts.APOLOGY_NO, rng)
			df = 12.0 if yes else 1.0
		"favor":
			text = PhoneTexts.pick(PhoneTexts.FAVOR_YES if yes else PhoneTexts.FAVOR_NO, rng)
			if yes and life:
				life.money.add(40.0, "From %s" % npc_name(nid))
				R.add_flag(nid, "owed_40")
			df = -2.0
	if R:
		R.change(nid, df, dr, "text_" + opener)
		if R.has_method("remember") and opener in ["apologize", "favor"]:
			R.remember(nid, "texted: " + opener, df)
	if life:
		life.needs.change("social", 4.0)
	send_message(nid, PhoneTexts.fill(text, vars))


# ============================================================================ plans (meetups, dates)
func meet_places(near: Vector3 = Vector3.INF, limit: int = 8) -> Array:
	if not has_node("/root/CityData"):
		return []
	if near == Vector3.INF:
		var pl := GameState.get_player()
		near = pl.global_position if pl else Vector3.ZERO
	var good := ["cafe", "bar", "brewpub", "pizza", "tacos", "diner", "cinema", "bakery", "breakfast", "takeout", "deli"]
	var out: Array = []
	for b in CityData.buildings:
		var biz: Variant = b.get("business")
		if not (biz is Dictionary) or not (str(biz.get("type", "")) in good):
			continue
		var pos := _door(str(b.id))
		out.append({"building_id": str(b.id), "name": str(biz.name), "type": str(biz.type), "pos": [pos.x, pos.y, pos.z],
			"d": Vector2(pos.x - near.x, pos.z - near.z).length()})
	for l in CityData.labels.get("landmarks", []):
		if str(l.get("name", "")).to_lower().contains("quad") or str(l.get("name", "")).to_lower().contains("cistern"):
			out.append({"building_id": "", "name": str(l.name), "type": "park", "pos": [float(l.x), 0.0, float(l.z)],
				"d": Vector2(float(l.x) - near.x, float(l.z) - near.z).length()})
	out.sort_custom(func(a, b): return float(a.d) < float(b.d))
	return out.slice(0, limit)


func _door(bid: String) -> Vector3:
	var b: Dictionary = CityData.building(bid)
	var fp: Array = b.get("footprintCm", [0, 0])
	return CityData.building_transform(bid) * Vector3(float(fp[0]) / 200.0, 0.2, -1.5)


## Times you can propose: [{label, t}]
func meet_times() -> Array:
	var t := now()
	var day0 := floorf(t / 1440.0) * 1440.0
	var out: Array = [{"label": "In an hour", "t": ceilf((t + 60.0) / 15.0) * 15.0},
		{"label": "In 3 hours", "t": ceilf((t + 180.0) / 15.0) * 15.0}]
	var tonight := day0 + 19.0 * 60.0
	if tonight > t + 90.0:
		out.append({"label": "Tonight 7 PM", "t": tonight})
	out.append({"label": "Tomorrow noon", "t": day0 + 1440.0 + 12.0 * 60.0})
	out.append({"label": "Tomorrow 7 PM", "t": day0 + 1440.0 + 19.0 * 60.0})
	return out


func add_plan(npc_id: String, kind: String, place: Dictionary, start: float) -> Dictionary:
	var p := {"id": _id(), "npc_id": npc_id, "name": npc_name(npc_id), "kind": kind, "building_id": str(place.get("building_id", "")),
		"place": str(place.get("name", "")), "type": str(place.get("type", "")), "pos": place.get("pos", [0, 0, 0]), "start": start, "status": "planned",
		"reliable": rng.randf() < clampf(0.75 + (_life().relationships.friendship(npc_id) / 400.0 if _life() else 0.0), 0.5, 0.97)}
	plans.append(p)
	plans_changed.emit()
	add_reminder(start - 30.0, "%s with %s at %s in 30 min" % ["Date" if kind == "date" else "Hang out", p.name, p.place], true)
	return p


func _plan_with(npc_id: String) -> Dictionary:
	for p in plans:
		if p.npc_id == npc_id and p.status == "planned":
			return p
	return {}


func upcoming_plans() -> Array:
	return plans.filter(func(p): return p.status == "planned")


func cancel_plan(plan_id: String) -> void:
	for p in plans:
		if p.id == plan_id and p.status == "planned":
			p.status = "cancelled"
			_my_message(p.npc_id, "Sorry, I have to cancel %s." % ("our date" if p.kind == "date" else "today"))
			var life := _life()
			if life:
				life.relationships.change(p.npc_id, -3.0, 0.0, "cancelled_plan")
			plans_changed.emit()


func _plan_pos(p: Dictionary) -> Vector3:
	var a: Array = p.get("pos", [0, 0, 0])
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _check_plans() -> void:
	var pl := GameState.get_player() if has_node("/root/GameState") else null
	for p in plans:
		if p.status != "planned":
			continue
		var t := now()
		if t >= float(p.start) - 10.0 and t <= float(p.start) + 60.0 and pl:
			var d := Vector2(pl.global_position.x - _plan_pos(p).x, pl.global_position.z - _plan_pos(p).z).length()
			if d <= MEET_RADIUS:
				_meet(p)
		elif t > float(p.start) + 60.0:
			p.status = "missed"
			var life := _life()
			if life:
				life.relationships.change(p.npc_id, -10.0 if p.kind == "date" else -6.0, -6.0 if p.kind == "date" else 0.0, "stood_up")
				if life.relationships.has_method("remember"):
					life.relationships.remember(p.npc_id, "you stood me up", -10.0)
			send_message(p.npc_id, PhoneTexts.fill(PhoneTexts.pick(PhoneTexts.STOOD_UP, rng), {"place": p.place}))
			plans_changed.emit()


## You're at the meeting place in time. They show (or flake), you spend time together.
func _meet(p: Dictionary) -> void:
	var life := _life()
	if not p.get("reliable", true):
		p.status = "no_show"
		send_message(p.npc_id, PhoneTexts.pick(PhoneTexts.NO_SHOW, rng))
		if life:
			life.needs.change("fun", -5.0)
			life.relationships.change(p.npc_id, 2.0, 0.0, "flaked_apology")
		plans_changed.emit()
		return
	p.status = "done"
	plans_changed.emit()
	if has_node("/root/UI") and GameState.get_player() != null:
		# Played out in person: they walk up, you talk in rounds (social/outing_director.gd).
		if OutingDirector.begin(str(p.npc_id), str(p.kind), plan_venue(p)) != null:
			return
	finish_hangout(p, "talk")


## The plan's place as an outing venue {name, type, building_id, pos}.
func plan_venue(p: Dictionary) -> Dictionary:
	var t := str(p.get("type", ""))
	var bid := str(p.get("building_id", ""))
	if t == "" and bid != "" and has_node("/root/CityData"):
		var biz: Variant = CityData.building(bid).get("business")
		if biz is Dictionary:
			t = str(biz.get("type", ""))
	if t == "":
		t = "park"
	return {"name": str(p.get("place", "")), "type": t, "building_id": bid, "pos": p.get("pos", [0, 0, 0])}


## Result of a hangout the player chose how to spend ("talk", "treat", "deep", "flirt").
func finish_hangout(p: Dictionary, style: String) -> Dictionary:
	p.status = "done"
	var life := _life()
	var date: bool = p.kind == "date"
	var df := rng.randf_range(6.0, 11.0)
	var dr := rng.randf_range(5.0, 10.0) if date else 0.0
	var cost := 0.0
	var msg := ""
	match style:
		"treat":
			cost = 18.0 if date else 9.0
			df += 4.0
			dr *= 1.3
			msg = "You pick up the bill. %s is touched." % first_name(p.npc_id)
		"deep":
			df += 6.0 if life and life.relationships.friendship(p.npc_id) >= 30.0 else -2.0
			msg = "You talk about real things for a while."
		"flirt":
			dr += 6.0 if date else 3.0
			if life and life.relationships.romance_tier(p.npc_id) == "none":
				df -= 6.0
				dr = 0.0
				msg = "%s laughs it off awkwardly." % first_name(p.npc_id)
			else:
				msg = "There's a spark."
		_:
			msg = "You catch up and lose track of time."
	if life:
		if cost > 0.0 and not life.money.spend(cost, "Hangout at %s" % p.place):
			cost = 0.0
			msg = "You reach for your wallet and come up empty. Awkward."
			df -= 4.0
		life.clock.advance_minutes(90.0 if date else 60.0)
		life.relationships.meet(p.npc_id)
		life.relationships.change(p.npc_id, df, dr, "hangout_" + style)
		if life.relationships.has_method("remember"):
			life.relationships.remember(p.npc_id, ("went on a date" if date else "hung out") + " at " + str(p.place), df)
		life.needs.change("social", 35.0)
		life.needs.change("fun", 15.0)
		if date and dr > 0.0 and life.relationships.romance(p.npc_id) >= 30.0 and not life.relationships.has_flag(p.npc_id, "dating"):
			life.relationships.add_flag(p.npc_id, "dating")
			msg += " You're officially dating now."
		if life.get("standing") and life.standing.has_method("note_interaction"):
			life.standing.note_interaction(p.npc_id)
	var thank := PhoneTexts.pick(PhoneTexts.DATE_THANKS if date else PhoneTexts.THANKS, rng)
	_pending_replies.append({"at": now() + rng.randf_range(30, 120), "npc": p.npc_id, "text": thank})
	return {"ok": true, "message": msg, "friendship": df, "romance": dr, "cost": cost}


# ============================================================================ calls
## Calls an NPC (or Mom). The UI waits a few seconds, then call resolve_call().
func start_call(id: String) -> Dictionary:
	if is_dead():
		return {}
	current_call = {"id": id, "name": "Mom" if id == "mom" else npc_name(id), "dir": "out", "state": "ringing", "t": now()}
	_drain(1.0)
	call_changed.emit(current_call)
	return current_call


func resolve_call() -> Dictionary:
	if current_call.is_empty() or current_call.state != "ringing":
		return current_call
	var id := str(current_call.id)
	var chance := 0.85 if id == "mom" else 0.55
	var act := _activity(id)
	var h := GameClock.hour if has_node("/root/GameClock") else 12
	var life := _life()
	if id != "mom":
		if act.contains("sleep") or h < 7 or h >= 23:
			chance = 0.12
		elif act.contains("work") or act.contains("class"):
			chance = 0.3
		if life:
			chance += life.relationships.friendship(id) / 250.0
			if life.relationships.has_flag(id, "partner") or life.relationships.has_flag(id, "married"):
				chance += 0.25
	current_call.state = "connected" if rng.randf() < clampf(chance, 0.05, 0.95) else "no_answer"
	if current_call.state == "no_answer":
		_log_call(current_call, 0)
		if id != "mom" and rng.randf() < 0.4:
			_pending_replies.append({"at": now() + rng.randf_range(30, 180), "npc": id, "callback": true})
	call_changed.emit(current_call)
	return current_call


## Topics on a connected call: [{id, label, ok, reason}]
func call_topics() -> Array:
	var id := str(current_call.get("id", ""))
	if id == "mom":
		return [{"id": "mom_chat", "label": "Catch up with Mom", "ok": true, "reason": ""},
			{"id": "mom_money", "label": "Ask Mom for a little money", "ok": not current_call.has("asked"), "reason": ""},
			{"id": "hang_up", "label": "Say goodbye", "ok": true, "reason": ""}]
	var out: Array = [{"id": "catch_up", "label": "Catch up", "ok": true, "reason": ""}]
	for o in opener_options(id):
		if o.id in ["hangout", "date", "flirt", "apologize"]:
			out.append({"id": "call_" + o.id, "label": {"hangout": "Make plans to hang out", "date": "Ask them on a date",
				"flirt": "Flirt", "apologize": "Apologize"}[o.id], "ok": o.ok, "reason": o.reason})
	out.append({"id": "hang_up", "label": "Say goodbye", "ok": true, "reason": ""})
	return out


## Runs a call topic. For call_hangout/call_date pass place + start. Returns {text, ended}.
func call_topic(topic: String, place: Dictionary = {}, start: float = -1.0) -> Dictionary:
	var id := str(current_call.get("id", ""))
	var life := _life()
	var out := {"text": "", "ended": false}
	match topic:
		"hang_up":
			out.text = "You hang up."
			out.ended = true
			_end_call()
		"mom_chat":
			out.text = PhoneTexts.pick(["Mom tells you about the neighbors' new dog.", "Mom asks if you're sleeping enough. You lie.", "Mom says she's proud of you."], rng)
			if life:
				life.needs.change("social", 15.0)
				life.needs.change("fun", 4.0)
				life.clock.advance_minutes(15)
			current_call["minutes"] = int(current_call.get("minutes", 0)) + 15
		"mom_money":
			current_call["asked"] = true
			if life and rng.randf() < 0.6:
				life.money.add(50.0, "From Mom")
				out.text = "\"Oh, alright. I'm sending fifty. Spend it on food!\""
			else:
				out.text = "\"Sweetie, money's tight here too. Maybe pick up a shift?\""
		"catch_up":
			var ok := rng.randf() < _yes_chance(id, "chat") + 0.25
			out.text = ("You chat with %s about %s." % [first_name(id), PhoneTexts.pick(["classes", "work", "a show you both watch", "the Pitch Soles game", "nothing at all"], rng)]) if ok else "%s sounds distracted and wraps it up." % first_name(id)
			if life:
				life.relationships.change(id, 5.0 if ok else -1.0, 0.0, "call_catch_up")
				life.needs.change("social", 14.0 if ok else 4.0)
				life.clock.advance_minutes(15)
				life.relationships.meet(id)
			current_call["minutes"] = int(current_call.get("minutes", 0)) + 15
		"call_hangout", "call_date":
			var kind := "date" if topic == "call_date" else "hangout"
			var yes := rng.randf() < _yes_chance(id, kind) + 0.1
			if yes and not place.is_empty():
				add_plan(id, kind, place, start)
				out.text = "\"%s at %s? Perfect, see you there.\"" % [place.name, UiKit.when(start)]
				if life:
					life.relationships.change(id, 2.0, 2.0 if kind == "date" else 0.0, "call_" + kind)
			else:
				out.text = "\"%s\"" % PhoneTexts.pick(PhoneTexts.DATE_NO if kind == "date" else PhoneTexts.HANGOUT_NO, rng)
		"call_flirt":
			var y := rng.randf() < _yes_chance(id, "flirt")
			out.text = "\"%s\"" % PhoneTexts.pick(PhoneTexts.FLIRT_YES if y else PhoneTexts.FLIRT_NO, rng)
			if life:
				life.relationships.change(id, 0.0 if y else -2.0, 4.0 if y else -2.0, "call_flirt")
		"call_apologize":
			var y2 := rng.randf() < _yes_chance(id, "apologize") + 0.1
			out.text = "\"%s\"" % PhoneTexts.pick(PhoneTexts.APOLOGY_YES if y2 else PhoneTexts.APOLOGY_NO, rng)
			if life:
				life.relationships.change(id, 14.0 if y2 else 2.0, 0.0, "call_apologize")
	call_changed.emit(current_call)
	return out


func _end_call() -> void:
	if current_call.is_empty():
		return
	current_call.state = "ended"
	_log_call(current_call, int(current_call.get("minutes", 0)))
	call_changed.emit(current_call)
	current_call = {}


func _log_call(c: Dictionary, minutes: int) -> void:
	var dir := str(c.get("dir", "out"))
	if c.get("state", "") == "no_answer":
		dir = "no answer"
	elif c.get("state", "") == "missed":
		dir = "missed"
	call_log.push_front({"id": str(c.id), "name": str(c.name), "t": float(c.t), "dir": dir, "minutes": minutes})
	if call_log.size() > 60:
		call_log.resize(60)


## An NPC calls you. The overlay shows Answer / Decline; unanswered for 20 s = missed.
func incoming_call(id: String) -> void:
	if is_dead() or not current_call.is_empty():
		return
	current_call = {"id": id, "name": "Mom" if id == "mom" else npc_name(id), "dir": "in", "state": "incoming", "t": now()}
	call_incoming.emit(current_call)
	_show_incoming(current_call)


func answer_incoming() -> void:
	if current_call.get("state", "") == "incoming":
		current_call.state = "connected"
		call_changed.emit(current_call)
		open("call")


func decline_incoming(missed: bool = false) -> void:
	if current_call.get("state", "") != "incoming":
		return
	current_call.state = "missed" if missed else "declined"
	var id := str(current_call.id)
	_log_call(current_call, 0)
	current_call = {}
	if id != "mom":
		var life := _life()
		if life:
			life.relationships.change(id, -1.0, 0.0, "declined_call")
		if missed:
			notify("messages", "Missed call", npc_name(id))


# ============================================================================ reminders / calendar
func add_reminder(t: float, text: String, silent_add: bool = false) -> Dictionary:
	var r := {"id": _id(), "t": t, "text": text, "fired": t <= now()}
	reminders.append(r)
	if not silent_add:
		plans_changed.emit()
	return r


## Calendar entries for the next days: [{t, end, title, kind, where}] sorted by time.
func agenda(days: int = 7) -> Array:
	var t0 := floorf(now() / 1440.0) * 1440.0
	var t1 := t0 + days * 1440.0
	var out: Array = []
	for p in plans:
		if p.status == "planned" and float(p.start) < t1:
			out.append({"t": float(p.start), "end": float(p.start) + 60.0, "title": "%s with %s" % ["Date" if p.kind == "date" else "Hang out", p.name], "kind": "plan", "where": p.place})
	for r in reminders:
		if not r.fired and float(r.t) < t1:
			out.append({"t": float(r.t), "end": float(r.t), "title": str(r.text), "kind": "reminder", "where": ""})
	var js := _svc("JobSystem")
	if js:
		if js.has_method("schedule"):
			for s in js.schedule(days):
				out.append({"t": float(s.get("start_min", 0)), "end": float(s.get("end_min", 0)), "title": "Shift: " + str(s.get("title", "")), "kind": "work", "where": str(s.get("place", ""))})
		elif js.has_method("shift_window") and "employment" in js:
			for jid in js.employment:
				for d in days:
					var w: Dictionary = js.shift_window(jid, int(t0 / 1440.0) + d)
					if not w.is_empty() and w.has("start"):
						out.append({"t": float(w.start), "end": float(w.get("end", w.start)), "title": "Shift: " + str(js.title_of(jid)), "kind": "work", "where": str(js.place_name(jid))})
		if js.has_method("applications"):
			for a in js.applications():
				if str(a.get("status", "")) == "interview" and float(a.get("interview_min", -1)) >= t0:
					out.append({"t": float(a.interview_min), "end": float(a.interview_min) + 30.0, "title": "Job interview", "kind": "work", "where": str(a.get("job_id", ""))})
	var bank := _svc("Bank")
	if bank and bank.has_method("bills_due"):
		for b in bank.bills_due():
			var dd := float(b.get("due_day", 0)) * 1440.0
			if dd < t1:
				out.append({"t": dd + 9 * 60.0, "end": dd, "title": "Bill due: %s %s" % [str(b.get("memo", "")), UiKit.money(float(b.get("amount", 0)))], "kind": "bill", "where": ""})
	else:
		var life := _life()
		if life:
			for id in life.money.bills:
				var b: Dictionary = life.money.bills[id]
				var dd := (float(b.get("next_day", 0)) - 1.0) * 1440.0
				if dd >= t0 and dd < t1:
					out.append({"t": dd + 9 * 60.0, "end": dd, "title": "Bill: %s %s" % [str(b.get("reason", id)), UiKit.money(float(b.amount))], "kind": "bill", "where": ""})
	var act := _svc("Activities")
	if act and act.has_method("upcoming_events"):
		for e in act.upcoming_events():
			var st := float(e.get("start_minutes", 0))
			if st < t1:
				out.append({"t": st, "end": st + 120.0, "title": str(e.get("title", "Event")), "kind": "event", "where": ""})
	var edu := _svc("Education")
	if edu and edu.has_method("class_schedule"):
		for c in edu.class_schedule(days):
			out.append({"t": float(c.get("start_min", 0)), "end": float(c.get("end_min", 0)), "title": "Class: " + str(c.get("title", "")), "kind": "school", "where": str(c.get("place", ""))})
	out.sort_custom(func(a, b): return float(a.t) < float(b.t))
	return out


# ============================================================================ social feed
func _generate_post() -> void:
	var life := _life()
	var authors: Array = []
	if life:
		authors = life.relationships.people()
	var author_id := ""
	var author := ""
	if not authors.is_empty() and rng.randf() < 0.7:
		author_id = str(authors[rng.randi() % authors.size()])
		author = npc_name(author_id)
	else:
		author = PhoneTexts.pick(["onsu_confessions", "cm_foodie", "hamilton_st_cam", "pitch_soles_fan", "earl_u_sucks", "mount_weather"], rng)
	var pool: Array = PhoneTexts.POSTS.generic
	var act := _activity(author_id) if author_id != "" else ""
	if act.contains("work"):
		pool = PhoneTexts.POSTS.work
	elif act.contains("class") or act.contains("school"):
		pool = PhoneTexts.POSTS.school
	elif author_id != "" and life and life.relationships.trait_value(author_id, "wild") > 0.7:
		pool = PhoneTexts.POSTS.wild
	feed.push_front({"id": _id(), "author_id": author_id, "author": author, "text": PhoneTexts.pick(pool, rng), "t": now(),
		"likes": rng.randi_range(0, 60), "liked": false})
	if feed.size() > FEED_MAX:
		feed.resize(FEED_MAX)
	feed_changed.emit()


func like_post(post_id: String) -> void:
	for p in feed:
		if p.id == post_id and not p.liked:
			p.liked = true
			p.likes = int(p.likes) + 1
			var life := _life()
			if life and str(p.author_id) != "":
				life.relationships.change(str(p.author_id), 0.5, 0.0, "liked_post")
			feed_changed.emit()


func make_post(i: int) -> Dictionary:
	if i < 0 or i >= PhoneTexts.MY_POSTS.size() or is_dead():
		return {}
	var mp: Array = PhoneTexts.MY_POSTS[i]
	var life := _life()
	var rep: float = 0.0
	if life and life.get("standing") and life.standing.has_method("reputation"):
		rep = float(life.standing.reputation())
	var likes := int(rng.randi_range(0, 8) + followers * rng.randf_range(0.05, 0.25) + rep * 2.0)
	feed.push_front({"id": _id(), "author_id": "me", "author": player_name(), "text": str(mp[1]), "t": now(), "likes": likes, "liked": false})
	posts_made += 1
	followers += rng.randi_range(0, 3) + int(likes / 10)
	if life:
		life.needs.change("social", float(mp[2]))
		life.needs.change("fun", float(mp[3]))
		life.clock.advance_minutes(5)
	feed_changed.emit()
	return {"likes": likes}


# ============================================================================ waypoint / battery
func set_waypoint(pos: Vector3, label: String = "") -> void:
	waypoint = pos
	waypoint_label = label
	waypoint_changed.emit(pos, label)


func clear_waypoint() -> void:
	set_waypoint(Vector3.INF, "")


func has_waypoint() -> bool:
	return waypoint != Vector3.INF


func _drain(amount: float) -> void:
	battery = clampf(battery - amount, 0.0, 100.0)
	battery_changed.emit(battery)
	if battery <= 0.0:
		UI.notify("Your phone died. Charge it at home.") if has_node("/root/UI") else null


func _charge_tick() -> void:
	if Inventory and is_instance_valid(Inventory) and Inventory.is_at_home():
		battery = clampf(battery + 0.8, 0.0, 100.0)   # about 80 min from empty
	else:
		battery = clampf(battery - (0.25 if _ui and is_instance_valid(_ui) else 0.035), 0.0, 100.0)
	battery_changed.emit(battery)


# ============================================================================ ticking
func _on_minute(_t: int) -> void:
	if not GameState.in_game:
		return
	_charge_tick()
	for i in range(_pending_replies.size() - 1, -1, -1):
		var p: Dictionary = _pending_replies[i]
		if now() >= float(p.at):
			_pending_replies.remove_at(i)
			if p.has("text"):
				send_message(str(p.npc), str(p.text))
			elif p.get("callback", false):
				incoming_call(str(p.npc))
			else:
				_deliver_reply(p)
	for r in reminders:
		if not r.fired and now() >= float(r.t):
			r.fired = true
			notify("calendar", "Reminder", str(r.text))
	_check_plans()
	_update_gps()


func _on_hour(_day: int, hour: int) -> void:
	if not GameState.in_game:
		return
	if rng.randf() < 0.6:
		_generate_post()
	_maybe_npc_texts(hour)
	_shift_reminders()
	_check_ignored()
	if hour == 10 and rng.randf() < 0.18:
		send_message("mom", PhoneTexts.pick(PhoneTexts.MOM, rng), {"choices": _mom_choices(), "kind": "mom"})


func _mom_choices() -> Array:
	var out: Array = []
	for r in PhoneTexts.MOM_REPLIES:
		out.append({"label": str(r[0]), "social": float(r[1])})
	return out


## Friends, crushes and partners text you on their own, more often the closer you are.
func _maybe_npc_texts(hour: int) -> void:
	if hour < 8 or hour > 23:
		return
	var life := _life()
	if life == null:
		return
	var R = life.relationships
	var sent := 0
	for c in contacts():
		if c.kind != "npc" or sent >= 2:
			continue
		var id := str(c.id)
		var f: float = R.friendship(id)
		var p := 0.0
		if f >= 30.0: p = 0.025
		if f >= 60.0: p = 0.05
		if R.has_flag(id, "dating") or R.has_flag(id, "partner"): p = 0.09
		if R.has_flag(id, "married"): p = 0.07
		if f < 0.0: p = 0.0
		if rng.randf() >= p:
			continue
		sent += 1
		var roll := rng.randf()
		if roll < 0.35 and _plan_with(id).is_empty():
			# They invite you somewhere.
			var places := meet_places(_npc_pos(id), 5)
			if places.is_empty():
				continue
			var place: Dictionary = places[rng.randi() % places.size()]
			var times := meet_times()
			var tm: Dictionary = times[mini(rng.randi() % 3, times.size() - 1)]
			var date: bool = str(R.romance_tier(id)) != "none" and rng.randf() < 0.5
			send_message(id, "%s %s at %s?" % ["Wanna get dinner," if date else "Want to hang out?", place.name, UiKit.when(float(tm.t))],
				{"choices": [{"label": "I'm in!", "accept": true}, {"label": "Can't, sorry", "accept": false}],
				"kind": "invite", "data": {"place": place, "start": float(tm.t), "date": date}})
		else:
			var tone := "warm" if f >= 60.0 or R.romance_tier(id) != "none" else ("wild" if R.trait_value(id, "wild") > 0.7 else "plain")
			var text := PhoneTexts.fill(PhoneTexts.pick(PhoneTexts.GREETINGS[tone], rng), {"me": player_name()})
			if rng.randf() < 0.4:
				var act := _activity(id)
				var key := "work" if act.contains("work") else ("school" if act.contains("class") else ("home" if act.contains("home") or act.contains("sleep") else "out"))
				text = PhoneTexts.pick(PhoneTexts.NEWS[key], rng)
			var choices: Array = []
			for r in PhoneTexts.REPLIES:
				if str(r[4]) == "crush" and R.romance_tier(id) == "none":
					continue
				choices.append({"label": str(r[0]), "friendship": float(r[1]), "romance": float(r[2]), "social": float(r[3])})
			send_message(id, text, {"choices": choices, "kind": "chat"})


func _npc_pos(id: String) -> Vector3:
	var npcs := _svc("NPCs")
	if npcs and npcs.has_method("position_of") and npcs.get("ready_state"):
		return npcs.position_of(id)
	return Vector3.INF


## Answer a text that came with choices.
func answer(thread_id: String, msg_index: int, choice_index: int) -> void:
	var th := thread(thread_id)
	if msg_index < 0 or msg_index >= th.messages.size():
		return
	var m: Dictionary = th.messages[msg_index]
	if m.get("answered", true):
		return
	var choices: Array = m.get("choices", [])
	if choice_index < 0 or choice_index >= choices.size():
		return
	var ch: Dictionary = choices[choice_index]
	m.answered = true
	_my_message(thread_id, str(ch.label))
	var life := _life()
	match str(m.get("kind", "")):
		"mom":
			if life:
				life.needs.change("social", float(ch.get("social", 3.0)))
		"invite":
			var d: Dictionary = m.get("data", {})
			if ch.get("accept", false) and life:
				add_plan(thread_id, "date" if d.get("date", false) else "hangout", d.place, float(d.start))
				life.relationships.change(thread_id, 3.0, 2.0 if d.get("date", false) else 0.0, "accepted_invite")
				_pending_replies.append({"at": now() + rng.randf_range(1, 8), "npc": thread_id, "text": "Yay! See you then"})
			elif life:
				life.relationships.change(thread_id, -1.0, 0.0, "declined_invite")
				_pending_replies.append({"at": now() + rng.randf_range(1, 15), "npc": thread_id, "text": PhoneTexts.pick(["No worries!", "Next time then", "Aw ok"], rng)})
		"chat":
			if life and th.kind == "npc":
				life.relationships.change(thread_id, float(ch.get("friendship", 0.0)), float(ch.get("romance", 0.0)), "text_reply")
				life.needs.change("social", float(ch.get("social", 0.0)))
		"mission":
			var ms := _svc("Missions")
			var mid := str(m.get("data", {}).get("mission_id", ""))
			if ms and mid != "":
				if ch.get("accept", false) and ms.has_method("accept"):
					ms.accept(mid)
				elif ms.has_method("decline"):
					ms.decline(mid)
		"job_offer":
			var js := _svc("JobSystem")
			if js and ch.get("accept", false) and js.has_method("accept_offer"):
				var r: Variant = js.accept_offer(m.get("data", {}).get("app_id", ""))
				if r is Dictionary and not r.get("ok", true):
					notify("jobs", "Couldn't accept", str(r.get("reason", "")))
	_drain(0.3)
	messages_changed.emit(thread_id)


## Texts with choices you leave hanging for 6 hours cost a little friendship.
func _check_ignored() -> void:
	var life := _life()
	if life == null:
		return
	for th in threads.values():
		if th.kind != "npc":
			continue
		for m in th.messages:
			if m.get("from", "") == "them" and m.has("choices") and not m.get("answered", true) and not m.get("ignored", false) and now() - float(m.t) > 360.0:
				m.ignored = true
				m.answered = true
				life.relationships.change(str(th.id), -2.0, 0.0, "ignored_text")
				if rng.randf() < 0.4:
					send_message(str(th.id), PhoneTexts.pick(PhoneTexts.IGNORED, rng))


var _shift_warned: Dictionary = {}

func _shift_reminders() -> void:
	for e in agenda(1):
		if e.kind in ["work", "school"] and float(e.t) > now() and float(e.t) - now() <= 75.0:
			var key := "%s@%d" % [e.title, int(e.t)]
			if not _shift_warned.has(key):
				_shift_warned[key] = true
				notify("calendar", "Coming up at %s" % UiKit.clock(float(e.t)), "%s%s" % [e.title, (" · " + str(e.where)) if str(e.where) != "" else ""])


# ============================================================================ system hooks
func _hook_systems() -> void:
	var js := _svc("JobSystem")
	if js:
		_c(js, "hired", func(jid, _rank = 0): send_message("employer", "Welcome aboard! You're hired as %s. Check your calendar for shifts." % _job_title(js, jid), {"name": _job_place(js, jid)}))
		_c(js, "fired", func(jid, reason = ""): send_message("employer", "We're letting you go from %s. %s" % [_job_title(js, jid), str(reason)], {"name": _job_place(js, jid)}))
		_c(js, "promoted", func(jid, _rank = 0, title = ""): send_message("employer", "Congratulations, you've been promoted to %s!" % str(title), {"name": _job_place(js, jid)}))
		_c(js, "paid", func(jid, amount = 0.0): notify("bank", "Pay received", "%s from %s" % [UiKit.money(float(amount)), _job_place(js, jid)]))
		_c(js, "paycheck_issued", func(stub): notify("bank", "Paycheck deposited", "%s · %s" % [UiKit.money(float(stub.get("net", stub.get("amount", 0.0)))), str(stub.get("company", stub.get("job_id", "")))]))
		_c(js, "strike_added", func(jid, strikes = 0): send_message("employer", "That's strike %d at %s. Don't let it happen again." % [int(strikes), _job_place(js, jid)], {"name": _job_place(js, jid)}))
		_c(js, "performance_review", func(jid, review): send_message("employer", "Performance review: %s" % str(review.get("summary", review.get("rating", ""))), {"name": _job_place(js, jid)}))
		_c(js, "application_updated", func(app): _on_application(js, app))
	var law := _svc("Law")
	if law:
		_c(law, "wanted_changed", func(stars, _state = ""):
			if int(stars) > 0: notify("police", "%d-star wanted level" % int(stars), "Police are looking for you."))
		_c(law, "citation_issued", func(_crime, fine = 0.0, paid = false): notify("police", "Citation", "Fine %s%s" % [UiKit.money(float(fine)), " (paid)" if paid else " (unpaid)"]))
		_c(law, "released", func(_r = ""): notify("police", "Released", "You're free to go."))
	var ms := _svc("Missions")
	if ms:
		_c(ms, "mission_available", func(id): notify("missions", "New mission", _mission_title(ms, str(id))))
		_c(ms, "mission_started", func(id): notify("missions", "Mission started", _mission_title(ms, str(id))))
		_c(ms, "objective_changed", func(id, text = ""): notify("missions", _mission_title(ms, str(id)), str(text)))
		_c(ms, "mission_completed", func(id, _rewards = {}): notify("missions", "Mission complete", _mission_title(ms, str(id))))
		_c(ms, "mission_failed", func(id, reason = ""): notify("missions", "Mission failed", "%s · %s" % [_mission_title(ms, str(id)), str(reason)]))
		_c(ms, "npc_request", func(npc_id, mission_id, text = ""):
			send_message(str(npc_id), str(text), {"kind": "mission", "data": {"mission_id": str(mission_id)},
				"choices": [{"label": "Sure, I'll help", "accept": true}, {"label": "Sorry, can't", "accept": false}]}))
	var edu := _svc("Education")
	if edu:
		_c(edu, "enrolled", func(cid): send_message("school", "You're enrolled in %s." % str(cid)))
		_c(edu, "course_completed", func(cid, passed = true, pct = 0.0): send_message("school", "%s final grade: %d%%%s" % [str(cid), int(pct), "" if passed else " (not passed)"]))
		_c(edu, "credential_earned", func(id): notify("school", "Credential earned", str(id)))
	var life := _life()
	if life:
		if life.get("relationships"):
			_c(life.relationships, "tier_changed", func(id, _old, new_tier):
				if str(new_tier) in ["friend", "close_friend", "best_friend"]:
					notify("social", "You and %s" % npc_name(str(id)), "are now %s." % str(new_tier).replace("_", " ") + "s"))
			_c(life.relationships, "flag_added", func(id, flag):
				if str(flag) == "has_number": notify("messages", "New contact", npc_name(str(id))))
		if not _svc("Bank") and life.get("money"):
			_c(life.money, "bill_paid", func(id, amount): notify("bank", "Bill paid", "%s %s" % [str(id).capitalize(), UiKit.money(float(amount))]))
			_c(life.money, "bill_missed", func(id, amount): notify("bank", "Missed payment", "%s %s added to your debt" % [str(id).capitalize(), UiKit.money(float(amount))]))


func _c(obj: Object, sig: String, fn: Callable) -> void:
	if obj and obj.has_signal(sig):
		obj.connect(sig, fn)


func _job_title(js: Node, jid: String) -> String:
	return str(js.title_of(jid)) if js.has_method("title_of") else jid


func _job_place(js: Node, jid: String) -> String:
	return str(js.place_name(jid)) if js.has_method("place_name") else "Work"


func _mission_title(ms: Node, id: String) -> String:
	for getter in ["active", "available", "history"]:
		if ms.has_method(getter):
			for m in ms.call(getter):
				if str(m.get("id", "")) == id:
					return str(m.get("title", id))
	return id


func _on_application(js: Node, app: Dictionary) -> void:
	var jid := str(app.get("job_id", ""))
	var place := _job_place(js, jid)
	match str(app.get("status", "")):
		"submitted":
			send_message("employer", "Thanks for applying for %s. We'll be in touch." % _job_title(js, jid), {"name": place})
		"interview":
			var t := float(app.get("interview_min", now() + 1440.0))
			send_message("employer", "We'd like to interview you at %s, %s. Please come in person." % [place, UiKit.when(t)], {"name": place})
			add_reminder(t - 45.0, "Job interview at %s" % place, true)
			var b := str(js.get_job(jid).get("building", "")) if js.has_method("get_job") else ""
			if b != "" and has_node("/root/CityData"):
				set_waypoint(_door(b), place)
		"offered":
			send_message("employer", "Good news! We'd like to offer you the %s position." % _job_title(js, jid),
				{"name": place, "kind": "job_offer", "data": {"app_id": app.get("app_id", "")},
				"choices": [{"label": "Accept the offer", "accept": true}, {"label": "Decline", "accept": false}]})
		"rejected":
			send_message("employer", "Thank you for your interest. We've decided to move forward with other candidates.", {"name": place})


# ============================================================================ UI
func _build_overlay() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 45
	add_child(_layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(root)
	if has_node("/root/UI"):
		root.theme = UI.theme
	# Notifications stack bottom-right, newest at the bottom, growing upward.
	_banner_box = VBoxContainer.new()
	UiStyle.anchor(_banner_box, Control.PRESET_BOTTOM_RIGHT, Vector2(-408, -36))
	_banner_box.offset_right = -28
	_banner_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_banner_box.alignment = BoxContainer.ALIGNMENT_END
	_banner_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_box.add_theme_constant_override("separation", 8)
	root.add_child(_banner_box)
	_gps = Label.new()
	UiStyle.anchor(_gps, Control.PRESET_CENTER_TOP, Vector2(-300, 24))
	_gps.custom_minimum_size = Vector2(600, 0)
	_gps.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gps.add_theme_font_override("font", load(UiStyle.F_SEMIBOLD))
	_gps.add_theme_font_size_override("font_size", 20)
	_gps.add_theme_color_override("font_color", UiStyle.GOLD)
	var gsb := UiStyle.box(Color(UiStyle.BG, 0.72), 18, 8, Color(UiStyle.GOLD, 0.35))
	gsb.content_margin_left = 18
	gsb.content_margin_right = 18
	_gps.add_theme_stylebox_override("normal", gsb)
	_gps.visible = false
	root.add_child(_gps)


func _show_banner(n: Dictionary) -> void:
	if _banner_box == null or not GameState.in_game:
		return
	# The same alert twice in a row (wanted level re-announced, etc.) shows once.
	var key := "%s|%s|%s" % [str(n.app), str(n.title), str(n.body)]
	for ch in _banner_box.get_children():
		if ch.get_meta("key", "") == key and is_instance_valid(ch) and not ch.is_queued_for_deletion():
			return
	# A phone-style notification card: app badge + name, title, one or two lines of body.
	var pc := PanelContainer.new()
	pc.set_meta("key", key)
	var sb := UiStyle.box(Color(UiStyle.SURFACE, 0.94), 14, 12, UiStyle.LINE_STRONG)
	sb.content_margin_left = 14
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 10
	pc.add_theme_stylebox_override("panel", sb)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	pc.add_child(row)
	var badge := Panel.new()
	badge.custom_minimum_size = Vector2(30, 30)
	badge.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	badge.add_theme_stylebox_override("panel", UiStyle.box(PhoneApps.app_color(str(n.app)), 8, 0))
	row.add_child(badge)
	for a in PhoneApps.APPS:
		if str(a[0]) == str(n.app):
			var gl := Label.new()
			gl.text = str(a[3])
			gl.set_anchors_preset(Control.PRESET_FULL_RECT)
			gl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			gl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			gl.add_theme_font_size_override("font_size", 16)
			gl.add_theme_color_override("font_color", Color.WHITE)
			badge.add_child(gl)
			break
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	var app := Label.new()
	app.text = PhoneApps.app_name(str(n.app))
	app.uppercase = true
	app.theme_type_variation = "Caption"
	v.add_child(app)
	var t := Label.new()
	t.text = str(n.title)
	t.theme_type_variation = "Strong"
	t.add_theme_font_size_override("font_size", 16)
	v.add_child(t)
	if str(n.body) != "":
		var b := Label.new()
		b.text = str(n.body)
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.theme_type_variation = "Muted"
		b.custom_minimum_size.x = 300
		v.add_child(b)
	_banner_box.add_child(pc)
	pc.modulate.a = 0.0
	pc.create_tween().tween_property(pc, "modulate:a", 1.0, 0.2)
	while _banner_box.get_child_count() > 3:
		var old := _banner_box.get_child(0)
		_banner_box.remove_child(old)
		old.queue_free()
	var tw := pc.create_tween()
	tw.tween_interval(5.0)
	tw.tween_property(pc, "modulate:a", 0.0, 0.5)
	tw.tween_callback(pc.queue_free)


func _show_incoming(call: Dictionary) -> void:
	if _banner_box == null:
		return
	var pc := PanelContainer.new()
	var sb := UiStyle.box(Color(UiStyle.SURFACE, 0.96), 14, 16, Color(UiStyle.GOOD, 0.6), 2)
	pc.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	pc.add_child(v)
	var cap := UiStyle.section("Incoming call")
	cap.add_theme_color_override("font_color", UiStyle.GOOD)
	v.add_child(cap)
	var l := Label.new()
	l.text = str(call.name)
	l.theme_type_variation = "HeaderMedium"
	l.add_theme_font_size_override("font_size", 34)
	v.add_child(l)
	var h := HBoxContainer.new()
	v.add_child(h)
	var a := Button.new()
	a.text = "Answer  P"
	a.theme_type_variation = "PrimaryButton"
	a.pressed.connect(func(): pc.queue_free(); answer_incoming())
	h.add_child(a)
	var d := Button.new()
	d.text = "Decline"
	d.pressed.connect(func(): pc.queue_free(); decline_incoming())
	h.add_child(d)
	pc.set_meta("incoming", true)
	_banner_box.add_child(pc)
	var tw := pc.create_tween()
	tw.tween_interval(20.0)
	tw.tween_callback(func():
		if is_instance_valid(pc):
			pc.queue_free()
			decline_incoming(true))


func _update_gps() -> void:
	if _gps == null:
		return
	var pl := GameState.get_player() if has_node("/root/GameState") else null
	if not has_waypoint() or pl == null or not GameState.in_game:
		_gps.visible = false
		return
	var d := Vector2(waypoint.x - pl.global_position.x, waypoint.z - pl.global_position.z)
	if d.length() < 12.0:
		notify("map", "Arrived", waypoint_label)
		clear_waypoint()
		_gps.visible = false
		return
	var fwd := -pl.global_transform.basis.z
	var rel := rad_to_deg(Vector2(fwd.x, fwd.z).angle_to(d))
	var arrows := ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"]
	var idx := int(round(fposmod(rel, 360.0) / 45.0)) % 8
	_gps.text = "%s  %s  ·  %d m" % [arrows[idx], waypoint_label, int(d.length())]
	_gps.visible = true


func _process(_d: float) -> void:
	if _gps and _gps.visible and Engine.get_process_frames() % 10 == 0:
		_update_gps()
	if _banner_box:
		# Banners never sit on top of the phone, a menu, or the driving gauges.
		var ui := get_node_or_null("/root/UI")
		_banner_box.visible = _ui == null and not (ui and ui.is_panel_open())
		var veh := get_node_or_null("/root/Vehicles")
		var lift := 300.0 if veh and veh.has_method("is_driving") and veh.is_driving() else 0.0
		_banner_box.offset_bottom = -36.0 - lift
		_banner_box.offset_top = -36.0 - lift


func open(app: String = "") -> void:
	if not has_node("/root/UI"):
		return
	if _ui and is_instance_valid(_ui):
		if app != "":
			_ui.show_app(app)
		return
	if UI.is_panel_open():
		return
	_ui = load("res://phone/phone_ui.gd").new()
	_ui.start_app = app
	UI.open_panel(_ui)


func close() -> void:
	if _ui and is_instance_valid(_ui):
		UI.close_panel(_ui)
	_ui = null


func is_open() -> bool:
	return _ui != null and is_instance_valid(_ui)


func _unhandled_input(event: InputEvent) -> void:
	if not has_node("/root/GameState") or not GameState.in_game:
		return
	if event.is_action_pressed("phone"):
		if current_call.get("state", "") == "incoming":
			for c in _banner_box.get_children():
				if c.has_meta("incoming"):
					c.queue_free()
			answer_incoming()
		elif is_open():
			close()
		else:
			open()
		get_viewport().set_input_as_handled()


# ============================================================================ save
func _on_game_started() -> void:
	if _loaded:
		_loaded = false
		return
	notifications.clear()
	threads.clear()
	call_log.clear()
	plans.clear()
	reminders.clear()
	feed.clear()
	_pending_replies.clear()
	battery = 100.0
	followers = rng.randi_range(40, 160)
	posts_made = 0
	clear_waypoint()
	send_message("mom", "Hi sweetie! Hope the move went OK. Call me when you're settled. Love, Mom", {"silent": true, "kind": "mom", "choices": _mom_choices()})
	for i in 6:
		_generate_post()


func save_data() -> Dictionary:
	return {"version": 1, "notifications": notifications.duplicate(true), "threads": threads.duplicate(true),
		"call_log": call_log.duplicate(true), "plans": plans.duplicate(true), "reminders": reminders.duplicate(true),
		"feed": feed.duplicate(true), "settings": settings.duplicate(true), "battery": battery,
		"waypoint": [waypoint.x, waypoint.y, waypoint.z] if has_waypoint() else [], "waypoint_label": waypoint_label,
		"followers": followers, "posts_made": posts_made, "seq": _seq, "pending": _pending_replies.duplicate(true)}


func load_data(d: Dictionary) -> void:
	_loaded = true
	notifications = d.get("notifications", []).duplicate(true)
	threads = d.get("threads", {}).duplicate(true)
	call_log = d.get("call_log", []).duplicate(true)
	plans = d.get("plans", []).duplicate(true)
	reminders = d.get("reminders", []).duplicate(true)
	feed = d.get("feed", []).duplicate(true)
	var s: Dictionary = d.get("settings", {})
	for k in s:
		settings[k] = s[k]
	battery = float(d.get("battery", 100.0))
	var w: Array = d.get("waypoint", [])
	waypoint = Vector3(float(w[0]), float(w[1]), float(w[2])) if w.size() == 3 else Vector3.INF
	waypoint_label = str(d.get("waypoint_label", ""))
	followers = int(d.get("followers", 0))
	posts_made = int(d.get("posts_made", 0))
	_seq = int(d.get("seq", 1))
	_pending_replies = d.get("pending", []).duplicate(true)
	current_call = {}
	plans_changed.emit()
	feed_changed.emit()
