## Headless tests for the mission framework, with the real autoloads and a stand-in world
## (flat ground + a player body), so they run in seconds without loading the city.
##   godot --headless --path godot res://missions/tests/run_tests.tscn
extends Node

const VALID_TYPES := ["goto", "talk", "pickup", "collect", "deliver", "action", "wait", "wait_at", "follow", "chase",
	"tail", "lose_wanted", "money", "crime", "shift", "hired", "employed", "promoted", "attend", "activity"]

var passes := 0
var failures := 0
var world: Node3D
var player: CharacterBody3D
var M: Node


func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		failures += 1
		printerr("FAIL: " + what)


func _ready() -> void:
	M = get_node("/root/Missions")
	await get_tree().process_frame
	_make_world()
	await get_tree().physics_frame
	await get_tree().physics_frame
	test_data()
	test_procedural_defs()
	await test_story_flow()
	await test_fail_and_retry()
	await test_encounter_chase_fail()
	await test_save_roundtrip()
	await test_courier_gig()
	await test_branching_rewards()
	print("missions tests: %d passed, %d failed" % [passes, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _make_world() -> void:
	var gs := GDScript.new()
	gs.source_code = "extends Node3D\nfunc ground_height(p: Vector3) -> float:\n\treturn 0.0\n"
	gs.reload()
	world = Node3D.new()
	world.set_script(gs)
	world.name = "TestWorld"
	get_tree().root.add_child(world)
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(4000, 1, 4000)
	cs.shape = bs
	cs.position.y = -0.5
	floor_body.add_child(cs)
	world.add_child(floor_body)
	player = CharacterBody3D.new()
	player.add_to_group("player")
	world.add_child(player)
	GameState.world = world
	GameState.in_game = true
	M._on_world_ready(world)
	var life := get_node_or_null("/root/Life")
	if life and life.has_method("new_game"):
		life.new_game({})
	# Encounters and requests would fire randomly during the tests.
	M.procedural.enabled = false


func tp(p: Vector3) -> void:
	player.global_position = Vector3(p.x, 0.0, p.z)


func frames(n := 3) -> void:
	for i in n:
		await get_tree().process_frame


func cash() -> float:
	var life := get_node_or_null("/root/Life")
	return float(life.money.cash) if life else 0.0


## Answers the open mission conversation: picks option `choice` (index among visible options) at
## every node until it closes.
func answer(choice := 0, max_steps := 20) -> void:
	for _i in max_steps:
		await frames(1)
		var panel: Control = null
		for c in UI._panels:
			if c.has_signal("done"):
				panel = c
		if panel == null or panel._closing:
			return
		if panel._line_i < panel._lines.size() - 1:
			panel._line_i += 1
			continue
		var n: Dictionary = panel.nodes[panel.cur]
		var opts: Array = (n.get("options", []) as Array).filter(func(o): return panel._visible(o))
		if opts.is_empty():
			panel._finish()
			return
		panel._pick(opts[mini(choice, opts.size() - 1)])


func test_data() -> void:
	check(M.defs.size() >= 20, "at least 20 missions loaded (%d)" % M.defs.size())
	var kinds := {}
	for id in M.defs:
		var d: Dictionary = M.defs[id]
		kinds[str(d.kind)] = true
		_validate(d)
	for k in ["main", "side", "job"]:
		check(kinds.has(k), "has %s missions" % k)
	var mains := 0
	for id in M.defs:
		if str(M.defs[id].kind) == "main":
			mains += 1
	check(mains >= 8, "story has 8+ missions (%d)" % mains)


func _validate(d: Dictionary) -> void:
	var id := str(d.id)
	var stage_ids := {}
	for st in d.get("stages", []):
		stage_ids[str(st.get("id", ""))] = true
	check(not stage_ids.is_empty(), id + " has stages")
	var dlg: Dictionary = d.get("dialogue", {})
	var actors: Dictionary = d.get("actors", {})
	if d.has("giver"):
		check(actors.has(str(d.giver)), id + " giver is an actor")
	for st in d.get("stages", []):
		for o in st.get("objectives", []):
			var t := str(o.get("type", ""))
			check(t in VALID_TYPES, "%s objective type %s" % [id, t])
			if o.has("node"):
				check(dlg.has(str(o.node)), "%s dialogue node %s exists" % [id, o.node])
			if o.has("actor"):
				check(actors.has(str(o.actor)), "%s objective actor %s exists" % [id, o.actor])
			if o.has("on_fail_goto"):
				check(stage_ids.has(str(o.on_fail_goto)), "%s on_fail_goto %s" % [id, o.on_fail_goto])
		var nx: Variant = st.get("next", null)
		if nx is String and nx != "end":
			check(stage_ids.has(nx), "%s next stage %s" % [id, nx])
		elif nx is Dictionary:
			for v in (nx.get("cases", {}) as Dictionary).values():
				check(str(v) == "end" or stage_ids.has(str(v)), "%s branch stage %s" % [id, v])
	for nid in dlg:
		var n: Dictionary = dlg[nid]
		var sp := str(n.get("speaker", ""))
		check(sp == "you" or sp == "giver" or actors.has(sp), "%s node %s speaker %s" % [id, nid, sp])
		for o in n.get("options", []):
			for k in ["next", "next_success", "next_fail"]:
				if o.has(k):
					check(dlg.has(str(o[k])), "%s node %s -> %s" % [id, nid, o[k]])
	for u in d.get("rewards", {}).get("unlock", []):
		check(M.defs.has(str(u)), "%s unlocks existing %s" % [id, u])


func test_procedural_defs() -> void:
	var P = M.procedural
	for k in P.ENCOUNTERS:
		var d: Dictionary = P.call("_enc_" + k)
		d["id"] = "test_" + k
		d["kind"] = "encounter"
		_validate(d)


func test_story_flow() -> void:
	var id := "story_01_new_in_town"
	check(M.is_available(id), "story 1 available at start")
	var money0 := cash()
	check(M.accept(id), "accept story 1")
	var r: RefCounted = M.run_of(id)
	check(r != null, "story 1 running")
	if r == null:
		return
	check(r.stage().get("id") == "walk", "first stage is walk")
	check(r.actors.has("neighbor"), "neighbor cast")
	check(str(M.get_flag("story_neighbor", "")) == str(r.actors.neighbor.npc_id), "neighbor remembered for later missions")
	var wp: Dictionary = M.waypoint()
	check(not wp.is_empty(), "waypoint while walking")
	tp(r.objectives[0].pos)
	await frames(4)
	check(r.stage().get("id") == "union", "arrived at union")
	# The neighbor's body spawns near the player; talk.
	tp(r.actor_pos("neighbor") + Vector3(1, 0, 0))
	await frames(3)
	check(r.actor_node("neighbor") != null, "neighbor spawned near player")
	M.talk_to_actor(r, "neighbor")
	await answer(0)
	check(r.stage().get("id") == "coffee", "talk advanced to coffee (%s)" % r.stage().get("id"))
	M.event("action", {"id": "buy_coffee", "success": true})
	check(r.items.has("coffee"), "got coffee item")
	check(r.stage().get("id") == "back", "coffee stage done")
	M.talk_to_actor(r, "neighbor")
	await answer(0)
	check(not M.is_active(id), "story 1 finished")
	check(M.is_completed(id), "story 1 completed")
	check(cash() >= money0 + 99.0, "story 1 paid $100 (%.0f -> %.0f)" % [money0, cash()])
	check(M.history_list().size() > 0 and M.history_list()[0].result == "passed", "history has the pass")
	check(M.is_available("story_02_pound_the_pavement"), "story 2 unlocked")
	await frames(2)
	check(get_tree().get_nodes_in_group("mission_actor").filter(func(n): return not n.is_queued_for_deletion()).is_empty(), "actors cleaned up")


func test_fail_and_retry() -> void:
	# Moving Day has a timed delivery with a checkpoint before it.
	M.completed["story_02_pound_the_pavement"] = 1
	var id := "story_03_moving_day"
	check(M.accept(id), "accept story 3")
	var r: RefCounted = M.run_of(id)
	if r == null:
		return
	for i in r.objectives[0].points.size():
		r.on_pickup(0, i)
	check(r.stage().get("id") == "carry", "boxes collected")
	check(r.timer_left() > 0.0, "carry stage is timed")
	r.objectives[0].timer = 0.01
	await frames(3)
	check(not M.is_active(id), "timed out")
	check(M.failed_runs.has(id), "retry offered")
	check(M.history_list()[0].result == "failed", "failure in history")
	check(M.retry(id), "retry")
	r = M.run_of(id)
	check(r != null and r.stage().get("id") == "boxes", "back at the checkpoint (boxes)")
	check(r.attempts == 2, "attempt counted")
	M.abandon(id)
	check(not M.is_active(id), "abandoned")
	check(M.history_list()[0].result == "abandoned", "abandon in history")


func test_encounter_chase_fail() -> void:
	var id: String = M.procedural.start_encounter("purse_snatch")
	check(id != "", "purse snatch started")
	var r: RefCounted = M.run_of(id)
	if r == null:
		return
	check(r.stage().get("id") == "chase", "chase stage")
	tp(r.actor_pos("thief") + Vector3(3, 0, 3))
	await frames(3)
	var thief: Node3D = r.actor_node("thief")
	check(thief != null and thief.behavior == "flee", "thief flees")
	if thief:
		var p0 := thief.global_position
		await frames(20)
		check(thief.global_position.distance_to(p0) > 0.2, "thief moved")
		thief.escaped.emit("thief")
	await frames(2)
	check(not M.is_active(id), "encounter failed when thief escaped")
	check(not M.failed_runs.has(id), "encounters have no retry")


func test_save_roundtrip() -> void:
	var id := "side_lost_phone"
	M.accept(id)
	var r: RefCounted = M.run_of(id)
	if r == null:
		check(false, "lost phone started")
		return
	r.on_pickup(0, 0)
	r.vars["probe"] = 7
	var data: Dictionary = M.save_data()
	var json := JSON.stringify(data)
	var back: Dictionary = JSON.parse_string(json)
	M.load_data(back)
	var r2: RefCounted = M.run_of(id)
	check(r2 != null, "run restored from save")
	if r2:
		check(int(r2.vars.get("probe", 0)) == 7, "vars restored")
		check(r2.stage().get("id") == "search", "stage restored")
		check(int(r2.objectives[0].progress) == 1, "objective progress restored")
		check(r2.actors.has("owner") and str(r2.actors.owner.npc_id) == str(r.actors.owner.npc_id), "actor identity restored")
	check(M.is_completed("story_01_new_in_town"), "completed list restored")
	M.abandon(id)


func test_courier_gig() -> void:
	tp(Vector3(-60, 0, 10))
	var id: String = M.procedural.make_courier_gig("")
	check(id != "", "courier gig created")
	var r: RefCounted = M.run_of(id)
	if r == null:
		return
	r.on_pickup(0, 0)
	check(r.items.has("order"), "picked up the order")
	check(r.timer_left() > 30.0, "delivery is timed")
	var before := cash()
	tp(r.actor_pos("customer") + Vector3(1, 0, 0))
	await frames(3)
	M.talk_to_actor(r, "customer")
	await answer(0)
	check(not M.is_active(id), "gig done")
	check(cash() > before + 7.0, "paid for the delivery (+%.2f)" % (cash() - before))


func test_branching_rewards() -> void:
	# Stakeout ends three ways; check the deal branch pays, sets the flag and unlocks its finale.
	M.completed["story_04_broken_glass"] = 1
	var id := "story_05_stakeout"
	check(M.accept(id), "accept stakeout")
	var r: RefCounted = M.run_of(id)
	if r == null:
		return
	r.vars["choice"] = "deal"
	r._enter_stage(r._stage_index("confront"))
	r.on_dialogue_done("dez", "caught", {})
	await frames(2)
	check(M.is_completed(id), "stakeout completed via the deal branch")
	check(str(M.get_flag("story_choice", "")) == "deal", "story_choice flag is deal")
	check(M.is_available("story_06_loose_ends") or not M.requirements_met({"min_day": 2}), "deal finale unlocked (or waits a day)")
	check(not M.is_available("story_06_key_to_the_mount"), "hero finale stays locked")
