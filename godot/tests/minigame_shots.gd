extends Node
## Screenshots of job mini-games on their own (no city load), a few seconds each.
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path godot --rendering-driver vulkan \
##     res://tests/minigame_shots.tscn -- <outdir> [scene names without .tscn...]

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out := "/tmp/mg_shots" if args.is_empty() else args[0]
	DirAccess.make_dir_recursive_absolute(out)
	Settings.fullscreen = false
	Settings.apply()
	get_window().size = Vector2i(1600, 900)
	await get_tree().process_frame
	var names: Array = args.slice(1)
	if names.is_empty():
		for f in DirAccess.get_files_at("res://jobs/scenes"):
			if f.ends_with(".tscn"):
				names.append(f.get_basename())
	for n in names:
		var ps: PackedScene = load("res://jobs/scenes/%s.tscn" % n)
		if ps == null:
			push_error("no scene " + n)
			continue
		var mg: Node = ps.instantiate()
		var layer := CanvasLayer.new()
		add_child(layer)
		layer.add_child(mg)
		print("frame start ", n)
		for i in 6:
			await get_tree().process_frame
			print('f', i, ' ', Time.get_ticks_msec())
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join(n + ".png"))
		print("SHOT ", n)
		layer.queue_free()
		await get_tree().process_frame
	get_tree().quit()
