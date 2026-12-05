extends PanelContainer
## Pick a gift from your bag for an NPC. Shows how they feel about you first.

var npc_id := ""


func _ready() -> void:
	custom_minimum_size = Vector2(560, 0)
	var v := UiKit.vbox(8)
	add_child(v)
	var life := get_node_or_null("/root/Life")
	var who: String = life.relationships.display_name(npc_id) if life else npc_id
	v.add_child(UiKit.header("Give %s a gift" % who))
	if life:
		v.add_child(UiKit.label("%s  ·  friendship %d  ·  romance %d" % [str(life.relationships.tier(npc_id)).replace("_", " ").capitalize(),
			int(life.relationships.friendship(npc_id)), int(life.relationships.romance(npc_id))], 17, UiKit.MUTED))
	for id in Inventory.gift_options():
		var gid: String = id
		var tags: Array = Inventory.def(gid).get("tags", [])
		var b := UiKit.button("%s%s" % [Inventory.item_name(gid), "  (romantic)" if "romantic" in tags else ""], func():
			var res: Dictionary = Inventory.give_gift(npc_id, gid)
			UI.notify(str(res.get("message", res.get("reason", ""))))
			UI.close_panel(self))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		v.add_child(b)
	v.add_child(UiKit.button("Never mind", func(): UI.close_panel(self)))
	await get_tree().process_frame
	UI.center(self)


func on_back() -> void:
	UI.close_panel(self)
