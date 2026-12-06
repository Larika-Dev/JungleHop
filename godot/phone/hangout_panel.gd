extends PanelContainer
## You showed up to plans you made on the phone. Pick how to spend the time.

var plan: Dictionary = {}
var _v: VBoxContainer


func _ready() -> void:
	custom_minimum_size = Vector2(600, 0)
	_v = UiKit.vbox(10)
	add_child(_v)
	var date: bool = plan.get("kind", "") == "date"
	_v.add_child(UiKit.header(("Date with %s" if date else "Hanging out with %s") % str(plan.get("name", ""))))
	_v.add_child(UiKit.label("%s shows up at %s, right on time." % [Phone.first_name(str(plan.npc_id)), str(plan.place)], 19))
	var opts := [["talk", "Just enjoy each other's company"], ["treat", "Treat them (%s)" % UiKit.money(18.0 if date else 9.0)],
		["deep", "Talk about something real"]]
	var life := get_node_or_null("/root/Life")
	if date or (life and str(life.relationships.romance_tier(str(plan.npc_id))) != "none"):
		opts.append(["flirt", "Flirt"])
	for o in opts:
		var style: String = o[0]
		var b := UiKit.button(o[1], func(): _pick(style))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_v.add_child(b)
	await get_tree().process_frame
	UI.center(self)


func _pick(style: String) -> void:
	var r: Dictionary = Phone.finish_hangout(plan, style)
	UiKit.clear(_v)
	_v.add_child(UiKit.header("Later..."))
	_v.add_child(UiKit.label(str(r.get("message", "")), 19))
	_v.add_child(UiKit.label("Friendship %+d%s" % [int(r.get("friendship", 0)), ("  ·  romance %+d" % int(r.get("romance", 0))) if float(r.get("romance", 0)) != 0.0 else ""], 17, UiKit.GREEN))
	_v.add_child(UiKit.button("Done", func(): UI.close_panel(self)))
	await get_tree().process_frame
	UI.center(self)


func on_back() -> void:
	pass   # you can't walk out mid-hangout with Esc
