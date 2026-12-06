# Activities: interfaces for other systems

Autoload `Activities` (`activities/activities.gd`, also in group `map_overlay`).

- Weekly calendar, fixed by seed 1795: house parties Fri/Sat 21:00–02:00, concert Sat at Grove Amphitheatre, Saturday market on Founders' Quad, trivia Wed at the brewpub, open mic Thu at a café, tailgate Sat. `upcoming_events()`, `live_events()`, `current_event(kind)`. Party invitations arrive by phone at 18:00.
- Crowds are real residents from `NPCs.population`. Staying at an event counts as attending and sends `Missions.event("event_attended", {kind, id})`.
- 50 Billram medallions hidden around the city (never inside buildings), rewards at 10/25/50. `medallion_count` action.
- World events: street performer, food truck.
- Mini-games: `open_throw_game("darts"|"pong", wager)`, `open_workout()`. Results go to `finish_minigame`, which sends `Missions.event("activity", {id, won, score})`.
- Life actions: party_dance, party_mingle, party_drink, party_beer_pong, concert_watch, market_buy_produce, tip_performer, buy_food_truck, play_darts, gym_training, gym_training_weights, medallion_count.
- Saveable id `activities`: medallions, attended events, darts record.
- Tests: `godot --headless --path godot res://activities/tests/run_tests.tscn < /dev/null`
