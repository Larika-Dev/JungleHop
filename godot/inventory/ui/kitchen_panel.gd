extends PanelContainer
## Kitchen: recipes you can cook from your bag and home storage. Cooking takes game time,
## trains the cooking skill and makes servings (leftovers go in the fridge).

var _list: VBoxContainer
var _msg: Label


func _ready() -> void:
	custom_minimum_size = Vector2(900, 660)
	var v := UiKit.vbox(10)
	add_child(v)
	var head := UiKit.hbox()
	v.add_child(head)
	head.add_child(UiKit.header("Kitchen", "HeaderMedium"))
	head.add_child(UiKit.spacer())
	var life := get_node_or_null("/root/Life")
	head.add_child(UiKit.label("Cooking level %d" % (life.skills.level("cooking") if life else 0), 20, UiKit.MUTED))
	head.add_child(UiKit.button("Close", func(): UI.close_panel(self)))
	_msg = UiKit.label("Ingredients come from your bag and your fridge. Buy groceries at a Mercantile, or order online.", 18, UiKit.MUTED)
	v.add_child(_msg)
	_list = UiKit.vbox(4)
	v.add_child(UiKit.scroll(_list, Vector2(0, 520)))
	_rebuild()
	await get_tree().process_frame
	UI.center(self)


func on_back() -> void:
	UI.close_panel(self)


func _rebuild() -> void:
	UiKit.clear(_list)
	var rows: Array = Inventory.recipe_status()
	rows.sort_custom(func(a, b): return int(a.ok) > int(b.ok))
	for st in rows:
		var r: Dictionary = st.recipe
		var row := UiKit.hbox(8)
		var nb := UiKit.vbox(0)
		nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nb.add_child(UiKit.label("%s  ·  %d min  ·  %d serving%s" % [r.name, int(r.minutes), int(r.servings), "s" if int(r.servings) > 1 else ""], 20))
		var ings: Array = []
		for ing in r.ingredients:
			var have := Inventory.count(str(ing)) + Inventory.count(str(ing), Inventory.home_storage_id())
			ings.append("%s %s" % [Inventory.item_name(str(ing)), "✓" if have >= int(r.ingredients[ing]) else "✗"])
		nb.add_child(UiKit.label(", ".join(ings) + ("" if st.ok else "   —  " + str(st.reason)), 15, UiKit.MUTED if st.ok else UiKit.RED))
		row.add_child(nb)
		var rid := str(r.id)
		row.add_child(UiKit.button("Cook", func():
			var res: Dictionary = Inventory.cook(rid)
			_msg.text = str(res.get("message", res.get("reason", "")))
			_rebuild(), not st.ok, str(st.reason)))
		_list.add_child(UiKit.card(row))
