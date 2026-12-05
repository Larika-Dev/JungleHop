extends PanelContainer
## Online furniture store (Mountside Home Goods). Pieces are delivered to the storage of the home
## you're in; place them with Decorate. Prices depend on the kind of piece and its size.

const K := preload("res://economy/ui/ui_kit.gd")
const HOME_CATEGORIES := ["Seating", "Storage", "Tables", "Desks", "Beds", "Kitchen", "Accessories", "Bathroom", "Lighting"]
const CATEGORY_BASE := {"Seating": 180.0, "Storage": 220.0, "Tables": 200.0, "Desks": 260.0, "Beds": 520.0,
	"Kitchen": 340.0, "Accessories": 60.0, "Bathroom": 160.0, "Lighting": 90.0}

var prop: Node
var bank: Node
var pid := ""
var _cat := "Seating"
var _list: VBoxContainer
var _status: Label


static func price_of(def: Dictionary) -> float:
	var sz: Array = def.get("size_m", [1, 1, 1])
	var vol := float(sz[0]) * float(sz[1]) * float(sz[2])
	var base: float = CATEGORY_BASE.get(str(def.get("category", "")), 250.0)
	return round((base + vol * 140.0) / 5.0) * 5.0 - 0.01


func _ready() -> void:
	prop = get_node("/root/Property")
	bank = get_node("/root/Bank")
	pid = prop.player_holding()
	if pid == "":
		pid = prop.home_pid
	custom_minimum_size = Vector2(820, 640)
	var outer := K.vbox(self, 10)
	var top := K.hbox(outer)
	var t := K.header(top, "Mountside Home Goods  ·  free delivery")
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	K.button(top, "Close (Esc)", func(): K.close_owner(self))
	_status = K.label(outer, "Delivered to: %s" % prop.get_unit(pid).get("name", "nowhere (you need a home)"), 15, K.MUTED)
	var nav := K.hbox(outer, 6)
	for c in HOME_CATEGORIES:
		var cat: String = c
		K.button(nav, cat, func():
			_cat = cat
			_fill())
	_list = K.scroll(outer, 420)
	_fill()


func _fill() -> void:
	K.clear(_list)
	var fm := get_node_or_null("/root/Furniture")
	if fm == null:
		K.label(_list, "The store is closed.")
		return
	var ids: Array = fm.models.keys()
	ids.sort()
	for id in ids:
		var def: Dictionary = fm.models[id]
		if str(def.get("category", "")) != _cat:
			continue
		var r := K.hbox(_list)
		var sz: Array = def.get("size_m", [1, 1, 1])
		var l := K.label(r, "%s   (%d × %d × %d cm)" % [def.name, int(float(sz[0]) * 100), int(float(sz[2]) * 100), int(float(sz[1]) * 100)])
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var price := price_of(def)
		K.label(r, bank.fmt(price), 0, K.GREEN)
		var mid := int(id)
		K.button(r, "Buy", func(): _buy(mid, price), "" if pid != "" else "No home")


func _buy(model_id: int, price: float) -> void:
	if not prop.holdings.has(pid):
		return
	var name := str(get_node("/root/Furniture").model(model_id).get("name", "Furniture"))
	if not bank.charge(price, "Mountside Home Goods: %s" % name, "shopping", "debit") and not bank.charge(price, "Mountside Home Goods: %s" % name, "shopping", "checking"):
		_status.text = "Card declined: not enough in checking."
		return
	prop.holdings[pid].storage.append(model_id)
	prop.changed.emit()
	_status.text = "Bought %s. It's in your home storage: use Decorate (Q menu at home) to place it." % name
