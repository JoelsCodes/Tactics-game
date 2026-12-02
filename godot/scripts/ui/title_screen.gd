class_name TitleScreen
extends Cutscene3D
## The game's front door (the Dec 2026 polish pass): Terrace Haven drifting live behind the title, and Continue (the newest save), New Game and
## Quit. Both ways in start at the base. A new game asks again first when a save already exists.

const BASE_SCENE := "res://scenes/base_area.tscn"
const DRIFT_SECONDS := 46.0  ## one slow sweep across the village and back

@export var go_on := true  ## false in the checks: record the choice instead of changing scene
var last_choice := ""  ## "continue" / "new" / "quit"
var buttons: Array[Button] = []
var new_button: Button
var _t := 0.0
var _asked_new := false


func _ready() -> void:
	MenuSounds.wire(self)  # cursor, confirm and back sounds for every button and list in it
	setup_scene(BaseArea.map_path(BaseArea.current_stage()))
	_build_menu()
	_drift(0.0)
	fade.modulate.a = 1.0
	fade_to(0.0, 2.0)
	var music := BattleMusic.new()
	add_child(music)
	if go_on:
		music.play("winners_losers", true, "", 2.5)


func _process(delta: float) -> void:
	_t += delta
	_drift(_t)


## The camera sweeps slowly from the old house and the gate to the garden and the old tree.
func _drift(t: float) -> void:
	if board == null or board.cam == null:
		return
	var k := 0.5 - 0.5 * cos(TAU * t / DRIFT_SECONDS)
	var at := Vector3(lerpf(5.5, 11.0, k), 0.9 + 0.7 * k, lerpf(4.0, 12.5, k))
	var view := get_viewport().get_visible_rect().size
	board.follow(at, Rect2(Vector2.ZERO, view), view)


## The title keeps its own drifting camera.
func _lock_camera() -> void:
	_drift(_t)


static func has_save() -> bool:
	return SaveSystem.newest_slot() != ""


func _build_menu() -> void:
	var ui := CanvasLayer.new()
	ui.layer = 6
	add_child(ui)
	var shade := TextureRect.new()  # a soft dark band down the left, so the words read over any part of the village
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	g.colors = PackedColorArray([Color(0.02, 0.03, 0.06, 0.88), Color(0.02, 0.03, 0.06, 0.55), Color(0.02, 0.03, 0.06, 0.0)])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 512
	gt.height = 8
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	shade.offset_right = 1050
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(shade)
	var col := VBoxContainer.new()
	col.theme = HudStyle.hud_theme()
	col.add_theme_constant_override("separation", 14)
	col.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	col.grow_vertical = Control.GROW_DIRECTION_BOTH
	col.offset_left = 130
	ui.add_child(col)
	# the title: its letters rise out of a blur one after another (Dec 2026 menu redesign)
	var title := HBoxContainer.new()
	title.add_theme_constant_override("separation", 6)
	col.add_child(title)
	var word := "HOLLOWMARK"
	for i in word.length():
		var ch := Label.new()
		ch.text = word[i]
		ch.add_theme_font_override("font", HudStyle.font(true, true))
		ch.add_theme_font_size_override("font_size", 112)
		ch.add_theme_color_override("font_color", Color("#f1e7cf"))
		ch.add_theme_color_override("font_outline_color", Color(0.03, 0.04, 0.08, 0.9))
		ch.add_theme_constant_override("outline_size", 16)
		ch.modulate.a = 0.0
		title.add_child(ch)
		ch.create_tween().tween_property(ch, "modulate:a", 1.0, 0.9).set_delay(0.5 + i * 0.07).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var sub := Label.new()
	sub.text = "A   T A C T I C S   C H R O N I C L E"
	sub.add_theme_font_override("font", HudStyle.font(false, true))
	sub.add_theme_font_size_override("font_size", 24)
	sub.add_theme_color_override("font_color", Color(MenuKit.GOLD_BRIGHT, 0.7))
	sub.modulate.a = 0.0
	col.add_child(sub)
	sub.create_tween().tween_property(sub, "modulate:a", 1.0, 1.2).set_delay(1.4)
	var gap := Control.new()
	gap.custom_minimum_size.y = 48
	col.add_child(gap)
	# the choices on a parchment card that slides in, a wax seal beside the one chosen
	var card := MenuKit.frame(false, 28)
	card[0].size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	card[0].custom_minimum_size.x = 460
	card[1].add_theme_constant_override("separation", 6)
	col.add_child(card[0])
	var marker := TitleSeal.new()
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card[0].add_child(marker, false, Node.INTERNAL_MODE_BACK)
	if has_save():
		_choice(card[1], "Continue", _continue)
	new_button = _choice(card[1], "New Game", _new_game)
	_choice(card[1], "Quit", _quit)
	for b in buttons:
		b.focus_entered.connect(func(): marker.go_to(b))
	card[0].modulate.a = 0.0
	var tw: Tween = (card[0] as Control).create_tween().set_parallel(true).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(card[0], "modulate:a", 1.0, 0.8).set_delay(1.3)
	buttons[0].grab_focus.call_deferred()


func _choice(parent: Control, text: String, act: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(380, 56)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	for st in ["normal", "hover", "focus", "pressed", "disabled"]:
		b.add_theme_stylebox_override(st, MenuKit.paper_button_box(st))
	b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	b.add_theme_constant_override("h_separation", 0)
	b.add_theme_font_override("font", HudStyle.font(true, true))
	b.add_theme_font_size_override("font_size", 28)
	b.pressed.connect(act)
	b.mouse_entered.connect(b.grab_focus)
	parent.add_child(b)
	buttons.append(b)
	return b


func _continue() -> void:
	last_choice = "continue"
	GameSession.game = null
	if go_on:
		GameSession.current()  # the newest save
	_leave()


func _new_game() -> void:
	if has_save() and not _asked_new:
		_asked_new = true
		new_button.text = "Start over?  Press again"
		return
	last_choice = "new"
	GameSession.game = NewGame.make()
	_leave()


func _quit() -> void:
	last_choice = "quit"
	if go_on:
		get_tree().quit()


func _leave() -> void:
	if not go_on:
		return
	for b in buttons:
		b.disabled = true
	await fade_to(1.0, 0.8)
	get_tree().change_scene_to_file(BASE_SCENE)


## The wax seal beside the chosen line of the title's card: it glides from one to the next on a spring.
class TitleSeal extends Control:
	var _y := -1.0
	var _to := 0.0
	var _v := 0.0

	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func go_to(b: Control) -> void:
		_to = b.position.y + b.get_parent().position.y + b.size.y / 2.0
		if _y < 0.0:
			_y = _to

	func _process(delta: float) -> void:
		var dt := minf(delta, 1.0 / 30.0)
		_v += (_to - _y) * 220.0 * dt
		_v *= exp(-22.0 * dt)
		_y += _v * dt
		queue_redraw()

	func _draw() -> void:
		if _y >= 0.0:
			MenuKit.draw_seal(self, Vector2(-16, _y), 17.0, Color("#8a3b2e"), 1.0, "H")
