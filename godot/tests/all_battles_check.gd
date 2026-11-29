extends Node
## Every battle in the game runs with the real-time turns: each one is built from its own setup, shown on the battle screen and played
## for its first turns, the computer playing both sides. It checks the turns keep coming and lantern bearers keep to their Move; script
## errors show in the output. Battles only, no story scenes.
## godot --headless --path godot res://tests/all_battles_check.tscn [-- only=crucible]

const TURNS := 14  ## turns played in each battle
const STALL_SECONDS := 25.0  ## real seconds without a new turn: the battle is stuck

var count := 0
var fails := 0


func ok(cond: bool, what: String) -> void:
	count += 1
	if not cond:
		fails += 1
		print("FAIL: ", what)


func _ready() -> void:
	SaveSystem.dir = "user://test_saves_all_battles"
	BattleStage.show_intro = false
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			only = a.trim_prefix("only=")
	Engine.time_scale = 8.0
	for b in battles():
		if only == "" or String(b[0]).begins_with(only):
			await play(b[0], b[1])
	Engine.time_scale = 1.0
	print("all battles checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails > 0 else 0)


## [name, a call that builds the setup]
func battles() -> Array:
	var out := [
		["hallway", func(): return FirstBattle.hallway_replay()],
		["chamber", func(): return FirstBattle.chamber_replay()],
		["proving_1", func(): return Skirmish.setup("pg_1", 1)],
		["proving_12", func(): return Skirmish.setup("pg_12", 1)],
	]
	var chapters := {"riverford": Riverford, "vespera": Vespera, "crucible": Crucible, "mountain": Mountain, "ashes": Ashes, "bellwether": Bellwether,
		"crown": Crown, "expanse": Expanse, "falcon": Falcon, "finale": Finale}
	for k in chapters:
		for n in range(1, 6):
			var script = chapters[k]
			out.append(["%s_%d" % [k, n], func(): return script.setup(n)])
	for ch in range(12, 16):
		for n in range(1, 6):
			if FileAccess.file_exists(FinalArc.map_path(ch, n)):
				out.append(["arc%d_%d" % [ch, n], func(): return FinalArc.setup(ch, n)])
	return out


func play(title: String, build: Callable) -> void:
	var setup: BattleSetup = build.call()
	if setup == null:
		ok(false, title + ": no setup")
		return
	BattleStage.pending_game = SaveGame.new_game()
	BattleStage.pending_setup = setup
	var s: BattleStage = load("res://scenes/battle.tscn").instantiate()
	s.enemy_delay = 0.0
	add_child(s)
	ok(s.rt != null, title + ": real-time turns are on")
	var far := [0]  # the longest walk a lantern bearer made
	var allowed := [0]
	s.battle.unit_moved.connect(func(bu: BattleUnit, path: Array):
		if bu.data is EnemyData and (bu.data as EnemyData).behavior == "carrier":
			far[0] = maxi(far[0], path.size() - 1)
			allowed[0] = bu.stat(StatModifier.Stat.MOVE))
	var turns := 0
	var seen: BattleUnit = null
	var since := Time.get_ticks_msec()
	var driven := false
	while turns < TURNS and s.mode != BattleStage.Mode.OVER:
		await get_tree().process_frame
		var bu := s.battle.current
		if bu != seen:
			seen = bu
			turns += 1
			driven = false
			since = Time.get_ticks_msec()
		if bu != null and not driven and bu.team == 0 and not bu.is_unruly() and s.mode in [BattleStage.Mode.MOVE, BattleStage.Mode.IDLE]:
			driven = true  # the computer plays the party too, through the same turn the enemies use
			s.rt.finish()
			s.highlights.clear_all()
			s._set_mode(BattleStage.Mode.ENEMY)
			s._enemy_turn(bu)
		if Time.get_ticks_msec() - since > STALL_SECONDS * 1000.0:
			ok(false, "%s: stuck on turn %d (%s, mode %d)" % [title, turns, bu.data.display_name if bu != null else "nobody", s.mode])
			break
	var over := s.mode == BattleStage.Mode.OVER
	ok(turns >= TURNS or over, "%s: played %d turns" % [title, turns])
	if far[0] > 0:
		ok(far[0] <= allowed[0], "%s: a lantern bearer walked %d tiles, its Move is %d" % [title, far[0], allowed[0]])
	print("%s: %d turns%s" % [title, turns, (", ended: " + ("won" if s.battle.outcome == BattleController.Outcome.WON else "lost")) if over else ""])
	s.queue_free()
	for i in 3:
		await get_tree().process_frame
