extends VBoxContainer
## Save slots list: the autosave plus manual slots, with who/when/where for each.
## can_save = false on the title screen (load only). Embedded in the pause menu's Game tab,
## or wrapped in a panel by open_as_panel().

var can_save := true
var _status: Label


static func open_as_panel(save_allowed: bool) -> void:
	var pc := PanelContainer.new()
	pc.custom_minimum_size = Vector2(820, 0)
	var s: VBoxContainer = load("res://ui/save_slots.gd").new()
	s.can_save = save_allowed
	pc.add_child(s)
	var close := UiKit.button("Back", func(): UI.close_panel(pc))
	s.add_child.call_deferred(close)
	UI.open_panel(pc)
	pc.ready.connect(func(): UI.center(pc), CONNECT_ONE_SHOT)
	(func(): UI.center(pc)).call_deferred()


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_rebuild()


func _rebuild() -> void:
	for c in get_children():
		if c.get_meta("slot_row", false) or c == _status:
			remove_child(c)
			c.queue_free()
	_status = UiKit.label("", 18, UiKit.GOLD)
	_status.set_meta("slot_row", true)
	var head := UiKit.header("Saved games")
	head.set_meta("slot_row", true)
	add_child(head)
	move_child(head, 0)
	var at := 1
	for slot in range(0, GameState.MAX_SLOTS + 1):
		var row := _row(slot)
		row.set_meta("slot_row", true)
		add_child(row)
		move_child(row, at)
		at += 1
	add_child(_status)
	move_child(_status, at)


func _row(slot: int) -> Control:
	var info: Dictionary = GameState.save_info(slot)
	var h := UiKit.hbox(8)
	var label := "Autosave" if slot == GameState.AUTOSAVE_SLOT else "Slot %d" % slot
	var text := "%s  ·  empty" % label
	if not info.is_empty():
		var pt := int(info.get("playtime_s", 0))
		text = "%s  ·  %s  ·  Day %d %s  ·  %s%s\n%s  ·  played %dh %02dm" % [label, str(info.get("name", "")), int(info.get("day", 1)),
			str(info.get("time", "")), UiKit.money(float(info.get("money", 0))), ("  ·  " + str(info.place)) if str(info.get("place", "")) != "" else "",
			str(info.get("saved_at", "")), pt / 3600, (pt / 60) % 60]
	var l := UiKit.label(text, 17)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	if can_save and slot != GameState.AUTOSAVE_SLOT:
		h.add_child(UiKit.button("Save here", func():
			var ok := GameState.save_game(slot)
			_rebuild()
			_status.text = ("Saved to slot %d." % slot) if ok else ("Save failed: " + GameState.last_save_error)))
	h.add_child(UiKit.button("Load", func():
		UI.close_all()
		TitleScreen.load_and_start(slot), info.is_empty()))
	if not info.is_empty() and slot != GameState.AUTOSAVE_SLOT:
		h.add_child(UiKit.button("Delete", func(): GameState.delete_save(slot); _rebuild()))
	return UiKit.card(h)
