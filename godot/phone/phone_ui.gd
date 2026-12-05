extends PanelContainer
## The phone on screen: a handset in the bottom-right corner with a status bar, a home
## screen of apps (with unread badges and recent notifications) and app screens built by
## PhoneApps. P or Esc puts it away; Back goes up one screen.

var start_app := ""
var screen: VBoxContainer
var _status: Label
var _title: Label
var _stack: Array = []   # [[app, arg]]
var _current: Array = ["home", null]
var _scroll: ScrollContainer


func _ready() -> void:
	custom_minimum_size = Vector2(430, 820)
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("#0E0F11")
	frame.set_corner_radius_all(36)
	frame.set_content_margin_all(14)
	frame.border_color = Color("#3A3C3E")
	frame.set_border_width_all(3)
	add_theme_stylebox_override("panel", frame)
	var glass := PanelContainer.new()
	var gsb := StyleBoxFlat.new()
	gsb.bg_color = Phone.WALLPAPERS[clampi(int(Phone.settings.get("wallpaper", 0)), 0, Phone.WALLPAPERS.size() - 1)].darkened(0.35)
	gsb.set_corner_radius_all(26)
	gsb.set_content_margin_all(12)
	glass.add_theme_stylebox_override("panel", gsb)
	glass.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(glass)
	var v := UiKit.vbox(6)
	glass.add_child(v)
	_status = UiKit.label("", 15, UiKit.MUTED)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_status)
	_title = UiKit.header("")
	v.add_child(_title)
	screen = UiKit.vbox(6)
	_scroll = UiKit.scroll(screen)
	v.add_child(_scroll)
	var nav := UiKit.hbox(6)
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(nav)
	nav.add_child(UiKit.button("◀ Back", on_back))
	nav.add_child(UiKit.button("● Home", func(): _stack.clear(); show_app("home", null, false)))
	nav.add_child(UiKit.button("✕ Put away", func(): Phone.close()))
	Phone.messages_changed.connect(_on_data)
	Phone.call_changed.connect(_on_call)
	Phone.feed_changed.connect(_on_data_any)
	Phone.plans_changed.connect(_on_data_any)
	if start_app != "":
		show_app(start_app, null, false)
	else:
		show_app("home", null, false)
	await get_tree().process_frame
	var vp := get_viewport_rect().size
	reset_size()
	position = Vector2(vp.x - size.x - 40.0, vp.y - size.y - 30.0)
	if Phone.has_method("_drain"):
		Phone._drain(0.2)


func _exit_tree() -> void:
	for pair in [[Phone.messages_changed, _on_data], [Phone.call_changed, _on_call], [Phone.feed_changed, _on_data_any], [Phone.plans_changed, _on_data_any]]:
		if pair[0].is_connected(pair[1]):
			pair[0].disconnect(pair[1])
	if Phone.get("_ui") == self:
		Phone._ui = null


func _process(_d: float) -> void:
	if Engine.get_process_frames() % 15 == 0 and _status:
		var b := int(Phone.battery)
		var dnd := "  ·  DND" if Phone.settings.get("dnd", false) else ""
		_status.text = "%s    ▂▄▆ ONSU-Net    %d%%%s%s" % [Phone.time_text(GameClock.total_minutes), b, " ⚡" if Inventory.is_at_home() else "", dnd]


## Opens an app screen. arg is app-specific (a thread id, a contact...).
func show_app(app: String, arg = null, push: bool = true) -> void:
	if Phone.is_dead() and app != "home":
		app = "home"
	if push and _current[0] != app or (push and arg != _current[1]):
		_stack.append(_current.duplicate())
	_current = [app, arg]
	UiKit.clear(screen)
	_title.text = PhoneApps.app_name(app) if app != "home" else ""
	_title.visible = app != "home"
	PhoneApps.build(self, app, arg)
	_scroll.scroll_vertical = 0 if app != "thread" else 100000


func refresh() -> void:
	var keep := _scroll.scroll_vertical
	show_app(_current[0], _current[1], false)
	_scroll.scroll_vertical = keep


func on_back() -> void:
	if Phone.current_call.get("state", "") == "connected" and _current[0] == "call":
		Phone.call_topic("hang_up")
	if _stack.is_empty():
		if _current[0] == "home":
			Phone.close()
		else:
			show_app("home", null, false)
		return
	var prev: Array = _stack.pop_back()
	show_app(prev[0], prev[1], false)


func _on_data(thread_id: String) -> void:
	if (_current[0] == "thread" and str(_current[1]) == thread_id) or _current[0] in ["messages", "home"]:
		refresh()


func _on_data_any() -> void:
	if _current[0] in ["social", "calendar", "home"]:
		refresh()


func _on_call(_c: Dictionary) -> void:
	if _current[0] == "call":
		refresh()

