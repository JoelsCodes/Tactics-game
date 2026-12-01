extends Node
## One frame of a story battle's start, to compare how the sprites look. Needs a real window.
##   godot --path godot res://tests/look_shot.tscn -- out=<dir> map=map_1 [old=1]
## pause=1 opens the pause menu first. old=1 draws the units as before the Dec 2026 pass (only Alaric lit, capsule shadows, no rim light).


func _ready() -> void:
	var out := "user://look"
	var map := "map_1"
	var old := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("map="):
			map = a.substr(4)
		elif a == "old=1":
			old = true
	if old:
		UnitView3D.hybrid_all = false
		UnitView3D.hybrid_params["rim"] = 0.0
		UnitView3D.hybrid_params["fill"] = 0.5
		UnitView3D.shaped_shadows = false
		Board3D.quality = Board3D.Quality.MEDIUM
	DirAccess.make_dir_recursive_absolute(out)
	SaveSystem.dir = "user://test_saves_look_shot"
	BattleStage.show_intro = false
	BattleStage.pending_game = NewGame.make()
	BattleStage.pending_setup = WorldData.setup_for(map, 1)
	var s: BattleStage = load("res://scenes/battle.tscn").instantiate()
	s.enemy_delay = 30.0
	add_child(s)
	await get_tree().create_timer(2.5).timeout
	if OS.get_cmdline_user_args().has("pause=1"):
		s.open_pause()
		await get_tree().create_timer(0.4, true).timeout
		map += "_pause"
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s_%s.png" % [out, map, "old" if old else "new"])
	print("saved ", map)
	get_tree().quit()
