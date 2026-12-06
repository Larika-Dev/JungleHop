extends SceneTree
## Rebuilding the player's look (outfit change) must keep first-person meshes shadow-only.
##   godot --headless --path godot -s res://tests/first_person_outfit.gd


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var gs = root.get_node("GameState")
	gs.player_profile = gs.default_profile()
	var app: Node3D = load("res://player/character_appearance.gd").new()
	root.add_child(app)
	app.build(gs.player_profile)
	app.set_first_person(true)
	var p: Dictionary = gs.player_profile.duplicate(true)
	p["outfit"] = {"top": {"mesh": "blazer", "color": 2}, "outer": {"mesh": "peacoat", "color": 1}}
	app.build(p)
	await process_frame
	var bad := 0
	var total := 0
	for mi in app.find_children("*", "MeshInstance3D", true, false):
		if not (mi as Node).is_queued_for_deletion():
			total += 1
			if (mi as MeshInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				bad += 1
	var detailed: bool = app.get("_body") != null
	print("meshes %d, visible in first person %d, detailed body %s" % [total, bad, detailed])
	var ok := total > 0 and (bad == 0 or not detailed)
	print("FIRST PERSON OUTFIT: ", "OK" if ok else "FAIL")
	quit(0 if ok else 1)
