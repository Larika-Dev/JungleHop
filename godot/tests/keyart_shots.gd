extends "res://tests/latest_shots.gd"
## Title-screen key art: clean 1920x1080 stills with every UI layer hidden.
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path godot --rendering-driver vulkan res://tests/keyart_shots.tscn -- <outdir> [names]


func _hide_ui() -> void:
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(n as CanvasLayer).visible = false


func _run() -> void:
	get_window().size = Vector2i(1920, 1080)
	var prof: Dictionary = GameState.default_profile()
	TitleScreen.start_new(prof)
	await wait_s(4.0)
	p = GameState.get_player()
	for i in 80:
		if NPCs.ready_state:
			break
		await wait_s(0.5)
	GameClock.paused = true
	_hide_ui()
	var g := func(x: float, z: float) -> float: return GameState.world.ground_height(Vector3(x, 80.0, z))
	if want("keyart-hamilton"):
		set_hour(19.2)
		await stand(-205.0, 8.0, PI * 0.5, 0.0)
		gather_npcs(10, 9.0)
		await look_from(Vector3(-150.0, g.call(-150.0, 2.0) + 4.2, 2.0), Vector3(-260.0, g.call(-260.0, 7.0) + 2.6, 7.0))
		_hide_ui()
		await snap("keyart-hamilton", 60)
	if want("keyart-quad"):
		set_hour(18.9)
		await stand(-150.0, 320.5, PI * 0.5, 0.0)
		gather_npcs(10, 8.0)
		await look_from(Vector3(-100.0, g.call(-100.0, 318.0) + 3.2, 318.0), Vector3(-220.0, g.call(-220.0, 323.0) + 2.0, 323.0))
		_hide_ui()
		await snap("keyart-quad", 60)
	if want("keyart-night"):
		set_hour(21.4)
		await stand(-60.0, 8.0, PI * 0.5, 0.0)
		gather_npcs(8, 9.0)
		await look_from(Vector3(-10.0, g.call(-10.0, 1.0) + 2.8, 1.0), Vector3(-120.0, g.call(-120.0, 7.0) + 3.0, 7.0))
		_hide_ui()
		await snap("keyart-night", 60)
