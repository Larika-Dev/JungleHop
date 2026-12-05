## Lookup tables over the NPC buildings list (npc/data/npc_buildings.json):
## where people can eat, drink, shop, buy groceries, work out, study and go to
## class, plus the parks (open spaces that are not buildings).
class_name CityPlaces
extends RefCounted

const FOOD_KINDS := ["takeout", "tacos", "pizza", "deli", "diner", "breakfast", "bakery", "cafe"]
const SHOP_KINDS := ["clothing", "retail", "bookstore", "records", "hardware", "florist", "optics", "gallery"]
## Special buildings by id.
const GYM_IDS := ["ONSU_0027"]
const DINING_IDS := ["LM09_DINING_HALL", "LM09_STUDENT_UNION"]
const GROCERY_IDS := ["CBG_1178"]
const STADIUM_ID := "LM10_BENEFACTOR_STADIUM"
const CINEMA_KIND := "cinema"
const BANK_KIND := "bank"


## Builds {food, food_by_kind, cafe, bar, shop, grocery, gym, dining, academic, library,
## cinema, bank, office, stadium, by_id}. Indices into buildings.
static func index(buildings: Array) -> Dictionary:
	var p := {"food": [], "food_by_kind": {}, "cafe": [], "bar": [], "shop": [], "grocery": [], "gym": [],
		"dining": [], "academic": [], "library": [], "cinema": [], "bank": [], "office": [], "stadium": -1,
		"by_id": {}, "homes": []}
	for i in buildings.size():
		var b: Dictionary = buildings[i]
		var id := str(b.id)
		p.by_id[id] = i
		var kind := BusinessHours.kind_of(b)
		var typ := str(b.typology)
		if int(b.get("homes", 0)) > 0:
			p.homes.append(i)
		if kind in FOOD_KINDS:
			p.food.append(i)
			p.food_by_kind.get_or_add(kind, []).append(i)
		if kind in ["cafe", "bakery", "breakfast"]:
			p.cafe.append(i)
		if kind in ["bar", "brewpub"] or typ == "bar":
			p.bar.append(i)
		if kind in SHOP_KINDS:
			p.shop.append(i)
		if kind in ["deli", "retail"] or id in GROCERY_IDS:
			p.grocery.append(i)
		if id in GYM_IDS:
			p.gym.append(i)
		if id in DINING_IDS:
			p.dining.append(i)
		if typ in ["historic_academic", "modern_academic"] and not (id in GYM_IDS) and not (id in DINING_IDS):
			p.academic.append(i)
		if typ == "library":
			p.library.append(i)
		if kind == CINEMA_KIND: p.cinema.append(i)
		if kind == BANK_KIND: p.bank.append(i)
		if typ in ["downtown_commercial", "office_lab"] and kind == typ: p.office.append(i)
		if id == STADIUM_ID: p.stadium = i
	# Groceries: the co-op first, then delis and general retail.
	for gid in GROCERY_IDS:
		if p.by_id.has(gid):
			p.grocery.erase(p.by_id[gid])
			p.grocery.push_front(p.by_id[gid])
	if p.gym.is_empty():
		p.gym = p.academic.slice(0, 1)
	return p


static func door(b: Dictionary) -> Vector3:
	return Vector3(b.door[0], b.door[1], b.door[2])


## True if (x, z) is inside the footprint of any building in the list (with margin).
static func inside_any(buildings: Array, x: float, z: float, margin := 1.5) -> bool:
	for b in buildings:
		var ox: float = b.origin[0]
		var oz: float = b.origin[2]
		var sx: float = b.size[0]
		var sz: float = b.size[1]
		var dx := x - ox
		var dz := z - oz
		if dx * dx + dz * dz > (sx + sz) * (sx + sz) + 400.0:
			continue
		# world = R_y(rot) * local + origin  ->  local = R_y(-rot) * (world - origin)
		var rot: float = b.rot_y
		var c := cos(rot)
		var s := sin(rot)
		var lx := c * dx - s * dz
		var lz := s * dx + c * dz
		if lx > -margin and lx < sx + margin and lz > -margin and lz < sz + margin:
			return true
	return false
