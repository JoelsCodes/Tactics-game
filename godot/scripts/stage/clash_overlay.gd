class_name ClashOverlay
extends Control
## The Clash prompt (owner, Nov 27 2026; RealtimeBurst.clash): when two units facing each other trade a frontal blow, each gets a two-second
## bar over its head and picks a side: Left, Back or Right. The attacker picks where it swings, the defender where it steps; the same side is
## a dodge. The player picks with the buttons, Left / Down / Right (arrows or A / S / D), or the D-pad / left stick; the other side picks by
## itself (RealtimeBurst). Shows the bars, the prompt, then both picks.

signal picked(side: String)

const SIDES: Array[String] = ["left", "back", "right"]
const LABELS := {"left": "Left", "back": "Back", "right": "Right"}

var stage: BattleStage
var units: Array = []  ## [attacker, defender]
var left_time := 0.0
var total := 2.0
var chosen := [false, false]  ## each side has picked
var reveal := ["", ""]  ## both picks, shown after the round
var player_side := -1  ## 0 the player attacks, 1 the player defends, -1 neither (two enemies)
var _panel: PanelContainer
var _title: Label
var _buttons := {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false


func setup(s: BattleStage) -> void:
	stage = s
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var box := StyleBoxFlat.new()
	box.bg_color = HudStyle.GLASS
	box.border_color = HudStyle.GOLD
	box.set_border_width_all(2)
	box.set_corner_radius_all(6)
	box.content_margin_left = 22
	box.content_margin_right = 22
	box.content_margin_top = 12
	box.content_margin_bottom = 14
	_panel.add_theme_stylebox_override("panel", box)
	add_child(_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	_panel.add_child(col)
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_override("font", HudStyle.font(true, true))
	_title.add_theme_font_size_override("font_size", 30)
	_title.add_theme_color_override("font_color", HudStyle.GOLD)
	col.add_child(_title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(row)
	for side in SIDES:
		var b := Button.new()
		b.text = {"left": "◀  Left", "back": "▼  Back", "right": "Right  ▶"}[side]
		b.custom_minimum_size = Vector2(150, 48)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(choose.bind(side))
		row.add_child(b)
		_buttons[side] = b


## Starts a round: bars over both, the prompt if the player is in it.
func open(attacker: BattleUnit, defender: BattleUnit, secs: float) -> void:
	units = [attacker, defender]
	total = secs
	left_time = secs
	chosen = [false, false]
	reveal = ["", ""]
	player_side = 0 if attacker.team == 0 and not attacker.is_unruly() else (1 if defender.team == 0 and not defender.is_unruly() else -1)
	_title.text = ("CLASH! Pick where %s strikes" % attacker.data.display_name) if player_side == 0 else ("CLASH! Pick where %s steps" % defender.data.display_name)
	_panel.visible = player_side >= 0
	for side in _buttons:
		_buttons[side].disabled = false
	visible = true
	_layout()


func close() -> void:
	visible = false


## The player's pick (a button, a key, the pad). Once a round.
func choose(side: String) -> void:
	if not visible or player_side < 0 or chosen[player_side]:
		return
	chosen[player_side] = true
	for s in _buttons:
		_buttons[s].disabled = s != side
	CombatAudio.play(stage, "menu_confirm", 1.0, -4.0)
	picked.emit(side)


func _input(e: InputEvent) -> void:
	if not visible or player_side < 0 or chosen[player_side]:
		return
	if e is InputEventKey and e.pressed and not e.echo:
		var side := ""
		match e.keycode:
			KEY_LEFT, KEY_A:
				side = "left"
			KEY_DOWN, KEY_S:
				side = "back"
			KEY_RIGHT, KEY_D:
				side = "right"
		if side != "":
			choose(side)
			get_viewport().set_input_as_handled()
	elif e is InputEventJoypadButton and e.pressed:
		var side2 := ""
		match e.button_index:
			JOY_BUTTON_DPAD_LEFT:
				side2 = "left"
			JOY_BUTTON_DPAD_DOWN:
				side2 = "back"
			JOY_BUTTON_DPAD_RIGHT:
				side2 = "right"
		if side2 != "":
			choose(side2)
		get_viewport().set_input_as_handled()  # nothing else on the pad while a clash is open
	elif e is InputEventJoypadMotion and (e.axis == JOY_AXIS_LEFT_X or e.axis == JOY_AXIS_LEFT_Y) and absf(e.axis_value) > 0.7:
		var side3 := "back" if e.axis == JOY_AXIS_LEFT_Y and e.axis_value > 0 else ("left" if e.axis == JOY_AXIS_LEFT_X and e.axis_value < 0 else ("right" if e.axis == JOY_AXIS_LEFT_X else ""))
		if side3 != "":
			choose(side3)
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if visible:
		_layout()
		queue_redraw()


func _layout() -> void:
	if _panel == null:
		return
	var view := get_viewport_rect().size
	_panel.reset_size()
	_panel.position = Vector2((view.x - _panel.size.x) / 2.0, view.y * 0.30)


## The bars over the two units' heads (time left, and READY once picked; then both picks).
func _draw() -> void:
	if stage == null or units.is_empty():
		return
	var f := HudStyle.font(true)
	var w := 120.0
	var at: Array[Vector2] = []
	for i in 2:
		var v: UnitView3D = stage.views.get(units[i])
		at.append(stage.board.cam.unproject_position(v.position + Vector3(0, v.head_height() + 0.35, 0)) if v != null and is_instance_valid(v) else Vector2(-9999, -9999))
	# two units side by side on screen: their bars are pushed apart so neither covers the other (and stacked when one is above the other)
	var gap := at[1] - at[0]
	if absf(gap.x) < w + 10.0 and absf(gap.y) < 44.0:
		var push := (w + 10.0 - absf(gap.x)) / 2.0
		var sgn := 1.0 if gap.x >= 0.0 else -1.0
		at[0].x -= push * sgn
		at[1].x += push * sgn
	for i in 2:
		var p: Vector2 = at[i]
		if p.x < -9000:
			continue
		p.y = maxf(p.y, 60.0)
		var r := Rect2(p.x - w / 2.0, p.y - 26.0, w, 12.0)
		draw_rect(r.grow(2), Color(0, 0, 0, 0.7))
		var k := clampf(left_time / maxf(total, 0.01), 0.0, 1.0)
		draw_rect(Rect2(r.position, Vector2(w * k, r.size.y)), HudStyle.GOLD if k > 0.35 else HudStyle.ENEMY)
		var tag := ("ATTACK" if i == 0 else "DODGE")
		if reveal[i] != "":
			tag = LABELS[reveal[i]].to_upper()
		elif chosen[i]:
			tag = "READY"
		draw_string(f, Vector2(r.position.x, r.position.y - 6), tag, HORIZONTAL_ALIGNMENT_CENTER, w, 18, HudStyle.TEXT if reveal[i] == "" else HudStyle.GOLD)
