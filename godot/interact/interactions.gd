extends Node
## Contextual interactions. Autoload name: Interactions.
## * A context card at the bottom of the screen when you walk into a place: the business,
##   its kind and hours (open or closed), what you can do there and the key to press.
##   Home, workplaces and your classes get their own hints.
## * TVs and computers open their own screens instead of a generic menu:
##   a TV with channels and a live news ticker built from the game state, and a desktop
##   computer with a job board, online shop, banking, email, homework and the social site.

const TV_ACTIONS := ["watch_tv", "watch_news_tv"]
const PC_ACTIONS := ["use_computer", "browse_web", "browse_internet"]

var _layer: CanvasLayer
var _card: PanelContainer
var _title: Label
var _sub: Label
var _keys: Label
var _hide_at := 0.0
var _last_place := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_hook.call_deferred()


func _hook() -> void:
	var life := get_node_or_null("/root/Life")
	if life and life.has_signal("place_changed"):
		life.place_changed.connect(_on_place)
	if has_node("/root/GameState"):
		GameState.action_performed.connect(_on_action)
	if has_node("/root/UI"):
		UI.panel_opened.connect(func(_p): _card.visible = false)


func _build() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 11
	add_child(_layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(root)
	if has_node("/root/UI"):
		root.theme = UI.theme
	_card = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.1, 0.16, 0.86)
	sb.border_color = Color("#80B4D9")
	sb.border_width_top = 3
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(14)
	_card.add_theme_stylebox_override("panel", sb)
	_card.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_card.position = Vector2(-330, -250)
	_card.custom_minimum_size = Vector2(660, 0)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.visible = false
	root.add_child(_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	_card.add_child(v)
	_title = Label.new()
	_title.theme_type_variation = "HeaderSmall"
	v.add_child(_title)
	_sub = Label.new()
	_sub.add_theme_font_size_override("font_size", 18)
	_sub.add_theme_color_override("font_color", Color(0.95, 0.94, 0.91, 0.75))
	v.add_child(_sub)
	_keys = Label.new()
	_keys.add_theme_font_size_override("font_size", 18)
	_keys.add_theme_color_override("font_color", Color("#FFD27A"))
	_keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_keys)


func _process(_d: float) -> void:
	if _card.visible and Time.get_ticks_msec() / 1000.0 > _hide_at:
		_card.visible = false


## What the card says for a place: {title, sub, keys} or {} for nothing worth a card.
func context_for(place: Dictionary) -> Dictionary:
	var bid := str(place.get("building_id", ""))
	if bid == "":
		return {}
	var home := get_node_or_null("/root/Home")
	if home and str(home.building_id) == bid:
		return {"title": "Home", "sub": str(home.place_name()),
			"keys": "Q: cook, change clothes, rest  ·  I: fridge and closet  ·  E on furniture: sleep, sit, watch TV"}
	var js := get_node_or_null("/root/JobSystem")
	if js and "employment" in js:
		for jid in js.employment:
			if str(js.get_job(jid).get("building", "")) == bid:
				return {"title": "Work: " + str(js.place_name(jid)), "sub": str(js.title_of(jid)) + ("  ·  next shift " + str(js.next_shift_text(jid)) if js.has_method("next_shift_text") else ""),
					"keys": "Q: clock in, ask for a raise or promotion"}
	var name := str(place.get("name", ""))
	var btype := str(place.get("business_type", ""))
	if name == "" and btype == "":
		return {}
	var inv := get_node_or_null("/root/Inventory")
	var st: Dictionary = inv.store_for_building(bid) if inv else {}
	var sub := btype.capitalize()
	var keys := "Q: things to do here"
	if not st.is_empty():
		var open: bool = inv.store_open(st)
		sub = "%s  ·  %s  ·  %s" % [str(st.label), inv.hours_text(st), "OPEN" if open else "CLOSED"]
		keys = "Q: browse the shelves" + (", try on clothes" if st.get("fitting_room", false) else "") + "  ·  pay cash or card"
		if not open:
			keys = "Closed right now."
	else:
		match btype:
			"bank": keys = "Q: deposit, withdraw, pay debt"
			"bar", "brewpub": keys = "Q: order a drink (21+), trivia, karaoke, watch the band"
			"cinema": keys = "Q: buy a ticket and watch a movie"
			"salon": keys = "Q: get a haircut (style lasts a month)"
			"tattoo": keys = "Q: get a tattoo"
			"gallery": keys = "Q: look at the art, buy a print"
			"dental": keys = "Q: checkup"
			"optics": keys = "Q: buy glasses"
			"tutoring": keys = "Q: tutoring and classes"
	return {"title": name if name != "" else btype.capitalize(), "sub": sub, "keys": keys}


func _on_place(place: Dictionary) -> void:
	var bid := str(place.get("building_id", ""))
	if bid == _last_place:
		return
	_last_place = bid
	if not GameState.in_game or (has_node("/root/UI") and UI.is_panel_open()):
		return
	var c := context_for(place)
	if c.is_empty():
		_card.visible = false
		return
	show_card(str(c.title), str(c.sub), str(c.keys))


func show_card(title: String, sub: String, keys: String, seconds: float = 6.0) -> void:
	_title.text = title
	_sub.text = sub
	_keys.text = keys
	_card.visible = true
	_hide_at = Time.get_ticks_msec() / 1000.0 + seconds


func _on_action(action_id: String, target: Node, actor: Node) -> void:
	if actor != null and not actor.is_in_group("player"):
		return
	if action_id in TV_ACTIONS:
		open_tv.call_deferred(target, action_id == "watch_news_tv")
	elif action_id in PC_ACTIONS:
		open_computer.call_deferred(target)


func open_tv(_target: Node = null, news: bool = false) -> void:
	if not has_node("/root/UI") or UI.is_panel_open():
		return
	var c: Control = load("res://interact/tv_screen.gd").new()
	c.start_channel = 0 if news else 1
	UI.open_panel(c)


func open_computer(_target: Node = null) -> void:
	if not has_node("/root/UI") or UI.is_panel_open():
		return
	UI.open_panel(load("res://interact/computer_screen.gd").new())


## Headlines from what's actually going on in town.
func headlines() -> Array:
	var out: Array = []
	var law := get_node_or_null("/root/Law")
	if law:
		if law.has_method("wanted") and int(law.wanted()) > 0:
			out.append("POLICE SEARCH DOWNTOWN for a suspect matching your description (%d stars)" % int(law.wanted()))
		if law.get("stats") is Dictionary and int(law.stats.get("committed", 0)) > 0:
			out.append("Petty crime reports up this week, Cathedral Mount PD says")
		if law.has_method("cases"):
			for c in law.cases():
				out.append("Investigation: %s" % str(c.get("title", c.get("crime_id", "open case"))))
				break
	var js := get_node_or_null("/root/JobSystem")
	if js and js.has_method("listings"):
		var open := 0
		for l in js.listings():
			if l.get("open", false):
				open += 1
		out.append("Job market: %d openings posted around town" % open)
	var weather := get_node_or_null("/root/Weather")
	if weather and weather.has_method("forecast_text"):
		out.append("Forecast: " + str(weather.forecast_text()))
	var wd: int = GameClock.weekday if has_node("/root/GameClock") else 0
	if wd == 5:
		out.append("Pitch Soles host Earl University tonight at the Coach's Dome")
	out.append_array(["Hamilton St repaving delayed again", "ONSU tuition debate continues at Founders' Hall",
		"Local bakery wins 'Best Biscuit' for third year", "Carillon Spire bells to ring at noon for Founders' Day",
		"Earl University mascot spotted on campus, Billram unbothered", "Mount Market expands same-day delivery"])
	return out
