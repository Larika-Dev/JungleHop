extends PanelContainer
## An ATM: insert card, PIN keypad (choose a PIN the first time), withdraw / deposit / balance /
## mini statement / transfer to savings, take your card. Bluebird ATMs are free and take deposits;
## other banks' ATMs charge a fee.

const K := preload("res://economy/ui/ui_kit.gd")
const SCREEN := Color("#0E2A3A")
const SCREEN_TEXT := Color("#BFE8FF")

var in_network := true
var operator := "Bluebird Savings"
var bank: Node
var _state := "insert"
var _entry := ""
var _new_pin := ""
var _tries := 0
var _msg := ""
var _screen: VBoxContainer
var _keypad: GridContainer


func setup(p_operator: String, p_in_network: bool) -> void:
	operator = p_operator
	in_network = p_in_network


func _ready() -> void:
	bank = get_node("/root/Bank")
	custom_minimum_size = Vector2(720, 600)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#3A3F45")
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(22)
	sb.border_color = Color("#22262A")
	sb.set_border_width_all(4)
	add_theme_stylebox_override("panel", sb)
	var outer := K.vbox(self, 14)
	var brand := K.label(outer, operator.to_upper() + ("  ·  ATM" if in_network else "  ·  ATM  (fee %s)" % bank.fmt(bank.ATM_FEE_OTHER)), 20, Color("#E6C36A"))
	brand.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var scr := PanelContainer.new()
	var ss := StyleBoxFlat.new()
	ss.bg_color = SCREEN
	ss.set_corner_radius_all(8)
	ss.set_content_margin_all(18)
	scr.add_theme_stylebox_override("panel", ss)
	scr.custom_minimum_size = Vector2(0, 300)
	outer.add_child(scr)
	_screen = VBoxContainer.new()
	_screen.add_theme_constant_override("separation", 8)
	scr.add_child(_screen)
	var bottom := K.hbox(outer, 18)
	_keypad = GridContainer.new()
	_keypad.columns = 3
	bottom.add_child(_keypad)
	for k in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "CLR", "0", "OK"]:
		var b := Button.new()
		b.text = k
		b.custom_minimum_size = Vector2(70, 46)
		b.pressed.connect(_key.bind(k))
		_keypad.add_child(b)
	var side := K.vbox(bottom)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	K.label(side, "Card slot", 14, K.MUTED)
	K.button(side, "Cancel / take card", func(): _finish())
	_draw()


func _unhandled_key_input(event: InputEvent) -> void:
	var e := event as InputEventKey
	if e == null or not e.pressed:
		return
	if e.keycode >= KEY_0 and e.keycode <= KEY_9:
		_key(str(e.keycode - KEY_0))
		get_viewport().set_input_as_handled()
	elif e.keycode >= KEY_KP_0 and e.keycode <= KEY_KP_9:
		_key(str(e.keycode - KEY_KP_0))
		get_viewport().set_input_as_handled()
	elif e.keycode == KEY_ENTER or e.keycode == KEY_KP_ENTER:
		_key("OK")
		get_viewport().set_input_as_handled()
	elif e.keycode == KEY_BACKSPACE:
		_key("CLR")
		get_viewport().set_input_as_handled()


func on_back() -> void:
	_finish()


func _finish() -> void:
	if _state != "insert" and _state != "done":
		UI.notify("You take your card.")
	K.close_owner(self)


func _t(text: String, size: int = 22, color: Color = SCREEN_TEXT) -> Label:
	return K.label(_screen, text, size, color)


func _opt(text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.pressed.connect(cb)
	_screen.add_child(b)


func _go(state: String, msg: String = "") -> void:
	_state = state
	_entry = ""
	_msg = msg
	_draw()


func _draw() -> void:
	K.clear(_screen)
	if _msg != "":
		_t(_msg, 18, Color("#FFD27A"))
	match _state:
		"insert":
			_t("Welcome")
			if bank.card.status != "active":
				_t("Your card is %s. Visit a teller at %s." % [bank.card.status, bank.BANK_NAME], 18)
				return
			_t("Debit card ····%s" % bank.card.last4, 18)
			_opt("Insert card", func(): _go("pin" if str(bank.card.pin) != "" else "newpin"))
		"newpin":
			_t("Choose a 4-digit PIN for your new card")
			_t("●".repeat(_entry.length()) + "_".repeat(4 - _entry.length()), 34)
		"confirmpin":
			_t("Enter the new PIN again")
			_t("●".repeat(_entry.length()) + "_".repeat(4 - _entry.length()), 34)
		"pin":
			_t("Enter your PIN")
			_t("●".repeat(_entry.length()) + "_".repeat(4 - _entry.length()), 34)
		"menu":
			_t("Checking ····%s" % bank.card.last4, 18)
			_opt("Fast cash  $60", func(): _withdraw(60.0))
			_opt("Withdraw cash", func(): _go("withdraw"))
			if in_network:
				_opt("Deposit cash  (you carry %s)" % bank.fmt(bank.cash()), func(): _go("deposit"))
			_opt("Balance", func(): _go("balance"))
			_opt("Mini statement", func(): _go("statement"))
			if bank.has_savings:
				_opt("Move money to savings", func(): _go("to_savings"))
			_opt("Done", func(): _finish())
		"withdraw":
			_t("Withdraw from checking")
			var grid := GridContainer.new()
			grid.columns = 3
			_screen.add_child(grid)
			for a in [20, 40, 60, 100, 200, 400]:
				var b := Button.new()
				b.text = "$%d" % a
				b.custom_minimum_size = Vector2(150, 40)
				b.pressed.connect(_withdraw.bind(float(a)))
				grid.add_child(b)
			_t("Other amount (multiples of $20): $" + _entry, 18)
			_opt("Back", func(): _go("menu"))
		"deposit":
			_t("Deposit cash into checking")
			_t("Amount: $" + (_entry if _entry != "" else "0"), 26)
			_opt("Deposit all (%s)" % bank.fmt(bank.cash()), func(): _deposit(bank.cash()))
			_opt("Back", func(): _go("menu"))
		"to_savings":
			_t("Move from checking to savings")
			_t("Amount: $" + (_entry if _entry != "" else "0"), 26)
			_opt("Back", func(): _go("menu"))
		"balance":
			_t("Available balance")
			_t("Checking  %s" % bank.fmt(bank.checking()), 28)
			if bank.has_savings:
				_t("Savings   %s" % bank.fmt(bank.savings()), 22)
			if not in_network:
				_t("(%s balance inquiry fee waived)" % operator, 14, K.MUTED)
			_opt("Back", func(): _go("menu"))
		"statement":
			_t("Recent activity", 18)
			for e in bank.transactions(7):
				_t("D%d  %s  %s" % [int(e.day), str(e.memo).left(34), bank.fmt(float(e.amount))], 15)
			_opt("Back", func(): _go("menu"))
		"done":
			_t("Thank you")
			_t(_msg if _msg != "" else "Please take your card and cash.", 18)
			_opt("Another transaction", func(): _go("menu"))
			_opt("Finish", func(): K.close_owner(self))


func _key(k: String) -> void:
	match k:
		"CLR":
			_entry = ""
		"OK":
			_submit()
			return
		_:
			var maxlen := 4 if _state in ["pin", "newpin", "confirmpin"] else 6
			if _entry.length() < maxlen:
				_entry += k
			if _state in ["pin", "newpin", "confirmpin"] and _entry.length() == 4:
				_submit()
				return
	_draw()


func _submit() -> void:
	match _state:
		"newpin":
			if _entry.length() == 4:
				_new_pin = _entry
				_go("confirmpin")
		"confirmpin":
			if _entry == _new_pin:
				bank.set_pin(_new_pin)
				_go("menu", "PIN set. Don't forget it.")
			else:
				_go("newpin", "PINs didn't match. Try again.")
		"pin":
			if bank.check_pin(_entry):
				_tries = 0
				_go("menu")
			else:
				_tries += 1
				if _tries >= 3:
					bank.freeze_card(true)
					_go("insert", "Too many wrong PINs. Your card is frozen. Unfreeze it in Finances (B).")
				else:
					_go("pin", "Wrong PIN (%d tries left)" % (3 - _tries))
		"withdraw":
			var a := int(_entry) if _entry != "" else 0
			if a <= 0 or a % 20 != 0:
				_go("withdraw", "Enter a multiple of $20")
			else:
				_withdraw(float(a))
		"deposit":
			_deposit(float(int(_entry)) if _entry != "" else 0.0)
		"to_savings":
			var a := float(int(_entry)) if _entry != "" else 0.0
			if bank.transfer("checking", "savings", a):
				_go("done", "Moved %s to savings." % bank.fmt(a))
			else:
				_go("to_savings", "Not enough in checking")


func _withdraw(a: float) -> void:
	var why: String = bank.atm_withdraw(a, in_network)
	if why != "":
		_go("menu", why)
	else:
		_go("done", "Take your cash: %s%s" % [bank.fmt(a), "" if in_network else "  (fee %s)" % bank.fmt(bank.ATM_FEE_OTHER)])


func _deposit(a: float) -> void:
	a = floorf(minf(a, bank.cash()) * 100.0) / 100.0
	if a <= 0.0:
		_go("deposit", "Nothing to deposit")
	elif bank.transfer("cash", "checking", a):
		_go("done", "Deposited %s into checking." % bank.fmt(a))
