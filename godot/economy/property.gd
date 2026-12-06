extends Node
## Property autoload: `Property="*res://economy/property.gd"`.
##
## Real estate built from the city's existing interiors (rooms.json):
##   * apartment  - a one-bedroom flat over the shops (floor 1), rent only
##   * condo      - a flat on floor 2+ of a downtown building, rent or buy (HOA dues)
##   * house      - a whole house (every room in the building), rent or buy, driveway garage
##   * luxury     - the biggest houses (Cameron Heights especially), 2-3 car garage
##   * roomshare  - the starter room you begin the game renting (Home autoload)
## Leases (deposit, weekly rent, give notice, eviction when rent goes unpaid), purchases
## (offers and counteroffers, cash or mortgage, closing costs), selling, renting out to tenants,
## utilities / insurance / property tax / HOA bills through Bank, garages and deck parking
## permits for the vehicle system, furniture you buy and place yourself, and a cash safe.
## See economy/INTERFACES.md.

signal changed
signal garages_changed
signal moved_in(pid: String)

const KINDS := ["apartment", "condo", "house", "luxury", "roomshare"]
const KIND_NAMES := {"apartment": "Apartment", "condo": "Condo", "house": "House", "luxury": "Luxury home", "roomshare": "Room in a shared flat"}
## Dollars per square metre by district (sale price), before kind multipliers and the market index.
const PPM2 := {"residential_north": 2650.0, "cameron_heights": 3500.0, "carrburg": 2250.0, "toadstool": 2400.0,
	"hamilton_strip": 3300.0, "rosemary_row": 2900.0, "battle_ravine": 2600.0}
const KIND_MULT := {"apartment": 1.0, "condo": 1.08, "house": 1.0, "luxury": 1.3, "roomshare": 1.0}
## Weekly rent as a share of the sale price (about 6% a year gross).
const RENT_YIELD := 0.06 / 52.0
const DEPOSIT_WEEKS := 2
const DOWN_PAYMENT := {"condo": 0.05, "house": 0.10, "luxury": 0.20, "apartment": 0.10}
const CLOSING_COST := 0.02
const SELL_FEES := 0.06
const MORTGAGE_WEEKS := 1560     # 30 years of weekly payments
const MANAGER_FEE := 0.08
const PARKING_PERMIT_WEEKLY := 22.0
const EVICTION_NOTICE_DAYS := 7
const EVICTION_DAYS := 14
const FORECLOSURE_MISSED := 4
const ROOMSHARE_RENT := 150.0
## Share of the catalogue on the market in a given week.
const LISTED_SHARE := {"apartment": 0.35, "condo": 0.3, "house": 0.22, "luxury": 0.35}

## pid -> catalogue entry (see _make_unit)
var catalog: Dictionary = {}
var _room_to_pid: Dictionary = {}
var _building_units: Dictionary = {}   # building id -> [pid]
var _decks: Array = []                 # parking deck building ids
## pid -> holding: {pid, tenure: lease|owned, since_day, weekly_rent, deposit, price_paid, loan_id,
##   notice_day, tenant: {name, weekly}|{}, for_sale: {asking, listed_day}|{}, parking: {deck, spot}|{},
##   decor: {placed: [], hidden: []}, storage: [model ids], safe: float, evict_notice: bool}
var holdings: Dictionary = {}
## pid where the player lives (Home.room_id is one of its bedrooms). "" = nowhere.
var home_pid := ""
## district -> market index (1.0 at the start; drifts every week)
var market: Dictionary = {}
var _offers_today: Dictionary = {}   # pid -> count
var _sold_to_npc: Dictionary = {}    # pid -> week it was sold to someone else
var _loaded := false
var _decor: Node = null              # DecorManager (economy/decor_manager.gd)


func _ready() -> void:
	_build_catalog()
	GameState.register_saveable("property", self)
	GameState.game_started.connect(_on_game_started)
	GameState.world_ready.connect(_on_world_ready)
	GameClock.day_passed.connect(_on_day)
	var home := get_node_or_null("/root/Home")
	if home:
		home.home_changed.connect(_on_home_changed)
	_hook_bank.call_deferred()
	_register_life_actions.call_deferred()


func _hook_bank() -> void:
	var bank := get_node_or_null("/root/Bank")
	if bank:
		bank.bill_overdue.connect(_on_bill_overdue)
		bank.bill_paid.connect(_on_bill_paid)


func _on_game_started() -> void:
	if _loaded:
		_loaded = false
		return
	holdings.clear()
	home_pid = ""
	market.clear()
	_sold_to_npc.clear()
	_offers_today.clear()
	changed.emit()
	garages_changed.emit()


func _on_world_ready(world: Node3D) -> void:
	var w: Node3D = load("res://economy/world/economy_world.gd").new()
	w.name = "EconomyWorld"
	world.add_child(w)
	_decor = load("res://economy/decor_manager.gd").new()
	_decor.name = "DecorManager"
	world.add_child(_decor)


# --- Catalogue -------------------------------------------------------------------------

func _build_catalog() -> void:
	var by_bld := {}
	for r in CityData.all_rooms():
		var bid := str(r.get("buildingId", ""))
		if not by_bld.has(bid):
			by_bld[bid] = []
		by_bld[bid].append(r)
	for b in CityData.buildings:
		var bid := str(b.get("id", ""))
		var typ := str(b.get("typology", ""))
		if typ == "parking":
			_decks.append(bid)
		var rooms: Array = by_bld.get(bid, [])
		if typ == "house" and not bid.begins_with("LM"):
			var beds := rooms.filter(func(r): return str(r.roomType) == "bedroom")
			if beds.is_empty():
				continue
			_make_unit(bid + ":H", b, rooms, "house", beds.size())
		elif typ in ["downtown_commercial", "bar", "diner"]:
			var floors := {}
			for r in rooms:
				if str(r.roomType).begins_with("apartment_"):
					var f := int(r.floor)
					if not floors.has(f):
						floors[f] = []
					floors[f].append(r)
			for f in floors:
				var fr: Array = floors[f]
				var nb := fr.filter(func(r): return str(r.roomType) == "apartment_bed").size()
				if nb == 0:
					continue
				_make_unit("%s:F%d" % [bid, f], b, fr, "apartment" if f <= 1 else "condo", nb)


func _make_unit(pid: String, b: Dictionary, rooms: Array, kind: String, bedrooms: int) -> void:
	var area := 0.0
	var ids: Array = []
	var bed_room := ""
	for r in rooms:
		if str(r.roomType) in ["stair", "elevator_lobby", "corridor", "mechanical"]:
			area += float(r.areaM2) * 0.5
		else:
			area += float(r.areaM2)
		ids.append(str(r.roomId))
		if bed_room == "" and str(r.roomType) in ["bedroom", "apartment_bed"]:
			bed_room = str(r.roomId)
	var district := str(b.get("district", ""))
	if kind == "house" and (area >= 330.0 or (district == "cameron_heights" and area >= 270.0)):
		kind = "luxury"
	var bname := str(b.get("name")) if b.get("name") is String else ""
	if bname == "":
		bname = street_address(str(b.id), district)
	var label := ""
	if kind in ["apartment", "condo"]:
		label = "%s, Unit %d" % [bname, int(rooms[0].floor) * 100 + 1]
	else:
		label = bname
	var floors := {}
	for r in rooms:
		floors[int(r.floor)] = true
	var base := area * float(PPM2.get(district, 2600.0)) * float(KIND_MULT[kind])
	if kind == "condo":
		base *= 1.0 + 0.03 * (int(rooms[0].floor) - 2)
	var u := {
		"id": pid, "name": label, "kind": kind, "kind_name": KIND_NAMES[kind], "building_id": str(b.id),
		"district": district, "bedrooms": bedrooms, "baths": rooms.filter(func(r): return "bath" in str(r.roomType)).size(),
		"area_m2": snappedf(area, 0.1), "floors": floors.size(), "rooms": ids, "bed_room": bed_room,
		"base_price": round(base / 1000.0) * 1000.0,
		"garage_capacity": 0 if kind in ["apartment", "condo"] else (3 if area >= 400.0 else (2 if kind == "luxury" else 1)),
		"hoa_weekly": 45.0 if kind == "condo" else 0.0,
	}
	catalog[pid] = u
	for id in ids:
		_room_to_pid[id] = pid
	if not _building_units.has(u.building_id):
		_building_units[u.building_id] = []
	_building_units[u.building_id].append(pid)


const STREETS := {
	"residential_north": ["Rosemary St", "Pinecrest Ln", "Bolinwood Dr", "Hillcrest Ave", "North Columbia St", "Henderson St"],
	"cameron_heights": ["Cameron Ave", "Laurel Hill Rd", "Ridgecrest Ct", "Gracewood Pl", "Old Mill Ridge"],
	"carrburg": ["Miller's Run Rd", "Weaver St", "Mill Village Ln", "Loom Row", "Depot St"],
	"toadstool": ["Ghoulgrave Ln", "Toadstool Way", "Hollyknoll Rd"],
	"hamilton_strip": ["Hamilton St"], "rosemary_row": ["Rosemary St"],
}


## A believable street address for a building without a name.
static func street_address(bid: String, district: String) -> String:
	var list: Array = STREETS.get(district, ["Founders Rd", "Raleigh Pike", "Manor Dr"])
	var h := absi(hash(bid + "addr"))
	return "%d %s" % [100 + (h % 860), list[(h / 860) % list.size()]]


func get_unit(pid: String) -> Dictionary:
	return catalog.get(pid, {})


func unit_of_room(room_id: String) -> String:
	return str(_room_to_pid.get(room_id, ""))


func units_in_building(bid: String) -> Array:
	return _building_units.get(bid, [])


func market_index(district: String) -> float:
	return float(market.get(district, 1.0))


## Current market value (sale price).
func value_of(pid: String) -> float:
	var u := get_unit(pid)
	if u.is_empty():
		return 0.0
	if u.kind == "roomshare":
		return 0.0
	return round(float(u.base_price) * market_index(str(u.district)) / 1000.0) * 1000.0


func rent_of(pid: String) -> float:
	var u := get_unit(pid)
	if u.is_empty():
		return 0.0
	if u.kind == "roomshare":
		return ROOMSHARE_RENT
	return round(value_of(pid) * RENT_YIELD / 5.0) * 5.0


## Utilities per week: electricity (more in summer and winter), water, internet.
func utilities_of(pid: String) -> float:
	var u := get_unit(pid)
	if u.is_empty() or u.kind == "roomshare":
		return 0.0
	var week_of_year := ((GameClock.day - 1) / 7) % 52
	var season := 1.0 + 0.35 * absf(cos(week_of_year / 52.0 * TAU))   # peaks mid-winter and mid-summer
	return snappedf(15.0 + float(u.area_m2) * 0.09 * season + 12.0, 0.01)


func insurance_of(pid: String, owned: bool) -> float:
	if not owned:
		return 4.0
	return snappedf(value_of(pid) * 0.0042 / 52.0, 0.01)


func property_tax_of(pid: String) -> float:
	return snappedf(value_of(pid) * 0.0107 / 52.0, 0.01)


func _week() -> int:
	return (GameClock.day - 1) / 7


## Is this unit on the market this week (and not the player's)?
func is_listed(pid: String) -> bool:
	var u := get_unit(pid)
	if u.is_empty() or u.kind == "roomshare" or holdings.has(pid):
		return false
	if int(_sold_to_npc.get(pid, -99)) == _week():
		return false
	var h := absi(hash(pid + ":" + str(_week())))
	return float(h % 1000) / 1000.0 < float(LISTED_SHARE.get(u.kind, 0.25))


func for_sale(pid: String) -> bool:
	var k := str(get_unit(pid).get("kind", ""))
	return k in ["condo", "house", "luxury"]


func for_rent(pid: String) -> bool:
	var k := str(get_unit(pid).get("kind", ""))
	if k == "apartment":
		return true
	return k in ["condo", "house", "luxury"] and absi(hash(pid + "rent")) % 3 != 0


## The market this week. filter: {kind, district, for_sale: bool, for_rent: bool, max_rent, max_price}
## -> [{id, name, kind, kind_name, building_id, district, bedrooms, baths, area_m2, rent_weekly,
##      price, for_sale, for_rent, tour_position, garage_capacity, status}]
func listings(filter: Dictionary = {}) -> Array:
	var out: Array = []
	for pid in catalog:
		if not is_listed(pid):
			continue
		var u: Dictionary = catalog[pid]
		if filter.has("kind") and str(filter.kind) != "" and u.kind != filter.kind:
			continue
		if filter.has("district") and str(filter.district) != "" and u.district != filter.district:
			continue
		var fs := for_sale(pid)
		var fr := for_rent(pid)
		if filter.get("for_sale", false) and not fs:
			continue
		if filter.get("for_rent", false) and not fr:
			continue
		var e := listing(pid)
		if filter.has("max_rent") and fr and float(e.rent_weekly) > float(filter.max_rent):
			continue
		if filter.has("max_price") and fs and float(e.price) > float(filter.max_price):
			continue
		out.append(e)
	out.sort_custom(func(a, b): return float(a.price if a.for_sale else a.rent_weekly * 2000) < float(b.price if b.for_sale else b.rent_weekly * 2000))
	return out


func listing(pid: String) -> Dictionary:
	var u: Dictionary = catalog.get(pid, {})
	if u.is_empty():
		return {}
	var e := u.duplicate()
	e.erase("rooms")
	e["rent_weekly"] = rent_of(pid)
	e["price"] = value_of(pid)
	e["for_sale"] = for_sale(pid)
	e["for_rent"] = for_rent(pid)
	e["tour_position"] = entry_position(pid)
	e["status"] = "yours" if holdings.has(pid) else ("listed" if is_listed(pid) else "off_market")
	e["utilities_weekly"] = utilities_of(pid)
	return e


## Another system sold this unit (the real estate agent job). It leaves the market this week.
func npc_sale(pid: String, _price: float) -> bool:
	if not is_listed(pid):
		return false
	_sold_to_npc[pid] = _week()
	changed.emit()
	return true


# --- Positions --------------------------------------------------------------------------

## Just inside the unit's door (bedroom door if possible): where tours and "go home" arrive.
func entry_position(pid: String) -> Vector3:
	var u := get_unit(pid)
	if u.is_empty():
		return Vector3.ZERO
	var rid: String = str(u.bed_room)
	var best := ""
	for id in u.rooms:
		var t := str(CityData.room(id).get("roomType", ""))
		if t in ["living", "apartment_living"]:
			best = id
			break
	return _inside_door(best if best != "" else rid)


static func _inside_door(rid: String) -> Vector3:
	var r: Dictionary = CityData.room(rid)
	var rc: Array = r.get("rect", [])
	if rc.size() < 4:
		return CityData.room_world_center(rid) + Vector3(0, 0.1, 0)
	var y := float(r.get("y", 0.0))
	var center := Vector3((rc[0] + rc[2]) * 0.5, y, (rc[1] + rc[3]) * 0.5)
	var local := center
	for o in r.get("openings", []):
		if str(o.get("type", "")) == "door":
			var dp: Array = o.position
			var door := Vector3(float(dp[0]), y, float(dp[2]))
			var dir := center - door
			dir.y = 0.0
			local = door + dir.normalized() * minf(0.9, dir.length())
			break
	return CityData.building_transform(str(r.buildingId)) * local + Vector3(0, 0.1, 0)


## Street-side point in front of a building (local -z is the street).
static func front_of(bid: String, out_m: float = 2.5) -> Vector3:
	var b: Dictionary = CityData.building(bid)
	var fp: Array = b.get("footprintCm", [0, 0])
	return CityData.building_transform(bid) * Vector3(float(fp[0]) / 200.0, 0.0, -out_m)


## Which of the player's units is at a world position ("" if none).
func holding_at(pos: Vector3) -> String:
	var r: Dictionary = CityData.room_at(pos)
	if r.is_empty():
		return ""
	var pid := unit_of_room(str(r.roomId))
	if pid == "" and home_pid != "" and str(r.roomId) in get_unit(home_pid).get("rooms", []):
		pid = home_pid
	return pid if holdings.has(pid) else ""


func player_holding() -> String:
	var p := GameState.get_player()
	return holding_at(p.global_position) if p else ""


# --- Garages ----------------------------------------------------------------------------

## Every garage or parking spot the player has: [{id, property_id, name, position, yaw, capacity, kind}].
func garages() -> Array:
	var out: Array = []
	for pid in holdings:
		var u := get_unit(pid)
		var h: Dictionary = holdings[pid]
		if int(u.get("garage_capacity", 0)) > 0:
			var bid := str(u.building_id)
			var fp: Array = CityData.building(bid).get("footprintCm", [800, 800])
			var xf := CityData.building_transform(bid)
			# Beside the house, on the street side: a driveway pad.
			var pos := xf * Vector3(float(fp[0]) / 100.0 + 1.6, 0.0, -1.0)
			out.append({"id": "garage:" + pid, "property_id": pid, "name": "%s garage" % u.name, "position": pos,
				"yaw": xf.basis.get_euler().y, "capacity": int(u.garage_capacity), "kind": "house"})
		if not (h.get("parking", {}) as Dictionary).is_empty():
			var pk: Dictionary = h.parking
			out.append({"id": "deck:" + pid, "property_id": pid, "name": "%s, spot %d" % [CityData.building(str(pk.deck)).get("name", "Deck"), int(pk.spot)],
				"position": _deck_spot_position(str(pk.deck), int(pk.spot)), "yaw": CityData.building_transform(str(pk.deck)).basis.get_euler().y,
				"capacity": 1, "kind": "deck"})
	return out


func nearest_deck(pos: Vector3) -> String:
	var best := ""
	var bd := INF
	for d in _decks:
		var dd := pos.distance_to(CityData.building_transform(d).origin)
		if dd < bd:
			bd = dd
			best = d
	return best


func _deck_spot_position(deck: String, spot: int) -> Vector3:
	var rooms := CityData.rooms_for_building(deck).filter(func(r): return str(r.roomType) == "parking" and int(r.floor) == 0)
	if rooms.is_empty():
		return front_of(deck)
	var r: Dictionary = rooms[spot % rooms.size()]
	var rc: Array = r.rect
	var along := (spot / rooms.size()) % 8
	var local := Vector3(float(rc[0]) + 1.5 + along * 2.7, float(r.y) + 0.05, (float(rc[1]) + float(rc[3])) * 0.5)
	return CityData.building_transform(deck) * local


func buy_parking_permit(pid: String) -> String:
	if not holdings.has(pid):
		return "Not your place"
	var u := get_unit(pid)
	if int(u.get("garage_capacity", 0)) > 0:
		return "This place has its own garage"
	if not (holdings[pid].get("parking", {}) as Dictionary).is_empty():
		return "You already have a permit"
	var deck := nearest_deck(entry_position(pid))
	if deck == "":
		return "No parking deck nearby"
	var spot := absi(hash(pid)) % 24
	holdings[pid].parking = {"deck": deck, "spot": spot}
	_bank().add_recurring("parking:" + pid, PARKING_PERMIT_WEEKLY, 7, "Parking permit: %s" % CityData.building(deck).get("name", deck), "housing", true, 0)
	changed.emit()
	garages_changed.emit()
	return ""


func cancel_parking_permit(pid: String) -> void:
	if holdings.has(pid) and not (holdings[pid].get("parking", {}) as Dictionary).is_empty():
		holdings[pid].parking = {}
		_bank().remove_recurring("parking:" + pid)
		changed.emit()
		garages_changed.emit()


# --- Applying, buying, moving ---------------------------------------------------------------

func _bank() -> Node:
	return get_node("/root/Bank")


func _money_available() -> float:
	var b := _bank()
	return b.cash() + b.checking() + b.savings()


## "" if the player would be approved for a lease, otherwise the landlord's reason.
func lease_check(pid: String) -> String:
	if not is_listed(pid) or not for_rent(pid):
		return "Not for rent right now"
	var b := _bank()
	var rent := rent_of(pid)
	var upfront := rent * (DEPOSIT_WEEKS + 1)
	if _money_available() < upfront:
		return "You need %s up front (deposit + first week)" % b.fmt(upfront)
	var income: float = b.income_last(28) / 4.0
	var reserves: float = b.checking() + b.savings()
	if income < rent * 2.5 and reserves < rent * 12.0:
		return "Income must be 2.5x the rent (%s a week), or savings of %s" % [b.fmt(rent * 2.5), b.fmt(rent * 12.0)]
	if b.credit_score < 580:
		return "The landlord turned you down (credit score %d)" % b.credit_score
	return ""


## Signs a week-to-week lease. Pays the deposit and first week. Moves in when move_in is true.
func sign_lease(pid: String, move_in_now: bool = true) -> String:
	var why := lease_check(pid)
	if why != "":
		return why
	var b := _bank()
	var rent := rent_of(pid)
	if not _pay(rent * DEPOSIT_WEEKS, "Security deposit: %s" % get_unit(pid).name, "housing"):
		return "Payment failed"
	_pay(rent, "Rent: %s" % get_unit(pid).name, "housing")
	holdings[pid] = _new_holding(pid, "lease")
	holdings[pid].weekly_rent = rent
	holdings[pid].deposit = rent * DEPOSIT_WEEKS
	b.add_recurring("rent:" + pid, rent, 7, "Rent: %s" % get_unit(pid).name, "housing", true, 7)
	_add_running_bills(pid)
	if move_in_now:
		move_in(pid)
	changed.emit()
	garages_changed.emit()
	return ""


func _new_holding(pid: String, tenure: String) -> Dictionary:
	return {"pid": pid, "tenure": tenure, "since_day": GameClock.day, "weekly_rent": 0.0, "deposit": 0.0,
		"price_paid": 0.0, "loan_id": "", "notice_day": 0, "tenant": {}, "for_sale": {}, "parking": {},
		"decor": {"placed": [], "hidden": []}, "storage": [], "safe": 0.0, "evict_notice": false}


func _add_running_bills(pid: String) -> void:
	var b := _bank()
	var u := get_unit(pid)
	var owned: bool = holdings[pid].tenure == "owned"
	if u.kind != "roomshare":
		b.add_recurring("utilities:" + pid, utilities_of(pid), 7, "Utilities: %s" % u.name, "utilities")
	b.add_recurring("insurance:" + pid, insurance_of(pid, owned), 7, ("Homeowners insurance: %s" if owned else "Renters insurance: %s") % u.name, "insurance")
	if owned:
		b.add_recurring("tax:" + pid, property_tax_of(pid), 7, "Property tax: %s" % u.name, "housing")
		if float(u.hoa_weekly) > 0.0:
			b.add_recurring("hoa:" + pid, float(u.hoa_weekly), 7, "HOA dues: %s" % u.name, "housing")


func _remove_bills(pid: String) -> void:
	var b := _bank()
	for k in ["rent", "utilities", "insurance", "tax", "hoa", "parking"]:
		b.remove_recurring(k + ":" + pid)


func _pay(amount: float, memo: String, cat: String) -> bool:
	var b := _bank()
	for m in ["checking", "cash"]:
		if b.charge(amount, memo, cat, m):
			return true
	# Split across checking, savings and cash for big amounts.
	if _money_available() + 0.001 < amount:
		return false
	var need := amount
	if b.savings() > 0.0:
		var from_sav := minf(b.savings(), maxf(0.0, need - b.checking()))
		if from_sav > 0.0:
			b.transfer("savings", "checking", from_sav)
	if b.checking() < need:
		b.transfer("cash", "checking", minf(b.cash(), need - b.checking()))
	return b.charge(amount, memo, cat, "checking")


## Seller's response to an offer: {result: accepted|countered|rejected, price, message}.
## Three offers per listing per day.
func make_offer(pid: String, offer: float) -> Dictionary:
	if not is_listed(pid) or not for_sale(pid):
		return {"result": "rejected", "price": 0.0, "message": "It isn't for sale."}
	var n := int(_offers_today.get(pid, 0))
	if n >= 3:
		return {"result": "rejected", "price": 0.0, "message": "The seller won't take more offers today."}
	_offers_today[pid] = n + 1
	var asking := value_of(pid)
	var motivation := float(absi(hash(pid + "m" + str(_week()))) % 70) / 1000.0   # 0 - 7% below asking
	var floor_price: float = round(asking * (1.0 - motivation) / 500.0) * 500.0
	if offer >= floor_price:
		return {"result": "accepted", "price": offer, "message": "The seller accepts %s." % _bank().fmt(offer)}
	if offer >= floor_price * 0.94:
		var counter: float = round((floor_price + asking) * 0.5 / 500.0) * 500.0
		return {"result": "countered", "price": counter, "message": "The seller counters at %s." % _bank().fmt(counter)}
	return {"result": "rejected", "price": asking, "message": "The seller rejects it. Asking is %s." % _bank().fmt(asking)}


## What closing at `price` costs: {price, down_min, closing, cash_needed_mortgage, cash_needed_cash, mortgage_quote}.
func purchase_quote(pid: String, price: float, down: float = -1.0) -> Dictionary:
	var u := get_unit(pid)
	var dp_share: float = DOWN_PAYMENT.get(str(u.kind), 0.1)
	var down_min: float = ceilf(price * dp_share / 100.0) * 100.0
	if down < down_min:
		down = down_min
	var closing: float = round(price * CLOSING_COST)
	var q: Dictionary = _bank().quote_loan("mortgage", price - down, MORTGAGE_WEEKS)
	return {"price": price, "down_min": down_min, "down": down, "closing": closing,
		"cash_needed_mortgage": down + closing, "cash_needed_cash": price + closing, "mortgage_quote": q}


## Close on a purchase. financing: "cash" or "mortgage". Returns "" or the reason it fell through.
func buy(pid: String, price: float, financing: String = "mortgage", down: float = -1.0, move_in_now: bool = true) -> String:
	if not is_listed(pid) or not for_sale(pid):
		return "It isn't for sale"
	var b := _bank()
	var q := purchase_quote(pid, price, down)
	var u := get_unit(pid)
	if financing == "cash":
		if _money_available() + 0.001 < float(q.cash_needed_cash):
			return "You need %s for the price and closing costs" % b.fmt(q.cash_needed_cash)
		_pay(float(q.cash_needed_cash), "Home purchase: %s" % u.name, "housing")
	else:
		if _money_available() + 0.001 < float(q.cash_needed_mortgage):
			return "You need %s for the down payment and closing costs" % b.fmt(q.cash_needed_mortgage)
		var loan: Dictionary = b.request_loan(price - float(q.down), MORTGAGE_WEEKS, "Mortgage: %s" % u.name, "mortgage", pid, false)
		if not loan.ok:
			return "Mortgage denied: %s" % loan.reason
		_pay(float(q.cash_needed_mortgage), "Down payment and closing: %s" % u.name, "housing")
		holdings[pid] = _new_holding(pid, "owned")
		holdings[pid].loan_id = str(loan.loan_id)
	if not holdings.has(pid):
		holdings[pid] = _new_holding(pid, "owned")
	holdings[pid].price_paid = price
	_add_running_bills(pid)
	_relocate_residents(str(u.building_id))
	b.change_credit(4, "home purchase")
	if move_in_now:
		move_in(pid)
	changed.emit()
	garages_changed.emit()
	return ""


## NPCs who lived in a house the player bought move somewhere else.
func _relocate_residents(bid: String) -> void:
	var npcs := get_node_or_null("/root/NPCs")
	if npcs == null or not npcs.get("ready_state") or not npcs.has_method("residents_of"):
		return
	var houses: Array = []
	for b in CityData.buildings:
		if str(b.typology) == "house" and str(b.id) != bid and not _building_units.get(str(b.id), []).any(func(p): return holdings.has(p)):
			houses.append(str(b.id))
	if houses.is_empty():
		return
	var home := get_node_or_null("/root/Home")
	for rec in npcs.residents_of(bid):
		var nid = rec.get("npc_id", rec.get("id", ""))
		if home and nid in home.household:
			continue
		npcs.relocate_home(nid, houses[absi(hash(str(nid))) % houses.size()])


## Live here: Home moves to this unit's bedroom. You keep the old place until you give notice or sell.
func move_in(pid: String) -> bool:
	if not holdings.has(pid):
		return false
	var u := get_unit(pid)
	var home := get_node_or_null("/root/Home")
	home_pid = pid
	if home and str(u.bed_room) != "" and home.room_id != str(u.bed_room):
		home.assign(str(u.bed_room))
	moved_in.emit(pid)
	changed.emit()
	UI.notify("You move into %s." % u.name)
	return true


## Week-to-week lease: rent stops at the next due day, the deposit comes back.
func give_notice(pid: String) -> String:
	if not holdings.has(pid) or holdings[pid].tenure != "lease":
		return "Not a lease"
	_end_lease(pid, true)
	return ""


func _end_lease(pid: String, refund: bool) -> void:
	var h: Dictionary = holdings[pid]
	var b := _bank()
	if refund and float(h.deposit) > 0.0:
		var rent_od := float(b.bills.get("rent:" + pid, {}).get("overdue", 0.0))
		var back := maxf(0.0, float(h.deposit) - rent_od)
		if back > 0.0:
			b.credit(back, "Deposit returned: %s" % get_unit(pid).name, "housing")
		if rent_od > 0.0:
			b.bills["rent:" + pid].overdue = maxf(0.0, rent_od - float(h.deposit))
	_lose_holding(pid)


## The player no longer has the place: bills stop, furniture you bought goes to your next home's storage.
func _lose_holding(pid: String) -> void:
	var h: Dictionary = holdings[pid]
	_remove_bills(pid)
	holdings.erase(pid)
	var moved: Array = h.get("storage", []).duplicate()
	for p in h.get("decor", {}).get("placed", []):
		moved.append(int(p.model))
	if pid == home_pid:
		home_pid = ""
		var next := ""
		for k in holdings:
			next = k
			break
		var home := get_node_or_null("/root/Home")
		if next != "":
			move_in(next)
		elif home:
			home.room_id = ""
			home.building_id = ""
			home.home_changed.emit("")
	if not moved.is_empty():
		var dest := home_pid if home_pid != "" else ""
		if dest != "":
			holdings[dest].storage.append_array(moved)
	if float(h.get("safe", 0.0)) > 0.0:
		_bank().credit(float(h.safe), "Cash from your safe", "transfer", "cash")
	if _decor:
		_decor.refresh()
	changed.emit()
	garages_changed.emit()


# --- Owners: selling, renting out ----------------------------------------------------------

func equity_of(pid: String) -> float:
	if not holdings.has(pid) or holdings[pid].tenure != "owned":
		return 0.0
	var owed := 0.0
	var lid := str(holdings[pid].loan_id)
	if lid != "" and _bank().loans.has(lid):
		owed = float(_bank().loans[lid].balance)
	return value_of(pid) - owed


func equity_total() -> float:
	var t := 0.0
	for pid in holdings:
		t += equity_of(pid) + float(holdings[pid].get("safe", 0.0))
	return t


## Put an owned place on the market. A buyer turns up in 1-4 days.
func list_for_sale(pid: String, asking: float) -> String:
	if not holdings.has(pid) or holdings[pid].tenure != "owned":
		return "You don't own it"
	holdings[pid].for_sale = {"asking": asking, "listed_day": GameClock.day,
		"buyer_day": GameClock.day + 1 + absi(hash(pid + str(GameClock.day))) % 4}
	changed.emit()
	return ""


func cancel_sale(pid: String) -> void:
	if holdings.has(pid):
		holdings[pid].for_sale = {}
		changed.emit()


func _sell_now(pid: String, price: float) -> void:
	var b := _bank()
	var h: Dictionary = holdings[pid]
	var fees: float = round(price * SELL_FEES)
	var lid := str(h.loan_id)
	var payoff := 0.0
	if lid != "" and b.loans.has(lid):
		payoff = float(b.loans[lid].balance)
		b.loans.erase(lid)
		b.loan_paid_off.emit(lid)
	var net := price - fees - payoff
	if net > 0.0:
		b.credit(net, "Home sale: %s (after %s fees and %s mortgage payoff)" % [get_unit(pid).name, b.fmt(fees), b.fmt(payoff)], "housing")
	elif net < 0.0:
		b.Money.debt = snappedf(b.Money.debt - net, 0.01)
	b.alert("Sold", "%s for %s" % [get_unit(pid).name, b.fmt(price)])
	_lose_holding(pid)


## Owners can rent a place they don't live in. A tenant signs in 1-3 days; rent arrives weekly
## minus the property manager's cut.
func rent_out(pid: String, on: bool) -> String:
	if not holdings.has(pid) or holdings[pid].tenure != "owned":
		return "You don't own it"
	if on and pid == home_pid:
		return "Move out first: you live here"
	var h: Dictionary = holdings[pid]
	if not on:
		h.tenant = {}
		changed.emit()
		return ""
	h.tenant = {"name": "", "weekly": rent_of(pid), "from_day": GameClock.day + 1 + absi(hash(pid + "t" + str(GameClock.day))) % 3, "next_day": 0}
	changed.emit()
	return ""


func owned() -> Array:
	var out: Array = []
	for pid in holdings:
		var e := listing(pid)
		e.merge(holdings[pid], true)
		e["value"] = value_of(pid)
		e["equity"] = equity_of(pid)
		e["is_home"] = pid == home_pid
		out.append(e)
	return out


func home() -> Dictionary:
	return listing(home_pid) if home_pid != "" else {}


func home_storage_id() -> String:
	return "home:" + home_pid if home_pid != "" else ""


# --- Daily ------------------------------------------------------------------------------

func _on_day(day: int) -> void:
	_offers_today.clear()
	if day % 7 == 1:
		_drift_market()
	var b := get_node_or_null("/root/Bank")
	for pid in holdings.keys():
		if not holdings.has(pid):
			continue
		var h: Dictionary = holdings[pid]
		var fs: Dictionary = h.get("for_sale", {})
		if not fs.is_empty() and day >= int(fs.buyer_day):
			var ratio := float(fs.asking) / maxf(value_of(pid), 1.0)
			if ratio <= 1.06:
				var price := minf(float(fs.asking), value_of(pid) * (0.97 + float(absi(hash(pid + str(day))) % 60) / 1000.0))
				_sell_now(pid, round(price / 500.0) * 500.0)
				continue
			elif day - int(fs.listed_day) >= 7:
				b.alert("No buyers", "%s isn't selling at %s. Try a lower price." % [get_unit(pid).name, b.fmt(float(fs.asking))])
				fs.listed_day = day
		var t: Dictionary = h.get("tenant", {})
		if not t.is_empty():
			if str(t.name) == "" and day >= int(t.from_day):
				t.name = _tenant_name(pid)
				t.next_day = day + 7
				b.alert("New tenant", "%s signed a lease at %s (%s a week)." % [t.name, get_unit(pid).name, b.fmt(float(t.weekly))])
			elif str(t.name) != "" and day >= int(t.next_day):
				t.next_day = int(t.next_day) + 7
				var net := float(t.weekly) * (1.0 - MANAGER_FEE)
				b.credit(net, "Rent from %s at %s (after manager fee)" % [t.name, get_unit(pid).name], "income")
	# Utility bills follow the season.
	if b:
		for pid in holdings:
			var key: String = "utilities:" + str(pid)
			if b.bills.has(key):
				b.bills[key].amount = utilities_of(pid)
	changed.emit()


func _drift_market() -> void:
	for d in PPM2:
		var r := float(absi(hash(d + str(_week()))) % 1000) / 1000.0
		market[d] = clampf(market_index(d) * (1.0 + lerpf(-0.012, 0.018, r)), 0.7, 1.6)


func _tenant_name(pid: String) -> String:
	var first := ["Jordan", "Priya", "Marcus", "Elena", "Sam", "Keisha", "Tomás", "Grace", "Devin", "Mei", "Owen", "Aaliyah"]
	var last := ["Hughes", "Patel", "Reyes", "Okafor", "Lindqvist", "Brooks", "Nguyen", "Carter", "Moreau", "Ellis"]
	var h := absi(hash(pid + str(GameClock.day)))
	return "%s %s" % [first[h % first.size()], last[(h / 13) % last.size()]]


func _on_bill_paid(bill_id: String, _amt: float) -> void:
	if bill_id.begins_with("rent:"):
		var pid := bill_id.substr(5)
		if holdings.has(pid):
			holdings[pid].evict_notice = false


func _on_bill_overdue(bill_id: String, _amount: float, days_late: int) -> void:
	var b := _bank()
	if bill_id.begins_with("rent:"):
		var pid := bill_id.substr(5)
		if not holdings.has(pid):
			return
		if days_late == EVICTION_NOTICE_DAYS:
			holdings[pid].evict_notice = true
			b.alert("Eviction notice", "Pay the rent on %s within a week or you'll be evicted." % get_unit(pid).name, 8.0)
		elif days_late >= EVICTION_DAYS:
			b.alert("Evicted", "You were evicted from %s. The deposit went toward the back rent." % get_unit(pid).name, 8.0)
			b.change_credit(-60, "eviction")
			_end_lease(pid, true)
	elif bill_id.begins_with("mortgage_"):
		for pid in holdings:
			if str(holdings[pid].loan_id) == bill_id and b.loans.has(bill_id) and int(b.loans[bill_id].missed) >= FORECLOSURE_MISSED:
				b.alert("Foreclosure", "The bank took %s back." % get_unit(pid).name, 8.0)
				b.change_credit(-120, "foreclosure")
				var sale := value_of(pid) * 0.8
				var owed := float(b.loans[bill_id].balance)
				b.loans.erase(bill_id)
				if sale > owed:
					b.credit(sale - owed, "Foreclosure surplus: %s" % get_unit(pid).name, "housing")
				_lose_holding(pid)
				return


# --- Home (starter room) and household -------------------------------------------------------

## Home moved: make sure the player holds the unit it's in. The starter room becomes a
## roomshare lease at the old weekly rent, so all rent runs through Bank.
func _on_home_changed(room_id: String) -> void:
	if room_id == "":
		return
	var life := get_node_or_null("/root/Life")
	if life and life.get("money") and life.money.bills.has("rent"):
		life.money.remove_bill("rent")
	var pid := unit_of_room(room_id)
	if pid != "" and holdings.has(pid):
		home_pid = pid
		changed.emit()
		return
	# A room that isn't one of the player's units: the starter room share.
	var rs := "roomshare:" + room_id
	if not catalog.has(rs):
		var r: Dictionary = CityData.room(room_id)
		var b: Dictionary = CityData.building(str(r.get("buildingId", "")))
		var unit_pid := unit_of_room(room_id)
		var rooms: Array = get_unit(unit_pid).get("rooms", [room_id]) if unit_pid != "" else [room_id]
		catalog[rs] = {"id": rs, "name": "Room at %s" % (str(b.get("name")) if b.get("name") is String and str(b.get("name")) != "" else street_address(str(r.get("buildingId", "")), str(b.get("district", "")))), "kind": "roomshare",
			"kind_name": KIND_NAMES.roomshare, "building_id": str(r.get("buildingId", "")), "district": str(b.get("district", "")),
			"bedrooms": 1, "baths": 1, "area_m2": float(r.get("areaM2", 12.0)), "floors": 1, "rooms": rooms,
			"bed_room": room_id, "base_price": 0.0, "garage_capacity": 0, "hoa_weekly": 0.0}
	if not holdings.has(rs):
		holdings[rs] = _new_holding(rs, "lease")
		holdings[rs].weekly_rent = ROOMSHARE_RENT
		var bank := get_node_or_null("/root/Bank")
		if bank:
			bank.add_recurring("rent:" + rs, _rent_share(rs), 7, "Rent: %s" % catalog[rs].name, "housing", true)
			bank.add_recurring("insurance:" + rs, 4.0, 7, "Renters insurance", "insurance")
	home_pid = rs
	update_household_rent()
	changed.emit()


## A partner who moved in pays half the rent (called by Home when the household changes).
func update_household_rent() -> void:
	var bank := get_node_or_null("/root/Bank")
	if bank == null or home_pid == "" or not holdings.has(home_pid) or holdings[home_pid].tenure != "lease":
		return
	var key := "rent:" + home_pid
	if bank.bills.has(key):
		bank.bills[key].amount = _rent_share(home_pid)
		var home := get_node_or_null("/root/Home")
		var split: bool = home != null and not home.household.is_empty()
		bank.bills[key].memo = "Rent: %s%s" % [get_unit(home_pid).name, " (split)" if split else ""]
		bank.changed.emit()


func _rent_share(pid: String) -> float:
	var rent := float(holdings[pid].weekly_rent) if holdings.has(pid) else rent_of(pid)
	var home := get_node_or_null("/root/Home")
	var n: int = 1 + (home.household.size() if home else 0)
	return snappedf(rent / n, 0.01)


# --- Safe -------------------------------------------------------------------------------

func safe_deposit(pid: String, amount: float) -> bool:
	if not holdings.has(pid) or amount <= 0.0 or not _bank().charge(amount, "Into your home safe", "transfer", "cash"):
		return false
	holdings[pid].safe = snappedf(float(holdings[pid].safe) + amount, 0.01)
	changed.emit()
	return true


func safe_withdraw(pid: String, amount: float) -> bool:
	if not holdings.has(pid) or amount <= 0.0 or float(holdings[pid].safe) + 0.001 < amount:
		return false
	holdings[pid].safe = snappedf(float(holdings[pid].safe) - amount, 0.01)
	_bank().credit(amount, "From your home safe", "transfer", "cash")
	return true


# --- Life actions ----------------------------------------------------------------------

func _register_life_actions() -> void:
	var life := get_node_or_null("/root/Life")
	if life == null or life.get("actions") == null:
		return
	var A = life.actions
	var at_home := func(_d, _t):
		return "" if player_holding() != "" else "Only in a place you rent or own"
	A.register({"id": "econ_decorate", "name": "Decorate (place and move furniture)", "category": "home", "target": "self", "minutes": 0,
		"description": "Place furniture you bought, move or store what is here."})
	A.set_check("econ_decorate", at_home)
	A.set_handler("econ_decorate", func(_d, _t, res):
		if _decor:
			_decor.start(player_holding())
		return res)
	A.register({"id": "econ_furniture_shop", "name": "Order furniture online", "category": "home", "target": "self", "minutes": 10,
		"description": "Buy furniture; it's delivered to your home storage."})
	A.set_check("econ_furniture_shop", at_home)
	A.set_handler("econ_furniture_shop", func(_d, _t, res):
		_open(load("res://economy/ui/furniture_shop.gd").new())
		return res)
	A.register({"id": "econ_safe", "name": "Open your safe", "category": "home", "target": "self", "minutes": 1,
		"description": "Keep cash at home."})
	A.set_check("econ_safe", at_home)
	A.set_handler("econ_safe", func(_d, _t, res):
		_open(load("res://economy/ui/safe_panel.gd").new())
		return res)
	A.register({"id": "econ_save_home", "name": "Save the game", "category": "home", "target": "self", "minutes": 0,
		"description": "Your home is where you save."})
	A.set_check("econ_save_home", at_home)
	A.set_handler("econ_save_home", func(_d, _t, res):
		var slot: int = maxi(1, GameState.latest_slot()) if GameState.has_method("latest_slot") else 1
		res.message = ("Game saved (slot %d)." % slot) if GameState.save_game(slot) else "Save failed."
		return res)
	A.register({"id": "econ_properties", "name": "Browse homes for rent and sale", "category": "money", "target": "self", "minutes": 0,
		"description": "Listings, your homes, garages. (H)"})
	A.set_handler("econ_properties", func(_d, _t, res):
		open_properties.call_deferred()
		return res)
	A.register({"id": "econ_finances", "name": "Check your finances", "category": "money", "target": "self", "minutes": 0,
		"description": "Balances, bills, pay stubs, loans. (B)"})
	A.set_handler("econ_finances", func(_d, _t, res):
		get_node("/root/Bank").open_finances.call_deferred()
		return res)


func _open(c: Control) -> void:
	if UI.is_panel_open():
		UI.close_all()
	UI.open_panel(c)
	c.reset_size()
	UI.center(c)


func make_properties_panel() -> Control:
	return load("res://economy/ui/properties_panel.gd").new()


func open_properties(select_pid: String = "") -> void:
	var p := make_properties_panel()
	_open(p)
	if select_pid != "" and p.has_method("show_listing"):
		p.show_listing(select_pid)


# --- Save -------------------------------------------------------------------------------

func save_data() -> Dictionary:
	var extra := {}
	for pid in holdings:
		if str(pid).begins_with("roomshare:"):
			extra[pid] = catalog[pid].duplicate(true)
	return {"holdings": holdings.duplicate(true), "home_pid": home_pid, "market": market.duplicate(),
		"sold": _sold_to_npc.duplicate(), "roomshares": extra}


func load_data(d: Dictionary) -> void:
	_loaded = true
	for pid in d.get("roomshares", {}):
		catalog[pid] = d.roomshares[pid]
	holdings = d.get("holdings", {}).duplicate(true)
	for pid in holdings:
		var h: Dictionary = holdings[pid]
		var base := _new_holding(pid, str(h.get("tenure", "lease")))
		base.merge(h, true)
		base.since_day = int(base.since_day)
		base.storage = (base.storage as Array).map(func(x): return int(x))
		holdings[pid] = base
	home_pid = str(d.get("home_pid", ""))
	market = d.get("market", {}).duplicate()
	_sold_to_npc = d.get("sold", {}).duplicate()
	for k in _sold_to_npc:
		_sold_to_npc[k] = int(_sold_to_npc[k])
	if _decor:
		_decor.refresh()
	changed.emit()
	garages_changed.emit()
