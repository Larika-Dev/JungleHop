extends PanelContainer
## The cash safe in your home. Cash here is safe from muggers and counts toward your net worth.

const K := preload("res://economy/ui/ui_kit.gd")

var prop: Node
var bank: Node
var pid := ""
var _body: VBoxContainer


func _ready() -> void:
	prop = get_node("/root/Property")
	bank = get_node("/root/Bank")
	pid = prop.player_holding()
	custom_minimum_size = Vector2(460, 0)
	var outer := K.vbox(self, 10)
	K.header(outer, "Home safe")
	_body = K.vbox(outer)
	K.button(outer, "Close", func(): K.close_owner(self))
	_draw()


func _draw() -> void:
	K.clear(_body)
	if not prop.holdings.has(pid):
		K.label(_body, "This isn't your place.")
		return
	K.kv(_body, "In the safe", bank.fmt(float(prop.holdings[pid].safe)), K.GREEN)
	K.kv(_body, "Cash on you", bank.fmt(bank.cash()))
	var r := K.hbox(_body)
	var amt := SpinBox.new()
	amt.prefix = "$"
	amt.max_value = maxf(bank.cash(), float(prop.holdings[pid].safe)) + 1.0
	amt.step = 1
	r.add_child(amt)
	K.button(r, "Put in", func():
		prop.safe_deposit(pid, amt.value)
		_draw())
	K.button(r, "Take out", func():
		prop.safe_withdraw(pid, amt.value)
		_draw())
