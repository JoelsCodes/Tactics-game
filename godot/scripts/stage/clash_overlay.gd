class_name ClashOverlay
extends Control
## The Clash prompt (owner, Nov 27 2026; RealtimeBurst.clash), kept small and quick: three glass arrows on the ground round each of the two
## units (like the end-of-turn facing arrows in Final Fantasy Tactics), a small CLASH over each head and a thin two-second bar under it.
## The attacker's arrows point forward (at the defender), left and right; the defender's back (away from the attacker), left and right. Picks
## are board directions: the same direction is a dodge (the attacker's forward is the defender's back; the two face each other, so the
## attacker's left is the defender's right). The player picks with one press: arrows / WASD (screen directions), the D-pad or left stick, or a
## click on an arrow; the other side picks by itself (RealtimeBurst).

signal picked(dir: Vector2i)

var stage: BattleStage
var units: Array = []  ## [attacker, defender]
var dirs: Array[Vector2i] = []  ## the three board directions both choose from: forward (attacker -> defender) and the two sides
var left_time := 0.0
var total := 2.0
var chosen := [false, false]
var reveal := [Vector2i.ZERO, Vector2i.ZERO]  ## both picks once the round is over
var player_side := -1  ## 0 the player attacks, 1 the player defends, -1 neither
var _mine := Vector2i.ZERO
var _arrows := [{}, {}]  ## per unit: dir -> MeshInstance3D
var _words: Array[Label3D] = []
const GLASS := Color(0.78, 0.9, 1.0, 0.38)
const LIT := Color(1.0, 0.86, 0.45, 0.95)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false


func setup(s: BattleStage) -> void:
	stage = s


## Starts a round: arrows, words and bars round both.
func open(attacker: BattleUnit, defender: BattleUnit, secs: float) -> void:
	close()
	units = [attacker, defender]
	total = secs
	left_time = secs
	chosen = [false, false]
	reveal = [Vector2i.ZERO, Vector2i.ZERO]
	_mine = Vector2i.ZERO
	player_side = 0 if attacker.team == 0 and not attacker.is_unruly() else (1 if defender.team == 0 and not defender.is_unruly() else -1)
	dirs = directions(attacker, defender)
	for i in 2:
		var u: BattleUnit = units[i]
		var top := stage.board.top_point(u.cell.x, u.cell.y)
		for d in dirs:
			var a := _arrow()
			a.position = top + Vector3(d.x, 0, d.y) * 0.62 + Vector3(0, 0.05, 0)
			a.rotation.y = atan2(float(d.x), float(d.y))
			stage.add_child(a)
			_arrows[i][d] = a
		var w := Label3D.new()
		w.text = "CLASH"
		w.font = HudStyle.font(true, true)
		w.font_size = 30
		w.pixel_size = 0.0042
		w.outline_size = 8
		w.modulate = Color(1.0, 0.9, 0.62, 0.95)
		w.outline_modulate = Color(0.04, 0.06, 0.12, 0.8)
		w.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		w.no_depth_test = true
		var v: UnitView3D = stage.views.get(u)
		w.position = (v.position if v else top) + Vector3(0, (v.head_height() if v else 1.6) + 0.42, 0)
		stage.add_child(w)
		_words.append(w)
	_paint()
	visible = true


## The three board directions of a clash: forward (attacker to defender) and its two sides.
static func directions(attacker: BattleUnit, defender: BattleUnit) -> Array[Vector2i]:
	var f := BattleController.dir_toward(attacker.cell, defender.cell)
	return [f, Vector2i(-f.y, f.x), Vector2i(f.y, -f.x)]


func close() -> void:
	visible = false
	for side in _arrows:
		for d in side:
			if is_instance_valid(side[d]):
				side[d].queue_free()
		side.clear()
	for w in _words:
		if is_instance_valid(w):
			w.queue_free()
	_words.clear()


## The player's pick (one press; it cannot be changed).
func choose_dir(d: Vector2i) -> void:
	if not visible or player_side < 0 or chosen[player_side] or not dirs.has(d):
		return
	chosen[player_side] = true
	_mine = d
	_paint()
	CombatAudio.play(stage, "menu_tick", 1.1, -6.0)
	picked.emit(d)


## The allowed direction nearest a screen direction (x right, y down) seen from the player's unit.
func _from_screen(s: Vector2) -> Vector2i:
	var u: BattleUnit = units[player_side]
	var best := Vector2i.ZERO
	var best_dot := 0.2
	for d in dirs:
		var dot := stage.board.screen_dir(d, u.cell).dot(s.normalized())
		if dot > best_dot:
			best_dot = dot
			best = d
	return best


func _input(e: InputEvent) -> void:
	if not visible or player_side < 0:
		return
	var s := Vector2.ZERO
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_LEFT, KEY_A:
				s = Vector2(-1, 0)
			KEY_RIGHT, KEY_D:
				s = Vector2(1, 0)
			KEY_UP, KEY_W:
				s = Vector2(0, -1)
			KEY_DOWN, KEY_S:
				s = Vector2(0, 1)
	elif e is InputEventJoypadButton and e.pressed:
		match e.button_index:
			JOY_BUTTON_DPAD_LEFT:
				s = Vector2(-1, 0)
			JOY_BUTTON_DPAD_RIGHT:
				s = Vector2(1, 0)
			JOY_BUTTON_DPAD_UP:
				s = Vector2(0, -1)
			JOY_BUTTON_DPAD_DOWN:
				s = Vector2(0, 1)
		get_viewport().set_input_as_handled()
	elif e is InputEventJoypadMotion and (e.axis == JOY_AXIS_LEFT_X or e.axis == JOY_AXIS_LEFT_Y):
		get_viewport().set_input_as_handled()
		var st := Vector2(Input.get_joy_axis(e.device, JOY_AXIS_LEFT_X), Input.get_joy_axis(e.device, JOY_AXIS_LEFT_Y))
		if st.length() > 0.7:
			s = st
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		var c := stage.board.pick(e.position)
		var u: BattleUnit = units[player_side]
		if c != TacticalGrid.NO_CELL and dirs.has(c - u.cell):
			choose_dir(c - u.cell)
		get_viewport().set_input_as_handled()
		return
	if s != Vector2.ZERO:
		var d := _from_screen(s)
		if d != Vector2i.ZERO:
			choose_dir(d)
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if visible:
		_paint()
		queue_redraw()


## Lights the arrows: the player's own pick in gold; at the reveal both picks.
func _paint() -> void:
	for i in 2:
		for d in _arrows[i]:
			var a: MeshInstance3D = _arrows[i][d]
			if not is_instance_valid(a):
				continue
			var lit: bool = (reveal[i] == d) or (i == player_side and _mine == d)
			var m := a.material_override as StandardMaterial3D
			m.albedo_color = LIT if lit else GLASS
			a.scale = Vector3.ONE * (1.15 if lit else 1.0)
			a.visible = i == player_side or reveal[i] != Vector2i.ZERO or player_side < 0


## A small glass chevron lying on the ground, pointing along +z.
func _arrow() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := [Vector3(0, 0, 0.2), Vector3(-0.18, 0, -0.06), Vector3(0, 0, 0.02), Vector3(0.18, 0, -0.06)]
	st.add_vertex(pts[0]); st.add_vertex(pts[1]); st.add_vertex(pts[2])
	st.add_vertex(pts[0]); st.add_vertex(pts[2]); st.add_vertex(pts[3])
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = true
	m.render_priority = 3
	m.albedo_color = GLASS
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## The thin time bar under each CLASH.
func _draw() -> void:
	if stage == null or units.is_empty():
		return
	var w := 64.0
	var k := clampf(left_time / maxf(total, 0.01), 0.0, 1.0)
	for i in 2:
		var v: UnitView3D = stage.views.get(units[i])
		if v == null or not is_instance_valid(v):
			continue
		var p := stage.board.cam.unproject_position(v.position + Vector3(0, v.head_height() + 0.3, 0))
		var r := Rect2(p.x - w / 2.0, p.y, w, 4.0)
		draw_rect(r.grow(1), Color(0.05, 0.07, 0.12, 0.55))
		draw_rect(Rect2(r.position, Vector2(w * k, r.size.y)), Color(1.0, 0.86, 0.45, 0.9) if not chosen[i] else Color(0.7, 0.9, 1.0, 0.9))
