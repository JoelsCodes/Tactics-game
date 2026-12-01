class_name CombatAudio
extends RefCounted
## Combat sound hooks. Every event is looked up by name under `res://assets/audio/sfx/<event>.ogg` (or `.wav`) and quietly skipped
## when the file is not there: combat never depends on a sound. The files are designed by tools/audio/forge_sfx.py (drop a
## recording with an event's name into the folder and it plays with no code change). Which sounds a skill makes: SkillSound.
##   variants  `<event>__2`, `__3` ... beside a file are alternate takes: one is picked at random, never the same twice running,
##             with a slight change of pitch, so repeated swings, blows and steps never sound stamped out
##   mix       the sounds are already levelled against each other; they play on the "SFX" bus (a limiter keeps a pile-up clean),
##             and the big ones make the music step back for a moment (BattleMusic.duck)
## `missing` lists the events asked for that have no file.

const DIR := "res://assets/audio/sfx/"
const BUS := "SFX"
const POOL := 16  ## simultaneous voices; the one started longest ago is reused
const SAME_GAP_MS := 40  ## the same event asked for again this soon is one sound (an area skill hitting five units at once)
const MAX_VARIANTS := 8
const JITTER := 0.025  ## +/- pitch on events that have variants
## Events that make the music step back: [dB, seconds].
const DUCKS := {"impact_crit": [-4.0, 0.5], "ko": [-4.0, 0.8], "battle_start": [-5.0, 1.4], "surge": [-6.0, 1.2],
	"level_up": [-5.0, 1.2], "sword_get": [-6.0, 1.6], "summon": [-5.0, 1.4], "clash_start": [-5.0, 1.0], "revive": [-5.0, 1.4],
	"heal_big": [-3.0, 1.0], "warning": [-3.0, 0.8], "charge_release": [-5.0, 0.9]}

static var _streams := {}  ## event -> Array of AudioStream (empty when there is no file)
static var _last_take := {}  ## event -> index of the take played last
static var _last_start := {}  ## event -> ms it last started
static var missing := {}  ## event -> true, every event asked for that has no file
static var played := []  ## the events actually started, newest last (tests read this; capped)
static var volume_db := -3.0
static var level := 1.0  ## the pause menu's sound slider, 0..1
static var muted := false  ## no sound effects at all (saved by BattleMusic.save_settings)


static func set_level(v: float) -> void:
	level = clampf(v, 0.0, 1.0)
	BattleMusic.save_settings()


## Starts `event` on a pooled player under `host`. Returns whether the event is sounding.
static func play(host: Node, event: String, pitch := 1.0, gain_db := 0.0) -> bool:
	if event == "" or host == null or not host.is_inside_tree() or muted or level <= 0.0:
		return false
	var takes := takes_of(event)
	if takes.is_empty():
		missing[event] = true
		return false
	var now := Time.get_ticks_msec()
	if now - int(_last_start.get(event, -1000000)) < SAME_GAP_MS:
		return true
	_last_start[event] = now
	var pick := 0
	if takes.size() > 1:
		pick = randi() % (takes.size() - 1)
		if pick >= int(_last_take.get(event, -1)) and _last_take.has(event):
			pick += 1
		_last_take[event] = pick
		pitch *= randf_range(1.0 - JITTER, 1.0 + JITTER)
	var voice := _voice(host)
	voice.stream = takes[pick]
	voice.pitch_scale = pitch
	voice.volume_db = volume_db + gain_db + linear_to_db(level)
	voice.set_meta("started", now)
	voice.play()
	played.append(event)
	if played.size() > 64:
		played.pop_front()
	var duck: Array = DUCKS.get(event, [])
	if duck.is_empty() and event.begins_with("hit_") and event.ends_with("_big"):
		duck = [-5.0, 0.9]
	if not duck.is_empty():
		BattleMusic.duck(float(duck[0]), float(duck[1]))
	return true


## Plays `event` after `delay` seconds, if the host is still there.
static func play_later(host: Node, event: String, delay: float, pitch := 1.0, gain_db := 0.0) -> void:
	if event == "" or host == null or not host.is_inside_tree() or muted or level <= 0.0:
		return
	if delay <= 0.0:
		play(host, event, pitch, gain_db)
		return
	var id := host.get_instance_id()
	host.get_tree().create_timer(delay).timeout.connect(func():
		var h: Object = instance_from_id(id)
		if h != null:
			play(h as Node, event, pitch, gain_db))


static func _voice(host: Node) -> AudioStreamPlayer:
	var pool: Node = host.get_node_or_null("CombatAudioPool")
	if pool == null:
		pool = Node.new()
		pool.name = "CombatAudioPool"
		pool.process_mode = Node.PROCESS_MODE_ALWAYS
		host.add_child(pool)
		var bus := ensure_bus()
		for i in POOL:
			var p := AudioStreamPlayer.new()
			p.bus = bus
			pool.add_child(p)
	var oldest: AudioStreamPlayer = null
	for p in pool.get_children():
		if not p.playing:
			return p
		if oldest == null or int(p.get_meta("started", 0)) < int(oldest.get_meta("started", 0)):
			oldest = p
	return oldest


## The sound-effects bus, made once: a limiter on it keeps many sounds at once from clipping.
static func ensure_bus() -> StringName:
	if AudioServer.get_bus_index(BUS) < 0:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, BUS)
		AudioServer.set_bus_send(i, "Master")
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -0.8
		AudioServer.add_bus_effect(i, limiter)
	return StringName(BUS)


## Every take of an event (the file and its __2, __3 ...). Looked up once.
static func takes_of(event: String) -> Array:
	if _streams.has(event):
		return _streams[event]
	var found := []
	for n in range(1, MAX_VARIANTS + 1):
		var s: AudioStream = null
		var base := event if n == 1 else "%s__%d" % [event, n]
		for ext in ["ogg", "wav"]:
			var path := "%s%s.%s" % [DIR, base, ext]
			if ResourceLoader.exists(path):
				s = load(path)
				break
		if s == null:
			break
		found.append(s)
	_streams[event] = found
	return found


## The first take of an event, or null when there is no file.
static func stream(event: String) -> AudioStream:
	var takes := takes_of(event)
	return takes[0] if not takes.is_empty() else null
