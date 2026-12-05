## Gym training: three sets of an exercise. A marker sweeps a bar; press Space when it's in the
## green zone for a clean rep. Clean reps build fitness and muscle (Life.body.exercised). The zone
## shrinks as you tire, and grows with Fitness skill.
extends Control

const EXERCISES := ["Bench press", "Squats", "Deadlifts", "Pull-ups", "Shoulder press", "Rows"]
const REPS_PER_SET := 8
const SETS := 3

var host: Node
var exercise := ""
var set_i := 1
var rep_i := 0
var good := 0
var missed := 0
var pos := 0.0
var dir := 1.0
var speed := 1.1
var zone_c := 0.5
var zone_w := 0.18
var phase := "lift"     # lift | rest | done
var rest_t := 0.0
var flash := ""
var flash_t := 0.0
var _rng := RandomNumberGenerator.new()
var _font: Font


func setup(p_host: Node) -> void:
	host = p_host


func _ready() -> void:
	_rng.randomize()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = UI.body_font if UI.get("body_font") else ThemeDB.fallback_font
	exercise = EXERCISES[_rng.randi_range(0, EXERCISES.size() - 1)]
	var life := get_node_or_null("/root/Life")
	var fit := int(life.skills.level("fitness")) if life and life.get("skills") else 0
	var energy: float = float(life.needs.get_value("energy")) if life and life.get("needs") else 80.0
	zone_w = clampf(0.14 + fit * 0.012 - (50.0 - minf(energy, 50.0)) * 0.002, 0.07, 0.3)
	_new_zone()


func _new_zone() -> void:
	zone_c = _rng.randf_range(0.25, 0.75)


func _process(delta: float) -> void:
	if flash_t > 0.0:
		flash_t -= delta
	match phase:
		"lift":
			pos += dir * speed * delta
			if pos > 1.0:
				pos = 1.0
				dir = -1.0
			elif pos < 0.0:
				pos = 0.0
				dir = 1.0
		"rest":
			rest_t -= delta
			if rest_t <= 0.0:
				phase = "lift"
				_new_zone()
	queue_redraw()


## One rep attempt at the marker's current position. Exposed for tests.
func press() -> void:
	if phase == "done":
		_close()
		return
	if phase != "lift":
		return
	if absf(pos - zone_c) <= zone_w * 0.5:
		good += 1
		flash = "Clean rep!"
	else:
		missed += 1
		flash = "Sloppy..."
	flash_t = 0.6
	rep_i += 1
	# Fatigue: faster marker, smaller zone.
	speed += 0.05
	zone_w = maxf(0.06, zone_w - 0.004)
	_new_zone()
	if rep_i >= REPS_PER_SET:
		rep_i = 0
		if set_i >= SETS:
			_finish()
		else:
			set_i += 1
			phase = "rest"
			rest_t = 1.5
			speed = maxf(1.0, speed - 0.2)


func _finish() -> void:
	phase = "done"
	var score := float(good) / float(REPS_PER_SET * SETS)
	flash = "Workout done: %d clean reps of %d. %s  (Space / Esc)" % [good, REPS_PER_SET * SETS, "Beast mode." if score > 0.75 else ("Solid." if score > 0.45 else "Rough day.")]
	flash_t = 999.0
	if host and host.has_method("finish_minigame"):
		host.finish_minigame("workout", {"good_reps": good, "missed": missed, "sets": SETS, "score": score, "exercise": exercise})


func _close() -> void:
	UI.close_panel(self)


func on_back() -> void:
	if phase != "done" and good + missed > 0:
		_finish()
	_close()


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		press()


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_SPACE:
		press()
		get_viewport().set_input_as_handled()


func _draw() -> void:
	var s := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, s), Color(0.06, 0.07, 0.08, 0.95))
	draw_string(UI.title_font, Vector2(60, 90), exercise.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 64, Color("#F2C14E"))
	draw_string(_font, Vector2(60, 132), "Set %d of %d   ·   Rep %d of %d   ·   Clean reps %d" % [set_i, SETS, mini(rep_i + 1, REPS_PER_SET), REPS_PER_SET, good],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color.WHITE)
	var bar := Rect2(s.x * 0.15, s.y * 0.5 - 22, s.x * 0.7, 44)
	draw_rect(bar, Color("#2F3133"))
	var z := Rect2(bar.position.x + (zone_c - zone_w * 0.5) * bar.size.x, bar.position.y, zone_w * bar.size.x, bar.size.y)
	draw_rect(z, Color("#4F9A5A"))
	var mx := bar.position.x + pos * bar.size.x
	draw_rect(Rect2(mx - 4, bar.position.y - 14, 8, bar.size.y + 28), Color("#F3F0E8"))
	if phase == "rest":
		draw_string(_font, Vector2(bar.position.x, bar.end.y + 60), "Rest... shake it out.", HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color("#80B4D9"))
	if flash_t > 0.0:
		draw_string(_font, Vector2(bar.position.x, bar.position.y - 50), flash, HORIZONTAL_ALIGNMENT_LEFT, s.x * 0.7, 28,
			Color("#9BD08A") if flash.begins_with("Clean") or phase == "done" else Color("#FF8A7A"))
	draw_string(_font, Vector2(60, s.y - 40), "Space or click when the marker is in the green  ·  Esc: stop", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 1, 1, 0.6))
