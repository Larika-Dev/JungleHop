class_name CarInteractable
extends Interactable
## What the player can do with a car on foot. Dealership/display cars hand the menu to their
## dealership through Car.action_provider / action_handler.


func _car() -> Car:
	return get_parent() as Car


func get_actions(actor: Node) -> Array[Dictionary]:
	var c := _car()
	var out: Array[Dictionary] = []
	if c == null:
		return out
	display_name = "%s%s" % [c.model.get("name", "Car"), ("  (%s)" % c.plate) if c.plate != "" else ""]
	if c.action_provider.is_valid():
		for a in c.action_provider.call(c, actor):
			out.append(a)
		return out
	var veh := get_node_or_null("/root/Vehicles")
	if veh:
		for a in veh.car_actions(c, actor):
			out.append(a)
	return out


func perform(action_id: String, actor: Node) -> void:
	var c := _car()
	if c == null:
		return
	if c.action_handler.is_valid():
		c.action_handler.call(c, action_id, actor)
	else:
		var veh := get_node_or_null("/root/Vehicles")
		if veh:
			veh.car_action(c, action_id, actor)
	super.perform(action_id, actor)
