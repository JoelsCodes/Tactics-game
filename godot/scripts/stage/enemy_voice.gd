class_name EnemyVoice
extends Node3D
## Enemy voices (owner, Dec 2026, polish idea 6: "make voice lines for the enemies"). Enemies call out as they fight: a wordless sound for
## every voice (CombatAudio voice_<kind>_attack / _hurt / _ko, made by tools/audio/forge_sfx.py) and now and then a line of words in a speech
## bubble over the speaker. Which voice an enemy has comes from its name (`kind_of`): soldiers, thugs, casters and spirits talk; beasts and
## constructs only snarl or grind. The story's own characters (STORY_NAMES) keep their words for the story: they only make sounds.
##
##   start      one enemy speaks as the fight opens (after the map's title)
##   attack     it strikes (the sound often, a line sometimes)
##   hurt       a hard blow lands on it (a fair share of its HP)
##   low        it falls under LOW of its HP (once a battle)
##   ko         it falls
##   ally_down  another enemy reacts when one of its side falls
## Lines are kept rare (CHANCE, a COOLDOWN between bubbles, one bubble per unit) so the fight never fills with text. Presentation only.

const STORY_NAMES := ["Vesper", "Robin", "Red Wolf", "Captain Aldren", "Cassian Vale", "Eater"]
const KIND_WORDS := {
	"beast": ["Hound", "Wolf", "Boar", "Wyvern", "Crab", "Slime", "Spore", "Eater", "Rat"],
	"construct": ["Armor", "Construct", "Colossus", "Golem", "Animated", "Sentinel"],
	"spectral": ["Spectral", "Phantom", "Soul", "Wraith", "Corrupted"],
	"caster": ["Mage", "Priest", "Spellcaster", "Caster"],
	"thug": ["Cutthroat", "Brute", "Assassin", "Scavenger", "Goblin", "Thief", "Outlaw", "Smuggler"],
}
const CHANCE := {"start": 1.0, "attack": 0.28, "hurt": 0.22, "low": 1.0, "ko": 0.5, "ally_down": 0.35}
const SOUND_CHANCE := {"attack": 0.75, "hurt": 0.85, "ko": 1.0}
const COOLDOWN := 2.4  ## seconds between two bubbles
const HOLD := 1.9  ## seconds a bubble stays
const LOW := 0.3
const HURT_SHARE := 0.12  ## a blow of at least this share of the max HP draws a cry

const LINES := {
	"soldier": {
		"start": ["Form up! Hold the line!", "By order of the Watch, stand down!", "Shields up. Nobody gets past.", "Take them alive if you can.", "On my mark. Advance!"],
		"attack": ["Yield!", "Have at you!", "Stand still!", "Got you!", "Hold!", "For the Crown!"],
		"hurt": ["Ngh. Lucky strike.", "Still standing!", "That stung.", "I'm fine. Keep pressing!"],
		"low": ["I need help over here!", "Fall back, fall back!", "Anyone! I'm hit!"],
		"ko": ["Tell my captain...", "Not like this...", "Sorry, sir..."],
		"ally_down": ["Man down!", "Close the gap!", "They'll pay for that!"],
	},
	"thug": {
		"start": ["Well, look what walked in.", "Empty your pockets. Then we'll talk.", "Wrong alley, friends.", "Boys, we've got company."],
		"attack": ["Hah!", "Take that!", "Hold still!", "Pay up!", "Here's a lesson!"],
		"hurt": ["Oi! That's my good side!", "You'll regret that.", "Agh, that's blood!"],
		"low": ["This ain't worth the coin...", "Cover me, I'm bleeding!", "Somebody run!"],
		"ko": ["Should've... stayed in bed...", "Not... fair...", "Ugh..."],
		"ally_down": ["They got one of ours!", "Every man for himself!", "Get 'em!"],
	},
	"caster": {
		"start": ["Let's see what your steel does against this.", "Stay back. I won't warn you twice.", "The air's thick tonight. Good."],
		"attack": ["Burn!", "Feel this!", "Hold still. It hurts less.", "Down you go!", "Again!"],
		"hurt": ["My focus!", "How dare you!", "Ah! Too close!"],
		"low": ["I can't hold the weave!", "Guard me, you fools!"],
		"ko": ["The light... is going...", "I... miscalculated...", "No... the spell..."],
		"ally_down": ["Keep them off me!", "Useless steel."],
	},
	"spectral": {
		"start": ["...you walk where the dead keep watch...", "...stay... with us...", "...the cold remembers you..."],
		"attack": ["...join us...", "...fade...", "...so cold...", "...rest now..."],
		"hurt": ["...it hurts... still...", "...the light... burns..."],
		"low": ["...not again... not again..."],
		"ko": ["...free... at last...", "...thank... you...", "...the dark... lifts..."],
		"ally_down": ["...another one goes...", "...don't leave..."],
	},
}

var views: Dictionary = {}  ## BattleUnit -> UnitView3D (the stage's)
var rng := RandomNumberGenerator.new()
var chance_scale := 1.0  ## tests set it high to make every chance land, or 0 for none
const VOICE_DB := -4.0  ## the spoken lines sit a little under the blows
var voiced: Array = []  ## the voiced files played (tests read it; capped)
var said: Array = []  ## [unit name, moment, text] of every line shown (tests read it; capped)
var _next_ok := 0.0  ## time (s) the next bubble may show
var _bubbles := {}  ## BattleUnit -> Label3D
var _low_said := {}  ## BattleUnit -> true
var _clock := 0.0


func _ready() -> void:
	name = "EnemyVoice"
	rng.randomize()


func _process(delta: float) -> void:
	_clock += delta


## The voice an enemy has, from its name: "soldier" when nothing else fits a person.
static func kind_of(enemy_name: String) -> String:
	for k in KIND_WORDS:
		for w in KIND_WORDS[k]:
			if enemy_name.contains(w):
				return k
	return "soldier"


## Whether it speaks words (beasts, constructs and the story's characters do not).
static func has_words(enemy_name: String) -> bool:
	return not STORY_NAMES.has(enemy_name) and LINES.has(kind_of(enemy_name))


func _enemy(bu: BattleUnit) -> bool:
	return bu != null and bu.team != 0 and bu.data != null and (not bu.data is EnemyData or (bu.data as EnemyData).behavior == "")


## The fight opens: the toughest enemy who talks says its piece.
func on_start(enemies: Array) -> void:
	var best: BattleUnit = null
	for bu in enemies:
		if _enemy(bu) and not bu.is_down() and has_words(bu.data.display_name) and (best == null or bu.max_hp() > best.max_hp()):
			best = bu
	if best != null:
		say(best, "start")


## An enemy strikes (its swing begins).
func on_strike(bu: BattleUnit) -> void:
	if not _enemy(bu):
		return
	if not say(bu, "attack"):  # a spoken line takes the place of the grunt
		_sound(bu, "attack")


## A blow lands (HitFeedback.landed): cries from the enemy struck, and a reaction from its side when it falls.
func on_hit(h: ActionResult.Hit, all_units: Array) -> void:
	var bu := h.target
	if not _enemy(bu) or h.heal or h.missed:
		return
	if h.knocked_out or bu.is_down():
		if not say(bu, "ko", true):
			_sound(bu, "ko")
		var mates: Array = all_units.filter(func(o): return o != bu and _enemy(o) and not o.is_down() and has_words(o.data.display_name))
		if not mates.is_empty():
			var m: BattleUnit = mates[rng.randi() % mates.size()]
			get_tree().create_timer(0.9).timeout.connect(func():
				if is_instance_valid(m) and not m.is_down():
					say(m, "ally_down"))
		return
	if h.amount >= int(ceil(bu.max_hp() * HURT_SHARE)):
		var spoke := false
		if bu.hp <= int(bu.max_hp() * LOW) and not _low_said.has(bu):
			_low_said[bu] = true
			spoke = say(bu, "low", true)
		else:
			spoke = say(bu, "hurt")
		if not spoke:
			_sound(bu, "hurt")


func _sound(bu: BattleUnit, moment: String) -> void:
	if rng.randf() < float(SOUND_CHANCE.get(moment, 1.0)) * minf(chance_scale, 1.0) or chance_scale > 1.0:
		CombatAudio.play(self, "voice_%s_%s" % [kind_of(bu.data.display_name), moment])


## Shows one of `bu`'s lines for `moment` in a bubble over it, if the dice, the cooldown and its voice allow. `urgent` skips the cooldown.
func say(bu: BattleUnit, moment: String, urgent := false) -> bool:
	if bu == null or bu.data == null or not has_words(bu.data.display_name):
		return false
	if not urgent and _clock < _next_ok:
		return false
	if rng.randf() >= float(CHANCE.get(moment, 0.0)) * chance_scale:
		return false
	var pool: Array = LINES[kind_of(bu.data.display_name)].get(moment, [])
	if pool.is_empty():
		return false
	var at := rng.randi() % pool.size()
	var text: String = pool[at]
	_speak(kind_of(bu.data.display_name), moment, at)
	_next_ok = _clock + COOLDOWN
	said.append([bu.data.display_name, moment, text])
	if said.size() > 40:
		said.pop_front()
	_bubble(bu, text)
	return true


## Plays the voiced read of a line (Dec 2026: the game-voice kit, Kokoro; voice/make_enemy_barks.py renders every line of LINES to
## assets/audio/voice/enemy_barks/enemy_barks_<kind>_<moment>_<n>_<kind>.ogg). A line without a file is shown without a voice.
func _speak(kind: String, moment: String, n: int) -> void:
	var path := "res://assets/audio/voice/enemy_barks/enemy_barks_%s_%s_%d_%s.ogg" % [kind, moment, n, kind]
	if not ResourceLoader.exists(path):
		return
	voiced.append(path)
	if voiced.size() > 40:
		voiced.pop_front()
	var p := AudioStreamPlayer.new()
	p.stream = load(path)
	p.bus = CombatAudio.ensure_bus()
	p.volume_db = VOICE_DB
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


func _bubble(bu: BattleUnit, text: String) -> void:
	var v: UnitView3D = views.get(bu)
	if v == null or not v.is_inside_tree():
		return
	if _bubbles.has(bu) and is_instance_valid(_bubbles[bu]):
		_bubbles[bu].queue_free()
	var l := Label3D.new()
	l.text = "“%s”" % text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.001
	l.font = Typography.font(Typography.Role.BODY_STRONG)
	l.font_size = 30
	l.outline_size = 12
	l.modulate = Color(1.0, 0.93, 0.88)
	l.outline_modulate = Color(0.12, 0.02, 0.02, 0.92)
	l.render_priority = 30
	l.outline_render_priority = 29
	l.width = 560.0
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(l)
	l.global_position = v.global_position + Vector3(0, 2.6, 0)
	_bubbles[bu] = l
	l.modulate.a = 0.0
	l.outline_modulate.a = 0.0
	var t := l.create_tween()
	t.tween_property(l, "modulate:a", 1.0, 0.15)
	t.parallel().tween_property(l, "outline_modulate:a", 0.92, 0.15)
	t.parallel().tween_property(l, "position:y", l.position.y + 0.15, 0.15)
	t.tween_interval(HOLD)
	t.tween_property(l, "modulate:a", 0.0, 0.3)
	t.parallel().tween_property(l, "outline_modulate:a", 0.0, 0.3)
	t.tween_callback(l.queue_free)
