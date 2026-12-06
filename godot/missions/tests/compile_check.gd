## Loads every script under the given folders with autoloads present, so parse errors show up.
## godot --headless --path godot res://missions/tests/compile_check.tscn -- res://missions res://crime
extends Node


func _ready() -> void:
	var dirs := OS.get_cmdline_user_args()
	if dirs.is_empty():
		dirs = PackedStringArray(["res://missions"])
	var bad := 0
	var n := 0
	for d in dirs:
		for f in _walk(d):
			n += 1
			var s = load(f)
			if s == null or (s is GDScript and not s.can_instantiate()):
				bad += 1
				print("FAILED: ", f)
	print("compile check: %d scripts, %d failed" % [n, bad])
	get_tree().quit(1 if bad > 0 else 0)


func _walk(d: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open(d)
	if dir == null:
		return out
	for f in dir.get_files():
		if f.ends_with(".gd"):
			out.append(d + "/" + f)
	for sd in dir.get_directories():
		out.append_array(_walk(d + "/" + sd))
	return out
