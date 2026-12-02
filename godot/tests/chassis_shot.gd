extends Node
## Frames of the chassis select (ChassisScreen) for a look: opening, a browse, a sealed plate, a wear. Needs a real window.
##   godot --path godot res://tests/chassis_shot.tscn -- out=<dir>


func _ready() -> void:
	var out := "user://chassis_shot"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
	DirAccess.make_dir_recursive_absolute(out)
	SaveSystem.dir = "user://test_saves_chassis_shot"
	var g := NewGame.make()
	var members: Array[UnitData] = [g.roster.king]
	members.append_array(g.roster.company())
	Chassis.state_of(g.roster.king).add_cp(&"squire", 200)
	Chassis.state_of(g.roster.king).add_cp(&"knight", 260)
	var s := ChassisScreen.new()
	add_child(s)
	s.open(g.roster.king, members)
	await _shot(s, out, "1_opening", 0.35)
	await _shot(s, out, "2_open", 1.2)
	s.step(1)
	await _shot(s, out, "3_sliding", 0.18)
	await _shot(s, out, "4_knight", 1.0)
	s.pick(s.ids.find("spellblade"))
	await _shot(s, out, "5_sealed", 1.0)
	s.pick(s.ids.find("knight"))
	await get_tree().create_timer(0.9).timeout
	s.wear()
	await _shot(s, out, "6_wear_stamp", 0.3)
	await _shot(s, out, "7_wear_flash", 0.2)
	await _shot(s, out, "8_worn", 1.2)
	print("saved to ", ProjectSettings.globalize_path(out))
	get_tree().quit()


func _shot(_s: Node, out: String, name: String, wait: float) -> void:
	await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
