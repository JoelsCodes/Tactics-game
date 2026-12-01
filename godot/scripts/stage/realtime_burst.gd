class_name RealtimeBurst
extends Node
## The real-time turn experiment on the battle screen (owner, Nov 27 2026; rules in RealtimeRules, design in docs/REALTIME_BATTLE_OVERHAUL.md).
## BattleStage creates one when RealtimeRules.enabled() and hands it the parts of a turn that change; everything else is the classic battle.
##
## A player unit's turn:
##   BURST   the clock (RealtimeRules.burst_seconds) runs and the unit runs freely: WASD / arrows steer (in screen directions), a click on a
##           glowing tile runs there. Only the clock limits the run (rough ground and climbs slow it). The clock stops while the
##           Attack / Abilities / Items menus are open or a tile is being aimed. Charged spells count down and units of the other side turn to
##           track the runner.
##   STILL   time has run out: the unit stays where it is; it may still act (menus are untimed), turn (Q / E) or end its turn.
##   FACING  it has acted: pick the way it faces until its next turn (a glowing tile, Q / E), then End turn (or Enter).
##   RUSH    a confused or berserk party unit: it sprints at the nearest target by itself while the clock runs, and WASD / arrows / the left
##           stick only bend its run (RealtimeRules.nudge). It then acts by itself from where it got to (BattleStage._enemy_turn).
## Enemy turns walk in real time too, so charges tick and the party's units track them and strike first.
## The camera keeps the owner's locked view; F10 tries a gentle push-in toward the runner (off unless switched on), F9 changes the burst length.

enum Phase { NONE, BURST, STILL, FACING, RUSH }

var stage: BattleStage
var battle: BattleController
var board: Board3D
var unit: BattleUnit  ## the player unit whose turn it is (null on enemy turns)
var phase := Phase.NONE
var time_left := 0.0
var clock_full := 6.0  ## the whole clock of this turn (Haste longer, Slowed shorter): a full ring
var _bend := 0.0  ## how far the stick has bent an automatic run (radians)
var _pending := {}  ## the test keys' statuses waiting for the party unit's next turn: status -> on / off
var _drag := 1.0  ## how many times longer the tile underfoot takes (rough ground, a climb)
var _shown_reach := -1  ## the reach (in tiles) the glowing tiles were drawn for
var pos := Vector2.ZERO  ## the runner on the board, in tile units (a tile's centre is cell + 0.5)
var mover: BattleUnit  ## whoever is running right now (the player unit, or an enemy walking)
var mover_pos := Vector2.ZERO
var _walk_path: Array[Vector2i] = []  ## a clicked run, tile by tile
## Walking is locked to the grid (owner, Dec 1 2026: "make the walking more snappy to the grid"): a run goes from one tile's centre to the
## next, never stopping in between. The step under way (NO_CELL: standing on a centre):
var _step_to := TacticalGrid.NO_CELL
var _step_from := Vector2.ZERO
var _step_t := 0.0  ## how far through the step's time, 0..1
var _last_axis := 1  ## which board axis the last step used, so a diagonal stick climbs like a staircase
const SNAP_AT := 0.85  ## the share of a step's time the move takes: it lands early and sits for the rest, which reads as a snap onto the tile
const DIAGONAL := 0.38  ## a held direction leans on an axis when its share of it is at least this
var _busy := false  ## a charge landing or a Clash is playing: everything waits
var _running_anim := false
var _settle_y := 0.0
var ring: ClockRing  ## the turn clock, on the ground under the runner
var _wedges := {}  ## BattleUnit -> MeshInstance3D: the front cone of a unit that is tracking
const TICK_AT: Array[float] = [2.0, 1.2, 0.6]  ## seconds left at which the clock knocks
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
	ring = ClockRing.new()
	s.add_child(ring)
	ring.visible = false
	clash_ui = ClashOverlay.new()
	s.hud.root.add_child(clash_ui)
	clash_ui.setup(s)


# ---------- the turn ----------

## Every turn starts here (BattleStage.next_turn): the new unit looks where it faces.
func on_turn(bu: BattleUnit) -> void:
	_finish_motion()
	phase = Phase.NONE
	unit = null
	mover = null
	_walk_path.clear()
	_step_to = TacticalGrid.NO_CELL
	if bu != null:
		bu.look = Vector2.ZERO
		if bu.team == 0:
			_apply_pending(bu)
	ring.visible = false
	_hide_wedges()


## A player unit's burst begins (from BattleStage._player_commands on a fresh turn).
func begin(bu: BattleUnit) -> void:
	phase = Phase.BURST
	_start_clock(bu)
	if battle.move_budget(bu) <= 0 or time_left <= 0.0:  # rooted, or still charging
		phase = Phase.STILL
	_sync_ring()


func _start_clock(bu: BattleUnit) -> void:
	unit = bu
	mover = bu
	clock_full = RealtimeRules.clock_seconds(bu)
	time_left = maxf(0.0, clock_full - bu.slow * RealtimeRules.seconds_per_tile(bu))  # rough ground or Hamstring Cut: less of it
	_drag = 1.0
	_step_to = TacticalGrid.NO_CELL
	pos = Vector2(bu.cell) + Vector2(0.5, 0.5)
	mover_pos = pos
	_settle_y = board.top_point(bu.cell.x, bu.cell.y).y


## What to say about a clock that is not the usual length.
func clock_note() -> String:
	if is_equal_approx(clock_full, RealtimeRules.burst_seconds):
		return ""
	return " %s: %.1f s." % ["Hasted" if clock_full > RealtimeRules.burst_seconds else "Slowed", clock_full]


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
	if battle.acted and time_left > 0.0 and (battle.laying_fire(bu) or (battle.walk_budget >= 0 and not battle.moved)):
		phase = Phase.BURST  # Quick Jab or Elemental Footsteps: the run goes on with the time left
	elif battle.acted:
		phase = Phase.FACING
	if phase == Phase.BURST and (battle.move_budget(bu) <= 0 or time_left <= 0.0):
		phase = Phase.STILL
	match phase:
		Phase.BURST:
			_show_reach()
			stage._set_mode(BattleStage.Mode.MOVE)
			if battle.laying_fire(bu):
				stage.hud.say("%s's heels are burning: run to draw a wall of fire. Enemies cannot walk through it." % bu.data.display_name)
			else:
				stage.hud.say("%s: run! WASD / arrows or click a tile · the clock stops in menus.%s" % [bu.data.display_name, clock_note()])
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
	_shown_reach = _reach_limit()
	var came := _reach()
	stage.highlights.show_cells(TileHighlights.Kind.MOVE, came.keys().filter(func(c): return c != unit.cell))


## How many open-ground tiles the time left is good for (0 while the unit cannot walk).
func _reach_limit() -> int:
	if battle.move_budget(unit) <= 0:
		return 0
	return int(time_left / RealtimeRules.seconds_per_tile(unit) + 0.001)


## Every tile the runner can reach in the time left (rough ground takes longer, a climb VAULT_COST tiles' time more; free tiles only):
## tile -> the tile it is reached from.
func _reach() -> Dictionary:
	var g := stage.grid
	var jump := unit.stat(StatModifier.Stat.JUMP)
	var limit := _reach_limit()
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
			if g.is_occupied(n) or g.burns(n, unit.team):
				continue
			var sc := g.step_cost(c, n, jump)
			if sc < 0:
				continue
			var nc: int = best[c] + sc + (RealtimeRules.VAULT_COST if g.height(n) - g.height(c) >= 1.0 else 0)
			if nc > limit or (best.has(n) and best[n] <= nc):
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


## The turn ends (BattleStage.end_turn): the runner settles on its tile, the ring goes.
func finish() -> void:
	_finish_motion()
	phase = Phase.NONE
	ring.visible = false
	_hide_wedges()


# ---------- every frame ----------

## The clock runs only while the unit is free to move: no menu, no aim, nothing playing (owner, Dec 1 2026: "the clock should only
## be running as long as move is open").
func _clock_free() -> bool:
	return not _busy and stage.mode == BattleStage.Mode.MOVE and stage.action == null \
		and stage.hud.palette.state == CommandPalette.State.COMMANDS


func _process(delta: float) -> void:
	if stage == null or stage.mode == BattleStage.Mode.OVER:
		if ring:
			ring.visible = false
		_hide_wedges()
		_sync_charges()
		return
	_sync_charges()
	_camera(delta)
	_keep_up()
	var running := phase == Phase.BURST and unit != null and battle.current == unit and _clock_free()
	if running:
		var before := time_left
		time_left = maxf(0.0, time_left - delta)
		_clock_sound(before, time_left)
		_tick_charges(delta)
		_steer(delta)
		_track(unit, pos, delta)
		_show_wedges(unit)
		if time_left <= 0.0:
			_stop("Time!")
		elif _walk_path.is_empty() and _reach_limit() != _shown_reach and stage.mode == BattleStage.Mode.MOVE:
			stage.highlights.clear(TileHighlights.Kind.MOVE)
			_show_reach()  # the glowing tiles shrink as the clock runs
	elif phase == Phase.BURST:
		if _step_to != TacticalGrid.NO_CELL and not _busy and unit != null:
			_glide(delta)  # a menu opened mid-step: the step still lands on its tile (at no cost to the clock)
			_place_view()
		else:
			_idle_anim()
	_sync_ring()


## The runner's picture belongs on its unit's tile: when something else moved the unit (a walk taken back, a walk made through the board's own
## commands, a push or a swap), the runner follows it there instead of drawing it back where it was.
func _keep_up() -> void:
	if unit == null or phase == Phase.RUSH or _step_to != TacticalGrid.NO_CELL or Vector2i(floori(pos.x), floori(pos.y)) == unit.cell:
		return
	pos = Vector2(unit.cell) + Vector2(0.5, 0.5)
	mover_pos = pos
	_settle_y = board.top_point(unit.cell.x, unit.cell.y).y
	_walk_path.clear()


## A soft knock as the clock passes each of TICK_AT seconds left (the ring's quiet second cue).
func _clock_sound(before: float, after: float) -> void:
	if not stage.animate:
		return
	for at in TICK_AT:
		if before > at and after <= at:
			CombatAudio.play(stage, "clock_tick")


## The ring follows the runner while the run is on (dimmed while the clock is stopped); gone once the time is spent or the unit has acted.
func _sync_ring() -> void:
	var v: UnitView3D = stage.views.get(unit) if unit != null else null
	if not phase in [Phase.BURST, Phase.RUSH] or v == null or battle.current != unit or clash_open:
		ring.visible = false
		return
	var stopped := _busy if phase == Phase.RUSH else not _clock_free()
	ring.show_clock(v.position, time_left / maxf(clock_full, 0.01), stopped, _board_dir(Vector2(0, -1)))


## The run ends (time): the unit settles on its tile and may still act.
func _stop(why: String) -> void:
	_walk_path.clear()
	_finish_motion()
	phase = Phase.STILL
	stage.hud.say("%s %s stops here: act, turn (Q / E) or end the turn." % [why, unit.data.display_name])
	stage._player_commands()


## While an action is being aimed, WASD / arrows turn the unit and aim that way, and Enter confirms. Read before the buttons get the keys.
func _input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo) or clash_open or unit == null or battle.current != unit:
		return
	if not stage.mode in [BattleStage.Mode.AIM, BattleStage.Mode.CONFIRM] or stage.hud.palette.state == CommandPalette.State.LIST:
		return
	var s := Vector2.ZERO
	match e.keycode:
		KEY_A, KEY_LEFT:
			s = Vector2(-1, 0)
		KEY_D, KEY_RIGHT:
			s = Vector2(1, 0)
		KEY_W, KEY_UP:
			s = Vector2(0, -1)
		KEY_S, KEY_DOWN:
			s = Vector2(0, 1)
		KEY_ENTER, KEY_KP_ENTER:
			if stage.mode == BattleStage.Mode.CONFIRM:
				get_viewport().set_input_as_handled()
				stage._perform()
			return
		_:
			return
	get_viewport().set_input_as_handled()
	var dir := BattlePad.board_step(board, unit.cell, s)
	if dir != Vector2i.ZERO:
		stage.aim_direction(dir)


func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo):
		return
	if stage.setup != null and stage.setup.status_keys and e.keycode >= KEY_1 and e.keycode <= KEY_4:
		toggle_status(TEST_STATUSES[e.keycode - KEY_1])
		get_viewport().set_input_as_handled()
		return
	match e.keycode:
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


## WASD / arrows (or the left stick) in screen directions, or a clicked path.
func _steer(delta: float) -> void:
	var left := delta
	var heading := Vector2.ZERO
	while left > 0.0:
		if _step_to == TacticalGrid.NO_CELL and not _next_step():
			break
		heading = Vector2(_step_to) + Vector2(0.5, 0.5) - _step_from
		left = _glide(left)
	if heading == Vector2.ZERO:
		_idle_anim()
		_place_view()
		return
	_run_anim(heading)
	_place_view()


## Starts the next step: toward the held direction, else along a clicked run. False when there is none to take.
func _next_step() -> bool:
	var s := _held_direction()
	if s != Vector2.ZERO:
		_walk_path.clear()
		var want := _board_dir(s.normalized())
		var axes: Array = [0, 1] if absf(want.x) >= absf(want.y) else [1, 0]
		if absf(want.x) >= DIAGONAL and absf(want.y) >= DIAGONAL:
			axes = [1 - _last_axis, _last_axis]
		for axis in axes:
			if absf(want[axis]) < DIAGONAL:
				continue
			var step := Vector2i.ZERO
			step[axis] = 1 if want[axis] > 0.0 else -1
			if _start_step(unit.cell + step):
				_last_axis = axis
				return true
		var v: UnitView3D = stage.views.get(unit)
		if v != null and want != Vector2.ZERO:
			v.face(_screen_dir(want, pos))  # the way is shut: it still looks there
		return false
	if not _walk_path.is_empty() and _walk_path[0] == unit.cell:
		_walk_path.remove_at(0)
	if _walk_path.is_empty():
		return false
	var next := _walk_path[0]
	if (next - unit.cell).length_squared() != 1 or not _start_step(next):
		_walk_path.clear()  # the way is shut (someone stepped in): stop
		return false
	return true


## Takes the step onto the neighbouring tile `to` if the rules and the clock allow: at least half the step's time must be left.
func _start_step(to: Vector2i) -> bool:
	var g := stage.grid
	if not g.in_bounds(to):
		return false
	var rough := maxi(1, g.step_cost(unit.cell, to, unit.stat(StatModifier.Stat.JUMP))) + (RealtimeRules.VAULT_COST if g.height(to) - g.height(unit.cell) >= 1.0 else 0)
	if phase == Phase.BURST and time_left < 0.5 * rough * RealtimeRules.seconds_per_tile(unit):
		return false
	var from := pos
	if not _enter(to):
		return false
	_step_from = from
	_step_to = to
	_step_t = 0.0
	return true


## Moves the step under way on by `delta` seconds and returns what is left of them after it lands.
func _glide(delta: float) -> float:
	var secs := RealtimeRules.seconds_per_tile(unit) * _drag
	var used := minf(delta, (1.0 - _step_t) * secs)
	_step_t += used / secs
	var goal := Vector2(_step_to) + Vector2(0.5, 0.5)
	var k := 1.0 - pow(1.0 - minf(1.0, _step_t / SNAP_AT), 1.6)
	pos = _step_from.lerp(goal, k)
	if _step_t >= 0.999:
		pos = goal
		_step_to = TacticalGrid.NO_CELL
		if not _walk_path.is_empty() and _walk_path[0] == unit.cell:
			_walk_path.remove_at(0)
	mover_pos = pos
	return delta - used


## The direction held on the keyboard or a controller's left stick (BattlePad), in screen directions.
func _held_direction() -> Vector2:
	var s := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		s.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		s.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		s.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		s.y += 1
	return s if s != Vector2.ZERO else pad_stick


## Moves the runner `dist` tiles along `dir` (board), crossing into the next tile only where the rules allow (a tile at a time, x then y), and
## sliding along walls.
func _advance(dir: Vector2, dist: float) -> void:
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
		if _enter(to):
			pos[axis] = clampf(v, float(to[axis]) + 0.001, float(to[axis]) + 0.999)
		else:
			pos[axis] = clampf(v, lo + 0.02, lo + 0.98)  # a wall: it slides along it
	mover_pos = pos


## Whether the runner may step onto `to` now, and if so it does.
func _enter(to: Vector2i) -> bool:
	var g := stage.grid
	if battle.move_budget(unit) <= 0 or not g.in_bounds(to) or g.is_occupied(to) or g.burns(to, unit.team):
		return false
	var sc := g.step_cost(unit.cell, to, unit.stat(StatModifier.Stat.JUMP))
	if sc < 0:
		return false
	var climb := g.height(to) - g.height(unit.cell) >= 1.0
	if not battle.run_step(unit, to):
		return false
	_drag = float(maxi(1, sc) + (RealtimeRules.VAULT_COST if climb else 0))
	stage.focus_cell(to)
	if stage.animate:
		CombatAudio.play(stage, "vault" if climb else SkillSound.step(stage.grid, unit.cell), randf_range(0.95, 1.05))
		if climb:
			var v: UnitView3D = stage.views.get(unit)
			if v:
				v.spawn_fx("smoke", v.position + Vector3(0, 0.05, 0), 0.4)
	if phase == Phase.BURST:
		stage.highlights.clear(TileHighlights.Kind.MOVE)
		_show_reach()
	return true


func _run_anim(dir: Vector2) -> void:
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
	_step_to = TacticalGrid.NO_CELL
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


# ---------- confused and berserk: a run it only half controls ----------
# (owner, Nov 28 2026) The clock still runs; the unit sprints at the nearest target by itself while the player bends its steering toward a
# better angle or off bad ground.

## The nearest unit of either side by road (straight distance when there is no road).
func rush_target(bu: BattleUnit) -> BattleUnit:
	var best: BattleUnit = null
	var best_d := INF
	for u in battle.all_units():
		if u == bu or not u.on_field or u.is_down() or u.fled:
			continue
		var road := _road_to(u)
		var d := INF
		for n in stage.grid.neighbors4(bu.cell) + [bu.cell]:
			if road.cost_to(n) >= 0:
				d = minf(d, float(road.cost_to(n)))
		if d == INF:
			d = 1000.0 + Vector2(u.cell - bu.cell).length()
		if d < best_d:
			best = u
			best_d = d
	return best


## The walking cost to every tile from `target` outward.
func _road_to(target: BattleUnit) -> MovementRange:
	return stage.grid.reachable(target.cell, 400, unit.stat(StatModifier.Stat.JUMP), target.team, unit.team)


## Whether the runner is right beside its target.
func arrived(bu: BattleUnit, target: BattleUnit) -> bool:
	var d := target.cell - bu.cell
	return absi(d.x) + absi(d.y) == 1 and absf(stage.grid.height(target.cell) - stage.grid.height(bu.cell)) <= BattleController.VERTICAL_REACH


## Where the runner heads by itself (a board direction): the next tile of the shortest road, else straight at the target.
func auto_heading(target: BattleUnit) -> Vector2:
	var road := _road_to(target)
	var next := TacticalGrid.NO_CELL
	var best := 1000000
	for n in stage.grid.neighbors4(unit.cell):
		var c := road.cost_to(n)
		if c >= 0 and c < best and not stage.grid.is_occupied(n) and not stage.grid.burns(n, unit.team) and stage.grid.step_cost(unit.cell, n, unit.stat(StatModifier.Stat.JUMP)) >= 0:
			next = n
			best = c
	var goal := Vector2(next if next != TacticalGrid.NO_CELL else target.cell) + Vector2(0.5, 0.5)
	return (goal - pos).normalized()


## One frame of the automatic run; `stick` is the held direction on screen.
func rush_step(target: BattleUnit, stick: Vector2, delta: float) -> void:
	var auto := auto_heading(target)
	_bend = RealtimeRules.nudge(_bend, auto, _board_dir(stick.normalized()) if stick != Vector2.ZERO else Vector2.ZERO, delta)
	var heading := auto.rotated(_bend)
	_advance(heading, delta / (RealtimeRules.seconds_per_tile(unit) * _drag))
	_run_anim(heading)
	_place_view()


## A confused or berserk party unit's whole run (awaited by BattleStage._enemy_turn): until it reaches its target or the clock is spent.
## It leaves the unit's walk used up, so what it does next is chosen from where it stands.
func rush(bu: BattleUnit) -> void:
	phase = Phase.RUSH
	_start_clock(bu)
	_bend = 0.0
	_walk_path.clear()
	stage.highlights.clear_all()
	stage.hud.say("%s is %s and charges by itself! Hold a direction to nudge the run.%s" % [bu.data.display_name,
		"berserk" if bu.has_status(BattleUnit.BERSERK) else "confused", clock_note()])
	var target := rush_target(bu)
	_sync_ring()
	while phase == Phase.RUSH and unit == bu and target != null and time_left > 0.0 and battle.move_budget(bu) > 0:
		if arrived(bu, target):
			break
		await get_tree().process_frame
		if not is_inside_tree() or bu.is_down() or battle.current != bu or stage.mode == BattleStage.Mode.OVER:
			break
		if _busy:
			continue
		if target.is_down() or not target.on_field:
			target = rush_target(bu)
			if target == null:
				break
		var dt := minf(get_process_delta_time(), time_left)
		_clock_sound(time_left, time_left - dt)
		time_left -= dt
		rush_step(target, _held_direction(), dt)
		_track(bu, pos, dt)
		_show_wedges(bu)
		_tick_charges(dt)
	while _busy:
		await get_tree().process_frame
		if not is_inside_tree():
			return
	if not is_inside_tree() or unit != bu or phase != Phase.RUSH:
		return  # a spell went off and ended its turn
	_finish_motion()
	phase = Phase.NONE
	unit = null
	mover = null
	ring.visible = false
	_hide_wedges()
	if battle.current == bu:
		battle.moved = true


# ---------- the test duel's status keys ----------

const TEST_STATUSES: Array[String] = [BattleUnit.HASTE, BattleUnit.SLOWED, BattleUnit.BERSERK, BattleUnit.CONFUSE]


## Switches `status` on or off for the party's unit from its next turn.
func toggle_status(status: String) -> void:
	var bu: BattleUnit = null
	for u in battle.all_units():
		if u.team == 0 and not u.is_down():
			bu = u
			break
	if bu == null:
		return
	var on: bool = not _pending.get(status, bu.has_status(status))
	_pending[status] = on
	if on:  # Haste and Slow replace each other, and so do Berserk and Confuse
		var pair := TEST_STATUSES.find(status) ^ 1
		_pending[TEST_STATUSES[pair]] = false
	stage.hud.say("%s: %s %s from the next turn." % [bu.data.display_name, SkillFx.status_label(status), "on" if on else "off"])


func _apply_pending(bu: BattleUnit) -> void:
	for status in _pending:
		if _pending[status]:
			bu.add_status(status, 3)
		else:
			bu.statuses.erase(status)
	_pending.clear()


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


# ---------- charged spells ----------

func _tick_charges(delta: float) -> void:
	var due := battle.tick_charges(delta, battle.current)  # an enemy art counts down only while its foes run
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


## The countdown over each charging caster's head, and the fuses on the turn-order cards.
func _sync_charges() -> void:
	if stage.hud != null and stage.hud.turn_order != null:
		stage.hud.turn_order.show_fuses(battle.telegraphs)
	var live := []
	var seen_users := []
	for t in battle.telegraphs:  # one label per caster: its soonest wave (the label says how many follow)
		if t.has("time") and is_finite(float(t.time)) and not seen_users.has(t.user):
			seen_users.append(t.user)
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
		var more := battle.telegraphs.filter(func(o): return o.user == t.user and o != t).size()
		found.text = "%s  %.1fs%s" % [name, maxf(0.0, float(t.time)), ("  +%d wave%s" % [more, "" if more == 1 else "s"]) if more > 0 else ""]


# ---------- enemy turns in real time ----------

## An enemy (or an unruly unit) walks to `to` tile by tile, faster than a player's run (AI_PACE); the clock runs while it does (charges tick, the party tracks it).
func enemy_walk(bu: BattleUnit, to: Vector2i) -> void:
	var path := battle.move_range(bu).path_to(to)
	if path.size() < 2 and (path.is_empty() or path[0] == bu.cell):
		return
	var v: UnitView3D = stage.views.get(bu)
	mover = bu
	var spt := RealtimeRules.seconds_per_tile(bu) * RealtimeRules.AI_PACE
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
		var rough := maxi(1, stage.grid.step_cost(from, step, bu.stat(StatModifier.Stat.JUMP))) + (RealtimeRules.VAULT_COST if stage.grid.height(step) - stage.grid.height(from) >= 1.0 else 0)
		var secs := spt * rough
		var t := 0.0
		while t < secs:
			await get_tree().process_frame
			if not is_inside_tree():
				return
			while _busy:
				await get_tree().process_frame
				if not is_inside_tree():
					return
			var dt := get_process_delta_time()
			t += dt
			var k := clampf(t / secs, 0.0, 1.0)
			if v:
				v.position = a.lerp(b, k) + Vector3(0, sin(k * PI) * (0.25 if b.y - a.y >= 0.3 else 0.0), 0)
			var at := Vector2(a.x, a.z).lerp(Vector2(b.x, b.z), k)
			_track(bu, at, dt)
			_show_wedges(bu)
			_tick_charges(dt)
		if stage.animate:
			CombatAudio.play(stage, SkillSound.step(stage.grid, step), randf_range(0.95, 1.05))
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
	ring.visible = false  # nothing over the duel
	if stage.animate:
		CombatAudio.play(stage, "clash_start")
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
			if stage.animate:
				CombatAudio.play(stage, "clash_counter")
		await get_tree().create_timer(0.25).timeout
	_busy = false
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
		CombatAudio.play(stage, "clash_dodge")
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
