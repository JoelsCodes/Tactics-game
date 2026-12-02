extends Node
## Headless checks for the enemy voices (Dec 2026, EnemyVoice): the voice by name, who speaks words, every voice sound exists, and in a real
## battle a strike, a hard blow, a fall and a low-HP moment give the right sound and line, with the cooldown and one low line a battle.
## godot --headless --path godot res://tests/voice_check.tscn
var fails := 0
var count := 0


func ok(cond: bool, what: String) -> void:
	count += 1
	if not cond:
		fails += 1
		printerr("FAIL ", what)


func eq(a, b, what: String) -> void:
	ok(a == b, "%s: got %s, want %s" % [what, a, b])


func _ready() -> void:
	SaveSystem.dir = "user://test_saves_voice"
	rules()
	await stage()
	print("voice checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)


func rules() -> void:
	eq(EnemyVoice.kind_of("Rot-Hound"), "beast", "a hound snarls")
	eq(EnemyVoice.kind_of("Living Armor"), "construct", "an armor grinds")
	eq(EnemyVoice.kind_of("Phantom Archer"), "spectral", "a phantom is a spirit")
	eq(EnemyVoice.kind_of("Royal Battle Mage"), "caster", "a battle mage casts")
	eq(EnemyVoice.kind_of("Hooded Cutthroat"), "thug", "a cutthroat is a thug")
	eq(EnemyVoice.kind_of("Ashen Squire"), "soldier", "anyone else is a soldier")
	ok(EnemyVoice.has_words("Town Watchman") and not EnemyVoice.has_words("Rot-Hound") and not EnemyVoice.has_words("Rust Construct"), "people talk, beasts and constructs do not")
	ok(not EnemyVoice.has_words("Vesper") and not EnemyVoice.has_words("Captain Aldren"), "the story's characters keep their words for the story")
	for k in ["soldier", "thug", "caster", "beast", "construct", "spectral"]:
		for m in ["attack", "hurt", "ko"]:
			ok(CombatAudio.stream("voice_%s_%s" % [k, m]) != null, "voice_%s_%s has a sound" % [k, m])
	for k in EnemyVoice.LINES:
		for m in ["start", "attack", "hurt", "low", "ko", "ally_down"]:
			ok(not EnemyVoice.LINES[k].get(m, []).is_empty(), "%s has %s lines" % [k, m])
			for i in EnemyVoice.LINES[k].get(m, []).size():
				ok(ResourceLoader.exists("res://assets/audio/voice/enemy_barks/enemy_barks_%s_%s_%d_%s.ogg" % [k, m, i, k]), "%s %s line %d is voiced" % [k, m, i])


func stage() -> void:
	BattleStage.pending_game = TestBattles.game()
	var s: BattleStage = load("res://scenes/battle.tscn").instantiate()
	s.enemy_delay = 0.0
	add_child(s)
	await get_tree().create_timer(0.4).timeout
	var v := s.voice
	ok(v != null and s.feedback.landed.get_connections().size() > 0, "the voices listen to the blows")
	var foe: BattleUnit = null
	for e in s.battle.enemies:
		if not e.is_down() and EnemyVoice.has_words(e.data.display_name):
			foe = e
	ok(foe != null, "the test battle has an enemy that talks")
	if foe == null:
		s.queue_free()
		return
	v.chance_scale = 100.0  # every chance lands (2.0 left a strike's chance under 1 and flaked)
	v.said.clear()
	v._next_ok = 0.0  # an enemy may already have spoken while the battle opened: start this check off the cooldown
	v._clock = 1.0
	CombatAudio.played.clear()
	v.on_strike(foe)
	ok(not v.said.is_empty() and v.said[-1][1] == "attack", "a strike gives a battle cry (%s)" % [v.said])
	ok(not v.voiced.is_empty() and v.voiced[-1].contains("_attack_") and ResourceLoader.exists(v.voiced[-1]), "and it is spoken aloud (%s)" % [v.voiced])
	ok(not CombatAudio.played.has("voice_%s_attack" % EnemyVoice.kind_of(foe.data.display_name)), "the spoken line takes the grunt's place")
	ok(v.get_children().any(func(n): return n is Label3D), "the line shows in a bubble")
	v.on_strike(foe)
	eq(v.said.size(), 1, "a second line waits for the cooldown")
	var h := ActionResult.Hit.new()
	h.target = foe
	h.amount = foe.max_hp() / 2
	foe.hp = int(foe.max_hp() * 0.2)
	v.on_hit(h, s.battle.all_units())
	eq(v.said[-1][1], "low", "falling under 30% says so, cooldown or not")
	v.on_hit(h, s.battle.all_units())
	ok(v.said.filter(func(x): return x[1] == "low").size() == 1, "only once a battle")
	h.knocked_out = true
	foe.hp = 0
	v.on_hit(h, s.battle.all_units())
	eq(v.said[-1][1], "ko", "a fall gives its last words")
	ok(v.voiced[-1].contains("_ko_"), "and its last words are spoken")
	v.chance_scale = 0.0
	v.said.clear()
	var other: BattleUnit = null
	for e in s.battle.enemies:
		if e != foe and not e.is_down():
			other = e
	if other != null:
		v.on_strike(other)
		ok(v.said.is_empty(), "lines stay rare: with no luck, nothing is said")
	s.queue_free()
	await get_tree().process_frame
