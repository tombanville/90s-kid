extends SceneTree
## Headless logic tests. Run from the project folder:
##   godot --headless -s res://tests/walkthrough.gd
## Exits 0 on success, 1 on any failure.

const Logic = preload("res://scripts/logic.gd")

var fails := 0
var checks := 0
var L


func _init() -> void:
	L = Logic.new()
	if not L.load_data():
		print("FAIL: could not load data")
		quit(1)
		return
	test_data_integrity()
	test_door_route()
	test_window_route_with_reset()
	test_fail_lines()
	test_save_roundtrip()
	test_hints()
	test_fuzz_no_dead_ends()
	print("")
	print("checks: %d  failures: %d" % [checks, fails])
	print("RESULT: " + ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)


func ok(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("  FAIL: " + msg)


func ids(ev: Array) -> Array:
	var r := []
	for e in ev:
		if e.get("type") == "line":
			r.append(e["id"])
		elif e.get("type") == "goto":
			r.append("GOTO")
	return r


func test_data_integrity() -> void:
	print("== data integrity")
	ok(L.hotspots.size() >= 40, "hotspot count")
	ok(L.items_by_id.size() == 11, "item count")
	# every condition string parses and every line id exists
	var conds := 0
	for h in L.hotspots:
		L.eval_cond(h.get("visible_if", "true"))
		for verb in ["look", "use", "talk"]:
			for e in h.get(verb, []):
				L.eval_cond(e.get("if", "true")); conds += 1
				if e.get("line") != null:
					ok(L.lines.has(e["line"]), "line exists: " + str(e["line"]))
		var ui: Dictionary = h.get("use_item", {})
		for k in ui:
			for e in ui[k]:
				L.eval_cond(e.get("if", "true")); conds += 1
	for c in L.data["combines"]:
		ok(L.lines.has(c["line"]), "combine line exists: " + c["line"])
	print("  conditions evaluated: %d" % conds)
	var intro: Array = L.cutscene_events("intro")
	ok(intro.size() >= 7, "intro has beats")
	ok(L.flags["intro_done"] == true, "intro sets intro_done")


func test_door_route() -> void:
	print("== door route")
	L.new_game()
	ok(not L.exit_ready(), "not exitable at start")
	ok(ids(L.act("use", "door")).has("door_force_1"), "first shove line")
	ok(ids(L.act("look", "door_gap")).has("gap_look_1"), "see key")
	ok(L.flags["key_seen"], "key_seen")
	L.act("use", "magazine_world")
	ok(L.inventory.has("magazine"), "magazine taken")
	L.act("use", "closet")
	ok(L.flags["closet_open"], "closet open")
	L.act("use", "closet_clothes")
	L.act("use", "closet_clothes")
	ok(L.inventory.has("hanger"), "hanger taken")
	ok(ids(L.use_item_on("hanger", "door")).has("door_hanger_fail"), "hanger w/o magazine fails")
	ok(ids(L.use_item_on("magazine", "door")).has("door_slide_mag"), "slide magazine")
	ok(L.flags["magazine_under_door"] and not L.inventory.has("magazine"), "magazine under door")
	ok(ids(L.use_item_on("hanger", "door")).has("door_hanger_success"), "fish key")
	ok(ids(L.act("use", "magazine_under")).has("door_pull_success"), "pull key in")
	ok(L.inventory.has("key") and L.inventory.has("magazine"), "key + magazine in inventory")
	ok(ids(L.use_item_on("key", "door")).has("door_unlock"), "unlock")
	ok(ids(L.act("use", "door")).has("door_no_walkman"), "refuse exit without walkman")
	L.act("use", "walkman_world")
	L.act("use", "remote_world")
	ok(ids(L.item_use("remote")).has("inv_remote_open"), "open remote")
	ok(L.inventory.has("batteries") and L.item_states["remote"] == "empty", "batteries out")
	ok(ids(L.combine("batteries", "walkman")).has("cmb_bats_wm"), "power walkman")
	ok(L.flags["walkman_powered"] and not L.inventory.has("batteries"), "walkman powered")
	ok(L.exit_ready(), "exit ready")
	var ev: Array = L.act("use", "door")
	ok(ids(ev).has("exit_door_alex") and ids(ev).has("GOTO"), "exit cutscene")
	ok(L.won and L.win_route == "door", "won via door")
	ok(int(L.flags["warning_count"]) == 0, "door route is silent")


func test_window_route_with_reset() -> void:
	print("== window route + sibling reset")
	L.new_game()
	L.act("use", "butter_knife_world")
	ok(L.inventory.has("butter_knife"), "knife taken")
	var e1 := ids(L.use_item_on("butter_knife", "window"))
	ok(e1.has("window_score") and e1.has("warn_1"), "score + warn_1")
	var e2 := ids(L.use_item_on("butter_knife", "window"))
	ok(e2.has("window_pry") and e2.has("warn_2"), "pry + warn_2")
	ok(L.flags["window_open"], "window open")
	var e3 := ids(L.act("use", "boombox"))
	ok(e3.has("boom_on") and e3.has("warn_3_stay") and e3.has("warn_3_window_sag") and e3.has("warn_3_phone"), "warn 3 reset beats")
	ok(not L.flags["window_open"] and L.flags["window_paint_scored"], "window sagged, paint stays chipped")
	ok(int(L.flags["warning_count"]) == 1 and int(L.flags["reset_count"]) == 1, "counters after reset")
	ok(L.inventory.has("butter_knife"), "items kept")
	# second ladder: 2 then reset variant
	ok(ids(L.act("use", "boombox")).has("warn_2"), "warn_2 again")
	var e4 := ids(L.act("use", "boombox"))
	ok(e4.has("warn_3_repeat") and not e4.has("warn_3_phone"), "repeat reset variant")
	# silence the tamagotchi
	ok(ids(L.act("look", "under_bed")).has("under_look_1"), "look under bed")
	ok(ids(L.act("use", "gameboy_world")).has("gb_take"), "move game boy")
	L.act("use", "screwdriver_world")
	ok(L.inventory.has("screwdriver"), "screwdriver taken")
	ok(ids(L.use_item_on("screwdriver", "tamagotchi_world")).has("tama_silence"), "silence tamagotchi")
	var wc := int(L.flags["warning_count"])
	var e5 := ids(L.use_item_on("butter_knife", "window"))
	ok(e5.has("window_pry") and e5.has("warn_safe"), "pry after silence, safe line")
	ok(int(L.flags["warning_count"]) == wc, "no warning after silence")
	ok(ids(L.act("use", "window")).has("window_no_walkman"), "refuse window without walkman")
	L.act("use", "walkman_world")
	L.act("use", "remote_world")
	ok(ids(L.combine("remote", "walkman")).has("cmb_remote_wm"), "remote shortcut powers walkman")
	ok(L.flags["walkman_powered"], "walkman powered")
	var ev := ids(L.act("use", "window"))
	ok(ev.has("exit_win_alex_1") and ev.has("GOTO"), "window exit")
	ok(L.won and L.win_route == "window", "won via window")


func test_fail_lines() -> void:
	print("== fail lines / fallbacks / magazine reset")
	L.new_game()
	L.act("use", "magazine_world")
	L.use_item_on("magazine", "door")
	ok(ids(L.act("use", "door")).has("door_pull_empty"), "pull too early")
	ok(L.inventory.has("magazine"), "magazine back")
	ok(ids(L.use_item_on("magazine", "plant")).size() == 1, "item fallback")
	ok(ids(L.act("talk", "lava_lamp_right")).has("lava_r_talk"), "talk line")
	# reset while magazine under door
	L.use_item_on("magazine", "door")
	L.act("use", "boombox"); L.act("use", "boombox")
	var e := ids(L.act("use", "boombox"))
	ok(e.has("warn_3_kick_mag"), "kick magazine beat")
	ok(L.inventory.has("magazine") and not L.flags["magazine_under_door"], "magazine returned")
	# batteries into world walkman (not yet taken)
	L.act("use", "remote_world"); L.item_use("remote")
	ok(ids(L.use_item_on("batteries", "walkman_world")).has("cmb_bats_wm"), "power walkman in world")
	L.act("use", "walkman_world")
	ok(L.item_states["walkman"] == "powered" and L.inventory.has("walkman"), "powered walkman picked up")
	ok(ids(L.combine("cassette", "walkman")).is_empty(), "no combine without cassette")


func test_save_roundtrip() -> void:
	print("== save/load")
	L.new_game()
	L.act("look", "door_gap")
	L.act("use", "magazine_world")
	L.act("use", "remote_world"); L.item_use("remote")
	var d: Dictionary = L.to_dict()
	var j := JSON.stringify(d)
	var L2 = Logic.new()
	L2.load_data()
	L2.from_dict(JSON.parse_string(j))
	ok(L2.inventory == L.inventory, "inventory restored")
	ok(L2.item_states["remote"] == "empty", "item state restored")
	ok(L2.flags["key_seen"] and typeof(L2.flags["warning_count"]) == TYPE_INT, "flags restored with int type")
	ok(L2.examined.has("door_gap"), "examined restored")


func test_hints() -> void:
	print("== hints")
	L.new_game()
	ok(ids(L.next_hint()).has("hint_none"), "no hint before exploring")
	L.act("look", "walkman_world")
	ok(ids(L.next_hint()).has("hint_wm_1"), "walkman hint 1")
	ok(ids(L.next_hint()).has("hint_wm_2"), "walkman hint 2")
	ok(ids(L.next_hint()).has("hint_wm_3"), "walkman hint 3")
	ok(ids(L.next_hint()).has("hint_wm_3"), "stays on last rung")


func _solve_door(G) -> bool:
	for _i in 60:
		if G.won:
			return true
		var f: Dictionary = G.flags
		var inv: Array = G.inventory
		if not f["walkman_taken"]:
			G.act("use", "walkman_world")
		elif not f["walkman_powered"]:
			if inv.has("batteries"):
				G.combine("batteries", "walkman")
			elif not f["remote_taken"]:
				G.act("use", "remote_world")
			else:
				G.combine("remote", "walkman")
		elif f["door_unlocked"]:
			G.act("use", "door")
		elif inv.has("key"):
			G.use_item_on("key", "door")
		elif f["key_on_magazine"]:
			G.act("use", "door")
		elif f["magazine_under_door"]:
			if inv.has("hanger"):
				G.use_item_on("hanger", "door")
			elif not f["closet_open"]:
				G.act("use", "closet")
			else:
				G.act("use", "closet_clothes")
		elif inv.has("magazine"):
			G.use_item_on("magazine", "door")
		else:
			G.act("use", "magazine_world")
	return G.won


func _solve_window(G) -> bool:
	for _i in 60:
		if G.won:
			return true
		var f: Dictionary = G.flags
		var inv: Array = G.inventory
		if not f["walkman_taken"]:
			G.act("use", "walkman_world")
		elif not f["walkman_powered"]:
			if inv.has("batteries"):
				G.combine("batteries", "walkman")
			elif not f["remote_taken"]:
				G.act("use", "remote_world")
			else:
				G.combine("remote", "walkman")
		elif not f["tamagotchi_silenced"]:
			if inv.has("screwdriver"):
				if inv.has("tamagotchi"):
					G.combine("screwdriver", "tamagotchi")
				else:
					G.use_item_on("screwdriver", "tamagotchi_world")
			elif not f["under_bed_looked"]:
				G.act("look", "under_bed")
			else:
				G.act("use", "under_bed")
		elif f["window_open"]:
			G.act("use", "window")
		elif inv.has("butter_knife"):
			G.use_item_on("butter_knife", "window")
		else:
			G.act("use", "butter_knife_world")
	return G.won


func test_fuzz_no_dead_ends() -> void:
	print("== fuzz: random play, then both routes must still be solvable")
	var rng := RandomNumberGenerator.new()
	var verbs := ["look", "use", "talk"]
	var hs_ids: Array = L.hotspots_by_id.keys()
	var item_ids: Array = L.items_by_id.keys()
	var runs := 300
	var dead := 0
	var errors := 0
	for run_i in runs:
		rng.seed = run_i + 1
		var G = Logic.new()
		G.load_data()
		for _s in rng.randi_range(5, 120):
			if G.won:
				break
			var r := rng.randi() % 4
			if r <= 1:
				var hid: String = hs_ids[rng.randi() % hs_ids.size()]
				# avoid the two exits so we keep exploring
				if (hid == "door" or hid == "window" or hid == "door_gap") and G.exit_ready():
					continue
				G.act(verbs[rng.randi() % 3], hid)
			elif r == 2 and not G.inventory.is_empty():
				var it: String = G.inventory[rng.randi() % G.inventory.size()]
				var hid2: String = hs_ids[rng.randi() % hs_ids.size()]
				if (hid2 == "door" or hid2 == "window") and G.exit_ready():
					continue
				G.use_item_on(it, hid2)
			elif not G.inventory.is_empty():
				var a: String = G.inventory[rng.randi() % G.inventory.size()]
				var b: String = item_ids[rng.randi() % item_ids.size()]
				if rng.randf() < 0.3:
					G.item_use(a)
				else:
					G.combine(a, b)
		if G.won:
			continue
		var snap: Dictionary = G.to_dict()
		var G2 = Logic.new()
		G2.load_data()
		G2.from_dict(snap)
		var d_ok := _solve_door(G)
		var w_ok := _solve_window(G2)
		if not (d_ok and w_ok):
			dead += 1
			if dead <= 3:
				print("  dead end at run %d: door=%s window=%s state=%s" % [run_i, d_ok, w_ok, JSON.stringify(snap)])
	ok(dead == 0, "no dead ends in %d random runs" % runs)
	print("  random runs: %d, dead ends: %d" % [runs, dead])
