## The city's ambient soundscape, mixed from what is actually around the player:
## traffic rumble from nearby cars and the hour, crowd murmur from the people
## close by, birds on fair days, crickets on warm nights, rain and wind from the
## weather, room tone and muffled weather indoors. All sounds are synthesized
## (CityAudioBank) on a worker thread at startup.
class_name CityAudio
extends Node

var players := {}
var _target := {}
var _ready_streams := false
var _task := -1


func _ready() -> void:
	for k in ["traffic", "crowd", "birds", "crickets", "rain", "wind", "room"]:
		var p := AudioStreamPlayer.new()
		p.name = k
		p.volume_db = -80.0
		p.bus = "Master"
		add_child(p)
		players[k] = p
	_task = WorkerThreadPool.add_task(_build_streams)


func _build_streams() -> void:
	CityAudioBank.traffic(); CityAudioBank.crowd(); CityAudioBank.birds(); CityAudioBank.crickets()
	CityAudioBank.rain(); CityAudioBank.wind(); CityAudioBank.room_tone(); CityAudioBank.thunder(); CityAudioBank.honk(); CityAudioBank.honk(true)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _process(delta: float) -> void:
	if not _ready_streams:
		if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
			WorkerThreadPool.wait_for_task_completion(_task)
			_task = -1
			var s := {"traffic": CityAudioBank.traffic(), "crowd": CityAudioBank.crowd(), "birds": CityAudioBank.birds(),
				"crickets": CityAudioBank.crickets(), "rain": CityAudioBank.rain(), "wind": CityAudioBank.wind(), "room": CityAudioBank.room_tone()}
			for k in s:
				players[k].stream = s[k]
				players[k].play()
			_ready_streams = true
		return
	var cl := get_node_or_null("/root/CityLife")
	if cl == null:
		return
	var w: Dictionary = cl.weather_now()
	var h: float = fmod(cl.now_hours(), 24.0)
	var focus := _focus()
	var inside := _inside(focus)
	var settings := get_node_or_null("/root/Settings")
	var master := 1.0
	if settings and "ambient_volume" in settings:
		master = float(settings.ambient_volume)
	# Traffic: cars within 120 m plus the city's hum by hour.
	var cars := 0.0
	var tr = cl.world_layer.traffic if cl.world_layer and cl.world_layer.get("traffic") else null
	if tr:
		for c in tr.cars:
			var d := (c as Node3D).global_position.distance_to(focus)
			cars += clampf(1.0 - d / 120.0, 0.0, 1.0)
	var hum := 0.15 + 0.25 * _busy(h)
	_target.traffic = clampf(hum + cars * 0.09, 0.0, 0.9)
	# Crowd: loaded NPC bodies close by.
	var people := 0.0
	var npcs := get_node_or_null("/root/NPCs")
	if npcs and npcs.get("streamer"):
		for b in npcs.loaded_bodies():
			var d2 := (b as Node3D).global_position.distance_to(focus)
			people += clampf(1.0 - d2 / 30.0, 0.0, 1.0)
	_target.crowd = clampf(people * 0.08, 0.0, 0.8)
	var rain: float = float(w.rain)
	var daylight := smoothstep(5.5, 7.0, h) * (1.0 - smoothstep(19.0, 20.5, h))
	_target.birds = daylight * (1.0 - clampf(rain * 3.0, 0.0, 1.0)) * (0.55 if float(w.temp_f) > 40.0 else 0.15)
	_target.crickets = (1.0 - daylight) * clampf((float(w.temp_f) - 52.0) / 15.0, 0.0, 1.0) * (1.0 - clampf(rain * 3.0, 0.0, 1.0)) * 0.5
	_target.rain = clampf(rain * 1.1, 0.0, 1.0)
	_target.wind = clampf((float(w.wind) - 2.0) / 8.0, 0.0, 0.8)
	_target.room = 0.0
	if inside:
		for k in ["traffic", "birds", "crickets", "wind"]:
			_target[k] *= 0.2
		_target.rain *= 0.35
		_target.crowd *= 0.8
		_target.room = 0.35
	for k in players:
		var p: AudioStreamPlayer = players[k]
		var cur := db_to_linear(p.volume_db)
		var lin := move_toward(cur, float(_target.get(k, 0.0)) * master, delta * 0.6)
		p.volume_db = linear_to_db(maxf(lin, 0.0001))


## 0 at night .. 1 at the rush hours.
static func _busy(h: float) -> float:
	var am := exp(-pow((h - 8.0) / 1.5, 2.0))
	var pm := exp(-pow((h - 17.5) / 2.0, 2.0))
	var day := smoothstep(6.0, 9.0, h) * (1.0 - smoothstep(21.0, 24.0, h)) * 0.6
	return clampf(maxf(maxf(am, pm), day), 0.0, 1.0)


func _focus() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	return cam.global_position if cam else Vector3.ZERO


func _inside(p: Vector3) -> bool:
	var cd := get_node_or_null("/root/CityData")
	return cd != null and not cd.room_at(p).is_empty()
