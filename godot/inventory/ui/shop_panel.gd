extends PanelContainer
## A store's shelves and checkout. Browse by aisle, pick colors for clothes, try clothes on
## in the fitting room, fill a cart, then pay cash or card (or have it delivered home).
## Prices come from Inventory.price_at (each store has its own price level).

var store: Dictionary = {}
var _cart: Array = []   # [{id, qty, color}]
var _aisle := ""
var _shelf: VBoxContainer
var _cart_box: VBoxContainer
var _total: Label
var _funds: Label
var _msg: Label
var _aisles: HBoxContainer
var _colors: Dictionary = {}   # item id -> picked color
var _preview_id := ""


func _ready() -> void:
	custom_minimum_size = Vector2(1180, 720)
	var v := UiKit.vbox(10)
	add_child(v)
	var head := UiKit.hbox()
	v.add_child(head)
	var tb := UiKit.vbox(0)
	tb.add_child(UiKit.header(str(store.get("name", "Store")), "HeaderMedium"))
	var level := float(store.get("price_mult", 1.0))
	var dollars := "$" if level < 0.95 else ("$$" if level < 1.2 else "$$$")
	tb.add_child(UiKit.label("%s  ·  %s  ·  prices %s" % [str(store.get("label", "")), Inventory.hours_text(store), dollars], 18, UiKit.MUTED))
	head.add_child(tb)
	head.add_child(UiKit.spacer())
	head.add_child(UiKit.button("Leave", func(): on_back()))
	_aisles = UiKit.hbox(6)
	v.add_child(_aisles)
	var body := UiKit.hbox(18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	_shelf = UiKit.vbox(4)
	var sc := UiKit.scroll(_shelf, Vector2(700, 520))
	sc.size_flags_stretch_ratio = 1.8
	body.add_child(sc)
	var right := UiKit.vbox(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(right)
	right.add_child(UiKit.header("Cart"))
	_cart_box = UiKit.vbox(4)
	right.add_child(UiKit.scroll(_cart_box, Vector2(0, 280)))
	_total = UiKit.label("", 24)
	right.add_child(_total)
	_funds = UiKit.label("", 17, UiKit.MUTED)
	right.add_child(_funds)
	var online: bool = str(store.get("profile", "")) == "online"
	if online:
		right.add_child(UiKit.button("Pay by card, deliver home", func(): _checkout("card", true)))
	else:
		right.add_child(UiKit.button("Pay cash", func(): _checkout("cash", false)))
		right.add_child(UiKit.button("Pay by debit card", func(): _checkout("card", false)))
		right.add_child(UiKit.button("Pay by card, deliver to my home", func(): _checkout("card", true)))
	_msg = UiKit.label("", 18, UiKit.GOLD)
	right.add_child(_msg)
	_build_aisles()
	_refresh_cart()
	await get_tree().process_frame
	UI.center(self)


func on_back() -> void:
	Inventory.end_preview()
	UI.close_panel(self)


func _exit_tree() -> void:
	Inventory.end_preview()


func _build_aisles() -> void:
	var cats: Array = []
	for id in Inventory.stock(store):
		var c := str(Inventory.def(id).get("cat", ""))
		if c == "clothing":
			c = "clothing:" + Inventory.slot_of(id)
		if not (c in cats):
			cats.append(c)
	if _aisle == "" and not cats.is_empty():
		_aisle = cats[0]
	UiKit.clear(_aisles)
	for c in cats:
		var key: String = c
		var label: String = Inventory.CATEGORY_NAMES.get(key, "")
		if key.begins_with("clothing:"):
			label = Inventory.SLOT_NAMES.get(key.substr(9), "Clothing") + "s"
		var b := UiKit.button(label, func(): _aisle = key; _build_aisles())
		b.toggle_mode = true
		b.button_pressed = key == _aisle
		_aisles.add_child(b)
	_fill_shelf()


func _fill_shelf() -> void:
	UiKit.clear(_shelf)
	var fitting: bool = store.get("fitting_room", false)
	for id in Inventory.stock(store):
		var d := Inventory.def(id)
		var c := str(d.get("cat", ""))
		if c == "clothing":
			c = "clothing:" + Inventory.slot_of(id)
		if c != _aisle:
			continue
		var r := UiKit.hbox(8)
		var nb := UiKit.vbox(0)
		nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nb.add_child(UiKit.label(Inventory.item_name(id), 20))
		nb.add_child(UiKit.label(_describe(d), 15, UiKit.MUTED))
		r.add_child(nb)
		if d.has("clothing"):
			var cols: Array = d.clothing.get("colors", [0])
			if not _colors.has(id):
				_colors[id] = int(cols[0])
			var sw := UiKit.hbox(2)
			for ci in cols:
				var col: int = int(ci)
				var b := Button.new()
				b.custom_minimum_size = Vector2(26, 26)
				var sb := StyleBoxFlat.new()
				sb.bg_color = UiKit.cloth_color(col)
				sb.set_corner_radius_all(13)
				if int(_colors[id]) == col:
					sb.border_color = Color.WHITE
					sb.set_border_width_all(3)
				for st in ["normal", "hover", "pressed", "focus"]:
					b.add_theme_stylebox_override(st, sb)
				b.tooltip_text = Inventory._cloth_names()[col]
				b.pressed.connect(func(): _colors[id] = col; _fill_shelf())
				sw.add_child(b)
			r.add_child(sw)
			if fitting:
				r.add_child(UiKit.button("Try on", func(): _try_on(id)))
		var price := Inventory.price_at(store, id)
		r.add_child(UiKit.label(UiKit.money(price), 20, UiKit.GREEN))
		var age_block: bool = d.get("age21", false) and Inventory._player_age() < 21
		r.add_child(UiKit.button("Add", func(): _add(id), age_block, "21+ only" if age_block else ""))
		if price <= 60.0 and str(store.get("profile", "")) != "online":
			r.add_child(UiKit.button("Pocket it", func(): _steal(id), false, "Shoplifting is a crime. Witnesses call the police."))
		_shelf.add_child(UiKit.card(r))


func _describe(d: Dictionary) -> String:
	var bits: Array = []
	if d.has("clothing"):
		var c: Dictionary = d.clothing
		bits.append("quality %d/10" % int(round(float(c.quality) * 10.0)))
		bits.append(["very casual", "casual", "smart casual", "business", "formal"][clampi(int(float(c.formality) * 4.99), 0, 4)])
		if int(c.get("warmth", 0)) > 0:
			bits.append("warm %d" % int(c.warmth))
	var u: Dictionary = d.get("use", {})
	for n in u.get("needs", {}):
		if absf(float(u.needs[n])) >= 1.0:
			bits.append("%s %+d" % [str(n).capitalize(), int(u.needs[n])])
	if d.get("exp_days") != null:
		bits.append("keeps %d days" % int(d.exp_days))
	if d.has("carry_bonus_kg"):
		bits.append("+%d kg carrying" % int(d.carry_bonus_kg))
	if d.get("needs_kitchen", false):
		bits.append("cook at home")
	if "ingredient" in d.get("tags", []):
		bits.append("for cooking")
	if d.get("age21", false):
		bits.append("21+")
	bits.append("%.1f kg" % float(d.get("kg", 0.3)))
	return "  ·  ".join(bits)


func _add(id: String) -> void:
	var color := int(_colors.get(id, -1))
	for l in _cart:
		if str(l.id) == id and int(l.color) == color:
			l.qty = int(l.qty) + 1
			_refresh_cart()
			return
	_cart.append({"id": id, "qty": 1, "color": color})
	_refresh_cart()


func _refresh_cart() -> void:
	UiKit.clear(_cart_box)
	var total := 0.0
	var kg := 0.0
	for i in _cart.size():
		var l: Dictionary = _cart[i]
		var id := str(l.id)
		var price := Inventory.price_at(store, id) * int(l.qty)
		total += price
		if not Inventory.def(id).has("clothing"):
			kg += float(Inventory.def(id).get("kg", 0.3)) * int(l.qty)
		var r := UiKit.hbox(6)
		var name := Inventory.item_name(id)
		if Inventory.def(id).has("clothing"):
			name = Inventory._cloth_names()[int(l.color)] + " " + name.to_lower()
		var nl := UiKit.label("%s ×%d" % [name, int(l.qty)], 18)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(nl)
		r.add_child(UiKit.label(UiKit.money(price), 18, UiKit.GREEN))
		var idx := i
		r.add_child(UiKit.button("−", func():
			_cart[idx].qty = int(_cart[idx].qty) - 1
			if int(_cart[idx].qty) <= 0:
				_cart.remove_at(idx)
			_refresh_cart()))
		_cart_box.add_child(r)
	if _cart.is_empty():
		_cart_box.add_child(UiKit.label("Empty.", 0, UiKit.MUTED))
	_total.text = "Total  " + UiKit.money(total)
	var fits := Inventory.carry_kg() + kg <= Inventory.capacity_kg() + 0.001
	_funds.text = "Cash %s  ·  Card %s  ·  bag %.1f / %.0f kg%s" % [UiKit.money(Inventory.funds("cash")),
		UiKit.money(Inventory.funds("card")), Inventory.carry_kg() + kg, Inventory.capacity_kg(), "" if fits else "  (too heavy, deliver home)"]


func _checkout(method: String, deliver: bool) -> void:
	Inventory.end_preview()
	_preview_id = ""
	var res: Dictionary = Inventory.buy(store, _cart, method, deliver)
	if res.get("ok", false):
		_cart.clear()
		_msg.text = str(res.message)
		UI.notify(str(res.message))
		var life := get_node_or_null("/root/Life")
		if life:
			life.clock.advance_minutes(3)
	else:
		_msg.text = str(res.get("reason", "Couldn't pay."))
	_refresh_cart()


func _try_on(id: String) -> void:
	var r: Dictionary = Inventory.preview(id, int(_colors.get(id, -1)))
	_preview_id = id
	if r.is_empty():
		return
	var dq := (float(r.quality) - float(r.quality_before)) * 10.0
	_msg.text = "In the mirror: %s. Style %s%.1f, now %s. Switch to third person (C) to see it." % [
		Inventory.item_name(id).to_lower(), "+" if dq >= 0.0 else "", dq, str(r.dress)]


func _steal(id: String) -> void:
	Inventory.end_preview()
	var res: Dictionary = Inventory.shoplift(store, id)
	_msg.text = str(res.get("message", res.get("reason", "")))
	if res.get("caught", false):
		UI.notify(_msg.text)
		on_back()
