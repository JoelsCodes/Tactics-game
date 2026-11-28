class_name RealtimeTest
extends Node
## The real-time turn test duel (owner, Nov 27 2026: "only have Alaric and one enemy on the biggest open map"): Alaric alone against one Town
## Watchman in the Colosseum (pg_12: 22 x 22, one open sand floor), with real-time turns on. The Watchman has Physical rank A, so it guards and
## Counters: every reaction can be seen. Run scenes/realtime_test.tscn (in the editor: open it and press F6; or
## Godot --path godot res://scenes/realtime_test.tscn). Its saves go to their own folder, never over the game's.

func _ready() -> void:
	start()
	get_tree().change_scene_to_file.call_deferred("res://scenes/battle.tscn")


## Sets up the duel for the next battle scene (BattleStage.pending_*).
static func start() -> void:
	SaveSystem.dir = "user://realtime_test_saves"  # a battle autosaves at the end: never over the real game's saves
	var s := Skirmish.setup("pg_12", 1)
	s.map_id = ""  # not a Proving Grounds run: nothing is recorded on the world map
	s.realtime = true
	s.solo = true
	var foe: Array = []
	for e in s.enemies:
		var n := String(e[0].display_name)
		if n.contains("Watch") and not n.contains("Scout"):
			foe = e
			break
	if foe.is_empty():
		foe = s.enemies[0]
	(foe[0] as EnemyData).stats.physical_rank = TacticalMath.Rank.A
	s.enemies = [foe]
	s.test_skills = line_skills()
	s.objective = "Real-time test: defeat the Watchman"
	BattleStage.pending_game = SaveGame.new_game()
	BattleStage.pending_setup = s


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
	lance.fx = {"line": 6, "charge": 4.0, "look": "spark", "beam": "curtain"}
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
