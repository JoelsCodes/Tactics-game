class_name RealtimeTest
extends Node
## The real-time turn test duel (owner, Nov 27 2026: "only have Alaric and one enemy on the biggest open map"): Alaric alone against one Town
## Watchman in the Colosseum (pg_12: 22 x 22, one open sand floor), with real-time turns on. The Watchman has Physical rank A, so it guards and
## Counters: every reaction can be seen. Run scenes/realtime_test.tscn (in the editor: open it and press F6; or
## Godot --path godot res://scenes/realtime_test.tscn). Its saves go to their own folder, never over the game's.

##
## `-- squad` (owner, Dec 1 2026: "open it with 3 enemies and 3 allies"): three a side instead, Alaric and the first two Co-Captains against the
## Watchman and two more of the map's enemies.
func _ready() -> void:
	start(OS.get_cmdline_user_args().has("squad"))
	get_tree().change_scene_to_file.call_deferred("res://scenes/battle.tscn")


## Sets up the duel (or, with `squad`, the three-a-side battle) for the next battle scene (BattleStage.pending_*).
static func start(squad := false) -> void:
	SaveSystem.dir = "user://realtime_test_saves"  # a battle autosaves at the end: never over the real game's saves
	var s := Skirmish.setup("pg_12", 1)
	s.map_id = ""  # not a Proving Grounds run: nothing is recorded on the world map
	s.realtime = true
	s.solo = not squad
	var foe: Array = []
	for e in s.enemies:
		var n := String(e[0].display_name)
		if n.contains("Watch") and not n.contains("Scout"):
			foe = e
			break
	if foe.is_empty():
		foe = s.enemies[0]
	(foe[0] as EnemyData).stats.physical_rank = TacticalMath.Rank.A
	var foes := [foe]
	if squad:
		for e in s.enemies:
			if foes.size() < 3 and not foes.has(e):
				foes.append(e)
	s.enemies = foes
	if squad:
		s.temp_allies.clear()  # the map's guest fighter would make it four a side
	s.test_skills = line_skills()
	s.enemy_test_skills = [square_skill()]
	s.status_keys = true
	s.ally_test_skills = [footsteps_skill()]
	s.objective = ("Real-time test: defeat all three" if squad else "Real-time test: defeat the Watchman") + "  (1 Haste · 2 Slow · 3 Berserk · 4 Confuse)"
	var game := SaveGame.new_game()
	if squad:  # two Co-Captains beside Alaric
		game.roster.set_party(game.roster.company().slice(0, 2))  # a remembered pick, so the third companion does not fill the free slot
	BattleStage.pending_game = game
	BattleStage.pending_setup = s


## The Watchman's own spell (owner, Nov 28 2026: "give the enemy a skill that is a 4x4 square and 6 seconds"): Void Collapse charges for
## 6 seconds, then hits everyone in a 4 x 4 square placed up to 5 steps away.
static func square_skill() -> SkillData:
	var s := SkillData.new()
	s.id = &"rt_void_collapse"
	s.display_name = "Void Collapse"
	s.description = "Charges for 6 seconds, then the marked 4 x 4 square collapses on everyone inside."
	s.category = Proficiency.Category.VOID
	s.rank = SkillData.Rank.B
	s.sp_cost = 2
	s.base_power = 16
	s.animation = "cast"
	s.enemies_only = true
	s.fx = {"square": 4, "range": 5, "charge": 6.0}
	return s


## Elemental Footsteps, the Pyromancer's trail (owner, Nov 28 2026): cast it, then the run leaves a burning tile behind every step, for
## 2 turn cycles. Enemies cannot walk through the flames. In the duel Alaric has it (there is no Pyromancer there).
static func footsteps_skill() -> SkillData:
	var s := SkillData.new()
	s.id = &"rt_elemental_footsteps"
	s.display_name = "Elemental Footsteps"
	s.description = "The rest of this turn's run leaves fire behind your heels for 2 turn cycles. Enemies cannot walk through it."
	s.category = Proficiency.Category.ELEMENTAL
	s.rank = SkillData.Rank.C
	s.sp_cost = 4
	s.animation = "cast"
	s.fx = {"self_only": true, "footsteps": 2, "look": "fire"}
	return s


## The duel's two straight-line skills (owner, Nov 27 2026), which both Alaric and the Watchman have:
##   Lightning Lance: a spell that charges for 4 seconds, then hits everyone on a 6-tile line (step off the marked line to dodge it).
##   Piercing Thrust: a physical thrust that hits everyone on a 3-tile line at once.
static func line_skills() -> Array[SkillData]:
	var lance := SkillData.new()
	lance.id = &"rt_lightning_lance"
	lance.display_name = "Lightning Lance"
	lance.description = "Charges for 4 seconds, then a bolt runs 6 tiles in a straight line and hits everyone on it."
	lance.category = Proficiency.Category.ELEMENTAL
	lance.rank = SkillData.Rank.B
	lance.sp_cost = 5
	lance.base_power = 14
	lance.animation = "cast"
	lance.enemies_only = true
	lance.fx = {"line": 6, "charge": 4.0, "look": "spark"}
	var thrust := SkillData.new()
	thrust.id = &"rt_piercing_thrust"
	thrust.display_name = "Piercing Thrust"
	thrust.description = "A driving thrust that hits everyone on the 3 tiles in a straight line ahead."
	thrust.category = Proficiency.Category.PHYSICAL
	thrust.rank = SkillData.Rank.C
	thrust.sp_cost = 3
	thrust.animation = "heavy"
	thrust.effect = "streak"
	thrust.enemies_only = true
	thrust.fx = {"line": 3}
	return [lance, thrust]
