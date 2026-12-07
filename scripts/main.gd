extends Control
## UI, input, walking and presentation for Scene 1. All rules live in logic.gd.

const Logic = preload("res://scripts/logic.gd")

const W := 1280.0
const SCENE_H := 720.0
const BAR_H := 80.0
const FLOOR_MIN := 0.70
const FLOOR_MAX := 0.96
const WALK_SPEED := 460.0
const LONG_PRESS := 0.45
const SAVE_PATH := "user://save_slot.json"
const AUTO_PATH := "user://autosave.json"
const ALEX_START := Vector2(48, 84)
## Alex sprite atlas (built by sprites/tools/build_sprites.py): idle + walk cycles.
const ALEX_SHEET := "res://art/alex_sheet.png"
const ALEX_META := "res://art/alex_sheet.json"
## Displayed figure height at the back / front of the walkable floor, matched to the
## approved round-4 in-room composite (about 500 px tall with feet on the rug).
const ALEX_H_FAR := 420.0
const ALEX_H_NEAR := 530.0
const IDLE_TURN_DELAY := 4.0  # seconds standing in profile/back before facing the camera

const ITEM_ICONS := {
	"walkman": "res://art/walkman.png", "remote": "res://art/remote.png",
	"batteries": "res://art/batteries.png", "magazine": "res://art/magazine.png",
	"hanger": "res://art/hanger.png", "butter_knife": "res://art/butter_knife.png",
	"gameboy": "res://art/gameboy.png", "screwdriver": "res://art/screwdriver.png",
	"tamagotchi": "res://art/tamagotchi.png", "key": "res://art/key.png",
	"cassette": "res://art/cassette.png",
}
## Items the placeholder background does not show; drawn at their hotspot while visible.
const WORLD_SPRITES := {
	"walkman_world": "walkman", "tamagotchi_world": "tamagotchi", "remote_world": "remote",
	"butter_knife_world": "butter_knife", "gameboy_world": "gameboy",
	"screwdriver_world": "screwdriver", "hanger_world": "hanger",
}

var logic
var icons := {}
var verb := "smart"
var selected_item := ""
var queue: Array = []
var in_dialogue := false
var pending_goto := false
var debug_on := false
var menu_open := false

var press_active := false
var press_pos := Vector2.ZERO
var press_time := 0.0
var long_fired := false
var inv_press_time := 0.0

var bg: TextureRect
var overlay: Control
var alex: AnimatedSprite2D
var alex_fig_h := 530.0
var alex_dir := "down"
var alex_walking := false
var idle_time := 0.0
var walk_tween: Tween
var status_label: Label
var bar: Panel
var verb_buttons := {}
var inv_box: HBoxContainer
var dlg_root: Control
var dlg_speaker: Label
var dlg_text: Label
var dlg_more: Label
var menu_root: Control
var end_root: Control
var end_label: Label
var debug_btn: Button
var beep_player: AudioStreamPlayer
var beep_timer := 0.0
var time_acc := 0.0


func _ready() -> void:
	# The root must not swallow clicks, or _unhandled_input never sees taps on the scene.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	logic = Logic.new()
	if not logic.load_data():
		var err := Label.new()
		err.text = "Could not load res://data/bedroom.json"
		add_child(err)
		return
	for k in ITEM_ICONS:
		icons[k] = load(ITEM_ICONS[k])
	_build_theme()
	_build_scene()
	_build_bar()
	_build_dialogue()
	_build_menu()
	_build_end()
	if FileAccess.file_exists(AUTO_PATH) and _load_from(AUTO_PATH) and not logic.won and logic.flags.get("intro_done", false):
		_play(logic.line_events("sys_welcome"))
	else:
		_new_game()


# ================================================================ build

func _build_theme() -> void:
	var t := Theme.new()
	t.default_font_size = 24
	theme = t


func _build_scene() -> void:
	size = Vector2(W, SCENE_H + BAR_H)
	bg = TextureRect.new()
	bg.texture = load("res://art/bg.png")
	bg.position = Vector2.ZERO
	bg.size = Vector2(W, SCENE_H)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	overlay = Control.new()
	overlay.position = Vector2.ZERO
	overlay.size = Vector2(W, SCENE_H)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(_draw_overlay)
	add_child(overlay)

	alex = _build_alex()
	add_child(alex)
	_place_alex(_pct(ALEX_START))

	status_label = Label.new()
	status_label.position = Vector2(12, 8)
	status_label.size = Vector2(W - 24, 40)
	status_label.add_theme_font_size_override("font_size", 22)
	status_label.add_theme_color_override("font_color", Color(1, 0.95, 0.75))
	status_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	status_label.add_theme_constant_override("outline_size", 6)
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(status_label)

	beep_player = AudioStreamPlayer.new()
	beep_player.stream = load("res://audio/beep.wav")
	beep_player.volume_db = -14.0
	add_child(beep_player)


func _style(col: Color, border: Color = Color(0, 0, 0, 0), radius: int = 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = col
	s.border_color = border
	s.set_border_width_all(2 if border.a > 0 else 0)
	s.set_corner_radius_all(radius)
	return s


func _build_bar() -> void:
	bar = Panel.new()
	bar.position = Vector2(0, SCENE_H)
	bar.size = Vector2(W, BAR_H)
	bar.add_theme_stylebox_override("panel", _style(Color(0.10, 0.08, 0.12), Color(0.35, 0.28, 0.2), 0))
	add_child(bar)
	var x := 8.0
	for v in [["smart", "Tap"], ["look", "Look"], ["use", "Use"], ["talk", "Talk"]]:
		var b := Button.new()
		b.text = v[1]
		b.toggle_mode = true
		b.position = Vector2(x, 8)
		b.size = Vector2(78, 64)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 22)
		b.pressed.connect(_on_verb.bind(v[0]))
		bar.add_child(b)
		verb_buttons[v[0]] = b
		x += 84
	var sc := ScrollContainer.new()
	sc.position = Vector2(x + 6, 4)
	sc.size = Vector2(W - x - 6 - 190, 72)
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bar.add_child(sc)
	inv_box = HBoxContainer.new()
	inv_box.add_theme_constant_override("separation", 6)
	sc.add_child(inv_box)
	var hint := Button.new()
	hint.text = "Hint"
	hint.position = Vector2(W - 184, 8)
	hint.size = Vector2(84, 64)
	hint.focus_mode = Control.FOCUS_NONE
	hint.pressed.connect(_on_hint)
	bar.add_child(hint)
	var menu := Button.new()
	menu.text = "Menu"
	menu.position = Vector2(W - 94, 8)
	menu.size = Vector2(86, 64)
	menu.focus_mode = Control.FOCUS_NONE
	menu.pressed.connect(_toggle_menu)
	bar.add_child(menu)
	_refresh_verbs()


func _build_dialogue() -> void:
	dlg_root = Control.new()
	dlg_root.position = Vector2.ZERO
	dlg_root.size = Vector2(W, SCENE_H + BAR_H)
	dlg_root.mouse_filter = Control.MOUSE_FILTER_STOP
	dlg_root.gui_input.connect(_on_dialogue_input)
	dlg_root.visible = false
	add_child(dlg_root)
	var box := Panel.new()
	box.position = Vector2(40, SCENE_H - 230)
	box.size = Vector2(W - 80, 210)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_stylebox_override("panel", _style(Color(0.06, 0.05, 0.08, 0.92), Color(0.85, 0.7, 0.35), 12))
	dlg_root.add_child(box)
	dlg_speaker = Label.new()
	dlg_speaker.position = Vector2(24, 12)
	dlg_speaker.size = Vector2(W - 128, 36)
	dlg_speaker.add_theme_font_size_override("font_size", 26)
	dlg_speaker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(dlg_speaker)
	dlg_text = Label.new()
	dlg_text.position = Vector2(24, 50)
	dlg_text.size = Vector2(W - 128, 130)
	dlg_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dlg_text.add_theme_font_size_override("font_size", 30)
	dlg_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(dlg_text)
	dlg_more = Label.new()
	dlg_more.position = Vector2(W - 300, 174)
	dlg_more.size = Vector2(190, 30)
	dlg_more.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	dlg_more.add_theme_font_size_override("font_size", 18)
	dlg_more.add_theme_color_override("font_color", Color(0.8, 0.75, 0.6))
	dlg_more.text = "tap to continue"
	dlg_more.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(dlg_more)


func _build_menu() -> void:
	menu_root = Control.new()
	menu_root.size = Vector2(W, SCENE_H + BAR_H)
	menu_root.mouse_filter = Control.MOUSE_FILTER_STOP
	menu_root.visible = false
	add_child(menu_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.size = menu_root.size
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_root.add_child(dim)
	var box := Panel.new()
	box.position = Vector2(W / 2 - 220, 110)
	box.size = Vector2(440, 500)
	box.add_theme_stylebox_override("panel", _style(Color(0.12, 0.1, 0.14), Color(0.85, 0.7, 0.35), 14))
	menu_root.add_child(box)
	var title := Label.new()
	title.text = "90's Kid — Bedroom"
	title.position = Vector2(0, 14)
	title.size = Vector2(440, 40)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	box.add_child(title)
	var y := 70.0
	var entries := [["Save", _on_save], ["Load", _on_load], ["Restart", _on_restart], ["Debug: hotspots", _on_debug], ["Close", _toggle_menu]]
	for e in entries:
		var b := Button.new()
		b.text = e[0]
		b.position = Vector2(40, y)
		b.size = Vector2(360, 66)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 26)
		b.pressed.connect(e[1])
		box.add_child(b)
		if e[0].begins_with("Debug"):
			debug_btn = b
		y += 82


func _build_end() -> void:
	end_root = Control.new()
	end_root.size = Vector2(W, SCENE_H + BAR_H)
	end_root.mouse_filter = Control.MOUSE_FILTER_STOP
	end_root.visible = false
	add_child(end_root)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.02, 0.04, 0.92)
	dim.size = end_root.size
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	end_root.add_child(dim)
	end_label = Label.new()
	end_label.position = Vector2(80, 180)
	end_label.size = Vector2(W - 160, 260)
	end_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	end_label.add_theme_font_size_override("font_size", 34)
	end_root.add_child(end_label)
	var b := Button.new()
	b.text = "Play again"
	b.position = Vector2(W / 2 - 150, 480)
	b.size = Vector2(300, 76)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 28)
	b.pressed.connect(_on_restart)
	end_root.add_child(b)


# ================================================================ helpers

func _pct(p: Vector2) -> Vector2:
	return Vector2(p.x * W / 100.0, p.y * SCENE_H / 100.0)


func _rect_px(r: Dictionary) -> Rect2:
	return Rect2(r["x"] * W / 100.0, r["y"] * SCENE_H / 100.0, r["w"] * W / 100.0, r["h"] * SCENE_H / 100.0)


func _clamp_floor(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, 40.0, W - 40.0), clampf(p.y, SCENE_H * FLOOR_MIN, SCENE_H * FLOOR_MAX))


func _build_alex() -> AnimatedSprite2D:
	var spr := AnimatedSprite2D.new()
	var sheet: Texture2D = load(ALEX_SHEET)
	var meta = JSON.parse_string(FileAccess.get_file_as_string(ALEX_META))
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	var feet := Vector2(64, 548)
	if typeof(meta) == TYPE_DICTIONARY:
		feet = Vector2(meta["feet"][0], meta["feet"][1])
		alex_fig_h = float(meta["figure_h"])
		var rects: Array = meta["rects"]
		for anim_name in meta["anims"]:
			frames.add_animation(anim_name)
			frames.set_animation_loop(anim_name, true)
			frames.set_animation_speed(anim_name, float(meta["fps"].get(anim_name, 8.0)))
			for idx in meta["anims"][anim_name]:
				var r: Array = rects[int(idx)]
				var at := AtlasTexture.new()
				at.atlas = sheet
				at.region = Rect2(r[0], r[1], r[2], r[3])
				frames.add_frame(anim_name, at)
	spr.sprite_frames = frames
	spr.centered = false
	spr.offset = -feet  # feet at origin
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	# soft contact shadow on the floor, drawn behind him
	var sh := Sprite2D.new()
	sh.texture = load("res://art/alex_shadow.png")
	sh.show_behind_parent = true
	sh.scale = Vector2(1.35, 1.2)
	sh.position = Vector2(0, -4)
	spr.add_child(sh)
	if frames.has_animation("idle_down"):
		spr.play("idle_down")
	return spr


## Displayed height of Alex's figure in scene pixels.
func _alex_height() -> float:
	return alex_fig_h * alex.scale.y


func _set_alex_anim(anim_name: String) -> void:
	if alex.sprite_frames and alex.sprite_frames.has_animation(anim_name) and alex.animation != anim_name:
		alex.play(anim_name)


## Turn Alex to face a direction ("left", "right", "up", "down") while standing.
func _face(dir: String) -> void:
	alex_dir = dir
	idle_time = 0.0
	if not alex_walking:
		_set_alex_anim("idle_" + dir)


func _face_point(x: float) -> void:
	if absf(x - alex.position.x) > 4.0:
		_face("left" if x < alex.position.x else "right")


func _dir_for(v: Vector2) -> String:
	# Mostly horizontal travel uses the profile walk; the floor is shallow, so
	# only clearly vertical moves use the front/back cycles.
	if absf(v.x) >= absf(v.y) * 0.9:
		return "left" if v.x < 0.0 else "right"
	return "up" if v.y < 0.0 else "down"


func _place_alex(p: Vector2) -> void:
	alex.position = p
	var t := clampf((p.y - SCENE_H * FLOOR_MIN) / (SCENE_H * (FLOOR_MAX - FLOOR_MIN)), 0.0, 1.0)
	var target_h := lerpf(ALEX_H_FAR, ALEX_H_NEAR, t)
	var s := target_h / alex_fig_h
	alex.scale = Vector2(s, s)
	if alex_walking:
		# keep the feet from sliding: one 8-frame profile cycle covers two steps (~0.84 x height)
		var h := _alex_height()
		if alex_dir == "left" or alex_dir == "right":
			alex.speed_scale = (8.0 * WALK_SPEED / (0.84 * h)) / 10.0
		else:
			alex.speed_scale = 1.0


func _walk_to(target: Vector2, then: Callable = Callable()) -> void:
	target = _clamp_floor(target)
	if walk_tween and walk_tween.is_valid():
		walk_tween.kill()
	var dist := alex.position.distance_to(target)
	if dist < 6.0:
		_end_walk()
		if then.is_valid():
			then.call()
		return
	alex_dir = _dir_for(target - alex.position)
	alex_walking = true
	_set_alex_anim("walk_" + alex_dir)
	walk_tween = create_tween()
	walk_tween.tween_method(_place_alex, alex.position, target, dist / WALK_SPEED)
	walk_tween.tween_callback(_end_walk)
	if then.is_valid():
		walk_tween.tween_callback(then)


func _end_walk() -> void:
	alex_walking = false
	alex.speed_scale = 1.0
	idle_time = 0.0
	_set_alex_anim("idle_" + alex_dir)


func _hotspot_name(h: Dictionary) -> String:
	return String(h.get("name", h["id"]))


# ================================================================ input

func _process(delta: float) -> void:
	time_acc += delta
	if not alex_walking and alex_dir != "down":
		idle_time += delta
		if idle_time > IDLE_TURN_DELAY and not in_dialogue:
			_face("down")
	if press_active and not long_fired and _now() - press_time > LONG_PRESS:
		long_fired = true
		_on_scene_tap(press_pos, true)
	# beeping tamagotchi
	if not logic.won and not logic.flags.get("tamagotchi_silenced", true):
		beep_timer -= delta
		if beep_timer <= 0.0:
			beep_timer = 7.0
			if beep_player.stream:
				beep_player.play()
		overlay.queue_redraw()


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _unhandled_input(event: InputEvent) -> void:
	if in_dialogue or menu_open or end_root.visible:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				press_active = true
				press_pos = mb.position
				press_time = _now()
				long_fired = false
			else:
				if press_active and not long_fired:
					_on_scene_tap(mb.position, false)
				press_active = false
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_on_scene_tap(mb.position, true)
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_L: _on_verb("look")
			KEY_U: _on_verb("use")
			KEY_T: _on_verb("talk")
			KEY_S: _on_verb("smart")
			KEY_H: _on_hint()
			KEY_D: _on_debug()
			KEY_ESCAPE: _toggle_menu()


func _on_scene_tap(pos: Vector2, long_press: bool) -> void:
	if pos.y > SCENE_H:
		return
	var h = logic.hotspot_at(pos.x * 100.0 / W, pos.y * 100.0 / SCENE_H)
	var v := "look" if long_press else verb
	if h == null or (String(h["id"]) == "rug" and v == "smart"):
		if selected_item != "":
			_select_item("")
		_walk_to(pos)
		return
	var hid := String(h["id"])
	if selected_item != "" and not long_press:
		var it := selected_item
		_select_item("")
		_go_and(h, func(): _play(logic.use_item_on(it, hid)))
		return
	if v == "smart":
		v = logic.smart_verb(h)
		if v == "walk":
			_walk_to(pos)
			return
	if v == "look":
		# Looking doesn't need a walk; just turn toward it.
		var cx: float = _rect_px(h["rect_pct"]).get_center().x
		_face_point(cx)
		_play(logic.act("look", hid))
		return
	_go_and(h, func(): _play(logic.act(v, hid)))


func _go_and(h: Dictionary, action: Callable) -> void:
	var wt = h.get("walk_to_pct")
	if wt == null:
		action.call()
		return
	_walk_to(_pct(Vector2(wt["x"], wt["y"])), action)


func _on_verb(v: String) -> void:
	verb = v
	_refresh_verbs()


func _refresh_verbs() -> void:
	for k in verb_buttons:
		verb_buttons[k].button_pressed = (k == verb)
	_refresh_status()


func _refresh_status() -> void:
	if selected_item != "":
		status_label.text = "Use %s with…  (tap it again to use it alone)" % logic.item_name(selected_item)
	elif verb != "smart":
		status_label.text = verb.capitalize() + "…"
	else:
		status_label.text = ""


# ================================================================ inventory

func _refresh_inventory() -> void:
	for c in inv_box.get_children():
		inv_box.remove_child(c)
		c.queue_free()
	for id in logic.inventory:
		var b := Button.new()
		b.custom_minimum_size = Vector2(72, 72)
		b.icon = icons.get(id)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.tooltip_text = logic.item_name(id)
		b.focus_mode = Control.FOCUS_NONE
		var sel: bool = id == selected_item
		b.add_theme_stylebox_override("normal", _style(Color(0.85, 0.65, 0.2, 0.55) if sel else Color(0.2, 0.17, 0.22), Color(1, 0.85, 0.4) if sel else Color(0.4, 0.33, 0.25), 8))
		b.add_theme_stylebox_override("hover", b.get_theme_stylebox("normal"))
		b.add_theme_stylebox_override("pressed", _style(Color(0.85, 0.65, 0.2, 0.7), Color(1, 0.85, 0.4), 8))
		b.button_down.connect(func(): inv_press_time = _now())
		b.pressed.connect(_on_item_tap.bind(id))
		inv_box.add_child(b)


func _on_item_tap(id: String) -> void:
	if in_dialogue or menu_open:
		return
	var long_press := _now() - inv_press_time > LONG_PRESS
	if long_press or (verb == "look" and selected_item == ""):
		_play(logic.item_look(id))
		return
	if verb == "use" and selected_item == "" and logic.item_has_use(id):
		_play(logic.item_use(id))
		return
	if selected_item == "":
		_select_item(id)
	elif selected_item == id:
		_select_item("")
		if logic.item_has_use(id):
			_play(logic.item_use(id))
	else:
		var a := selected_item
		_select_item("")
		_play(logic.combine(a, id))


func _select_item(id: String) -> void:
	selected_item = id
	_refresh_inventory()
	_refresh_status()


# ================================================================ dialogue

func _play(events: Array) -> void:
	for e in events:
		match String(e.get("type", "")):
			"line":
				queue.append({"speaker": e["speaker"], "text": e["text"]})
			"stage":
				queue.append({"speaker": "", "text": "[ " + String(e["text"]) + " ]", "stage": true})
			"objective":
				queue.append({"speaker": "Objective", "text": String(e["text"])})
			"goto":
				pending_goto = true
	_after_action()
	if not in_dialogue:
		_next_line()


func _next_line() -> void:
	if queue.is_empty():
		in_dialogue = false
		dlg_root.visible = false
		if pending_goto:
			pending_goto = false
			_show_end()
		return
	in_dialogue = true
	dlg_root.visible = true
	var q: Dictionary = queue.pop_front()
	var sp := String(q["speaker"])
	dlg_speaker.text = sp
	var col := Color(1, 0.85, 0.45)
	if sp == "Brother" or sp == "Sibling":
		col = Color(1, 0.55, 0.55)
	elif sp == "Hint":
		col = Color(0.6, 0.9, 1)
	elif sp == "Objective":
		col = Color(0.7, 1, 0.6)
	dlg_speaker.add_theme_color_override("font_color", col)
	dlg_text.text = String(q["text"])
	dlg_text.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85) if q.get("stage", false) else Color(1, 1, 1))
	dlg_more.text = "tap to continue" if not queue.is_empty() else "tap to close"


func _on_dialogue_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_next_line()
		accept_event()


func _after_action() -> void:
	_refresh_inventory()
	_refresh_status()
	overlay.queue_redraw()
	_save_to(AUTO_PATH)


# ================================================================ buttons

func _on_hint() -> void:
	if in_dialogue or menu_open:
		return
	_play(logic.next_hint())


func _toggle_menu() -> void:
	menu_open = not menu_open
	menu_root.visible = menu_open
	debug_btn.text = "Debug: hotspots " + ("ON" if debug_on else "OFF")


func _on_save() -> void:
	_save_to(SAVE_PATH)
	_toggle_menu()
	_play(logic.line_events("sys_saved"))


func _on_load() -> void:
	_toggle_menu()
	if FileAccess.file_exists(SAVE_PATH) and _load_from(SAVE_PATH):
		_play(logic.line_events("sys_loaded"))
	else:
		_play(logic.line_events("sys_nosave"))


func _on_restart() -> void:
	if menu_open:
		_toggle_menu()
	end_root.visible = false
	_new_game()


func _on_debug() -> void:
	debug_on = not debug_on
	debug_btn.text = "Debug: hotspots " + ("ON" if debug_on else "OFF")
	overlay.queue_redraw()


func _new_game() -> void:
	logic.new_game()
	queue.clear()
	pending_goto = false
	selected_item = ""
	verb = "smart"
	_refresh_verbs()
	if walk_tween and walk_tween.is_valid():
		walk_tween.kill()
	alex_walking = false
	_place_alex(_pct(ALEX_START))
	_face("down")
	# Coming straight from the cinematic (which already showed the lock-in), skip the
	# "Black. A lock clicks." opener. Restarts later get the full in-game intro.
	var intro_id := "intro"
	if Engine.has_meta("intro_cinematic_seen") and logic.data.get("cutscenes", {}).has("intro_after_cinematic"):
		intro_id = "intro_after_cinematic"
		Engine.remove_meta("intro_cinematic_seen")
	_play(logic.cutscene_events(intro_id))


func _show_end() -> void:
	var how := "out the window" if logic.win_route == "window" else "through the door"
	end_label.text = "Alex escaped %s, Walkman blasting.\n\nEnd of Scene 1.\nNext: the backyard and the bike." % how
	end_root.visible = true


func _save_to(path: String) -> void:
	var d: Dictionary = logic.to_dict()
	d["alex"] = [alex.position.x, alex.position.y]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d))
		f.close()


func _load_from(path: String) -> bool:
	var txt := FileAccess.get_file_as_string(path)
	var d = JSON.parse_string(txt)
	if typeof(d) != TYPE_DICTIONARY:
		return false
	logic.from_dict(d)
	var a = d.get("alex", null)
	if a is Array and a.size() == 2:
		_place_alex(_clamp_floor(Vector2(float(a[0]), float(a[1]))))
	queue.clear()
	selected_item = ""
	_refresh_inventory()
	_refresh_status()
	overlay.queue_redraw()
	if logic.won:
		_show_end()
	return true


# ================================================================ drawing

func _hs_rect(id: String) -> Rect2:
	return _rect_px(logic.hotspots_by_id[id]["rect_pct"])


func _draw_icon_in(tex: Texture2D, r: Rect2, alpha: float = 1.0) -> void:
	if tex == null:
		return
	var ts := tex.get_size()
	var s := minf(r.size.x / ts.x, r.size.y / ts.y)
	var sz := ts * s
	overlay.draw_texture_rect(tex, Rect2(r.get_center() - sz / 2.0, sz), false, Color(1, 1, 1, alpha))


func _draw_overlay() -> void:
	var f: Dictionary = logic.flags
	# --- door (not in placeholder art)
	var d := _hs_rect("door")
	overlay.draw_rect(d, Color(0.36, 0.23, 0.13, 0.62 if not f.get("door_unlocked", false) else 0.35))
	overlay.draw_rect(d, Color(0.15, 0.09, 0.05, 0.9), false, 3.0)
	overlay.draw_rect(Rect2(d.position + Vector2(10, 18), Vector2(d.size.x - 20, d.size.y * 0.36)), Color(0.2, 0.12, 0.06, 0.5), false, 2.0)
	overlay.draw_rect(Rect2(d.position + Vector2(10, d.size.y * 0.48), Vector2(d.size.x - 20, d.size.y * 0.42)), Color(0.2, 0.12, 0.06, 0.5), false, 2.0)
	overlay.draw_circle(Vector2(d.end.x - 14, d.position.y + d.size.y * 0.5), 6.0, Color(0.85, 0.7, 0.3))
	overlay.draw_rect(Rect2(d.position.x, d.end.y - 5, d.size.x, 5), Color(1, 0.88, 0.55, 0.85))  # hallway light under the door
	if f.get("door_unlocked", false):
		overlay.draw_rect(Rect2(d.end.x - 6, d.position.y, 6, d.size.y), Color(1, 0.9, 0.6, 0.6))
	# --- magazine under the door
	if f.get("magazine_under_door", false):
		var m := _hs_rect("magazine_under")
		_draw_icon_in(icons["magazine"], m)
		if f.get("key_on_magazine", false):
			_draw_icon_in(icons["key"], Rect2(m.position + Vector2(4, 4), m.size * 0.6))
	# --- closet (not in placeholder art)
	var c := _hs_rect("closet")
	if f.get("closet_open", false):
		overlay.draw_rect(c, Color(0.07, 0.05, 0.05, 0.82))
		var cols := [Color(0.25, 0.35, 0.6), Color(0.6, 0.2, 0.2), Color(0.3, 0.5, 0.3), Color(0.55, 0.5, 0.35)]
		var shift := 14.0 if f.get("clothes_moved", false) else 0.0
		for i in 4:
			var w := c.size.x / 5.0
			var x := c.position.x + 6 + i * w + (shift if i >= 2 else -shift * 0.3)
			overlay.draw_rect(Rect2(x, c.position.y + c.size.y * 0.22, w - 4, c.size.y * 0.5), cols[i])
		overlay.draw_line(Vector2(c.position.x, c.position.y + c.size.y * 0.2), Vector2(c.end.x, c.position.y + c.size.y * 0.2), Color(0.6, 0.6, 0.6), 3.0)
	else:
		overlay.draw_rect(c, Color(0.42, 0.3, 0.18, 0.5))
		overlay.draw_line(Vector2(c.get_center().x, c.position.y), Vector2(c.get_center().x, c.end.y), Color(0.15, 0.1, 0.05, 0.8), 2.0)
		var yy := c.position.y + 30
		while yy < c.end.y - 10:
			overlay.draw_line(Vector2(c.position.x + 6, yy), Vector2(c.end.x - 6, yy), Color(0.2, 0.13, 0.07, 0.45), 2.0)
			yy += 12
	overlay.draw_rect(c, Color(0.15, 0.09, 0.05, 0.85), false, 3.0)
	# --- window state
	var wr := _hs_rect("window")
	if f.get("window_paint_scored", false) and not f.get("window_open", false):
		for i in 9:
			var px := wr.position.x + 20 + i * (wr.size.x - 40) / 8.0
			overlay.draw_line(Vector2(px, wr.end.y - 8), Vector2(px + 8, wr.end.y - 2), Color(1, 1, 1, 0.9), 2.0)
	if f.get("window_open", false):
		overlay.draw_rect(Rect2(wr.position.x + 10, wr.end.y - 70, wr.size.x - 20, 60), Color(0.75, 0.9, 1, 0.35))
		overlay.draw_rect(Rect2(wr.position.x + 10, wr.end.y - 70, wr.size.x - 20, 60), Color(1, 1, 1, 0.8), false, 2.0)
	# --- world items the placeholder art doesn't show
	for hid in WORLD_SPRITES:
		var h: Dictionary = logic.hotspots_by_id.get(hid, {})
		if h.is_empty() or not logic.is_visible(h):
			continue
		var r := _rect_px(h["rect_pct"])
		var grown := r.grow(6)
		_draw_icon_in(icons[WORLD_SPRITES[hid]], grown)
	# --- beeping tamagotchi
	if not f.get("tamagotchi_silenced", false) and fmod(time_acc, 1.4) < 0.5:
		var tp: Vector2
		var th: Dictionary = logic.hotspots_by_id["tamagotchi_world"]
		if logic.is_visible(th):
			tp = _rect_px(th["rect_pct"]).position + Vector2(10, -6)
		else:
			tp = alex.position + Vector2(30, -_alex_height() * 0.55)
		overlay.draw_string(ThemeDB.fallback_font, tp, "beep!", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 1, 0.6))
	# --- debug rectangles
	if debug_on:
		for h in logic.hotspots:
			if not logic.is_visible(h):
				continue
			var r := _rect_px(h["rect_pct"])
			var col := Color.from_hsv(fmod(float(String(h["id"]).hash() % 1000) / 1000.0, 1.0), 0.8, 1.0)
			overlay.draw_rect(r, Color(col, 0.10))
			overlay.draw_rect(r, col, false, 2.0)
			overlay.draw_string(ThemeDB.fallback_font, r.position + Vector2(3, 14), String(h["id"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)
			var wt = h.get("walk_to_pct")
			if wt != null:
				overlay.draw_circle(_pct(Vector2(wt["x"], wt["y"])), 4.0, col)
		overlay.draw_line(Vector2(0, SCENE_H * FLOOR_MIN), Vector2(W, SCENE_H * FLOOR_MIN), Color(0, 1, 0, 0.6), 2.0)
		overlay.draw_line(Vector2(0, SCENE_H * FLOOR_MAX), Vector2(W, SCENE_H * FLOOR_MAX), Color(0, 1, 0, 0.6), 2.0)
