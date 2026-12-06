## Interior lighting that follows the clock and business hours: offices,
## hospitals and libraries get cool light, shops, homes and bars warm; lights
## are dim by day and full at night; a closed business is dark except for a
## few security lights; open storefronts near the player glow at night through
## their windows. Works on the room lights InteriorStreamer builds.
class_name InteriorLights
extends Node

const COOL_KINDS := ["office_lab", "downtown_commercial", "hospital", "library", "historic_academic", "modern_academic", "bank", "dental", "gym", "tutoring"]
const WARM := Color("#FFD9A0")
const COOL := Color("#F2F6FF")

var interiors: Node
var _t := 0.0


func _ready() -> void:
	var world := get_parent().get_parent()
	interiors = world.get_node_or_null("Interiors") if world else null


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0 or interiors == null or not ("loaded" in interiors):
		return
	_t = 0.5
	var cl := get_node_or_null("/root/CityLife")
	var cd := get_node_or_null("/root/CityData")
	if cl == null or cd == null:
		return
	var h: float = fmod(cl.now_hours(), 24.0)
	var night := clampf(smoothstep(17.5, 20.0, h) + (1.0 - smoothstep(5.5, 7.5, h)), 0.0, 1.0)
	var cloud: float = float(cl.weather_now().cloud)
	var dim := lerpf(0.55 + 0.25 * cloud, 1.0, night)
	var player_room: Dictionary = {}
	var gs := get_node_or_null("/root/GameState")
	var p: Node3D = gs.get_player() if gs else null
	if p:
		player_room = cd.room_at(p.global_position)
	for id in interiors.loaded:
		var root: Node3D = interiors.loaded[id]
		if root == null or not is_instance_valid(root):
			continue
		var b: Dictionary = cd.building(id)
		var bus = b.get("business")
		var kind: String = str(bus.get("type")) if bus is Dictionary else str(b.get("typology", ""))
		var has_hours: bool = cl.has_hours(id)
		var open: bool = (not has_hours) or cl.is_open(id)
		var col := COOL if kind in COOL_KINDS else WARM
		var inside: bool = not player_room.is_empty() and str(player_room.get("buildingId", "")) == id
		var lit := 0
		for room_node in root.get_children():
			if not room_node.has_meta("room"):
				continue
			var l := room_node.get_node_or_null("Light") as OmniLight3D
			if l == null:
				continue
			l.light_color = col
			if inside:
				# InteriorStreamer turns on the player's floor; set how bright.
				if l.visible:
					l.light_energy = dim * (1.0 if open else 0.18)
			elif open and night > 0.3 and int(room_node.get_meta("room").get("floor", 0)) == 0 and lit < 2:
				# Storefront glow through the windows at night.
				l.visible = true
				l.light_energy = 0.8
				lit += 1
			elif not inside:
				l.visible = false
