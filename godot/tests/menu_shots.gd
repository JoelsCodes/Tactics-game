extends Node
## Screenshots of every menu after the Dec 2026 redesign, for a look: the title, the Headquarters (each tab), Equipment, Abilities, the
## chassis select, the formation pop-up, the world map and the pause menu. Needs a real window.
##   godot --path godot res://tests/menu_shots.tscn -- out=<dir>

var out := "user://menu_shots"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
	DirAccess.make_dir_recursive_absolute(out)
	SaveSystem.dir = "user://test_saves_menu_shots"
	var g := NewGame.make()
	GameSession.game = g
	# the title (its own scene)
	var t: Node = load("res://scenes/title.tscn").instantiate()
	t.go_on = false
	add_child(t)
	await _shot("01_title", 3.2)
	t.queue_free()
	await get_tree().process_frame
	# the Headquarters and its tabs
	var b: BarracksScreen = load("res://scenes/barracks.tscn").instantiate()
	b.roster = g.roster
	b.game = g
	add_child(b)
	await _shot("02_hq_roster", 1.6)
	b._select(b._members()[1])
	await _shot("03_hq_roster_bram", 1.4)
	for sec in ["Campaign", "Records", "Codex", "System"]:
		b.show_section(sec)
		await _shot("04_hq_" + sec.to_lower(), 1.0)
	b.show_section("Roster")
	b.open_loadout(b._members()[1])
	await _shot("05_equipment", 1.2)
	b.loadout_menu.hide()
	b.loadout_menu.closed.emit()
	b.open_skills(b._members()[2])
	await _shot("06_abilities", 1.2)
	b.skills_menu.hide()
	b.skills_menu.closed.emit()
	b.open_chassis(b._members()[3])
	await _shot("07_chassis", 1.6)
	b.chassis_screen.visible = false
	b.queue_free()
	await get_tree().process_frame
	# the world map and the formation pop-up
	var w: Node = load("res://scenes/world_map.tscn").instantiate()
	add_child(w)
	await _shot("08_world_map", 1.6)
	var f := FormationPopup.create(g, "Lantern Street")
	add_child(f)
	await _shot("09_formation", 1.2)
	f.queue_free()
	w.queue_free()
	await get_tree().process_frame
	# the pause menu over a battle
	BattleStage.show_intro = false
	BattleStage.pending_game = g
	BattleStage.pending_setup = WorldData.setup_for("map_1", 1)
	var s: BattleStage = load("res://scenes/battle.tscn").instantiate()
	s.enemy_delay = 30.0
	add_child(s)
	await get_tree().create_timer(2.5).timeout
	s.pause_menu.open()  # straight open (open_pause waits for the player's turn)
	await _shot("10_pause", 0.9, true)
	print("saved to ", ProjectSettings.globalize_path(out))
	get_tree().quit()


func _shot(name: String, wait: float, paused := false) -> void:
	await get_tree().create_timer(wait, true).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
