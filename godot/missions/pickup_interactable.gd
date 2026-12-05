## E on a world pickup.
extends Interactable

var pickup: Node


func perform(action_id: String, actor: Node) -> void:
	if pickup and is_instance_valid(pickup):
		pickup.take()
	super.perform(action_id, actor)
