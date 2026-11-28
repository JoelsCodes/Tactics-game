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
	await get_tree().create_timer(0.3).timeout
	# 4 a Clash: Alaric next to the Watchman, the two facing each other
	s.cancel()
	for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0)]:
		var c: Vector2i = foe.cell + d
		if s.grid.in_bounds(c) and s.grid.can_stand(c):
			s.grid.move_occupant(me, c)
			me.cell = c
			me.facing = -d
			foe.facing = d
			foe.look = Vector2.ZERO
			s.views[me].position = s.board.top_point(c.x, c.y)
			s.views[me].face(s.board.screen_dir(me.facing, c))
			s.views[foe].face(s.board.screen_dir(foe.facing, foe.cell))
			s.focus_cell(c)
			if s.rt.clash_target(me, BattleAction.attack(), foe.cell) != null:
				break
	await get_tree().create_timer(0.8).timeout
	if s.rt.clash_target(me, BattleAction.attack(), foe.cell) != null:
		s._resolve(me, BattleAction.attack(), foe.cell)
		await get_tree().create_timer(0.5).timeout
		_save(out + "/rt_4_clash.png")
		s.rt.clash_ui.choose_dir(ClashOverlay.directions(me, foe)[0])
		await get_tree().create_timer(0.75).timeout
		_save(out + "/rt_5_reveal.png")
		await get_tree().create_timer(0.45).timeout
		_save(out + "/rt_6_after.png")
		await get_tree().create_timer(2.5).timeout
	else:
		print("no clash possible with this attack style")
	print("saved ", out, " at ", me.cell, " foe ", foe.cell)
	get_tree().quit()


func _save(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
