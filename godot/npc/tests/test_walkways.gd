extends SceneTree
## NPCs walk on the pedestrian network: sidewalks, crossings and paths instead
## of straight lines through buildings. Compares a simulated morning with and
## without the walkways around The Summit.
var failures := 0
func check(ok: bool, msg: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + msg)
	if not ok: failures += 1


func _inside_any(p: Vector3, blds: Array, grid: Dictionary, skip := []) -> bool:
	var k := Vector2i(floori(p.x / 25.0), floori(p.z / 25.0))
	for bi in grid.get(k, []):
		if bi in skip: continue
		var b: Dictionary = blds[bi]
		var dx := p.x - float(b.origin[0])
		var dz := p.z - float(b.origin[2])
		var c := cos(float(b.rot_y))
		var s := sin(float(b.rot_y))
		var lx := c * dx - s * dz
		var lz := s * dx + c * dz
		if lx > 0.6 and lz > 0.6 and lx < float(b.size[0]) - 0.6 and lz < float(b.size[1]) - 0.6:
			return true
	return false


func _init() -> void:
	var w := NpcWalkways.shared()
	check(w.ok, "walkways.json loads")
	print("  %d nodes, %d crossings, %d doors linked" % [w.nodes.size(), w.crossing.size(), w.door_node.size()])
	check(w.nodes.size() > 5000, "the network covers the city (> 5,000 nodes)")
	var blds := NpcPopulation.load_buildings()
	var linked := 0
	for b in blds:
		if w.node_for_building(str(b.id)) >= 0: linked += 1
	check(linked == blds.size(), "every building's front door is linked (%d / %d)" % [linked, blds.size()])
	# Two far-apart doors are connected, and the route is not absurdly long.
	var a := w.node_for_building(str(blds[0].id))
	var far_b := blds.size() - 1
	var p := w.route_nodes(a, w.node_for_building(str(blds[far_b].id)))
	var L := NpcWalkways.cumulative(p)
	var straight := Vector3(blds[0].door[0], 0, blds[0].door[2]).distance_to(Vector3(blds[far_b].door[0], 0, blds[far_b].door[2]))
	print("  route %s -> %s: %d points, %.0f m (straight %.0f m)" % [blds[0].id, blds[far_b].id, p.size(), L[L.size() - 1] if L.size() else 0.0, straight])
	check(p.size() > 2 and L[L.size() - 1] < straight * 2.5, "routes exist and stay reasonably direct")
	var grid := {}
	for bi in blds.size():
		var b: Dictionary = blds[bi]
		var r := Vector2(b.size[0], b.size[1]).length()
		for gx in range(floori((b.origin[0] - r) / 25.0), floori((b.origin[0] + r) / 25.0) + 1):
			for gz in range(floori((b.origin[2] - r) / 25.0), floori((b.origin[2] + r) / 25.0) + 1):
				var k := Vector2i(gx, gz)
				if not grid.has(k): grid[k] = []
				grid[k].append(bi)

	var results := {}
	for mode in ["straight", "walkways"]:
		var pop := NpcPopulation.generate()
		var sim := NpcSimulation.new(pop, blds)
		if mode == "straight":
			sim.walkways = null
		sim.focus = Vector3.ZERO
		sim.has_focus = true
		var day0 := 2 * 24.0
		sim.update_all(day0 + 6.5)
		var samples := 0
		var inside := 0
		var strolling := 0
		var worst := 0
		for m in 150:   # 06:30 - 09:00, every game minute (one real second)
			var t0 := Time.get_ticks_usec()
			sim.update_all(day0 + 6.5 + m / 60.0)
			worst = maxi(worst, Time.get_ticks_usec() - t0)
			for i in pop.size():
				var st := sim.state[i]
				if st != NpcSimulation.WALKING and st != NpcSimulation.STROLLING:
					continue
				if sim.pos[i].length() > 250.0:
					continue
				# leaving / entering the own building is fine: skip the first and last 4 m
				var d0 := sim.pos[i].distance_to(sim._from[i])
				var d1 := sim.pos[i].distance_to(sim._dest[i])
				if st == NpcSimulation.WALKING and (d0 < 4.0 or d1 < 4.0):
					continue
				samples += 1
				if st == NpcSimulation.STROLLING: strolling += 1
				if _inside_any(sim.pos[i], blds, grid, [sim._bld[i], sim._pfrom[i]]):
					inside += 1
					if mode == "walkways" and inside <= 8:
						print("    inside: npc %d at %s state %d pending %d path %d pts" % [i, sim.pos[i], st, sim._pending[i], sim._path[i].size()])
		var frac := float(inside) / maxf(1.0, float(samples))
		results[mode] = frac
		print("  %-9s %6d walker samples near The Summit, %5.1f%% inside a building, %d strolling, worst update %.1f ms, %d routes" % [mode, samples, frac * 100.0, strolling, worst / 1000.0, sim.routes_built])
		if mode == "walkways":
			check(worst < 120000, "updates with routing stay under 120 ms in the morning rush")
			check(strolling > 0, "people stroll along the sidewalks")
	check(results.walkways < 0.03, "walkers stay out of buildings (%.1f%% inside)" % (results.walkways * 100.0))
	check(results.walkways < results.straight * 0.3, "far fewer walkers inside buildings than with straight lines")
	print("RESULT test_walkways: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(1 if failures else 0)
