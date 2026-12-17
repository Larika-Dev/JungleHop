extends SceneTree
## Loads every script under the given folders so parse errors show up headlessly.
##   godot --headless --path godot -s res://tests/compile_check.gd

const DIRS := ["res://inventory", "res://phone", "res://ui", "res://interact", "res://core", "res://social", "res://dialogue", "res://education"]


func _initialize() -> void:
	var bad := 0
	for d in DIRS:
		bad += _scan(d)
	print("COMPILE CHECK: ", "OK" if bad == 0 else "%d failed" % bad)
	quit(1 if bad else 0)


func _scan(dir: String) -> int:
	var bad := 0
	var da := DirAccess.open(dir)
	if da == null:
		return 0
	for f in da.get_files():
		if f.ends_with(".gd"):
			var s: Script = load(dir + "/" + f)
			if s == null or not s.can_instantiate():
				print("FAIL ", dir + "/" + f)
				bad += 1
	for sub in da.get_directories():
		bad += _scan(dir + "/" + sub)
	return bad
