class_name BattleMusic
extends Node
## The battle's music: one track at a time from `res://assets/audio/music/<name>.ogg`, faded in and out. A missing file is silence
## (like CombatAudio). The tracks that exist are synthesized placeholders (tools/audio/make_audio.py): drop a real recording with
## the same name in the folder and it plays instead.
##
##   winners_losers   "Winners Losers", the battle theme (Nov 29 2026): a 10 s opening, then its 60 s loop for the rest of the fight
##   victory_fanfare  once, at a win; then results_loop under the results screen
##   defeat_sting     once, at a loss
##
## `muted` (the M key in battle) and the volume are saved with the other settings (user://settings.cfg, section "audio").

const DIR := "res://assets/audio/music/"
const SETTINGS_PATH := "user://settings.cfg"
## Where a looping track goes back to, in seconds (the opening before it plays only once).
const LOOP_OFFSETS := {"winners_losers": 70.0}
## Per-track level, in dB, so every track sits at the same loudness.
const TRACK_DB := {"winners_losers": -2.5}

static var muted := false
static var volume_db := -12.0
static var level := 1.0  ## the pause menu's music slider, 0..1
static var _now: BattleMusic  ## the player in the tree now
static var _loaded := false
static var _active: WeakRef  ## the music of the battle on screen (for duck)

var current := ""  ## the track asked for last ("" when stopped)
var _player: AudioStreamPlayer
var _fade: Tween
var _next := ""  ## the loop that follows a one-shot
var _duck_db := 0.0  ## how far the music is stepping back for a big sound right now
var _duck: Tween


func _ready() -> void:
	load_settings()
	_active = weakref(self)
	_player = AudioStreamPlayer.new()
	_player.volume_db = -60.0
	add_child(_player)
	_player.finished.connect(_on_finished)
	process_mode = Node.PROCESS_MODE_ALWAYS


static func load_settings() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) == OK:
		muted = bool(cf.get_value("audio", "music_muted", false))
		level = clampf(float(cf.get_value("audio", "music_level", 1.0)), 0.0, 1.0)
		CombatAudio.level = clampf(float(cf.get_value("audio", "sfx_level", 1.0)), 0.0, 1.0)
		CombatAudio.muted = bool(cf.get_value("audio", "sfx_muted", false))


static func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.load(SETTINGS_PATH)
	cf.set_value("audio", "music_muted", muted)
	cf.set_value("audio", "music_level", level)
	cf.set_value("audio", "sfx_level", CombatAudio.level)
	cf.set_value("audio", "sfx_muted", CombatAudio.muted)
	cf.save(SETTINGS_PATH)


static func stream(track: String) -> AudioStream:
	var path := DIR + track + ".ogg"
	return load(path) if ResourceLoader.exists(path) else null


## Starts `track` (looping or once), fading out whatever plays. `then` is a loop to start when a one-shot ends.
## Returns whether there was a file to play.
func play(track: String, loop := true, then := "", fade_in := 0.5) -> bool:
	current = track
	_next = then
	var s := stream(track)
	if _fade:
		_fade.kill()
	if _duck:
		_duck.kill()
	_duck_db = 0.0
	if s == null:
		_player.stop()
		return false
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = loop
		(s as AudioStreamOggVorbis).loop_offset = float(LOOP_OFFSETS.get(track, 0.0))
	_player.stream = s
	_player.volume_db = -60.0 if fade_in > 0.0 else _level()
	_player.play()
	if fade_in > 0.0:
		_fade = create_tween()
		_fade.tween_property(_player, "volume_db", _level(), fade_in)
	return true


func stop(fade_out := 0.6) -> void:
	current = ""
	_next = ""
	if _fade:
		_fade.kill()
	if not _player.playing:
		return
	if fade_out <= 0.0:
		_player.stop()
		return
	_fade = create_tween()
	_fade.tween_property(_player, "volume_db", -60.0, fade_out)
	_fade.tween_callback(_player.stop)


## The music slider: saved, and heard at once by the track that is playing.
static func set_level(v: float) -> void:
	level = clampf(v, 0.0, 1.0)
	save_settings()
	if _now != null and is_instance_valid(_now) and _now._player != null:
		_now._player.volume_db = _now._level()


func _enter_tree() -> void:
	_now = self


func set_muted(on: bool) -> void:
	muted = on
	save_settings()
	if _fade:
		_fade.kill()
	_player.volume_db = _level()


func _level() -> float:
	return -80.0 if muted or level <= 0.0 else volume_db + float(TRACK_DB.get(current, 0.0)) + linear_to_db(level)


## Dips the music by `db` (negative) for `hold` seconds so a big sound comes through, then eases it back.
static func duck(db: float, hold: float) -> void:
	var m: BattleMusic = _active.get_ref() as BattleMusic if _active != null else null
	if m != null and m.is_inside_tree():
		m._dip(db, hold)


func _dip(db: float, hold: float) -> void:
	if muted or _player == null or not _player.playing or (_fade != null and _fade.is_running()):
		return
	if _duck != null:
		_duck.kill()
	_duck = create_tween()
	_duck.tween_method(_set_duck, _duck_db, minf(db, _duck_db), 0.06)
	_duck.tween_interval(hold)
	_duck.tween_method(_set_duck, minf(db, _duck_db), 0.0, 0.5)


func _set_duck(db: float) -> void:
	_duck_db = db
	if not muted and (_fade == null or not _fade.is_running()):
		_player.volume_db = _level() + db


func _on_finished() -> void:
	if _next != "":
		var n := _next
		play(n, true, "", 0.8)
