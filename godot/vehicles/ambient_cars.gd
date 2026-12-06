extends Node
## Parked cars on the city's streets are MultiMesh props (world/street_props.gd). When the player
## walks within reach, the prop is hidden and swapped for a real Car in the same spot and colour:
## locked or not, it can be broken into, stolen and driven. Untouched cars swap back when the
## player leaves; moved ones stay until the player is far away.

const SWAP_IN := 30.0
const SWAP_OUT := 55.0
const KEEP_MOVED := 160.0
const MAX_ACTIVE := 12

var active: Array = []    # [{car, model, pos, yaw}]
var _t := 0.0


func _props() -> Node:
	var w := GameState.world
	return w.get("street_props") if w else null


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.5
	var p := GameState.get_player()
	var sp := _props()
	if p == null or sp == null or not sp.has_method("parked_cars_near"):
		return
	var pp := p.global_position
	# Swap back the ones the player has left.
	for e in active.duplicate():
		var c: Car = e.car
		if not is_instance_valid(c):
			active.erase(e)
			continue
		var d := Vector2(c.global_position.x - pp.x, c.global_position.z - pp.z).length()
		var moved := c.global_position.distance_to(e.pos) > 1.0
		if c.driver != null:
			continue
		if (not moved and d > SWAP_OUT) or (moved and d > KEEP_MOVED):
			if not moved:
				sp.set_prop_hidden(e.model, e.pos, false)
			c.queue_free()
			active.erase(e)
	if active.size() >= MAX_ACTIVE:
		return
	for pc in sp.parked_cars_near(pp, SWAP_IN):
		if pc.hidden or active.size() >= MAX_ACTIVE:
			continue
		var mid: String = VehicleCatalog.PROP_MODELS.get(pc.model, "")
		if mid == "":
			continue
		if not sp.set_prop_hidden(pc.model, pc.pos, true):
			continue
		var r := RandomNumberGenerator.new()
		r.seed = int(pc.pos.x * 1000.0) ^ int(pc.pos.z * 997.0)
		var tint: Color = pc.tint
		var rec := Vehicles.make_record(mid, {"color": "#" + Color(tint.r, tint.g, tint.b).to_html(false), "owned": false,
			"locked": r.randf() < 0.85, "fuel": r.randf_range(0.2, 0.9), "miles": r.randf_range(8000.0, 140000.0),
			"body": r.randf_range(70.0, 100.0), "dirt": r.randf_range(0.1, 0.5), "wheels": ["steel", "steel", "five_spoke", "split_ten"][r.randi() % 4]})
		rec["plate"] = "%s-%04d" % ["ABCDEFGHJKLMNPRSTUVWXYZ".substr(r.randi() % 20, 3), r.randi_range(1, 9999)]
		var c := Car.new()
		c.setup(rec)
		GameState.world.add_child(c)
		c.global_transform = Transform3D(Basis(Vector3.UP, float(pc.yaw)), pc.pos + Vector3.UP * 0.02)
		c.sleeping = true
		active.append({"car": c, "model": pc.model, "pos": pc.pos, "yaw": float(pc.yaw)})


## Vehicles takes over a car that was stolen (it now has a record and persists).
func release(c: Car) -> void:
	for e in active.duplicate():
		if e.car == c:
			active.erase(e)
