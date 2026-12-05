extends PanelContainer
## Bag and home storage (I). Eat, drink, read, use, store, take, drop; see weight,
## freshness and conditions. At home the fridge/closet column appears next to the bag.
## Embeddable: set `embedded = true` before adding it to another container (pause menu).

var start_tab := ""
var embedded := false
var _body: HBoxContainer
var _info: Label
var _filter := "all"


func _ready() -> void:
	if not embedded:
		custom_minimum_size = Vector2(1120, 700)
	var v := UiKit.vbox(10)
	add_child(v)
	var head := UiKit.hbox()
	v.add_child(head)
	head.add_child(UiKit.header("Inventory", "HeaderMedium"))
	head.add_child(UiKit.spacer())
	for f in [["all", "All"], ["food", "Food & drink"], ["ingredient", "Groceries"], ["belonging", "Belongings"]]:
		var key: String = f[0]
		var b := UiKit.button(f[1], func(): _filter = key; _rebuild())
		b.toggle_mode = true
		b.button_pressed = _filter == key
		head.add_child(b)
	head.add_child(UiKit.button("Clothes", func(): _go(Inventory.open_wardrobe)))
	head.add_child(UiKit.button("Cook", func(): _go(Inventory.open_kitchen), not Inventory.has_kitchen(), "Cook at home"))
	if not embedded:
		head.add_child(UiKit.button("Close", func(): UI.close_panel(self)))
	_info = UiKit.label("", 18, UiKit.MUTED)
	v.add_child(_info)
	_body = UiKit.hbox(16)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_body)
	Inventory.changed.connect(_rebuild)
	_rebuild()
	if not embedded:
		await get_tree().process_frame
		UI.center(self)


func _exit_tree() -> void:
	if Inventory.changed.is_connected(_rebuild):
		Inventory.changed.disconnect(_rebuild)


func _go(fn: Callable) -> void:
	if not embedded:
		UI.close_panel(self)
	else:
		UI.close_all()
	fn.call_deferred()


func on_back() -> void:
	UI.close_panel(self)


func _rebuild() -> void:
	if not is_inside_tree():
		return
	UiKit.clear(_body)
	var st := Inventory.status_lines()
	var worn := "Wearing: %s (%s)" % [", ".join(Inventory.worn_items().map(func(w): return Inventory.clothing_label(w))), Inventory.dress_word()]
	_info.text = worn + ("    ·    " + ", ".join(st) if not st.is_empty() else "")
	_body.add_child(_column("Your bag", "carried"))
	if Inventory.is_at_home():
		_body.add_child(_column("At home (fridge, pantry, shelves)", Inventory.home_storage_id()))
	else:
		var c := UiKit.vbox()
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.add_child(UiKit.header("At home"))
		var n := 0
		for e in Inventory.storage():
			n += int(e.qty)
		c.add_child(UiKit.label("%d items in storage. Go home to use them." % n, 0, UiKit.MUTED))
		if not Inventory.deliveries.is_empty():
			c.add_child(UiKit.label("%d online order(s) on the way." % Inventory.deliveries.size(), 0, UiKit.GOLD))
		_body.add_child(c)


func _column(title: String, where: String) -> Control:
	var col := UiKit.vbox(6)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var h := UiKit.hbox()
	h.add_child(UiKit.header(title))
	h.add_child(UiKit.spacer())
	if where == "carried":
		var kg := Inventory.carry_kg()
		var cap := Inventory.capacity_kg()
		h.add_child(UiKit.label("%.1f / %.0f kg" % [kg, cap], 18, UiKit.RED if kg > cap else UiKit.MUTED))
		h.add_child(UiKit.bar(kg, cap, UiKit.RED if kg > cap * 0.9 else Color("#80B4D9"), 120))
	var spoiled := 0
	for e in Inventory._list(where):
		if Inventory.is_spoiled(e):
			spoiled += int(e.qty)
	if spoiled > 0:
		h.add_child(UiKit.button("Toss spoiled (%d)" % spoiled, func(): Inventory.discard_spoiled(where)))
	col.add_child(h)
	var list := UiKit.vbox(4)
	var entries: Array = Inventory._list(where)
	var shown := 0
	for i in entries.size():
		var e: Dictionary = entries[i]
		var d := Inventory.def(str(e.id))
		var cat := str(d.get("cat", ""))
		if _filter == "food" and not (cat in ["food", "drink"]):
			continue
		if _filter != "all" and _filter != "food" and cat != _filter:
			continue
		list.add_child(_row(i, e, where))
		shown += 1
	if shown == 0:
		list.add_child(UiKit.label("Nothing here.", 0, UiKit.MUTED))
	col.add_child(UiKit.scroll(list, Vector2(0, 420)))
	return col


func _row(i: int, e: Dictionary, where: String) -> Control:
	var id := str(e.id)
	var d := Inventory.def(id)
	var r := UiKit.hbox(6)
	var name_box := UiKit.vbox(0)
	name_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var t := Inventory.item_name(id) + ("  ×%d" % int(e.qty) if int(e.qty) > 1 else "")
	name_box.add_child(UiKit.label(t, 20))
	var sub: Array = []
	var fr := Inventory.freshness_text(e)
	if fr != "":
		sub.append(fr)
	var u: Dictionary = d.get("use", {})
	var fx: Array = []
	for n in u.get("needs", {}):
		var val := float(u.needs[n])
		if absf(val) >= 1.0:
			fx.append("%s %+d" % [str(n).capitalize(), int(val)])
	for s in u.get("skills", {}):
		fx.append("%s skill" % str(s).capitalize())
	if not fx.is_empty():
		sub.append(", ".join(fx))
	if float(d.get("gift", 0)) > 0.0:
		sub.append("giftable")
	var sl := UiKit.label("  ·  ".join(sub), 15, UiKit.RED if fr == "Spoiled" else UiKit.MUTED)
	name_box.add_child(sl)
	r.add_child(name_box)
	if d.has("use"):
		var verb: String = {"food": "Eat", "drink": "Drink", "ingredient": "Eat", "care": "Use"}.get(str(d.cat), "Use")
		if "book" in d.get("tags", []):
			verb = "Read"
		var why := Inventory.can_use(id)
		r.add_child(UiKit.button(verb, func(): _use(id, where), why != "", why))
	if Inventory.is_at_home():
		if where == "carried":
			r.add_child(UiKit.button("Store", func(): Inventory.move(i, int(e.qty), "carried", Inventory.home_storage_id())))
		else:
			r.add_child(UiKit.button("Take", func():
				if Inventory.move(i, 1, where, "carried") == 0:
					UI.notify("Your bag is full.")))
	if not d.get("no_drop", false):
		r.add_child(UiKit.button("Drop", func(): Inventory.drop(i, 1, where)))
	return UiKit.card(r)


func _use(id: String, where: String) -> void:
	var res: Dictionary = Inventory.use(id, where)
	UI.notify(str(res.get("message", res.get("reason", ""))))
