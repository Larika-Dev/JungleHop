extends SceneTree
## Headless checks for dates and hangouts (OutingSession logic + OutingDirector applied to Life).
##   godot --headless --path godot -s res://social/tests/run_tests.gd

var failures := 0
var checks := 0


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAIL: ", msg)


func _initialize() -> void:
	await process_frame
	_data()
	_dislikes()
	_liked_and_disliked()
	_ask_and_venue()
	_full_date()
	_second_date_knows_more()
	_hangout()
	await _director_with_life()
	_dialogue_option()
	print("social: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _ctx(extra: Dictionary = {}) -> Dictionary:
	var c := {"npc_id": "npc_0007", "name": "Maya", "interests": ["music", "coffee", "hiking"],
		"dislikes": ["politics"], "traits": {"outgoing": 0.6, "kind": 0.5, "wild": 0.3},
		"friendship": 20.0, "romance": 10.0, "attractiveness": 6.0, "charm": 2, "money": 500.0, "seed": 42}
	c.merge(extra, true)
	return c


func _data() -> void:
	var t := OutingSession.topics()
	check(t.size() == OutingSession.ALL_TOPICS.size(), "a topic entry for every interest (%d)" % t.size())
	for k in OutingSession.ALL_TOPICS:
		var e: Dictionary = t.get(k, {})
		for f in ["prompts", "love", "meh", "hate"]:
			check(e.get(f, []).size() >= 2, "%s has 2+ %s lines" % [k, f])
	# Every NPC interest from the population generator has a topic.
	for k in NpcPopulation.INTERESTS:
		check(k in OutingSession.ALL_TOPICS, "population interest %s is a topic" % k)


func _dislikes() -> void:
	var a := OutingSession.dislikes_for("npc_0001", ["music", "film"])
	check(a == OutingSession.dislikes_for("npc_0001", ["music", "film"]), "dislikes are stable per NPC")
	check(a.size() >= 1 and a.size() <= 2, "1-2 dislikes")
	for t in a:
		check(not (t in ["music", "film"]), "a dislike is never an interest")


func _session(kind: String, venue_type: String, extra: Dictionary = {}) -> OutingSession:
	var s := OutingSession.new()
	s.setup(kind, {"name": "Pamlico Coffee House", "type": venue_type}, _ctx(extra))
	return s


func _has(s: OutingSession, id: String) -> bool:
	return s.options.any(func(o): return o.id == id)


func _liked_and_disliked() -> void:
	var s := _session("date", "cafe")
	check(s.options.size() >= 4, "at least 4 options a round (%d)" % s.options.size())
	check(s.chemistry > 45.0, "liked venue (coffee) and looks start the date warm (%.1f)" % s.chemistry)
	# Force a liked topic into the options, as the player would see it.
	s.options.append({"id": "topic:music", "label": "music", "kind": "topic", "topic": "music"})
	var c0 := s.chemistry
	var r := s.choose("topic:music")
	check(s.chemistry > c0 + 8.0, "a topic they love lifts chemistry (%+.1f)" % (s.chemistry - c0))
	check(r.learned.get("music", 0) == 1 and s.known.get("music", 0) == 1, "you learn they love music")
	check(str(r.text) in OutingSession.topics().music.love, "they answer with a 'love' line")
	s.options.append({"id": "topic:politics", "label": "p", "kind": "topic", "topic": "politics"})
	c0 = s.chemistry
	r = s.choose("topic:politics")
	check(s.chemistry < c0 - 5.0, "a topic they can't stand hurts (%+.1f)" % (s.chemistry - c0))
	check(s.known.get("politics", 0) == -1, "you learn they can't stand politics")
	# Repeating a loved topic gives less each time.
	s.options.append({"id": "topic:music", "label": "music", "kind": "topic", "topic": "music"})
	c0 = s.chemistry
	s.choose("topic:music")
	check(s.chemistry - c0 < 8.0, "repeating a topic gives less")
	check(s.round_i == 3, "three rounds played (%d)" % s.round_i)
	check(_has(s, "flirt") and _has(s, "wrap"), "flirt and wrap-up show up from round 3")


func _ask_and_venue() -> void:
	var s := _session("hangout", "cafe")
	check(_has(s, "ask"), "can ask what they're into")
	check(_has(s, "venue"), "the venue action is offered")
	check(_has(s, "deep") and not _has(s, "flirt"), "hangouts offer a real talk, not flirting")
	var r := s.choose("ask")
	check(not r.learned.is_empty(), "asking teaches you something")
	var spent := s.spent
	r = s.choose("venue")
	check(is_equal_approx(s.spent - spent, 9.0), "coffee costs $9 (spent %.0f)" % s.spent)
	check(not _has(s, "venue"), "the venue action is once per outing")
	check(r.learned.get("coffee", 0) == 1, "they visibly enjoy the coffee they love")
	var poor := _session("hangout", "cinema", {"money": 5.0})
	var v: Dictionary = poor.options.filter(func(o): return o.id == "venue")[0]
	check(bool(v.get("disabled", false)), "a movie you can't afford is greyed out")
	var mv := _session("hangout", "cinema")
	mv.choose("venue")
	check(mv.round_i == 2 and mv.minutes >= 115, "a movie takes two rounds and ~2 hours")


func _full_date() -> void:
	var s := _session("date", "bar", {"romance": 25.0, "friendship": 40.0})
	var guard := 0
	while not s.is_over() and guard < 20:
		guard += 1
		# Play well: known likes first, then ask, then venue.
		var pick := ""
		for o in s.options:
			if o.kind == "topic" and str(o.topic) in s.interests:
				pick = o.id
		if pick == "":
			pick = "ask" if _has(s, "ask") else ("venue" if _has(s, "venue") else "compliment")
		s.choose(pick)
	check(s.is_over(), "a date ends after its rounds")
	var ends: Array = s.options.map(func(o): return o.id)
	check(ends == ["end:kiss", "end:hug", "end:again", "end:bye"], "dates end with kiss / hug / again / goodnight")
	var c := s.chemistry
	var res := s.finish("kiss")
	check(res.end and res.has("friendship") and res.has("romance"), "finish returns the outcome")
	if c >= 65.0:
		check(res.kiss, "a good date (%.0f) ends in a kiss" % c)
		check(res.romance > 0.0, "romance goes up after a good date")
	var bad := _session("date", "bar", {"romance": 0.0, "friendship": 0.0, "attractiveness": 3.0})
	bad.chemistry = 25.0
	var br := bad.finish("kiss")
	check(not br.kiss and br.romance < 0.0, "kissing on a bad date goes badly")
	var ok := _session("date", "bar", {"romance": 28.0})
	ok.chemistry = 70.0
	var okr := ok.finish("again")
	check(okr.again, "asking for another date after a good one works")
	check(okr.dating, "a good date with enough romance makes it official")


func _second_date_knows_more() -> void:
	var s := _session("date", "cafe", {"known": {"hiking": 1, "politics": -1}})
	var tagged := s.options.filter(func(o): return o.kind == "topic" and o.topic == "hiking")
	check(not tagged.is_empty() and str(tagged[0].label).contains("they love this"), "known likes come back marked")
	check(not s.options.any(func(o): return o.kind == "topic" and o.topic == "politics"), "known dislikes aren't offered again")


func _hangout() -> void:
	var s := _session("hangout", "park", {"friendship": 45.0})
	check(s.max_rounds == 5, "hangouts run 5 rounds")
	var r := s.choose("deep")
	check(r.delta > 0.0, "a real talk with a friend brings you closer")
	check(s.options.size() >= 4, "4+ options every round")
	while not s.is_over():
		s.choose(s.options[0].id)
	var ids: Array = s.options.map(func(o): return o.id)
	check(ids.size() == 4 and "end:walk" in ids and not ("end:kiss" in ids), "hangouts end without a kiss option")


func _director_with_life() -> void:
	var life := root.get_node_or_null("Life")
	if life == null:
		check(false, "Life autoload present")
		return
	var id := "npc_test_outing"
	life.relationships.register_npc(id, {"name": "Sam Rivera", "interests": ["gaming", "tech"], "traits": {"outgoing": 0.7}})
	life.relationships.change(id, 35.0, 0.0)
	var cash0: float = life.money.total()
	var d := OutingDirector.begin(id, "hangout", {"name": "Late Night Lo Mein", "type": "takeout"}, {"headless": true, "seed": 7})
	check(d != null and OutingDirector.active() == d, "director starts")
	check(OutingDirector.begin(id, "hangout", {}, {"headless": true}) == null, "only one outing at a time")
	check(d.session.name == "Sam", "first name used")
	check(d.session.interests == ["gaming", "tech"], "interests read from Life")
	var f0: float = life.relationships.friendship(id)
	d.session.options.append({"id": "topic:gaming", "label": "g", "kind": "topic", "topic": "gaming"})
	d.play("topic:gaming")
	check(life.relationships.known_topics(id).get("gaming", 0) == 1, "learned likes are saved on the relationship")
	d.play("venue")
	check(life.money.total() < cash0 - 14.0, "the venue bill is paid (%.0f -> %.0f)" % [cash0, life.money.total()])
	while not d.session.is_over():
		d.play(d.session.options[0].id)
	var r := d.play("end:again")
	check(r.get("end", false), "the outing ends")
	check(life.relationships.friendship(id) != f0, "friendship changed")
	var mem: Array = life.relationships.memories(id)
	check(not mem.is_empty() and str(mem.back().event).contains("Late Night Lo Mein"), "the NPC remembers the hangout")
	var saved: Dictionary = life.relationships.to_save()
	check(saved.records[id].has("known_topics"), "known topics are in the save")
	d.queue_free()
	await process_frame
	check(OutingDirector.active() == null, "director cleans up")


func _dialogue_option() -> void:
	var D = root.get_node_or_null("Dialogue")
	if D == null:
		return
	var id := "npc_test_outing"
	D.start_conversation(id, {"stage": "friend", "accept": true})
	var opts: Array = D.available_options(id, {"stage": "friend"})
	check(opts.any(func(o): return o.id == "hang_out_now"), "friends can be asked to hang out right now")
	var st: Dictionary = {}
	D._convos[id].options = opts
	st = D.choose(id, "hang_out_now")
	check(st.get("ended", false) and st.has("outing") and st.outing.kind == "hangout", "a yes ends the talk and starts a hangout")
	D.start_conversation(id, {"stage": "friend", "accept": false})
	D._convos[id].options = opts
	st = D.choose(id, "hang_out_now")
	check(st.get("ended", false) and not st.has("outing"), "a no just ends the talk")
	var stranger: Array = D.available_options(id, {"stage": "stranger"})
	check(not stranger.any(func(o): return o.id == "hang_out_now"), "strangers can't be asked")
	var v: Dictionary = D.outing_venue(Vector3(99999, 0, 99999))
	check(v.type == "park", "far from any café, it's a walk around")
