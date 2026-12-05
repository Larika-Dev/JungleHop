class_name SiteSpot
extends Interactable
## An interactable spot at a vehicle site (sales desk, pump, kiosk) whose menu comes from callables.

var actions: Callable
var handler: Callable


func get_actions(actor: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if actions.is_valid():
		for a in actions.call(actor):
			out.append(a)
	return out


func perform(action_id: String, actor: Node) -> void:
	if handler.is_valid():
		handler.call(action_id, actor)
	super.perform(action_id, actor)
