## The calendar on top of GameClock: real dates, seasons, the ONSU academic year,
## holidays and home game days. Day 1 (a Monday in GameClock) is Monday 24 August
## 2026, the first day of fall classes. Everything here is a pure function of the
## game day, so it needs no saving.
class_name CityCalendar
extends RefCounted

const START := {"year": 2026, "month": 8, "day": 24}
const MONTHS := ["January", "February", "March", "April", "May", "June", "July",
	"August", "September", "October", "November", "December"]
const MONTHS_SHORT := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
const WEEKDAYS := ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

static var _start_unix := -1
static var _date_cache := {}
static var _desc_cache := {}


static func _start() -> int:
	if _start_unix < 0:
		_start_unix = Time.get_unix_time_from_datetime_dict({"year": START.year, "month": START.month,
			"day": START.day, "hour": 12, "minute": 0, "second": 0})
	return _start_unix


## {year, month (1-12), day, weekday (0 = Monday)} for a GameClock day (1-based).
static func date_of(game_day: int) -> Dictionary:
	var c = _date_cache.get(game_day)
	if c != null:
		return c
	var d := Time.get_datetime_dict_from_unix_time(_start() + (game_day - 1) * 86400)
	var out := {"year": int(d.year), "month": int(d.month), "day": int(d.day), "weekday": posmod(game_day - 1, 7)}
	_date_cache[game_day] = out
	return out


## Game day for a calendar date (inverse of date_of).
static func game_day_of(year: int, month: int, day: int) -> int:
	var u := Time.get_unix_time_from_datetime_dict({"year": year, "month": month, "day": day, "hour": 12, "minute": 0, "second": 0})
	return int(round(float(u - _start()) / 86400.0)) + 1


static func season_of(month: int) -> String:
	match month:
		12, 1, 2: return "winter"
		3, 4, 5: return "spring"
		6, 7, 8: return "summer"
	return "fall"


## Nth weekday of a month (n = 1..5, -1 = last). weekday 0 = Monday.
static func nth_weekday(year: int, month: int, weekday: int, n: int) -> int:
	if n > 0:
		var first := game_day_of(year, month, 1)
		var wd := posmod(first - 1, 7)
		return int(Time.get_datetime_dict_from_unix_time(_start() + (first - 1 + posmod(weekday - wd, 7) + (n - 1) * 7) * 86400).day)
	var days_in := _days_in_month(year, month)
	var last := game_day_of(year, month, days_in)
	var wd2 := posmod(last - 1, 7)
	return days_in - posmod(wd2 - weekday, 7)


static func _days_in_month(year: int, month: int) -> int:
	if month == 2:
		return 29 if (year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)) else 28
	return 30 if month in [4, 6, 9, 11] else 31


## Public holiday name for the date, or "".
static func holiday_of(date: Dictionary) -> String:
	var y: int = date.year
	var m: int = date.month
	var d: int = date.day
	if m == 1 and d == 1: return "New Year's Day"
	if m == 1 and d == nth_weekday(y, 1, 0, 3): return "MLK Day"
	if m == 5 and d == nth_weekday(y, 5, 0, -1): return "Memorial Day"
	if m == 7 and d == 4: return "Independence Day"
	if m == 9 and d == nth_weekday(y, 9, 0, 1): return "Labor Day"
	if m == 10 and d == 31: return "Halloween"
	var thanks := nth_weekday(y, 11, 3, 4)
	if m == 11 and d == thanks: return "Thanksgiving"
	if m == 11 and d == thanks + 1: return "Day after Thanksgiving"
	if m == 12 and d == 24: return "Christmas Eve"
	if m == 12 and d == 25: return "Christmas Day"
	if m == 12 and d == 31: return "New Year's Eve"
	return ""


## Businesses shut (most of them) on these.
static func is_closure_holiday(date: Dictionary) -> bool:
	return holiday_of(date) in ["New Year's Day", "Thanksgiving", "Christmas Day", "Independence Day"]


## "classes", "finals", "break" or "summer": what students are doing.
static func term_of(date: Dictionary) -> String:
	var y: int = date.year
	var m: int = date.month
	var d: int = date.day
	var md := m * 100 + d
	if md >= 824 and md <= 1209:
		if md >= 1015 and md <= 1016: return "break"           # fall break
		var thanks := nth_weekday(y, 11, 3, 4)
		if m == 11 and d >= thanks - 1 and d <= thanks + 2: return "break"
		if holiday_of(date) == "Labor Day": return "break"
		return "classes"
	if md >= 1210 and md <= 1217: return "finals"
	if md >= 1218 or md <= 111: return "break"                 # winter break
	if md >= 112 and md <= 428:
		if md >= 309 and md <= 313: return "break"             # spring break
		if holiday_of(date) == "MLK Day": return "break"
		return "classes"
	if md >= 429 and md <= 506: return "finals"
	return "summer"


## Home football Saturdays at Benefactor Stadium: every other Saturday in
## September through November.
static func is_game_day(game_day: int) -> bool:
	var date := date_of(game_day)
	if date.weekday != 5 or not (date.month in [9, 10, 11]):
		return false
	var week := int((game_day - 1) / 7)
	return week % 2 == 0


static func describe(game_day: int) -> Dictionary:
	var c = _desc_cache.get(game_day)
	if c != null:
		return c
	var date := date_of(game_day)
	c = {
		"year": date.year, "month": date.month, "day": date.day, "weekday": date.weekday,
		"weekday_name": WEEKDAYS[date.weekday], "month_name": MONTHS[date.month - 1],
		"season": season_of(date.month), "holiday": holiday_of(date), "term": term_of(date),
		"game_day": is_game_day(game_day), "weekend": date.weekday >= 5,
		"closure": is_closure_holiday(date),
	}
	_desc_cache[game_day] = c
	return c


## "Mon, Aug 24 2026"
static func short_string(game_day: int) -> String:
	var date := date_of(game_day)
	return "%s, %s %d %d" % [WEEKDAYS[date.weekday].substr(0, 3), MONTHS_SHORT[date.month - 1], date.day, date.year]


## "Monday, August 24, 2026"
static func long_string(game_day: int) -> String:
	var date := date_of(game_day)
	return "%s, %s %d, %d" % [WEEKDAYS[date.weekday], MONTHS[date.month - 1], date.day, date.year]
