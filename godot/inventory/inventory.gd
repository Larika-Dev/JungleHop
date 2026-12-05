extends Node
## What you carry, what you keep at home, what you wear. Autoload name: Inventory.
##
## * Items come from data/items.json (food, ingredients, drinks, care, belongings, clothing).
## * You carry a bag with a weight limit (a backpack raises it). Your home has storage
##   (fridge, pantry, closet) keyed by Property.home_storage_id() when the Property autoload
##   exists; perishables last FRIDGE_FACTOR times longer there.
## * Food and drinks change Life needs and body (calories); spoiled food can make you sick;
##   alcohol makes you drunk (Life flag "status.drunk", 0..1) and caffeine can crash you.
## * Clothes live in your wardrobe; you wear one item per slot and can save outfits.
##   What you wear sets the player's look, Life's outfit quality (attractiveness) and the
##   flag "appearance.formality" (0 gym clothes .. 1 suit) for dress codes.
## * Cooking at home turns ingredients into meals (data/recipes.json); gifts raise friendship.
## * Shops: Inventory.store_for_building(id), price_at(store, item), buy(store, lines, method).
## Saved through GameState as "inventory". See inventory/README.md.

signal changed
signal item_used(item_id: String, result: Dictionary)
signal outfit_changed(worn: Dictionary)
signal purchased(store: Dictionary, lines: Array, total: float, method: String)
signal delivery_arrived(lines: Array)

const ITEMS_PATH := "res://inventory/data/items.json"
const STORES_PATH := "res://inventory/data/stores.json"
const RECIPES_PATH := "res://inventory/data/recipes.json"
const BASE_CARRY_KG := 8.0
const FRIDGE_FACTOR := 3.0
const SLOTS := ["top", "bottom", "shoes", "outer", "accessory"]
const SLOT_NAMES := {"top": "Top", "bottom": "Bottom", "shoes": "Shoes", "outer": "Jacket", "accessory": "Accessory"}
const MAX_OUTFITS := 6
const CATEGORY_NAMES := {"food": "Food", "ingredient": "Groceries", "drink": "Drinks", "care": "Care",
	"belonging": "Belongings", "clothing": "Clothing"}

var items: Dictionary = {}          # id -> def
var item_order: Array = []
var store_profiles: Dictionary = {}
var _store_cfg: Dictionary = {}
var recipes: Array = []

## Bag: [{id, qty, exp, color}] (exp = GameClock minute it spoils, -1 never; color for clothing gifts)
var carried: Array = []
## storage_id -> entries like carried (exp there already counts the fridge bonus)
var storages: Dictionary = {}
## Every piece of clothing you own: [{uid, id, color, bought}]
var wardrobe: Array = []
## slot -> uid
var worn: Dictionary = {}
## [{name, worn: {slot: uid}}]
var outfits: Array = []
## Short-lived conditions: {food_poisoning: until_min, drunk: 0..1, crash_at: min, hangover_until: min}
var status: Dictionary = {}
## Online orders on the way: [{arrive, lines: [{id, qty, color}], storage}]
var deliveries: Array = []
var stats := {"meals_cooked": 0, "items_eaten": 0, "spent": 0.0, "gifts_given": 0}

var rng := RandomNumberGenerator.new()
var _uid_seq := 1
var _loaded := false


func _ready() -> void:
	rng.randomize()
	_load_data()
	if has_node("/root/GameState"):
		GameState.register_saveable("inventory", self)
		GameState.game_started.connect(_on_game_started)
	if has_node("/root/GameClock"):
		GameClock.hour_passed.connect(_on_hour)
		GameClock.minute_passed.connect(_on_minute)
	_register_life_actions.call_deferred()


func _load_data() -> void:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(ITEMS_PATH))
	if d is Dictionary:
		for it in d.get("items", []):
			items[str(it.id)] = it
			item_order.append(str(it.id))
	var s: Variant = JSON.parse_string(FileAccess.get_file_as_string(STORES_PATH))
	if s is Dictionary:
		_store_cfg = s
		store_profiles = s.get("profiles", {})
	var r: Variant = JSON.parse_string(FileAccess.get_file_as_string(RECIPES_PATH))
	if r is Dictionary:
		recipes = r.get("recipes", [])


# ----------------------------------------------------------------------------- helpers
func now() -> float:
	return GameClock.total_minutes if has_node("/root/GameClock") else 0.0


func _life() -> Node:
	return get_node_or_null("/root/Life")


func def(id: String) -> Dictionary:
	return items.get(id, {})


func item_name(id: String) -> String:
	return str(items.get(id, {}).get("name", id.capitalize()))


func is_perishable(id: String) -> bool:
	return items.get(id, {}).get("exp_days") != null


func _new_exp(id: String, in_storage: bool) -> float:
	var days: Variant = items.get(id, {}).get("exp_days")
	if days == null:
		return -1.0
	return now() + float(days) * 1440.0 * (FRIDGE_FACTOR if in_storage else 1.0)


func is_spoiled(e: Dictionary) -> bool:
	return float(e.get("exp", -1.0)) >= 0.0 and float(e.exp) <= now()


## "Fresh", "2 days left", "Spoiled" for a stack.
func freshness_text(e: Dictionary) -> String:
	var exp := float(e.get("exp", -1.0))
	if exp < 0.0:
		return ""
	var left := (exp - now()) / 1440.0
	if left <= 0.0:
		return "Spoiled"
	if left < 1.0:
		return "%d h left" % int(ceil(left * 24.0))
	return "%d days left" % int(ceil(left))


func _list(where: String) -> Array:
	if where == "carried" or where == "":
		return carried
	if not storages.has(where):
		storages[where] = []
	return storages[where]


# ----------------------------------------------------------------------------- bag and storage
func carry_kg() -> float:
	var kg := 0.0
	for e in carried:
		kg += float(def(str(e.id)).get("kg", 0.3)) * int(e.qty)
	return snappedf(kg, 0.01)


func capacity_kg() -> float:
	var cap := BASE_CARRY_KG
	var best := 0.0
	for e in carried:
		best = maxf(best, float(def(str(e.id)).get("carry_bonus_kg", 0.0)))
	return cap + best


func room_for(id: String, qty: int = 1) -> bool:
	return carry_kg() + float(def(id).get("kg", 0.3)) * qty <= capacity_kg() + float(def(id).get("carry_bonus_kg", 0.0)) + 0.001


## Adds qty of an item. opts: to ("carried" or a storage id), exp (override), color, force (ignore weight).
## Clothing goes to the wardrobe instead. Returns how many were added.
func add(id: String, qty: int = 1, opts: Dictionary = {}) -> int:
	if not items.has(id) or qty <= 0:
		return 0
	if str(def(id).get("cat", "")) == "clothing":
		for i in qty:
			add_clothing(id, int(opts.get("color", -1)))
		return qty
	var where := str(opts.get("to", "carried"))
	var in_storage := where != "carried"
	var added := qty
	if not in_storage and not opts.get("force", false):
		var per := float(def(id).get("kg", 0.3))
		var free := capacity_kg() + float(def(id).get("carry_bonus_kg", 0.0)) - carry_kg()
		added = mini(qty, int(floor((free + 0.001) / maxf(per, 0.001))))
		if added <= 0:
			return 0
	var exp: float = float(opts.get("exp", _new_exp(id, in_storage)))
	var list := _list(where)
	var stack := int(def(id).get("stack", 10))
	var left := added
	for e in list:
		if left <= 0:
			break
		if str(e.id) == id and absf(float(e.get("exp", -1.0)) - exp) < 720.0 and int(e.qty) < stack:
			var n := mini(left, stack - int(e.qty))
			e.qty = int(e.qty) + n
			e.exp = minf(float(e.exp), exp) if exp >= 0.0 else -1.0
			left -= n
	while left > 0:
		var n := mini(left, stack)
		list.append({"id": id, "qty": n, "exp": exp})
		left -= n
	changed.emit()
	return added


## Removes up to qty, soonest-to-spoil first. Returns how many were removed.
func remove(id: String, qty: int = 1, where: String = "carried") -> int:
	var list := _list(where)
	var idx: Array = []
	for i in list.size():
		if str(list[i].id) == id:
			idx.append(i)
	idx.sort_custom(func(a, b):
		var ea := float(list[a].get("exp", -1.0))
		var eb := float(list[b].get("exp", -1.0))
		return (ea if ea >= 0.0 else INF) < (eb if eb >= 0.0 else INF))
	var left := qty
	var empty: Array = []
	for i in idx:
		if left <= 0:
			break
		var n := mini(left, int(list[i].qty))
		list[i].qty = int(list[i].qty) - n
		left -= n
		if int(list[i].qty) <= 0:
			empty.append(i)
	empty.sort()
	empty.reverse()
	for i in empty:
		list.remove_at(i)
	if left < qty:
		changed.emit()
	return qty - left


func count(id: String, where: String = "carried") -> int:
	if str(def(id).get("cat", "")) == "clothing":
		var n := 0
		for w in wardrobe:
			if str(w.id) == id:
				n += 1
		return n
	var n2 := 0
	for e in _list(where):
		if str(e.id) == id:
			n2 += int(e.qty)
	return n2


func has(id: String, qty: int = 1, where: String = "carried") -> bool:
	return count(id, where) >= qty


## Moves a stack between the bag and home storage (only while you are home).
func move(index: int, qty: int, from: String, to: String) -> int:
	var src := _list(from)
	if index < 0 or index >= src.size():
		return 0
	var e: Dictionary = src[index]
	var id := str(e.id)
	qty = mini(qty, int(e.qty))
	var exp := float(e.get("exp", -1.0))
	if exp >= 0.0:
		var left := maxf(exp - now(), 0.0)
		if from == "carried" and to != "carried":
			left *= FRIDGE_FACTOR
		elif from != "carried" and to == "carried":
			left /= FRIDGE_FACTOR
		exp = now() + left
	var n := add(id, qty, {"to": to, "exp": exp})
	if n <= 0:
		return 0
	e.qty = int(e.qty) - n
	if int(e.qty) <= 0:
		src.remove_at(index)
	changed.emit()
	return n


## Throws away everything spoiled in a list. Returns how many items went.
func discard_spoiled(where: String = "carried") -> int:
	var list := _list(where)
	var n := 0
	for i in range(list.size() - 1, -1, -1):
		if is_spoiled(list[i]):
			n += int(list[i].qty)
			list.remove_at(i)
	if n > 0:
		changed.emit()
	return n


func drop(index: int, qty: int = 1, where: String = "carried") -> bool:
	var list := _list(where)
	if index < 0 or index >= list.size() or def(str(list[index].id)).get("no_drop", false):
		return false
	var e: Dictionary = list[index]
	e.qty = int(e.qty) - mini(qty, int(e.qty))
	if int(e.qty) <= 0:
		list.remove_at(index)
	changed.emit()
	return true


# ----------------------------------------------------------------------------- home
func home_storage_id() -> String:
	var prop := get_node_or_null("/root/Property")
	if prop and prop.has_method("home_storage_id"):
		var s := str(prop.home_storage_id())
		if s != "":
			return s
	var home := get_node_or_null("/root/Home")
	if home and str(home.room_id) != "":
		return "home:" + str(home.room_id)
	return "home"


func storage() -> Array:
	return _list(home_storage_id())


func is_at_home() -> bool:
	var home := get_node_or_null("/root/Home")
	if home == null or str(home.room_id) == "":
		return false
	var life := _life()
	if life and str(home.building_id) != "" and str(life.place.get("building_id", "")) == str(home.building_id):
		return true
	var pl := GameState.get_player() if has_node("/root/GameState") else null
	return pl != null and pl.global_position.distance_to(home.home_position()) < 12.0


## True at home or in a building that has a kitchen room you're standing in.
func has_kitchen() -> bool:
	if is_at_home():
		return true
	var life := _life()
	return life != null and str(life.place.get("room_type", "")) in ["kitchen", "apartment_living"]


# ----------------------------------------------------------------------------- using items
func _player_age() -> int:
	return int(GameState.player_profile.get("age", 20)) if has_node("/root/GameState") else 20


## "" when the item can be used now, else why not.
func can_use(id: String) -> String:
	var d := def(id)
	if d.is_empty():
		return "Unknown item"
	if not d.has("use"):
		return "Nothing to do with it"
	if d.get("age21", false) and _player_age() < 21:
		return "You're under 21"
	if d.get("needs_kitchen", false) and not has_kitchen():
		return "Needs an oven (cook it at home)"
	if d.get("needs_hot_water", false) and not has_kitchen():
		var life := _life()
		if life == null or not (str(life.place.get("business_type", "")) in ["cafe", "takeout", "diner", "convenience"]):
			return "Needs hot water (home or a cafe)"
	var life2 := _life()
	if life2 and life2.get("actions") and life2.actions.busy():
		return "You're busy"
	return ""


## Eat, drink, read or use an item from a list ("carried" or a storage id while home).
func use(id: String, where: String = "carried") -> Dictionary:
	var why := can_use(id)
	if why != "":
		return {"ok": false, "reason": why}
	var list := _list(where)
	var entry: Dictionary = {}
	for e in list:
		if str(e.id) == id and (entry.is_empty() or float(e.get("exp", INF)) < float(entry.get("exp", INF))):
			entry = e
	if entry.is_empty():
		return {"ok": false, "reason": "You don't have one"}
	var d := def(id)
	var u: Dictionary = d.use
	var spoiled := is_spoiled(entry)
	var needs: Dictionary = (u.get("needs", {}) as Dictionary).duplicate()
	var msgs: Array = []
	if spoiled:
		for k in needs:
			if float(needs[k]) > 0.0:
				needs[k] = float(needs[k]) * 0.5
		msgs.append("It tasted off.")
		if rng.randf() < 0.45:
			status["food_poisoning"] = now() + 8.0 * 60.0
			needs["energy"] = float(needs.get("energy", 0.0)) - 20.0
			needs["hygiene"] = float(needs.get("hygiene", 0.0)) - 10.0
			needs["bladder"] = float(needs.get("bladder", 0.0)) - 30.0
			msgs.append("Your stomach turns. Food poisoning.")
	if status.has("food_poisoning") and float(needs.get("hunger", 0.0)) > 0.0:
		needs["hunger"] = float(needs.hunger) * 0.6
	var tags: Array = d.get("tags", [])
	if "alcohol" in tags:
		var drunk := clampf(float(status.get("drunk", 0.0)) + 0.22, 0.0, 1.0)
		status["drunk"] = drunk
		if drunk > 0.6:
			msgs.append("The room is spinning a little.")
	if "crash" in tags:
		status["crash_at"] = now() + 150.0
	var mins := float(u.get("minutes", 2))
	var life := _life()
	if life:
		if mins > 0.0:
			life.needs.hold(needs.keys()) if life.needs.has_method("hold") else null
			life.clock.advance_minutes(mins)
			life.needs.release_all() if life.needs.has_method("release_all") else null
		life.needs.apply(needs)
		life.apply_body_effects({"needs": needs, "daily_care": u.get("daily_care")} if u.has("daily_care") else {"needs": needs})
		for s in u.get("skills", {}):
			life.skills.add_xp(str(s), float(u.skills[s]))
		for f in u.get("flag_days", {}):
			life.set_flag(str(f), now() + float(u.flag_days[f]) * 1440.0)
	for c in u.get("cures", []):
		if status.has(c):
			status.erase(c)
			msgs.append("You feel better.")
	if u.get("lottery", false):
		var roll := rng.randf()
		var win := 0.0
		if roll < 0.001: win = 5000.0
		elif roll < 0.02: win = 100.0
		elif roll < 0.15: win = 5.0
		if win > 0.0 and life:
			life.money.add(win, "Scratch-off win")
		msgs.append("You won $%d!" % int(win) if win > 0.0 else "No luck.")
	if not u.get("reusable", false):
		var servings := int(d.get("servings", 1))
		if servings > 1:
			# A whole pizza: eat one slice, the rest stays as slices.
			remove(id, 1, where)
			add("pizza_slice_togo", servings - 1, {"to": where, "exp": float(entry.get("exp", -1.0)), "force": true})
		else:
			remove(id, 1, where)
		if str(d.cat) in ["food", "drink"]:
			stats.items_eaten = int(stats.items_eaten) + 1
	_sync_status_flags()
	var verb: String = {"food": "You eat the", "drink": "You drink the", "ingredient": "You eat the", "care": "You use the"}.get(str(d.cat), "You use the")
	var msg := "%s %s." % [verb, item_name(id).to_lower()]
	if "book" in tags:
		msg = "You read for a while."
	if not msgs.is_empty():
		msg += " " + " ".join(msgs)
	var res := {"ok": true, "message": msg, "needs": needs, "spoiled": spoiled}
	item_used.emit(id, res)
	changed.emit()
	return res


func _on_minute(_t: int) -> void:
	if status.has("crash_at") and now() >= float(status.crash_at):
		status.erase("crash_at")
		var life := _life()
		if life:
			life.needs.change("energy", -15.0)
			UI.notify("The energy drink wears off. You crash.") if has_node("/root/UI") else null
	if not deliveries.is_empty():
		_check_deliveries()


func _on_hour(_d: int, _h: int) -> void:
	if status.has("drunk"):
		var dr := float(status.drunk) - 0.12
		if dr <= 0.0:
			status.erase("drunk")
		else:
			status.drunk = dr
		if float(status.get("drunk", 0.0)) > 0.75:
			status["hangover_until"] = now() + 600.0
	if status.has("food_poisoning"):
		var life := _life()
		if now() >= float(status.food_poisoning):
			status.erase("food_poisoning")
		elif life:
			life.needs.change("bladder", -10.0)
			life.needs.change("energy", -4.0)
	if status.has("hangover_until") and now() >= float(status.hangover_until):
		status.erase("hangover_until")
	_sync_status_flags()


func _sync_status_flags() -> void:
	var life := _life()
	if life == null:
		return
	life.set_flag("status.drunk", snappedf(float(status.get("drunk", 0.0)), 0.01))
	life.set_flag("status.sick", status.has("food_poisoning"))
	life.set_flag("status.hungover", status.has("hangover_until"))


func status_lines() -> Array:
	var out: Array = []
	if float(status.get("drunk", 0.0)) > 0.0:
		var d := float(status.drunk)
		out.append("Tipsy" if d < 0.4 else ("Drunk" if d < 0.75 else "Very drunk"))
	if status.has("food_poisoning"):
		out.append("Food poisoning")
	if status.has("hangover_until"):
		out.append("Hungover")
	if status.has("crash_at"):
		out.append("Caffeine high")
	return out


# ----------------------------------------------------------------------------- clothing
func add_clothing(id: String, color: int = -1) -> int:
	var c: Dictionary = def(id).get("clothing", {})
	var colors: Array = (c.get("colors", [0]) as Array).map(func(x): return int(x))
	if color < 0 or not (color in colors):
		color = int(colors[0])
	var uid := _uid_seq
	_uid_seq += 1
	wardrobe.append({"uid": uid, "id": id, "color": color, "bought": now()})
	changed.emit()
	return uid


func clothing(uid: int) -> Dictionary:
	for w in wardrobe:
		if int(w.uid) == uid:
			return w
	return {}


func slot_of(id: String) -> String:
	return str(def(id).get("clothing", {}).get("slot", ""))


func clothing_label(w: Dictionary) -> String:
	var names: Array = _cloth_names()
	var ci := int(w.get("color", 0))
	return "%s %s" % [names[ci] if ci < names.size() else "", item_name(str(w.id)).to_lower()]


func _cloth_names() -> Array:
	return ["Heaven blue", "Navy", "White", "Forest", "Brick red", "Charcoal", "Mustard", "Rose", "Slate", "Black"]


## "" when you can change clothes here (at home, or in a store with a fitting room).
func can_change_clothes() -> String:
	if is_at_home():
		return ""
	var st := store_here()
	if not st.is_empty() and st.get("fitting_room", false):
		return ""
	return "Change at home or in a clothing store's fitting room"


func wear(uid: int, apply_look: bool = true) -> bool:
	var w := clothing(uid)
	if w.is_empty():
		return false
	worn[slot_of(str(w.id))] = uid
	if apply_look:
		_after_outfit_change()
	return true


func take_off(slot: String, apply_look: bool = true) -> void:
	if slot in ["top", "bottom", "shoes"]:
		return   # always dressed
	worn.erase(slot)
	if apply_look:
		_after_outfit_change()


func worn_items() -> Array:
	var out: Array = []
	for s in SLOTS:
		if worn.has(s):
			var w := clothing(int(worn[s]))
			if not w.is_empty():
				out.append(w)
	return out


func outfit_quality() -> float:
	var ws := worn_items()
	if ws.is_empty():
		return 0.25
	var q := 0.0
	var wsum := 0.0
	for w in ws:
		var c: Dictionary = def(str(w.id)).get("clothing", {})
		var weight := 0.5 if str(c.slot) == "accessory" else 1.0
		q += float(c.get("quality", 0.3)) * weight
		wsum += weight
	return clampf(q / wsum, 0.0, 1.0)


## 0 (gym clothes) .. 1 (suit). Dress codes for jobs and dates read this.
func outfit_formality() -> float:
	var ws := worn_items()
	if ws.is_empty():
		return 0.2
	var f := 0.0
	var n := 0.0
	for w in ws:
		var c: Dictionary = def(str(w.id)).get("clothing", {})
		var weight: float = {"top": 1.2, "bottom": 1.0, "shoes": 0.8, "outer": 1.0, "accessory": 0.5}.get(str(c.slot), 1.0)
		f += float(c.get("formality", 0.3)) * weight
		n += weight
	return clampf(f / n, 0.0, 1.0)


func outfit_warmth() -> int:
	var t := 0
	for w in worn_items():
		t += int(def(str(w.id)).get("clothing", {}).get("warmth", 0))
	return t


func wearing_tag(tag: String) -> bool:
	for w in worn_items():
		if tag in def(str(w.id)).get("tags", []):
			return true
	return false


func dress_word() -> String:
	if wearing_tag("athletic") and outfit_formality() < 0.15:
		return "athletic"
	var f := outfit_formality()
	if f >= 0.8:
		return "formal"
	if f >= 0.55:
		return "business casual"
	return "casual"


func save_outfit(name: String) -> bool:
	if outfits.size() >= MAX_OUTFITS:
		return false
	outfits.append({"name": name if name != "" else "Outfit %d" % (outfits.size() + 1), "worn": worn.duplicate()})
	changed.emit()
	return true


func wear_outfit(i: int) -> bool:
	if i < 0 or i >= outfits.size():
		return false
	var o: Dictionary = outfits[i].worn
	for s in SLOTS:
		if o.has(s) and not clothing(int(o[s])).is_empty():
			worn[s] = int(o[s])
		elif s in ["outer", "accessory"]:
			worn.erase(s)
	_after_outfit_change()
	return true


func delete_outfit(i: int) -> void:
	if i >= 0 and i < outfits.size():
		outfits.remove_at(i)
		changed.emit()


## Sell or donate a piece you aren't wearing.
func discard_clothing(uid: int) -> bool:
	for s in worn:
		if int(worn[s]) == uid:
			return false
	for i in wardrobe.size():
		if int(wardrobe[i].uid) == uid:
			wardrobe.remove_at(i)
			changed.emit()
			return true
	return false


func _after_outfit_change() -> void:
	apply_look()
	var life := _life()
	if life:
		var q := outfit_quality()
		life.body.outfit_quality = q
		life.set_flag("appearance.formality", snappedf(outfit_formality(), 0.01))
		life.set_flag("appearance.dress", dress_word())
		if life.body.has_method("_emit"):
			life.body._emit()
	outfit_changed.emit(worn.duplicate())
	changed.emit()


## Writes the worn colors into the player profile and rebuilds the player's look.
func apply_look() -> void:
	if not has_node("/root/GameState"):
		return
	var p: Dictionary = GameState.player_profile
	var top := clothing(int(worn.get("outer", worn.get("top", -1))))
	if top.is_empty():
		top = clothing(int(worn.get("top", -1)))
	var bottom := clothing(int(worn.get("bottom", -1)))
	if not top.is_empty():
		p["shirt_color"] = int(top.color)
	if not bottom.is_empty():
		p["pants_color"] = int(bottom.color)
	var outfit := {}
	for s in worn:
		var w := clothing(int(worn[s]))
		if not w.is_empty():
			outfit[s] = {"id": str(w.id), "color": int(w.color), "mesh": str(def(str(w.id)).get("clothing", {}).get("mesh", ""))}
	p["outfit"] = outfit
	var pl := GameState.get_player()
	if pl and pl.get("appearance") and pl.appearance.has_method("build"):
		pl.appearance.build(p)
	if GameState.has_signal("profile_changed"):
		GameState.profile_changed.emit()


## Fitting room: shows an item on you without buying it (look only). end_preview() undoes it.
var _preview_saved: Dictionary = {}

func preview(id: String, color: int) -> Dictionary:
	var slot := slot_of(id)
	if slot == "":
		return {}
	if _preview_saved.is_empty():
		_preview_saved = {"worn": worn.duplicate(), "seq": _uid_seq, "n": wardrobe.size()}
	else:
		_restore_preview_state()
		_preview_saved = {"worn": worn.duplicate(), "seq": _uid_seq, "n": wardrobe.size()}
	var before_q := outfit_quality()
	var before_f := outfit_formality()
	var uid := add_clothing(id, color)
	worn[slot] = uid
	var res := {"quality": outfit_quality(), "formality": outfit_formality(), "quality_before": before_q,
		"formality_before": before_f, "dress": dress_word()}
	apply_look()
	return res


func end_preview() -> void:
	if _preview_saved.is_empty():
		return
	_restore_preview_state()
	_preview_saved = {}
	apply_look()


func _restore_preview_state() -> void:
	worn = _preview_saved.worn.duplicate()
	wardrobe.resize(int(_preview_saved.n))
	_uid_seq = int(_preview_saved.seq)


# ----------------------------------------------------------------------------- gifts
func gift_options() -> Array:
	var out: Array = []
	var seen := {}
	for e in carried:
		var id := str(e.id)
		if float(def(id).get("gift", 0)) > 0.0 and not seen.has(id) and not is_spoiled(e):
			seen[id] = true
			out.append(id)
	return out


## Gives a carried item to an NPC. Friendship scales with the item's gift value,
## the NPC's interests, and how close you already are; romantic gifts need a spark.
func give_gift(npc_id: String, id: String) -> Dictionary:
	if not has(id):
		return {"ok": false, "reason": "You don't have it"}
	var life := _life()
	if life == null:
		return {"ok": false, "reason": "No one to give it to"}
	var R = life.relationships
	var value := float(def(id).get("gift", 0))
	var tags: Array = def(id).get("tags", [])
	var df := clampf(value * 0.35, 1.0, 14.0)
	var dr := 0.0
	var who: String = R.display_name(npc_id)
	var msg := "%s thanks you for the %s." % [who, item_name(id).to_lower()]
	for t in tags:
		if R.has_interest(npc_id, str(t)):
			df *= 1.5
			msg = "%s loves it. \"How did you know?\"" % who
	if "romantic" in tags:
		var rt: String = R.romance_tier(npc_id)
		if rt == "none" and R.friendship(npc_id) < 30.0:
			df = -3.0
			msg = "%s looks uncomfortable. \"That's... a lot.\"" % who
		else:
			dr = clampf(value * 0.3, 3.0, 12.0)
	if "alcohol" in tags and not R.is_adult(npc_id):
		df = -6.0
		msg = "%s hands it back. \"I'm not old enough for that.\"" % who
	R.change(npc_id, df, dr, "gift_" + id)
	R.remember(npc_id, "gave me %s" % item_name(id).to_lower(), df)
	remove(id, 1)
	life.needs.change("social", 6.0)
	stats.gifts_given = int(stats.gifts_given) + 1
	return {"ok": true, "message": msg, "friendship": df, "romance": dr}


# ----------------------------------------------------------------------------- cooking
## Recipes and whether you can make them now: [{recipe, ok, reason, missing: {id: n}}]
func recipe_status() -> Array:
	var out: Array = []
	var life := _life()
	var lvl: int = life.skills.level("cooking") if life else 0
	for r in recipes:
		var missing := {}
		for ing in r.ingredients:
			var have := count(str(ing)) + count(str(ing), home_storage_id())
			if have < int(r.ingredients[ing]):
				missing[ing] = int(r.ingredients[ing]) - have
		var reason := ""
		if not has_kitchen():
			reason = "Cook at home"
		elif lvl < int(r.get("skill", 0)):
			reason = "Cooking level %d needed" % int(r.skill)
		elif not missing.is_empty():
			reason = "Missing " + ", ".join(missing.keys().map(func(k): return item_name(str(k)).to_lower()))
		out.append({"recipe": r, "ok": reason == "", "reason": reason, "missing": missing})
	return out


## Cooks a recipe from your bag and home storage. Meals go into home storage (one
## serving into your bag when it fits) as an item "meal:<recipe id>".
func cook(recipe_id: String) -> Dictionary:
	var r: Dictionary = {}
	for x in recipes:
		if str(x.id) == recipe_id:
			r = x
	if r.is_empty():
		return {"ok": false, "reason": "Unknown recipe"}
	for st in recipe_status():
		if str(st.recipe.id) == recipe_id and not st.ok:
			return {"ok": false, "reason": st.reason}
	var life := _life()
	var lvl: int = life.skills.level("cooking") if life else 0
	var keep_chance := float(r.get("keeps_ingredients_chance", 0.0))
	for ing in r.ingredients:
		var need := int(r.ingredients[ing])
		if keep_chance > 0.0 and rng.randf() < keep_chance:
			continue
		var took := remove(str(ing), need, home_storage_id())
		if took < need:
			remove(str(ing), need - took)
	var minutes := float(r.minutes)
	var burn := clampf(0.18 - 0.03 * (lvl - int(r.get("skill", 0))), 0.0, 0.18)
	var burnt := rng.randf() < burn
	var quality := clampf(0.55 + 0.06 * lvl + (-0.35 if burnt else 0.0), 0.2, 1.15)
	if life:
		life.clock.advance_minutes(minutes)
		life.skills.add_xp("cooking", float(r.get("xp", 5)))
		life.needs.change("fun", 3.0)
	var meal_id := _ensure_meal_item(r, quality)
	var servings := int(r.get("servings", 1))
	var into_bag := 1 if room_for(meal_id) else 0
	if into_bag > 0:
		add(meal_id, 1)
	if servings - into_bag > 0:
		add(meal_id, servings - into_bag, {"to": home_storage_id()})
	stats.meals_cooked = int(stats.meals_cooked) + 1
	var msg := "You cook %s." % str(r.name).to_lower()
	if burnt:
		msg = "You burn the %s a bit. Still edible." % str(r.name).to_lower()
	if servings > 1:
		msg += " %d servings (leftovers go in the fridge)." % servings
	changed.emit()
	return {"ok": true, "message": msg, "item": meal_id, "burnt": burnt}


## Home-cooked meals are items too, generated from the recipe and quality.
func _ensure_meal_item(r: Dictionary, quality: float) -> String:
	var tier := "good" if quality >= 0.85 else ("ok" if quality >= 0.5 else "burnt")
	var id := "meal_%s_%s" % [str(r.id), tier]
	if items.has(id):
		return id
	var drink: bool = r.get("drink", false)
	var needs := {}
	for k in ["hunger", "energy", "fun"]:
		if r.has(k):
			needs[k] = float(r[k]) * (quality if k != "energy" else 1.0)
	if drink:
		needs["bladder"] = -6.0
	items[id] = {"id": id, "name": str(r.name) + {"good": " (delicious)", "ok": "", "burnt": " (burnt)"}[tier],
		"cat": "drink" if drink else "food", "price": 0, "kg": 0.4, "stack": 8, "exp_days": 1 if drink else 4,
		"use": {"minutes": 5 if drink else 15, "needs": needs}, "stores": [], "tags": r.get("tags", []) + ["homemade"],
		"gift": 6 if tier == "good" else 0, "homemade": true, "recipe": str(r.id), "quality": quality}
	return id


# ----------------------------------------------------------------------------- stores
func _hash01(s: String) -> float:
	return float(abs(s.hash()) % 1000) / 1000.0


## Store profile for a building (empty when it sells nothing). Adds id, name, building_id.
func store_for_building(bid: String) -> Dictionary:
	if bid == "" or not has_node("/root/CityData"):
		return {}
	var b: Dictionary = CityData.building(bid)
	var biz: Variant = b.get("business")
	if not (biz is Dictionary):
		return {}
	var t := str(biz.get("type", ""))
	var nm := str(biz.get("name", ""))
	var key := ""
	if t == "retail":
		key = "general"
		for kw in _store_cfg.get("retail_keywords", []):
			if nm.contains(str(kw[0])):
				key = str(kw[1])
				break
	elif t == "clothing":
		key = "clothing_mid"
		for kw in _store_cfg.get("clothing_keywords", []):
			if nm.contains(str(kw[0])):
				key = str(kw[1])
				break
	else:
		key = str(_store_cfg.get("by_business_type", {}).get(t, ""))
	if key == "" or not store_profiles.has(key):
		return {}
	var p: Dictionary = (store_profiles[key] as Dictionary).duplicate(true)
	p["id"] = bid
	p["profile"] = key
	p["building_id"] = bid
	p["name"] = nm
	p["price_mult"] = float(p.price_mult) * (0.92 + 0.16 * _hash01(bid))
	return p


func online_store() -> Dictionary:
	var p: Dictionary = (store_profiles.get("online", {}) as Dictionary).duplicate(true)
	p["id"] = "online"
	p["profile"] = "online"
	p["name"] = "Mount Market (online)"
	return p


func store_here() -> Dictionary:
	var life := _life()
	if life == null:
		return {}
	return store_for_building(str(life.place.get("building_id", "")))


func store_open(st: Dictionary) -> bool:
	var o: Array = st.get("open", [0, 24])
	var h := GameClock.hour_f if has_node("/root/GameClock") else 12.0
	var a := float(o[0])
	var b := float(o[1])
	if b >= 24.0 and b > 24.0:
		return h >= a or h < b - 24.0
	return h >= a and h < b


func hours_text(st: Dictionary) -> String:
	var o: Array = st.get("open", [0, 24])
	if int(o[0]) == 0 and int(o[1]) >= 24:
		return "Open 24 hours"
	return "Open %s to %s" % [_h(int(o[0])), _h(int(o[1]) % 24)]


static func _h(h: int) -> String:
	if h == 0:
		return "midnight"
	if h == 12:
		return "noon"
	return "%d %s" % [h % 12 if h % 12 != 0 else 12, "AM" if h < 12 else "PM"]


func stock(st: Dictionary) -> Array:
	var out: Array = []
	var tags: Array = st.get("stock", [])
	for id in item_order:
		var d: Dictionary = items[id]
		if float(d.get("price", 0)) <= 0.0:
			continue
		for s in d.get("stores", []):
			if s in tags:
				out.append(id)
				break
	return out


func price_at(st: Dictionary, id: String) -> float:
	var base := float(def(id).get("price", 0))
	var p := base * float(st.get("price_mult", 1.0))
	# Small per-item variation so the same thing costs a bit more or less across town.
	p *= 0.96 + 0.08 * _hash01(str(st.get("id", "")) + id)
	return snappedf(maxf(p, 0.25), 0.01) if p < 20.0 else snappedf(p, 0.5)


## Pays through Bank.charge when the economy autoload exists, else Life.money.
## method: "cash" | "card" | "auto".
func pay(amount: float, memo: String, method: String = "auto", category: String = "shopping") -> bool:
	if amount <= 0.0:
		return true
	var bank := get_node_or_null("/root/Bank")
	if bank and bank.has_method("charge"):
		return bool(bank.charge(amount, memo, category, method))
	var life := _life()
	if life == null:
		return false
	var m = life.money
	match method:
		"cash":
			if m.cash + 0.0001 < amount:
				return false
			m.cash = snappedf(m.cash - amount, 0.01)
			m._log(-amount, memo + " (cash)")
			return true
		"card":
			if m.bank + 0.0001 < amount:
				return false
			m.bank = snappedf(m.bank - amount, 0.01)
			m._log(-amount, memo + " (card)")
			return true
	return m.spend(amount, memo)


func funds(method: String) -> float:
	var bank := get_node_or_null("/root/Bank")
	if bank and bank.has_method("cash") and bank.has_method("checking"):
		return float(bank.cash()) if method == "cash" else float(bank.checking())
	var life := _life()
	if life == null:
		return 0.0
	return float(life.money.cash) if method == "cash" else float(life.money.bank)


## Buys lines [{id, qty, color}] at a store. Things that don't fit in your bag go to
## home storage when deliver_home (always for online orders). Returns {ok, reason, total, message}.
func buy(st: Dictionary, lines: Array, method: String, deliver_home: bool = false) -> Dictionary:
	if lines.is_empty():
		return {"ok": false, "reason": "Your cart is empty"}
	if st.get("profile", "") != "online" and not store_open(st):
		return {"ok": false, "reason": "Closed. " + hours_text(st)}
	var total := 0.0
	var kg := 0.0
	for l in lines:
		var id := str(l.id)
		if def(id).get("age21", false) and _player_age() < 21:
			return {"ok": false, "reason": "The cashier checks your ID. You're under 21."}
		total += price_at(st, id) * int(l.qty)
		if str(def(id).get("cat", "")) != "clothing":
			kg += float(def(id).get("kg", 0.3)) * int(l.qty)
	total = snappedf(total, 0.01)
	var online: bool = st.get("profile", "") == "online"
	if not online and not deliver_home and carry_kg() + kg > capacity_kg() + 0.001:
		var bonus := 0.0
		for l in lines:
			bonus = maxf(bonus, float(def(str(l.id)).get("carry_bonus_kg", 0.0)))
		if carry_kg() + kg > capacity_kg() + bonus + 0.001:
			return {"ok": false, "reason": "Too heavy to carry (%.1f of %.0f kg). Choose home delivery." % [carry_kg() + kg, capacity_kg()]}
	var cat := str(st.get("category", "shopping"))
	var memo := str(st.get("name", "Store"))
	if not pay(total, memo, method, cat):
		return {"ok": false, "reason": "Not enough %s." % ("cash" if method == "cash" else "money in your account")}
	stats.spent = float(stats.spent) + total
	var new_clothes := false
	if online:
		deliveries.append({"arrive": now() + float(st.get("delivery_minutes", 120)), "lines": lines.duplicate(true)})
	else:
		for l in lines:
			var id := str(l.id)
			if str(def(id).get("cat", "")) == "clothing":
				for i in int(l.qty):
					add_clothing(id, int(l.get("color", -1)))
				new_clothes = true
			elif deliver_home:
				add(id, int(l.qty), {"to": home_storage_id()})
			else:
				var got := add(id, int(l.qty))
				if got < int(l.qty):
					add(id, int(l.qty) - got, {"to": home_storage_id()})
	var life := _life()
	if new_clothes and life:
		# New clothes freshen your style for a month (Life's attractiveness model).
		var best := 0.0
		for l in lines:
			best = maxf(best, float(def(str(l.id)).get("clothing", {}).get("quality", 0.0)))
		life.body.buy_outfit(maxf(best, outfit_quality()))
		life.needs.change("fun", 6.0)
	purchased.emit(st, lines, total, method)
	changed.emit()
	var msg := "Paid $%.2f at %s." % [total, memo]
	if online:
		msg = "Order placed: $%.2f. It arrives at your home in about %d hours." % [total, int(float(st.get("delivery_minutes", 120)) / 60.0)]
	elif deliver_home:
		msg += " Delivered to your home."
	return {"ok": true, "total": total, "message": msg}


func _check_deliveries() -> void:
	var arrived: Array = []
	for i in range(deliveries.size() - 1, -1, -1):
		if now() >= float(deliveries[i].arrive):
			arrived.append(deliveries[i])
			deliveries.remove_at(i)
	for d in arrived:
		for l in d.lines:
			var id := str(l.id)
			if str(def(id).get("cat", "")) == "clothing":
				for k in int(l.qty):
					add_clothing(id, int(l.get("color", -1)))
			else:
				add(id, int(l.qty), {"to": home_storage_id()})
		delivery_arrived.emit(d.lines)
		var phone := get_node_or_null("/root/Phone")
		if phone and phone.has_method("notify"):
			phone.notify("shop", "Delivered", "Your Mount Market order was left at your home.")


## Walk out without paying (small items only). Reports a shoplifting attempt to Law.
func shoplift(st: Dictionary, id: String) -> Dictionary:
	var law := get_node_or_null("/root/Law")
	var life := _life()
	var stealth: int = life.skills.level("stealth") if life else 0
	var value := price_at(st, id)
	if value > 60.0:
		return {"ok": false, "reason": "Too big to hide"}
	var caught := rng.randf() < clampf(0.45 - 0.04 * stealth + value / 300.0, 0.08, 0.8)
	var outcome: Dictionary = {}
	if law and law.has_method("commit"):
		outcome = law.commit("shoplifting", {"success": not caught, "value": value, "building_id": str(st.get("building_id", ""))})
	if life:
		life.skills.add_xp("stealth", 6.0)
	if caught:
		return {"ok": false, "caught": true, "reason": "The clerk saw that. \"Hey! Put it back!\""}
	if str(def(id).get("cat", "")) == "clothing":
		add_clothing(id)
	else:
		add(id, 1, {"force": true})
	return {"ok": true, "message": "You slip the %s into your bag." % item_name(id).to_lower(), "outcome": outcome}


# ----------------------------------------------------------------------------- Life actions
func _register_life_actions() -> void:
	var life := _life()
	if life == null or life.get("actions") == null:
		return
	var A = life.actions
	var shop_places: Array = ["clothing", "retail", "bakery", "cafe", "deli", "tacos", "pizza", "takeout", "florist", "bookstore", "hardware", "diner"]
	A.register({"id": "inv_shop", "name": "Browse the shelves", "category": "shopping", "target": "place", "minutes": 0,
		"place": shop_places, "description": "See what this store sells, compare prices, pay cash or card."})
	A.set_check("inv_shop", func(_d, _t):
		var st := store_here()
		if st.is_empty(): return "Nothing for sale here"
		if not store_open(st): return "Closed. " + hours_text(st)
		return "")
	A.set_handler("inv_shop", func(_d, _t, res):
		open_shop(store_here())
		return res)
	A.register({"id": "inv_bag", "name": "Check your bag", "category": "self", "target": "self", "minutes": 0,
		"description": "Eat, drink, use or drop what you carry."})
	A.set_handler("inv_bag", func(_d, _t, res):
		open_inventory()
		return res)
	A.register({"id": "inv_change_clothes", "name": "Change clothes", "category": "home", "target": "self", "minutes": 0,
		"description": "Pick what to wear or put on a saved outfit."})
	A.set_check("inv_change_clothes", func(_d, _t): return can_change_clothes())
	A.set_handler("inv_change_clothes", func(_d, _t, res):
		open_wardrobe()
		return res)
	A.register({"id": "inv_cook", "name": "Cook with your groceries", "category": "food", "target": "self", "minutes": 0,
		"description": "Turn ingredients into meals and leftovers."})
	A.set_check("inv_cook", func(_d, _t): return "" if has_kitchen() else "Cook at home")
	A.set_handler("inv_cook", func(_d, _t, res):
		open_kitchen()
		return res)
	A.register({"id": "inv_shop_online", "name": "Order online for delivery", "category": "shopping", "target": "self", "minutes": 0,
		"description": "Groceries and goods delivered to your home in about two hours."})
	A.set_handler("inv_shop_online", func(_d, _t, res):
		open_shop(online_store())
		return res)
	A.register({"id": "inv_give_gift", "name": "Give a gift", "category": "social", "target": "npc", "minutes": 1,
		"description": "Give them something from your bag."})
	A.set_check("inv_give_gift", func(_d, _t): return "" if not gift_options().is_empty() else "Nothing giftable in your bag")
	A.set_handler("inv_give_gift", func(_d, t, res):
		var nid: String = A.npc_id(t)
		if nid != "":
			open_gift_picker(nid)
		return res)


# ----------------------------------------------------------------------------- UI entry points
func _open(script_path: String, setup: Callable = Callable()) -> Control:
	if not has_node("/root/UI"):
		return null
	var c: Control = load(script_path).new()
	if setup.is_valid():
		setup.call(c)
	UI.open_panel(c)
	return c


func open_inventory(tab: String = "") -> void:
	if has_node("/root/UI") and UI.is_panel_open():
		return
	_open("res://inventory/ui/inventory_panel.gd", func(c): c.start_tab = tab)


func open_shop(st: Dictionary) -> void:
	if st.is_empty():
		return
	_open("res://inventory/ui/shop_panel.gd", func(c): c.store = st)


func open_wardrobe() -> void:
	_open("res://inventory/ui/wardrobe_panel.gd")


func open_kitchen() -> void:
	_open("res://inventory/ui/kitchen_panel.gd")


func open_gift_picker(npc_id: String) -> void:
	_open("res://inventory/ui/gift_panel.gd", func(c): c.npc_id = npc_id)


func _unhandled_input(event: InputEvent) -> void:
	if not has_node("/root/GameState") or not GameState.in_game:
		return
	if event.is_action_pressed("inventory") and not UI.is_panel_open():
		open_inventory()
		get_viewport().set_input_as_handled()


# ----------------------------------------------------------------------------- new game / save
func _on_game_started() -> void:
	if _loaded:
		_loaded = false
		return
	new_game()


func new_game() -> void:
	carried.clear()
	storages.clear()
	wardrobe.clear()
	worn.clear()
	outfits.clear()
	status.clear()
	deliveries.clear()
	stats = {"meals_cooked": 0, "items_eaten": 0, "spent": 0.0, "gifts_given": 0}
	_uid_seq = 1
	for id in ["phone", "wallet", "house_keys", "backpack"]:
		add(id, 1, {"force": true})
	add("granola_bar", 2)
	add("water_bottle", 1)
	var p: Dictionary = GameState.player_profile if has_node("/root/GameState") else {}
	var female: bool = str(p.get("sex", "male")) == "female"
	var shirt := int(p.get("shirt_color", 0))
	var pants := int(p.get("pants_color", 3))
	worn["top"] = add_clothing("tee_basic", shirt)
	worn["bottom"] = add_clothing("jeans", pants)
	worn["shoes"] = add_clothing("sneakers", 9)
	add_clothing("tee_basic", 2)
	add_clothing("joggers", 5)
	add_clothing("flannel" if not female else "blouse", 1)
	add_clothing("denim_jacket", 1)
	outfits.append({"name": "Everyday", "worn": worn.duplicate()})
	(func():
		# Home storage once Home has assigned the starter apartment (deferred there too).
		var sid := home_storage_id()
		for pair in [["eggs", 1], ["bread", 1], ["pasta", 2], ["pasta_sauce", 1], ["milk", 1], ["coffee_beans", 1], ["instant_noodles", 3]]:
			add(str(pair[0]), int(pair[1]), {"to": sid})
		_after_outfit_change()).call_deferred()


func save_data() -> Dictionary:
	end_preview()
	var homemade := {}
	for id in items:
		if items[id].get("homemade", false):
			homemade[id] = items[id]
	return {"version": 1, "carried": carried.duplicate(true), "storages": storages.duplicate(true),
		"wardrobe": wardrobe.duplicate(true), "worn": worn.duplicate(), "outfits": outfits.duplicate(true),
		"status": status.duplicate(), "deliveries": deliveries.duplicate(true), "stats": stats.duplicate(),
		"uid_seq": _uid_seq, "homemade": homemade}


func load_data(d: Dictionary) -> void:
	_loaded = true
	for id in d.get("homemade", {}):
		items[str(id)] = d.homemade[id]
	carried = _clean_entries(d.get("carried", []))
	storages = {}
	var st: Dictionary = d.get("storages", {})
	for k in st:
		storages[str(k)] = _clean_entries(st[k])
	wardrobe = []
	for w in d.get("wardrobe", []):
		if items.has(str(w.get("id", ""))):
			wardrobe.append({"uid": int(w.uid), "id": str(w.id), "color": int(w.get("color", 0)), "bought": float(w.get("bought", 0.0))})
	worn = {}
	var wd: Dictionary = d.get("worn", {})
	for s in wd:
		worn[str(s)] = int(wd[s])
	outfits = d.get("outfits", []).duplicate(true)
	status = d.get("status", {}).duplicate()
	deliveries = d.get("deliveries", []).duplicate(true)
	var sd: Dictionary = d.get("stats", {})
	for k in sd:
		stats[k] = sd[k]
	_uid_seq = maxi(int(d.get("uid_seq", 1)), 1)
	for w in wardrobe:
		_uid_seq = maxi(_uid_seq, int(w.uid) + 1)
	(func(): _after_outfit_change()).call_deferred()
	changed.emit()


func _clean_entries(list: Array) -> Array:
	var out: Array = []
	for e in list:
		if e is Dictionary and items.has(str(e.get("id", ""))) and int(e.get("qty", 0)) > 0:
			out.append({"id": str(e.id), "qty": int(e.qty), "exp": float(e.get("exp", -1.0))})
	return out
