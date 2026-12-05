extends Interactable
## Clock-in terminal at a workplace. Lists apply / clock in / promotion /
## raise / shift change / quit for every job at this building.

var building_id := ""
var jobs: Node = null


func get_actions(_actor: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if jobs == null:
		return out
	for id in jobs.jobs_at_building(building_id):
		var j: Dictionary = jobs.get_job(id)
		if jobs.is_employed(id):
			if jobs.active_job == id:
				out.append({"id": "end|" + id, "label": "Clock out"})
				continue
			var why: String = jobs.can_start_shift(id)
			out.append({"id": "start|" + id, "label": "Clock in: %s, %s ($%.2f/hr)%s" % [jobs.title_of(id), j.place, jobs.wage_of(id),
				"" if why == "" else "  - " + why], "enabled": why == ""})
			var gap: String = jobs.promotion_gap(id)
			out.append({"id": "promo|" + id, "label": "Ask for a promotion" + ("" if gap == "" else "  - " + gap), "minutes": 15})
			out.append({"id": "raise|" + id, "label": "Ask for a raise", "minutes": 15})
			out.append({"id": "career|" + id, "label": "My reviews and pay stubs"})
			var shifts: Array = j.shifts
			for k in shifts.size():
				if k != int(jobs.employment[id].shift):
					out.append({"id": "shift%d|%s" % [k, id], "label": "Switch to %s shift (%02d:00-%02d:00)" % [shifts[k].name, int(shifts[k].start), int(shifts[k].end) % 24]})
			out.append({"id": "quit|" + id, "label": "Quit " + jobs.title_of(id)})
		else:
			var app: Dictionary = jobs.application_for(id)
			if not app.is_empty():
				match String(app.status):
					"interview":
						var wi: String = jobs.can_interview(int(app.app_id))
						out.append({"id": "interview|%d" % int(app.app_id), "label": "Interview with %s%s" % [j.manager_name, "" if wi == "" else "  - " + wi],
							"minutes": 30, "enabled": wi == ""})
					"offered":
						out.append({"id": "accept|%d" % int(app.app_id), "label": "Accept offer: %s at %s (%s)" % [j.ranks[int(app.offer_rank)].title, j.place, jobs.pay_text(id, int(app.offer_rank))]})
						out.append({"id": "decline|%d" % int(app.app_id), "label": "Decline the offer"})
					_:
						out.append({"id": "wait|", "label": "Application in at %s: waiting to hear back" % j.place, "enabled": false})
				continue
			var why2: String = jobs.hiring.why_not(id)
			var r0: Dictionary = j.ranks[maxi(0, jobs.entry_rank_for(id))]
			out.append({"id": "apply|" + id, "label": "Apply: %s at %s (%s)%s" % [r0.title, j.place, jobs.pay_text(id, maxi(0, jobs.entry_rank_for(id))), "" if why2 == "" else "  - " + why2],
				"minutes": 15, "enabled": why2 == ""})
	out.append({"id": "info|", "label": "Company info and openings"})
	return out


func perform(action_id: String, actor: Node) -> void:
	var parts := action_id.split("|")
	var verb := parts[0]
	var id := parts[1] if parts.size() > 1 else ""
	match verb:
		"apply":
			UI.open_panel(load("res://jobs/ui/application_panel.gd").new().for_job(id))
		"interview":
			UI.open_panel(load("res://jobs/ui/interview_panel.gd").new().for_app(int(id)))
		"accept":
			var r2: Dictionary = jobs.accept_offer(int(id))
			if not r2.get("ok", false):
				UI.notify(String(r2.get("reason", "")))
		"decline":
			jobs.decline_offer(int(id))
		"career":
			UI.open_panel(load("res://jobs/ui/job_board.gd").new().with_career())
		"start":
			jobs.start_shift(id)
		"end":
			jobs.end_shift()
		"promo":
			jobs.ask_promotion(id)
		"raise":
			var r: Dictionary = jobs.ask_raise(id)
			if not r.ok:
				UI.notify(r.reason)
		"quit":
			jobs.quit(id)
		"info":
			UI.open_panel(load("res://jobs/ui/job_board.gd").new().with_building(building_id))
		_:
			if verb.begins_with("shift"):
				jobs.change_shift(id, int(verb.substr(5)))
				UI.notify("Shift changed. Next: " + jobs.next_shift_text(id))
	super.perform(action_id, actor)
