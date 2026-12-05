extends Node
## Player profile, save/load registry and the global action bus.
## Autoload name: GameState. See docs/INTERFACES.md.

signal game_started
## Emitted once the city scene is loaded and the player is spawned. Add your streamers / managers
## as children of `world` (a Node3D at the city origin). Also available later as GameState.world.
signal world_ready(world: Node3D)
signal game_saved(slot: int)
signal game_loaded(slot: int)
## Fired for EVERY interaction the player (or an NPC) performs through an Interactable.
## Life systems listen here to apply needs, skills, money and relationship effects.
signal action_performed(action_id: String, target: Node, actor: Node)
signal profile_changed

const SAVE_DIR := "user://saves"
## Every new life starts with this much cash. Life systems read it from player_profile.starting_cash.
const STARTING_CASH := 1000

var player_profile: Dictionary = default_profile()
var in_game: bool = false
var world: Node3D = null

var _saveables: Dictionary = {}  # id -> Node with save_data()/load_data()
var _pending: Dictionary = {}    # loaded data for ids that register later


func _ready() -> void:
	register_saveable("clock", GameClock)
	get_tree().auto_accept_quit = true
	_hook_sleep_autosave.call_deferred()


## Autosave after you sleep (any time-skipping rest action).
func _hook_sleep_autosave() -> void:
	var life := get_node_or_null("/root/Life")
	if life and life.get("actions") and life.actions.has_signal("action_finished"):
		life.actions.action_finished.connect(func(id: String, _t, res: Dictionary):
			if res.get("ok", false) and life.actions.get_def(id).get("time_skip", false):
				autosave.call_deferred())


static func bmi(p: Dictionary) -> float:
	var h: float = float(p.get("height_cm", 175)) / 100.0
	return float(p.get("weight_kg", 70.0)) / (h * h)


static func default_profile() -> Dictionary:
	return {
		"starting_cash": STARTING_CASH,
		"name": "Alex",
		"sex": "male",          # "male" | "female"
		"age": 20,              # 18..80
		"height_cm": 175,       # 150..200
		"weight_kg": 70.0,      # 40..150; BMI drives body shape (and attractiveness in Life)
		"muscle": 4,            # 1..10 starting muscularity preset (7 = best for attractiveness)
		"build": 0.5,           # derived 0 slim .. 1 heavy (from BMI), used by the body mesh
		"skin": 2,              # index into Appearance.SKIN_TONES
		"hair_style": 1,        # index into Appearance.HAIR_STYLES
		"hair_color": 1,        # index into Appearance.HAIR_COLORS
		"shirt_color": 0,       # index into Appearance.CLOTH_COLORS
		"pants_color": 3,
	}


func get_player() -> Node3D:
	return get_tree().get_first_node_in_group("player") as Node3D


## Register any node that should persist. It needs save_data() -> Dictionary and load_data(d).
func register_saveable(id: String, node: Object) -> void:
	_saveables[id] = node
	if _pending.has(id) and node.has_method("load_data"):
		node.load_data(_pending[id])
		_pending.erase(id)


func unregister_saveable(id: String) -> void:
	_saveables.erase(id)


func emit_action(action_id: String, target: Node, actor: Node) -> void:
	action_performed.emit(action_id, target, actor)


## Slot 0 is the autosave; 1..MAX_SLOTS are manual slots.
const MAX_SLOTS := 5
const AUTOSAVE_SLOT := 0
const SAVE_VERSION := 2
## Real seconds between autosaves while playing (also on sleep and when the window closes).
var autosave_interval := 300.0
var autosave_enabled := true
var last_save_error := ""
var playtime_s := 0.0
var _autosave_t := 0.0


func save_path(slot: int) -> String:
	return "%s/slot%d.json" % [SAVE_DIR, slot]


func _backup_path(slot: int) -> String:
	return "%s/slot%d.bak.json" % [SAVE_DIR, slot]


func _meta_path(slot: int) -> String:
	return "%s/slot%d.meta.json" % [SAVE_DIR, slot]


func has_save(slot: int) -> bool:
	return FileAccess.file_exists(save_path(slot)) or FileAccess.file_exists(_backup_path(slot))


## Small header for save-slot lists: {slot, name, day, time, date, cash, place, saved_at, unix, playtime_s}.
func save_info(slot: int) -> Dictionary:
	if not has_save(slot):
		return {}
	var m: Variant = JSON.parse_string(FileAccess.get_file_as_string(_meta_path(slot))) if FileAccess.file_exists(_meta_path(slot)) else null
	if m is Dictionary:
		return m
	var data := _read_save_file(save_path(slot))
	if data.is_empty():
		data = _read_save_file(_backup_path(slot))
	return data.get("meta", {"slot": slot, "name": str(data.get("profile", {}).get("name", "?"))})


## The slot saved most recently (autosave included), or -1.
func latest_slot() -> int:
	var best := -1
	var best_t := -1.0
	for s in range(0, MAX_SLOTS + 1):
		if has_save(s):
			var t := float(save_info(s).get("unix", 0.0))
			if t > best_t:
				best_t = t
				best = s
	return best


func delete_save(slot: int) -> void:
	for p in [save_path(slot), _backup_path(slot), _meta_path(slot)]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


func _make_meta(slot: int, data: Dictionary) -> Dictionary:
	var life := get_node_or_null("/root/Life")
	var place := ""
	if life and life.get("place") is Dictionary:
		place = str(life.place.get("name", life.place.get("district", "")))
	var cash := 0.0
	if life and life.get("money"):
		cash = float(life.money.cash) + float(life.money.bank)
	return {"slot": slot, "name": str(player_profile.get("name", "")), "day": GameClock.day, "time": GameClock.time_string(),
		"date": GameClock.date_string(), "money": snappedf(cash, 0.01), "place": place, "saved_at": Time.get_datetime_string_from_system(false, true),
		"unix": Time.get_unix_time_from_system(), "playtime_s": int(playtime_s), "version": SAVE_VERSION,
		"systems": (data.get("systems", {}) as Dictionary).keys()}


## Writes the save atomically: temp file, verify it parses, keep the previous save as .bak,
## then swap. A crash mid-save never leaves a broken slot.
func save_game(slot: int = 1) -> bool:
	last_save_error = ""
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var data := {"version": SAVE_VERSION, "profile": player_profile, "systems": {}}
	var p := get_player()
	if p:
		data["player_pos"] = [p.global_position.x, p.global_position.y, p.global_position.z, p.rotation.y]
		if p.get("third_person") != null:
			data["camera_third_person"] = bool(p.third_person)
	data["playtime_s"] = playtime_s
	for id in _saveables:
		var n = _saveables[id]
		if is_instance_valid(n) and n.has_method("save_data"):
			var sd: Variant = n.save_data()
			if sd is Dictionary:
				data["systems"][id] = sd
	# Systems that registered after the last load but whose data we still hold come along too.
	for id in _pending:
		if not data["systems"].has(id):
			data["systems"][id] = _pending[id]
	data["meta"] = _make_meta(slot, data)
	# Checksum over the normalized form (numbers as they read back from JSON).
	data["systems"] = JSON.parse_string(JSON.stringify(data["systems"]))
	data["checksum"] = JSON.stringify(data["systems"]).md5_text()
	var text := JSON.stringify(data, "\t")
	var tmp := save_path(slot) + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		last_save_error = "Can't write %s (%s)" % [tmp, error_string(FileAccess.get_open_error())]
		return false
	f.store_string(text)
	f.close()
	if _read_save_file(tmp).is_empty():
		last_save_error = "The save didn't verify."
		DirAccess.remove_absolute(tmp)
		return false
	if FileAccess.file_exists(save_path(slot)):
		if FileAccess.file_exists(_backup_path(slot)):
			DirAccess.remove_absolute(_backup_path(slot))
		DirAccess.rename_absolute(save_path(slot), _backup_path(slot))
	var err := DirAccess.rename_absolute(tmp, save_path(slot))
	if err != OK:
		last_save_error = "Couldn't finish the save (%s)" % error_string(err)
		return false
	var mf := FileAccess.open(_meta_path(slot), FileAccess.WRITE)
	if mf:
		mf.store_string(JSON.stringify(data["meta"]))
		mf.close()
	_autosave_t = 0.0
	game_saved.emit(slot)
	return true


## Parses and verifies a save file; {} when missing, unreadable or corrupted.
func _read_save_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY or not data.has("systems"):
		return {}
	if data.has("checksum") and JSON.stringify(data["systems"]).md5_text() != str(data["checksum"]):
		push_warning("Save %s failed its checksum." % path)
		return {}
	return _migrate(data)


## Brings older saves up to SAVE_VERSION.
func _migrate(data: Dictionary) -> Dictionary:
	var v := int(data.get("version", 1))
	if v < 2:
		data["playtime_s"] = 0.0
		data["version"] = 2
	return data


## Reads the save (falling back to the backup if the main file is damaged). Systems get
## load_data() immediately; the world applies player_pos after it spawns.
func load_game(slot: int = 1) -> Dictionary:
	if not has_save(slot):
		return {}
	var data := _read_save_file(save_path(slot))
	var used_backup := false
	if data.is_empty():
		data = _read_save_file(_backup_path(slot))
		used_backup = true
	if data.is_empty():
		last_save_error = "Save %d is damaged." % slot
		return {}
	player_profile = default_profile()
	player_profile.merge(data.get("profile", {}), true)
	playtime_s = float(data.get("playtime_s", 0.0))
	_pending.clear()
	var systems: Dictionary = data.get("systems", {})
	for id in systems:
		var n = _saveables.get(id)
		if is_instance_valid(n) and n.has_method("load_data"):
			n.load_data(systems[id])
		else:
			_pending[id] = systems[id]
	if used_backup:
		data["used_backup"] = true
		var ui := get_node_or_null("/root/UI")
		if ui:
			ui.notify.call_deferred("The latest save was damaged, so the one before it was loaded.")
	game_loaded.emit(slot)
	return data


func autosave() -> bool:
	if not autosave_enabled or not in_game or get_player() == null:
		return false
	var law := get_node_or_null("/root/Law")
	if law and law.has_method("is_wanted") and law.is_wanted():
		return false   # no autosaving with the police on you
	var ok := save_game(AUTOSAVE_SLOT)
	var ui := get_node_or_null("/root/UI")
	if ok and ui:
		ui.notify("Autosaved.", 1.5)
	return ok


func _process(delta: float) -> void:
	if not in_game or get_tree().paused:
		return
	playtime_s += delta
	_autosave_t += delta
	if _autosave_t >= autosave_interval:
		_autosave_t = 0.0
		autosave()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and in_game:
		save_game(AUTOSAVE_SLOT)
