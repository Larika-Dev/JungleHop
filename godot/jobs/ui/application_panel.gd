extends PanelContainer
## Job application form: pick a shift and type a short note to the manager,
## then hand it in. Walk-in jobs go straight to an interview with the manager.

var job_id := ""
var shift := OptionButton.new()
var cover := TextEdit.new()
var status := Label.new()


func for_job(id: String) -> Control:
	job_id = id
	return self


func _js() -> Node:
	return get_node_or_null("/root/JobSystem")


func _ready() -> void:
	var js := _js()
	if js == null:
		return
	var j: Dictionary = js.get_job(job_id)
	set_anchors_preset(Control.PRESET_CENTER)
	custom_minimum_size = Vector2(760, 560)
	position = -custom_minimum_size * 0.5
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	var t := Label.new()
	t.text = "Application  ·  %s" % j.place
	t.add_theme_font_size_override("font_size", 26)
	v.add_child(t)
	var info := RichTextLabel.new()
	info.bbcode_enabled = true
	info.fit_content = true
	var r0: Dictionary = j.ranks[maxi(0, js.entry_rank_for(job_id))]
	info.text = "[b]%s[/b]  ·  %s\n%s\nHiring manager: %s.  %s" % [r0.title, js.pay_text(job_id, maxi(0, js.entry_rank_for(job_id))),
		js.roles[j.role].get("blurb", ""), j.manager_name,
		"Interviews walk-ins on the spot." if js.hiring.walk_in(job_id) else "Shortlisted applicants are invited to interview."]
	v.add_child(info)
	var row := HBoxContainer.new()
	var sl := Label.new()
	sl.text = "Shift you want:"
	row.add_child(sl)
	for s in j.shifts:
		shift.add_item("%s  %02d:00-%02d:00" % [s.name, int(s.start), int(s.end) % 24])
	row.add_child(shift)
	v.add_child(row)
	var cl := Label.new()
	cl.text = "A few lines to the manager (why you, why here):"
	v.add_child(cl)
	cover.custom_minimum_size.y = 160
	cover.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	v.add_child(cover)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(status)
	var buttons := HBoxContainer.new()
	var send := Button.new()
	send.text = "Hand in application"
	send.pressed.connect(_submit)
	buttons.add_child(send)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(on_back)
	buttons.add_child(cancel)
	v.add_child(buttons)
	cover.grab_focus()


func _submit() -> void:
	var js := _js()
	var r: Dictionary = js.submit_application(job_id, {"shift": shift.selected, "cover": cover.text})
	if not r.ok:
		status.text = r.reason
		return
	var ui := get_node_or_null("/root/UI")
	if r.status == "interview" and ui:
		ui.close_panel(self)
		ui.open_panel(load("res://jobs/ui/interview_panel.gd").new().for_app(int(r.app_id)))
	else:
		status.text = "Sent. %s will be in touch." % js.get_job(job_id).manager_name
		get_tree().create_timer(1.2).timeout.connect(on_back)


func on_back() -> void:
	var ui := get_node_or_null("/root/UI")
	if ui:
		ui.close_panel(self)
	else:
		queue_free()
