extends SceneTree
## Alex animation smoke test: walking plays the matching walk cycle, stopping returns to idle,
## and his on-screen height follows the depth scale.
##   godot --headless --fixed-fps 60 -s res://tests/anim_smoke.gd
var main
var fails := 0

func frames(n: int) -> void:
	for i in n:
		await process_frame

func check(c: bool, msg: String) -> void:
	if not c:
		fails += 1
		print("  FAIL: " + msg)
	else:
		print("  ok: " + msg)

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://autosave.json"))
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await frames(5)
	for i in 200:
		if not main.in_dialogue: break
		main._next_line(); await process_frame
	var a = main.alex
	check(a is AnimatedSprite2D, "Alex is an AnimatedSprite2D")
	for anim_name in ["idle_down", "idle_left", "idle_right", "idle_up", "walk_left", "walk_right", "walk_up", "walk_down"]:
		check(a.sprite_frames.has_animation(anim_name), "has " + anim_name)
	check(a.sprite_frames.get_frame_count("walk_right") >= 6, "walk_right has 6+ frames")
	check(a.animation.begins_with("idle"), "idle at start (%s)" % a.animation)
	var start: Vector2 = a.position
	main._walk_to(start + Vector2(400, 0))
	await frames(10)
	check(a.animation == "walk_right" and a.is_playing(), "walking right plays walk_right")
	var f0: int = a.frame
	await frames(20)
	check(a.frame != f0, "walk frames advance")
	await frames(120)
	check(a.animation == "idle_right", "stops in idle_right (%s)" % a.animation)
	main._walk_to(a.position + Vector2(-500, 0))
	await frames(10)
	check(a.animation == "walk_left", "walking left plays walk_left")
	await frames(150)
	main._walk_to(Vector2(a.position.x, main.SCENE_H * main.FLOOR_MIN))
	await frames(5)
	check(a.animation == "walk_up", "walking up plays walk_up")
	await frames(120)
	var far_h: float = main._alex_height()
	main._walk_to(Vector2(a.position.x, main.SCENE_H * main.FLOOR_MAX))
	await frames(5)
	check(a.animation == "walk_down", "walking down plays walk_down")
	await frames(120)
	var near_h: float = main._alex_height()
	check(absf(far_h - main.ALEX_H_FAR) < 2.0 and absf(near_h - main.ALEX_H_NEAR) < 2.0, "depth scale %.0f -> %.0f px" % [far_h, near_h])
	main._walk_to(a.position + Vector2(300, 0))
	await frames(100)
	await frames(int(60 * (main.IDLE_TURN_DELAY + 0.5)))
	check(a.animation == "idle_down", "turns to face camera after idling (%s)" % a.animation)
	print("ANIM SMOKE: " + ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	main.queue_free()
	await frames(2)
	quit(0 if fails == 0 else 1)
