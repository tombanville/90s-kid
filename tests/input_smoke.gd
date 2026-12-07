extends SceneTree
## Sends real InputEvents through the viewport (not direct function calls) to prove taps reach the game.
##   godot --headless --fixed-fps 60 -s res://tests/input_smoke.gd
var main
var fails := 0

func frames(n: int) -> void:
	for i in n:
		await process_frame

func click(pos: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = pos
	m.global_position = pos
	root.push_input(m)
	await frames(1)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = pos
		e.global_position = pos
		root.push_input(e)
		await frames(2)

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://autosave.json"))
	root.size = Vector2i(1280, 800)
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await frames(5)
	var guard := 0
	while main.in_dialogue and guard < 60:
		await click(Vector2(640, 500)); guard += 1
	if main.in_dialogue: fails += 1; print("FAIL: intro never closed by real clicks")
	else: print("ok: intro dismissed by real clicks (%d)" % guard)
	var r: Rect2 = main._rect_px(main.logic.hotspots_by_id["walkman_world"]["rect_pct"])
	await click(r.get_center())
	await frames(240)
	if not main.logic.inventory.has("walkman"): fails += 1; print("FAIL: real tap did not pick up walkman")
	else: print("ok: real tap walked and picked up walkman")
	guard = 0
	while main.in_dialogue and guard < 20:
		await click(Vector2(640, 500)); guard += 1
	# tap the inventory button for real: select, then tap Menu button
	print("INPUT SMOKE: " + ("PASS" if fails == 0 else "FAIL"))
	main.queue_free()
	await frames(2)
	quit(0 if fails == 0 else 1)
