extends PanelContainer
## Wardrobe: what you wear in each slot, everything you own, saved outfits.
## Changing is allowed at home or in a clothing store with a fitting room.

var embedded := false
var _slots: VBoxContainer
var _owned: VBoxContainer
var _outfits: VBoxContainer
var _stats: Label
var _slot := "top"
var _name: LineEdit


func _ready() -> void:
	if not embedded:
		custom_minimum_size = Vector2(1120, 700)
	var v := UiKit.vbox(10)
	add_child(v)
	var head := UiKit.hbox()
	v.add_child(head)
	head.add_child(UiKit.header("Wardrobe", "HeaderMedium"))
	head.add_child(UiKit.spacer())
	if not embedded:
		head.add_child(UiKit.button("Done", func(): UI.close_panel(self)))
	_stats = UiKit.label("", 18, UiKit.MUTED)
	v.add_child(_stats)
	var body := UiKit.hbox(18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	_slots = UiKit.vbox(6)
	_slots.custom_minimum_size.x = 330
	body.add_child(_slots)
	_owned = UiKit.vbox(4)
	body.add_child(UiKit.scroll(_owned, Vector2(420, 520)))
	var right := UiKit.vbox(6)
	right.custom_minimum_size.x = 280
	body.add_child(right)
	right.add_child(UiKit.header("Saved outfits"))
	_outfits = UiKit.vbox(4)
	right.add_child(_outfits)
	_name = LineEdit.new()
	_name.placeholder_text = "Outfit name (Work, Gym, Date...)"
	right.add_child(_name)
	right.add_child(UiKit.button("Save what I'm wearing", func():
		if not Inventory.save_outfit(_name.text.strip_edges()):
			UI.notify("You can keep %d outfits." % Inventory.MAX_OUTFITS)
		_name.text = ""))
	Inventory.changed.connect(_rebuild)
	_rebuild()
	if not embedded:
		await get_tree().process_frame
		UI.center(self)


func _exit_tree() -> void:
	if Inventory.changed.is_connected(_rebuild):
		Inventory.changed.disconnect(_rebuild)


func on_back() -> void:
	UI.close_panel(self)


func _rebuild() -> void:
	if not is_inside_tree():
		return
	var why := Inventory.can_change_clothes()
	var life := get_node_or_null("/root/Life")
	var style: float = life.body.style_bonus() if life and life.body.has_method("style_bonus") else 0.0
	_stats.text = "Style %d/10  ·  %s  ·  warmth %d  ·  attractiveness bonus +%.1f%s" % [
		int(round(Inventory.outfit_quality() * 10.0)), Inventory.dress_word(), Inventory.outfit_warmth(), style,
		"" if why == "" else "    (" + why + ")"]
	UiKit.clear(_slots)
	_slots.add_child(UiKit.header("Wearing"))
	for s in Inventory.SLOTS:
		var key: String = s
		var w := Inventory.clothing(int(Inventory.worn.get(s, -1)))
		var r := UiKit.hbox(6)
		var b := UiKit.button("%s: %s" % [Inventory.SLOT_NAMES[s], Inventory.clothing_label(w) if not w.is_empty() else "nothing"],
			func(): _slot = key; _rebuild())
		b.toggle_mode = true
		b.button_pressed = key == _slot
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if not w.is_empty():
			r.add_child(UiKit.swatch(UiKit.cloth_color(int(w.color))))
		r.add_child(b)
		if not w.is_empty() and s in ["outer", "accessory"]:
			r.add_child(UiKit.button("Off", func(): Inventory.take_off(key), why != ""))
		_slots.add_child(r)
	UiKit.clear(_owned)
	_owned.add_child(UiKit.header("Your %ss" % Inventory.SLOT_NAMES[_slot].to_lower()))
	var any := false
	for w in Inventory.wardrobe:
		if Inventory.slot_of(str(w.id)) != _slot:
			continue
		any = true
		var uid := int(w.uid)
		var c: Dictionary = Inventory.def(str(w.id)).get("clothing", {})
		var r := UiKit.hbox(6)
		r.add_child(UiKit.swatch(UiKit.cloth_color(int(w.color))))
		var nl := UiKit.label("%s  (quality %d, %s)" % [Inventory.clothing_label(w), int(round(float(c.get("quality", 0)) * 10)),
			["very casual", "casual", "smart casual", "business", "formal"][clampi(int(float(c.get("formality", 0)) * 4.99), 0, 4)]], 18)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(nl)
		var wearing := int(Inventory.worn.get(_slot, -1)) == uid
		if wearing:
			r.add_child(UiKit.label("wearing", 16, UiKit.GREEN))
		else:
			r.add_child(UiKit.button("Wear", func(): Inventory.wear(uid), why != "", why))
			r.add_child(UiKit.button("Donate", func(): Inventory.discard_clothing(uid)))
		_owned.add_child(UiKit.card(r))
	if not any:
		_owned.add_child(UiKit.label("You don't own any. Clothing stores sell them.", 0, UiKit.MUTED))
	UiKit.clear(_outfits)
	for i in Inventory.outfits.size():
		var idx := i
		var r := UiKit.hbox(4)
		var b := UiKit.button(str(Inventory.outfits[i].name), func(): Inventory.wear_outfit(idx), why != "", why)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(b)
		r.add_child(UiKit.button("×", func(): Inventory.delete_outfit(idx)))
		_outfits.add_child(r)
