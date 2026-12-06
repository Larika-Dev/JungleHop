extends RefCounted
## Weekly performance reviews. Every 7 days on the job your manager rates you
## 1-5 from your work (mini-game scores), attendance (shifts worked vs.
## scheduled), punctuality and how you get on with them. Outcomes:
##   4.5+ and eligible: promoted on the spot.   4.0+: merit raise (+3%).
##   2.0 or less: written warning. A second warning within 30 days: fired.
## Chronic lateness (3 late arrivals in 14 days) also earns a strike.

const PERIOD_DAYS := 7
const MERIT_RAISE := 0.03
const WARNING_WINDOW := 30
const LATE_LIMIT := 3

signal reviewed(job_id: String, review: Dictionary)

var js: Node


func _init(job_system: Node) -> void:
	js = job_system


## Make sure an employment record has the fields reviews need.
func ensure(e: Dictionary) -> void:
	if not e.has("week"):
		e.week = {"scheduled": 0, "worked": 0, "late": 0, "perf_sum": 0.0, "perf_n": 0}
	if not e.has("reviews"):
		e.reviews = []
	if not e.has("warnings"):
		e.warnings = []
	if not e.has("lates"):
		e.lates = []
	if not e.has("manager_rel"):
		e.manager_rel = 0.5
	if not e.has("last_review_day"):
		e.last_review_day = int(e.get("hired_day", js.day_index()))


func on_shift_scheduled(job_id: String) -> void:
	var e: Dictionary = js.employment[job_id]
	ensure(e)
	e.week.scheduled = int(e.week.scheduled) + 1


func on_shift_worked(job_id: String, perf: float, late_min: float, hours: float, window_hours: float) -> void:
	var e: Dictionary = js.employment[job_id]
	ensure(e)
	e.week.worked = int(e.week.worked) + (1 if hours >= window_hours * 0.5 else 0)
	e.week.perf_sum = float(e.week.perf_sum) + perf
	e.week.perf_n = int(e.week.perf_n) + 1
	e.manager_rel = clampf(float(e.manager_rel) + (perf - 0.6) * 0.08 - (0.05 if late_min > 0 else 0.0), 0.0, 1.0)
	if late_min > 0:
		e.week.late = int(e.week.late) + 1
		var today: int = js.day_index()
		e.lates = e.lates.filter(func(d): return today - int(d) < 14)
		e.lates.append(today)
		if e.lates.size() >= LATE_LIMIT:
			e.lates.clear()
			js._add_strike(job_id, "were late %d times in two weeks" % LATE_LIMIT)


func on_missed(job_id: String) -> void:
	if not js.employment.has(job_id):
		return
	var e: Dictionary = js.employment[job_id]
	ensure(e)
	e.manager_rel = clampf(float(e.manager_rel) - 0.12, 0.0, 1.0)


func rating_for(e: Dictionary) -> float:
	var w: Dictionary = e.week
	var perf: float = float(w.perf_sum) / int(w.perf_n) if int(w.perf_n) > 0 else float(e.perf)
	var attend := 1.0 if int(w.scheduled) == 0 else clampf(float(w.worked) / int(w.scheduled), 0.0, 1.0)
	var late_pen := 0.25 * maxi(0, int(w.late) - 1)
	var r := 1.0 + 4.0 * (0.6 * perf + 0.28 * attend + 0.12 * float(e.manager_rel)) - late_pen
	return snappedf(clampf(r, 1.0, 5.0), 0.1)


## Called once per game day.
func tick_day() -> void:
	var today: int = js.day_index()
	for job_id in js.employment.keys():
		if not js.employment.has(job_id):
			continue
		var e: Dictionary = js.employment[job_id]
		ensure(e)
		if today - int(e.last_review_day) < PERIOD_DAYS:
			continue
		review(job_id)


func review(job_id: String) -> Dictionary:
	var e: Dictionary = js.employment[job_id]
	ensure(e)
	var today: int = js.day_index()
	var rating := rating_for(e)
	var w: Dictionary = e.week
	var out := {"day": today, "rating": rating, "scheduled": int(w.scheduled), "worked": int(w.worked), "late": int(w.late),
		"perf": snappedf(float(w.perf_sum) / int(w.perf_n), 0.01) if int(w.perf_n) > 0 else snappedf(float(e.perf), 0.01),
		"manager": js.jobs[job_id].get("manager_name", ""), "outcome": "steady"}
	e.last_review_day = today
	e.week = {"scheduled": 0, "worked": 0, "late": 0, "perf_sum": 0.0, "perf_n": 0}
	e.warnings = e.warnings.filter(func(d): return today - int(d) < WARNING_WINDOW)
	var place: String = js.jobs[job_id].place
	if rating <= 2.0 and int(out.scheduled) > 0:
		e.warnings.append(today)
		if e.warnings.size() >= 2:
			out.outcome = "fired"
			e.reviews.append(out)
			reviewed.emit(job_id, out)
			js.fire(job_id, "poor performance reviews")
			return out
		out.outcome = "warning"
		js._say("Review at %s: %.1f/5. Written warning: improve or you'll be let go." % [place, rating])
	elif rating >= 4.5 and js.promotion_gap(job_id) == "":
		out.outcome = "promoted"
		e.reviews.append(out)
		reviewed.emit(job_id, out)
		js._say("Review at %s: %.1f/5. Your manager is promoting you!" % [place, rating])
		js.ask_promotion(job_id)
		return out
	elif rating >= 4.0 and float(e.raise) < js.RAISE_CAP:
		e.raise = minf(js.RAISE_CAP, float(e.raise) + MERIT_RAISE)
		out.outcome = "raise"
		js._say("Review at %s: %.1f/5. Merit raise: now %s." % [place, rating, js.pay_text(job_id, int(e.rank))])
	else:
		js._say("Review at %s: %.1f/5. %s" % [place, rating, "Keep it up." if rating >= 3.0 else "Your manager expects more."])
	e.reviews.append(out)
	if e.reviews.size() > 26:
		e.reviews.pop_front()
	reviewed.emit(job_id, out)
	return out
