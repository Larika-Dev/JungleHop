extends "res://education/ui/screen_base.gd"
## Sitting in class: the professor walks through a few slides (taking notes on each one puts it in
## your lecture notes, which show up on the matching homework question), then asks two clicker
## questions. Tired players nod off through part of it. Opened by Education.open_lecture().

var session: Dictionary = {}
var lecture: Dictionary = {}
var slide_i := 0
var noted: Array = []          # slide indexes you took notes on
var dozed: Array = []           # slide indexes you slept through
var clicker_i := 0
var clicker_answers: Array = []
var answered := false
var option_buttons: Array = []
var result: Dictionary = {}


func _start() -> void:
	session = opts.get("session", {})
	lecture = session.get("lecture", {})
	accent = subject_accent(str(edu.course(str(session.course_id)).subject))
	# Exhausted? You'll miss some of it.
	var life := get_tree().root.get_node_or_null("Life") if is_inside_tree() else null
	var energy := 100.0
	if life and "needs" in life and life.needs:
		energy = float(life.needs.get_value("energy"))
	var n: int = (lecture.slides as Array).size()
	if energy < 15.0:
		dozed = [1, 2] if n > 2 else [0]
	elif energy < 30.0:
		dozed = [2] if n > 2 else []
	_intro()


func _intro() -> void:
	clear_body()
	title_label.text = str(lecture.title)
	var late := float(session.get("late", 0.0))
	sub_label.text = "%s  ·  Today: %s" % [lecture.professor, lecture.get("topic", "")]
	if late >= 2.0:
		add_text("You slip in %d minutes late. %s glances at the clock." % [int(late), str(lecture.professor).get_slice(" ", 2)], 18, PALETTE.MARKING_YELLOW)
	else:
		add_text("You find a seat as %s starts the lecture." % lecture.professor, 18)
	add_text("Take notes on each slide: anything you write down shows up on that homework question later.", 16, UiStyle.TEXT_DIM)
	if not dozed.is_empty():
		add_text("You're running on empty. Try to stay awake.", 16, PALETTE.CURB_PAINT_RED.lightened(0.3))
	add_footer("Take a seat", _show_slide)


func _show_slide() -> void:
	clear_body()
	var slides: Array = lecture.slides
	if slide_i >= slides.size():
		_show_clicker()
		return
	sub_label.text = "Slide %d of %d  ·  %s" % [slide_i + 1, slides.size(), lecture.professor]
	if slide_i in dozed:
		add_text("...", 28, UiStyle.TEXT_DIM)
		add_text("Your head drops. When you jerk awake, the slide has changed.", 18, PALETTE.MARKING_YELLOW)
		add_footer("Shake it off", _next_slide.bind(false))
		return
	var s: Dictionary = slides[slide_i]
	add_text(str(s.heading).to_upper(), 15, accent)
	add_text(str(s.q), 20)
	add_text(str(s.text), 19, PALETTE.HEAVEN_BLUE)
	add_footer("Take notes", _next_slide.bind(true))
	add_footer("Just listen", _next_slide.bind(false))


func _next_slide(took_notes: bool) -> void:
	if took_notes:
		noted.append(slide_i)
	slide_i += 1
	_show_slide()


func _show_clicker() -> void:
	clear_body()
	answered = false
	var qs: Array = lecture.clicker
	if clicker_i >= qs.size():
		_finish()
		return
	var q: Dictionary = qs[clicker_i]
	sub_label.text = "Clicker question %d of %d  ·  counts toward participation" % [clicker_i + 1, qs.size()]
	add_text(str(q.q), 21)
	option_buttons = []
	for i in (q.options as Array).size():
		option_buttons.append(add_button("%d)  %s" % [i + 1, q.options[i]], _choose.bind(i)))


func _choose(i: int) -> void:
	if answered:
		return
	answered = true
	clicker_answers.append(i)
	var q: Dictionary = lecture.clicker[clicker_i]
	for j in option_buttons.size():
		var b: Button = option_buttons[j]
		b.disabled = true
		if j == int(q.answer):
			b.add_theme_color_override("font_disabled_color", PALETTE.BIKE_LANE_GREEN.lightened(0.4))
			b.text = "✓ " + b.text
		elif j == i:
			b.add_theme_color_override("font_disabled_color", PALETTE.CURB_PAINT_RED.lightened(0.3))
			b.text = "✗ " + b.text
	var right := i == int(q.answer)
	add_text("Correct!" if right else "Not quite.", 20, PALETTE.BIKE_LANE_GREEN.lightened(0.3) if right else PALETTE.MARKING_YELLOW)
	if str(q.get("explain", "")) != "":
		add_text(str(q.explain), 16, PALETTE.HEAVEN_BLUE)
	add_footer("Next", func(): clicker_i += 1; _show_clicker())


## Notes are only for the slides you wrote down (never ones you slept through).
func _finish() -> void:
	clear_body()
	var s := session.duplicate()
	var lec: Dictionary = lecture.duplicate(true)
	var kept: Array = []
	for k in (lec.slides as Array).size():
		if k in noted and not (k in dozed):
			kept.append(lec.slides[k])
	lec.slides = kept
	s.lecture = lec
	result = edu.finish_lecture(s, kept.size(), clicker_answers)
	title_label.text = "Class dismissed"
	sub_label.text = str(lecture.title)
	add_text("Clicker: %d of %d right." % [int(result.get("right", 0)), int(result.get("total", 0))], 20)
	if int(result.get("notes", 0)) > 0:
		add_text("You took notes on %d new %s. They'll show up on Homework %d." % [int(result.notes), "point" if int(result.notes) == 1 else "points", int(lecture.hw_index) + 1], 18, PALETTE.HEAVEN_BLUE)
	else:
		add_text("No new notes this time.", 18, UiStyle.TEXT_DIM)
	var id := str(session.course_id)
	var att: int = edu.lectures_attended(id)
	add_text("Attendance: %d %s attended, %d missed. Participation: %.0f%% (15%% of your grade)." % [att, "class" if att == 1 else "classes", edu.lectures_missed(id), float(result.get("participation", 0.0))], 17)
	if float(session.get("late", 0.0)) < 10.0:
		add_text("+1 hint for showing up on time.", 16, PALETTE.BIKE_LANE_GREEN.lightened(0.3))
	add_footer("Leave", close)
