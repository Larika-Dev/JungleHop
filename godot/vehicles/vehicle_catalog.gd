class_name VehicleCatalog
extends RefCounted
## Every car you can buy, as data. Brand names are invented for Cathedral Mount.
## Units: price $, mass kg, power = engine force (N), top km/h, tank gal, mpg, dims m.
## style picks the body shape in CarMesh: compact, hatch, sedan, coupe, sports, suv, pickup, van, wagon, muscle.

const MODELS := {
	"pellham_dot": {"name": "Pellham Dot", "brand": "Pellham", "style": "compact", "class": "economy",
		"price": 15900, "mass": 1050, "power": 2400, "top": 165, "tank": 9.5, "mpg": 38,
		"len": 3.65, "wid": 1.68, "hgt": 1.48, "seats": 4, "grip": 1.0, "desc": "Small, thrifty, easy to park on Hamilton."},
	"pellham_strand": {"name": "Pellham Strand", "brand": "Pellham", "style": "hatch", "class": "economy",
		"price": 21400, "mass": 1220, "power": 2900, "top": 185, "tank": 12.4, "mpg": 34,
		"len": 4.15, "wid": 1.77, "hgt": 1.47, "seats": 5, "grip": 1.05, "desc": "The sensible hatchback every grad student wants."},
	"arden_civis": {"name": "Arden Civis", "brand": "Arden", "style": "sedan", "class": "midsize",
		"price": 26800, "mass": 1390, "power": 3300, "top": 200, "tank": 13.2, "mpg": 32,
		"len": 4.75, "wid": 1.82, "hgt": 1.45, "seats": 5, "grip": 1.05, "desc": "Comfortable midsize sedan with a quiet cabin."},
	"arden_regent": {"name": "Arden Regent", "brand": "Arden", "style": "sedan", "class": "luxury",
		"price": 54500, "mass": 1720, "power": 5200, "top": 240, "tank": 17.4, "mpg": 25,
		"len": 5.0, "wid": 1.9, "hgt": 1.47, "seats": 5, "grip": 1.15, "desc": "Leather, wood and a big six. Quietly expensive."},
	"vance_tern": {"name": "Vance Tern", "brand": "Vance", "style": "wagon", "class": "midsize",
		"price": 31200, "mass": 1540, "power": 3500, "top": 205, "tank": 15.0, "mpg": 29,
		"len": 4.85, "wid": 1.83, "hgt": 1.5, "seats": 5, "grip": 1.1, "desc": "Long-roof wagon. Fits a whole dorm move."},
	"vance_ridgeback": {"name": "Vance Ridgeback", "brand": "Vance", "style": "suv", "class": "suv",
		"price": 38900, "mass": 1880, "power": 4300, "top": 195, "tank": 18.5, "mpg": 24,
		"len": 4.8, "wid": 1.92, "hgt": 1.76, "seats": 7, "grip": 1.1, "desc": "Family SUV with three rows."},
	"vance_summit": {"name": "Vance Summit", "brand": "Vance", "style": "suv", "class": "luxury",
		"price": 72000, "mass": 2250, "power": 6400, "top": 225, "tank": 22.0, "mpg": 19,
		"len": 5.1, "wid": 2.0, "hgt": 1.82, "seats": 7, "grip": 1.15, "desc": "The biggest thing allowed in a campus deck."},
	"haw_tradesman": {"name": "Haw Tradesman", "brand": "Haw", "style": "pickup", "class": "truck",
		"price": 34600, "mass": 2050, "power": 4800, "top": 180, "tank": 23.0, "mpg": 20,
		"len": 5.35, "wid": 1.98, "hgt": 1.85, "seats": 5, "grip": 1.05, "desc": "Full-size pickup. Tows a boat, hauls a couch."},
	"haw_mule": {"name": "Haw Mule", "brand": "Haw", "style": "van", "class": "truck",
		"price": 36200, "mass": 2100, "power": 4000, "top": 165, "tank": 24.0, "mpg": 18,
		"len": 5.1, "wid": 2.0, "hgt": 2.05, "seats": 3, "grip": 0.95, "desc": "Cargo van. Delivery work, band gear, anything."},
	"corva_sprint": {"name": "Corva Sprint", "brand": "Corva", "style": "coupe", "class": "sport",
		"price": 33500, "mass": 1310, "power": 4400, "top": 230, "tank": 13.0, "mpg": 28,
		"len": 4.4, "wid": 1.8, "hgt": 1.34, "seats": 4, "grip": 1.2, "desc": "Light two-door with a rev-happy four."},
	"corva_stallion": {"name": "Corva Stallion", "brand": "Corva", "style": "muscle", "class": "sport",
		"price": 46800, "mass": 1720, "power": 6800, "top": 250, "tank": 16.0, "mpg": 18,
		"len": 4.8, "wid": 1.92, "hgt": 1.38, "seats": 4, "grip": 1.1, "desc": "V8 muscle. Loud on Rosemary, louder on Hamilton."},
	"lumiere_vela": {"name": "Lumiere Vela", "brand": "Lumiere", "style": "sports", "class": "super",
		"price": 128000, "mass": 1480, "power": 9200, "top": 305, "tank": 16.5, "mpg": 16,
		"len": 4.55, "wid": 1.98, "hgt": 1.2, "seats": 2, "grip": 1.4, "desc": "Mid-engine supercar. Do not take it up Carillon Hill in the rain."},
	"lumiere_aria": {"name": "Lumiere Aria", "brand": "Lumiere", "style": "coupe", "class": "luxury",
		"price": 89000, "mass": 1650, "power": 7200, "top": 270, "tank": 18.0, "mpg": 20,
		"len": 4.75, "wid": 1.9, "hgt": 1.3, "seats": 4, "grip": 1.3, "desc": "Grand tourer for long weekends at the coast."},
	"bolt_ion": {"name": "Bolt Ion", "brand": "Bolt", "style": "hatch", "class": "electric",
		"price": 34900, "mass": 1610, "power": 4600, "top": 175, "tank": 0.0, "mpg": 0, "kwh": 64.0, "mpkwh": 3.9,
		"len": 4.2, "wid": 1.8, "hgt": 1.55, "seats": 5, "grip": 1.05, "desc": "Electric hatchback. Charge at the station chargers or at home."},
}

const COLORS := {
	"Carolina Blue": Color("#7BAFD4"), "Navy": Color("#13294B"), "Midnight Black": Color("#111214"),
	"Arctic White": Color("#F2F2F0"), "Silver": Color("#B8BCC0"), "Graphite": Color("#4A4D52"),
	"Brick Red": Color("#8E3B2E"), "Racing Red": Color("#C21E1E"), "Forest Green": Color("#2E4A33"),
	"Sage": Color("#8F9E83"), "Sand": Color("#C9B48C"), "Sunburst Yellow": Color("#E8B923"),
	"Tangerine": Color("#E2702B"), "Plum": Color("#5B2C55"), "Teal": Color("#1F6E6E"), "Bronze": Color("#8A6239"),
}

const FINISHES := {"gloss": {"metal": 0.1, "rough": 0.18, "price": 0},
	"metallic": {"metal": 0.65, "rough": 0.28, "price": 900},
	"pearl": {"metal": 0.4, "rough": 0.12, "price": 1600},
	"matte": {"metal": 0.0, "rough": 0.75, "price": 1400}}

## Wheel styles CarMesh can build. spokes = 0 means a solid disc.
const WHEELS := {"steel": {"name": "Steel with caps", "spokes": 0, "price": 0},
	"five_spoke": {"name": "Five spoke", "spokes": 5, "price": 900},
	"split_ten": {"name": "Split ten", "spokes": 10, "price": 1400},
	"mesh": {"name": "Mesh", "spokes": 16, "price": 2100},
	"turbine": {"name": "Turbine", "spokes": 7, "price": 1800},
	"offroad": {"name": "Off-road beadlock", "spokes": 6, "price": 1600}}

const UPGRADES := {
	"engine": {"name": "Engine tune", "levels": [0, 2500, 6000, 12000], "effect": 0.12},
	"brakes": {"name": "Brakes", "levels": [0, 1200, 3000, 6500], "effect": 0.15},
	"suspension": {"name": "Suspension", "levels": [0, 1000, 2600, 5000], "effect": 0.1},
	"armor": {"name": "Body reinforcement", "levels": [0, 2000, 5000, 9000], "effect": 0.18},
	"alarm": {"name": "Alarm and tracker", "levels": [0, 450, 1200], "effect": 0.35},
	"tint": {"name": "Window tint", "levels": [0, 300, 600], "effect": 0.0},
}

## The city's parked-car props and the catalog model each one turns into when you walk up to it.
const PROP_MODELS := {"car_sedan": "arden_civis", "car_hatch": "pellham_strand", "car_wagon": "vance_tern",
	"car_suv": "vance_ridgeback", "car_pickup": "haw_tradesman", "car_van": "haw_mule"}

const CLASS_INSURANCE := {"economy": 1.0, "midsize": 1.1, "suv": 1.2, "truck": 1.15, "electric": 1.1,
	"sport": 1.6, "luxury": 1.7, "super": 2.6}


static func get_model(id: String) -> Dictionary:
	return MODELS.get(id, MODELS["pellham_strand"])


static func ids() -> Array:
	return MODELS.keys()


static func is_electric(id: String) -> bool:
	return float(get_model(id).get("kwh", 0.0)) > 0.0


static func color_of(name: String) -> Color:
	if name.begins_with("#"):
		return Color(name)
	return COLORS.get(name, Color("#B8BCC0"))


## Value of a car now: depreciation with age (game days) and miles, and damage.
static func market_value(rec: Dictionary) -> float:
	var m := get_model(str(rec.get("model", "")))
	var base := float(m.price)
	var miles := float(rec.get("miles", 0.0))
	var dep := 0.82 if rec.get("used", false) or miles > 50.0 else 0.9   # drive it off the lot
	dep *= clampf(1.0 - miles / 400000.0 * 1.6, 0.25, 1.0)
	var cond := (float(rec.get("body", 100.0)) * 0.4 + float(rec.get("engine", 100.0)) * 0.6) / 100.0
	var upgrades := 0.0
	for k in rec.get("upgrades", {}):
		var u: Dictionary = UPGRADES.get(k, {})
		var lv := int(rec.upgrades[k])
		if u and lv > 0 and lv < u.levels.size():
			upgrades += float(u.levels[lv]) * 0.4
	return roundf(base * dep * lerpf(0.35, 1.0, cond) + upgrades)
