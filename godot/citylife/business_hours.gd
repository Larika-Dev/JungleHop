## Opening hours for every building with a business or a public use. Hours come
## from the business type (or typology for buildings without one), vary by
## weekday, and close on major holidays. Times are decimal hours; a close time
## past 24 means after midnight (a bar open 16:00 to 02:00 is [16, 26]).
##
##   BusinessHours.is_open(building, game_day, hour)
##   BusinessHours.hours_text(building, game_day) -> "7:00 AM - 9:00 PM"
class_name BusinessHours
extends RefCounted

## kind -> [weekday hours, saturday hours, sunday hours]; [] = closed that day.
const TABLE := {
	"cafe": [[6.5, 20.0], [7.0, 20.0], [7.5, 18.0]],
	"bakery": [[6.0, 15.0], [6.5, 15.0], [7.0, 13.0]],
	"breakfast": [[0.0, 24.0], [0.0, 24.0], [0.0, 24.0]],   # the Waffle Hutch never closes
	"diner": [[7.0, 21.0], [7.0, 21.0], [8.0, 15.0]],
	"takeout": [[11.0, 27.0], [11.0, 27.0], [12.0, 23.0]],  # late-night lo mein
	"tacos": [[11.0, 22.0], [11.0, 24.0], [11.0, 21.0]],
	"pizza": [[11.0, 24.0], [11.0, 26.0], [12.0, 23.0]],
	"deli": [[8.0, 18.0], [9.0, 17.0], [10.0, 15.0]],
	"bar": [[16.0, 26.0], [14.0, 26.0], [14.0, 24.0]],
	"brewpub": [[11.5, 25.0], [11.0, 26.0], [11.0, 23.0]],
	"clothing": [[10.0, 20.0], [10.0, 20.0], [12.0, 18.0]],
	"retail": [[9.0, 21.0], [9.0, 21.0], [10.0, 19.0]],
	"bookstore": [[9.0, 21.0], [9.0, 21.0], [11.0, 18.0]],
	"records": [[11.0, 20.0], [11.0, 20.0], [12.0, 18.0]],
	"hardware": [[7.0, 19.0], [8.0, 18.0], [10.0, 16.0]],
	"florist": [[9.0, 18.0], [9.0, 17.0], []],
	"optics": [[9.0, 18.0], [10.0, 16.0], []],
	"gallery": [[11.0, 18.0], [11.0, 19.0], [12.0, 17.0]],
	"tattoo": [[12.0, 22.0], [12.0, 24.0], [13.0, 20.0]],
	"cinema": [[13.0, 24.0], [11.0, 25.0], [11.0, 23.0]],
	"salon": [[9.0, 19.0], [9.0, 17.0], []],
	"bank": [[9.0, 17.0], [9.0, 12.0], []],
	"dental": [[8.0, 17.0], [], []],
	"tutoring": [[14.0, 21.0], [10.0, 16.0], []],
	"historic_academic": [[7.0, 22.0], [9.0, 17.0], []],
	"modern_academic": [[7.0, 23.0], [9.0, 18.0], [12.0, 18.0]],
	"library": [[7.0, 26.0], [9.0, 22.0], [10.0, 26.0]],     # Davies Stacks stays open late
	"office_lab": [[7.0, 20.0], [], []],
	"downtown_commercial": [[8.0, 18.0], [], []],
	"hospital": [[0.0, 24.0], [0.0, 24.0], [0.0, 24.0]],
	"inn": [[0.0, 24.0], [0.0, 24.0], [0.0, 24.0]],
	"arena": [[8.0, 22.0], [8.0, 23.0], [10.0, 20.0]],
	"mill": [[8.0, 20.0], [8.0, 20.0], [9.0, 18.0]],           # co-op market inside
	"parking": [[0.0, 24.0], [0.0, 24.0], [0.0, 24.0]],
	"gym": [[5.0, 23.0], [7.0, 21.0], [8.0, 20.0]],
	"dining": [[7.0, 21.0], [8.0, 20.0], [9.0, 20.0]],
	"union": [[7.0, 24.0], [9.0, 24.0], [10.0, 23.0]],
	"stadium": [[8.0, 18.0], [8.0, 23.0], [10.0, 17.0]],
}
## Buildings whose use is not in their typology.
const SPECIAL := {"ONSU_0027": "gym", "LM09_DINING_HALL": "dining", "LM09_STUDENT_UNION": "union",
	"LM10_BENEFACTOR_STADIUM": "stadium"}
## Open on Thanksgiving / Christmas / New Year's / July 4th anyway.
const HOLIDAY_OPEN := ["hospital", "inn", "parking", "breakfast", "takeout", "bar", "cinema"]
## Kinds that are homes or have no public hours.
const NO_HOURS := ["house", "residence_highrise", "residence_historic"]


static func kind_of(b: Dictionary) -> String:
	var bus = b.get("business")
	if bus is String and bus != "":
		return bus
	if bus is Dictionary and str(bus.get("type", "")) != "":
		return str(bus.type)
	var id := str(b.get("id", ""))
	if SPECIAL.has(id):
		return SPECIAL[id]
	return str(b.get("typology", ""))


static func has_hours(b: Dictionary) -> bool:
	return TABLE.has(_kind(b))


## [open, close] for the day, close may exceed 24. [] if closed all day.
static var _hours_cache := {}
static var _kind_cache := {}


static func hours_on(b: Dictionary, game_day: int) -> Array:
	return _hours_kind(_kind(b), game_day)


## kind_of, cached on the building dictionary's id.
static func _kind(b: Dictionary) -> String:
	var id = b.get("id")
	if id == null:
		return kind_of(b)
	var k = _kind_cache.get(id)
	if k == null:
		k = kind_of(b)
		_kind_cache[id] = k
	return k


static func _hours_kind(kind: String, game_day: int) -> Array:
	var key := kind + ":" + str(game_day)
	var c = _hours_cache.get(key)
	if c != null:
		return c
	var row: Array = []
	if TABLE.has(kind):
		var info := CityCalendar.describe(game_day)
		if not (info.closure and not (kind in HOLIDAY_OPEN)):
			var wd: int = info.weekday
			row = TABLE[kind][0 if wd < 5 else (1 if wd == 5 else 2)]
			# Academic buildings keep shorter hours outside term.
			if kind in ["historic_academic", "modern_academic", "library"] and info.term in ["break", "summer"] and not row.is_empty():
				row = [maxf(row[0], 8.0), minf(row[1], 18.0)]
	_hours_cache[key] = row
	return row


static func is_open(b: Dictionary, game_day: int, hour: float) -> bool:
	var kind := _kind(b)
	if not TABLE.has(kind):
		return true    # homes: residents come and go; no posted hours
	var today := _hours_kind(kind, game_day)
	if not today.is_empty() and hour >= float(today[0]) and hour < float(today[1]):
		return true
	var yest := _hours_kind(kind, game_day - 1)   # last night's late hours spill past midnight
	return not yest.is_empty() and float(yest[1]) > 24.0 and hour < float(yest[1]) - 24.0


static func is_open_at(b: Dictionary, t_hours: float) -> bool:
	var day := int(floor(t_hours / 24.0)) + 1
	return is_open(b, day, t_hours - (day - 1) * 24.0)


static func fmt_hour(h: float) -> String:
	var hh := int(floor(fposmod(h, 24.0)))
	var mm := int(round((h - floor(h)) * 60.0))
	if mm == 60:
		hh = (hh + 1) % 24
		mm = 0
	var ap := "AM" if hh < 12 else "PM"
	var h12 := hh % 12
	if h12 == 0: h12 = 12
	return "%d:%02d %s" % [h12, mm, ap]


static func hours_text(b: Dictionary, game_day: int) -> String:
	var h := hours_on(b, game_day)
	if h.is_empty():
		return "Closed today" if TABLE.has(kind_of(b)) else ""
	if float(h[0]) <= 0.0 and float(h[1]) >= 24.0:
		return "Open 24 hours"
	return "%s - %s" % [fmt_hour(h[0]), fmt_hour(h[1])]


## The whole week as lines, Monday first, for a door sign.
static func week_text(b: Dictionary, game_day: int) -> PackedStringArray:
	var out := PackedStringArray()
	var monday: int = game_day - int(CityCalendar.date_of(game_day).weekday)
	for k in 7:
		out.append("%s  %s" % [CityCalendar.WEEKDAYS[k].substr(0, 3), hours_text(b, monday + k).replace("Closed today", "Closed")])
	return out


## Game hours from t until the place next opens (0 if open now, -1 if never in the next week).
static func hours_until_open(b: Dictionary, t_hours: float) -> float:
	if is_open_at(b, t_hours):
		return 0.0
	var step := 0.25
	var k := step
	while k <= 24.0 * 7.0:
		if is_open_at(b, t_hours + k):
			return k
		k += step
	return -1.0
