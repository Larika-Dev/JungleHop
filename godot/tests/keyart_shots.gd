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
		set_hour(17.6)
		await stand(-205.0, 8.0, PI * 0.5, 0.0)
		gather_npcs(10, 9.0)
		await look_from(Vector3(-150.0, g.call(-150.0, 13.0) + 3.4, 13.0), Vector3(-260.0, g.call(-260.0, 4.0) + 3.0, 2.0))
		_hide_ui()
		await snap("keyart-hamilton", 60)
	if want("keyart-quad"):
		set_hour(17.3)
		await stand(150.0, 360.0, 0.0, 0.0)
		gather_npcs(10, 10.0)
		await look_from(Vector3(150.0, g.call(150.0, 330.0) + 5.0, 330.0), Vector3(150.0, g.call(150.0, 470.0) + 9.0, 470.0))
		_hide_ui()
		await snap("keyart-quad", 60)
	if want("keyart-night"):
		set_hour(21.4)
		await stand(-60.0, 8.0, PI * 0.5, 0.0)
		gather_npcs(8, 9.0)
		await look_from(Vector3(-10.0, g.call(-10.0, 13.5) + 2.6, 13.5), Vector3(-120.0, g.call(-120.0, 4.0) + 3.5, 3.0))
		_hide_ui()
		await snap("keyart-night", 60)
