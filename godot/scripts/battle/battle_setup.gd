class_name BattleSetup
extends RefCounted
## What a battle starts with when it is not the sample fight: its map, where the King (and the first member of the party) stand, the enemies and their cells.
## Whoever starts it sets BattleStage.pending_setup (and pending_game) and changes to scenes/battle.tscn.

var map_path := "res://samples/demo_battlefield.json"
var king_cell := Vector2i(0, 0)
var captain_cell := TacticalGrid.NO_CELL  ## where the first member of the party stands (NO_CELL: the nearest free tile to the King)
var fixed_cells: Array[Vector2i] = []  ## where the first members stand, in order, when a battle fixes them; the rest are placed by `party_cells`
var enemies: Array = []  ## [EnemyData, Vector2i] pairs
## The scene a win leads to; "" goes back to the barracks. A lost battle outside the world map is fought again from the start.
var on_win := ""
## The world map's map this battle is (see WorldData), its level (1-based), whether it is a replay of a cleared map (a copy of
## the game: nothing it earns is kept and it is not saved) and whether it was started from the world map (a lost one leaves
## to the world map).
var map_id := ""
var level := 1
var replay := false
var world := false
## Keeps the enemies' own weapon styles instead of rolling random ones (a first, teaching fight).
var fixed_styles := false
## The objective line ("" keeps "Defeat all enemies").
var objective := ""
## Reinforcements: [{round, enemies: [[EnemyData, Vector2i], ...], line: [sheet, name, text], banner}]. They arrive when the battle's turn counter
## reaches `round` (BattleStage), on the given cells (or the nearest free ones).
var waves: Array = []
## Enemies that leave the fight instead of falling: display name -> percent of max HP at which they flee (BattleController.fleeing). Such a unit
## can never be knocked out; at the percent it goes (a smoke, a line) and counts as beaten.
var flee := {}
## What a fleeing enemy says: [sheet, name, text] (the stage shows it as it goes).
var flee_line: Array = []
## "" (a smoke bomb and gone) or "yield" (the unit stays in view, says its line and sinks away without smoke: the King kneels).
var flee_style := ""
## What is said when the fight begins: [sheet, name, text] (a bark under the turn bar).
var opening_line: Array = []
## Allies that fight for this battle only: they stand with the party, never added to the roster.
var temp_allies: Array[CoCaptainData] = []
## A companion's name that is the only one who fights in this battle, whatever party was chosen. It changes
## nothing in the save.
var force_co_captain := ""
## Real-time turns (RealtimeRules): each turn is a timed burst of free movement. Every battle on screen has them anyway
## (RealtimeRules.on_for_all); this asks for them even when that switch is off.
var realtime := false
## The King fights alone: nobody from the party is deployed (the real-time test duel, scenes/realtime_test.tscn).
var solo := false
## Skills every unit on the field gets for this battle only (BattleController.extra_skills): the real-time test duel's line skills.
var test_skills: Array[SkillData] = []
## And these only the enemies get (BattleController.enemy_extra_skills).
var enemy_test_skills: Array[SkillData] = []
## And these only the party gets (BattleController.ally_extra_skills).
var ally_test_skills: Array[SkillData] = []
## The test duel only: keys 1 - 4 give the party's unit Haste, Slow, Berserk or Confuse from its next turn (RealtimeBurst.toggle_status).
var status_keys := false


## Who fights beside the King: the remembered party, or only the named companion when the battle forces one (`force_co_captain`),
## then the battle's own temporary allies.
func party_for(game: SaveGame) -> Array[UnitData]:
	var out: Array[UnitData] = []
	if solo:
		return out
	if force_co_captain != "":
		for c in game.roster.co_captains:
			if c.display_name == force_co_captain:
				out.append(c)
	else:
		out.append_array(game.roster.party())
	for v in temp_allies:
		if not out.any(func(u): return u.display_name == v.display_name):
			out.append(v)
	return out


static func threat_of(data: UnitData) -> int:
	return data.stats.final_stat(StatModifier.Stat.MOVE, data.loadout) + 1 if data.stats != null else 5


## Cells for `members` beside the King, nearest first: the map's Co-Captain cell for the first, then the free tiles around him. A tile that keeps
## every foe farther than one turn can cover (the first-turn spacing rule, `tests/spacing_check`) is taken before one that does not.
func party_cells(grid: TacticalGrid, members: Array) -> Array[Vector2i]:
	var taken := {king_cell: true}
	for e in enemies:
		taken[e[1]] = true
	var out: Array[Vector2i] = []
	for m in members:
		if out.size() < fixed_cells.size() and grid.can_stand(fixed_cells[out.size()]) and not taken.has(fixed_cells[out.size()]):
			taken[fixed_cells[out.size()]] = true
			out.append(fixed_cells[out.size()])
			continue
		var need := threat_of(m)
		var best := TacticalGrid.NO_CELL
		var best_key := Vector3(9999, 9999, 9999)
		var candidates: Array[Vector2i] = []
		if captain_cell != TacticalGrid.NO_CELL and out.is_empty():
			candidates.append(captain_cell)
		for dx in range(-6, 7):
			for dy in range(-6, 7):
				candidates.append(king_cell + Vector2i(dx, dy))
		for c in candidates:
			if taken.has(c) or not grid.in_bounds(c) or not grid.can_stand(c):
				continue
			var bad := 0
			var gap := 999
			for e in enemies:
				var d := absi(c.x - e[1].x) + absi(c.y - e[1].y)
				gap = mini(gap, d)
				if d <= maxi(need, threat_of(e[0])):
					bad += 1
			var from_king := absi(c.x - king_cell.x) + absi(c.y - king_cell.y)
			var key := Vector3(bad, 0 if c == captain_cell and out.is_empty() else from_king, -gap)
			if key < best_key:
				best_key = key
				best = c
		if best == TacticalGrid.NO_CELL:
			break
		taken[best] = true
		out.append(best)
	return out


func populate(stage: BattleStage) -> void:
	var dm := stage.battle.deployment
	dm.deploy_king(stage.game.roster.king, king_cell)
	# the chosen party (owner, Nov 2026): the members picked in the Formation pop-up stand beside the King; nobody is summoned
	var members := party_for(stage.game)
	var cells := party_cells(stage.battle.grid, members)
	for i in cells.size():
		dm.deploy_party_member(members[i], cells[i])
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for e in enemies:
		if not fixed_styles:
			EnemyStyles.assign(e[0], rng)  # a new random style and stance for every enemy, every battle
		var bu := stage.add_enemy(e[0], e[1])
		if bu != null and flee.has(e[0].display_name):
			stage.battle.fleeing[bu] = int(flee[e[0].display_name])
