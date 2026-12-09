class_name Pager
extends Container
## Drop-in replacement for ScrollContainer: never scrolls. Long lists are split into pages that
## fit the space, with "‹  Page 2 of 5  ›" underneath (mouse wheel and PgUp/PgDn flip pages).
## Put one child in it, like a ScrollContainer. The list that gets paged is the first box or
## grid found by walking down single-child wrappers (MarginContainer, PanelContainer...).
## A RichTextLabel child is paged by lines.

signal page_changed(page: int)

## Kept so code written for ScrollContainer still runs. They do nothing.
var horizontal_scroll_mode: int = 0
var vertical_scroll_mode: int = 0
var follow_focus := false
## Setting a large value jumps to the last page (chat threads), 0 to the first.
var scroll_vertical: int:
	get:
		return _page
	set(v):
		if v >= 100000:
			_want_last = true
		elif v == 0:
			_page = 0
		_dirty()
## Tallest the pager asks to be when its parent sizes it by content (fraction of the window).
var max_fraction := 0.72
## Hard cap in pixels, set by UI.fit_to_screen when the panel around it would leave the window.
var max_px := INF:
	set(v):
		max_px = v
		update_minimum_size()

var page := 0:
	get:
		return _page
var page_count := 1:
	get:
		return _pages.size() if _pages.size() > 0 else 1

var _page := 0
var _pages: Array = []          # [[first_item_index, last_item_index]] or line offsets for text
var _bar: HBoxContainer
var _prev: Button
var _next: Button
var _label: Label
var _measuring := false
var _pending := false
var _want_last := false
var _full_h := 0.0
var _list: Control
var _hidden: Array = []          # items we hid (so we only ever un-hide our own)
var _last_size := Vector2.ZERO
const BAR_GAP := 10.0


func _init() -> void:
	clip_contents = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bar = HBoxContainer.new()
	_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_bar.add_theme_constant_override("separation", 16)
	_prev = Button.new()
	_prev.text = "‹  Prev"
	_prev.theme_type_variation = "GhostButton"
	_prev.focus_mode = Control.FOCUS_NONE
	_prev.pressed.connect(func(): flip(-1))
	_next = Button.new()
	_next.text = "Next  ›"
	_next.theme_type_variation = "GhostButton"
	_next.focus_mode = Control.FOCUS_NONE
	_next.pressed.connect(func(): flip(1))
	_label = Label.new()
	_label.theme_type_variation = "Muted"
	_label.custom_minimum_size = Vector2(120, 0)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bar.add_child(_prev)
	_bar.add_child(_label)
	_bar.add_child(_next)
	_bar.visible = false
	add_child(_bar, false, Node.INTERNAL_MODE_BACK)
	resized.connect(_on_resized)
	child_entered_tree.connect(func(_n): _hook.call_deferred())
	_hook.call_deferred()


func _content() -> Control:
	for c in get_children():
		if c is Control:
			return c
	return null


## Walks down wrappers to the list whose children become pages.
func _find_list(c: Control) -> Control:
	var n := c
	for i in 6:
		if n is RichTextLabel or n is GridContainer or (n is BoxContainer and (n as BoxContainer).vertical) or n is VBoxContainer:
			return n
		var only: Control = null
		var count := 0
		for ch in n.get_children():
			if ch is Control and (ch as Control).visible:
				only = ch
				count += 1
		if count != 1:
			return n
		n = only
	return n


func _hook() -> void:
	var c := _content()
	if c == null:
		return
	var l := _find_list(c)
	if l != _list:
		if _list and is_instance_valid(_list):
			if _list.child_order_changed.is_connected(_dirty):
				_list.child_order_changed.disconnect(_dirty)
		_list = l
		_hidden.clear()
		if _list:
			_list.child_order_changed.connect(_dirty)
	if c is RichTextLabel:
		var rt := c as RichTextLabel
		rt.scroll_active = false
		if not rt.finished.is_connected(_dirty):
			rt.finished.connect(_dirty)
	_dirty()


func _on_resized() -> void:
	if absf(size.y - _last_size.y) > 1.0 or absf(size.x - _last_size.x) > 1.0:
		_last_size = size
		_dirty()


var _again := false


func _dirty() -> void:
	if _pending:
		_again = true
		return
	_pending = true
	_measure.call_deferred()


func _items() -> Array:
	var out: Array = []
	if _list == null or not is_instance_valid(_list) or _list is RichTextLabel:
		return out
	for ch in _list.get_children():
		if ch is Control and (_hidden.has(ch) or (ch as Control).visible):
			out.append(ch)
	return out


func _measure() -> void:
	if not is_inside_tree() or not is_visible_in_tree():
		_pending = false   # measured again when it is shown
		_again = false
		return
	# First pass right away (before this frame is drawn) from the rows' minimum sizes, so a
	# rebuilt list never shows rows spilling past the page; a second pass a few frames later,
	# once wrapped text has its final height, fine-tunes the split.
	var c := _content()
	if c is RichTextLabel:
		(c as RichTextLabel).scroll_to_line(0)
	if c and size.y > 1.0:
		_compute(c)
	_measuring = true
	queue_sort()
	var tree := get_tree()
	for f in 3:
		await tree.process_frame
	if not is_inside_tree():
		_pending = false
		return
	_pending = false
	c = _content()
	_measuring = false
	if c == null:
		return
	_compute(c)
	if _again:
		_again = false
		_dirty()


func _compute(c: Control) -> void:
	_full_h = c.get_combined_minimum_size().y
	if c is RichTextLabel:
		_full_h = maxf(_full_h, (c as RichTextLabel).get_content_height())
	elif _list and is_instance_valid(_list):
		var items := _items()
		var sum := 0.0
		var sep := float(_list.get_theme_constant("separation")) if _list is BoxContainer else float(_list.get_theme_constant("v_separation"))
		var cols := (_list as GridContainer).columns if _list is GridContainer else 1
		var k := 0
		while k < items.size():
			var row_h := 0.0
			for j in range(k, mini(k + cols, items.size())):
				row_h = maxf(row_h, _item_h(items[j]))
			sum += row_h + (sep if k > 0 else 0.0)
			k += cols
		var overhead := maxf(0.0, c.get_combined_minimum_size().y - _list.get_combined_minimum_size().y)
		_full_h = overhead + sum
	_paginate(c)
	update_minimum_size()
	_apply()


func _avail_for_list(c: Control, with_bar: bool) -> float:
	var h := size.y
	if with_bar:
		h -= _bar.get_combined_minimum_size().y + BAR_GAP
	var overhead := 0.0
	if _list and _list != c and is_instance_valid(_list):
		overhead = maxf(0.0, _full_h - _list.size.y)
	return h - overhead


func _paginate(c: Control) -> void:
	_pages.clear()
	if size.y <= 1.0 or _full_h <= size.y + 0.5:
		_pages = []
		return
	if c is RichTextLabel:
		var rt := c as RichTextLabel
		var avail := size.y - _bar.get_combined_minimum_size().y - BAR_GAP
		var start := 0
		var top := 0.0
		var n := rt.get_line_count()
		for i in n:
			var off := float(rt.get_line_offset(i))
			var nxt: float = float(rt.get_line_offset(i + 1)) if i + 1 < n else rt.get_content_height()
			if nxt - top > avail and i > start:
				_pages.append([start, i - 1])
				start = i
				top = off
		_pages.append([start, n - 1])
		return
	var items := _items()
	if items.is_empty():
		return
	var avail := _avail_for_list(c, true)
	var cols := 1
	var sep := 0.0
	if _list is GridContainer:
		cols = maxi(1, (_list as GridContainer).columns)
		sep = float(_list.get_theme_constant("v_separation"))
	elif _list is BoxContainer:
		sep = float(_list.get_theme_constant("separation"))
	var start := 0
	var used := 0.0
	var i := 0
	while i < items.size():
		var row_end := mini(i + cols, items.size()) - 1
		var row_h := 0.0
		for k in range(i, row_end + 1):
			row_h = maxf(row_h, _item_h(items[k]))
		var add := row_h + (sep if i > start else 0.0)
		if used + add > avail and i > start:
			_pages.append([start, i - 1])
			start = i
			used = row_h
		else:
			used += add
		i = row_end + 1
	_pages.append([start, items.size() - 1])


## Real height of one row, even for text that lays itself out late.
func _item_h(it: Control) -> float:
	var h := maxf(it.get_combined_minimum_size().y, 0.0)
	if it is RichTextLabel:
		h = maxf(h, float((it as RichTextLabel).get_content_height()))
	return h


func _apply() -> void:
	var c := _content()
	if c == null:
		return
	for ch in _hidden:
		if is_instance_valid(ch):
			(ch as Control).visible = true
	_hidden.clear()
	if _pages.size() <= 1:
		_bar.visible = false
		_page = 0
		queue_sort()
		return
	if _want_last:
		_page = _pages.size() - 1
		_want_last = false
	_page = clampi(_page, 0, _pages.size() - 1)
	var rng: Array = _pages[_page]
	if c is RichTextLabel:
		(c as RichTextLabel).scroll_to_line(int(rng[0]))
	else:
		var items := _items()
		for k in items.size():
			var on: bool = k >= int(rng[0]) and k <= int(rng[1])
			var it: Control = items[k]
			if not on:
				it.visible = false
				_hidden.append(it)
	_label.text = "Page %d of %d" % [_page + 1, _pages.size()]
	_prev.disabled = _page == 0
	_next.disabled = _page >= _pages.size() - 1
	_bar.visible = true
	queue_sort()


func flip(d: int) -> void:
	if _pages.size() <= 1:
		return
	var np := clampi(_page + d, 0, _pages.size() - 1)
	if np == _page:
		return
	_page = np
	_apply()
	page_changed.emit(_page)


func _gui_input(event: InputEvent) -> void:
	_wheel(event)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _pages.size() <= 1:
		return
	if event is InputEventMouseButton and event.pressed:
		if get_global_rect().has_point(get_global_mouse_position()):
			_wheel(event)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_PAGEDOWN:
			flip(1)
		elif event.keycode == KEY_PAGEUP:
			flip(-1)


func _wheel(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			flip(1)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			flip(-1)
			get_viewport().set_input_as_handled()


func _get_minimum_size() -> Vector2:
	var c := _content()
	if c == null:
		return Vector2.ZERO
	var w := c.get_combined_minimum_size().x
	var full := _full_h if _full_h > 0.0 else c.get_combined_minimum_size().y
	var cap := 200.0
	if is_inside_tree():
		cap = get_viewport_rect().size.y * max_fraction
	cap = minf(cap, max_px)
	return Vector2(w, minf(full, cap))


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_visible_in_tree():
		_dirty()
	if what == NOTIFICATION_SORT_CHILDREN:
		var c := _content()
		if c == null:
			return
		var bar_h := 0.0
		if _bar.visible:
			bar_h = _bar.get_combined_minimum_size().y
			fit_child_in_rect(_bar, Rect2(0, size.y - bar_h, size.x, bar_h))
		if _measuring:
			fit_child_in_rect(c, Rect2(0, 0, size.x, maxf(c.get_combined_minimum_size().y, size.y)))
		else:
			var h := size.y - (bar_h + BAR_GAP if _bar.visible else 0.0)
			fit_child_in_rect(c, Rect2(0, 0, size.x, maxf(h, minf(c.get_combined_minimum_size().y, h))))
			if c is RichTextLabel:
				var rt := c as RichTextLabel
				rt.fit_content = false
				rt.size = Vector2(size.x, h)
