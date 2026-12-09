class_name UiAudit
extends RefCounted
## Finds broken UI on whatever is on screen right now:
##  - scroll:    a visible scrollbar anywhere (ScrollContainer, ItemList, Tree, TextEdit, RichTextLabel)
##  - cut:       text that is clipped, cut with an ellipsis, or has more lines than fit
##  - squashed:  wrapped text so narrow it breaks every few letters
##  - offscreen: text that is partly outside the window
##  - overflow:  text that sticks out of its panel or a clipping parent
##  - overlap:   two pieces of text drawn over each other
## Returns one line per problem, prefixed with the kind.


static var checked := 0


static func audit(root: Node) -> Array[String]:
	var out: Array[String] = []
	var texts: Array = []   # [Control, Rect2, layer_key]
	_walk(root, out, texts)
	checked = texts.size()
	_overlaps(texts, out)
	return out


static func _layer_key(c: CanvasItem) -> String:
	var n: Node = c
	while n:
		if n is CanvasLayer:
			return str(n.get_instance_id())
		n = n.get_parent()
	return "root"


static func _visible(c: CanvasItem) -> bool:
	if not c.is_visible_in_tree():
		return false
	var n: Node = c
	while n and n is CanvasItem:
		if (n as CanvasItem).modulate.a < 0.05 or (n as CanvasItem).self_modulate.a < 0.05 and n == c:
			return false
		n = n.get_parent()
	return true


static func _path(c: Node) -> String:
	var bits: Array[String] = []
	var n := c
	var i := 0
	while n and i < 5:
		var s := n.get_class()
		if n is Label or n is Button:
			s += "'" + str(n.text).replace("\n", " ").left(28) + "'"
		elif n.name and not str(n.name).begins_with("@"):
			s = str(n.name)
		bits.push_front(s)
		n = n.get_parent()
		i += 1
	return "/".join(bits)


static func _walk(n: Node, out: Array[String], texts: Array) -> void:
	if n is CanvasItem and not (n as CanvasItem).visible:
		return
	if n is CanvasLayer and not (n as CanvasLayer).visible:
		return
	if n is Control and _visible(n):
		_check(n as Control, out, texts)
	for ch in n.get_children(n is Pager):
		_walk(ch, out, texts)


static func _vp_rect(c: Control) -> Rect2:
	return c.get_viewport_rect()


static func _text_width(c: Control, text: String) -> float:
	var f: Font = c.get_theme_font("font")
	var fs: int = c.get_theme_font_size("font_size")
	var w := 0.0
	for line in text.split("\n"):
		w = maxf(w, f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	return w


static func _label_text_rect(l: Label) -> Rect2:
	var r := l.get_global_rect()
	var t := l.text
	if l.uppercase:
		t = t.to_upper()
	var tw := minf(r.size.x, _text_width(l, t))
	if l.autowrap_mode != TextServer.AUTOWRAP_OFF:
		tw = r.size.x if l.get_line_count() > 1 else tw
	var lh := float(l.get_line_height()) * l.get_visible_line_count() + l.get_theme_constant("line_spacing") * maxi(0, l.get_visible_line_count() - 1)
	lh = minf(lh, r.size.y)
	var x := r.position.x
	if l.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
		x += (r.size.x - tw) * 0.5
	elif l.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
		x += r.size.x - tw
	var y := r.position.y
	if l.vertical_alignment == VERTICAL_ALIGNMENT_CENTER:
		y += (r.size.y - lh) * 0.5
	elif l.vertical_alignment == VERTICAL_ALIGNMENT_BOTTOM:
		y += r.size.y - lh
	return Rect2(x, y, tw, lh)


static func _check(c: Control, out: Array[String], texts: Array) -> void:
	if c is Pager:
		var pg := c as Pager
		var pr := pg.get_global_rect()
		var limit := pg._bar.get_global_rect().position.y if pg._bar.visible else pr.end.y
		for it in pg._items():
			if (it as Control).visible and (it as Control).get_global_rect().end.y > limit + 1.0:
				out.append("cut: row %s runs past the bottom of its list (%d > %d)" % [_path(it), (it as Control).get_global_rect().end.y, limit])
				break
	# Scrollbars.
	if c is ScrollContainer:
		var sc := c as ScrollContainer
		if sc.get_v_scroll_bar().visible or sc.get_h_scroll_bar().visible:
			out.append("scroll: " + _path(c))
	elif c is ItemList or c is Tree or c is TextEdit or c is RichTextLabel:
		for ch in c.get_children(true):
			if ch is ScrollBar and (ch as ScrollBar).visible and (ch as ScrollBar).max_value > (ch as ScrollBar).page + 0.5:
				out.append("scroll: " + _path(c))
				break
	var text_rect := Rect2()
	var has_text := false
	if c is Label:
		var l := c as Label
		if l.text.strip_edges() == "":
			return
		has_text = true
		var t := l.text.to_upper() if l.uppercase else l.text
		if l.autowrap_mode == TextServer.AUTOWRAP_OFF:
			var need := _text_width(l, t)
			if need > l.size.x + 1.5:
				out.append("cut: %s needs %d px, has %d" % [_path(l), need, l.size.x])
		else:
			if l.get_line_count() > l.get_visible_line_count():
				out.append("cut: %s shows %d of %d lines" % [_path(l), l.get_visible_line_count(), l.get_line_count()])
			var fs: int = l.get_theme_font_size("font_size")
			if l.get_line_count() > 1 and l.size.x < fs * 4.0:
				out.append("squashed: %s is %d px wide, %d lines" % [_path(l), l.size.x, l.get_line_count()])
			else:
				# A wrapped label that breaks inside words.
				var words := t.split(" ", false)
				var longest := 0.0
				for w in words:
					longest = maxf(longest, _text_width(l, w))
				if longest > l.size.x + 1.5:
					out.append("cut: %s word wider than label (%d > %d)" % [_path(l), longest, l.size.x])
		text_rect = _label_text_rect(l)
	elif c is Button:
		var b := c as Button
		if b.text.strip_edges() == "":
			return
		has_text = true
		var sb: StyleBox = b.get_theme_stylebox("normal")
		var pad := sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT) if sb else 0.0
		var icon_w := 0.0
		if b.icon:
			icon_w = b.icon.get_width() + b.get_theme_constant("h_separation")
		var bt := b.text.to_upper() if b is Button and b.get_meta("upper", false) else b.text
		var need := _text_width(b, bt) + pad + icon_w
		if b.autowrap_mode != TextServer.AUTOWRAP_OFF:
			need = 0.0
			for w in bt.split(" ", false):
				need = maxf(need, _text_width(b, w) + pad + icon_w)
		if need > b.size.x + 1.5:
			out.append("cut: %s needs %d px, has %d" % [_path(b), need, b.size.x])
		var r := b.get_global_rect()
		text_rect = r.grow(-3)
	elif c is RichTextLabel:
		var rt := c as RichTextLabel
		if rt.get_parsed_text().strip_edges() == "":
			return
		has_text = true
		if rt.get_content_height() > rt.size.y + 2 and not rt.fit_content:
			out.append("cut: %s content %d px tall, box %d" % [_path(rt), rt.get_content_height(), rt.size.y])
		text_rect = rt.get_global_rect()
		text_rect.size.y = minf(text_rect.size.y, rt.get_content_height())
	elif c is LineEdit:
		var le := c as LineEdit
		if le.text != "" and _text_width(le, le.text) > le.size.x - 8:
			out.append("cut: %s text wider than field" % _path(le))
		return
	if not has_text:
		return
	# Inside the window?
	var vp := _vp_rect(c)
	var gr := text_rect
	if not vp.grow(1.0).encloses(gr):
		out.append("offscreen: %s at %s (window %s)" % [_path(c), gr, vp.size])
	# Inside every clipping parent and every panel around it?
	var p: Node = c.get_parent()
	while p and p is Control:
		var pc := p as Control
		if pc.clip_contents or pc is PanelContainer or pc is Panel or pc is ScrollContainer:
			var pr := pc.get_global_rect().grow(1.5)
			if not pr.encloses(gr):
				out.append("overflow: %s sticks out of %s" % [_path(c), _path(pc)])
				break
		p = p.get_parent()
	texts.append([c, gr, _layer_key(c)])


static func _overlaps(texts: Array, out: Array[String]) -> void:
	for i in texts.size():
		var a: Control = texts[i][0]
		var ra: Rect2 = texts[i][1]
		for j in range(i + 1, texts.size()):
			var b: Control = texts[j][0]
			if a.is_ancestor_of(b) or b.is_ancestor_of(a):
				continue
			var rb: Rect2 = texts[j][1]
			var inter := ra.intersection(rb)
			if inter.get_area() <= 0.0:
				continue
			var small := minf(ra.get_area(), rb.get_area())
			if small > 0 and inter.get_area() / small > 0.08 and inter.size.x > 3 and inter.size.y > 3:
				out.append("overlap: %s over %s" % [_path(a), _path(b)])
