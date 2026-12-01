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
	var title := Label.new()
	title.text = "HOLLOWMARK"
	title.add_theme_font_override("font", HudStyle.font(true, true))
	title.add_theme_font_size_override("font_size", 118)
	title.add_theme_color_override("font_color", Color("#f3e6c4"))
	title.add_theme_color_override("font_outline_color", Color(0.03, 0.04, 0.08, 0.95))
	title.add_theme_constant_override("outline_size", 18)
	col.add_child(title)
	var sub := Label.new()
	sub.text = "T  A  C  T  I  C  S"
	sub.add_theme_font_override("font", HudStyle.font(false, true))
	sub.add_theme_font_size_override("font_size", 38)
	sub.add_theme_color_override("font_color", MenuKit.GOLD_BRIGHT)
	col.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size.y = 56
	col.add_child(gap)
	if has_save():
		_choice(col, "Continue", _continue)
	new_button = _choice(col, "New Game", _new_game)
	_choice(col, "Quit", _quit)
	buttons[0].grab_focus.call_deferred()


func _choice(parent: Control, text: String, act: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(380, 58)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	for st in ["normal", "hover", "focus", "pressed", "disabled"]:
		b.add_theme_stylebox_override(st, MenuKit.button_box(st))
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
