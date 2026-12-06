extends PanelContainer
## Job interview: the manager asks five questions, you pick one of four
## answers each time. The decision comes right after.

var app_id := -1
var qs: Array = []
var qi := 0
var choices: Array = []
var prompt := RichTextLabel.new()
var box := VBoxContainer.new()


func for_app(id: int) -> Control:
	app_id = id
	return self


func _js() -> Node:
	return get_node_or_null("/root/JobSystem")


func _ready() -> void:
	var js := _js()
	set_anchors_preset(Control.PRESET_CENTER)
	custom_minimum_size = Vector2(880, 520)
	position = -custom_minimum_size * 0.5
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	add_child(v)
	prompt.bbcode_enabled = true
	prompt.fit_content = true
	prompt.add_theme_font_size_override("normal_font_size", 22)
	v.add_child(prompt)
	box.add_theme_constant_override("separation", 8)
	v.add_child(box)
	if js == null:
		return
	var why: String = js.can_interview(app_id)
	if why != "":
		prompt.text = why
		_button("Close", on_back)
		return
	qs = js.interview_questions(app_id)
	_show()


func _manager() -> String:
	var js := _js()
	var a: Dictionary = js.hiring.find(app_id)
	return String(js.get_job(a.job_id).manager_name) if not a.is_empty() else "Manager"


func _show() -> void:
	for c in box.get_children():
		c.queue_free()
	if qi >= qs.size():
		_decide()
		return
	prompt.text = "[b]%s[/b]  (question %d of %d)\n\"%s\"" % [_manager(), qi + 1, qs.size(), qs[qi].q]
	for k in qs[qi].a.size():
		var idx: int = k
		_button("%d.  %s" % [k + 1, qs[qi].a[k][0]], func():
			choices.append(idx)
			qi += 1
			_show())


func _decide() -> void:
	var js := _js()
	var r: Dictionary = js.finish_interview(app_id, choices)
	if r.get("status", "") == "offered":
		prompt.text = "[b]%s[/b]: \"I'd like to offer you the job as %s.\"" % [_manager(), r.title]
		_button("Accept the offer", func():
			js.accept_offer(app_id)
			on_back())
		_button("I'll think about it (3 days)", on_back)
	else:
		prompt.text = "[b]%s[/b]: \"Thanks for coming in. We'll be in touch.\"\n\n[i]%s[/i]" % [_manager(), String(r.get("reason", ""))]
		_button("Leave", on_back)


func _button(text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD
	b.pressed.connect(cb)
	box.add_child(b)
	if box.get_child_count() == 1:
		b.call_deferred("grab_focus")


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode >= KEY_1 and event.keycode <= KEY_4 and qi < qs.size():
		var k: int = event.keycode - KEY_1
		if k < qs[qi].a.size():
			choices.append(k)
			qi += 1
			_show()
			get_viewport().set_input_as_handled()


func on_back() -> void:
	var ui := get_node_or_null("/root/UI")
	if ui:
		ui.close_panel(self)
	else:
		queue_free()
