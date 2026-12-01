extends Node
## The story's numbers on one page (owner, Dec 1 2026: "balance enemy stats and hero stats"): for each story map, every party member against every
## enemy kind with the real damage formula (no positions, no guard, no crits): HP, how many plain attacks each side needs to down the other, and
## the turn order's speeds. Not a pass/fail check.
## godot --headless --path godot res://tests/balance_report.tscn [-- only=map_1 level=1 party=0]
## party=0 gives the party the level a story run would have reached (PARTY_LEVELS), party=N forces level N.

## The party's level on each story map in a first play (one level a battle won, a little more late on).
const PARTY_LEVELS := {"map_1": 1, "map_2": 2, "map_3": 3, "map_4": 4, "map_5": 5, "map_6": 6, "map_7": 7, "map_8": 8, "map_9": 9, "map_10": 10, "map_11": 11}


func _ready() -> void:
	SaveSystem.dir = "user://test_saves_balance_report"
	var only := ""
	var level := 1
	var party := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			only = a.trim_prefix("only=")
		elif a.begins_with("level="):
			level = int(a.trim_prefix("level="))
		elif a.begins_with("party="):
			party = int(a.trim_prefix("party="))
	BattleStage.show_intro = false
	for id in Skirmish.MAPS:
		if not String(id).begins_with("map_") or (only != "" and not only.split(",").has(String(id))):
			continue
		await report(String(id), level, party if party > 0 else int(PARTY_LEVELS.get(String(id), 1)))
	get_tree().quit(0)


func report(id: String, level: int, party_level: int) -> void:
	var game := NewGame.make()
	for u in [game.roster.king] + Array(game.roster.co_captains):
		while u.stats.level < party_level:
			u.stats.add_exp(u.stats.exp_to_next_level)
	BattleStage.pending_game = game
	BattleStage.pending_setup = WorldData.setup_for(id, level)
	var s: BattleStage = load("res://scenes/battle.tscn").instantiate()
	s.animate = false
	add_child(s)
	for i in 4:
		await get_tree().process_frame
	var b := s.battle
	var mine: Array = b.all_units().filter(func(u): return u.team == 0)
	var foes := {}
	var count := {}
	for u in b.all_units():
		if u.team != 0:
			foes[u.data.display_name] = u
			count[u.data.display_name] = int(count.get(u.data.display_name, 0)) + 1
	var party_hp := 0
	var foe_hp := 0
	for u in mine:
		party_hp += u.max_hp()
	for u in b.all_units():
		if u.team != 0:
			foe_hp += u.max_hp()
	print("== %s  party level %d (%d units, %d HP)  enemies %d (%d HP)" % [id, party_level, mine.size(), party_hp, b.enemies.size(), foe_hp])
	for m in mine:
		print("  HERO %-10s hp %3d atk %2d def %2d mag %2d res %2d spd %2d" % [m.data.display_name, m.max_hp(), m.stat(StatModifier.Stat.ATTACK), m.stat(StatModifier.Stat.DEFENSE),
			m.stat(StatModifier.Stat.MAGIC), m.stat(StatModifier.Stat.RESISTANCE), m.stat(StatModifier.Stat.SPEED)])
	for n in foes:
		var f: BattleUnit = foes[n]
		var line := "  FOE  %-14s x%d hp %3d spd %2d |" % [n, count[n], f.max_hp(), f.stat(StatModifier.Stat.SPEED)]
		for m in mine:
			var give := blow(m, f)
			var take := blow(f, m)
			line += " %s: kills in %.1f, dies in %.1f |" % [m.data.display_name, f.max_hp() / float(maxi(1, give)), m.max_hp() / float(maxi(1, take))]
		print(line)
	s.queue_free()
	await get_tree().process_frame


func blow(user: BattleUnit, target: BattleUnit) -> int:
	var area := TargetArea.new()
	area.origin = user.cell
	area.aim = target.cell
	area.tiles = [target.cell]
	return DamageFormula.amount(user, target, BattleAction.attack(), 1, area, target.cell)
