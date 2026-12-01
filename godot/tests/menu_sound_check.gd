extends Node
## Headless checks for the menu sounds (Dec 2026, MenuSounds): every ui_* sound has a file and is short, a wired menu gives its
## buttons, lists and tab bars their sounds (also the ones added after it opens), a press is a confirm, a toggle a click, the cursor
## stays quiet just after a menu opens, the battle HUD's own buttons are left alone, and the real menus are wired.
## godot --headless --path godot res://tests/menu_sound_check.tscn
var fails := 0
var count := 0


func ok(cond: bool, what: String) -> void:
	count += 1
	if not cond:
		fails += 1
		printerr("FAIL ", what)


func _ready() -> void:
	files()
	await wiring()
	menus()
	print("menu sound checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)


func files() -> void:
	for e in ["ui_hover", "menu_tick", "ui_click", "ui_confirm", "menu_confirm", "ui_back", "ui_error"]:
		var s := CombatAudio.stream(e)
		ok(s != null, "%s has a file" % e)
		if s != null:
			ok(s.get_length() < 1.1, "%s is short (%.2f s)" % [e, s.get_length()])
	ok(CombatAudio.takes_of("ui_hover").size() >= 2, "the cursor has two takes, so a held key does not sound stamped out")


func _played(e: String) -> bool:
	return CombatAudio.played.size() > 0 and CombatAudio.played[-1] == e


func wiring() -> void:
	var root := Control.new()
	add_child(root)
	var b := Button.new()
	root.add_child(b)
	var marked := Button.new()  # one the battle HUD already wired
	marked.set_meta(MenuSounds.META, true)
	root.add_child(marked)
	MenuSounds.wire(root)
	ok(b.has_meta(MenuSounds.META), "a button in the menu is wired")
	ok(marked.get_signal_connection_list("pressed").is_empty(), "a button the battle HUD wired is left alone")

	CombatAudio.played.clear()
	b.mouse_entered.emit()
	ok(CombatAudio.played.is_empty(), "no cursor sound the instant a menu opens")
	await get_tree().create_timer(MenuSounds.QUIET_MS / 1000.0 + 0.05).timeout
	b.mouse_entered.emit()
	ok(_played("ui_hover"), "the mouse over a button is a cursor tick")
	await get_tree().create_timer(0.06).timeout
	b.pressed.emit()
	ok(_played("ui_confirm"), "a press is a confirm")

	var t := Button.new()
	t.toggle_mode = true
	var l := ItemList.new()
	l.add_item("a")
	l.add_item("b")
	var tabs := TabBar.new()
	root.add_child(t)
	root.add_child(l)
	root.add_child(tabs)
	await get_tree().process_frame
	await get_tree().process_frame
	ok(t.has_meta(MenuSounds.META) and l.has_meta(MenuSounds.META) and tabs.has_meta(MenuSounds.META), "pieces added later are wired too")
	t.pressed.emit()
	ok(_played("ui_click"), "a toggle clicks")
	await get_tree().create_timer(MenuSounds.QUIET_MS / 1000.0 + 0.05).timeout
	l.item_selected.emit(1)
	ok(_played("ui_hover"), "moving along a list is a cursor tick")
	await get_tree().create_timer(0.06).timeout
	l.item_activated.emit(1)
	ok(_played("ui_confirm"), "choosing a list row is a confirm")
	await get_tree().create_timer(0.06).timeout
	ok(MenuSounds.back(root) and _played("ui_back"), "stepping back has its sound")
	await get_tree().create_timer(0.06).timeout
	ok(MenuSounds.error(root) and _played("ui_error"), "a refused press has its sound")
	ok(get_tree().root.get_node_or_null("CombatAudioPool") != null, "menu sounds play on the root, so a press that changes the screen is heard")
	root.queue_free()


func menus() -> void:
	for p in ["res://scripts/ui/title_screen.gd", "res://scripts/ui/world_map_screen.gd", "res://scripts/ui/barracks_screen.gd",
			"res://scripts/ui/formation_popup.gd", "res://scripts/ui/hud/pause_menu.gd"]:
		ok(FileAccess.get_file_as_string(p).contains("MenuSounds.wire(self)"), "%s is wired" % p.get_file())
	for p in ["res://scripts/ui/barracks_screen.gd", "res://scripts/ui/formation_popup.gd", "res://scripts/ui/loadout_menu.gd",
			"res://scripts/ui/skills_menu.gd", "res://scripts/ui/hud/pause_menu.gd", "res://scripts/ui/world_map_screen.gd"]:
		ok(FileAccess.get_file_as_string(p).contains("MenuSounds.back(self)"), "%s sounds when it steps back" % p.get_file())
