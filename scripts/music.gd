extends Node
## Background music + stingers. Registered as the autoload "Music" in project.godot,
## so no scene needs to be edited. Loop files are -14 LUFS "cue level"; the looping bed
## plays about 9 dB below that so it sits under dialogue and stingers.
##   Music.play_loop("res://audio/bedroom_loop.ogg")   # swap the bed (e.g. a backyard loop)
##   Music.play_sting("res://audio/sting_item_get.ogg") # one-shot at cue level
##   Music.stop()  /  Music.set_bed_db(-12.0)
const BEDROOM_LOOP := "res://audio/bedroom_loop.ogg"
const BED_DB := -9.0
const STING_DB := 0.0
var bed: AudioStreamPlayer
var sting: AudioStreamPlayer
var autostart := true


func _ready() -> void:
	bed = AudioStreamPlayer.new()
	bed.volume_db = BED_DB
	add_child(bed)
	sting = AudioStreamPlayer.new()
	sting.volume_db = STING_DB
	add_child(sting)
	if autostart:
		play_loop(BEDROOM_LOOP)


func play_loop(path: String, db: float = BED_DB) -> void:
	var st = load(path)
	if st == null:
		return
	if st is AudioStreamOggVorbis:
		st.loop = true  # sample-exact gapless loop (file is cut on a bar boundary)
	bed.stream = st
	bed.volume_db = db
	bed.play()


func play_sting(path: String, db: float = STING_DB) -> void:
	var st = load(path)
	if st == null:
		return
	sting.stream = st
	sting.volume_db = db
	sting.play()


func set_bed_db(db: float) -> void:
	bed.volume_db = db


func stop() -> void:
	bed.stop()
