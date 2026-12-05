# CityLife: NPC daily lives and a living city

Autoload `CityLife="*res://citylife/city_life.gd"` (after `NPCs` in project.godot).
When `NPCs.population_ready` fires it builds every NPC's life profile and plugs its
daily routines into `NPCs.sim`; when `GameState.world_ready` fires it adds the
world layer (`CityLifeWorld`: traffic, weather effects, audio, interior lights,
NPC behaviour near the player, event props). Saved under `"citylife"`.

## Time, calendar, weather

| Call | Returns |
|---|---|
| `CityLife.now_hours()` | game hours since Day 1 00:00 |
| `CityLife.game_day()` / `today()` | GameClock day / `{year, month, day, weekday, weekday_name, month_name, season, holiday, term, game_day, weekend}` |
| `CityLife.date_string()` | `"Wed, Aug 26 2026"` (also `GameClock.date_string()`) |
| `CityLife.weather_now()` | `{condition, label, cloud, rain, fog, wind, snow, temp_f, temp_c, wet, lightning}` |
| `CityLife.weather_string()` | `"Rain, 61°F"` (shown on the HUD) |
| `CityLife.forecast(hours)` | `[{t, condition, label}]` every 3 game hours |
| `CityLife.set_weather(cond, hours)` | force weather (missions, debug) |

Day 1 is Monday 24 August 2026 (first day of fall classes). `CityCalendar` (static)
has holidays, ONSU terms (`classes`, `finals`, `break`, `summer`) and home game
Saturdays. `CityWeather` is a seeded 3-hour Markov chain on Chapel Hill normals.
Signals: `weather_changed(condition, label)`, `date_changed(game_day, info)`.

## Business hours

`CityLife.is_open(building_id)`, `hours_text(building_id)` (`"7:00 AM - 9:00 PM"`,
`"Open 24 hours"`, `"Closed today"`), `week_hours(building_id)` (7 lines for a door
sign), `has_hours(building_id)`, `occupancy(building_id)` (NPCs there now).
Static: `BusinessHours.is_open_at(building_dict, t_hours)`, `hours_until_open(...)`.
Bars and late-night food close after midnight; most businesses close on
Thanksgiving, Christmas, New Year's Day and July 4th.

## NPC lives

`rec.life` on every NPC record: `finances {income_year, savings, debt, rent_month,
bracket, money_mood}`, `car {class, color, year, plate}` (empty if none), `commute`
(`car`/`bus`/`bike`/`walk`), `prefs {cuisine, cafe, food, bar, shop, grocery, park,
gym, chronotype, music, hobby, ...}` (building indices), `family [{id, relation}]`.

| Call | Returns |
|---|---|
| `CityLife.npc_life(id)` | `rec.life` |
| `CityLife.npc_day(id)` | today in words: `["7:10 AM  at home", "9:00 AM  working at ...", ...]` |
| `CityLife.npc_doing(id)` | `"eating at Mount Pizza Co."`, `"driving somewhere"` |
| `CityLife.travel_mode(index)` | `car` / `bus` / `bike` / `walk` right now |
| `CityLife.add_appointment(id, day, start, end, activity, building_id, spot=null)` | make an NPC be somewhere (dates, meet-ups, interviews) |
| `CityLife.clear_appointments(id)` | |
| `NPCs.set_employment(id, {building, occupation, wage, days, start, end, company})` | new job; their days are rebuilt around it |

Routines (`NpcRoutines`) are rebuilt for each calendar day: work shifts (night
shifts too), student timetables (MWF/TuTh classes in term only), lunch near work,
gym, groceries, parks, the Saturday farmers' market, errands, friends' and family
homes, date nights (partners go together), student parties Thu-Sat, home game
days (tailgate then the stadium), students away over breaks, and nobody is sent
to a closed business. Activities: `sleep home work class study eat shop groceries
gym park stroll leisure party visit date cinema errand jobhunt market game tailgate
away event_<kind>`. Out of the player's sight (over 150 m) walking is time
compressed so trips fit the schedule.

## Memory of the player

`CityLife.remember(npc_id, kind, weight=null, note="")`, `opinion(npc_id)` (-10..10,
fades with time), `mood_toward_player(npc_id)` (`stranger`, `neutral`, `friendly`,
`warm`, `wary`, `hostile`), `memories(npc_id)`. Kinds and default weights:
`NpcMemory.KINDS` (met, chat, helped, gift, compliment, insult, flirt, rejected,
date, bumped, hit_car, witnessed_crime, victim, threatened, ...). Hooked up
automatically: Dialogue conversations, Life relationship jumps and actions
(insult/flirt/gift/...), Law witnesses, victims and arrests, traffic car hits.
Signal `npc_remembered(npc_id, kind, weight)`.

## Street events

`CityLife.events.active` / `history`: busker, food truck, student rally, Friday
concert at the Grove Amphitheatre, fire alarm (a building empties onto the
sidewalk), Saturday run club. Each recruits real NPCs who were free and nearby.
Signals `world_event_started(event)` / `world_event_ended(event)`;
`events.events_near(pos, radius)`.

## Traffic (`CityLife.world_layer.traffic`)

Lane graph from `citylife/data/roads.json` (export: `npx vite-node scripts/export-roads.ts`).
`traffic.nearest_lane(pos)` -> `{edge, d, distance, limit_mps, heading, road, road_name, direction}`,
`traffic.signal_at(pos, dir)` -> `green`/`yellow`/`red`/`none`, `traffic.cars_near(pos, r)`.
Cars are `TrafficCar` (group `npc_car`, collider on layer 4 (value 8)): `info()`,
`on_hit_by_player(impulse)`. They brake for the player, loaded NPCs and anything
in group `vehicle`. Signal `car_hit(car, driver_npc_id, impulse)`.

## Tests

- `godot --headless --path godot --script res://citylife/tests/test_routines.gd`
- `godot --headless --path godot res://citylife/tests/test_world.tscn` (loads the city; ~10 min on the cloud CPU)
