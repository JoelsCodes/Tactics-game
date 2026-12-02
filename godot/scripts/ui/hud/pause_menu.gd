class_name PauseMenu
extends CanvasLayer
## The battle's pause menu (the Dec 2026 polish pass: a tactics game's settings should not hide behind function keys). P, or Esc with nothing
## left to take back, or a click of the controller's right stick, opens it on the player's turn; the whole battle (the turn clock too) holds still behind it.
## It carries on, restarts or leaves the fight, sets the sound, speed, picture and comfort options (all saved), and lists the controls.

signal resumed
signal restart_requested
signal leave_requested

const CONTROLS := [
	["Walk", "WASD / arrows, or click a tile"], ["Attack and skills", "pick one, click a lit tile in any direction, click again"],
	["Turn", "Q / E, or click beside your unit"], ["Cancel / take back a walk", "Esc"], ["End turn", "Enter"],
	["Enemy's reach", "click an enemy"], ["All enemy threat", "T"], ["Surge", "F"], ["Turn the view", "Z / C"],
	["Battle speed", "Tab"], ["Music / sounds", "M / N"], ["Pause", "P"],
]

var stage: BattleStage
var panel: PanelContainer
var resume_button: Button
var _speed_button: Button
var _quality_button: Button
var _shake_button: CheckButton
var _flash_button: CheckButton
var _confirm: Button  ## the leave / restart button waiting for its second press


func _init(s: BattleStage = null) -> void:
	stage = s
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false


func _ready() -> void:
	MenuSounds.wire(self)  # cursor, confirm and back sounds for every button and list in it
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.68)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	panel = MenuKit.InkCard.new()  # parchment: whatever is put on it reads in ink (Dec 2026 menu redesign)
	panel.theme = HudStyle.hud_theme()
	panel.add_theme_stylebox_override("panel", MenuKit.panel_box(false, 34))
	centre.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	panel.add_child(col)
	var title := Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", HudStyle.font(true, true))
	title.add_theme_font_size_override("font_size", MenuKit.TITLE)
	title.add_theme_color_override("font_color", MenuKit.GOLD_BRIGHT)
	col.add_child(title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 44)
	col.add_child(row)

	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	left.custom_minimum_size.x = 420
	row.add_child(left)
	resume_button = _button(left, "Resume", func(): close())
	_slider(left, "Music", BattleMusic.level, func(v: float): BattleMusic.set_level(v))
	_slider(left, "Sound effects", CombatAudio.level, func(v: float): CombatAudio.set_level(v))
	_speed_button = _button(left, "", func():
		stage.cycle_speed()
		_refresh())
	_quality_button = _button(left, "", func():
		Board3D.quality = (Board3D.quality + 1) % 3
		Board3D.save_quality()
		stage.board.apply_quality()
		LookPost.apply_to(stage)
		_refresh())
	_shake_button = _check(left, "Camera shake", func(on: bool):
		HitFeedback.reduce_shake = not on
		HitFeedback.save_settings())
	_flash_button = _check(left, "Hit flashes", func(on: bool):
		HitFeedback.reduce_flash = not on
		HitFeedback.save_settings())
	_asks_twice(_button(left, "Restart battle", Callable()), "Press again to restart", func(): restart_requested.emit())
	_asks_twice(_button(left, "Leave battle", Callable()), "Press again to leave", func(): leave_requested.emit())

	var right := GridContainer.new()
	right.columns = 2
	right.add_theme_constant_override("h_separation", 22)
	right.add_theme_constant_override("v_separation", 8)
	row.add_child(right)
	for line in CONTROLS:
		for i in 2:
			var l := Label.new()
			l.text = line[i]
			l.add_theme_font_size_override("font_size", MenuKit.BODY)
			l.add_theme_color_override("font_color", MenuKit.GOLD if i == 0 else MenuKit.PARCHMENT)
			right.add_child(l)


func _button(parent: Control, text: String, act: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 44
	for st in ["normal", "hover", "focus", "pressed", "disabled"]:
		b.add_theme_stylebox_override(st, MenuKit.button_box(st))
	b.add_theme_font_size_override("font_size", MenuKit.BODY)
	if act.is_valid():
		b.pressed.connect(act)
	parent.add_child(b)
	return b


## A button that does something hard to undo asks for a second press.
func _asks_twice(b: Button, ask: String, act: Callable) -> void:
	var label := b.text
	b.pressed.connect(func():
		if _confirm == b:
			_confirm = null
			get_tree().paused = false
			act.call()
		else:
			_confirm = b
			b.text = ask)
	b.focus_exited.connect(func():
		if _confirm == b:
			_confirm = null
		b.text = label)


func _slider(parent: Control, text: String, value: float, act: Callable) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)
	var l := Label.new()
	l.text = text
	l.custom_minimum_size.x = 150
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value_changed.connect(act)
	row.add_child(s)
	return s


func _check(parent: Control, text: String, act: Callable) -> CheckButton:
	var c := CheckButton.new()
	c.text = text
	c.toggled.connect(act)
	parent.add_child(c)
	return c


func _refresh() -> void:
	_speed_button.text = "Battle speed:  %s" % ("normal" if is_equal_approx(BattleStage.speed, 1.0) else "x%s" % String.num(BattleStage.speed, 1))
	_quality_button.text = "Graphics:  %s" % Board3D.QUALITY_NAMES[Board3D.quality]
	_shake_button.set_pressed_no_signal(not HitFeedback.reduce_shake)
	_flash_button.set_pressed_no_signal(not HitFeedback.reduce_flash)


func is_open() -> bool:
	return visible


func open() -> void:
	if visible:
		return
	_confirm = null
	_refresh()
	visible = true
	# the sheet unfolds from its top edge and the page's rows come in one after another
	panel.pivot_offset = Vector2(panel.size.x / 2.0, 0.0)
	panel.scale = Vector2(1.0, 0.05)
	panel.modulate.a = 0.0
	var tw := panel.create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(panel, "scale", Vector2.ONE, 0.5)
	tw.tween_property(panel, "modulate:a", 1.0, 0.18)
	get_tree().paused = true
	resume_button.grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	get_tree().paused = false
	resumed.emit()


func _unhandled_input(e: InputEvent) -> void:
	if not visible:
		return
	if (e is InputEventKey and e.pressed and not e.echo and e.keycode in [KEY_ESCAPE, KEY_P]) \
			or (e is InputEventJoypadButton and e.pressed and e.button_index in [JOY_BUTTON_B, JOY_BUTTON_RIGHT_STICK]):
		get_viewport().set_input_as_handled()
		MenuSounds.back(self)
		close()


func _exit_tree() -> void:
	if visible and get_tree() != null:
		get_tree().paused = false  # never leave the game frozen behind a menu that is gone
