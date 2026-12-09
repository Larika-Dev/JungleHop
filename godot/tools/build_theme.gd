extends SceneTree
## Regenerates res://ui/theme/cathedral_theme.tres from UiStyle.build_theme().
##   godot --headless --path godot -s res://tools/build_theme.gd


func _init() -> void:
	var t: Theme = UiStyle.build_theme()
	var err := ResourceSaver.save(t, UiStyle.THEME_PATH)
	print("theme saved: ", UiStyle.THEME_PATH, " err=", err)
	quit(0 if err == OK else 1)
