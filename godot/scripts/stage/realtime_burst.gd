class_name RealtimeBurst
extends Node
## The real-time turn experiment on the battle screen (owner, Nov 27 2026; rules in RealtimeRules, design in docs/REALTIME_BATTLE_OVERHAUL.md).
## BattleStage creates one when RealtimeRules.enabled() and hands it the parts of a turn that change; everything else is the classic battle.
##
## A player unit's turn:
##   BURST   the clock (RealtimeRules.burst_seconds) runs and the unit runs freely: WASD / arrows steer (in screen directions), a click on a
##           glowing tile runs there, Shift dodge-rolls. Each tile entered costs stamina (Move; a climb costs more). The clock stops while the
##           Attack / Abilities / Items menus are open or a tile is being aimed. Charged spells count down and units of the other side turn to
##           track the runner; one with First Strike hits it when it steps into its threat cone (a roll slips through).
##   STILL   time or stamina has run out: the unit stays where it is; it may still act (menus are untimed), turn (Q / E) or end its turn.
##   FACING  it has acted: pick the way it faces until its next turn (a glowing tile, Q / E), then End turn (or Enter).
## Enemy turns walk in real time too, so charges tick and the party's units track them and strike first.
## The camera keeps the owner's locked view; F10 tries a gentle push-in toward the runner (off unless switched on), F9 changes the burst length.

enum Phase { NONE, BURST, STILL, FACING }

var stage: BattleStage
var battle: BattleController
var board: Board3D
var unit: BattleUnit  ## the player unit whose turn it is (null on enemy turns)
var phase := Phase.NONE
var time_left := 0.0
var stamina := 0
var stamina_max := 0
var pos := Vector2.ZERO  ## the runner on the board, in tile units (a tile's centre is cell + 0.5)
var mover: BattleUnit  ## whoever is running right now (the player unit, or an enemy walking)
var mover_pos := Vector2.ZERO
var _walk_path: Array[Vector2i] = []  ## a clicked run, tile by tile
var _roll_left := 0.0
var _roll_dir := Vector2.ZERO
var _busy := false  ## a charge landing or a First Strike is playing: everything waits
var _spent := {}  ## units that already used First Strike on this turn's runner
var _running_anim := false
var _settle_y := 0.0
var meter: BurstMeter
var _wedges := {}  ## BattleUnit -> MeshInstance3D: the front cone of a unit that is tracking
var _charge_labels := []  ## [telegraph, Label3D]
static var push_in := false
var _zoom := 1.0
var _base_fov := 0.0


func setup(s: BattleStage) -> void:
	stage = s
	battle = s.battle
	board = s.board
	battle.realtime = true
	_base_fov = board.fov
	meter = BurstMeter.new()
	s.hud.root.add_child(meter)
	meter.visible = false
	clash_ui = ClashOverlay.new()
	s.hud.root.add_child(clash_ui)
	clash_ui.setup(s)


# ---------- the turn ----------

## Every turn starts here (BattleStage.next_turn): the new unit looks where it faces; First Strikes are ready again.
func on_turn(bu: BattleUnit) -> void:
	_finish_motion()
	phase = Phase.NONE
	unit = null
	mover = null
	_spent.clear()
	_walk_path.clear()
	if bu != null:
		bu.look = Vector2.ZERO
	meter.visible = false
	_hide_wedges()


## A player unit's burst begins (from BattleStage._player_commands on a fresh turn).
func begin(bu: BattleUnit) -> void:
	unit = bu
	mover = bu
	phase = Phase.BURST
	time_left = RealtimeRules.burst_seconds
	stamina = battle.move_budget(bu)
	stamina_max = maxi(stamina, 1)
	pos = Vector2(bu.cell) + Vector2(0.5, 0.5)
	mover_pos = pos
	_settle_y = board.top_point(bu.cell.x, bu.cell.y).y
	meter.visible = true
	if stamina <= 0:
		phase = Phase.STILL


## Whether this turn is run by the burst (a player unit's turn in a real-time battle).
func owns(bu: BattleUnit) -> bool:
	return bu != null and bu == unit and phase != Phase.NONE


## BattleStage._player_commands asks: sets up the board for the moment of the turn. Returns true when it did (the stage then shows the commands).
func commands(bu: BattleUnit) -> bool:
	if bu.team != 0 or bu.is_unruly():
		return false
	if unit != bu:
		begin(bu)
	stage.highlights.clear_all()
	stage.action = null
	if battle.acted and battle.walk_budget >= 0 and not battle.moved and time_left > 0.0:
		phase = Phase.BURST  # Quick Jab: the run goes on with what the stamina had left
		stamina = battle.move_budget(bu)
	elif battle.acted:
		phase = Phase.FACING
	if phase == Phase.BURST and (stamina <= 0 or time_left <= 0.0):
		phase = Phase.STILL
	match phase:
		Phase.BURST:
			_show_reach()
			stage._set_mode(BattleStage.Mode.MOVE)
			stage.hud.say("%s: run! WASD / arrows or click a tile · Shift rolls · the clock stops in menus." % bu.data.display_name)
		Phase.STILL:
			stage._set_mode(BattleStage.Mode.IDLE)
			stage._show_facing()
		Phase.FACING:
			stage._set_mode(BattleStage.Mode.IDLE)
			_show_lock()
	return true


func _show_reach() -> void:
	if unit == null:
		return
	var came := _reach()
	stage.highlights.show_cells(TileHighlights.Kind.MOVE, came.keys().filter(func(c): return c != unit.cell))


## Every tile the runner can reach with the stamina it has, paid the way a run pays (terrain cost, a climb VAULT_COST more; free tiles only):
## tile -> the tile it is reached from.
func _reach() -> Dictionary:
	var g := stage.grid
	var jump := unit.stat(StatModifier.Stat.JUMP)
	var best := {unit.cell: 0}
	var came := {unit.cell: unit.cell}
	var open: Array[Vector2i] = [unit.cell]
	while not open.is_empty():
		var bi := 0
		for i in open.size():
			if best[open[i]] < best[open[bi]]:
				bi = i
		var c: Vector2i = open[bi]
		open.remove_at(bi)
		for n in g.neighbors4(c):
			if g.is_occupied(n):
				continue
			var sc := g.step_cost(c, n, jump)
			if sc < 0:
				continue
			var nc: int = best[c] + sc + (RealtimeRules.VAULT_COST if g.height(n) - g.height(c) >= 1.0 else 0)
			if nc > stamina or (best.has(n) and best[n] <= nc):
				continue
			best[n] = nc
			came[n] = c
			if not open.has(n):
				open.append(n)
	return came


## After acting: the four tiles round the unit; the one it faces brighter.
func _show_lock() -> void:
	var cells: Array[Vector2i] = []
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if stage.grid.in_bounds(unit.cell + d):
			cells.append(unit.cell + d)
	stage.highlights.show_cells(TileHighlights.Kind.FACE, cells)
	stage.highlights.show_cells(TileHighlights.Kind.AIM, [unit.cell + unit.facing] if stage.grid.in_bounds(unit.cell + unit.facing) else [])
	stage.hud.say("Facing: click a glowing tile or press Q / E, then End turn (Enter). %s guards that way until its next turn." % unit.data.display_name)


## Q / E while facing after the action. Returns true when it was handled here.
func turn(step: int) -> bool:
	if phase != Phase.FACING or unit == null:
		return false
	var i := BattleStage.TURN_ORDER.find(unit.facing)
	return _lock(BattleStage.TURN_ORDER[posmod((i if i >= 0 else 0) + step, 4)])


func _lock(dir: Vector2i) -> bool:
	if not battle.lock_facing(unit, dir):
		return false
	var v: UnitView3D = stage.views.get(unit)
	if v:
		v.face(board.screen_dir(unit.facing, unit.cell))
	stage.highlights.clear(TileHighlights.Kind.AIM)
	stage.highlights.show_cells(TileHighlights.Kind.AIM, [unit.cell + unit.facing] if stage.grid.in_bounds(unit.cell + unit.facing) else [])
	stage.hud.card.show_unit(unit)
	return true


## A tap on the board while the burst owns the turn. Returns true when it was handled here.
func tap(c: Vector2i) -> bool:
	if unit == null or battle.current != unit:
		return false
	if phase == Phase.FACING:
		if c != unit.cell and stage.highlights.shown(TileHighlights.Kind.FACE).has(c):
			return _lock(c - unit.cell)
		return false
	if phase != Phase.BURST or stage.mode != BattleStage.Mode.MOVE or not _clock_free():
		return false
	if c == unit.cell or not stage.highlights.shown(TileHighlights.Kind.MOVE).has(c):
		return false
	var came := _reach()
	if not came.has(c):
		return false
	_walk_path.clear()
	var at := c
	while at != unit.cell:
		_walk_path.push_front(at)
		at = came[at]
	return true


## The turn ends (BattleStage.end_turn): the runner settles on its tile, the meter goes.
func finish() -> void:
	_finish_motion()
	phase = Phase.NONE
	meter.visible = false
	_hide_wedges()


# ---------- every frame ----------

## The clock runs only while the unit is free to move: no menu, no aim, nothing playing.
func _clock_free() -> bool:
	return not _busy and stage.mode == BattleStage.Mode.MOVE and stage.action == null \
		and stage.hud.palette.state == CommandPalette.State.COMMANDS


func _process(delta: float) -> void:
	if stage == null or stage.mode == BattleStage.Mode.OVER:
		if meter:
			meter.visible = false
		_hide_wedges()
		_sync_charges()
		return
	_sync_charges()
	_camera(delta)
	var running := phase == Phase.BURST and unit != null and battle.current == unit and _clock_free()
	if running:
		time_left = maxf(0.0, time_left - delta)
		_tick_charges(delta)
		_steer(delta)
		_track(unit, pos, delta)
		_show_wedges(unit)
		if time_left <= 0.0:
			_stop("Time!")
		elif stamina <= 0 and _walk_path.is_empty() and _roll_left <= 0.0 and _near_centre():
			_stop("Out of stamina!")
	elif phase == Phase.BURST:
		_idle_anim()
	if meter.visible and unit != null:
		meter.show_state(time_left, RealtimeRules.burst_seconds, stamina, stamina_max, phase == Phase.BURST and not _clock_free() and not _busy,
			["", "RUN", "STAND", "FACE"][phase])


func _near_centre() -> bool:
	return pos.distance_to(Vector2(unit.cell) + Vector2(0.5, 0.5)) < 0.08


## The run ends early (time or stamina): the unit settles on its tile and may still act.
func _stop(why: String) -> void:
	_walk_path.clear()
	_roll_left = 0.0
	_finish_motion()
	phase = Phase.STILL
	stage.hud.say("%s %s stops here: act, turn (Q / E) or end the turn." % [why, unit.data.display_name])
	if stage.animate:
		stage.hud.callouts.callout(why.to_upper().trim_suffix("!"), HudStyle.GOLD, 40)
	stage._player_commands()


func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo):
		return
	match e.keycode:
		KEY_SHIFT:  # not Space: Space presses whichever command button has focus
			if _roll():
				get_viewport().set_input_as_handled()
		KEY_ENTER, KEY_KP_ENTER:
			if phase in [Phase.FACING, Phase.STILL] and unit != null and battle.current == unit and stage.mode == BattleStage.Mode.IDLE:
				get_viewport().set_input_as_handled()
				stage.end_turn()
		KEY_F9:
			var s := RealtimeRules.cycle_burst()
			stage.hud.say("Turn length: %d seconds (F9 changes it; from the next turn)." % int(s))
			get_viewport().set_input_as_handled()
		KEY_F10:
			push_in = not push_in
			stage.hud.say("Push-in camera %s (F10)." % ("on: the view leans toward the runner" if push_in else "off: the locked view"))
			get_viewport().set_input_as_handled()


# ---------- running ----------

var pad_stick := Vector2.ZERO  ## the controller's left stick while it runs the unit (set by BattlePad every frame)


## WASD / arrows (or the left stick) in screen directions, a clicked path, or a roll.
func _steer(delta: float) -> void:
	var spt := RealtimeRules.seconds_per_tile(unit)
	var dir := Vector2.ZERO
	var dist := delta / spt
	var rolling := _roll_left > 0.0
	if rolling:
		_roll_left -= delta
		dir = _roll_dir
		dist = delta * RealtimeRules.ROLL_TILES / RealtimeRules.ROLL_SECONDS
	else:
		var s := Vector2.ZERO
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			s.x -= 1
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			s.x += 1
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			s.y -= 1
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			s.y += 1
		if s == Vector2.ZERO and pad_stick != Vector2.ZERO:
			s = pad_stick  # a controller's left stick (BattlePad), in screen directions too
		if s != Vector2.ZERO:
			_walk_path.clear()
			dir = _board_dir(s.normalized())
		elif not _walk_path.is_empty():
			var goal := Vector2(_walk_path[0]) + Vector2(0.5, 0.5)
			if unit.cell == _walk_path[0] and pos.distance_to(goal) <= dist:
				pos = goal
				_walk_path.remove_at(0)
				dir = Vector2.ZERO
			else:
				dir = (goal - pos).normalized()
				dist = minf(dist, pos.distance_to(goal))
		elif stamina <= 0 or not _near_centre():
			var centre := Vector2(unit.cell) + Vector2(0.5, 0.5)  # with nothing pressed, a unit out of stamina drifts to its tile's centre
			if stamina <= 0 and pos.distance_to(centre) > 0.01:
				dir = (centre - pos).normalized()
				dist = minf(dist, pos.distance_to(centre))
	if dir == Vector2.ZERO:
		_idle_anim()
		_place_view()
		return
	var before := unit.cell
	_advance(dir, dist, rolling)
	if unit.cell == before and not _walk_path.is_empty() and pos.distance_to(Vector2(_walk_path[0]) + Vector2(0.5, 0.5)) > 1.2:
		_walk_path.clear()  # the way is shut (someone stepped in): stop
	_run_anim(dir)
	_place_view()


## Moves the runner `dist` tiles along `dir` (board), crossing into the next tile only where the rules allow (a tile at a time, x then y), and
## sliding along walls.
func _advance(dir: Vector2, dist: float, rolling: bool) -> void:
	var want := pos + dir * dist
	for axis in [0, 1]:
		var cell := unit.cell
		var v: float = want[axis]
		var lo := float(cell[axis])
		if v >= lo and v < lo + 1.0:  # still on its tile: the tile under its feet is floor(pos), with no margin (a margin made it pay twice at an edge)
			pos[axis] = v
			continue
		var step := Vector2i.ZERO
		step[axis] = 1 if v >= lo + 1.0 else -1
		var to := cell + step
		if _enter(to, rolling):
			pos[axis] = clampf(v, float(to[axis]) + 0.001, float(to[axis]) + 0.999)
		else:
			pos[axis] = clampf(v, lo + 0.02, lo + 0.98)  # a wall: it slides along it
	mover_pos = pos


## Whether the runner may step onto `to` now, and if so it does (pays the stamina, triggers First Strike).
func _enter(to: Vector2i, rolling: bool) -> bool:
	var g := stage.grid
	if not g.in_bounds(to) or g.is_occupied(to):
		return false
	var sc := g.step_cost(unit.cell, to, unit.stat(StatModifier.Stat.JUMP))
	if sc < 0:
		return false
	var climb := g.height(to) - g.height(unit.cell) >= 1.0
	var cost := (0 if rolling else sc) + (RealtimeRules.VAULT_COST if climb else 0)
	if cost > stamina:
		return false
	if not battle.run_step(unit, to):
		return false
	stamina -= cost
	stage.focus_cell(to)
	if stage.animate:
		CombatAudio.play(stage, "step", randf_range(0.85, 1.15), -2.0)
		if climb:
			var v: UnitView3D = stage.views.get(unit)
			if v:
				v.spawn_fx("smoke", v.position + Vector3(0, 0.05, 0), 0.4)
	stage.highlights.clear(TileHighlights.Kind.MOVE)
	_show_reach()
	if not rolling:
		_first_strikes(unit, to)
	return true


## Shift: a dodge-roll of ROLL_TILES the way the unit is going (or facing), for ROLL_COST stamina. It slips through threat cones.
func _roll() -> bool:
	if phase != Phase.BURST or unit == null or battle.current != unit or not _clock_free() or _roll_left > 0.0 or stamina < RealtimeRules.ROLL_COST or battle.is_charging(unit):
		return false
	var d := _last_dir if _last_dir != Vector2.ZERO else Vector2(unit.facing)
	stamina -= RealtimeRules.ROLL_COST
	_roll_dir = d.normalized()
	_roll_left = RealtimeRules.ROLL_SECONDS
	_walk_path.clear()
	var v: UnitView3D = stage.views.get(unit)
	if v and stage.animate:
		v.afterimages(RealtimeRules.ROLL_SECONDS + 0.1, Color(0.6, 0.85, 1.0, 0.5))
		CombatAudio.play(stage, "swing_sword", 1.4, -6.0)
	return true


var _last_dir := Vector2.ZERO


func _run_anim(dir: Vector2) -> void:
	_last_dir = dir
	var v: UnitView3D = stage.views.get(unit)
	if v == null:
		return
	if not _running_anim:
		_running_anim = true
		v.play("run" if v.has_anim("run") else "walk")
	v.face(_screen_dir(dir, pos))


func _idle_anim() -> void:
	if not _running_anim:
		return
	_running_anim = false
	var v: UnitView3D = stage.views.get(unit) if unit != null else null
	if v:
		v.play("idle")


## The runner's picture follows `pos`, its height easing to the tile's (a climb hops).
func _place_view() -> void:
	var v: UnitView3D = stage.views.get(unit)
	if v == null:
		return
	var top := board.top_point(unit.cell.x, unit.cell.y).y
	_settle_y = lerpf(_settle_y, top, 0.35) if absf(_settle_y - top) > 0.01 else top
	v.position = Vector3(pos.x, _settle_y, pos.y)


## The runner comes to rest on its tile's centre.
func _finish_motion() -> void:
	if unit == null or not stage.views.has(unit) or not unit.on_field:
		_running_anim = false
		return
	_idle_anim()
	var v: UnitView3D = stage.views[unit]
	var to := board.top_point(unit.cell.x, unit.cell.y)
	pos = Vector2(unit.cell) + Vector2(0.5, 0.5)
	if stage.animate and v.position.distance_to(to) > 0.01:
		stage.create_tween().tween_property(v, "position", to, 0.12)
	else:
		v.position = to


## A screen direction (WASD) as a board direction, for the current view (the camera may be turned with Z / C).
func _board_dir(s: Vector2) -> Vector2:
	var at := unit.cell
	var sx := board.screen_dir(Vector2i(1, 0), at)
	var sy := board.screen_dir(Vector2i(0, 1), at)
	var det := sx.x * sy.y - sx.y * sy.x
	if absf(det) < 0.0001:
		return Vector2.ZERO
	var a := (s.x * sy.y - s.y * sy.x) / det
	var b := (sx.x * s.y - sx.y * s.x) / det
	return Vector2(a, b).normalized()


## A board direction as seen on screen from `at` (board tile units).
func _screen_dir(dir: Vector2, at: Vector2) -> Vector2:
	var p := Vector3(at.x, _settle_y, at.y)
	var a := board.cam.unproject_position(p)
	var b := board.cam.unproject_position(p + Vector3(dir.x, 0, dir.y))
	return (b - a).normalized()


# ---------- the other side turns to track the runner ----------

func _track(runner: BattleUnit, at: Vector2, delta: float) -> void:
	for u in battle.all_units():
		if u == runner or u.team == runner.team or not RealtimeRules.can_react(u) or battle.is_charging(u):  # a caster holds toward its spell
			continue
		var want := at - (Vector2(u.cell) + Vector2(0.5, 0.5))
		if want.length() < 0.05:
			continue
		u.look = RealtimeRules.turn_toward(RealtimeRules.look_of(u), want, RealtimeRules.turn_rate(u) * delta)
		var f := RealtimeRules.snap(u.look)
		var v: UnitView3D = stage.views.get(u)
		if f != u.facing:
			u.facing = f
			if v:
				v.face(board.screen_dir(u.facing, u.cell))
		var w: MeshInstance3D = _wedges.get(u)
		if w:
			w.rotation.y = atan2(u.look.x, u.look.y)


func _show_wedges(runner: BattleUnit) -> void:
	if not stage.animate:
		return
	for u in battle.all_units():
		var want_it := u != runner and u.team != runner.team and RealtimeRules.can_react(u)
		var w: MeshInstance3D = _wedges.get(u)
		if want_it and w == null:
			w = _wedge(Color(1.0, 0.35, 0.25, 0.30) if u.team != 0 else Color(0.35, 0.7, 1.0, 0.30))
			stage.add_child(w)
			_wedges[u] = w
		if w:
			w.visible = want_it
			if want_it:
				var look := RealtimeRules.look_of(u)
				w.position = board.top_point(u.cell.x, u.cell.y) + Vector3(0, 0.04, 0)
				w.rotation.y = atan2(look.x, look.y)


func _hide_wedges() -> void:
	for u in _wedges:
		if is_instance_valid(_wedges[u]):
			_wedges[u].visible = false


## The front cone a unit guards (FRONT_HALF_ANGLE each side, about a tile and a half long): a flat fan on the ground.
func _wedge(col: Color) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := deg_to_rad(RealtimeRules.FRONT_HALF_ANGLE)
	var n := 10
	var r := 1.45
	for i in n:
		var a0 := -half + 2.0 * half * i / n
		var a1 := -half + 2.0 * half * (i + 1) / n
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(Vector3(sin(a1) * r, 0, cos(a1) * r))
		st.add_vertex(Vector3(sin(a0) * r, 0, cos(a0) * r))
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = col
	m.no_depth_test = false
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


# ---------- First Strike ----------

## `runner` stepped onto `cell`: every unit of the other side whose threat cone covers it and that has First Strike hits it once this turn.
func _first_strikes(runner: BattleUnit, cell: Vector2i) -> void:
	var strikers := battle.first_strikers(runner, cell, _spent)
	if strikers.is_empty():
		return
	_play_strikes(runner, strikers)


func _play_strikes(runner: BattleUnit, strikers: Array[BattleUnit]) -> void:
	_busy = true
	for u in strikers:
		_spent[u] = true
		if runner.is_down():
			break
		var uv: UnitView3D = stage.views.get(u)
		if uv:
			uv.face(board.screen_dir(BattleController.dir_toward(u.cell, runner.cell), u.cell))
			uv.act("attack")
		var fu := battle.reaction_strike(u, runner, RealtimeRules.FIRST_STRIKE_PERCENT, "First Strike!")
		if fu == null:
			continue
		stage.hud.say("%s strikes first as %s comes into reach!" % [u.data.display_name, runner.data.display_name])
		if stage.animate and stage.feedback != null:
			stage.feedback.number(u, "First Strike!", "note")
			await get_tree().create_timer(0.18).timeout
			var fr := ActionResult.new()
			fr.ok = true
			fr.action = BattleAction.attack()
			fr.hits.append(fu.hit)
			stage.feedback.play_hits(u, fr, "attack", runner.cell)
			await get_tree().create_timer(0.75).timeout
		elif fu.hit.knocked_out and stage.views.has(runner):
			stage.views[runner].play("ko")
	_busy = false
	if not is_inside_tree():
		return
	if stage._check_end():
		return
	if runner.is_down() and runner == unit and battle.current == unit:
		_walk_path.clear()
		phase = Phase.NONE
		stage.end_turn()


# ---------- charged spells ----------

func _tick_charges(delta: float) -> void:
	var due := battle.tick_charges(delta)
	if not due.is_empty():
		_land(due)


func _land(due: Array) -> void:
	_busy = true
	for t in due:
		if not is_inside_tree() or stage.mode == BattleStage.Mode.OVER:
			break
		await stage.land_charge(t)
	_busy = false
	if not is_inside_tree():
		return
	if stage._check_end():
		return
	if unit != null and unit.is_down() and battle.current == unit:
		phase = Phase.NONE
		stage.end_turn()


## The countdown over each charging caster's head.
func _sync_charges() -> void:
	var live := []
	for t in battle.telegraphs:
		if t.has("time") and is_finite(float(t.time)):
			live.append(t)
	for pair in _charge_labels.duplicate():
		if not live.has(pair[0]) or not is_instance_valid(pair[1]):
			if is_instance_valid(pair[1]):
				pair[1].queue_free()
			_charge_labels.erase(pair)
	for t in live:
		var found = null
		for pair in _charge_labels:
			if pair[0] == t:
				found = pair[1]
		var v: UnitView3D = stage.views.get(t.user)
		if found == null:
			found = Label3D.new()
			found.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			found.no_depth_test = true
			found.font_size = 44
			found.outline_size = 12
			found.pixel_size = 0.006
			found.modulate = Color("#ffb070")
			found.outline_modulate = Color(0.1, 0.03, 0.0)
			stage.add_child(found)
			_charge_labels.append([t, found])
		if v:
			found.position = v.position + Vector3(0, v.head_height() + 0.55, 0)
		var name: String = t.action.display_name() if t.action != null else "Spell"
		found.text = "%s  %.1fs" % [name, maxf(0.0, float(t.time))]


# ---------- enemy turns in real time ----------

## An enemy (or an unruly unit) walks to `to` tile by tile at its running speed; the clock runs while it does (charges tick, the party tracks it,
## First Strike can stop it).
func enemy_walk(bu: BattleUnit, to: Vector2i) -> void:
	var path := battle.move_range(bu).path_to(to)
	if path.size() < 2 and (path.is_empty() or path[0] == bu.cell):
		return
	var v: UnitView3D = stage.views.get(bu)
	mover = bu
	var spt := RealtimeRules.seconds_per_tile(bu)
	if v:
		v.play("run" if v.has_anim("run") else "walk")
	for step in path:
		if step == bu.cell:
			continue
		if not is_inside_tree() or bu.is_down() or battle.current != bu or stage.mode == BattleStage.Mode.OVER:
			break
		var from := bu.cell
		if not battle.run_step(bu, step):
			break
		var a := board.top_point(from.x, from.y)
		var b := board.top_point(step.x, step.y)
		if v:
			v.face(board.screen_dir(step - from, from))
		stage.focus_cell(step)
		var t := 0.0
		while t < spt:
			await get_tree().process_frame
			if not is_inside_tree():
				return
			while _busy:
				await get_tree().process_frame
				if not is_inside_tree():
					return
			var dt := get_process_delta_time()
			t += dt
			var k := clampf(t / spt, 0.0, 1.0)
			if v:
				v.position = a.lerp(b, k) + Vector3(0, sin(k * PI) * (0.25 if b.y - a.y >= 0.3 else 0.0), 0)
			var at := Vector2(a.x, a.z).lerp(Vector2(b.x, b.z), k)
			_track(bu, at, dt)
			_show_wedges(bu)
			_tick_charges(dt)
		if stage.animate:
			CombatAudio.play(stage, "step", randf_range(0.85, 1.15), -2.0)
		_first_strikes(bu, step)
		while _busy:
			await get_tree().process_frame
			if not is_inside_tree():
				return
	if v and not bu.is_down():
		v.play("idle")
		v.position = board.top_point(bu.cell.x, bu.cell.y)
	_hide_wedges()
	mover = null


# ---------- the Clash: frontal blows between units facing each other ----------
# (owner, Nov 27 2026) Both get CLASH_SECONDS to pick a side (Left, Back, Right). The same side: the defender side- or back-steps (an afterimage where
# it stood, its facing unchanged), "Dodged!", the blow misses, and "Counter!": the defender strikes back under the same rules. It goes on until one
# fails to dodge; that blow lands. The stage (BattleStage._resolve) applies the outcome.

const CLASH_SECONDS := 2.0
const CLASH_MAX_ROUNDS := 10
var clash_ui: ClashOverlay
var clash_open := false


## The unit `bu`'s action at `at` clashes with, or null: a basic attack or physical skill on exactly one foe, the two facing each other (each in
## the other's front) and both able to react.
func clash_target(bu: BattleUnit, a: BattleAction, at: Vector2i) -> BattleUnit:
	if a == null or a.item != null or not (a.is_attack() or (a.skill != null and a.skill.is_physical())):
		return null
	var foes := battle.preview(bu, a, at).hits.filter(func(h): return not h.heal and h.target.team != bu.team)
	if foes.size() != 1:
		return null
	var t: BattleUnit = foes[0].target
	if not RealtimeRules.can_react(t) or not RealtimeRules.can_react(bu):
		return null
	if BattleController.angle_of(bu, t) != BattleController.Angle.FRONT or BattleController.angle_of(t, bu) != BattleController.Angle.FRONT:
		return null
	return t


## Plays the clash. Returns {dodged: the first blow was dodged, first_defender, last_attacker, last_defender (whose blow lands on whom)}.
func clash(attacker: BattleUnit, defender: BattleUnit) -> Dictionary:
	_busy = true
	var first := defender
	var dodged := false
	stage.focus_cell(defender.cell)  # the two in the middle of the view
	stage.hud.say("")  # no old hint over the duel
	var meter_was := meter.visible
	meter.visible = false  # nothing over the duel
	for i in CLASH_MAX_ROUNDS:
		var picks: Array = await _clash_round(attacker, defender)
		if not is_inside_tree():
			return {}
		if picks[0] != picks[1] or picks[1] == Vector2i.ZERO:  # the same board direction (forward / back, or the same side) is a dodge
			break
		dodged = true
		await _dodge(attacker, defender, picks[1])
		var tmp := attacker
		attacker = defender
		defender = tmp
		await get_tree().create_timer(0.35).timeout  # "Dodged!" rises clear first: the two words never sit on each other
		if stage.feedback != null:
			stage.feedback.number(attacker, "Counter!", "note")
		await get_tree().create_timer(0.25).timeout
	_busy = false
	meter.visible = meter_was
	return {"dodged": dodged, "first_defender": first, "last_attacker": attacker, "last_defender": defender}


## One round: the bars, both picks (the player's from the prompt, the other side at random), then both shown. Returns [attacker's, defender's].
func _clash_round(attacker: BattleUnit, defender: BattleUnit) -> Array:
	clash_open = true
	clash_ui.open(attacker, defender, CLASH_SECONDS)
	var picks := [Vector2i.ZERO, Vector2i.ZERO]  ## board directions; ZERO = no pick yet
	var mine := [Vector2i.ZERO]
	var on_pick := func(d: Vector2i): mine[0] = d
	clash_ui.picked.connect(on_pick)
	var options: Array[Vector2i] = ClashOverlay.directions(attacker, defender)
	var ai_at := [randf_range(0.35, 1.5), randf_range(0.35, 1.5)]
	var start := Time.get_ticks_msec()
	while true:
		await get_tree().process_frame
		if not is_inside_tree():
			return picks
		var t := (Time.get_ticks_msec() - start) / 1000.0  # real seconds, whatever the battle speed
		clash_ui.left_time = maxf(0.0, CLASH_SECONDS - t)
		for i in 2:
			if i == clash_ui.player_side:
				if mine[0] != Vector2i.ZERO:
					picks[i] = mine[0]
			elif picks[i] == Vector2i.ZERO and t >= ai_at[i]:
				picks[i] = options.pick_random()
				clash_ui.chosen[i] = true
		if (picks[0] != Vector2i.ZERO and picks[1] != Vector2i.ZERO) or t >= CLASH_SECONDS:
			break
	clash_ui.picked.disconnect(on_pick)
	if picks[0] == Vector2i.ZERO:
		picks[0] = options.pick_random()  # an attacker who did not choose swings anywhere; a defender who did not choose is hit
	clash_ui.reveal = picks.duplicate()
	clash_ui.left_time = 0.0
	await get_tree().create_timer(0.4, true, false, true).timeout
	clash_ui.close()
	clash_open = false
	return picks


## The attacker swings; the defender steps `side` (sideways or back) and returns, leaving an afterimage, its facing unchanged; "Dodged!".
func _dodge(attacker: BattleUnit, defender: BattleUnit, dir: Vector2i) -> void:
	var av: UnitView3D = stage.views.get(attacker)
	var dv: UnitView3D = stage.views.get(defender)
	if av:
		av.face(board.screen_dir(BattleController.dir_toward(attacker.cell, defender.cell), attacker.cell))
		av.act("attack")
	if stage.animate:
		CombatAudio.play(stage, "swing_sword", 1.05)
	var d := Vector2(dir)  # the way it picked: back, away from the attacker, or to a side
	if stage.feedback != null:
		stage.feedback.number(defender, "Dodged!", "note")
	if dv == null or not stage.animate:
		return
	var base := board.top_point(defender.cell.x, defender.cell.y)
	dv.afterimages(0.5, Color(0.7, 0.9, 1.0, 0.55))
	var tw := stage.create_tween()
	tw.tween_property(dv, "position", base + Vector3(d.x, 0, d.y) * 0.55, 0.09)
	tw.tween_interval(0.22)
	tw.tween_property(dv, "position", base, 0.16)
	await tw.finished


# ---------- the optional push-in (F10) ----------

func _camera(delta: float) -> void:
	if board == null or board.cam == null:
		return
	var want := 0.84 if push_in and phase == Phase.BURST and unit != null else 1.0
	if absf(_zoom - want) < 0.002 and want == 1.0:
		return
	_zoom = move_toward(_zoom, want, delta * 0.5)
	board.fov = _base_fov * _zoom
	stage.frame_board()
	if _zoom < 0.999 and unit != null:
		var view := stage.get_viewport().get_visible_rect().size
		var p := board.cam.unproject_position(Vector3(pos.x, _settle_y, pos.y))
		var c := BattleStage.free_rect(view).get_center()
		var px := view.y / (2.0 * board.distance * tan(deg_to_rad(board.fov / 2.0)))
		var lean := (1.0 - _zoom) / 0.16  # 0 .. 1 as the push-in arrives
		board.cam.h_offset += (p.x - c.x) * 0.6 * lean / px
		board.cam.v_offset -= (p.y - c.y) * 0.6 * lean / px
	elif _zoom >= 0.999:
		_zoom = 1.0
		board.fov = _base_fov
		stage.frame_board()


## The clock and stamina on screen, under the turn order.
class BurstMeter:
	extends Control
	var _time := 0.0
	var _time_max := 6.0
	var _stam := 0
	var _stam_max := 1
	var _paused := false
	var _tag := ""

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(560, 70)
		size = custom_minimum_size
		set_anchors_preset(Control.PRESET_CENTER_TOP)
		position = Vector2(-280, BattleHud.TOP_BAND + 4)

	func show_state(t: float, t_max: float, st: int, st_max: int, paused: bool, tag: String) -> void:
		_time = t
		_time_max = t_max
		_stam = st
		_stam_max = maxi(1, st_max)
		_paused = paused
		_tag = tag
		position.x = (get_parent().size.x - size.x) / 2.0 if get_parent() is Control else position.x
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		draw_rect(Rect2(Vector2.ZERO, size), HudStyle.GLASS)
		draw_rect(Rect2(Vector2.ZERO, size), HudStyle.LINE, false, 1.5)
		var f := HudStyle.font(true)
		draw_string(f, Vector2(14, 26), "TIME", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, HudStyle.MUTED)
		var bx := 110.0
		var bw := w - bx - 120
		draw_rect(Rect2(bx, 12, bw, 16), Color(0, 0, 0, 0.5))
		var k := clampf(_time / maxf(_time_max, 0.01), 0.0, 1.0)
		var col := HudStyle.GOLD if k > 0.3 else HudStyle.ENEMY
		draw_rect(Rect2(bx, 12, bw * k, 16), col)
		draw_string(f, Vector2(w - 104, 28), ("PAUSED" if _paused else "%.1f s" % _time), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, HudStyle.TEXT if not _paused else HudStyle.ICE)
		draw_string(f, Vector2(14, 58), "STAMINA", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, HudStyle.MUTED)
		var gap := 4.0
		var sw := (bw - gap * (_stam_max - 1)) / float(_stam_max)
		for i in _stam_max:
			draw_rect(Rect2(bx + i * (sw + gap), 44, sw, 16), HudStyle.HP if i < _stam else Color(0, 0, 0, 0.5))
		draw_string(f, Vector2(w - 104, 60), _tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, HudStyle.CYAN)
