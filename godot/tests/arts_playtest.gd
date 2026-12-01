extends Node
## Plays story battles to the end on the real battle screen (real-time turns, the computer on both sides) and reports how the enemies' charged
## arts (EnemyArts) played: how often each was cast, how many party units stood in its marks when it was cast, how many were still there when it
## landed (the rest got out), and what it did. Not a pass/fail check: a balance report.
## godot --headless --path godot res://tests/arts_playtest.tscn [-- only=map_1 level=1 turns=80 runs=1]

var turns_cap := 80
var party_level := 1
var report := []


func _ready() -> void:
	SaveSystem.dir = "user://test_saves_arts_playtest"
	BattleStage.show_intro = false
	var only := ""
	var level := 1
	var runs := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			only = a.trim_prefix("only=")
		elif a.begins_with("level="):
			level = int(a.trim_prefix("level="))
		elif a.begins_with("turns="):
			turns_cap = int(a.trim_prefix("turns="))
		elif a.begins_with("party="):
			party_level = int(a.trim_prefix("party="))
		elif a.begins_with("arts="):
			EnemyArts.enabled = a.trim_prefix("arts=") != "0"
		elif a.begins_with("runs="):
			runs = int(a.trim_prefix("runs="))
	Engine.time_scale = 8.0
	for id in Skirmish.MAPS:
		if not String(id).begins_with("map_"):
			continue
		if only != "" and not only.split(",").has(String(id)):
			continue
		for i in runs:
			await play(String(id), level)
	Engine.time_scale = 1.0
	get_tree().quit(0)


func play(id: String, level: int) -> void:
	var setup := WorldData.setup_for(id, level)
	var game := NewGame.make()
	for u in [game.roster.king] + Array(game.roster.co_captains):  # the party at the level asked for (party=N)
		while u.stats.level < party_level:
			u.stats.add_exp(u.stats.exp_to_next_level)
	BattleStage.pending_game = game
	BattleStage.pending_setup = setup
	var s: BattleStage = load("res://scenes/battle.tscn").instantiate()
	s.enemy_delay = 0.0
	add_child(s)
	var st := {"cast": 0, "waves": 0, "in_at_cast": 0, "in_at_land": 0, "art_dmg": 0, "other_dmg": 0, "party_dmg": 0, "by": {}, "instant": 0, "basic": 0}
	var party_on := func(tiles: Array) -> int:
		var n := 0
		for u in s.battle.all_units():
			if u.team == 0 and not u.is_down() and u.on_field and tiles.has(u.cell):
				n += 1
		return n
	s.battle.telegraph_set.connect(func(u: BattleUnit, tiles: Array):
		if u.team == 0:
			return
		st.cast += 1
		st.in_at_cast += party_on.call(tiles)
		var name: String = s.battle.telegraphs.filter(func(t): return t.user == u)[0].action.display_name()
		var b: Dictionary = st.by.get(name, {"cast": 0, "in": 0, "hit": 0, "dmg": 0})
		b.cast += 1
		b["in"] += party_on.call(tiles)
		st.by[name] = b)
	s.battle.action_performed.connect(func(r: ActionResult):
		var bu: BattleUnit = s.battle.current
		var art := r.action != null and EnemyArts.is_art(r.action.skill)
		var dmg := 0
		for h in r.hits:
			if not h.heal and not h.missed:
				if h.target.team == 0:
					dmg += h.amount
				else:
					st.party_dmg += h.amount
		if art:
			st.waves += 1
			st.in_at_land += r.hits.filter(func(h): return h.target.team == 0).size()
			st.art_dmg += dmg
			var b: Dictionary = st.by.get(r.action.display_name(), {"cast": 0, "in": 0, "hit": 0, "dmg": 0})
			b.hit += r.hits.filter(func(h): return h.target.team == 0).size()
			b.dmg += dmg
			st.by[r.action.display_name()] = b
		else:
			st.other_dmg += dmg
			if bu != null and bu.team != 0 and r.action != null:
				if r.action.skill != null:
					st.instant += 1
				else:
					st.basic += 1)
	var turns := 0
	var seen: BattleUnit = null
	var since := Time.get_ticks_msec()
	var driven := false
	var started := [0]
	s.battle.turn_started.connect(func(_u): started[0] += 1)
	var stuck := 0
	while turns < turns_cap and s.mode != BattleStage.Mode.OVER:
		await get_tree().process_frame
		var bu := s.battle.current
		if bu != seen or started[0] > 0:  # a new turn (the same unit may get two in a row: count the turns that start)
			started[0] = 0
			seen = bu
			turns += 1
			driven = false
			since = Time.get_ticks_msec()
		if bu != null and not driven and bu.team == 0 and not bu.is_unruly() and s.mode in [BattleStage.Mode.MOVE, BattleStage.Mode.IDLE] and s.rt.unit == bu:  # the turn is fully set up (its burst began)
			driven = true
			s.rt.finish()
			s.highlights.clear_all()
			s._set_mode(BattleStage.Mode.ENEMY)
			s._enemy_turn(bu)
		if Time.get_ticks_msec() - since > 30000.0:
			print("STUCK %s turn %d (%s, mode %d, acted %s, moved %s, down %s, charging %s, rt phase %d, busy %s, marks %d)" % [id, turns,
				bu.data.display_name if bu != null else "nobody", s.mode, s.battle.acted, s.battle.moved, bu.is_down() if bu else false,
				s.battle.is_charging(bu) if bu else false, s.rt.phase, s.rt._busy, s.battle.telegraphs.size()])
			stuck += 1
			if stuck > 2 or bu == null:
				break
			s.end_turn()  # carry on, to see the rest of the battle
			since = Time.get_ticks_msec()
	var res := "won" if s.battle.outcome == BattleController.Outcome.WON else ("lost" if s.battle.outcome == BattleController.Outcome.LOST else "unfinished")
	var party_hp := ""
	for u in s.battle.all_units():
		if u.team == 0:
			party_hp += "%s %d/%d " % [u.data.display_name, u.hp, u.max_hp()]
	print("PLAY %s L%d party %d: %s in %d turns | arts cast %d, waves landed %d | party in marks at cast %d, still in at landing %d | art dmg %d, other enemy dmg %d, party dmg %d | enemy instant skills %d, basic attacks %d | %s" % [
		id, level, party_level, res, turns, st.cast, st.waves, st.in_at_cast, st.in_at_land, st.art_dmg, st.other_dmg, st.party_dmg, st.instant, st.basic, party_hp])
	for n in st.by:
		var b: Dictionary = st.by[n]
		print("   ART %s: cast %d, in at cast %d, hits %d, dmg %d" % [n, b.cast, b["in"], b.hit, b.dmg])
	s.queue_free()
	for i in 3:
		await get_tree().process_frame
