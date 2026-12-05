# Missions: interfaces for other systems

Autoload `Missions` (`missions/missions.gd`). Mission data lives in `missions/data/{story,side,jobs}.json`; procedural encounters, NPC requests and courier gigs are in `missions/procedural.gd`.

## Using it
- Signals: `mission_available`, `mission_started`, `objective_changed`, `mission_completed`, `mission_failed`, `mission_abandoned`, `tracked_changed`, `npc_request`.
- `active()`, `available()`, `history_list()`, `accept(id)`, `abandon(id)`, `retry()`, `track(id)`, `waypoint()`, `open_journal()` (J key), `map_points()` for the map.
- Report game events with `Missions.event(kind, data)`. Built-in forwarding already covers Life `action_finished`, Law `crime_committed`/`npc_harmed`, and JobSystem `shift_ended`/`hired`/`promoted`. Activities send `event_attended` and `activity`.
- Add code callbacks with `Missions.add_hook(name, callable)`; a mission's `call` effect runs them.
- Job missions: `register_job_mission(def)`.

## Mission definition (JSON)
`{id, kind: main|side|job|request|delivery|encounter, title, giver: {location, npc}, requires, stages: [{id, objectives: [...], on_enter: [effects], next, checkpoint, end}], rewards, rewards_by, fail: [...]}`.
- Objective types: goto, talk, pickup, collect, deliver, action, wait, wait_at, follow, chase, tail, lose_wanted, money, crime, shift, hired, employed, promoted, attend, activity. Any objective can have `time_limit`.
- Fail conditions: `wanted>=N`, `in_jail`, `after_hour:H`, `actor_harmed:key`.
- Locations: see `missions/locations.gd` (landmark, district, building, business type, home, station, road, near_player, actor).
- Actors are real NPCs from `NPCs.population`, held "away" while the mission uses them.

## Saving
Saveable id `missions`: active runs (stage, vars, items, checkpoints), history, cooldowns, procedural state.

## Tests
`godot --headless --path godot res://missions/tests/run_tests.tscn < /dev/null`
