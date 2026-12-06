## Autoload "CityLife": makes Cathedral Mount a living city.
##   project.godot:  CityLife="*res://citylife/city_life.gd"
##
## Owns the calendar, the weather, business hours, every NPC's daily routine
## (built fresh each day), NPC life profiles (money, cars, favourite places,
## family) and what NPCs remember about the player. When the city scene is
## ready it adds the world layer: traffic, weather effects, interior lights,
## ambient audio, NPC behaviour near the player and random street events.
## API: godot/citylife/INTERFACES.md.
extends Node

signal weather_changed(condition: String, label: String)
signal date_changed(game_day: int, info: Dictionary)
signal npc_remembered(npc_id: String, kind: String, weight: float)
signal world_event_started(event: Dictionary)
signal world_event_ended(event: Dictionary)
signal ready_for_npcs

const SEED := 1795

var weather := CityWeather.new(SEED)
var memory := NpcMemory.new()
var routines: NpcRoutines
var world_layer: Node3D
var events: CityEvents
var ready_state := false

var _last_condition := ""
var _last_day := -1
var _rel_prev := {}
var _pending_load := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	events = CityEvents.new(self)
	var gs := get_node_or_null("/root/GameState")
	if gs:
		if gs.has_method("register_saveable"):
			gs.register_saveable("citylife", self)
		gs.world_ready.connect(_on_world_ready)
	var npcs := get_node_or_null("/root/NPCs")
	if npcs:
		if npcs.get("ready_state"):
			_setup_npcs.call_deferred()
		else:
			npcs.population_ready.connect(_setup_npcs)
		if npcs.has_signal("npc_witnessed_crime"):
			npcs.npc_witnessed_crime.connect(_on_witnessed)
		if npcs.has_signal("record_changed"):
			npcs.record_changed.connect(_on_record_changed)
	_hook_other_systems.call_deferred()
	if gs and gs.get("world"):
		_on_world_ready.call_deferred(gs.world)


func _hook_other_systems() -> void:
	var law := get_node_or_null("/root/Law")
	if law:
		if law.has_signal("npc_harmed"):
			law.npc_harmed.connect(func(npc_id, harm, _c): remember(str(npc_id), "victim", -8.0 if str(harm) != "robbed" else -6.0, str(harm)))
		if law.has_signal("arrested"):
			law.arrested.connect(func(_b): _nearby_remember("saw_arrest", 25.0))
	var dlg := get_node_or_null("/root/Dialogue")
	if dlg and dlg.has_signal("conversation_ended"):
		dlg.conversation_ended.connect(func(npc_id): remember(str(npc_id), "chat" if memory.has_met(str(npc_id)) else "met"))
	var life := get_node_or_null("/root/Life")
	if life:
		var rel = life.get("relationships")
		if rel and rel.has_signal("relationship_changed"):
			rel.relationship_changed.connect(_on_relationship_changed)
		var acts = life.get("actions")
		if acts and acts.has_signal("action_finished"):
			acts.action_finished.connect(_on_action_finished)


func _setup_npcs() -> void:
	if ready_state:
		return
	var npcs := get_node_or_null("/root/NPCs")
	if npcs == null or npcs.sim == null:
		return
	routines = NpcRoutines.new(npcs.population, npcs.buildings, weather)
	NpcLifeProfile.build_all(npcs.population, npcs.buildings, routines.places)
	routines.event_rows = events.rows_for
	npcs.sim.schedule_provider = routines.schedule
	npcs.sim.tick_hook = func(day: int) -> void: routines.prebuild(day, 30)
	if _pending_load.has("appointments"):
		_load_appointments(_pending_load.appointments)
	ready_state = true
	ready_for_npcs.emit()


func _on_world_ready(world: Node3D) -> void:
	if world_layer and is_instance_valid(world_layer):
		world_layer.queue_free()
	world_layer = CityLifeWorld.new()
	world_layer.name = "CityLife"
	world.add_child(world_layer)


func _process(_d: float) -> void:
	var t := now_hours()
	var w := weather.sample(t)
	if w.condition != _last_condition:
		_last_condition = w.condition
		weather_changed.emit(w.condition, w.label)
	var gd := game_day()
	if gd != _last_day:
		_last_day = gd
		date_changed.emit(gd, CityCalendar.describe(gd))
	events.tick(t)


# ----------------------------------------------------------------------------- time, date, weather

## Game hours since Day 1 00:00.
func now_hours() -> float:
	var c := get_node_or_null("/root/GameClock")
	return float(c.total_minutes) / 60.0 if c else 8.0


## GameClock day (1-based).
func game_day() -> int:
	return int(floor(now_hours() / 24.0)) + 1


func today() -> Dictionary:
	return CityCalendar.describe(game_day())


## "Mon, Aug 24 2026"
func date_string() -> String:
	return CityCalendar.short_string(game_day())


func weather_now() -> Dictionary:
	return weather.sample(now_hours())


## "Rain, 61°F"
func weather_string() -> String:
	var w := weather_now()
	return "%s, %d°F" % [w.label, int(round(float(w.temp_f)))]


func forecast(hours := 24.0) -> Array:
	return weather.forecast(now_hours(), hours)


func set_weather(condition: String, hours := 6.0) -> void:
	weather.force(condition, now_hours(), hours)
	if routines: routines.invalidate()


# ----------------------------------------------------------------------------- places

func _building(id: String) -> Dictionary:
	var npcs := get_node_or_null("/root/NPCs")
	if npcs and routines:
		var bi: int = routines.places.by_id.get(id, -1)
		if bi >= 0:
			return npcs.buildings[bi]
	var cd := get_node_or_null("/root/CityData")
	if cd:
		var b: Dictionary = cd.building(id)
		if not b.is_empty():
			var bus = b.get("business")
			return {"id": id, "typology": b.get("typology", ""), "business": bus.get("type") if bus is Dictionary else bus,
				"name": b.get("name")}
	return {}


func is_open(building_id: String) -> bool:
	var b := _building(building_id)
	return b.is_empty() or BusinessHours.is_open_at(b, now_hours())


func hours_text(building_id: String) -> String:
	var b := _building(building_id)
	return BusinessHours.hours_text(b, game_day()) if not b.is_empty() else ""


func week_hours(building_id: String) -> PackedStringArray:
	var b := _building(building_id)
	return BusinessHours.week_text(b, game_day()) if not b.is_empty() else PackedStringArray()


func has_hours(building_id: String) -> bool:
	var b := _building(building_id)
	return not b.is_empty() and BusinessHours.has_hours(b)


## How busy a building is right now: NPCs whose current block is there.
func occupancy(building_id: String) -> int:
	var npcs := get_node_or_null("/root/NPCs")
	if npcs == null or npcs.sim == null or routines == null:
		return 0
	var bi: int = routines.places.by_id.get(building_id, -1)
	if bi < 0:
		return 0
	var n := 0
	var sim: NpcSimulation = npcs.sim
	for i in npcs.population.size():
		if sim.state[i] == NpcSimulation.AT_PLACE and sim._bld[i] == bi:
			n += 1
	return n


# ----------------------------------------------------------------------------- NPC lives

func _index(id) -> int:
	var npcs := get_node_or_null("/root/NPCs")
	return npcs.index_of(id) if npcs else -1


func npc_life(id) -> Dictionary:
	var npcs := get_node_or_null("/root/NPCs")
	return npcs.get_record(id).get("life", {}) if npcs else {}


## Today's plan in words, e.g. ["7:10 AM  at home", "9:00 AM  working at Pamlico Coffee House", ...].
func npc_day(id) -> PackedStringArray:
	var i := _index(id)
	if i < 0 or routines == null:
		return PackedStringArray()
	return routines.describe_day(i, int(floor(now_hours() / 24.0)))


## What they are doing now, in words: "working at Pamlico Coffee House".
func npc_doing(id) -> String:
	var npcs := get_node_or_null("/root/NPCs")
	var i := _index(id)
	if npcs == null or i < 0 or routines == null:
		return ""
	var sim: NpcSimulation = npcs.sim
	if sim.state[i] == NpcSimulation.WALKING or sim.state[i] == NpcSimulation.RIDING:
		return "driving somewhere" if travel_mode(i) == "car" and sim.state[i] == NpcSimulation.RIDING else "on the way somewhere"
	var b := sim.block_of(i)
	return routines.describe_block(b) if not b.is_empty() else ""


## How NPC i is getting around right now: car, bus, bike or walk.
func travel_mode(i: int) -> String:
	var npcs := get_node_or_null("/root/NPCs")
	if npcs == null or i < 0 or i >= npcs.population.size():
		return "walk"
	var life: Dictionary = npcs.population[i].get("life", {})
	var mode := str(life.get("commute", "walk"))
	if mode != "car" and not life.get("car", {}).is_empty() and weather.is_bad(now_hours()):
		mode = "car"
	return mode


## Ask an NPC to be somewhere (a date, meeting up, a job interview). day is the
## GameClock day (1-based); hours are decimal. Returns false for unknown ids.
func add_appointment(id, game_day_1: int, start_hour: float, end_hour: float, activity: String, building_id := "", spot = null) -> bool:
	var i := _index(id)
	if i < 0 or routines == null:
		return false
	var bi: int = routines.places.by_id.get(building_id, routines.home_of(get_node("/root/NPCs").population[i]))
	routines.add_appointment(i, game_day_1 - 1, start_hour, end_hour, activity, bi, spot)
	get_node("/root/NPCs").sim.refresh(i)
	return true


func clear_appointments(id) -> void:
	var i := _index(id)
	if i >= 0 and routines:
		routines.clear_appointments(i)
		get_node("/root/NPCs").sim.refresh(i)


func _on_record_changed(index: int) -> void:
	if routines:
		var npcs := get_node("/root/NPCs")
		var rec: Dictionary = npcs.population[index]
		rec.life = NpcLifeProfile.build(rec, npcs.buildings, routines.places)
		routines.invalidate(index)
		npcs.sim.refresh(index)


# ----------------------------------------------------------------------------- memory

func remember(npc_id: String, kind: String, weight = null, note := "") -> void:
	if npc_id == "":
		return
	var w = weight if weight != null else NpcMemory.KINDS.get(kind, [0.0])[0]
	memory.remember(npc_id, kind, w, now_hours() / 24.0, note, _where())
	npc_remembered.emit(npc_id, kind, float(w))


func opinion(npc_id: String) -> float:
	return memory.opinion(npc_id, now_hours() / 24.0)


func mood_toward_player(npc_id: String) -> String:
	return memory.mood_word(npc_id, now_hours() / 24.0)


func memories(npc_id: String) -> Array:
	return memory.entries(npc_id)


func _where() -> String:
	var life := get_node_or_null("/root/Life")
	if life and life.has_method("get") and life.get("place") is Dictionary:
		return str(life.place.get("name", ""))
	return ""


func _nearby_remember(kind: String, radius: float) -> void:
	var gs := get_node_or_null("/root/GameState")
	var p: Node3D = gs.get_player() if gs else null
	if p == null:
		return
	for b in get_tree().get_nodes_in_group("npc"):
		if b is Node3D and (b as Node3D).global_position.distance_to(p.global_position) < radius and b.get("npc_id"):
			remember(str(b.npc_id), kind)


func _on_witnessed(index: int, crime_id, _crime_class, _pos) -> void:
	var npcs := get_node_or_null("/root/NPCs")
	if npcs and index >= 0 and index < npcs.population.size():
		remember(str(npcs.population[index].npc_id), "witnessed_crime", null, str(crime_id))


func _on_relationship_changed(npc_id: String, friendship: float, romance: float) -> void:
	var prev: Vector2 = _rel_prev.get(npc_id, Vector2(friendship, romance))
	_rel_prev[npc_id] = Vector2(friendship, romance)
	var df := friendship - prev.x
	var dr := romance - prev.y
	if df >= 4.0: remember(npc_id, "helped", clampf(df / 3.0, 1.0, 4.0))
	elif df <= -4.0: remember(npc_id, "insult", clampf(df / 3.0, -4.0, -1.0))
	if dr >= 4.0: remember(npc_id, "flirt", clampf(dr / 4.0, 0.5, 2.0))
	elif dr <= -4.0: remember(npc_id, "rejected")


func _on_action_finished(id: String, target, _result) -> void:
	var npc_id := ""
	if target is Node and target.get("npc_id"):
		npc_id = str(target.npc_id)
	elif target is Node and target.get_parent() and target.get_parent().get("npc_id"):
		npc_id = str(target.get_parent().npc_id)
	elif target is String and str(target).begins_with("npc_"):
		npc_id = target
	if npc_id == "":
		return
	var low := id.to_lower()
	for k in ["insult", "flirt", "compliment", "gift", "date", "threat"]:
		if low.contains(k):
			remember(npc_id, "threatened" if k == "threat" else k)
			return
	if low.contains("help") or low.contains("favor"):
		remember(npc_id, "helped")


# ----------------------------------------------------------------------------- save

func save_data() -> Dictionary:
	var appts := {}
	if routines:
		var npcs := get_node("/root/NPCs")
		for i in routines.appointments:
			var rows: Array = []
			for r in routines.appointments[i]:
				var spot = r[5]
				rows.append([r[0], r[1], r[2], r[3], str(npcs.buildings[r[4]].id), [spot.x, spot.y, spot.z] if spot is Vector3 else null])
			appts[str(npcs.population[i].npc_id)] = rows
	return {"weather": weather.save_data(), "memory": memory.save_data(), "appointments": appts, "events": events.save_data()}


func load_data(d: Dictionary) -> void:
	weather.load_data(d.get("weather", {}))
	memory.load_data(d.get("memory", {}))
	events.load_data(d.get("events", {}))
	if routines:
		_load_appointments(d.get("appointments", {}))
	else:
		_pending_load["appointments"] = d.get("appointments", {})


func _load_appointments(appts: Dictionary) -> void:
	var npcs := get_node("/root/NPCs")
	routines.appointments.clear()
	for npc_id in appts:
		var i: int = npcs.index_of(npc_id)
		if i < 0:
			continue
		for r in appts[npc_id]:
			var bi: int = routines.places.by_id.get(str(r[4]), -1)
			if bi < 0:
				continue
			var spot = Vector3(r[5][0], r[5][1], r[5][2]) if r[5] is Array else null
			routines.appointments.get_or_add(i, []).append([int(r[0]), float(r[1]), float(r[2]), str(r[3]), bi, spot])
	routines.invalidate()
