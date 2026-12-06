## Darts (301 vs. a local at the bar) and beer pong (6 cups each, at parties).
## Aim with the mouse; your hand sways (less with Gaming skill, more after a few drinks);
## click or Space to throw. Optional wager on darts.
extends Control

const SECTORS := [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5]
const START := 301
const MAX_ROUNDS := 8
const OPPONENTS := ["Big Lou", "Marisol", "Dev from Accounting", "Old Hank", "Priya", "Tall Kevin"]

var mode := "darts"
var wager := 0.0
var host: Node
var phase := "wager"            # wager | you | them | done
var scores := [START, START]    # darts: points left; pong: cups left
var cups: Array = [[], []]      # pong: cup centers (board units) for each side
var darts_left := 3
var round_i := 1
var turn_start := START
var marks: Array = []           # [{p: Vector2, who: int}]
var opp_name := ""
var opp_skill := 0.18
var aim := Vector2.ZERO
var t := 0.0
var log_text := ""
var result := {}
var _rng := RandomNumberGenerator.new()
var _them_t := 0.0
var _font: Font
var _wager_box: HBoxContainer


func setup(p_mode: String, p_wager: float, p_host: Node) -> void:
	mode = p_mode
	wager = p_wager
	host = p_host


func _ready() -> void:
	_rng.randomize()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = UI.body_font if UI.get("body_font") else ThemeDB.fallback_font
	opp_name = OPPONENTS[_rng.randi_range(0, OPPONENTS.size() - 1)]
	opp_skill = _rng.randf_range(0.12, 0.24)
	if mode == "pong":
		scores = [6, 6]
		for side in 2:
			var c: Array = []
			var k := 0
			for row in 3:
				for i in row + 1:
					c.append(Vector2((i - row * 0.5) * 0.24, -0.5 + row * 0.21))
					k += 1
			cups[side] = c
		phase = "you"
	else:
		_wager_box = HBoxContainer.new()
		_wager_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_wager_box.position = Vector2(-330, -120)
		_wager_box.add_theme_constant_override("separation", 14)
		add_child(_wager_box)
		for w in [0, 20, 50]:
			var b := Button.new()
			b.text = "Friendly game" if w == 0 else "Bet $%d" % w
			var amt := float(w)
			b.pressed.connect(func(): _start_darts(amt))
			_wager_box.add_child(b)
		if wager > 0.0:
			_start_darts(wager)


func _start_darts(w: float) -> void:
	var life := get_node_or_null("/root/Life")
	if w > 0.0 and life and float(life.money.cash) < w:
		UI.notify("You don't have $%d on you." % int(w))
		return
	wager = w
	if _wager_box:
		_wager_box.queue_free()
		_wager_box = null
	phase = "you"
	log_text = "%s steps up to the line. %s" % [opp_name, "Loser buys the next round." if w == 0 else "$%d on the line." % int(w)]


func sway_amount() -> float:
	var life := get_node_or_null("/root/Life")
	var g := int(life.skills.level("gaming")) if life and life.get("skills") else 0
	var law := get_node_or_null("/root/Law")
	var bac: float = float(law.bac) if law else 0.0
	return clampf(0.16 * (1.0 - g * 0.06) + bac * 1.6, 0.04, 0.5)


func _board_rect() -> Rect2:
	var s := get_viewport_rect().size
	var r := minf(s.y * 0.36, s.x * 0.3)
	return Rect2(s * 0.5 - Vector2(r, r) + Vector2(0, -20), Vector2(r, r) * 2.0)


func _to_board(p: Vector2) -> Vector2:
	var br := _board_rect()
	return (p - br.get_center()) / (br.size.x * 0.5)


func _to_screen(b: Vector2) -> Vector2:
	var br := _board_rect()
	return br.get_center() + b * br.size.x * 0.5


func _process(delta: float) -> void:
	t += delta
	aim = _to_board(get_local_mouse_position())
	if phase == "them":
		_them_t -= delta
		if _them_t <= 0.0:
			_them_throw()
	queue_redraw()


func _sway() -> Vector2:
	var a := sway_amount()
	return Vector2(sin(t * 1.7) + 0.5 * sin(t * 3.9), cos(t * 1.3) + 0.4 * sin(t * 4.7)) * a * 0.5


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		_you_throw()


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_SPACE:
			_you_throw()
			get_viewport().set_input_as_handled()
		elif e.keycode == KEY_ENTER and phase == "done":
			_close()
			get_viewport().set_input_as_handled()


func on_back() -> void:
	if phase == "done" or phase == "wager":
		_close()
	else:
		# Walking away forfeits.
		_finish(false, "You walked away from the game.")
		_close()


## Throw with the current aim plus sway and a little scatter. Exposed for tests.
func _you_throw(at: Variant = null) -> void:
	if phase != "you":
		if phase == "done":
			_close()
		return
	var p: Vector2 = (at if at != null else aim + _sway()) + Vector2(_rng.randfn(0, 0.03), _rng.randfn(0, 0.03))
	_land(0, p)


func _them_throw() -> void:
	var target := Vector2.ZERO
	if mode == "darts":
		target = _sector_point(20, 0.575)  # treble 20
		if scores[1] <= 60:
			target = _best_finish(scores[1])
	else:
		var c: Array = cups[0]
		if not c.is_empty():
			target = c[_rng.randi_range(0, c.size() - 1)]
	var p := target + Vector2(_rng.randfn(0, opp_skill), _rng.randfn(0, opp_skill))
	_land(1, p)


func _land(who: int, p: Vector2) -> void:
	marks.append({"p": p, "who": who})
	if mode == "darts":
		var pts := score_at(p)
		var name := "You" if who == 0 else opp_name
		if scores[who] - pts < 0 or scores[who] - pts == 1:
			log_text = "%s: %d. Bust!" % [name, pts]
			scores[who] = turn_start
			darts_left = 0
		else:
			scores[who] -= pts
			log_text = "%s: %s" % [name, describe(p)]
		if scores[who] == 0:
			_finish(who == 0, "%s checked out!" % name)
			return
		darts_left -= 1
		if darts_left <= 0:
			_next_turn(who)
	else:
		var side := 1 - who   # you throw at their cups (side 1)
		var hit := -1
		for i in (cups[side] as Array).size():
			if (cups[side][i] as Vector2).distance_to(_mirror(p, side)) < 0.09:
				hit = i
				break
		var name := "You" if who == 0 else opp_name
		if hit >= 0:
			(cups[side] as Array).remove_at(hit)
			scores[side] = (cups[side] as Array).size()
			log_text = "%s sank one! %d left." % [name, scores[side]]
			if scores[side] == 0:
				_finish(who == 0, "%s cleared the table!" % name)
				return
		else:
			log_text = "%s missed." % name
		_next_turn(who)


## Pong: your throws aim at the far (top) rack in board space; their rack is mirrored.
func _mirror(p: Vector2, side: int) -> Vector2:
	return p if side == 1 else Vector2(p.x, -p.y)


func _next_turn(who: int) -> void:
	if who == 0:
		phase = "them"
		_them_t = 0.9
		darts_left = 3
		turn_start = scores[1]
	else:
		if mode == "darts":
			round_i += 1
			if round_i > MAX_ROUNDS:
				var won: bool = scores[0] < scores[1]
				_finish(won, "Last round. %s with the lower score." % ("You win" if won else opp_name + " wins"))
				return
		phase = "you"
		darts_left = 3
		turn_start = scores[0]
	if mode == "pong":
		darts_left = 1
	if who == 1 and mode == "darts":
		marks = marks.filter(func(m): return false)
	elif who == 0 and mode == "darts":
		pass


func _finish(won: bool, text: String) -> void:
	phase = "done"
	log_text = text + ("  You win!" if won else "  You lose.") + "  (Enter / Esc)"
	var life := get_node_or_null("/root/Life")
	if wager > 0.0 and life:
		if won:
			life.money.add(wager, "Won at darts")
		else:
			life.money.spend(wager, "Lost at darts")
	result = {"won": won, "mode": mode, "wager": wager, "score": float(scores[0])}
	if host and host.has_method("finish_minigame"):
		host.finish_minigame(mode, result)


func _close() -> void:
	if phase != "done" and phase != "wager":
		return
	UI.close_panel(self)


# --- scoring -----------------------------------------------------------------------------------

static func score_at(p: Vector2) -> int:
	var r := p.length()
	if r <= 0.04:
		return 50
	if r <= 0.09:
		return 25
	if r > 1.0:
		return 0
	var ang := fposmod(atan2(p.x, -p.y) + PI / 20.0, TAU)
	var s: int = SECTORS[int(ang / (TAU / 20.0)) % 20]
	if r >= 0.55 and r <= 0.61:
		return s * 3
	if r >= 0.93:
		return s * 2
	return s


static func describe(p: Vector2) -> String:
	var r := p.length()
	var pts := score_at(p)
	if r <= 0.04:
		return "Bullseye! 50"
	if r <= 0.09:
		return "Outer bull, 25"
	if r > 1.0:
		return "Off the board"
	if r >= 0.55 and r <= 0.61:
		return "Treble %d!" % (pts / 3)
	if r >= 0.93:
		return "Double %d" % (pts / 2)
	return str(pts)


static func _sector_point(n: int, r: float) -> Vector2:
	var i := SECTORS.find(n)
	var ang := i * TAU / 20.0
	return Vector2(sin(ang), -cos(ang)) * r


func _best_finish(left: int) -> Vector2:
	if left == 50:
		return Vector2.ZERO
	if left <= 40 and left % 2 == 0:
		return _sector_point(left / 2, 0.965)
	if left <= 20:
		return _sector_point(left, 0.35)
	return _sector_point(20, 0.35)


# --- drawing ----------------------------------------------------------------------------------

func _draw() -> void:
	var s := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, s), Color(0.07, 0.06, 0.06, 0.96))
	if mode == "darts":
		_draw_board()
	else:
		_draw_table()
	for m in marks:
		var sp := _to_screen(m.p if mode == "darts" else (m.p if true else m.p))
		draw_circle(sp, 5.0, Color("#F3F0E8") if m.who == 0 else Color("#FF8A7A"))
	if phase == "you":
		var sp := _to_screen(aim + _sway())
		draw_arc(sp, 14.0, 0, TAU, 24, Color(1, 1, 1, 0.9), 2.0)
		draw_line(sp - Vector2(20, 0), sp + Vector2(20, 0), Color(1, 1, 1, 0.7), 1.5)
		draw_line(sp - Vector2(0, 20), sp + Vector2(0, 20), Color(1, 1, 1, 0.7), 1.5)
	var title := "DARTS · 301" if mode == "darts" else "BEER PONG"
	draw_string(UI.title_font, Vector2(40, 70), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 54, Color("#F2C14E"))
	var sc := ""
	if mode == "darts":
		sc = "You %d   ·   %s %d   ·   Round %d/%d   ·   Darts %d" % [scores[0], opp_name, scores[1], mini(round_i, MAX_ROUNDS), MAX_ROUNDS, darts_left]
	else:
		sc = "Your cups %d   ·   %s's cups %d" % [scores[0], opp_name, scores[1]]
	draw_string(_font, Vector2(40, 110), sc, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color.WHITE)
	draw_string(_font, Vector2(40, s.y - 70), log_text, HORIZONTAL_ALIGNMENT_LEFT, s.x - 80, 24, Color("#F3F0E8"))
	var help := "Mouse: aim · Click/Space: throw · Esc: leave" if phase != "wager" else "Pick a stake to start"
	if phase == "them":
		help = "%s is throwing..." % opp_name
	draw_string(_font, Vector2(40, s.y - 34), help, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 1, 1, 0.6))


func _draw_board() -> void:
	var c := _board_rect().get_center()
	var R := _board_rect().size.x * 0.5
	draw_circle(c, R * 1.12, Color("#1A1A1A"))
	for i in 20:
		var a0 := i * TAU / 20.0 - PI / 20.0 - PI * 0.5
		var a1 := a0 + TAU / 20.0
		var dark := i % 2 == 0
		for ring in [[0.61, 0.93, Color("#18191A") if dark else Color("#E6D3A3")], [0.09, 0.55, Color("#18191A") if dark else Color("#E6D3A3")],
				[0.93, 1.0, Color("#A8322A") if dark else Color("#2F6B3A")], [0.55, 0.61, Color("#A8322A") if dark else Color("#2F6B3A")]]:
			var pts := PackedVector2Array()
			for k in 7:
				var a := lerpf(a0, a1, k / 6.0)
				pts.append(c + Vector2(cos(a), sin(a)) * R * float(ring[1]))
			for k in range(6, -1, -1):
				var a := lerpf(a0, a1, k / 6.0)
				pts.append(c + Vector2(cos(a), sin(a)) * R * float(ring[0]))
			draw_colored_polygon(pts, ring[2])
		var mid := (a0 + a1) * 0.5
		var lp := c + Vector2(cos(mid), sin(mid)) * R * 1.06 - Vector2(10, -8)
		draw_string(_font, lp, str(SECTORS[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color.WHITE)
	draw_circle(c, R * 0.09, Color("#2F6B3A"))
	draw_circle(c, R * 0.04, Color("#A8322A"))


func _draw_table() -> void:
	var br := _board_rect()
	draw_rect(Rect2(br.position.x - 60, br.position.y - 40, br.size.x + 120, br.size.y + 80), Color("#2F3F33"))
	draw_line(Vector2(br.position.x - 60, br.get_center().y), Vector2(br.end.x + 60, br.get_center().y), Color(1, 1, 1, 0.3), 2.0)
	for side in 2:
		for cp in cups[side]:
			var p: Vector2 = cp if side == 1 else Vector2(cp.x, -cp.y)
			var sp := _to_screen(p)
			draw_circle(sp, br.size.x * 0.5 * 0.085, Color("#C9302C"))
			draw_circle(sp, br.size.x * 0.5 * 0.06, Color("#E6E3DA"))
