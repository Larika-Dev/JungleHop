# Vehicles: interfaces for other systems

`godot/vehicles/` owns drivable cars, the ownership database, dealerships, the customs shop, gas
stations, garages, parking, insurance, theft and recovery, tickets and the impound lot.

```
[autoload]
Vehicles="*res://vehicles/vehicles.gd"
```

Test (real city, headless, ~3 min, 52 checks):
`godot --headless --path godot res://vehicles/tests/vehicle_tests.tscn < /dev/null`
Car render: `xvfb-run godot --path godot res://vehicles/tests/car_gallery.tscn -- out.png`

## Places (built on `GameState.world_ready`, level pads beside the roads)

| Site | Where | What you do |
|---|---|---|
| Mount Motors | Bobbin Rd, Carrburg | Walk into the glass showroom: 5 cars on turntables, 9 on the lot, Dana at the sales desk. Browse every model on a 3D turntable, pick paint/finish/wheels, insurance, pay cash/debit or finance (10%+ down, 1-5 years), test drive (150 s), drive it away. |
| Columbia Auto Exchange | Columbia St, south | 9 used cars restocked weekly (miles, wear, 30% hide engine trouble). Inspect ($90), test drive, haggle with Ray (3 rounds, a lowball under 70% ends talks for the day). Sell or trade in a car you drove onto the lot. |
| Ridgeline Customs | Bobbin Rd | Drive into a bay and press E. Repairs (body, engine, tyres, service, wash; claim on full coverage), respray (16 colours x 4 finishes), wheels (6 styles + rim colour), upgrades (engine, brakes, suspension, armour, alarm/GPS tracker, tint). Live preview, pay at the end or walk away. Gas cans. |
| Pump & Go / Summit Fuel / Manor Mart Gas | Bobbin Rd, Hamilton St east of The Summit, Columbia St south | Pumps (prices differ by station and drift daily), EV chargers at two, mini mart (gas can, car wash). |
| City Impound Lot | Miller's Run Rd | Towed and police-recovered cars wait here: $185 + $30/day + unpaid tickets. |
| No Questions Auto | Bobbin Rd | Park a stolen car inside and Vic pays cash for it. |
| Public garages | the five parking decks | Drive onto the blue pad, press E to store ($3/h, $20/day cap). Kiosk to take cars out. |

`Property.garages()` (house driveways, rented deck spots) get the same blue pad and kiosk, free.

## Car nodes (`class_name Car extends VehicleBody3D`, group `"vehicle"`)

`is_player_driving()`, `speed_mps()`, `speed_mph()`, `plate`, `stolen`, `owned_by_player`,
`record_id`, `rec` (the database record), `force_stop(on)`. Signals `player_entered`,
`player_exited`, `damaged(amount, part)`, `crashed(other, impact_mps)`.
Collision layer 4 (the player bumps into cars; ground rays on layer 1 ignore them).
Keys while driving: W/S throttle, brake and reverse, A/D steer, Space handbrake, E exit, L lights,
H horn (calls `npc.on_honked(car)`), C first/third person, M map, Q/R vehicles menu.

On a hard hit the player's car calls `Law.vehicle_collision(car, other, impact_mps)` when Law has it,
otherwise it raises `hit_and_run` (hit someone, then drive 80 m away) or `reckless_driving` itself.
Hit nodes get `on_hit_by_vehicle(car, impact)` or `on_hit_by_player(impulse)` if they have them.
Moving-traffic enforcement (speeding, red lights, pull-overs, DUI) belongs to the police system.

## Vehicles autoload

| Call | Use |
|---|---|
| `owned() -> Array` | `{id, name, plate, color, fuel 0..1, condition 0..1, location: Vector3, status, insured, insurance, place, value}`; status `parked` / `stored` / `impounded` / `stolen` / `destroyed` |
| `make_garage_panel() -> Control` | the Vehicles tab (pause menu, phone) |
| `request_delivery(id) -> bool` | $75, brings the car to the nearest curb |
| `current_car()`, `is_driving()` | |
| `enter_car(car, player)`, `player_exit_request(car)` | |
| `make_record(model, overrides)`, `add_vehicle(rec) -> id`, `place(id, pos, yaw)`, `remove_vehicle(id)` | give the player a car (missions, gifts) |
| `set_insurance(id, "none"/"liability"/"full")`, `premium(rec, tier)`, `file_claim(id)` | weekly premium via `Bank.add_recurring("veh_ins_<id>", ...)` |
| `report_stolen(id)`, `tow(id, reason)`, `release_from_impound(id)`, `issue_ticket(id, amount, reason)`, `pay_tickets()` | |
| `garages()`, `store_in_garage(car, gid)`, `retrieve_from_garage(id)` | |
| `nearest_road(pos)`, `speed_limit_mph(pos)`, `parking_check(pos)`, `curb_spot_near(pos)` | road helpers from `CityData.labels.roads` (`Traffic.speed_limit_at` wins when it exists) |
| `map_markers() -> Array` | `{pos: Vector2, label, color, kind}`; the map draws them |

Signals: `vehicles_changed`, `vehicle_purchased(id)`, `vehicle_sold(id)`, `driving_started(car)`,
`driving_stopped(car)`, `vehicle_stolen(id)`, `vehicle_recovered(id)`, `vehicle_impounded(id, reason)`,
`parking_ticket(id, amount, reason)`. Alerts go to `Phone.notify("vehicles", title, body)`.

Money goes through `Bank.charge / credit / can_afford / add_recurring / remove_recurring /
request_loan(..., "auto", "", false)` when the Bank autoload exists, else `Life.money`.
Three missed weeks on an auto loan (`Bank.bill_overdue`) and the car is repossessed.

## Rules in numbers

- Fuel burns 8x real life (the city is small) plus idling; empty = engine off. Service wears 4 points
  per game mile driven; overdue service wears the engine.
- Damage: body and engine (front hits), tyres can pop, dents deform the body mesh and persist.
  Engine 0 = wrecked (call a tow to customs, $120).
- Parking: travel lane = ticket after 30 min, tow after 2 h; sidewalk = likely ticket after 1 h,
  tow after 6 h; Hamilton/main-road curbs downtown are metered ($2/h, charged when you return);
  vehicle sites and driveways are free. Tickets double after 7 days; two old ones = tow.
- Theft: cars parked on the street at night, 0.4%/hour scaled by district, value, locks and alarm.
  Alarm level 2 adds a tracker that finds the car in 3 hours. Reported cars: police recover 30%/day
  to the impound lot. Full coverage pays value minus $500 after 3 days.
- Street parked cars (props) turn into real, lockable cars within 30 m (`StreetProps.set_prop_hidden`).
  Breaking in is `Law.commit("car_theft")`. Stolen cars stay where you leave them until police find
  them (about 2 days); a respray at customs cleans them.

## Saving

`GameState.register_saveable("vehicles", Vehicles)`: the whole database (positions, paint, damage,
dents, fuel, miles, insurance, loans), tickets, used-lot stock, fuel prices and gas cans. A save
made while driving puts you back behind the wheel.
