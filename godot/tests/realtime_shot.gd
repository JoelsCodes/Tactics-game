extends Node
## Screenshots of the real-time test duel (on a real display): godot --path godot res://tests/realtime_shot.tscn -- out=<dir>
## 1 the first player turn (clock, stamina, the reach, the foe's cone), 2 mid-run toward the foe, 3 the Attack menu open (the clock paused).

const RealtimeTest := preload("res://scripts/dev/realtime_test.gd")


func _ready() -> void:
	var out := "user://realtime_shots"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
	DirAccess.make_dir_recursive_absolute(out)
	BattleStage.show_intro = false
	RealtimeTest.start()
	var s: BattleStage = load("res://scenes/battle.tscn").instantiate()
	add_child(s)
	var n := 0
	while (s.rt == null or s.rt.phase != RealtimeBurst.Phase.BURST) and n < 1200:
		await get_tree().process_frame
		n += 1
	await get_tree().create_timer(0.8).timeout
	_save(out + "/rt_1_turn.png")
	var me := s.battle.current
	var foe: BattleUnit = s.battle.enemies[0]
	var best := TacticalGrid.NO_CELL
	var bd := 1 << 30
	for c in s.highlights.shown(TileHighlights.Kind.MOVE):
		var d := absi(c.x - foe.cell.x) + absi(c.y - foe.cell.y)
		if d < bd:
			bd = d
			best = c
	if best != TacticalGrid.NO_CELL:
		s.tap_cell(best)
	await get_tree().create_timer(0.7).timeout
	_save(out + "/rt_2_run.png")
	await get_tree().create_timer(2.0).timeout
	if s.rt.phase == RealtimeBurst.Phase.BURST:
		s._on_action_chosen(BattleAction.attack())
		await get_tree().create_timer(0.5).timeout
	_save(out + "/rt_3_menu.png")
	print("saved ", out, " at ", me.cell, " foe ", foe.cell)
	get_tree().quit()


func _save(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
