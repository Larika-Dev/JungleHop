extends RefCounted
## Applications, interviews and job offers.
##
## Entry-level jobs: hand in an application at the staff terminal (or from the
## phone) and the manager interviews you on the spot if you're there.
## Professional jobs: the application goes in, the manager messages you an
## interview slot at the workplace (next weekday, office hours). Miss it and
## you're out. Either way the interview is a short conversation with the
## manager (four answers per question), then a decision: an offer you accept
## to be hired, or a polite no (you can reapply after a week).

const REAPPLY_DAYS := 7
const OFFER_DAYS := 3
const INTERVIEW_WINDOW := 90    # minutes either side of the slot

signal application_updated(app: Dictionary)

var js: Node
var apps: Array = []
var _next_id := 1

## Questions: {q, a: [[text, score], ...]} with score 0..1. {manager}/{company}/{role} are filled in.
const GENERIC := [
	{"q": "Tell me a little about yourself.", "a": [
		["I'm reliable, I learn fast and I've wanted to work at {company} for a while.", 1.0],
		["I'm just looking for anything that pays, honestly.", 0.25],
		["Well, it's a long story. Where do I start...", 0.4],
		["I'm a people person and I like being busy.", 0.75]]},
	{"q": "Why do you want to work here?", "a": [
		["I need the money.", 0.2],
		["I like what {company} does and the {role} job fits what I'm good at.", 1.0],
		["My friend said the manager is easygoing.", 0.3],
		["The hours fit my schedule and I'd like to grow here.", 0.8]]},
	{"q": "What would you do if a coworker kept showing up late?", "a": [
		["Cover for them. That's what friends do.", 0.35],
		["Talk to them first, and bring it to a manager if it keeps happening.", 1.0],
		["Report them right away.", 0.6],
		["Not my problem.", 0.1]]},
	{"q": "How do you handle a rush when everything goes wrong at once?", "a": [
		["I panic a little, but I get through it.", 0.45],
		["I slow down, do the most important thing first and ask for help if I need it.", 1.0],
		["I work faster and hope nobody notices mistakes.", 0.3],
		["I try to stay positive and keep everyone calm.", 0.75]]},
	{"q": "What's your biggest weakness?", "a": [
		["I don't have any.", 0.15],
		["I take on too much, so I've been learning to ask for help sooner.", 1.0],
		["I'm a perfectionist.", 0.5],
		["Mornings. I am not a morning person.", 0.2]]},
	{"q": "Where do you see yourself in a few years?", "a": [
		["Running this place, maybe.", 0.7],
		["Moving up here as I learn the work.", 1.0],
		["Probably somewhere else.", 0.2],
		["I try not to plan that far ahead.", 0.35]]},
	{"q": "Can you work weekends or late shifts when we need you?", "a": [
		["Yes, with a bit of notice.", 1.0],
		["Only if it's really an emergency.", 0.5],
		["No, never.", 0.1],
		["As long as it doesn't happen every week.", 0.7]]},
]
const BY_FIELD := {
	"service": {"q": "A customer is yelling that their order is wrong. What do you do?", "a": [
		["Apologize, fix the order fast and make sure they leave happy.", 1.0],
		["Tell them it's the kitchen's fault.", 0.2],
		["Get the manager immediately.", 0.55],
		["Explain calmly that they ordered it that way.", 0.35]]},
	"office": {"q": "You have three deadlines on the same day. How do you handle it?", "a": [
		["Work late and do all three as best I can.", 0.55],
		["Rank them by impact, tell the people waiting what to expect and deliver in that order.", 1.0],
		["Do the easiest one first.", 0.35],
		["Ask someone else to take one.", 0.45]]},
	"safety": {"q": "You arrive first at a scene and it isn't safe yet. What do you do?", "a": [
		["Go in anyway, people need help.", 0.3],
		["Size it up, call it in, secure the scene, then act.", 1.0],
		["Wait for a supervisor before doing anything.", 0.45],
		["Do whatever the bystanders ask.", 0.1]]},
	"tech": {"q": "Your code passed review but breaks in production. What now?", "a": [
		["Roll back, tell the team, then find the root cause and add a test.", 1.0],
		["Hotfix it quietly before anyone notices.", 0.35],
		["Blame the reviewer.", 0.05],
		["Wait to see if it fixes itself.", 0.1]]},
	"law": {"q": "A client asks you to leave a damaging fact out of a filing. Your answer?", "a": [
		["Explain that I can't mislead the court, and how we can address the fact instead.", 1.0],
		["Do it, the client is paying.", 0.0],
		["Ask a partner to decide.", 0.6],
		["Leave it vague and hope nobody asks.", 0.15]]},
	"research": {"q": "Your experiment's results contradict your advisor's theory. What do you do?", "a": [
		["Re-run it carefully, then present the data honestly.", 1.0],
		["Drop the outliers until it fits.", 0.0],
		["Don't mention it.", 0.1],
		["Ask a labmate what they'd do.", 0.55]]},
	"sales": {"q": "A buyer loves a house but it's well over their budget. What do you do?", "a": [
		["Push them to stretch, it's a great house.", 0.35],
		["Show them what they can afford and similar homes, and be honest about the numbers.", 1.0],
		["Tell them to wait for the price to drop.", 0.4],
		["Lower my commission so they can buy it.", 0.5]]},
}
const FIELD_OF := {
	"office_worker": "office", "financial_analyst": "office", "lawyer": "law", "software_developer": "tech", "it_support": "tech",
	"police_officer": "safety", "firefighter": "safety", "paramedic": "safety", "er_nurse": "safety",
	"university_researcher": "research", "lab_tech": "research", "real_estate_agent": "sales",
}


func _init(job_system: Node) -> void:
	js = job_system


## True when the manager hires on the spot (no degree needed, low background check).
func walk_in(job_id: String) -> bool:
	var j: Dictionary = js.jobs[job_id]
	var r0: Dictionary = j.ranks[0]
	return String(j.get("pay_type", "hourly")) == "hourly" and not r0.has("education_any") and not r0.has("education_tags") \
		and ["none", "basic"].has(String(j.get("check", "basic")))


func find(app_id: int) -> Dictionary:
	for a in apps:
		if int(a.app_id) == app_id:
			return a
	return {}


func open_app_for(job_id: String) -> Dictionary:
	for a in apps:
		if a.job_id == job_id and ["submitted", "interview", "offered"].has(a.status):
			return a
	return {}


func why_not(job_id: String) -> String:
	var why: String = js.can_apply(job_id)
	if why != "":
		return why
	if not open_app_for(job_id).is_empty():
		return "Application already in"
	for a in apps:
		if a.job_id == job_id and a.status == "rejected" and js.day_index() - int(a.decided_day) < REAPPLY_DAYS:
			return "Turned down recently. Reapply after %d days." % REAPPLY_DAYS
	return ""


func submit(job_id: String, answers := {}) -> Dictionary:
	var why := why_not(job_id)
	if why != "":
		return {"ok": false, "reason": why}
	var now: float = js.now_minutes()
	var app := {"app_id": _next_id, "job_id": job_id, "status": "submitted", "submitted_min": now, "interview_min": -1.0,
		"interview_score": -1.0, "offer_rank": -1, "decided_day": -1, "shift": int(answers.get("shift", 0)),
		"cover": String(answers.get("cover", "")), "reason": "", "walk_in": walk_in(job_id)}
	_next_id += 1
	if app.walk_in:
		app.status = "interview"
		app.interview_min = now
		_note(app, "%s can see you now for a quick interview." % js.jobs[job_id].get("manager_name", "The manager"))
	else:
		app.invite_after = now + 240.0 + float(js._rng.randi_range(0, 600))
		_note(app, "Application sent to %s. Expect to hear back within a day." % js.jobs[job_id].place)
	apps.append(app)
	return {"ok": true, "app_id": app.app_id, "status": app.status, "interview_min": app.interview_min}


func _note(app: Dictionary, text: String) -> void:
	app.reason = text
	application_updated.emit(app)
	js._say(text)


## Next weekday office-hours slot at least `after` minutes away.
func _slot_after(after: float) -> float:
	var day := int(after / 1440.0) + 1
	while day % 7 >= 5:
		day += 1
	return float(day * 1440 + (10 + js._rng.randi_range(0, 6)) * 60)


func can_interview(app: Dictionary) -> String:
	if app.status != "interview":
		return "No interview scheduled"
	var now: float = js.now_minutes()
	if not app.walk_in and absf(now - float(app.interview_min)) > INTERVIEW_WINDOW:
		return "Interview is at %s" % js.time_text(app.interview_min)
	return ""


## Questions for this interview: 4 generic + 1 for the field, answers shuffled.
func questions(app: Dictionary) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(app.app_id) * 7919 + hash(app.job_id)
	var pool := GENERIC.duplicate(true)
	var out := []
	for i in 4:
		out.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	var j: Dictionary = js.jobs[app.job_id]
	out.append(BY_FIELD[FIELD_OF.get(j.role, "service")].duplicate(true))
	var role_name := String(js.roles[j.role].name).to_lower()
	for q in out:
		var a: Array = q.a
		for k in range(a.size() - 1, 0, -1):
			var r := rng.randi_range(0, k)
			var tmp = a[k]
			a[k] = a[r]
			a[r] = tmp
		for opt in a:
			opt[0] = String(opt[0]).replace("{company}", String(j.place)).replace("{role}", role_name)
	return out


## Score the chosen answers (indexes into each question's options), then decide.
func finish_interview(app_id: int, choices: Array) -> Dictionary:
	var app := find(app_id)
	if app.is_empty():
		return {"ok": false, "reason": "No such application"}
	var why := can_interview(app)
	if why != "":
		return {"ok": false, "reason": why}
	var qs := questions(app)
	var total := 0.0
	for i in qs.size():
		var c: int = int(choices[i]) if i < choices.size() else -1
		if c >= 0 and c < qs[i].a.size():
			total += float(qs[i].a[c][1])
	var interview := total / qs.size()
	app.interview_score = interview
	return _decide(app, interview)


func hire_score(app: Dictionary, interview: float) -> float:
	var j: Dictionary = js.jobs[app.job_id]
	var s := 0.5 * interview
	# Experience in the role, and how well you did at it.
	var hours := float(js.experience.get(j.role, 0.0))
	s += 0.12 * clampf(hours / 40.0, 0.0, 1.0) * maxf(0.5, float(js.role_rating.get(j.role, 0.6)))
	# A thoughtful application helps a little.
	var cover := String(app.cover).to_lower()
	var words := cover.split(" ", false).size()
	if words >= 8:
		s += 0.03
	if cover.contains(String(j.place).to_lower().split(" ")[0]) or cover.contains(String(js.roles[j.role].name).to_lower()):
		s += 0.03
	# How you come across: charm, reliability, reputation, and dress for office jobs.
	var life: Node = js._life()
	if life:
		if life.get("skills") != null:
			s += 0.02 * clampf(float(life.skills.level("charm")), 0.0, 5.0)
		if life.get("standing") != null and life.standing.has_method("get_score"):
			s += 0.08 * (float(life.standing.get_score("reliability")) / 100.0)
			s += 0.04 * (float(life.standing.get_score("charisma")) / 100.0)
	var inv: Node = js._svc("Inventory")
	if inv and inv.has_method("outfit_formality") and String(j.get("kind", "")) == "pc":
		s += 0.08 * (float(inv.outfit_formality()) - 0.5)
	# Quitting or getting fired from this same company recently is remembered.
	for h in js.history:
		if h.get("company", "") == j.company and js.day_index() - int(h.get("left_day", 0)) < 30:
			s -= 0.15 if String(h.get("reason", "")) == "quit" else 0.3
	return s + 0.2


func _decide(app: Dictionary, interview: float) -> Dictionary:
	var j: Dictionary = js.jobs[app.job_id]
	var bar := 0.55 if app.walk_in else 0.62
	var score := hire_score(app, interview)
	app.decided_day = js.day_index()
	app.hire_score = snappedf(score, 0.01)
	if score >= bar and js.can_apply(app.job_id) == "":
		app.status = "offered"
		app.offer_rank = js.entry_rank_for(app.job_id)
		app.offer_expires = js.day_index() + OFFER_DAYS
		var title: String = j.ranks[app.offer_rank].title
		_note(app, "%s offers you the %s job at %s ($%s). Accept within %d days." % [j.get("manager_name", "The manager"), title, j.place,
			js.pay_text(app.job_id, app.offer_rank), OFFER_DAYS])
		return {"ok": true, "status": "offered", "score": score, "title": title}
	app.status = "rejected"
	_note(app, "%s: \"Thanks for coming in. We've gone with someone else this time.\"" % j.place)
	var tip := "Sharper interview answers would have helped most." if interview < 0.7 else \
		"More experience in the role, a better reputation or dressing the part would tip it next time."
	return {"ok": true, "status": "rejected", "score": score, "reason": tip}


func accept(app_id: int) -> Dictionary:
	var app := find(app_id)
	if app.is_empty() or app.status != "offered":
		return {"ok": false, "reason": "No offer to accept"}
	var r: Dictionary = js.apply(app.job_id, int(app.shift))
	if r.ok:
		app.status = "hired"
		_note(app, "You start as %s at %s. First shift: %s." % [r.title, js.jobs[app.job_id].place, js.next_shift_text(app.job_id)])
	return r


func decline(app_id: int) -> void:
	var app := find(app_id)
	if not app.is_empty() and ["submitted", "interview", "offered"].has(app.status):
		app.status = "withdrawn"
		application_updated.emit(app)


## Called every game minute: send interview invites, expire offers and no-shows.
func tick() -> void:
	var now: float = js.now_minutes()
	for app in apps:
		match String(app.status):
			"submitted":
				if now >= float(app.get("invite_after", now)):
					app.status = "interview"
					app.interview_min = _slot_after(now)
					_note(app, "%s at %s: \"We'd like to meet you. Come in %s.\"" % [js.jobs[app.job_id].get("manager_name", "The manager"),
						js.jobs[app.job_id].place, js.time_text(app.interview_min)])
			"interview":
				if not app.walk_in and now > float(app.interview_min) + INTERVIEW_WINDOW:
					app.status = "rejected"
					app.decided_day = js.day_index()
					_note(app, "%s: you missed your interview, so the position has gone to someone else." % js.jobs[app.job_id].place)
				elif app.walk_in and now > float(app.interview_min) + 24 * 60:
					app.status = "withdrawn"
					application_updated.emit(app)
			"offered":
				if js.day_index() > int(app.get("offer_expires", 0)):
					app.status = "expired"
					_note(app, "The offer from %s has expired." % js.jobs[app.job_id].place)


func to_save() -> Dictionary:
	return {"apps": apps.duplicate(true), "next": _next_id}


func from_save(d: Dictionary) -> void:
	apps = d.get("apps", []).duplicate(true)
	for a in apps:
		a.app_id = int(a.app_id)
		a.shift = int(a.get("shift", 0))
		a.offer_rank = int(a.get("offer_rank", -1))
	apps = apps.filter(func(a): return js.jobs.has(a.job_id))
	_next_id = int(d.get("next", apps.size() + 1))
