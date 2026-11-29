extends Node
## Headless checks for the sound design (Nov 29 2026): every skill has its own voice and its impact, statuses, items, steps
## and the interface all have files, SkillSound picks the right ones, CombatAudio rotates takes on a limited SFX bus, and the
## battle theme "Winners Losers" loops back past its opening.
## godot --headless --path godot res://tests/sound_check.tscn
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
	skill_voices()
	families()
	notes()
	await playing()
	await in_battle()
	music()
	print("sound checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)


func has(e: String) -> bool:
	return CombatAudio.stream(e) != null


func skill_voices() -> void:
	var voices := {}
	var all := SkillLibrary.all()
	ok(all.size() > 150, "the skill database loads (%d)" % all.size())
	for s in all:
		var a := BattleAction.new()
		a.skill = s
		var v := SkillSound.voice(a)
		ok(v != "" and has(v), "%s has its own voice (%s)" % [s.display_name, v])
		ok(not voices.has(v), "%s shares no voice with %s" % [s.display_name, voices.get(v, "")])
		voices[v] = s.display_name
		var hit := SkillSound.hit(a)
		if s.is_physical():
			eq(hit, "", "%s lands with its weapon's impact" % s.display_name)
		else:
			ok(has(hit), "%s has an impact (%s)" % [s.display_name, hit])
		var fly := SkillSound.flight(a)
		ok(fly == "" or has(fly), "%s: its flight sound exists (%s)" % [s.display_name, fly])


func families() -> void:
	for st in SkillSound.STATUSES:
		ok(has("st_" + st), "status %s has a sound" % st)
	for e in ["st_guard", "st_cleanse", "st_resist", "st_delay", "st_rush", "st_buff_up", "st_buff_down", "st_sp_drain", "st_sp_give",
			"st_drain_life", "st_pull", "st_push", "st_swap", "st_recoil", "st_wake", "tick_poison", "tick_burn", "tick_regen", "heal",
			"heal_big", "revive", "clash_start", "clash_dodge", "clash_counter", "charge_start", "charge_release", "warning",
			"fire_ignite", "fire_burn_step", "clock_tick", "turn_face", "ui_hover", "ui_click", "ui_back", "ui_confirm", "ui_error",
			"menu_tick", "menu_confirm", "turn_player", "turn_enemy", "battle_start", "callout", "momentum_tick", "surge_ready",
			"surge", "summon", "sword_get", "treasure", "xp_tick", "level_up", "grade_stamp", "feat_pop", "reward", "vault"]:
		ok(has(e), "%s has a sound" % e)
	for e in SkillSound.ITEM_VOICE.values():
		ok(has(e), "item sound %s" % e)
	for code in SkillSound.GROUND:
		var e: String = "step_" + SkillSound.GROUND[code]
		ok(CombatAudio.takes_of(e).size() >= 4, "%s has four takes" % e)
	for e in ["step", "swing_sword", "swing_dagger", "swing_heavy", "impact_blade", "impact_sharp"]:
		ok(CombatAudio.takes_of(e).size() >= 3, "%s has takes to rotate (%d)" % [e, CombatAudio.takes_of(e).size()])
	var g := TacticalGrid.from_rows(["g0 s0 w0 n0 b0 a0"])
	eq(SkillSound.step(g, Vector2i(0, 0)), "step_grass", "grass")
	eq(SkillSound.step(g, Vector2i(1, 0)), "step", "stone")
	eq(SkillSound.step(g, Vector2i(2, 0)), "step_water", "water")
	eq(SkillSound.step(g, Vector2i(4, 0)), "step_wood", "a bridge")


func notes() -> void:
	for st in SkillSound.STATUSES:
		eq(SkillSound.event_for_note(SkillFx.status_label(st)), "st_" + st, "the note for %s" % st)
	for pair in [["Resisted", "st_resist"], ["Cleansed", "st_cleanse"], ["Guarding", "st_guard"], ["Delayed", "st_delay"],
			["Hastened", "st_rush"], ["Drained 12", "st_drain_life"], ["-3 SP", "st_sp_drain"], ["+2 SP", "st_sp_give"],
			["Poisoned cured", "st_cleanse"], ["Attack +15%", "st_buff_up"], ["Defense -20%", "st_buff_down"],
			["User: Recoil", "st_recoil"], ["Chaos", ""], ["Water +25%", ""], ["Snow -15%", ""]]:
		eq(SkillSound.event_for_note(pair[0]), pair[1], "the note '%s'" % pair[0])
	eq(SkillSound.note_events(["Poisoned", "Poisoned", "Silenced", "Rooted"]).size(), 2, "at most two status sounds a hit")
	eq(SkillSound.tick_event("Burn -4"), "tick_burn", "a burn ticking")
	eq(SkillSound.tick_event("Regen +6"), "tick_regen", "regen ticking")
	eq(SkillSound.tick_event("Doom!"), "st_doom", "doom running out")
	eq(SkillSound.tick_event("Flames -9"), "fire_burn_step", "standing in a fire trail")
	var made := BattleAction.new()
	made.skill = SkillData.new()
	made.skill.display_name = "Ember Wave Test"
	made.skill.category = Proficiency.Category.ELEMENTAL
	ok(has(SkillSound.voice(made)) and has(SkillSound.hit(made)), "a skill made later still has a cast and a hit (%s)" % SkillSound.voice(made))


func playing() -> void:
	CombatAudio.muted = false
	CombatAudio.played.clear()
	ok(CombatAudio.play(self, "swing_sword"), "a sound plays")
	var pool := get_node_or_null("CombatAudioPool")
	ok(pool != null and pool.get_child_count() == CombatAudio.POOL, "a pool of %d voices" % CombatAudio.POOL)
	var bus := AudioServer.get_bus_index(CombatAudio.BUS)
	ok(bus >= 0 and AudioServer.get_bus_effect_count(bus) == 1, "an SFX bus with its limiter")
	CombatAudio.ensure_bus()
	eq(AudioServer.get_bus_effect_count(bus), 1, "made only once")
	ok(CombatAudio.play(self, "swing_sword"), "the same event at once still counts as sounding")
	eq(CombatAudio.played.size(), 1, "but is not stacked on itself")
	var seen := []
	for i in 8:
		await get_tree().create_timer(0.06).timeout
		CombatAudio.play(self, "impact_blade")
		seen.append(CombatAudio._last_take["impact_blade"])
	var repeat := false
	for i in range(1, seen.size()):
		repeat = repeat or seen[i] == seen[i - 1]
	ok(not repeat, "no take twice running (%s)" % str(seen))
	CombatAudio.played.clear()
	CombatAudio.play_later(self, "st_ward", 0.05)
	await get_tree().create_timer(0.15).timeout
	ok("st_ward" in CombatAudio.played, "a delayed sound arrives")
	CombatAudio.muted = true
	ok(not CombatAudio.play(self, "impact_heavy"), "muted: nothing plays")
	CombatAudio.muted = false


## A real battle on screen: each kind of action is shown and the sounds it actually started are read back.
func in_battle() -> void:
	BattleStage.pending_game = FirstBattle.chamber_game(FirstBattle.game())
	BattleStage.pending_setup = WorldData.setup_for("alley", 1)
	var s: BattleStage = load("res://scenes/battle.tscn").instantiate()
	s.enemy_delay = 0.0
	s.animate = false
	add_child(s)
	await get_tree().process_frame
	var me: BattleUnit = null
	var foe: BattleUnit = null
	for u in s.views:
		if u.team == 0 and me == null:
			me = u
		elif u.team != 0 and foe == null:
			foe = u
	ok(me != null and foe != null, "a battle with both sides")
	if me == null or foe == null:
		return
	var cases := [
		["Fireball", foe, 20, false, [], ["skill_fireball", "fly_fire", "hit_fire"]],
		["Quick Jab", foe, 9, false, [], ["skill_quick_jab", "impact_sharp"]],
		["Lullaby", foe, 0, false, ["Asleep"], ["skill_lullaby", "st_sleep"]],
		["Mend", me, 12, true, [], ["skill_mend", "heal"]],
		["Meteor Fall", foe, 40, false, [], ["skill_meteor_fall", "hit_earth_big"]],
		["", foe, 10, false, [], ["swing_sword|swing_dagger|swing_heavy|projectile_loose", "impact_blade|impact_sharp|impact_heavy|impact_arrow"]],
	]
	for c in cases:
		var a: BattleAction = BattleAction.attack()
		if c[0] != "":
			a = BattleAction.new()
			a.skill = SkillLibrary.find(c[0])
		var r := ActionResult.new()
		r.ok = true
		r.action = a
		var h := ActionResult.Hit.new()
		h.target = c[1]
		h.tile = h.target.cell
		h.amount = c[2]
		h.heal = c[3]
		for n in c[4]:
			h.notes.append(n)
		r.hits.append(h)
		await get_tree().create_timer(0.1).timeout
		CombatAudio.played.clear()
		var anim := BattleStage.action_anim(a)
		s.feedback.anticipate(me, a, anim, h.target.cell)
		await s.feedback.play_hits(me, r, anim, h.target.cell)
		await get_tree().create_timer(1.3).timeout
		for want in c[5]:
			ok(String(want).split("|") as Array != [] and Array(String(want).split("|")).any(func(w): return w in CombatAudio.played),
				"%s: %s is heard (played %s)" % [c[0] if c[0] != "" else "A basic attack", want, str(CombatAudio.played)])
	s.queue_free()


func music() -> void:
	var s := BattleMusic.stream("winners_losers") as AudioStreamOggVorbis
	ok(s != null, "Winners Losers is in the game")
	if s == null:
		return
	ok(absf(s.get_length() - 130.0) < 0.5, "opening, first pass and the clean loop (%.1f s)" % s.get_length())
	var m := BattleMusic.new()
	add_child(m)
	var was := BattleMusic.muted
	BattleMusic.muted = false
	ok(m.play("winners_losers", true, "", 0.0), "it starts")
	ok(s.loop and is_equal_approx(s.loop_offset, 70.0), "and loops back to the clean pass (offset %.1f)" % s.loop_offset)
	ok(absf(s.get_length() - s.loop_offset - 60.0) < 0.5, "the repeated part is the 60 s loop")
	BattleMusic.duck(-5.0, 0.1)
	BattleMusic.muted = was
	var stage_code := FileAccess.get_file_as_string("res://scripts/stage/battle_stage.gd")
	ok(stage_code.contains('music.play("winners_losers")'), "battles play it")
	m.queue_free()
