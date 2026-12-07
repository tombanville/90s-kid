extends SceneTree
## Headless UI smoke test: boots main.tscn, plays both routes through the real
## tap/inventory handlers (walking included), and checks for the end screen.
##   godot --headless --fixed-fps 60 -s res://tests/ui_smoke.gd

var main
var fails := 0


func _init() -> void:
	_run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await process_frame


func drain() -> void:
	# advance all dialogue
	for i in 200:
		if not main.in_dialogue:
			return
		main._next_line()
		await process_frame


func tap_hs(id: String, long_press := false) -> void:
	var r: Rect2 = main._rect_px(main.logic.hotspots_by_id[id]["rect_pct"])
	main._on_scene_tap(r.get_center(), long_press)
	await frames(240)  # let Alex walk (fixed fps)
	await drain()


func item(id: String) -> void:
	main.inv_press_time = main._now()
	main._on_item_tap(id)
	await frames(2)
	await drain()


func check(c: bool, msg: String) -> void:
	if not c:
		fails += 1
		print("  FAIL: " + msg)
	else:
		print("  ok: " + msg)


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://autosave.json"))
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await frames(5)
	check(main.in_dialogue, "intro plays on boot")
	await drain()
	check(main.logic.flags["intro_done"], "intro done")
	# --- door route via UI
	await tap_hs("door_gap", true)            # long-press look
	await tap_hs("magazine_world")            # smart: take
	await tap_hs("closet")                    # smart: look first
	main._on_verb("use")
	await tap_hs("closet")                    # open
	await tap_hs("closet_clothes")
	await tap_hs("closet_clothes")
	main._on_verb("smart")
	check(main.logic.inventory.has("hanger"), "hanger via UI")
	await item("magazine"); await tap_hs("door")
	await item("hanger"); await tap_hs("door")
	await tap_hs("magazine_under")
	check(main.logic.inventory.has("key"), "key via UI")
	await item("key"); await tap_hs("door")
	await tap_hs("walkman_world")
	await tap_hs("remote_world")
	await item("remote"); await item("walkman")   # combine shortcut
	check(main.logic.flags["walkman_powered"], "walkman powered via UI")
	await item("walkman"); await item("walkman")  # select, then use alone
	await tap_hs("door")
	await frames(5)
	check(main.end_root.visible and main.logic.win_route == "door", "end screen (door)")
	# --- restart, window route via UI
	main._on_restart()
	await frames(3); await drain()
	check(not main.end_root.visible and main.logic.inventory.is_empty(), "restart clears state")
	await tap_hs("butter_knife_world")
	await item("butter_knife"); await tap_hs("window")
	check(main.logic.flags["warning_count"] == 1, "warning 1 via UI")
	main._on_verb("look"); await tap_hs("under_bed"); main._on_verb("smart")
	await tap_hs("gameboy_world"); await tap_hs("screwdriver_world")
	await item("screwdriver"); await tap_hs("tamagotchi_world")
	check(main.logic.flags["tamagotchi_silenced"], "tamagotchi silenced via UI")
	await item("butter_knife"); await tap_hs("window")
	check(main.logic.flags["window_open"], "window open via UI")
	await tap_hs("remote_world"); main._on_verb("use"); await item("remote"); main._on_verb("smart")
	await tap_hs("walkman_world")
	await item("batteries"); await item("walkman")
	# save / load round trip through UI
	main._toggle_menu(); main._on_save(); await drain()
	main._on_restart(); await frames(3); await drain()
	main._toggle_menu(); main._on_load(); await drain()
	check(main.logic.flags["window_open"] and main.logic.flags["walkman_powered"], "save/load restores state")
	main._on_hint(); await drain()
	main._on_debug(); await frames(3); main._on_debug()
	await tap_hs("window")
	await frames(5)
	check(main.end_root.visible and main.logic.win_route == "window", "end screen (window)")
	print("UI SMOKE: " + ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	main.queue_free()
	await frames(2)
	quit(0 if fails == 0 else 1)
