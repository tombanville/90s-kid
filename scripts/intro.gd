extends Control
## Cinematic intro (SKG-6): painted stills with slow pans/zooms, title card, timed lines,
## music cue and the lock-in gag, then hands off to the bedroom. Any tap/click/key skips.
## Timeline lives in res://data/intro.json (script: scene1-bedroom/intro.md).

const DATA_PATH := "res://data/intro.json"
const GAME_SCENE := "res://main.tscn"
const W := 1280.0
const H := 800.0
const SKIP_GUARD := 0.25  # ignore input this soon after boot (the web start tap)
const SPEAKER_COLORS := {"Alex": Color(1.0, 0.96, 0.78), "Brother": Color(1.0, 0.62, 0.55)}

signal finished(skipped: bool)

var data: Dictionary = {}
var t := 0.0
var duration := 60.0
var done := false
var skipped := false
var shots: Array = []          # [{rect: TextureRect, def: Dictionary}]
var title_rect: TextureRect
var line_label: Label
var caption_label: Label
var skip_label: Label
var music: AudioStreamPlayer
var sfx_players: Array = []
var fired := {}
var fade_tween: Tween


func _ready() -> void:
	size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# The Music autoload starts the bedroom loop at boot; hold it while the intro cue plays.
	var bgm := get_node_or_null("/root/Music")
	if bgm:
		bgm.autostart = false
		bgm.stop()
	var txt := FileAccess.get_file_as_string(DATA_PATH)
	var d = JSON.parse_string(txt)
	if typeof(d) != TYPE_DICTIONARY:
		push_error("intro: could not read " + DATA_PATH)
		_finish(false)
		return
	data = d
	duration = float(data.get("duration", 60.0))
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.size = Vector2(W, H)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(black)
	for s in data.get("shots", []):
		var r := TextureRect.new()
		r.texture = load(String(s["image"]))
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_SCALE
		r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.visible = false
		add_child(r)
		shots.append({"rect": r, "def": s})
	var td: Dictionary = data.get("title", {})
	if not td.is_empty():
		title_rect = TextureRect.new()
		title_rect.texture = load(String(td["image"]))
		title_rect.size = Vector2(W, H)
		title_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		title_rect.stretch_mode = TextureRect.STRETCH_SCALE
		title_rect.pivot_offset = Vector2(380, 160)
		title_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_rect.modulate.a = 0.0
		add_child(title_rect)
	line_label = _outlined_label(34, Vector2(80, H - 190), Vector2(W - 160, 150))
	line_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	caption_label = _outlined_label(96, Vector2(0, 250), Vector2(W, 140))
	caption_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.35))
	caption_label.add_theme_constant_override("outline_size", 18)
	skip_label = _outlined_label(18, Vector2(W - 260, H - 40), Vector2(240, 30))
	skip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	skip_label.text = "tap to skip"
	skip_label.modulate.a = 0.55
	music = AudioStreamPlayer.new()
	var md: Dictionary = data.get("music", {})
	if md.has("stream") and ResourceLoader.exists(String(md["stream"])):
		music.stream = load(String(md["stream"]))
	music.volume_db = float(md.get("volume_db", 0.0))
	add_child(music)
	_update(0.0)


func _outlined_label(fs: int, pos: Vector2, sz: Vector2) -> Label:
	var l := Label.new()
	l.position = pos
	l.size = sz
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.08))
	l.add_theme_constant_override("outline_size", 10)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


func _process(delta: float) -> void:
	if done:
		return
	t += delta
	_update(t)
	if t >= duration:
		_finish(false)


## Jump the timeline (used by tests and for scrubbing). Fires events up to the new time.
func seek(to: float) -> void:
	t = to
	_update(t)


func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


func _cam(keys: Array, now: float) -> Vector3:
	if keys.is_empty():
		return Vector3(0.5, 0.5, 1.0)
	if now <= float(keys[0][0]):
		return Vector3(keys[0][1], keys[0][2], keys[0][3])
	for i in range(keys.size() - 1):
		var a: Array = keys[i]
		var b: Array = keys[i + 1]
		if now <= float(b[0]):
			var u := _ease((now - float(a[0])) / maxf(0.001, float(b[0]) - float(a[0])))
			return Vector3(lerpf(a[1], b[1], u), lerpf(a[2], b[2], u), lerpf(a[3], b[3], u))
	var l: Array = keys[keys.size() - 1]
	return Vector3(l[1], l[2], l[3])


## Index of the topmost visible shot at time `now` (or -1).
func shot_at(now: float) -> int:
	var best := -1
	for i in shots.size():
		var s: Dictionary = shots[i]["def"]
		if now >= float(s["in"]) and now < float(s["out"]):
			best = i
	return best


func _update(now: float) -> void:
	for sh in shots:
		var s: Dictionary = sh["def"]
		var r: TextureRect = sh["rect"]
		var t_in := float(s["in"])
		var t_out := float(s["out"])
		if now < t_in or now >= t_out:
			r.visible = false
			continue
		r.visible = true
		var a := 1.0
		var fi := float(s.get("fade_in", 0.0))
		var fo := float(s.get("fade_out", 0.0))
		if fi > 0.0:
			a = minf(a, (now - t_in) / fi)
		if fo > 0.0:
			a = minf(a, (t_out - now) / fo)
		r.modulate.a = clampf(a, 0.0, 1.0)
		var c := _cam(s.get("keys", []), now)
		var ts: Vector2 = r.texture.get_size()
		var sc := maxf(W / ts.x, H / ts.y) * maxf(1.0, c.z)
		var dsz := ts * sc
		var pos := Vector2(W * 0.5 - c.x * dsz.x, H * 0.5 - c.y * dsz.y)
		pos.x = clampf(pos.x, W - dsz.x, 0.0)
		pos.y = clampf(pos.y, H - dsz.y, 0.0)
		r.position = pos
		r.size = dsz
	# title card: pops in on the downbeat with a little overshoot, holds, fades
	if title_rect:
		var td: Dictionary = data["title"]
		var ti := float(td["in"]); var tf := float(td["full"]); var th := float(td["hold"]); var to := float(td["out"])
		var ta := 0.0
		var tsc := 1.0
		if now >= ti and now < to:
			if now < tf:
				var u := (now - ti) / maxf(0.001, tf - ti)
				ta = u
				tsc = lerpf(0.82, 1.06, u)
			elif now < th:
				ta = 1.0
				tsc = lerpf(1.06, 1.0, clampf((now - tf) / 0.35, 0.0, 1.0))
			else:
				ta = 1.0 - (now - th) / maxf(0.001, to - th)
		title_rect.modulate.a = clampf(ta, 0.0, 1.0)
		title_rect.scale = Vector2(tsc, tsc)
	# spoken line
	var line := current_line(now)
	if line.is_empty():
		line_label.text = ""
	else:
		line_label.text = String(line["text"])
		line_label.add_theme_color_override("font_color", SPEAKER_COLORS.get(String(line["speaker"]), Color.WHITE))
	# sfx + captions
	caption_label.text = ""
	for i in data.get("sfx", []).size():
		var e: Dictionary = data["sfx"][i]
		if now >= float(e["t"]) and not fired.has("sfx%d" % i):
			fired["sfx%d" % i] = true
			if now - float(e["t"]) < 0.5:
				_play_sfx(e)
		var ct := float(e.get("caption_t", e["t"]))
		if e.has("caption") and now >= ct and now < float(e.get("caption_end", ct + 1.5)):
			caption_label.text = String(e["caption"])
			var k := clampf((now - ct) / 0.12, 0.0, 1.0)
			caption_label.pivot_offset = caption_label.size * 0.5
			caption_label.scale = Vector2.ONE * lerpf(1.6, 1.0, k)
	# music events
	var md: Dictionary = data.get("music", {})
	for i in md.get("events", []).size():
		var ev: Dictionary = md["events"][i]
		if now >= float(ev["t"]) and not fired.has("m%d" % i):
			fired["m%d" % i] = true
			_music_event(ev, now)
	skip_label.visible = now < duration - 2.0


func current_line(now: float) -> Dictionary:
	for l in data.get("lines", []):
		if now >= float(l["t"]) and now < float(l["end"]):
			return l
	return {}


func _play_sfx(e: Dictionary) -> void:
	var p := AudioStreamPlayer.new()
	if ResourceLoader.exists(String(e["stream"])):
		p.stream = load(String(e["stream"]))
	p.volume_db = float(e.get("volume_db", 0.0))
	add_child(p)
	sfx_players.append(p)
	if p.stream:
		p.play()


func _music_event(ev: Dictionary, now: float) -> void:
	if music.stream == null:
		return
	match String(ev["do"]):
		"play":
			music.play(maxf(0.0, now - float(ev["t"])))
		"fadeout":
			if fade_tween and fade_tween.is_valid():
				fade_tween.kill()
			fade_tween = create_tween()
			fade_tween.tween_property(music, "volume_db", -60.0, float(ev.get("dur", 1.5)))


func _input(event: InputEvent) -> void:
	if done or t < SKIP_GUARD:
		return
	var tap := false
	if event is InputEventMouseButton and event.pressed:
		tap = true
	elif event is InputEventScreenTouch and event.pressed:
		tap = true
	elif event is InputEventKey and event.pressed and not event.echo:
		tap = true
	if tap:
		get_viewport().set_input_as_handled()
		skip()


func skip() -> void:
	_finish(true)


func _finish(was_skipped: bool) -> void:
	if done:
		return
	done = true
	skipped = was_skipped
	if music:
		music.stop()
	# gameplay begins: bring in the looping bedroom bed
	var bgm := get_node_or_null("/root/Music")
	if bgm and bgm.has_method("play_loop"):
		bgm.play_loop(bgm.BEDROOM_LOOP)
	# main.gd plays the shorter post-cinematic bedroom intro when this is set
	Engine.set_meta("intro_cinematic_seen", true)
	finished.emit(was_skipped)
	if get_tree().current_scene == self:
		get_tree().change_scene_to_file.call_deferred(GAME_SCENE)
