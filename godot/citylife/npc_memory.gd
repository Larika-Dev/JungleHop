## What NPCs remember about the player: significant moments (met you, you helped,
## insulted, flirted, hit their car, committed a crime in front of them...), each
## with a weight that fades with time unless it was big. Opinion is the sum.
## Saved with the game.
##
##   memory.remember(i, "helped", +3, day, "carried my groceries")
##   memory.opinion(i)  -> -10..10
##   memory.last(i)     -> most recent entry or {}
class_name NpcMemory
extends RefCounted

const MAX_PER_NPC := 12
## Default weight and how many game days before it fades to half.
const KINDS := {
	"met": [1.0, 60.0], "chat": [0.3, 7.0], "helped": [3.0, 30.0], "gift": [2.0, 20.0],
	"compliment": [1.0, 10.0], "insult": [-2.5, 14.0], "flirt": [0.5, 10.0], "rejected": [-1.0, 10.0],
	"date": [2.0, 30.0], "bumped": [-0.5, 1.0], "hit_car": [-3.0, 20.0], "witnessed_crime": [-4.0, 30.0],
	"victim": [-8.0, 120.0], "threatened": [-5.0, 45.0], "paid_debt": [2.0, 20.0], "worked_with": [0.5, 14.0],
	"served": [0.5, 5.0], "party": [1.0, 10.0], "promise_kept": [2.0, 30.0], "promise_broken": [-3.0, 30.0],
	"saw_arrest": [-1.5, 20.0],
}

var _mem := {}   # npc_id -> Array of {kind, w, day, note, at}


func remember(npc_id: String, kind: String, weight = null, day: float = 0.0, note := "", at := "") -> void:
	var w := float(weight) if weight != null else float(KINDS.get(kind, [0.0, 10.0])[0])
	var list: Array = _mem.get_or_add(npc_id, [])
	# Repeated small things merge instead of filling the list.
	if not list.is_empty():
		var last: Dictionary = list[list.size() - 1]
		if last.kind == kind and day - float(last.day) < 0.05 and absf(w) < 1.5:
			last.w = clampf(float(last.w) + w * 0.5, -10.0, 10.0)
			return
	list.append({"kind": kind, "w": w, "day": snappedf(day, 0.01), "note": note, "at": at})
	if list.size() > MAX_PER_NPC:
		# Forget the smallest old memory, never the biggest ones.
		var worst := 0
		for k in list.size() - 1:
			if absf(float(list[k].w)) < absf(float(list[worst].w)):
				worst = k
		list.remove_at(worst)


func entries(npc_id: String) -> Array:
	return _mem.get(npc_id, [])


func has_met(npc_id: String) -> bool:
	return _mem.has(npc_id) and entries(npc_id).any(func(e): return e.kind in ["met", "chat", "date", "worked_with"])


func knows(npc_id: String, kind: String) -> bool:
	return entries(npc_id).any(func(e): return e.kind == kind)


func last(npc_id: String) -> Dictionary:
	var l := entries(npc_id)
	return l[l.size() - 1] if not l.is_empty() else {}


## Weighted, time-faded opinion of the player, -10..10. now = game days.
func opinion(npc_id: String, now: float) -> float:
	var s := 0.0
	for e in entries(npc_id):
		var half: float = float(KINDS.get(e.kind, [0.0, 10.0])[1])
		var age := maxf(0.0, now - float(e.day))
		s += float(e.w) * pow(0.5, age / half)
	return clampf(s, -10.0, 10.0)


## How the NPC feels in a word, for prompts and greetings.
func mood_word(npc_id: String, now: float) -> String:
	var o := opinion(npc_id, now)
	if o <= -5.0: return "hostile"
	if o <= -1.5: return "wary"
	if o < 1.0: return "neutral" if has_met(npc_id) else "stranger"
	if o < 4.0: return "friendly"
	return "warm"


func npc_ids() -> Array:
	return _mem.keys()


func save_data() -> Dictionary:
	return {"mem": _mem}


func load_data(d: Dictionary) -> void:
	_mem = d.get("mem", {}).duplicate(true)
