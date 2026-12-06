extends CanvasLayer
## Speedometer, speed limit, fuel and damage gauges while driving, plus a note line (test drives).

var car: Car
var _root: Control
var _note := ""


func _ready() -> void:
	layer = 20
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.draw.connect(_draw_hud)
	add_child(_root)
	visible = false


func attach(c: Car) -> void:
	car = c
	visible = true


func detach() -> void:
	car = null
	visible = false
	_note = ""


func set_note(t: String) -> void:
	_note = t


func _process(_d: float) -> void:
	if car and not is_instance_valid(car):
		detach()
	if visible:
		_root.queue_redraw()


func _draw_hud() -> void:
	if car == null:
		return
	var font := ThemeDB.fallback_font
	var ss := _root.get_viewport_rect().size
	var c := Vector2(ss.x - 150, ss.y - 150)
	var r := 105.0
	_root.draw_circle(c, r + 12, Color(0.07, 0.08, 0.1, 0.72))
	var top := float(car.model.top) * 0.621371
	var mph := car.speed_mph()
	var a0 := deg_to_rad(135.0)
	var a1 := deg_to_rad(405.0)
	_root.draw_arc(c, r, a0, a1, 48, Color(1, 1, 1, 0.25), 3.0)
	var limit := Vehicles.speed_limit_mph(car.global_position)
	if limit > 0:
		var al := lerpf(a0, a1, clampf(limit / top, 0, 1))
		_root.draw_arc(c, r, al, a1, 24, Color(0.85, 0.2, 0.15, 0.6), 5.0)
	for i in range(0, int(top) + 1, 20):
		var a := lerpf(a0, a1, i / top)
		var d := Vector2(cos(a), sin(a))
		_root.draw_line(c + d * (r - 10), c + d * r, Color(1, 1, 1, 0.7), 2.0)
		_root.draw_string(font, c + d * (r - 26) - Vector2(10, -5), str(i), HORIZONTAL_ALIGNMENT_CENTER, 22, 13, Color(1, 1, 1, 0.75))
	var an := lerpf(a0, a1, clampf(mph / top, 0, 1))
	_root.draw_line(c, c + Vector2(cos(an), sin(an)) * (r - 14), Color("#FF4FA3"), 4.0)
	_root.draw_circle(c, 7, Color("#FF4FA3"))
	var over := limit > 0 and mph > limit + 5
	_root.draw_string(font, c + Vector2(-50, 52), "%d" % roundi(mph), HORIZONTAL_ALIGNMENT_CENTER, 100, 34, Color("#FF6B5B") if over else Color.WHITE)
	_root.draw_string(font, c + Vector2(-50, 72), "MPH", HORIZONTAL_ALIGNMENT_CENTER, 100, 13, Color(1, 1, 1, 0.6))
	if limit > 0:
		var sp := Vector2(ss.x - 300, ss.y - 112)
		_root.draw_rect(Rect2(sp, Vector2(56, 70)), Color.WHITE)
		_root.draw_rect(Rect2(sp + Vector2(3, 3), Vector2(50, 64)), Color.BLACK, false, 2.0)
		_root.draw_string(font, sp + Vector2(0, 20), "SPEED", HORIZONTAL_ALIGNMENT_CENTER, 56, 11, Color.BLACK)
		_root.draw_string(font, sp + Vector2(0, 20), "\nLIMIT", HORIZONTAL_ALIGNMENT_CENTER, 56, 11, Color.BLACK)
		_root.draw_string(font, sp + Vector2(0, 60), str(limit), HORIZONTAL_ALIGNMENT_CENTER, 56, 26, Color.BLACK)
	# Fuel and condition bars.
	var elec := VehicleCatalog.is_electric(str(car.rec.model))
	_bar(Vector2(ss.x - 300, ss.y - 30), "CHARGE" if elec else "FUEL", car.fuel_fraction(), Color("#7E9C5B") if car.fuel_fraction() > 0.15 else Color("#FF3B2F"))
	_bar(Vector2(ss.x - 300, ss.y - 8), "ENGINE", float(car.rec.get("engine", 100.0)) / 100.0, Color("#E8B923"))
	var info := "%s%s" % [car.model.name, "  ·  STOLEN" if car.stolen else ""]
	_root.draw_string(font, Vector2(ss.x - 520, ss.y - 52), info, HORIZONTAL_ALIGNMENT_RIGHT, 200, 15, Color(1, 1, 1, 0.85))
	_root.draw_string(font, Vector2(ss.x - 520, ss.y - 34), "E exit  L lights  H horn  C view  Space handbrake", HORIZONTAL_ALIGNMENT_RIGHT, 200, 11, Color(1, 1, 1, 0.5))
	var zone := ""
	if Vehicles.sites:
		if Vehicles.sites.garage_zone_at(car.global_position) != "" and car.owned_by_player:
			zone = "Press E to store the car in this garage"
		elif Vehicles.sites.customs_zone_at(car.global_position) and car.owned_by_player:
			zone = "Press E to get out and open Ridgeline Customs"
	var note := _note if _note != "" else zone
	if note != "":
		var w := font.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		_root.draw_rect(Rect2(Vector2((ss.x - w) * 0.5 - 14, 120), Vector2(w + 28, 36)), Color(0.07, 0.08, 0.1, 0.75))
		_root.draw_string(font, Vector2((ss.x - w) * 0.5, 145), note, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color.WHITE)


func _bar(p: Vector2, t: String, v: float, col: Color) -> void:
	var font := ThemeDB.fallback_font
	_root.draw_string(font, p + Vector2(0, -2), t, HORIZONTAL_ALIGNMENT_LEFT, 60, 11, Color(1, 1, 1, 0.7))
	_root.draw_rect(Rect2(p + Vector2(62, -12), Vector2(120, 10)), Color(0, 0, 0, 0.6))
	_root.draw_rect(Rect2(p + Vector2(62, -12), Vector2(120 * clampf(v, 0, 1), 10)), col)
