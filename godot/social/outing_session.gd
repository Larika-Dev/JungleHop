class_name OutingSession
extends RefCounted
## One date or hangout, played out in rounds. Pure logic: no scene tree, no autoloads, so it is
## testable headless. OutingDirector feeds it a context and applies the result to Life.
##
## Each round the player picks one of 4+ options: bring up a topic, ask what they're into,
## do the thing the venue is for (order coffee, a round of drinks, watch the movie, take a walk),
## tell a joke, compliment / flirt (dates) or talk about something real (hangouts), or wrap it up.
## The NPC has real likes (their interests) and dislikes. Liked topics light them up; disliked ones
## sour the mood. What the player learns is kept on the relationship (known_topics), so the second
## date goes better than the first. A chemistry meter (0..100) decides how it ends.
##
## Context keys (all optional): npc_id, name, interests: Array, traits: {outgoing, kind, wild, ...},
## known: {topic: 1 | -1}, friendship, romance, attractiveness (player, 1..10), charm (0..10),
## money (player can spend), seed.

const TOPICS_PATH := "res://social/data/topics.json"
const ALL_TOPICS := ["music", "sports", "art", "gaming", "school", "partying", "reading", "cooking", "fitness", "film",
	"hiking", "fashion", "tech", "politics", "religion", "gardening", "basketball", "coffee"]
## Touchy topics: a small mood hit from anyone who doesn't love them.
const TOUCHY := ["politics", "religion"]
## What the venue is for: [option label, cost, minutes, rounds used, mood, liked topic that doubles it]
const VENUE_ACTS := {
	"cafe": ["Order coffees", 9.0, 20, 1, 6.0, "coffee"],
	"bakery": ["Split a pastry and coffee", 11.0, 20, 1, 6.0, "coffee"],
	"bar": ["Get a round of drinks", 16.0, 25, 1, 7.0, "partying"],
	"brewpub": ["Order a flight of beers", 18.0, 25, 1, 7.0, "partying"],
	"pizza": ["Share a pizza", 22.0, 35, 1, 7.0, "cooking"],
	"tacos": ["Order tacos for the table", 19.0, 30, 1, 7.0, "cooking"],
	"diner": ["Grab a booth and order", 24.0, 40, 1, 7.0, "cooking"],
	"breakfast": ["Order waffles", 20.0, 35, 1, 7.0, "cooking"],
	"deli": ["Get sandwiches", 17.0, 25, 1, 6.0, "cooking"],
	"takeout": ["Get takeout and eat on the steps", 15.0, 30, 1, 6.0, "cooking"],
	"cinema": ["Watch the movie", 24.0, 115, 2, 8.0, "film"],
	"park": ["Take a walk together", 0.0, 30, 1, 5.0, "hiking"],
}
const ROUND_MINUTES := 15

var npc_id := ""
var name := "them"
var kind := "hangout"            # hangout | date
var venue: Dictionary = {}       # {name, type, building_id, pos}
var interests: Array = []
var dislikes: Array = []
var traits: Dictionary = {}
var known: Dictionary = {}       # topic -> 1 liked / -1 disliked (learned)
var friendship := 0.0
var romance := 0.0
var attractiveness := 5.5
var charm := 0
var money := 1000.0

var chemistry := 50.0
var round_i := 0
var max_rounds := 5
var minutes := 0
var spent := 0.0
var finished := false
var ending := ""                 # set by finish()
var history: Array = []          # [{option, text, delta}]
var options: Array = []          # current [{id, label, kind, topic?}]
var used: Dictionary = {}        # topic/option -> times used
var learned: Dictionary = {}     # topics learned this outing
var venue_done := false
var rng := RandomNumberGenerator.new()

static var _topics: Dictionary = {}


static func topics() -> Dictionary:
	if _topics.is_empty() and FileAccess.file_exists(TOPICS_PATH):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(TOPICS_PATH))
		if d is Dictionary:
			_topics = d.get("topics", {})
	return _topics


## Two-ish topics an NPC can't stand, stable per NPC and never one of their interests.
static func dislikes_for(p_npc_id: String, p_interests: Array) -> Array:
	var r := RandomNumberGenerator.new()
	r.seed = hash("dislikes:" + p_npc_id)
	var pool: Array = []
	for t in ALL_TOPICS:
		if not (t in p_interests):
			pool.append(t)
			if t in TOUCHY or t == "partying" or t == "sports":
				pool.append(t)    # the usual suspects come up more often
	var out: Array = []
	var n := 1 + r.randi() % 2
	while out.size() < n and not pool.is_empty():
		var t: String = pool[r.randi() % pool.size()]
		pool = pool.filter(func(x): return x != t)
		out.append(t)
	return out


static func venue_type(v: Dictionary) -> String:
	var t := str(v.get("type", "park"))
	return t if VENUE_ACTS.has(t) else "park"


func setup(p_kind: String, p_venue: Dictionary, ctx: Dictionary) -> void:
	kind = p_kind
	venue = p_venue
	npc_id = str(ctx.get("npc_id", ""))
	name = str(ctx.get("name", "them"))
	interests = Array(ctx.get("interests", [])).filter(func(t): return t in ALL_TOPICS)
	dislikes = Array(ctx.get("dislikes", dislikes_for(npc_id, interests)))
	traits = ctx.get("traits", {})
	known = Dictionary(ctx.get("known", {})).duplicate()
	friendship = float(ctx.get("friendship", 0.0))
	romance = float(ctx.get("romance", 0.0))
	attractiveness = float(ctx.get("attractiveness", 5.5))
	charm = int(ctx.get("charm", 0))
	money = float(ctx.get("money", 1000.0))
	rng.seed = int(ctx.get("seed", hash(npc_id + str(Time.get_ticks_usec()))))
	max_rounds = 6 if kind == "date" else 5
	chemistry = 42.0 + friendship * 0.15
	if kind == "date":
		chemistry += romance * 0.12 + (attractiveness - 5.5) * 3.0
	var vt := venue_type(venue)
	if str(VENUE_ACTS[vt][5]) in interests:
		chemistry += 6.0      # they like the place you picked
	chemistry = clampf(chemistry, 10.0, 85.0)
	_build_options()


func trait_of(id: String) -> float:
	return float(traits.get(id, 0.5))


func is_over() -> bool:
	return finished or round_i >= max_rounds


## A short line describing how it's going, for the meter.
func mood_label() -> String:
	if chemistry >= 80.0:
		return "Sparks are flying" if kind == "date" else "Having a blast"
	if chemistry >= 62.0:
		return "Going really well"
	if chemistry >= 45.0:
		return "Pleasant"
	if chemistry >= 30.0:
		return "A little awkward"
	return "Painful"


# ------------------------------------------------------------------------- options
func _build_options() -> void:
	options = []
	if is_over():
		options = end_options()
		return
	# Topics: one you know they like (if any, not worn out), then fresh ones.
	var picks: Array = []
	var liked_known: Array = known.keys().filter(func(t): return int(known[t]) > 0 and int(used.get(t, 0)) < 2)
	if not liked_known.is_empty():
		picks.append(liked_known[rng.randi() % liked_known.size()])
	var fresh: Array = ALL_TOPICS.filter(func(t): return not (t in picks) and int(used.get(t, 0)) == 0 and int(known.get(t, 0)) >= 0)
	while picks.size() < 3 and not fresh.is_empty():
		var t: String = fresh[rng.randi() % fresh.size()]
		fresh.erase(t)
		picks.append(t)
	var tp := topics()
	for t in picks:
		var prompts: Array = tp.get(t, {}).get("prompts", ["So, %s?" % t])
		var lbl := str(prompts[int(used.get(t, 0)) % prompts.size()])
		var tag := ""
		if int(known.get(t, 0)) > 0:
			tag = "  (they love this)"
		options.append({"id": "topic:" + t, "label": lbl + tag, "kind": "topic", "topic": t})
	if int(used.get("ask", 0)) < 2 and _unknown_topics().size() > 0:
		options.append({"id": "ask", "label": "\"So what are you into these days?\"", "kind": "ask"})
	var vt := venue_type(venue)
	if not venue_done:
		var va: Array = VENUE_ACTS[vt]
		var cost := float(va[1])
		var lbl2 := str(va[0]) + ("" if cost <= 0.0 else " ($%d, your treat)" % int(cost))
		options.append({"id": "venue", "label": lbl2, "kind": "venue", "cost": cost, "disabled": cost > money})
	options.append({"id": "joke", "label": "Tell a joke", "kind": "joke"})
	if kind == "date":
		options.append({"id": "compliment", "label": "Compliment them", "kind": "compliment"})
		if round_i >= 2:
			options.append({"id": "flirt", "label": "Flirt", "kind": "flirt"})
	else:
		options.append({"id": "deep", "label": "Talk about something real", "kind": "deep"})
	if round_i >= 2:
		options.append({"id": "wrap", "label": "Wrap it up", "kind": "wrap"})


func _unknown_topics() -> Array:
	return (interests + dislikes).filter(func(t): return not known.has(t))


func end_options() -> Array:
	if kind == "date":
		return [
			{"id": "end:kiss", "label": "Lean in for a kiss", "kind": "end"},
			{"id": "end:hug", "label": "Hug goodbye", "kind": "end"},
			{"id": "end:again", "label": "\"Can I see you again?\"", "kind": "end"},
			{"id": "end:bye", "label": "\"Goodnight. This was nice.\"", "kind": "end"},
		]
	return [
		{"id": "end:hug", "label": "Hug goodbye", "kind": "end"},
		{"id": "end:again", "label": "\"We should do this again soon.\"", "kind": "end"},
		{"id": "end:walk", "label": "Walk them partway home", "kind": "end"},
		{"id": "end:bye", "label": "\"See you around.\"", "kind": "end"},
	]


# ------------------------------------------------------------------------- choosing
## Plays one option. Returns {text, delta, note, learned: {topic: 1|-1}, cost, minutes}.
func choose(option_id: String) -> Dictionary:
	var opt := {}
	for o in options:
		if o.id == option_id:
			opt = o
	if opt.is_empty() or finished:
		return {}
	if bool(opt.get("disabled", false)):
		return {"text": "", "delta": 0.0, "note": "You can't afford that."}
	var r: Dictionary
	match str(opt.kind):
		"topic": r = _topic(str(opt.topic))
		"ask": r = _ask()
		"venue": r = _venue()
		"joke": r = _joke()
		"compliment": r = _compliment()
		"flirt": r = _flirt()
		"deep": r = _deep()
		"wrap":
			round_i = max_rounds
			r = {"text": "Well... it's getting late.", "delta": 0.0, "minutes": 0}
		"end":
			return finish(str(opt.id).trim_prefix("end:"))
	var d := float(r.get("delta", 0.0))
	chemistry = clampf(chemistry + d, 0.0, 100.0)
	minutes += int(r.get("minutes", ROUND_MINUTES))
	spent += float(r.get("cost", 0.0))
	money -= float(r.get("cost", 0.0))
	if str(opt.kind) != "wrap":
		round_i += int(r.get("rounds", 1))
	history.append({"option": option_id, "text": r.get("text", ""), "delta": d})
	_build_options()
	return r


func _learn(t: String, v: int) -> Dictionary:
	if int(known.get(t, 0)) != v:
		known[t] = v
		learned[t] = v
		return {t: v}
	return {}


func _topic(t: String) -> Dictionary:
	var n := int(used.get(t, 0))
	used[t] = n + 1
	var tp: Dictionary = topics().get(t, {})
	var label := str(tp.get("label", t.capitalize()))
	var d := 0.0
	var pool: Array
	var note := ""
	var learn := {}
	if t in interests:
		d = [11.0, 5.0, 1.0][mini(n, 2)] + trait_of("outgoing") * 2.0
		pool = tp.get("love", [])
		note = "%s lights up. They love %s." % [name, label.to_lower()] if n == 0 else ("Still a good topic." if n == 1 else "You've covered this one.")
		learn = _learn(t, 1)
	elif t in dislikes:
		d = -9.0 - (1.0 - trait_of("kind")) * 3.0
		pool = tp.get("hate", [])
		note = "Wrong topic. %s isn't into %s." % [name, label.to_lower()]
		learn = _learn(t, -1)
	else:
		d = rng.randf_range(0.5, 3.0) + trait_of("outgoing") * 1.5 - float(n) * 2.0
		if t in TOUCHY:
			d -= 3.0
		pool = tp.get("meh", [])
		note = "They're polite about it." if d < 2.5 else "It's fine. Not their thing, though."
	var text: String = pool[rng.randi() % pool.size()] if not pool.is_empty() else "Huh."
	return {"text": text, "delta": d, "note": note, "learned": learn}


func _ask() -> Dictionary:
	used["ask"] = int(used.get("ask", 0)) + 1
	var unk := _unknown_topics()
	if unk.is_empty():
		return {"text": "You already know me pretty well, huh?", "delta": 2.0, "note": ""}
	# They talk about what they love first; dislikes slip out sometimes.
	var likes := unk.filter(func(t): return t in interests)
	var t: String = likes[rng.randi() % likes.size()] if not likes.is_empty() and rng.randf() < 0.75 else unk[rng.randi() % unk.size()]
	var label := str(topics().get(t, {}).get("label", t)).to_lower()
	if t in interests:
		return {"text": "Honestly? %s. I could talk about it forever." % label.capitalize(), "delta": 3.0,
			"note": "You learn they love %s." % label, "learned": _learn(t, 1)}
	return {"text": "Mostly I know what I'm NOT into. %s, for one. Ugh." % label.capitalize(), "delta": 2.0,
		"note": "You learn to steer clear of %s." % label, "learned": _learn(t, -1)}


func _venue() -> Dictionary:
	venue_done = true
	var vt := venue_type(venue)
	var va: Array = VENUE_ACTS[vt]
	var d := float(va[4])
	var liked := str(va[5]) in interests
	if liked:
		d += 5.0
	var lines := {
		"cafe": ["This is exactly what I needed.", "Okay, this place makes a good latte."],
		"bar": ["Cheers. To bad decisions. Kidding. Mostly.", "Okay, now it's a night out."],
		"cinema": ["That ending! Okay, we have to talk about it.", "I spilled half the popcorn. Worth it."],
		"park": ["It's actually really nice out here.", "I forget how pretty campus is when you slow down."],
	}
	var group := "cafe" if vt in ["cafe", "bakery"] else ("bar" if vt in ["bar", "brewpub"] else (vt if vt in ["cinema", "park"] else "food"))
	var pool: Array = lines.get(group, ["This is so good. Try this.", "Okay, good call on this place."])
	var note := "They're clearly enjoying it." if liked else "Nice."
	var learn := _learn(str(va[5]), 1) if liked else {}
	return {"text": pool[rng.randi() % pool.size()], "delta": d, "note": note, "cost": float(va[1]),
		"minutes": int(va[2]), "rounds": int(va[3]), "learned": learn}


func _joke() -> Dictionary:
	var n := int(used.get("joke", 0))
	used["joke"] = n + 1
	var p := 0.32 + charm * 0.05 + trait_of("outgoing") * 0.2 + trait_of("wild") * 0.1 - n * 0.12
	if rng.randf() < p:
		var ok := ["Ha! Okay, that was actually funny.", "Stop. I just snorted. In public.", "I'm stealing that one."]
		return {"text": ok[rng.randi() % ok.size()], "delta": 7.0 - n * 2.0, "note": "It lands."}
	var bad := ["...I don't get it.", "Was that a joke? Oh. Ha.", "Okay, no more jokes for you."]
	return {"text": bad[rng.randi() % bad.size()], "delta": -4.0, "note": "It falls flat."}


func _compliment() -> Dictionary:
	var n := int(used.get("compliment", 0))
	used["compliment"] = n + 1
	if n >= 2:
		return {"text": "You've said that already. You're laying it on a little thick.", "delta": -3.0, "note": "Too much."}
	if chemistry >= 40.0 or attractiveness >= 7.0:
		return {"text": ["That's really sweet of you to say.", "Stop, you're making me blush.", "Okay, that made my week."][rng.randi() % 3],
			"delta": 6.0 - n * 2.0, "note": "They smile."}
	return {"text": "Oh. Um, thanks.", "delta": -2.0, "note": "It comes off a bit forced."}


func _flirt() -> Dictionary:
	var n := int(used.get("flirt", 0))
	used["flirt"] = n + 1
	var p := (chemistry - 30.0) / 50.0 + (attractiveness - 5.5) * 0.06 + charm * 0.03 + romance / 200.0 - n * 0.1
	if rng.randf() < p:
		return {"text": ["Are you flirting with me? ...Keep going.", "Smooth. Very smooth.", "You're trouble, you know that?"][rng.randi() % 3],
			"delta": 8.0, "note": "There's definitely something here."}
	return {"text": ["Ha. Slow down there.", "Wow, okay. Let's maybe just talk."][rng.randi() % 2], "delta": -6.0, "note": "Too soon."}


func _deep() -> Dictionary:
	var n := int(used.get("deep", 0))
	used["deep"] = n + 1
	if n >= 1:
		return {"text": "Let's keep it light for a bit, okay?", "delta": -2.0, "note": "One heavy talk is enough for one night."}
	if friendship >= 30.0 or chemistry >= 60.0:
		return {"text": "I've never really told anyone this, but... thanks for listening. Really.", "delta": 10.0,
			"note": "You feel a lot closer."}
	return {"text": "That's... kind of a lot. We don't really know each other that well yet.", "delta": -5.0,
		"note": "Too much, too soon."}


# ------------------------------------------------------------------------- ending
## Ends the outing. Returns the outcome the director applies:
## {text, note, friendship, romance, kiss: bool, again: bool, dating: bool, chemistry, minutes, spent}
func finish(how: String) -> Dictionary:
	finished = true
	ending = how
	var c := chemistry
	var df := (c - 35.0) / 4.0
	var dr := 0.0
	var text := ""
	var note := ""
	var kiss := false
	var again := false
	if kind == "date":
		dr = (c - 40.0) / 3.5
	match how:
		"kiss":
			if c >= 65.0 and (romance >= 10.0 or c >= 78.0):
				kiss = true
				dr += 8.0
				text = "Mm. I was hoping you'd do that."
				note = "They lean in too. A real first-kiss moment." if romance < 40.0 else "They lean in too. Perfect end to the night."
			else:
				dr -= 8.0
				df -= 3.0
				text = "Whoa, I... I think I'll just say goodnight."
				note = "They turn away. Not tonight."
		"hug":
			df += 2.0 if c >= 45.0 else 0.0
			text = "Come here. This was fun." if c >= 45.0 else "Okay... bye."
			note = "A warm hug." if c >= 45.0 else "A stiff, quick hug."
		"again":
			if c >= 55.0:
				again = true
				df += 2.0
				dr += 2.0 if kind == "date" else 0.0
				text = "Yes. Text me. I mean it."
				note = "You have plans for another %s." % ("date" if kind == "date" else "hangout")
			else:
				df -= 1.0
				text = "Maybe. I'm pretty busy, so... we'll see."
				note = "That's a soft no."
		"walk":
			df += 3.0 if c >= 40.0 else 0.0
			text = "Thanks for walking me. Nobody does that anymore."
			note = "A nice end to the day."
		_:
			text = "Night! Get home safe." if c >= 40.0 else "Yep. Bye."
			note = "A simple goodbye."
	var dating := false
	if kind == "date" and not kiss and dr < 0.0:
		dr = maxf(dr, -10.0)
	if kind == "date" and c >= 60.0 and romance + dr >= 30.0:
		dating = true
	history.append({"option": "end:" + how, "text": text, "delta": 0.0})
	options = []
	return {"text": text, "note": note, "friendship": df, "romance": dr, "kiss": kiss, "again": again, "dating": dating,
		"chemistry": c, "minutes": minutes, "spent": spent, "learned": learned.duplicate(), "end": true}
