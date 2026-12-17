class_name Lectures
extends RefCounted
## Class meetings: every course meets on a fixed weekly schedule in its own building, taught by
## a named professor. Showing up lets you sit through the lecture (slides built from the
## questions of your next homework, so your notes help on it) and answer two clicker questions.
## Attendance and clicker scores make the participation part of the final grade (15%).
##
## Pure helpers; Education keeps the per-course attendance in its records.

const CATALOG := preload("res://education/catalog.gd")
const BANK := preload("res://education/questions/question_bank.gd")

## Two weekly patterns, like a real registrar: Mon/Wed/Fri 50 min or Tue/Thu 75 min.
const PATTERNS := [
	{"days": [0, 2, 4], "label": "MWF", "length": 50},
	{"days": [1, 3], "label": "TTh", "length": 75},
]
const MWF_STARTS := [9 * 60, 10 * 60, 11 * 60, 12 * 60, 13 * 60 + 25, 14 * 60 + 30, 15 * 60 + 35]
const TTH_STARTS := [8 * 60, 9 * 60 + 30, 11 * 60, 12 * 60 + 30, 14 * 60, 15 * 60 + 30, 17 * 60]
## You can walk in from 15 minutes before start until 20 minutes late.
const OPEN_BEFORE := 15
const LATE_LIMIT := 20
const SLIDES := 4
const CLICKERS := 2
const PARTICIPATION_WEIGHT := 0.15

const PROF_FIRST := ["Helen", "Marcus", "Priya", "Walter", "Grace", "Andre", "Lucia", "Howard", "Naomi", "Desmond",
	"Ruth", "Tobias", "Mei", "Elliot", "Carmen", "Frank", "Imani", "Gideon", "Rosalind", "Victor"]
const PROF_LAST := ["Whitfield", "Okafor", "Ramanathan", "Kessler", "Abernathy", "Delacroix", "Moreau", "Pettigrew",
	"Sandoval", "Hargrove", "Lindqvist", "Batten", "Ostrowski", "Caldwell", "Nakamura", "Ferrante", "Ashby", "Mbeki"]


static func schedule_for(course_id: String) -> Dictionary:
	var h := absi(hash("lecture:" + course_id))
	var pat: Dictionary = PATTERNS[h % 2]
	var starts: Array = MWF_STARTS if pat.label == "MWF" else TTH_STARTS
	var start: int = starts[(h / 2) % starts.size()]
	var length: int = pat.length
	return {"days": pat.days, "start": start, "length": length, "end": start + length,
		"label": "%s %s-%s" % [pat.label, _hm(start), _hm(start + length)]}


static func professor_for(course_id: String) -> String:
	var c := CATALOG.course(course_id)
	# One professor teaches several courses in a subject: seed on subject + level.
	var h := absi(hash("prof:%s:%d" % [str(c.get("subject", course_id)), int(c.get("number", 100)) / 100]))
	return "Prof. %s %s" % [PROF_FIRST[h % PROF_FIRST.size()], PROF_LAST[(h / 7) % PROF_LAST.size()]]


static func _hm(m: int) -> String:
	var h := (m / 60) % 24
	var mm := m % 60
	var ap := "AM" if h < 12 else "PM"
	var h12 := h % 12
	if h12 == 0:
		h12 = 12
	return "%d:%02d %s" % [h12, mm, ap] if mm != 0 else "%d %s" % [h12, ap]


## Weekday 0 = Monday (Day 1 is a Monday).
static func weekday_of(total_minutes: float) -> int:
	return int(total_minutes / 1440.0) % 7


static func day_of(total_minutes: float) -> int:
	return int(total_minutes / 1440.0) + 1


## The meeting you can walk into right now: {day, start (absolute minutes), late (minutes)} or {}.
static func open_meeting(course_id: String, now: float) -> Dictionary:
	var s := schedule_for(course_id)
	if not (weekday_of(now) in s.days):
		return {}
	var day0 := floorf(now / 1440.0) * 1440.0
	var start := day0 + float(s.start)
	if now < start - OPEN_BEFORE or now > start + LATE_LIMIT:
		return {}
	return {"day": day_of(now), "start": start, "late": maxf(0.0, now - start), "length": int(s.length)}


## Absolute minute of the next meeting at or after `now` (within two weeks).
static func next_meeting(course_id: String, now: float) -> float:
	var s := schedule_for(course_id)
	var day0 := floorf(now / 1440.0) * 1440.0
	for k in 15:
		var d := day0 + k * 1440.0
		if weekday_of(d) in s.days and d + float(s.start) + LATE_LIMIT >= now:
			return d + float(s.start)
	return -1.0


## Meetings held on a given day number (1-based) for a course: 0 or 1.
static func meets_on(course_id: String, day: int) -> bool:
	return ((day - 1) % 7) in schedule_for(course_id).days


## Builds one lecture: slides teach the method behind questions of the homework you're on
## (attempt 0, the one you'll do first), then clicker questions from the same set.
## Returns {title, professor, slides: [{heading, text, q}], clicker: [question dicts], hw_index}.
static func build(course_id: String, hw_index: int, day: int) -> Dictionary:
	var c := CATALOG.course(course_id)
	var out := {"title": "%s · %s" % [course_id, str(c.get("title", ""))], "professor": professor_for(course_id),
		"slides": [], "clicker": [], "hw_index": hw_index}
	if hw_index < 0:
		hw_index = CATALOG.HOMEWORK_PER_COURSE - 1
	var qs: Array = BANK.homework_questions(course_id, hw_index, 0)
	var outline: Dictionary = BANK.homework_outline(course_id)[hw_index]
	out.topic = BANK.topic_name(str(outline.topic))
	# Which questions the lecture covers rotates by meeting, so going to every class covers more.
	var r := RandomNumberGenerator.new()
	r.seed = hash("%s|%d|%d" % [course_id, hw_index, day])
	var order: Array = range(qs.size())
	for i in range(order.size() - 1, 0, -1):
		var j := r.randi_range(0, i)
		var t = order[i]
		order[i] = order[j]
		order[j] = t
	for k in mini(SLIDES, order.size()):
		var q: Dictionary = qs[order[k]]
		var ex := str(q.get("explain", ""))
		if ex == "":
			ex = "Answer: %s" % str(q.options[int(q.answer)])
		out.slides.append({"heading": BANK.topic_name(str(q.get("topic", outline.topic))), "text": ex, "q": str(q.q), "index": int(order[k])})
	# Clicker questions: fresh ones on the same topic (a different seed than the homework).
	out.clicker = BANK.question_set(c.topics, CLICKERS, hash("clicker|%s|%d" % [course_id, day]), int(c.level), str(outline.topic))
	return out
