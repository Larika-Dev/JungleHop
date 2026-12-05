## Interactable on a mission actor: the mission's talk action first, then the NPC's own actions.
extends Interactable

var actor: Node3D
var fallback: Interactable


func get_actions(a: Node) -> Array[Dictionary]:
	var acts: Array[Dictionary] = []
	if actor and actor.talk_handler.is_valid():
		acts.append({"id": "mission_talk", "label": actor.talk_label, "minutes": 0})
	if fallback:
		for x in fallback.get_actions(a):
			if x.get("id", "") != "mission_talk":
				acts.append(x)
	return acts


func perform(action_id: String, a: Node) -> void:
	if action_id == "mission_talk" and actor and actor.talk_handler.is_valid():
		if a is Node3D:
			var d: Vector3 = a.global_position - actor.global_position
			actor.rotation.y = atan2(-d.x, -d.z)
		actor.talk_handler.call(actor)
		emit_performed(action_id, a)
		return
	if fallback:
		fallback.perform(action_id, a)
