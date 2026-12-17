extends SceneTree
## Class schedules, lectures, clicker questions, notes and participation.
##   godot --headless --path godot -s res://education/tests/lecture_tests.gd

var failures := 0
var checks := 0


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAIL: ", msg)


func _initialize() -> void:
	await process_frame
	var edu = root.get_node_or_null("Education")
	var clock = root.get_node_or_null("GameClock")
	check(edu != null and clock != null, "Education and GameClock autoloads")
	if edu == null:
		quit(1)
		return
	_schedules()
	edu.free_mode = true
	edu.reset()
	var id: String = edu.CATALOG.course_ids()[0]
	var sch := Lectures.schedule_for(id)
	# Day 1 is a Monday; put the clock at 06:00 on the first class day.
	var first_day := 1
	while not (((first_day - 1) % 7) in sch.days):
		first_day += 1
	clock.set_time(1, 6, 0)
	check(edu.enroll(id).ok, "enroll %s" % id)
	check(edu.lecture_now().is_empty(), "no class at 6 AM")
	check(edu.lecture_check().begins_with("No class right now. Next: %s" % id), "check names the next class: " + edu.lecture_check())
	var nc: Dictionary = edu.next_class()
	check(nc.course_id == id and is_equal_approx(float(nc.start), (first_day - 1) * 1440.0 + float(sch.start)), "next_class finds the first meeting")
	# Walk in 5 minutes late.
	var start: float = (first_day - 1) * 1440.0 + float(sch.start)
	clock.total_minutes = start + 5.0
	var m: Dictionary = edu.lecture_now()
	check(m.get("course_id", "") == id and is_equal_approx(float(m.late), 5.0), "class is open, 5 minutes late")
	clock.total_minutes = start + Lectures.LATE_LIMIT + 1.0
	check(edu.lecture_now().is_empty(), "too late after %d minutes" % Lectures.LATE_LIMIT)
	clock.total_minutes = start - 10.0
	var s: Dictionary = edu.begin_lecture()
	check(s.ok, "begin lecture: " + str(s.get("reason", "")))
	var lec: Dictionary = s.lecture
	check((lec.slides as Array).size() == Lectures.SLIDES, "4 slides")
	check((lec.clicker as Array).size() == Lectures.CLICKERS, "2 clicker questions")
	check(str(lec.professor).begins_with("Prof. "), "taught by a professor: " + str(lec.professor))
	for sl in lec.slides:
		check(str(sl.text) != "" and str(sl.q) != "", "slide has a question and an explanation")
	# The slides are from the homework you're on, so the notes line up with its questions.
	var hwq: Array = edu.BANK.homework_questions(id, 0, 0)
	check(str(hwq[int(lec.slides[0].index)].q) == str(lec.slides[0].q), "slide 1 is a real Homework 1 question")
	var right: Array = (lec.clicker as Array).map(func(q): return int(q.answer))
	var hints0: int = edu.hints
	var r: Dictionary = edu.finish_lecture(s, 3, right)
	check(r.right == 2 and r.total == 2, "both clicker answers right")
	check(r.notes == 3 and (edu.notes_for(id, 0) as Array).size() == 3, "notes on 3 slides")
	check(edu.hints == hints0 + 1, "+1 hint for coming on time")
	check(is_equal_approx(edu.participation(id), 100.0), "100%% participation (%.1f)" % edu.participation(id))
	check(edu.lecture_now(start + 2.0).is_empty(), "can't attend the same class twice")
	# Skip the next meeting: counted missed when the day rolls over.
	var day2 := first_day + 1
	while not Lectures.meets_on(id, day2):
		day2 += 1
	edu._count_missed_lectures(day2)
	check(edu.lectures_missed(id) == 1, "a skipped class counts as missed")
	check(edu.participation(id) < 60.0, "missing half the classes hurts participation (%.0f)" % edu.participation(id))
	# Grade: homework 85%, participation 15%.
	var rec: Dictionary = edu.records[id]
	for i in rec.homework.size():
		rec.homework[i] = 80.0
	var out: Dictionary = edu._finish_course(id)
	var expect: float = 80.0 * 0.85 + edu.participation(id) * 0.15
	check(is_equal_approx(float(out.grade), expect), "grade %.2f = 85%% homework + 15%% participation (%.2f)" % [out.grade, expect])
	# A course that never met keeps the old all-homework grade.
	edu.reset()
	edu.enroll(id)
	for i in edu.records[id].homework.size():
		edu.records[id].homework[i] = 72.0
	check(is_equal_approx(float(edu._finish_course(id).grade), 72.0), "no classes held: homework is the grade")
	# Save round trip keeps attendance and notes.
	edu.reset()
	clock.total_minutes = start - 5.0
	edu.enroll(id)
	var s2: Dictionary = edu.begin_lecture()
	edu.finish_lecture(s2, 2, [0, 0])
	var data: Dictionary = JSON.parse_string(JSON.stringify(edu.save_data()))
	edu.reset()
	edu.load_data(data)
	check(edu.lectures_attended(id) == 1 and (edu.notes_for(id, 0) as Array).size() == 2, "attendance and notes survive a save")
	check(edu.lecture_now(start).is_empty(), "attended class still marked after load")
	print("lectures: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _schedules() -> void:
	var seen_mwf := 0
	for cid in root.get_node("Education").CATALOG.course_ids():
		var s := Lectures.schedule_for(cid)
		check(s == Lectures.schedule_for(cid), "schedule is stable")
		check(s.start >= 8 * 60 and s.end <= 19 * 60, "%s meets in the daytime (%s)" % [cid, s.label])
		check((s.days as Array).all(func(d): return d >= 0 and d <= 4), "weekdays only")
		if s.days.size() == 3:
			seen_mwf += 1
	check(seen_mwf > 20 and seen_mwf < 80, "a mix of MWF and TTh classes (%d MWF)" % seen_mwf)
