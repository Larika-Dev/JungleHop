extends SceneTree
func _init():
	for p in ["res://citylife/calendar.gd","res://citylife/weather.gd","res://citylife/business_hours.gd","res://citylife/city_places.gd","res://citylife/city_parks.gd","res://citylife/npc_life_profile.gd","res://citylife/npc_routines.gd","res://citylife/npc_memory.gd","res://citylife/city_events.gd","res://citylife/city_life.gd","res://npc/npc_simulation.gd","res://npc/npc_manager.gd"]:
		var s = load(p)
		print(p, " ", "OK" if s != null and s.can_instantiate() else "FAIL")
	quit()
