extends Node
## Headless: in every battle map nobody can reach anybody on the first turn. For each opposing pair, the Manhattan distance
## between their starting cells is greater than the most either could cover in one turn: its Move stat plus 1 tile (weapon reach
## does not count). The party placed beside the King counts as player positions. A walking distance is never shorter than the Manhattan one, so this is the safe bound.
## godot --headless --path godot res://tests/spacing_check.tscn
var fails := 0
var count := 0


func ok(cond: bool, what: String) -> void:
	count += 1
	if not cond:
		fails += 1
		printerr("FAIL ", what)


## Most a unit can cover in one turn for this check (owner, Nov 2026): its Move plus 1 tile. Weapon reach no longer counts: the Rook,
## Bishop and Queen reach the whole map along a line, so only walking-and-one-step is kept apart.
func threat(data: UnitData) -> int:
	return data.stats.final_stat(StatModifier.Stat.MOVE, data.loadout) + 1


func check_battle(label: String, game: SaveGame, setup: BattleSetup) -> void:
	BattleStage.pending_game = game
	BattleStage.pending_setup = setup
	var b: BattleStage = load("res://scenes/battle.tscn").instantiate()
	b.enemy_delay = 1000.0  # an enemy that acts first waits, so the cells are the starting ones
	add_child(b)
	await get_tree().process_frame
	var dm := b.battle.deployment
	var mine: Array = []  # [cell, threat, name]
	for u in dm.field_units():  # the King and the chosen party
		mine.append([u.cell, threat(u.data), u.data.display_name])
	ok(not mine.is_empty() and not b.battle.enemies.is_empty(), "%s: there are two sides" % label)
	var worst := 999
	for m in mine:
		for e in b.battle.enemies:
			var dist := absi(m[0].x - e.cell.x) + absi(m[0].y - e.cell.y)
			var reach := maxi(int(m[1]), threat(e.data))
			worst = mini(worst, dist - reach)
			ok(dist > reach, "%s: %s %s and %s %s start %d apart, more than the %d one turn can cover" % [label, m[2], m[0], e.data.display_name, e.cell, dist, reach])
	print("%s: the closest pair is %d tile(s) beyond reach" % [label, worst])
	b.queue_free()
	await get_tree().process_frame


func _ready() -> void:
	SaveSystem.dir = "user://test_saves_spacing"
	await check_battle("hallway", TestBattles.game(), TestBattles.setup(TestBattles.HALFWAY, TestBattles.ENTRANCE))
	await check_battle("chamber", TestBattles.chamber_game(TestBattles.game()), TestBattles.chamber_setup(TestBattles.WALL_SPOT, TestBattles.SQUIRES_TO))
	await check_battle("hallway replay", TestBattles.chamber_game(TestBattles.game()), TestBattles.hallway_replay())
	await check_battle("chamber replay", TestBattles.chamber_game(TestBattles.game()), TestBattles.chamber_replay())
	var with_captain := TestBattles.chamber_game(TestBattles.game())
	with_captain.roster.co_captains.append(SampleParty.make().co_captains[0])
	await check_battle("hallway replay with a Co-Captain", with_captain, TestBattles.hallway_replay())
	await check_battle("chamber replay with a Co-Captain", with_captain, TestBattles.chamber_replay())
	for n in range(1, 6):
		await check_battle("field %d" % n, TestBattles.chamber_game(TestBattles.game()), TestBattles.field(n))
		await check_battle("field %d with a Co-Captain" % n, with_captain, TestBattles.field(n))
	var ch3 := TestBattles.with_allies(TestBattles.chamber_game(TestBattles.game()), ["Merc", "Gideon", "Kaelen"])
	for lv in [1, 5]:  # the owner's Last Benediction cathedral, at the weakest and the strongest foes
		await check_battle("Last Benediction (Proving Grounds 4) level %d" % lv, ch3, Skirmish.setup("pg_4", lv))
	for lv in [1, 5]:  # the owner's Sacred Canal Bridge (Proving Grounds 6)
		await check_battle("Sacred Canal Bridge (Proving Grounds 6) level %d" % lv, ch3, Skirmish.setup("pg_6", lv))
	for lv in [1, 5]:  # the owner's Emberwell Village (Proving Grounds 5)
		await check_battle("Emberwell Village (Proving Grounds 5) level %d" % lv, ch3, Skirmish.setup("pg_5", lv))
	for pid in ["map_1", "map_2", "map_3", "map_4", "map_5", "map_6", "map_7", "map_8", "map_9", "map_10", "map_11", "pg_7", "pg_8", "pg_9", "pg_10", "pg_11", "pg_12", "pg_13", "pg_14", "pg_15", "pg_16", "pg_17", "pg_18", "pg_19", "pg_20", "pg_21", "pg_22", "pg_23", "pg_24", "pg_25", "pg_26", "pg_27", "pg_28", "pg_29"]:  # Claude's Hollowmark maps (HollowmarkScenery)
		for lv in [1, 5]:
			await check_battle("%s (%s) level %d" % [Skirmish.NAMES[pid], pid, lv], ch3, Skirmish.setup(pid, lv))
	await check_battle("sample fight", SaveGame.new_game(), null)
	print("spacing checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)
