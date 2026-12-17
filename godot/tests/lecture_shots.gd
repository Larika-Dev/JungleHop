extends Node
## Screenshots of a class lecture (no city load): intro, a slide, a clicker question, the summary,
## and a homework question showing your lecture notes.
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path godot res://tests/lecture_shots.tscn -- <outdir>

var out := "/tmp/lecture"


func snap(name: String) -> void:
	for i in 15:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("SHOT ", name)


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	Settings.fullscreen = false
	Settings.apply()
	get_window().size = Vector2i(1600, 900)
	var bg := ColorRect.new()
	bg.color = Color("#2a3140")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var layer := CanvasLayer.new()
	layer.layer = -1
	add_child(layer)
	layer.add_child(bg)
	await get_tree().process_frame
	Education.free_mode = true
	var id := str(Education.CATALOG.course_ids()[0])
	print("enroll ", Education.can_enroll(id))
	var sch := Lectures.schedule_for(id)
	var day := 1
	while not (((day - 1) % 7) in sch.days):
		day += 1
	GameClock.total_minutes = (day - 1) * 1440.0 + float(sch.start) + 4.0
	Education.enroll(id)
	var scr: Control = Education.open_lecture()
	await snap("01-lecture-intro")
	scr._show_slide()
	await snap("02-lecture-slide")
	scr._next_slide(true)
	scr._next_slide(true)
	scr._next_slide(false)
	scr._next_slide(true)
	await snap("03-clicker")
	scr._choose(int(scr.lecture.clicker[0].answer))
	await snap("04-clicker-answer")
	scr.clicker_i += 1
	scr._show_clicker()
	scr._choose(0)
	scr.clicker_i += 1
	scr._show_clicker()
	await snap("05-class-dismissed")
	scr.close()
	await get_tree().process_frame
	var hw: Control = Education.open_homework()
	var notes: Array = Education.notes_for(id, 0)
	hw._start_homework(id, 0)
	for i in 10:
		await get_tree().process_frame
	hw.q_index = int(notes[0]) if not notes.is_empty() else 0
	hw.show_question()
	await snap("06-homework-notes")
	get_tree().quit()
