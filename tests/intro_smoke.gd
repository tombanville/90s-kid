extends SceneTree
## Cinematic intro smoke test (SKG-6): timeline sanity, shots/title/lines appear at the
## right times, a real tap skips to gameplay, playing to the end hands off to the bedroom
## with the post-cinematic intro, and the music bed switches from the intro cue to the loop.
##   godot --headless --fixed-fps 60 -s res://tests/intro_smoke.gd
var fails := 0
var result := {}

func frames(n: int) -> void:
	for i in n:
		await process_frame

func check(c: bool, msg: String) -> void:
	if not c:
		fails += 1
		print("  FAIL: " + msg)
	else:
		print("  ok: " + msg)

func click(pos: Vector2) -> void:
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = pos
		e.global_position = pos
		root.push_input(e)
		await frames(2)

func start_intro():
	var intro = load("res://intro.tscn").instantiate()
	root.add_child(intro)
	current_scene = intro
	result.clear()
	intro.finished.connect(func(sk): result["done"] = true; result["skipped"] = sk)
	await frames(3)
	return intro

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://autosave.json"))
	check(String(ProjectSettings.get_setting("application/run/main_scene")) == "res://intro.tscn", "intro is the start scene")
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/intro.json"))
	check(typeof(d) == TYPE_DICTIONARY, "intro.json parses")
	var dur := float(d["duration"])
	check(dur >= 45.0 and dur <= 75.0, "duration %.1f s within 45-75" % dur)
	check(d["shots"].size() >= 4, "%d shots" % d["shots"].size())
	var prev_out := 0.0
	var gap_free := true
	for s in d["shots"]:
		check(ResourceLoader.exists(String(s["image"])), "still exists: " + String(s["image"]))
		if float(s["in"]) > prev_out + 0.01: gap_free = false
		prev_out = maxf(prev_out, float(s["out"]))
	check(gap_free and prev_out >= dur - 0.01, "shots cover the whole timeline")
	check(ResourceLoader.exists(String(d["music"]["stream"])), "intro music cue exists")
	for l in d["lines"]:
		check(String(l["text"]).length() > 0 and float(l["end"]) > float(l["t"]), "line ok: " + String(l["text"]).left(28))

	# --- timeline behaviour
	var intro = await start_intro()
	var bgm = root.get_node_or_null("Music")
	check(bgm == null or not bgm.bed.playing, "bedroom loop held during intro")
	check(intro.music.stream != null and intro.music.playing, "intro cue playing")
	check(intro.shot_at(1.0) == 0, "house shot first")
	intro.seek(15.0); await frames(1)
	check(intro.title_rect.modulate.a > 0.9, "title card visible at 15 s")
	intro.seek(28.0); await frames(1)
	check(intro.line_label.text.begins_with("Saturday morning"), "Alex setup line at 28 s")
	check(intro.shots[intro.shot_at(28.0)]["def"]["id"] == "bed", "bed shot at 28 s")
	intro.seek(64.6); await frames(1)
	check(intro.caption_label.text == "CLICK!", "lock-in CLICK! caption")
	check(intro.shots[intro.shot_at(60.0)]["def"]["id"] == "hallway", "hallway shot for the gag")
	check(not intro.done, "still running before the end")

	# --- tap skips straight to gameplay
	await click(Vector2(640, 400))
	await frames(6)
	check(result.get("skipped", false), "real tap skipped the intro")
	var main = root.get_node_or_null("Main")
	check(main != null, "skip loaded the bedroom (Main)")
	if bgm: check(bgm.bed.playing, "bedroom loop starts with gameplay")
	if main:
		check(main.in_dialogue, "bedroom intro dialogue starts after skip")
		# post-cinematic intro skips the 'Black. A lock clicks.' opener
		check(not main.dlg_text.text.begins_with("Black."), "post-cinematic intro used (%s)" % main.dlg_text.text.left(30))
		main.queue_free()
	await frames(3)

	# --- play out to the end (fast-forward) also hands off
	if Engine.has_meta("intro_cinematic_seen"):
		Engine.remove_meta("intro_cinematic_seen")
	var intro2 = await start_intro()
	intro2.seek(dur - 0.05)
	await frames(10)
	check(result.get("done", false) and not result.get("skipped", true), "intro ends by itself")
	check(root.get_node_or_null("Main") != null, "end of intro loads the bedroom")
	print("INTRO SMOKE: " + ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	var m2 = root.get_node_or_null("Main")
	if m2: m2.queue_free()
	await frames(3)
	quit(0 if fails == 0 else 1)
