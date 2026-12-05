## Procedural missions in the same data format as missions/data/*.json:
##  - random encounters on the street (purse snatcher, lost visitor, dropped wallet, stranded
##    student, street argument), started when the player is outdoors and free;
##  - NPC requests: people the player knows text a favor (fetch something, meet up, help move);
##  - courier gigs from the delivery board at takeout, pizza, taco and deli counters (timed, tips
##    for speed).
extends RefCounted

const Loc = preload("res://missions/locations.gd")

## Average real seconds between encounters while walking around outdoors (1 game minute = 1 s).
const ENCOUNTER_EVERY := 300.0
const ENCOUNTER_COOLDOWN := 150
const REQUEST_EVERY_MINUTES := 360

var missions: Node
var rng := RandomNumberGenerator.new()
var counter := 0
var last_encounter := -9999
var last_request := -9999
var enabled := true


func setup(m: Node) -> void:
	missions = m
	rng.randomize()


func tick_minute() -> void:
	if not enabled or GameState.get("in_game") != true or GameState.get_player() == null:
		return
	var now := int(GameClock.total_minutes)
	var law := missions.get_node_or_null("/root/Law")
	var wanted := law != null and int(law.wanted()) > 0
	if wanted or UI.is_panel_open():
		return
	# Encounters: only outdoors, 07:00-23:00, one at a time.
	if now - last_encounter > ENCOUNTER_COOLDOWN and _outdoors() and GameClock.hour >= 7 and GameClock.hour < 23 \
			and not _has_kind("encounter") and missions.runs.size() < missions.MAX_ACTIVE:
		if rng.randf() < 1.0 / ENCOUNTER_EVERY:
			start_encounter("")
	if now - last_request > REQUEST_EVERY_MINUTES and GameClock.hour >= 9 and GameClock.hour < 21:
		last_request = now
		if rng.randf() < 0.55:
			make_request("")


func _outdoors() -> bool:
	var life := missions.get_node_or_null("/root/Life")
	return life == null or str(life.place.get("room_id", "")) == ""


func _has_kind(k: String) -> bool:
	for id in missions.runs:
		if str(missions.runs[id].def.get("kind", "")) == k:
			return true
	return false


func _new_id(prefix: String) -> String:
	counter += 1
	return "%s_%d_%d" % [prefix, int(GameClock.day), counter]


# --------------------------------------------------------------------------------------------
# Random encounters
# --------------------------------------------------------------------------------------------

const ENCOUNTERS := ["purse_snatch", "lost_visitor", "dropped_wallet", "stranded_student", "street_argument"]


func start_encounter(kind: String) -> String:
	if kind == "":
		kind = ENCOUNTERS[rng.randi_range(0, ENCOUNTERS.size() - 1)]
	var d: Dictionary = call("_enc_" + kind)
	d["id"] = _new_id("enc_" + kind)
	d["kind"] = "encounter"
	d["procedural"] = true
	d["no_retry"] = true
	missions.register(d)
	last_encounter = int(GameClock.total_minutes)
	if missions.accept(str(d.id)):
		return str(d.id)
	missions.defs.erase(str(d.id))
	return ""


func _enc_purse_snatch() -> Dictionary:
	return {
		"title": "Stop, Thief!",
		"description": "Someone snatched a bag right in front of you.",
		"actors": {
			"victim": {"pick": {"min_age": 20}, "at": {"near_player": [9, 15]}},
			"thief": {"pick": {"custom": {"name": "Hooded Runner", "age": 24, "muscle": 6,
				"wardrobe": {"top": "hoodie", "bottom": "joggers", "shoes": "sneaker", "outer": ""},
				"wardrobe_tint": {"top": "#2B2B2E", "bottom": "#1E1E22"}}},
				"at": {"actor": "victim", "offset": [3, 2]}, "behavior": "flee"},
		},
		"stages": [
			{"id": "chase", "on_start": [{"say": ["victim", "Hey! Stop! He took my bag!"]}],
				"objectives": [{"type": "chase", "actor": "thief", "time_limit": 100, "speed": 1.04,
					"text": "Catch the thief!", "fail_text": "The thief got away."}]},
			{"id": "confront", "objectives": [{"type": "talk", "actor": "thief", "node": "caught", "text": "Get the bag back"}],
				"next": {"var": "kept", "cases": {"true": "end"}}},
			{"id": "return", "objectives": [{"type": "deliver", "item": "stolen_bag", "item_name": "Bag",
				"to": {"actor": "victim"}, "node": "thanks", "text": "Return the bag to {victim}"}]},
		],
		"dialogue": {
			"caught": {"speaker": "thief", "text": "Okay, okay! Let go of me!",
				"options": [
					{"text": "Give me the bag. Now.", "next": "drop", "check": {"skill": "fitness", "dc": 1},
						"next_success": "drop", "next_fail": "struggle"},
					{"text": "Hand it over and I won't call the cops.", "check": {"skill": "charm", "dc": 2},
						"next_success": "drop", "next_fail": "struggle"},
					{"text": "Split what's inside with me?", "next": "split"},
				]},
			"drop": {"speaker": "thief", "text": "Fine! Take it. Not worth it.", "effects": [{"give_item": "stolen_bag"},
				{"behavior": ["thief", "flee"]}], "options": [{"text": "Get out of here.", "end": true}]},
			"struggle": {"speaker": "thief", "text": "He shoves you and the bag drops in the scuffle. Then he bolts.",
				"effects": [{"give_item": "stolen_bag"}, {"behavior": ["thief", "flee"]}], "options": [{"text": "Grab the bag.", "end": true}]},
			"split": {"speaker": "thief", "text": "There's like forty bucks in here. Twenty's yours. Deal?",
				"options": [
					{"text": "Deal.", "pay": 20, "set": {"kept": true, "outcome": "kept"}, "effects": [{"behavior": ["thief", "flee"]}], "end": true},
					{"text": "Nope. Give it here.", "next": "drop"},
				]},
			"thanks": {"speaker": "victim", "text": ["You got it back! I can't believe it.", "Here, please take this. Seriously."],
				"options": [{"text": "Glad I could help.", "end": true}, {"text": "No reward needed.", "set": {"outcome": "refused"}, "end": true}]},
		},
		"rewards": {"money": 40, "reputation": 1, "rel": {"victim": 18}, "standing": {"kindness": 2, "trust": 2},
			"skills": {"athletics": 15}},
		"rewards_by": {"var": "outcome", "cases": {
			"refused": {"money": -40, "reputation": 1, "outcome": "You turned down the reward. People notice that."},
			"kept": {"money": -40, "reputation": -2, "rel": {"victim": -30}, "standing": {"notoriety": 3, "kindness": -3, "trust": -3},
				"skills": {}, "outcome": "You took a cut and let the thief walk. The victim saw everything."}}},
	}


func _enc_lost_visitor() -> Dictionary:
	var lms: Array = []
	var pp := Loc.player_pos()
	for l in Loc.labels().get("landmarks", []):
		var d := Vector2(float(l.x) - pp.x, float(l.z) - pp.z).length()
		if d > 60.0 and d < 420.0:
			lms.append(str(l.name))
	if lms.is_empty():
		lms = ["Student Union"]
	var dest: String = lms[rng.randi_range(0, lms.size() - 1)]
	return {
		"title": "Lost Visitor",
		"description": "A visitor can't find their way.",
		"actors": {"visitor": {"pick": {"min_age": 35}, "at": {"near_player": [7, 13]}, "idle_line": "Lead the way!"}},
		"vars": {"dest": dest},
		"stages": [
			{"id": "ask", "on_start": [{"say": ["visitor", "Excuse me! Could you help me? I'm a bit lost."]}],
				"objectives": [{"type": "talk", "actor": "visitor", "node": "ask", "text": "Talk to the lost visitor", "time_limit": 120,
					"fail_text": "The visitor found someone else to ask."}],
				"next": {"var": "how", "cases": {"walk": "walk", "point": "end", "no": "end"}, "default": "end"}},
			{"id": "walk", "objectives": [{"type": "follow", "actor": "visitor", "at": {"landmark": dest}, "radius": 8,
				"text": "Walk {visitor} to " + dest}],
				"on_complete": [{"say": ["visitor", "Here it is! Thank you so much, you're a lifesaver."]}, {"set": {"walked": true}}],
				"end": true},
		],
		"dialogue": {
			"ask": {"speaker": "visitor", "text": "I'm trying to get to %s. My phone died. Which way is it?" % dest,
				"options": [
					{"text": "I'll walk you there.", "set": {"how": "walk"}, "end": true},
					{"text": "Head that way, you can't miss it.", "set": {"how": "point"}, "end": true},
					{"text": "Sorry, I'm in a hurry.", "set": {"how": "no"}, "end": true},
				]},
		},
		"rewards": {"reputation": 0, "skills": {"charm": 6}},
		"rewards_by": {"var": "how", "cases": {
			"walk": {"money": 20, "reputation": 1, "rel": {"visitor": 20}, "standing": {"kindness": 3}, "outcome": "They insisted on tipping you."},
			"point": {"rel": {"visitor": 6}, "standing": {"kindness": 1}},
			"no": {"rel": {"visitor": -4}}}},
	}


func _enc_dropped_wallet() -> Dictionary:
	return {
		"title": "Finders Keepers?",
		"description": "Someone dropped their wallet.",
		"actors": {"owner": {"pick": {"min_age": 22}, "at": {"near_player": [22, 35]}, "behavior": "wander", "spawn_stage": "find"}},
		"stages": [
			{"id": "see", "on_start": [{"notify": "Someone just dropped a wallet on the sidewalk."}],
				"objectives": [{"type": "pickup", "item": "wallet", "item_name": "Wallet", "shape": "wallet", "color": "#4A2F23",
					"at": {"near_player": [5, 9]}, "text": "Pick up the wallet"}]},
			{"id": "find", "on_start": [{"notify": "The ID says it belongs to {owner}. They can't be far."}],
				"objectives": [{"type": "talk", "actor": "owner", "node": "choice", "text": "Return it to {owner}... or don't"}]},
		],
		"dialogue": {
			"choice": {"speaker": "owner", "text": "Hm? Can I help you?",
				"options": [
					{"text": "You dropped your wallet.", "next": "returned"},
					{"text": "(Walk away and keep it.)", "set": {"kept": true}, "effects": [{"take_item": "wallet"}], "end": true},
				]},
			"returned": {"speaker": "owner", "text": ["Oh my god, I didn't even notice. Everything's still here!",
				"People like you are rare. Let me at least buy your next coffee."],
				"effects": [{"take_item": "wallet"}], "options": [{"text": "No problem.", "end": true}]},
		},
		"rewards": {},
		"rewards_by": {"var": "kept", "cases": {
			"true": {"money": 65, "standing": {"notoriety": 2, "trust": -2}, "outcome": "You pocketed the cash. Nobody saw. Probably."},
			"": {"money": 15, "reputation": 1, "rel": {"owner": 22}, "standing": {"trust": 3, "kindness": 2}}}},
	}


func _enc_stranded_student() -> Dictionary:
	return {
		"title": "Short on Fare",
		"description": "A student is stuck without bus fare.",
		"actors": {"student": {"pick": {"role": "student", "max_age": 23}, "at": {"near_player": [6, 12]}}},
		"stages": [
			{"id": "ask", "on_start": [{"say": ["student", "Sorry to bother you... do you have a few bucks for the bus?"]}],
				"objectives": [{"type": "talk", "actor": "student", "node": "ask", "time_limit": 120, "text": "Talk to the student",
					"fail_text": "The student caught a ride with someone else."}]},
		],
		"dialogue": {
			"ask": {"speaker": "student", "text": "My card got declined and the last bus to campus leaves soon.",
				"options": [
					{"text": "Here's $5.", "cost": 5, "set": {"gave": "5"}, "next": "thanks"},
					{"text": "Take $20, get something to eat too.", "cost": 20, "set": {"gave": "20"}, "next": "thanks"},
					{"text": "Sorry, can't help.", "set": {"gave": "0"}, "end": true},
				]},
			"thanks": {"speaker": "student", "text": "Thank you! Seriously. Give me your number, I'll pay you back.",
				"options": [{"text": "Sure.", "end": true}]},
		},
		"rewards_by": {"var": "gave", "cases": {
			"5": {"reputation": 1, "rel": {"student": 15}, "standing": {"kindness": 2}},
			"20": {"reputation": 1, "rel": {"student": 28}, "standing": {"kindness": 4}, "flags": {"owed_by_student": true}},
			"0": {"rel": {"student": -3}}}},
	}


func _enc_street_argument() -> Dictionary:
	return {
		"title": "Cooler Heads",
		"description": "Two people are about to come to blows.",
		"actors": {
			"a": {"pick": {"sex": "male", "min_age": 20, "max_age": 45}, "at": {"near_player": [12, 18]}},
			"b": {"pick": {"min_age": 20, "max_age": 45}, "at": {"actor": "a", "offset": [1.4, 0.6]}},
		},
		"stages": [
			{"id": "argue", "on_start": [{"say": ["a", "Say that again! I dare you!"]}],
				"objectives": [{"type": "talk", "actor": "a", "node": "start", "time_limit": 90, "text": "Calm them down",
					"fail_text": "The argument turned into a fight. Police are on the way.",
					"on_fail": [{"notify": "Sirens in the distance..."}]}]},
		],
		"dialogue": {
			"start": {"speaker": "a", "text": "Stay out of this! He backed into my car and drove off last week, I know it was him!",
				"options": [
					{"text": "Hey. Nobody wants to go to jail over a dent.", "check": {"skill": "charm", "dc": 2}, "next_success": "calm", "next_fail": "worse"},
					{"text": "(To {b}) Did you do it? Just be straight with him.", "next": "b_talks"},
					{"text": "Fight! Fight! Fight!", "set": {"egged": true}, "next": "worse"},
				]},
			"b_talks": {"speaker": "b", "text": "...Fine. Yeah, it was me. I panicked. I'll pay for it, okay?",
				"options": [{"text": "There. Swap numbers and sort it out.", "next": "calm"}]},
			"calm": {"speaker": "a", "text": "...Yeah. Okay. Sorry. Thanks for stepping in.", "set": {"calm": true},
				"options": [{"text": "Take care.", "end": true}]},
			"worse": {"speaker": "a", "text": "That's it!", "options": [{"text": "(Step back)", "fail": "It came to blows. Somebody called the police.",
				"effects": [{"call": "street_fight"}]}]},
		},
		"rewards": {"reputation": 1, "rel": {"a": 10, "b": 10}, "skills": {"charm": 12}, "standing": {"confidence": 2, "kindness": 1}},
	}


## Hook: a street fight breaks out (police show up, no charges against the player).
func hook_street_fight(_r: RefCounted) -> void:
	var law := missions.get_node_or_null("/root/Law")
	if law and law.has_method("report_disturbance"):
		law.report_disturbance(Loc.player_pos(), "fight")


# --------------------------------------------------------------------------------------------
# NPC requests (favors from people the player knows)
# --------------------------------------------------------------------------------------------

func _known_npcs(min_friend: float) -> Array:
	var life := missions.get_node_or_null("/root/Life")
	if life == null or life.get("relationships") == null:
		return []
	var out: Array = []
	for nid in life.relationships.records:
		var r: Dictionary = life.relationships.records[nid]
		if bool(r.get("met", false)) and float(r.get("friendship", 0.0)) >= min_friend and str(nid).begins_with("npc_"):
			out.append(str(nid))
	return out


const FETCH := [
	["cafe", "buy_coffee", "coffee", "a coffee"], ["bakery", "buy_pastry", "pastry", "something sweet from the bakery"],
	["pizza", "buy_pizza_slice", "pizza", "a slice of pizza"], ["florist", "buy_flowers", "flowers", "some flowers"],
	["bookstore", "buy_book", "book", "a book, anything good"], ["tacos", "buy_tacos", "tacos", "tacos"],
	["deli", "buy_sandwich", "sandwich", "a sandwich"],
]


func make_request(npc_id: String) -> String:
	if npc_id == "":
		var known := _known_npcs(8.0)
		if known.is_empty():
			return ""
		npc_id = known[rng.randi_range(0, known.size() - 1)]
	for id in missions.runs:
		for k in missions.runs[id].actors:
			if str(missions.runs[id].actors[k].npc_id) == npc_id:
				return ""
	var rec: Dictionary = missions.record_for(npc_id)
	var name := str(rec.get("display_name", "A friend"))
	var first := name.get_slice(" ", 0)
	var kind := rng.randi_range(0, 2)
	var d := {}
	var text := ""
	if kind == 0:
		var f: Array = FETCH[rng.randi_range(0, FETCH.size() - 1)]
		text = "Hey, any chance you could grab me %s? I'm stuck at home. I'll pay you back + a bit." % f[3]
		d = {"title": "%s's Errand" % first, "description": text,
			"actors": {"friend": {"pick": {"npc_id": npc_id}, "at": {"home": false, "near_player": [60, 220]}}},
			"stages": [
				{"id": "buy", "objectives": [{"type": "action", "ids": [f[1]], "text": "Buy %s (any %s)" % [f[3], f[0]]}],
					"on_complete": [{"give_item": f[2]}]},
				{"id": "bring", "objectives": [{"type": "deliver", "item": f[2], "item_name": f[2].capitalize(), "to": {"actor": "friend"},
					"node": "thanks", "text": "Bring it to %s" % first}]},
			],
			"dialogue": {"thanks": {"speaker": "friend", "text": ["You're the best. Here, keep the change.", "We should hang out properly soon."],
				"options": [{"text": "Anytime.", "end": true}, {"text": "You owe me one.", "end": true, "effects": [{"call": "owes_favor"}]}]}},
			"rewards": {"money": 25, "rel": {"friend": 12}, "standing": {"reliability": 2}}}
	elif kind == 1:
		var lms: Array = Loc.labels().get("landmarks", [])
		var l: Dictionary = lms[rng.randi_range(0, lms.size() - 1)]
		var hr := clampi(GameClock.hour + 2, 10, 22)
		text = "Want to meet up at %s around %d:00? Need to talk to someone." % [l.name, hr]
		d = {"title": "Meet %s" % first, "description": text,
			"actors": {"friend": {"pick": {"npc_id": npc_id}, "at": {"landmark": str(l.name), "offset": [2, 2]}}},
			"stages": [
				{"id": "meet", "objectives": [{"type": "talk", "actor": "friend", "node": "talk", "text": "Meet %s at %s (%d:00-%d:00)" % [first, l.name, hr, hr + 2]}]},
			],
			"fail_if": ["after_hour:%d" % (hr + 2)],
			"dialogue": {"talk": {"speaker": "friend", "text": ["Thanks for coming. It's been a rough week.", "Work's a mess and I think I'm getting priced out of my place."],
				"options": [
					{"text": "That sounds hard. I'm here.", "rel": 6, "next": "better"},
					{"text": "Have you thought about getting a roommate?", "next": "better"},
					{"text": "Could be worse.", "rel": -4, "next": "meh"},
				]},
				"better": {"speaker": "friend", "text": "Yeah. Talking helps. Thanks.", "options": [{"text": "Anytime.", "end": true}]},
				"meh": {"speaker": "friend", "text": "...Right. Anyway.", "options": [{"text": "See you.", "end": true}]}},
			"rewards": {"rel": {"friend": 15}, "needs": {"social": 20}, "standing": {"kindness": 2}}}
	else:
		text = "Big ask: I'm moving a few boxes to my new place this afternoon. Help? Pizza's on me."
		d = {"title": "%s Is Moving" % first, "description": text,
			"actors": {"friend": {"pick": {"npc_id": npc_id}, "at": {"typology": "house", "near": "player", "min": 80, "max": 260}}},
			"stages": [
				{"id": "boxes", "objectives": [{"type": "pickup", "item": "moving_box", "item_name": "Moving box", "count": 3, "shape": "box",
					"at": {"typology": "house", "near": "player", "min": 40, "max": 160}, "text": "Collect the moving boxes"}]},
				{"id": "drop", "objectives": [{"type": "deliver", "item": "moving_box", "item_name": "Boxes", "to": {"actor": "friend"}, "node": "thanks",
					"text": "Bring the boxes to %s" % first}]},
			],
			"dialogue": {"thanks": {"speaker": "friend", "text": "That's everything! You saved my back. Pizza's here in ten.",
				"options": [{"text": "Deal.", "end": true}]}},
			"rewards": {"money": 0, "rel": {"friend": 20}, "needs": {"hunger": 30, "energy": -10}, "skills": {"fitness": 10}, "standing": {"reliability": 3}}}
	d["id"] = _new_id("req")
	d["kind"] = "request"
	d["procedural"] = true
	d["requester"] = npc_id
	missions.register(d)
	missions.npc_request.emit(npc_id, str(d.id), text)
	UI.notify("%s texted you: \"%s\"  (J to accept)" % [name, text], 7.0)
	var phone := missions.get_node_or_null("/root/Phone")
	if phone and phone.has_method("send_message"):
		phone.send_message(npc_id, text)
	return str(d.id)


## Story hooks into police investigations (crime/investigations.gd through Law).
func hook_story_deal_case(r: RefCounted) -> void:
	if str(r.vars.get("choice", "")) != "deal":
		return
	var law := missions.get_node_or_null("/root/Law")
	if law and law.has_method("open_case"):
		law.open_case("bribery", {"title": "Missing suspect: Desmond Hale", "detective": "Detective Ana Ruiz",
			"suspicion": 0.35, "evidence": ["Seen tailing the suspect the night he vanished"], "position": Loc.player_pos()})


func hook_story_loose_ends_case(r: RefCounted) -> void:
	var law := missions.get_node_or_null("/root/Law")
	if law == null or not law.has_method("open_case"):
		return
	if str(r.vars.get("ending", "")) == "caught":
		law.open_case("bribery", {"title": "Obstruction: the Hale case", "detective": "Detective Ana Ruiz",
			"suspicion": 0.7, "evidence": ["Lied in a police interview"], "position": Loc.player_pos()})
	elif law.has_method("close_cases_about"):
		law.close_cases_about("Missing suspect: Desmond Hale")


func hook_owes_favor(r: RefCounted) -> void:
	var life := missions.get_node_or_null("/root/Life")
	var nid := str(r.actors.get("friend", {}).get("npc_id", ""))
	if life and nid != "" and life.get("relationships"):
		life.relationships.add_flag(nid, "owes_favor")


# --------------------------------------------------------------------------------------------
# Courier gigs
# --------------------------------------------------------------------------------------------

const COURIER_PLACES := ["takeout", "pizza", "tacos", "deli"]


## Make a timed delivery from the restaurant the player is at (or the nearest one) to a house.
func make_courier_gig(from_building := "") -> String:
	if _has_kind("delivery"):
		UI.notify("Finish your current delivery first.")
		return ""
	var from := {"business": COURIER_PLACES, "near": "player"} if from_building == "" else {"building": from_building}
	var from_r := Loc.resolve(from, rng)
	if from_r.pos == Vector3.ZERO:
		return ""
	var food: String = {"takeout": "lo mein", "pizza": "pizza", "tacos": "taco platter", "deli": "sandwich order"}.get(Loc.business_type(from_r.building), "food order")
	var to_r := Loc.resolve({"typology": "house", "near": "player", "min": 120, "max": 480}, rng)
	if to_r.pos == Vector3.ZERO:
		return ""
	var dist := Vector2(from_r.pos.x - to_r.pos.x, from_r.pos.z - to_r.pos.z).length()
	var limit := int(dist / 3.0 + 45.0)
	var pay := snappedf(8.0 + dist * 0.03, 0.5)
	var d := {
		"id": _new_id("gig"), "kind": "delivery", "procedural": true, "no_retry": true,
		"title": "Deliver: %s" % food.capitalize(),
		"description": "%s for a customer at %s. Hot food tips best." % [food.capitalize(), to_r.label],
		"vars": {"limit": limit, "pay": pay},
		"actors": {"customer": {"pick": {"min_age": 18}, "at": {"building": to_r.building, "offset": [0, -1]}, "talk_label": "Hand over the order"}},
		"stages": [
			{"id": "pickup", "objectives": [{"type": "pickup", "item": "order", "item_name": "Order", "shape": "bag", "color": "#C9A46B",
				"at_list": [{"building": from_r.building, "offset": [0.8, -0.5]}], "text": "Pick up the order at %s" % from_r.label}]},
			{"id": "deliver", "on_start": [{"call": "start_gig_clock"}],
				"objectives": [{"type": "deliver", "item": "order", "item_name": "Order", "to": {"actor": "customer"}, "node": "handoff",
					"time_limit": limit, "text": "Deliver to %s" % to_r.label, "fail_text": "Too slow. The customer canceled the order."}],
				"on_complete": [{"call": "tip_for_speed"}]},
		],
		"dialogue": {"handoff": {"speaker": "customer", "text": "Finally, I'm starving. Thanks!", "options": [{"text": "Enjoy!", "end": true}]}},
		"rewards": {"money": pay, "skills": {"athletics": 6}, "standing": {"reliability": 1}},
		"repeatable": true,
	}
	missions.register(d)
	missions.accept(str(d.id))
	return str(d.id)


func hook_start_gig_clock(r: RefCounted) -> void:
	r.vars["_gig_start"] = Time.get_ticks_msec()


func hook_tip_for_speed(r: RefCounted) -> void:
	var used := (Time.get_ticks_msec() - int(r.vars.get("_gig_start", Time.get_ticks_msec()))) / 1000.0
	var limit := float(r.vars.get("limit", 120))
	var left := clampf(1.0 - used / maxf(limit, 1.0), 0.0, 1.0)
	var tip := snappedf(float(r.vars.get("pay", 10)) * left * 0.8, 0.5)
	r.vars["_time_bonus"] = tip
	if tip > 0.0:
		UI.notify("Tip: $%.2f for a fast delivery" % tip)


func to_save() -> Dictionary:
	return {"counter": counter, "last_encounter": last_encounter, "last_request": last_request}


func from_save(d: Dictionary) -> void:
	counter = int(d.get("counter", 0))
	last_encounter = int(d.get("last_encounter", -9999))
	last_request = int(d.get("last_request", -9999))
