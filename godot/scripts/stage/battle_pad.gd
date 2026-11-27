class_name BattlePad
extends Node
## Game controller support for the battle screen (owner, Nov 27 2026: "Could we add controller support?"). BattleStage adds one; it turns pad
## input into the same calls the mouse and keys make, so the rules never know which was used. Xbox names (Godot's JOY_BUTTON_A etc.; on a
## PlayStation pad A = Cross, B = Circle, X = Square, Y = Triangle).
##
##   Left stick       real-time turn: run (analog direction)     menus: move the selection     board: move the tile cursor
##   D-pad            menus and the tile cursor (in a real-time run the D-pad drives the menu while the stick runs)
##   A                choose the lit command / list entry; on the board: aim, then A again to confirm (or walk there, in a classic turn)
##   B                back / cancel
##   X                dodge-roll (real-time run)
##   Y                Surge (when the Momentum gauge is full)
##   LB / RB          turn the unit (Q / E); in the Abilities list: the previous / next tab
##   LT / RT          turn the camera (Z / C)
##   Start            End turn / Wait; on the results: continue
##   Back / View      the enemy threat range (T)
## After acting (or when the run is over) the stick or D-pad turns the unit; A or Start ends the turn.

const DEADZONE := 0.35  ## stick travel before it counts
const RUN_DEADZONE := 0.25
const REPEAT_FIRST := 0.32  ## a held direction repeats after this...
const REPEAT_EVERY := 0.12  ## ...and then this often

var stage: BattleStage
var device := -1  ## the pad last used (-1: none yet)
var active := false  ## the last input came from a pad (the tile cursor shows only then)
var cursor := TacticalGrid.NO_CELL
var _marker: MeshInstance3D
var _held := Vector2i.ZERO
var _repeat := 0.0
var _trig := [false, false]  ## LT, RT pressed (they are axes)
var _last_mode := -1
var _clock := 0.0
var on_board := false  ## the stick last moved the tile cursor (A acts on the tile), not the D-pad on the menu (A presses the lit command)
var _last_state := -1


func setup(s: BattleStage) -> void:
	stage = s
	_marker = _make_marker()
	s.add_child(_marker)
	_marker.visible = false


# ---------- input ----------

func _input(e: InputEvent) -> void:
	if stage == null:
		return
	if stage.rt != null and stage.rt.clash_open:  # the Clash prompt reads the pad itself (ClashOverlay)
		return
	if e is InputEventJoypadButton or (e is InputEventJoypadMotion and absf(e.axis_value) > DEADZONE):
		if not active:
			active = true
			if stage.hud != null and stage.mode != BattleStage.Mode.OVER:
				stage.hud.say("Controller: stick runs / moves · A choose · B back · X roll · LB/RB turn · LT/RT camera · Start end turn")
		device = e.device
	elif e is InputEventMouseButton or e is InputEventKey:
		active = false
	if e is InputEventJoypadButton and e.pressed:
		if _button(e.button_index):
			get_viewport().set_input_as_handled()
	elif e is InputEventJoypadButton:
		if e.button_index in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
			get_viewport().set_input_as_handled()  # the GUI never moves focus on its own: this layer does it
	elif e is InputEventJoypadMotion:
		if e.axis == JOY_AXIS_TRIGGER_LEFT or e.axis == JOY_AXIS_TRIGGER_RIGHT:
			var i := 0 if e.axis == JOY_AXIS_TRIGGER_LEFT else 1
			var down: bool = e.axis_value > 0.6
			if down and not _trig[i]:
				stage.turn_view(-1 if i == 0 else 1)
				_cursor_to_view()
			_trig[i] = down
		get_viewport().set_input_as_handled()


## One button press. Returns true when it was used.
func _button(b: int) -> bool:
	var pal := stage.hud.palette if stage.hud != null else null
	if stage.mode == BattleStage.Mode.OVER:
		if b in [JOY_BUTTON_A, JOY_BUTTON_START] and stage.hud.return_button != null and stage.hud.return_button.is_visible_in_tree():
			stage.hud.return_button.pressed.emit()
			return true
		return false
	match b:
		JOY_BUTTON_DPAD_UP:
			_nav(Vector2i(0, -1), true)
		JOY_BUTTON_DPAD_DOWN:
			_nav(Vector2i(0, 1), true)
		JOY_BUTTON_DPAD_LEFT:
			_nav(Vector2i(-1, 0), true)
		JOY_BUTTON_DPAD_RIGHT:
			_nav(Vector2i(1, 0), true)
		JOY_BUTTON_A:
			_accept()
		JOY_BUTTON_B:
			_back()
		JOY_BUTTON_X:
			if stage.rt != null:
				stage.rt._roll()
		JOY_BUTTON_Y:
			stage.toggle_surge()
		JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
			var step := -1 if b == JOY_BUTTON_LEFT_SHOULDER else 1
			if pal != null and pal.state == CommandPalette.State.LIST and pal.list_kind == "abilities":
				_next_tab(step)
			else:
				stage.turn_current(step)
		JOY_BUTTON_START:
			if _my_turn():
				stage.end_turn()
		JOY_BUTTON_BACK:
			stage.toggle_threat()
		_:
			return false
	return true


## The player's own turn, when commands can be given.
func _my_turn() -> bool:
	var bu := stage.battle.current if stage.battle != null else null
	return bu != null and bu.team == 0 and not bu.is_unruly() and stage.mode in [BattleStage.Mode.IDLE, BattleStage.Mode.MOVE, BattleStage.Mode.AIM, BattleStage.Mode.CONFIRM]


func _process(delta: float) -> void:
	if stage == null or stage.battle == null:
		return
	_clock += delta
	if device < 0:
		_marker.visible = false
		return
	var stick := Vector2(Input.get_joy_axis(device, JOY_AXIS_LEFT_X), Input.get_joy_axis(device, JOY_AXIS_LEFT_Y))
	var running := stage.rt != null and stage.rt.phase == RealtimeBurst.Phase.BURST and stage.rt._clock_free()
	if stage.rt != null:
		stage.rt.pad_stick = stick if running and stick.length() > RUN_DEADZONE else Vector2.ZERO
	# the stick as a direction for menus and the cursor (not while it is running the unit)
	var d := Vector2i.ZERO
	if not running and stick.length() > DEADZONE:
		d = Vector2i(roundi(stick.x), roundi(stick.y)) if absf(stick.x) > 0.5 and absf(stick.y) > 0.5 else (Vector2i(signi(int(signf(stick.x))), 0) if absf(stick.x) > absf(stick.y) else Vector2i(0, int(signf(stick.y))))
	if d != Vector2i.ZERO:
		if d != _held:
			_held = d
			_repeat = REPEAT_FIRST
			_nav(d, false)
		else:
			_repeat -= delta
			if _repeat <= 0.0:
				_repeat = REPEAT_EVERY
				_nav(d, false)
	else:
		_held = Vector2i.ZERO
	if stage.mode != _last_mode:
		_last_mode = stage.mode
		on_board = stage.mode == BattleStage.Mode.AIM
		if stage.mode in [BattleStage.Mode.AIM, BattleStage.Mode.MOVE]:
			_place_cursor()
	var pal := stage.hud.palette if stage.hud != null else null
	if pal != null and pal.state != _last_state:
		_last_state = pal.state
		if pal.state == CommandPalette.State.LIST and active:
			_list_step.call_deferred(1)  # a list just opened: light its first entry
	_show_marker()


# ---------- what a direction does ----------

## A direction from the D-pad (`dpad`) or the stick, in screen terms (x right, y down).
func _nav(d: Vector2i, dpad: bool) -> void:
	if not _my_turn():
		return
	var pal := stage.hud.palette
	if pal.state == CommandPalette.State.LIST:
		if d.y != 0:
			_list_step(d.y)
		elif d.x != 0 and pal.list_kind == "abilities":
			_next_tab(d.x)
		return
	var rt := stage.rt
	var bu := stage.battle.current
	match stage.mode:
		BattleStage.Mode.AIM, BattleStage.Mode.CONFIRM:
			on_board = true
			_move_cursor(d)
		BattleStage.Mode.MOVE:  # the D-pad drives the command bars; the stick runs (real time) or moves the tile cursor (classic)
			if dpad:
				if d.y != 0:
					on_board = false
					_menu_step(d.y)
			elif rt == null or not rt.owns(bu):
				on_board = true
				_move_cursor(d)
		BattleStage.Mode.IDLE:
			if _facing_moment() or not dpad:
				_face(d)
			elif d.y != 0:
				on_board = false
				_menu_step(d.y)


## After acting in a real-time turn, or idle after a walk: a direction turns the unit.
func _facing_moment() -> bool:
	var rt := stage.rt
	return rt != null and rt.phase == RealtimeBurst.Phase.FACING


## Turns the acting unit toward a screen direction (the nearest of the four board directions).
func _face(d: Vector2i) -> void:
	var bu := stage.battle.current
	var bd := board_step(stage.board, bu.cell, Vector2(d))
	if bd == Vector2i.ZERO:
		return
	var c := bu.cell + bd
	if stage.rt != null and stage.rt.tap(c):
		return
	stage.face_cell(c)


## The command bars: the next usable one up or down.
func _menu_step(dir: int) -> void:
	var menu: SteelMenu = stage.hud.palette._commands
	var list := menu.commands().filter(func(b): return menu._selectable(b))
	if list.is_empty():
		return
	var i := list.find(menu.selected)
	i = clampi(i + dir, 0, list.size() - 1) if i >= 0 else 0
	menu.select(list[i], true, true)


## The open list: the next entry that can be used.
func _list_step(dir: int) -> void:
	var pal := stage.hud.palette
	var list := pal.list_buttons.filter(func(b): return is_instance_valid(b) and b.visible and not b.disabled)
	if list.is_empty():
		return
	var now := stage.get_viewport().gui_get_focus_owner()
	var i := list.find(now)
	i = clampi(i + dir, 0, list.size() - 1) if i >= 0 else 0
	list[i].grab_focus()
	CombatAudio.play(stage, "menu_tick", 1.0, -6.0)


func _next_tab(dir: int) -> void:
	var pal := stage.hud.palette
	var keys := pal.tab_buttons.keys()
	if keys.is_empty():
		return
	var order: Array = []
	for c in pal.tabs.get_children():  # in the order they are shown
		for k in keys:
			if pal.tab_buttons[k] == c:
				order.append(k)
	var i := order.find(pal.tab)
	pal.show_tab(order[posmod(i + dir, order.size())])
	stage.get_viewport().gui_release_focus()


# ---------- A and B ----------

func _accept() -> void:
	if not _my_turn():
		return
	var pal := stage.hud.palette
	if pal.state == CommandPalette.State.LIST:
		var f := stage.get_viewport().gui_get_focus_owner()
		if f is Button and pal.list_buttons.has(f) and not f.disabled:
			f.pressed.emit()
		else:
			_list_step(1)  # nothing picked yet: light the first entry
		return
	var rt := stage.rt
	var bu := stage.battle.current
	match stage.mode:
		BattleStage.Mode.AIM, BattleStage.Mode.CONFIRM:
			if cursor != TacticalGrid.NO_CELL:
				stage.tap_cell(cursor)
			return
		BattleStage.Mode.MOVE:
			if on_board and (rt == null or not rt.owns(bu)) and cursor != TacticalGrid.NO_CELL and cursor != bu.cell \
					and stage.highlights.shown(TileHighlights.Kind.MOVE).has(cursor):
				stage.tap_cell(cursor)  # a classic turn: walk to the cursor (after moving it with the stick; the D-pad means the menu)
				return
		BattleStage.Mode.IDLE:
			if _facing_moment():
				stage.end_turn()
				return
	var menu: SteelMenu = pal._commands
	if pal.state == CommandPalette.State.COMMANDS and menu.selected != null and menu._selectable(menu.selected):
		menu.selected.pressed.emit()


func _back() -> void:
	var pal := stage.hud.palette
	if pal.state == CommandPalette.State.LIST:
		pal.back_button.pressed.emit()
		return
	if _my_turn():
		stage.cancel()


# ---------- the tile cursor ----------

## Where the cursor starts when aiming (or walking, in a classic turn): the aimed tile, else the reachable tile nearest a foe, else the unit.
func _place_cursor() -> void:
	var bu := stage.battle.current
	if bu == null:
		return
	if stage.aim != TacticalGrid.NO_CELL:
		cursor = stage.aim
		return
	var kind := TileHighlights.Kind.REACH if stage.mode == BattleStage.Mode.AIM else TileHighlights.Kind.MOVE
	var tiles := stage.highlights.shown(kind)
	var foe := stage.battle.nearest_foe(bu)
	cursor = bu.cell
	var best := 1 << 30
	for c in tiles:
		var d := (absi(c.x - foe.cell.x) + absi(c.y - foe.cell.y)) if foe != null else (absi(c.x - bu.cell.x) + absi(c.y - bu.cell.y))
		if d < best:
			best = d
			cursor = c
	if stage.mode == BattleStage.Mode.AIM and tiles.has(cursor) and active:
		stage.tap_cell(cursor)  # aims at once, so the preview shows


func _move_cursor(d: Vector2i) -> void:
	if cursor == TacticalGrid.NO_CELL:
		_place_cursor()
		if cursor == TacticalGrid.NO_CELL:
			return
	var step := board_step(stage.board, cursor, Vector2(d))
	var to := cursor + step
	if step == Vector2i.ZERO or not stage.grid.in_bounds(to):
		return
	cursor = to
	stage.focus_cell(cursor)
	CombatAudio.play(stage, "menu_tick", 1.2, -10.0)
	if stage.mode in [BattleStage.Mode.AIM, BattleStage.Mode.CONFIRM] and stage.highlights.shown(TileHighlights.Kind.REACH).has(cursor) and cursor != stage.aim:
		stage.tap_cell(cursor)  # aim there: the area and the damage show; A confirms


## After the camera turns, nothing to do for the cursor itself (it is a board tile); the stick's directions follow the new view on their own.
func _cursor_to_view() -> void:
	pass


## A screen direction (x right, y down) as the board step whose on-screen direction is closest to it, from `at`.
static func board_step(board: Board3D, at: Vector2i, s: Vector2) -> Vector2i:
	if s == Vector2.ZERO:
		return Vector2i.ZERO
	var best := Vector2i.ZERO
	var best_dot := -2.0
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var sd := board.screen_dir(d, at)
		var dot := sd.dot(s.normalized())
		if dot > best_dot:
			best_dot = dot
			best = d
	return best


func _show_marker() -> void:
	var show := active and cursor != TacticalGrid.NO_CELL and _my_turn() and (stage.mode in [BattleStage.Mode.AIM, BattleStage.Mode.CONFIRM] \
		or (stage.mode == BattleStage.Mode.MOVE and on_board and (stage.rt == null or not stage.rt.owns(stage.battle.current))))
	_marker.visible = show
	if show:
		_marker.position = stage.board.top_point(cursor.x, cursor.y) + Vector3(0, 0.07, 0)
		var m := _marker.material_override as StandardMaterial3D
		m.albedo_color.a = 0.35 + 0.2 * sin(_clock * 6.0)


## A flat gold square over a tile.
func _make_marker() -> MeshInstance3D:
	var pm := PlaneMesh.new()
	pm.size = Vector2(0.94, 0.94)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1.0, 0.85, 0.35, 0.45)
	m.no_depth_test = true
	m.render_priority = 2
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
