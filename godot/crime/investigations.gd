## Police investigations: crimes that weren't solved on the spot become cases. Detectives work
## them every game hour; evidence (cameras, prints, loot, witnesses who come forward later) builds
## suspicion, and a case that reaches 100% names the player and issues a warrant. Cases go cold
## after a while. A detective may stop the player for questioning (a conversation run through the
## Missions framework when present), and the player can ask witnesses to keep quiet.
extends RefCounted

const Catalog = preload("crime_catalog.gd")
const DETECTIVES := ["Detective Ana Ruiz", "Detective Marcus Bell", "Detective Priya Raman", "Detective Tom Kessler"]
## Days before a case goes cold, by crime class.
const COLD_DAYS := {"misdemeanor": 7, "felony": 30}
## Suspicion a case gains per game day with no evidence, by class.
const DAILY := {"misdemeanor": 0.04, "felony": 0.08}

signal case_opened(c: Dictionary)
signal case_updated(c: Dictionary)
signal case_solved(c: Dictionary)
signal case_closed(c: Dictionary, reason: String)

var cases: Array = []     # [{id, crime_id, title, opened, position, suspicion, evidence: [], witnesses: [ids], detective, status, interviewed, public}]
var next_id := 1
var rng := RandomNumberGenerator.new()


func _init() -> void:
	rng.randomize()


## Open a case. opts: title, detective, suspicion, evidence (Array[String]), witnesses (npc ids),
## position, public (bool: shows in the news).
func open(crime_id: String, now: float, opts: Dictionary = {}) -> Dictionary:
	var crime := Catalog.find(crime_id)
	var cls := str(crime.get("class", "misdemeanor"))
	var c := {
		"id": next_id, "crime_id": crime_id, "class": cls,
		"title": str(opts.get("title", "%s report" % str(crime.get("name", crime_id)))),
		"opened": now, "position": opts.get("position", Vector3.ZERO),
		"suspicion": clampf(float(opts.get("suspicion", 0.0)), 0.0, 0.95),
		"evidence": (opts.get("evidence", []) as Array).duplicate(),
		"witnesses": (opts.get("witnesses", []) as Array).duplicate(),
		"detective": str(opts.get("detective", DETECTIVES[next_id % DETECTIVES.size()])),
		"status": "open", "interviewed": false, "public": bool(opts.get("public", true)),
	}
	next_id += 1
	cases.append(c)
	case_opened.emit(c)
	return c


## Evidence a fresh crime leaves behind. seen: Witnesses.evaluate() result; ctx: Law.commit ctx.
func evidence_for(crime: Dictionary, seen: Dictionary, loot: float, cameras_near: int, gloves: bool) -> Dictionary:
	var ev: Array = []
	var s := 0.0
	var wit: Array = []
	if cameras_near > 0:
		ev.append("Security camera footage")
		s += 0.3
	for w in seen.get("seen_by", []):
		if str(w.get("kind", "")) == "civilian" and not w in seen.get("reporters", []):
			wit.append(str(w.get("id", "")))
	if not wit.is_empty():
		ev.append("%d witness(es) who haven't come forward" % wit.size())
		s += 0.06 * wit.size()
	if str(crime.get("id", "")) in ["burglary", "breaking_and_entering", "car_theft", "bank_robbery", "armed_robbery", "arson", "murder"] and not gloves:
		ev.append("Fingerprints")
		s += 0.15
	if loot >= 200.0:
		ev.append("Stolen property that could turn up")
		s += 0.08
	return {"evidence": ev, "suspicion": s, "witnesses": wit}


## One game hour of police work. Returns cases solved this hour.
func tick_hour(now: float, lie_low: bool) -> Array:
	var solved: Array = []
	for c in cases:
		if c.status != "open":
			continue
		var cls := str(c["class"])
		var rate := float(DAILY.get(cls, 0.04)) / 24.0 * (1.0 + 0.25 * (c.evidence as Array).size())
		if lie_low:
			rate *= 0.6
		c.suspicion = float(c.suspicion) + rate
		# A witness who stayed quiet may come forward (about once a week each).
		var wit: Array = c.witnesses
		if not wit.is_empty() and rng.randf() < 0.006 * wit.size():
			var who: String = wit.pop_back()
			c.suspicion = float(c.suspicion) + 0.18
			(c.evidence as Array).append("A witness came forward")
			c["news"] = "A witness came forward in the %s case." % str(c.title).to_lower()
			case_updated.emit(c)
		if float(c.suspicion) >= 1.0:
			c.status = "solved"
			solved.append(c)
			case_solved.emit(c)
		elif now - float(c.opened) > float(COLD_DAYS.get(cls, 7)) * 1440.0:
			c.status = "cold"
			case_closed.emit(c, "cold")
	return solved


func open_cases() -> Array:
	return cases.filter(func(c): return c.status == "open")


## The most suspicious open case the detectives would bring the player in for, or {}.
func interview_candidate() -> Dictionary:
	var best := {}
	for c in cases:
		if c.status == "open" and not c.interviewed and float(c.suspicion) >= 0.45:
			if best.is_empty() or float(c.suspicion) > float(best.suspicion):
				best = c
	return best


func find(id: int) -> Dictionary:
	for c in cases:
		if int(c.id) == id:
			return c
	return {}


func adjust(id: int, delta: float, note := "") -> void:
	var c := find(id)
	if c.is_empty():
		return
	c.suspicion = clampf(float(c.suspicion) + delta, 0.0, 1.0)
	if note != "":
		(c.evidence as Array).append(note)
	case_updated.emit(c)


## A witness agreed to keep quiet: drop them from every open case.
func hush(npc_id: String) -> int:
	var n := 0
	for c in cases:
		if c.status == "open" and npc_id in c.witnesses:
			(c.witnesses as Array).erase(npc_id)
			c.suspicion = maxf(0.0, float(c.suspicion) - 0.06)
			n += 1
	return n


func close_about(title: String, reason := "closed") -> void:
	for c in cases:
		if c.status == "open" and str(c.title) == title:
			c.status = reason
			case_closed.emit(c, reason)


func to_save() -> Dictionary:
	var out: Array = []
	for c in cases:
		var x: Dictionary = c.duplicate(true)
		var p: Vector3 = c.position if c.position is Vector3 else Vector3.ZERO
		x.position = [p.x, p.y, p.z]
		out.append(x)
	return {"cases": out, "next_id": next_id}


func from_save(d: Dictionary) -> void:
	cases.clear()
	for x in d.get("cases", []):
		var c: Dictionary = x.duplicate(true)
		var p: Array = c.get("position", [0, 0, 0])
		c.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
		c.id = int(c.id)
		cases.append(c)
	next_id = int(d.get("next_id", cases.size() + 1))
