extends RefCounted
## Pure game logic for Scene 1. No nodes, no rendering.
## Every action returns an Array of event Dictionaries for the UI to play:
##   {type:"line", speaker, text, id}   {type:"stage", text}
##   {type:"objective", text}           {type:"goto", scene}

const DATA_PATH := "res://data/bedroom.json"

var data: Dictionary = {}
var lines: Dictionary = {}
var hotspots: Array = []
var hotspots_by_id: Dictionary = {}
var items_by_id: Dictionary = {}

var flags: Dictionary = {}
var inventory: Array = []
var item_states: Dictionary = {}
var examined: Dictionary = {}
var hint_rungs: Dictionary = {}
var fb_counters: Dictionary = {}
var won: bool = false
var win_route: String = ""

var _cond_cache: Dictionary = {}


func load_data(path: String = DATA_PATH) -> bool:
	var txt := FileAccess.get_file_as_string(path)
	if txt == "":
		push_error("Could not read " + path)
		return false
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Bad JSON in " + path)
		return false
	data = parsed
	lines = data.get("lines", {})
	hotspots = data.get("hotspots", [])
	hotspots_by_id.clear()
	for h in hotspots:
		hotspots_by_id[h["id"]] = h
	items_by_id.clear()
	for it in data.get("items", []):
		items_by_id[it["id"]] = it
	new_game()
	return true


func new_game() -> void:
	flags.clear()
	var fdefs: Dictionary = data.get("flags", {})
	for k in fdefs:
		var f: Dictionary = fdefs[k]
		match String(f.get("type", "bool")):
			"set":
				continue
			"int":
				flags[k] = int(f.get("default", 0))
			_:
				flags[k] = bool(f.get("default", false))
	inventory = []
	item_states = {}
	for it in data.get("items", []):
		if it.has("default_state"):
			item_states[it["id"]] = String(it["default_state"])
	examined = {}
	hint_rungs = {}
	fb_counters = {}
	won = false
	win_route = ""


# ---------------------------------------------------------------- conditions

func eval_cond(cond) -> bool:
	if cond == null:
		return true
	var s := String(cond).strip_edges()
	if s == "" or s == "true":
		return true
	var toks: Array
	if _cond_cache.has(s):
		toks = _cond_cache[s]
	else:
		toks = _tokenize(s)
		_cond_cache[s] = toks
	var st := {"t": toks, "i": 0}
	return _truthy(_p_or(st))


func _tokenize(s: String) -> Array:
	var out: Array = []
	var i := 0
	while i < s.length():
		var c := s[i]
		if c == " " or c == "\t":
			i += 1
			continue
		var two := s.substr(i, 2)
		if two in ["&&", "||", "==", "!=", ">=", "<="]:
			out.append(two)
			i += 2
			continue
		if c in ["(", ")", "!", ">", "<"]:
			out.append(c)
			i += 1
			continue
		var j := i
		while j < s.length() and not (s[j] in [" ", "\t", "(", ")", "!", "&", "|", "=", ">", "<"]):
			j += 1
		if j == i:
			push_error("Bad condition char '%s' in: %s" % [c, s])
			i += 1
			continue
		out.append(s.substr(i, j - i))
		i = j
	return out


func _peek(st: Dictionary):
	var t: Array = st["t"]
	return t[st["i"]] if st["i"] < t.size() else null


func _next(st: Dictionary):
	var v = _peek(st)
	st["i"] += 1
	return v


func _p_or(st: Dictionary):
	var v = _p_and(st)
	while _peek(st) == "||":
		_next(st)
		var r = _p_and(st)
		v = _truthy(v) or _truthy(r)
	return v


func _p_and(st: Dictionary):
	var v = _p_unary(st)
	while _peek(st) == "&&":
		_next(st)
		var r = _p_unary(st)
		v = _truthy(v) and _truthy(r)
	return v


func _p_unary(st: Dictionary):
	if _peek(st) == "!":
		_next(st)
		return not _truthy(_p_unary(st))
	return _p_cmp(st)


func _p_cmp(st: Dictionary):
	var a
	if _peek(st) == "(":
		_next(st)
		a = _p_or(st)
		_next(st)  # ')'
	else:
		a = _atom(_next(st))
	var op = _peek(st)
	if op in ["==", "!=", ">", ">=", "<", "<="]:
		_next(st)
		var b = _atom(_next(st))
		return _compare(a, op, b)
	return a


func _atom(tok):
	if tok == null:
		return false
	var t := String(tok)
	if t == "true":
		return true
	if t == "false":
		return false
	if t.is_valid_float():
		return float(t)
	if t.begins_with("flag."):
		return flags.get(t.substr(5), false)
	if t.begins_with("has."):
		return inventory.has(t.substr(4))
	if t.begins_with("item."):
		return item_states.get(t.substr(5), "")
	if t.begins_with("examined."):
		return examined.has(t.substr(9))
	return t  # bare word, e.g. a state name like "loaded"


func _compare(a, op: String, b) -> bool:
	var na := typeof(a) in [TYPE_INT, TYPE_FLOAT, TYPE_BOOL]
	var nb := typeof(b) in [TYPE_INT, TYPE_FLOAT, TYPE_BOOL]
	if na and nb:
		var x := float(a)
		var y := float(b)
		match op:
			"==": return x == y
			"!=": return x != y
			">": return x > y
			">=": return x >= y
			"<": return x < y
			"<=": return x <= y
	var sa := str(a)
	var sb := str(b)
	if op == "==":
		return sa == sb
	if op == "!=":
		return sa != sb
	return false


func _truthy(v) -> bool:
	match typeof(v):
		TYPE_NIL: return false
		TYPE_BOOL: return v
		TYPE_INT, TYPE_FLOAT: return v != 0
		TYPE_STRING: return v != ""
	return true


# ---------------------------------------------------------------- queries

func is_visible(h: Dictionary) -> bool:
	return eval_cond(h.get("visible_if", "true"))


func hotspot_at(px: float, py: float):
	## px, py in percent of the 16:9 scene. Returns the hotspot Dictionary or null.
	var best = null
	var best_pri := -999999.0
	var best_area := INF
	for h in hotspots:
		var r: Dictionary = h["rect_pct"]
		if px < r["x"] or py < r["y"] or px > r["x"] + r["w"] or py > r["y"] + r["h"]:
			continue
		if not is_visible(h):
			continue
		var pri := float(h.get("priority", 0))
		var area := float(r["w"]) * float(r["h"])
		if pri > best_pri or (pri == best_pri and area < best_area):
			best = h
			best_pri = pri
			best_area = area
	return best


func exit_ready() -> bool:
	return eval_cond(data["meta"]["exit_condition"])


func item_name(id: String) -> String:
	return String(items_by_id.get(id, {}).get("name", id))


func item_has_use(id: String) -> bool:
	return items_by_id.get(id, {}).has("use")


func smart_verb(h: Dictionary) -> String:
	var id := String(h["id"])
	if id == "rug":
		return "walk"
	if bool(h.get("takeable", false)):
		return "use"
	if id == "magazine_under":
		return "use"
	if id == "door" or id == "door_gap":
		if flags.get("key_on_magazine", false) or flags.get("door_unlocked", false) \
				or (inventory.has("key") and not flags.get("door_unlocked", false)):
			return "use"
	if id == "window" and flags.get("window_open", false):
		return "use"
	if id == "closet_clothes" and flags.get("clothes_moved", false) and not flags.get("hanger_taken", false):
		return "use"
	if not examined.has(id):
		return "look"
	return "use"


# ---------------------------------------------------------------- actions

func act(verb: String, hotspot_id: String) -> Array:
	var out: Array = []
	if won:
		return out
	var h = hotspots_by_id.get(hotspot_id)
	if h == null or not is_visible(h):
		return out
	var matched := _run_list(h.get(verb, []), out)
	if verb == "look":
		examined[hotspot_id] = true
	if not matched:
		_fallback(verb, out)
	return out


func use_item_on(item_id: String, hotspot_id: String) -> Array:
	var out: Array = []
	if won or not inventory.has(item_id):
		return out
	var h = hotspots_by_id.get(hotspot_id)
	if h == null or not is_visible(h):
		return out
	var ui: Dictionary = h.get("use_item", {})
	if ui.has(item_id) and _run_list(ui[item_id], out):
		return out
	# combine rows that target this hotspot directly
	if _run_combine(item_id, hotspot_id, out):
		return out
	# world items (walkman_world -> walkman) use the item combine table
	if String(h.get("kind", "")) == "item_world":
		var wid := String(hotspot_id).trim_suffix("_world")
		if wid != item_id and _run_combine(item_id, wid, out):
			return out
	_fallback("use_item", out)
	return out


func combine(a: String, b: String) -> Array:
	var out: Array = []
	if won or a == b or not inventory.has(a) or not inventory.has(b):
		return out
	if not _run_combine(a, b, out):
		_fallback("use_item", out)
	return out


func item_look(id: String) -> Array:
	var out: Array = []
	if not inventory.has(id):
		return out
	if not _run_list(items_by_id.get(id, {}).get("look", []), out):
		_fallback("look", out)
	return out


func item_use(id: String) -> Array:
	var out: Array = []
	if won or not inventory.has(id):
		return out
	if not _run_list(items_by_id.get(id, {}).get("use", []), out):
		_fallback("use", out)
	return out


func _run_combine(a: String, b: String, out: Array) -> bool:
	for row in data.get("combines", []):
		var ra := String(row["a"])
		var rb := String(row["b"])
		if (ra == a and rb == b) or (ra == b and rb == a):
			if eval_cond(row.get("if", "true")):
				_apply(row, out)
				return true
	return false


func _run_list(entries: Array, out: Array) -> bool:
	for e in entries:
		if eval_cond(e.get("if", "true")):
			_apply(e, out)
			return true
	return false


func _apply(e: Dictionary, out: Array) -> void:
	var sf: Dictionary = e.get("set_flags", {})
	for k in sf:
		_set_flag(k, sf[k])
	for k in e.get("inc_flags", []):
		flags[k] = int(flags.get(k, 0)) + 1
	for it in e.get("add_items", []):
		if not inventory.has(it):
			inventory.append(it)
	for it in e.get("remove_items", []):
		inventory.erase(it)
	var sis: Dictionary = e.get("set_item_state", {})
	for k in sis:
		item_states[k] = String(sis[k])
	if e.get("line") != null:
		out.append_array(line_events(String(e["line"])))
	if bool(e.get("loud", false)):
		_on_loud(out)
	if e.get("cutscene") != null:
		out.append_array(cutscene_events(String(e["cutscene"])))


func _set_flag(k: String, v) -> void:
	if typeof(v) == TYPE_FLOAT:
		v = int(v)
	flags[k] = v


func line_events(id: String) -> Array:
	var out: Array = []
	if not lines.has(id):
		push_error("Missing line id: " + id)
		return out
	var l: Dictionary = lines[id]
	if l.has("beats"):
		for b in l["beats"]:
			out.append({"type": "line", "speaker": String(b.get("speaker", "")), "text": String(b.get("text", "")), "id": id})
	else:
		out.append({"type": "line", "speaker": String(l.get("speaker", "")), "text": String(l.get("text", "")), "id": id})
	return out


func _fallback(kind: String, out: Array) -> void:
	var pool: Array = data.get("fallbacks", {}).get(kind, [])
	if pool.is_empty():
		return
	var n := int(fb_counters.get(kind, 0))
	fb_counters[kind] = n + 1
	out.append_array(line_events(String(pool[n % pool.size()])))


# ---------------------------------------------------------------- sibling

func _on_loud(out: Array) -> void:
	var ws: Dictionary = data["warning_system"]
	if eval_cond(ws.get("alert_if", "true")):
		flags["warning_count"] = int(flags.get("warning_count", 0)) + 1
		var wc := int(flags["warning_count"])
		var w: Dictionary = ws["warnings"].get(str(mini(wc, 3)), {})
		if w.has("line"):
			out.append_array(line_events(String(w["line"])))
		if w.has("cutscene"):
			out.append_array(_sibling_reset())
	else:
		var a: Dictionary = ws.get("after_silenced", {})
		var fl := String(a.get("first_loud_flag", "warn_safe_played"))
		if not flags.get(fl, false):
			flags[fl] = true
			out.append_array(line_events(String(a.get("first_loud_line", "warn_safe"))))


func _sibling_reset() -> Array:
	# Evaluate the cutscene against the pre-reset state, then apply the reset.
	var ev := cutscene_events("warn_3_reset")
	var rr: Dictionary = data["warning_system"]["reset_rules"]
	var rules := []
	if flags.get("magazine_under_door", false):
		rules.append(rr["if_magazine_under_door"])
	if flags.get("window_open", false):
		rules.append(rr["if_window_open"])
	for r in rules:
		var sf: Dictionary = r.get("set_flags", {})
		for k in sf:
			_set_flag(k, sf[k])
		for it in r.get("add_items", []):
			if not inventory.has(it):
				inventory.append(it)
	var after: Dictionary = rr.get("after", {})
	var asf: Dictionary = after.get("set_flags", {})
	for k in asf:
		_set_flag(k, asf[k])
	for k in after.get("inc_flags", []):
		flags[k] = int(flags.get(k, 0)) + 1
	return ev


# ---------------------------------------------------------------- cutscenes

func cutscene_events(id: String) -> Array:
	var out: Array = []
	var cs: Dictionary = data.get("cutscenes", {}).get(id, {})
	for b in cs.get("beats", []):
		if b.has("if") and not eval_cond(b["if"]):
			continue
		if b.has("stage"):
			out.append({"type": "stage", "text": String(b["stage"])})
		if b.has("line"):
			out.append_array(line_events(String(b["line"])))
		if b.has("ui"):
			out.append({"type": "objective", "text": String(b["ui"])})
		if b.has("goto"):
			won = true
			win_route = "window" if id == "exit_window" else "door"
			out.append({"type": "goto", "scene": String(b["goto"])})
	var sfe: Dictionary = cs.get("set_flags_end", {})
	for k in sfe:
		_set_flag(k, sfe[k])
	return out


# ---------------------------------------------------------------- hints

func _puzzle_solved(pid: String) -> bool:
	match pid:
		"fish_the_key": return flags.get("key_taken", false) or flags.get("door_unlocked", false)
		"power_walkman": return flags.get("walkman_powered", false)
		"silence_tamagotchi": return flags.get("tamagotchi_silenced", false)
		"window_exit": return flags.get("window_open", false) or flags.get("door_unlocked", false)
	return false


func next_hint() -> Array:
	var h: Dictionary = data["hints"]
	if exit_ready():
		return line_events(String(h.get("ready_line", "hint_ready")))
	# Walkman first, then the door, then the optional ones.
	var order := ["power_walkman", "fish_the_key", "silence_tamagotchi", "window_exit"]
	var by_id := {}
	for p in h["puzzles"]:
		by_id[p["id"]] = p
	for pid in order:
		if not by_id.has(pid) or _puzzle_solved(pid):
			continue
		if pid == "window_exit" and flags.get("key_taken", false):
			continue
		var p: Dictionary = by_id[pid]
		var unlocked := false
		for t in p["tells"]:
			if examined.has(t):
				unlocked = true
				break
		if not unlocked:
			continue
		var rungs: Array = p["rungs"]
		var n := int(hint_rungs.get(pid, 0))
		hint_rungs[pid] = n + 1
		return line_events(String(rungs[mini(n, rungs.size() - 1)]))
	return line_events(String(h.get("none_line", "hint_none")))


# ---------------------------------------------------------------- save

func to_dict() -> Dictionary:
	return {
		"version": 1,
		"flags": flags.duplicate(true),
		"inventory": inventory.duplicate(),
		"item_states": item_states.duplicate(),
		"examined": examined.keys(),
		"hint_rungs": hint_rungs.duplicate(),
		"won": won,
		"win_route": win_route,
	}


func from_dict(d: Dictionary) -> void:
	new_game()
	var f: Dictionary = d.get("flags", {})
	var fdefs: Dictionary = data.get("flags", {})
	for k in f:
		var t := String(fdefs.get(k, {}).get("type", "bool"))
		flags[k] = int(f[k]) if t == "int" else f[k]
	inventory = []
	for it in d.get("inventory", []):
		inventory.append(String(it))
	var s: Dictionary = d.get("item_states", {})
	for k in s:
		item_states[k] = String(s[k])
	examined = {}
	for e in d.get("examined", []):
		examined[String(e)] = true
	var hr: Dictionary = d.get("hint_rungs", {})
	for k in hr:
		hint_rungs[k] = int(hr[k])
	won = bool(d.get("won", false))
	win_route = String(d.get("win_route", ""))
