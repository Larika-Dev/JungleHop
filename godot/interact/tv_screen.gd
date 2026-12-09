extends PanelContainer
## A TV: flip channels, see what's on now, keep watching in 30-minute blocks.
## Channel 7 News reads live headlines from the game; the cooking and nature channels
## teach a little; reality TV and sports are just fun.

const CHANNELS := [
	{"name": "Channel 7 News", "color": "#142B4E", "shows": ["Morning Mount", "Midday Report", "Channel 7 at Six", "Late Edition"], "fun": 3, "skill": "knowledge", "xp": 4},
	{"name": "Biscuit Network", "color": "#B87333", "shows": ["Biscuits with Bev", "Grill or Go Home", "Thirty-Minute Suppers", "Midnight Snacks"], "fun": 10, "skill": "cooking", "xp": 5},
	{"name": "Pitch Soles Sports", "color": "#80B4D9", "shows": ["ONSU Sports Desk", "Classic Games", "Billram Live", "Highlights"], "fun": 14, "skill": "", "xp": 0},
	{"name": "Real Life TV", "color": "#B8577A", "shows": ["Dorm Wars", "Love on Rosemary Row", "Extreme Roommates", "Who Ate My Leftovers"], "fun": 16, "skill": "", "xp": 0},
	{"name": "Mount Movies", "color": "#3A3C3E", "shows": ["Matinee Classics", "Action Afternoon", "Prime Time Premiere", "Midnight Horror"], "fun": 15, "skill": "", "xp": 0},
	{"name": "Pamlico Nature", "color": "#2F3F33", "shows": ["Rivers of the Piedmont", "Owls After Dark", "The Loblolly Forest", "Birds of the Quad"], "fun": 7, "skill": "knowledge", "xp": 5},
]

var start_channel := 1
var _ch := 1
var _screen: PanelContainer
var _show: Label
var _desc: Label
var _ticker: Label
var _ticker_text := ""
var _ticker_x := 0.0
var _guide: Label
var _watched := 0


func _ready() -> void:
	_ch = start_channel
	custom_minimum_size = Vector2(980, 680)
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("#111214")
	frame.set_corner_radius_all(14)
	frame.set_content_margin_all(20)
	add_theme_stylebox_override("panel", frame)
	var v := UiKit.vbox(10)
	add_child(v)
	_screen = PanelContainer.new()
	_screen.custom_minimum_size = Vector2(0, 430)
	_screen.clip_contents = true
	v.add_child(_screen)
	var sv := UiKit.vbox(8)
	_screen.add_child(sv)
	_show = UiKit.header("", "HeaderMedium")
	sv.add_child(_show)
	_desc = UiKit.label("", 22)
	_desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sv.add_child(_desc)
	_ticker = UiKit.label("", 20, Color("#FFD27A"))
	_ticker.autowrap_mode = TextServer.AUTOWRAP_OFF
	sv.add_child(_ticker)
	_guide = UiKit.label("", 16, UiKit.MUTED)
	v.add_child(_guide)
	var row := UiKit.hbox(8)
	row.add_child(UiKit.button("◀ Channel", func(): _set_channel(_ch - 1)))
	row.add_child(UiKit.button("Channel ▶", func(): _set_channel(_ch + 1)))
	row.add_child(UiKit.spacer())
	row.add_child(UiKit.button("Keep watching (30 min)", _watch))
	row.add_child(UiKit.button("Turn it off", func(): UI.close_panel(self)))
	v.add_child(row)
	_ticker_text = "   ·   ".join(Interactions.headlines())
	_set_channel(_ch)
	await get_tree().process_frame
	UI.center(self)


func on_back() -> void:
	UI.close_panel(self)


func _slot() -> int:
	var h := GameClock.hour
	return 0 if h >= 5 and h < 11 else (1 if h < 17 and h >= 11 else (2 if h >= 17 and h < 22 else 3))


func _set_channel(i: int) -> void:
	_ch = posmod(i, CHANNELS.size())
	var c: Dictionary = CHANNELS[_ch]
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(c.color).darkened(0.25)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(26)
	_screen.add_theme_stylebox_override("panel", sb)
	var show: String = c.shows[_slot()]
	_show.text = "%d  %s  —  %s" % [_ch + 2, c.name, show]
	_desc.text = _describe(_ch, show)
	_ticker.visible = _ch == 0
	var guide: Array = []
	for k in CHANNELS.size():
		guide.append("%d %s: %s" % [k + 2, CHANNELS[k].name, CHANNELS[k].shows[_slot()]])
	_guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_guide.custom_minimum_size.x = 0
	_guide.text = "Now playing   ·   " + "   ·   ".join(guide)


func _describe(ch: int, show: String) -> String:
	var life := get_node_or_null("/root/Life")
	match ch:
		0:
			var hs: Array = Interactions.headlines()
			return "\"Good %s, Cathedral Mount. Our top story: %s.\"\n\nAlso tonight: %s." % [
				"morning" if GameClock.hour < 12 else ("afternoon" if GameClock.hour < 18 else "evening"), str(hs[0]).to_lower(), str(hs[1 % hs.size()]).to_lower()]
		1:
			var lvl: int = life.skills.level("cooking") if life else 0
			return "%s walks through a recipe step by step.%s" % [show, "\nYou pick up a trick or two." if lvl < 6 else "\nYou could teach this one."]
		2:
			return "The anchors argue about whether the Pitch Soles can finally beat Earl University this season."
		3:
			return "Someone on %s is crying about a stolen yogurt. You can't look away." % show
		4:
			return "%s: tonight's feature is a two-hour car chase with a surprisingly touching ending." % show
		5:
			return "A narrator whispers about %s while a heron stands very still." % show.to_lower()
	return ""


func _process(delta: float) -> void:
	if _ticker.visible:
		_ticker_x += delta * 6.0
		var n := _ticker_text.length()
		if n > 0:
			var start := int(_ticker_x) % n
			_ticker.text = (_ticker_text + "   ·   " + _ticker_text).substr(start, 110)


func _watch() -> void:
	var life := get_node_or_null("/root/Life")
	var c: Dictionary = CHANNELS[_ch]
	if life:
		life.clock.advance_minutes(30)
		life.needs.change("fun", float(c.fun))
		life.needs.change("energy", 1.0)
		if str(c.skill) != "":
			life.skills.add_xp(str(c.skill), float(c.xp))
	_watched += 30
	_set_channel(_ch)
	UI.notify("You watch %s for half an hour." % str(c.shows[_slot()]))
