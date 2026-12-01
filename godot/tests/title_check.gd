extends Node
## Headless: the title screen offers New Game and Quit (and Continue when a save exists) over a live Terrace Haven.
## godot --headless --path godot res://tests/title_check.tscn
var count := 0
var fails := 0


func ok(cond: bool, what: String) -> void:
	count += 1
	if not cond:
		fails += 1
		printerr("FAIL ", what)


func _ready() -> void:
	SaveSystem.dir = "user://test_saves_title_%d" % int(Time.get_unix_time_from_system() * 1000.0)  # a new folder every run: no save yet
	var t := _open()
	await get_tree().process_frame
	ok(String(t.board.map.scenery).begins_with("terrace_haven@"), "the base drifts behind the title")
	ok(t.buttons.map(func(b): return b.text) == ["New Game", "Quit"], "no save: New Game and Quit")
	t.new_button.pressed.emit()
	ok(t.last_choice == "new" and GameSession.game != null, "New Game starts a game")
	ok(SaveSystem.save_slot(SaveSystem.AUTOSAVE, GameSession.game) == OK, "a save to find")
	t.queue_free()
	await get_tree().process_frame
	var u := _open()
	await get_tree().process_frame
	ok(u.buttons[0].text == "Continue", "with a save, Continue comes first")
	u.new_button.pressed.emit()
	ok(u.last_choice == "" and u.new_button.text.begins_with("Start over"), "New Game asks again when there is a save")
	u.new_button.pressed.emit()
	ok(u.last_choice == "new", "and starts over on the second press")
	u.buttons[0].pressed.emit()
	ok(u.last_choice == "continue", "Continue")
	ok(String(ProjectSettings.get_setting("application/run/main_scene")) == "res://scenes/title.tscn", "the game opens on the title")
	print("title checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)


func _open() -> TitleScreen:
	var t: TitleScreen = load("res://scenes/title.tscn").instantiate()
	t.go_on = false
	add_child(t)
	return t
