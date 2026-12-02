class_name BattleStage
extends Node3D
## The battle screen: the 3D diorama board (Board3D, from the tile art: real block geometry, sun
## shadows, fog, a tilted camera), the units as upright character billboards (UnitView3D), neon-blue
## floor highlights and the HUD. All rules go through BattleController; this only shows them and turns
## taps into calls.
##
## Made for a 16:9 desktop screen. The camera is static (the owner's rule): one lens, angle and distance
## (Board3D.CAMERA_DISTANCE, as in the intro), the whole battlefield centred between the HUD's top and bottom
## bands (lock_camera, shared with the story scenes); it never zooms. A map longer than the screen scrolls along its long side, and
## Z / C turn the view a quarter-turn around the board (turn_view).
##
## A player turn:
##   - the walkable tiles glow; click one to walk there (once per turn)
##   - Abilities: pick the Attack or a skill; its footprint glows; click a tile to aim (the area that
##     would be hit glows, with the damage over each unit); click the same tile again to confirm
##   - Wait / End Turn
## Clicking a unit shows it on the Target card (bottom left); the acting unit is on the right card.
## Enemy turns are played by EnemyAI: they walk, show the area they are about to hit, then strike.
##
## The barracks starts a battle by setting BattleStage.pending_game and changing to scenes/battle.tscn;
## at the end, CampaignFlow.finish_battle hands out XP and relics and autosaves, and the result panel
## leads back to the barracks.

enum Mode { IDLE, MOVE, AIM, CONFIRM, ENEMY, BUSY, OVER }

## The game the next battle uses (set by the barracks before the scene change).
static var pending_game: SaveGame
## The next battle's map, units and rules (set by a story scene); without one it is the sample fight.
static var pending_setup: BattleSetup

@export var map_path := "res://samples/demo_battlefield.json"
## Pause (seconds) around an enemy's actions so the player can follow them. 0 in tests.
@export var enemy_delay := 0.3
## Tween walks and floating numbers. Off in tests.
@export var animate := true

var game: SaveGame
var map_data: Dictionary  ## the loaded map: size, tiles and settings
var grid: TacticalGrid
var battle: BattleController
var board: Board3D
var highlights: TileHighlights
var bond_table: Bonds  ## the party's bonds, earned as they fight side by side
var chassis_field: ChassisField  ## the chassis passives and points (Chassis)
var angle_guide: AngleGuide  ## the facing ring and height tag on an aimed foe
var hud: BattleHud
var pause_menu: PauseMenu
var _items_at_start := {}  ## the bag as the fight began (a restarted or abandoned fight returns it)
var reach_of: BattleUnit  ## the enemy whose reach is lit (a click on it), or null
var fx: Node3D  ## floating numbers (Label3D)
var voice: EnemyVoice  ## the enemies' cries and lines in speech bubbles
var feedback: HitFeedback  ## how attacks look and sound at the moment of impact (hitstop, recoil, flash, particles, shake, numbers)
var views := {}  ## BattleUnit -> UnitView3D
var mode := Mode.IDLE
var action: BattleAction  ## the attack or skill being aimed
var aim := TacticalGrid.NO_CELL
var selected: BattleUnit  ## shown on the status card
var summary: BattleSummary  ## set when the battle ends
var round := 1  ## shown as TURN n: goes up when a unit that already acted this round acts again
var _acted_this_round := {}
var setup: BattleSetup  ## the story battle's setup; null for the sample fight
var bark: StoryBark  ## spoken lines over the fight (reinforcements, a unit fleeing)
var _fled_queue: Array[BattleUnit] = []  ## units that fled this action (BattleController.unit_fled), their exits play when it has been shown
var _start_snapshot: Dictionary  ## the game as the battle began
var _waves_done := {}  ## wave index -> true, once it has arrived
var momentum := Momentum.new()  ## the party's gauge and Chain (see Momentum); spent on a Surge
var rating := BattleRating.new()  ## what the battle's grade is made of (see BattleRating)
var music: BattleMusic
var _surge_for: BattleUnit  ## the unit a Surge is armed on (its Momentum comes back if the turn ends unused)
var _slow_id := 0
var _slow_base := 1.0  ## the engine's time scale before a slow-motion beat
var _slowed := false
## Real-time turns (RealtimeRules.enabled: every battle on screen): each turn is a timed burst of free movement. null: classic turns.
var rt: RealtimeBurst
## Game controller support (BattlePad): the stick, D-pad and buttons give the same commands as the mouse and keys.
var pad: BattlePad

## Battle speed (Tab or the SPEED button): how fast the whole fight plays. Saved with the settings.
const SPEEDS: Array[float] = [1.0, 2.0, 3.0]
static var speed := 1.0
static var _speed_loaded := false
## The BATTLE START banner over the first seconds of a fight (the screenshot tools turn it off).
static var show_intro := true

var _touches := {}
var _drag = null
var _moved_finger := false


func _ready() -> void:
	game = pending_game if pending_game != null else SaveGame.new_game()
	pending_game = null
	setup = pending_setup
	pending_setup = null
	GameSession.game = game
	_start_snapshot = SaveCodec.encode(game)  # what the party was before this battle: a lost battle gives all of it back (see _check_end)
	if setup != null:
		map_path = setup.map_path
	_build_world()
	battle = BattleController.new()
	add_child(battle)
	battle.setup(grid)
	bond_table = Bonds.new(battle, game.campaign.bonds if game != null else {})
	chassis_field = ChassisField.new(battle)
	battle.turn_ended.connect(_on_turn_ended)
	battle.fires_changed.connect(_sync_fire)
	battle.deployment.unit_deployed.connect(_add_view)
	battle.unit_fled.connect(func(u): _fled_queue.append(u))
	battle.telegraph_set.connect(func(u, tiles):
		show_warnings()
		if battle.realtime and battle.telegraphs.size() > 0 and is_finite(float(battle.telegraphs[-1].get("time", INF))):
			var mine: Array = battle.telegraphs.filter(func(o): return o.user == u)
			var t: Dictionary = mine[0] if not mine.is_empty() else battle.telegraphs[-1]
			if t.get("foe_clock", false):  # an enemy art: its clock runs only while the party runs (EnemyArts)
				var waves := int(t.get("waves", 1))
				hud.say("%s charges %s: it lands after %.1f seconds of your running, or on %s's next turn%s. Get off the red tiles!" % [u.data.display_name,
					t.action.display_name(), float(t.time), u.data.display_name, (", in %d waves (the bright ones first)" % waves) if waves > 1 else ""])
			else:
				hud.say("%s charges %s: it lands in %.1f seconds of anyone's run, or on %s's next turn. Get off the red tiles!" % [u.data.display_name, t.action.display_name(), float(t.time), u.data.display_name])
			_float(u, "Charging! %.1fs" % float(t.time), Color(1.0, 0.6, 0.3), true)
		else:
			hud.say("%s begins a judgment: leave the marked ground!" % u.data.display_name)
			_float(u, "Judgment! Move off the red tiles", Color(1.0, 0.4, 0.3), true)
		if animate:
			if battle.realtime:
				CombatAudio.play(self, "charge_start")
			CombatAudio.play_later(self, "warning", 0.35 if battle.realtime else 0.0)
			hud.callouts.callout("DANGER", Color("#ff5a4a"), 52))
	battle.charge_broken.connect(func(u):
		show_warnings()
		_float(u, "Charge broken!", Color(1.0, 0.85, 0.4), true)
		hud.say("%s was struck from behind: its charge is broken!" % u.data.display_name))
	battle.sword_dropped.connect(_on_sword_dropped)
	battle.relic_dropped.connect(_on_relic_dropped)
	battle.drop_chapter = 1  # which skill ranks relics can carry (RelicDrop.player_top_rank)
	battle.sword_collected.connect(_on_sword_collected)
	battle.treasure_found.connect(_on_treasure_found)
	hud = BattleHud.new()
	add_child(hud)
	hud.animate = animate
	hud.bars.setup(board, views)
	hud.gauge.surge_pressed.connect(toggle_surge)
	hud.gauge.speed_pressed.connect(cycle_speed)
	LookPost.apply_to(self)
	pause_menu = PauseMenu.new(self)
	add_child(pause_menu)
	pause_menu.restart_requested.connect(restart_battle)
	pause_menu.leave_requested.connect(leave_battle)
	momentum.changed.connect(_refresh_gauge)
	momentum.filled.connect(_on_momentum_full)
	music = BattleMusic.new()
	add_child(music)
	_load_speed()
	hud.gauge.set_speed(speed)
	bark = StoryBark.new()
	add_child(bark)
	hud.palette.action_chosen.connect(_on_action_chosen)
	hud.palette.end_turn_pressed.connect(end_turn)
	hud.palette.cancel_pressed.connect(cancel)
	hud.palette.defend_pressed.connect(defend)
	hud.palette.move_pressed.connect(_on_move_pressed)
	hud.turn_order.unit_pressed.connect(select)
	hud.return_pressed.connect(_after_battle)
	if setup != null:
		setup.populate(self)
	else:
		SampleBattle.populate(self)
	if setup != null:
		battle.extra_skills = setup.test_skills
		battle.enemy_extra_skills = setup.enemy_test_skills
		battle.ally_extra_skills = setup.ally_test_skills
	if setup != null and setup.objective != "":
		hud.set_objective(setup.objective)
	if battle.bag == null:  # the party's items (ITEMS): the saved roster's bag, or the starter kit for a battle outside the campaign
		battle.bag = ItemBag.of(game.roster) if game != null and game.roster != null else ItemBag.starter()
	_items_at_start = battle.bag.counts.duplicate()
	if setup != null and setup.map_id.begins_with("pg_"):  # the Proving Grounds hide two finds (BattleController.treasures), each marked by a glint
		for c in battle.hide_treasures(2, battle.drop_rng):
			_add_glint(c)
	battle.start()
	if animate and RealtimeRules.enabled(setup):  # headless tests keep the classic turns: they drive taps, not a clock
		rt = RealtimeBurst.new()
		add_child(rt)
		rt.setup(self)
	pad = BattlePad.new()  # a game controller drives the same calls as the mouse and keys
	add_child(pad)
	pad.setup(self)
	frame_board()
	get_viewport().size_changed.connect(frame_board)
	if animate:
		music.play("winners_losers")
		if speed != 1.0:
			Engine.time_scale = speed
		if show_intro:
			CombatAudio.play(self, "battle_start")
			# the map's name opens the fight, like a chapter card (the Dec 2026 polish pass)
			hud.callouts.banner(String(Skirmish.NAMES.get(setup.map_id if setup != null else "", "Battle Start")), hud.objective_label.text.trim_prefix("◆  "))
			get_tree().create_timer(2.2).timeout.connect(func():  # once the title has gone, an enemy speaks up
				if is_inside_tree() and mode != Mode.OVER:
					voice.on_start(battle.enemies))
	next_turn()
	if setup != null and animate and not setup.opening_line.is_empty():
		bark.say(setup.opening_line[0], setup.opening_line[1], setup.opening_line[2], 2.4)  # spoken as the fight begins


## Places an enemy and draws it.
func add_enemy(data: EnemyData, cell: Vector2i) -> BattleUnit:
	var bu := battle.add_enemy(data, cell)
	if bu != null:
		_add_view(bu)
	return bu


# ---------- turns ----------

func next_turn() -> void:
	if _surge_for != null:  # a Surge that was armed and never used: its Momentum comes back
		_surge_aura(_surge_for, false)
		_surge_for = null
		battle.surge_unit = null
		momentum.refund()
	var bu := battle.next_turn()
	if rt != null:
		rt.on_turn(bu)
	hud.bars.current = bu
	if bu == null:
		_check_end()
		return
	if _acted_this_round.has(bu):
		round += 1
		_acted_this_round.clear()
	_acted_this_round[bu] = true
	hud.set_turn(round)
	await _arrivals()  # reinforcements due this round
	if battle.telegraphs.any(func(t): return t.user == bu):
		await _land_telegraphs(bu)  # the Warden's charged attack lands before he does anything else
		if _check_end():
			return
	focus_cell(bu.cell)  # a wide map scrolls to whoever acts
	hud.card.show_unit(bu)
	select(null)
	for u in views:
		views[u].set_guard(u.guarding)  # a Defend ends when the unit's own turn comes round
	if views.has(bu):
		views[bu].face(board.screen_dir(bu.facing, bu.cell))  # turns toward its nearest foe
	hud.turn_order.show_turns(battle.turns)
	if bu.loses_turn():  # asleep or stunned: the turn is lost
		_float(bu, "Zzz... asleep" if bu.has_status(BattleUnit.SLEEP) else "Stunned!", Color(0.8, 0.85, 1.0), true)
		hud.say("%s cannot act (%s)." % [bu.data.display_name, SkillFx.status_label(BattleUnit.SLEEP if bu.has_status(BattleUnit.SLEEP) else BattleUnit.STUN).to_lower()])
		if animate:
			await get_tree().create_timer(0.9).timeout
		if is_inside_tree() and battle.current == bu and mode != Mode.OVER:
			end_turn()
		return
	if bu.team != 0 or bu.is_unruly():  # a confused or berserk unit acts by itself, whoever it fights for
		_set_mode(Mode.ENEMY)
		hud.palette.show_enemy_turn(bu)
		if animate and bu.team != 0:
			CombatAudio.play(self, "turn_enemy")
		_enemy_turn(bu)
		return
	hud.say("%s's turn" % bu.data.display_name)
	if animate:
		CombatAudio.play(self, "turn_player")
	_player_commands()


## What the end of a unit's turn did to it: poison, burn, regen, the ground (TerrainRules: water, sand or snow slow its next turn, embers burn).
func _on_turn_ended(bu: BattleUnit) -> void:
	if bu.last_poison > 0 and views.has(bu):
		_float(bu, "Poison -%d" % bu.last_poison, Color(0.55, 0.9, 0.35), true)
		if animate:
			CombatAudio.play(self, "tick_poison")
	for n in bu.tick_notes:
		if views.has(bu):
			_float(bu, n, Color(1.0, 0.6, 0.3) if n.begins_with("Burn") or n.begins_with("Doom") else Color(0.5, 1.0, 0.6), true)
			if animate:
				CombatAudio.play_later(self, SkillSound.tick_event(n), 0.2)
	if bu.is_down() and views.has(bu) and not bu.fled:
		views[bu].play("ko")  # a doom that ran out
		views[bu].set_gray(0.45)
	var ground := TerrainRules.rule(grid, bu.cell)
	if bu.slow > 0 and not bu.is_down() and int(ground.get("slow", 0)) > 0 and views.has(bu):  # water, sand or snow (TerrainRules)
		_float(bu, "%s: -%d Move" % ["Wading" if grid.terrain(bu.cell) == "w" else String(ground.name), bu.slow], Color(0.55, 0.85, 1.0), true)


func end_turn() -> void:
	if battle.current == null or mode == Mode.OVER:
		return
	if rt != null:
		rt.finish()
	highlights.clear_all()
	_clear_previews()
	battle.end_turn()
	if _check_end():
		return
	next_turn()


## DEFEND: the acting unit guards (half damage until its next turn) and its turn ends.
func defend() -> void:
	var bu := battle.current
	if bu == null or mode == Mode.OVER or bu.team != 0:
		return
	if rt != null:
		rt.finish()
	highlights.clear_all()
	_clear_previews()
	if not battle.defend(bu):
		return
	if views.has(bu):
		views[bu].set_guard(true)
	hud.say("%s takes a defensive stance." % bu.data.display_name)
	if animate:
		CombatAudio.play(self, "st_guard")
	if _check_end():
		return
	next_turn()


## MOVE: shows the walkable tiles (again) with a hint; Cancel goes back to the commands.
func _on_move_pressed() -> void:
	var bu := battle.current
	if bu == null or battle.moved:
		return
	if rt != null and rt.owns(bu):  # a real-time turn: the run is already open
		_player_commands()
		return
	var cells := battle.move_range(bu).cells().filter(func(c): return c != bu.cell)
	highlights.clear(TileHighlights.Kind.REACH)
	highlights.show_cells(TileHighlights.Kind.MOVE, cells)
	_set_mode(Mode.MOVE)
	hud.palette.show_aiming("Move  ·  click a glowing tile to walk there.")


## Takes back this turn's walk, before anything else is done (Cancel / Esc with no menu open).
func undo_move() -> bool:
	var bu := battle.current
	if rt != null and rt.owns(bu):
		return false  # real time cannot be taken back
	if bu == null or bu.team != 0 or not mode in [Mode.IDLE, Mode.MOVE, Mode.AIM, Mode.CONFIRM] or not battle.undo_move(bu):
		return false
	action = null
	aim = TacticalGrid.NO_CELL
	_clear_previews()
	_place(bu)
	_face_view(bu)
	focus_cell(bu.cell)
	hud.say("Move taken back.")
	_player_commands()
	return true


## Esc: back out of a menu or an aim, or take back the walk; with nothing left to take back, the pause menu.
func back_or_pause() -> void:
	var in_menu: bool = action != null or (hud != null and hud.palette.state != CommandPalette.State.COMMANDS)
	if in_menu:
		cancel()
	elif not (battle != null and mode == Mode.IDLE and battle.moved and undo_move()):
		open_pause()


## The pause menu, on the player's turn (never while a blow is playing: timers run on behind a pause).
func open_pause() -> bool:
	if pause_menu == null or mode in [Mode.BUSY, Mode.ENEMY, Mode.OVER] or (rt != null and rt.clash_open):
		return false
	pause_menu.open()
	return true


## A fight walked away from (restart or leave) hands back the items it used.
func give_items_back() -> void:
	if battle == null or battle.bag == null:
		return
	battle.bag.counts.clear()  # the same dictionary the roster holds, so the save gets them back too
	battle.bag.counts.merge(_items_at_start)


## The pause menu's Restart: the same fight from its first turn.
func restart_battle() -> void:
	give_items_back()
	pending_game = game
	pending_setup = setup
	get_tree().reload_current_scene()


## The pause menu's Leave: out of the fight, nothing recorded.
func leave_battle() -> void:
	give_items_back()
	if setup != null and setup.world:
		SceneFade.go(get_tree(), "res://scenes/world_map.tscn")
	else:
		SceneFade.go(get_tree(), "res://scenes/barracks.tscn")


## Back from aiming to the turn's commands.
func cancel() -> void:
	# owner, Nov 2026: Cancel with no menu or aim open takes back the walk
	var in_menu: bool = action != null or hud.palette.state != CommandPalette.State.COMMANDS
	if not in_menu and mode == Mode.IDLE and battle != null and battle.moved and undo_move():
		return
	action = null
	aim = TacticalGrid.NO_CELL
	_clear_previews()
	_player_commands()


var threat_on := false  ## the T key: red tiles where the enemies could strike next turn


## Shows or hides the enemy threat range (T). It is redrawn at the start of each player turn while on.
func toggle_threat() -> void:
	if battle == null or highlights == null or mode == Mode.OVER:
		return
	threat_on = not threat_on
	_refresh_threat()
	hud.say("Enemy threat range %s (T toggles it)." % ("shown" if threat_on else "hidden"))


func _refresh_threat() -> void:
	if highlights == null:
		return
	reach_of = null
	highlights.show_cells(TileHighlights.Kind.THREAT, battle.threat_cells() if threat_on and battle != null else [])


func _player_commands() -> void:
	_refresh_threat()
	var bu := battle.current
	if rt != null and bu != null and rt.commands(bu):  # a real-time turn: the run, then the facing (RealtimeBurst)
		_refresh_threat()
		hud.palette.show_commands(bu, battle)
		hud.card.show_unit(bu)
		_refresh_gauge()
		return
	_face_view(bu)
	highlights.clear_all()
	action = null
	if not battle.moved:
		var cells := battle.move_range(bu).cells().filter(func(c): return c != bu.cell)
		highlights.show_cells(TileHighlights.Kind.MOVE, cells)
		_set_mode(Mode.MOVE)
	else:
		_set_mode(Mode.IDLE)
		_show_facing()
	hud.palette.show_commands(bu, battle)
	hud.card.show_unit(bu)
	_refresh_gauge()


## After a move and before acting: the four tiles beside the unit light up (the one it already faces brighter), and a click on one turns it that way
## (BattleController.face). Doing nothing keeps the direction of its last step.
func _show_facing() -> void:
	var bu := battle.current
	highlights.clear(TileHighlights.Kind.FACE)
	if bu == null or bu.team != 0 or battle.acted:
		return
	var cells: Array[Vector2i] = []
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if grid.in_bounds(bu.cell + d):
			cells.append(bu.cell + d)
	highlights.show_cells(TileHighlights.Kind.FACE, cells)
	highlights.show_cells(TileHighlights.Kind.AIM, [bu.cell + bu.facing] if grid.in_bounds(bu.cell + bu.facing) else [])
	hud.say("Pick a direction: click a glowing tile beside %s (or press Q / E) to turn, or just choose a command to keep this one." % bu.data.display_name)


const TURN_ORDER: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]


## Turns the acting unit a quarter turn (+1 clockwise on the board's steps, -1 back) at any time before it acts (owner, Nov 2026: Q and E, or a click on the
## unit itself): while aiming, the reach, the aim and the preview are redrawn for the new direction. Returns true when it turned.
func turn_current(step: int) -> bool:
	if rt != null and rt.turn(step):  # a real-time turn's facing after the action
		return true
	var bu := battle.current
	if bu == null or bu.team != 0 or mode in [Mode.BUSY, Mode.OVER, Mode.ENEMY]:
		return false
	var i := TURN_ORDER.find(bu.facing)
	var to := TURN_ORDER[posmod((i if i >= 0 else 0) + step, 4)]
	if not battle.face(bu, to):
		return false
	if animate:
		CombatAudio.play(self, "turn_face")
	var v: UnitView3D = views.get(bu)
	if v:
		v.face(board.screen_dir(bu.facing, bu.cell))
	match mode:
		Mode.AIM, Mode.CONFIRM:  # the reach follows the new direction; the old aim and its preview are gone
			aim = TacticalGrid.NO_CELL
			_clear_previews()
			highlights.clear(TileHighlights.Kind.AREA)
			highlights.clear(TileHighlights.Kind.AIM)
			_show_aim_choices()
			_set_mode(Mode.AIM)
			if rt != null:
				aim_facing()  # in a real-time turn the direction is the choice: turning aims that way
		Mode.IDLE:
			highlights.clear(TileHighlights.Kind.AIM)
			highlights.show_cells(TileHighlights.Kind.AIM, [bu.cell + bu.facing] if grid.in_bounds(bu.cell + bu.facing) else [])
	hud.card.show_unit(bu)
	return true


## Every tile the chosen action could be aimed at from any of the four directions (owner, Dec 1 2026: "when i press attack i should be able to pick
## a direction"): tile -> the direction the unit turns to for it. The way it already faces wins a tile two directions share, then the tile's own side.
func aim_choices(bu: BattleUnit, a: BattleAction) -> Dictionary:
	var out := {}
	var was := bu.facing
	for c in battle.highlights(bu, a):
		out[c] = was
	for d in TURN_ORDER:
		if d == was:
			continue
		bu.facing = d  # only to ask for the reach; put back below
		for c in battle.highlights(bu, a):
			if not out.has(c) or (out[c] != was and BattleController.dir_toward(bu.cell, c) == d):
				out[c] = d
	bu.facing = was
	return out


func _show_aim_choices() -> void:
	var cells: Array[Vector2i] = []
	cells.assign(aim_choices(battle.current, action).keys())
	highlights.show_cells(TileHighlights.Kind.REACH, cells)


## A picked tile that lies another way: the unit turns there first. False when it cannot be aimed at.
func _turn_for_aim(c: Vector2i) -> bool:
	var bu := battle.current
	if battle.highlights(bu, action).has(c):
		return true
	var to: Variant = aim_choices(bu, action).get(c)
	if to == null or not battle.face(bu, to):
		return false
	if animate:
		CombatAudio.play(self, "turn_face")
	var v: UnitView3D = views.get(bu)
	if v:
		v.face(board.screen_dir(bu.facing, bu.cell))
	hud.card.show_unit(bu)
	return true


## Aims the chosen action the way the unit faces (owner, Nov 28 2026: "select a direction when attacking by just turning"): among the
## reachable tiles that way, one with someone to hit, then one straight ahead, then the nearest. False when nothing lies that way.
func aim_facing() -> bool:
	var bu := battle.current
	if bu == null or action == null:
		return false
	var best := TacticalGrid.NO_CELL
	var best_score := INF
	for c in battle.highlights(bu, action):
		var d: Vector2i = c - bu.cell
		if d != Vector2i.ZERO and BattleController.dir_toward(bu.cell, c) != bu.facing:
			continue
		var hit := battle.preview(bu, action, c).hits.any(func(h): return h.heal or h.target.team != bu.team)
		var off := absi(d.x * bu.facing.y - d.y * bu.facing.x)
		var score := (0.0 if hit else 1000.0) + off * 100.0 + absi(d.x) + absi(d.y)
		if score < best_score:
			best = c
			best_score = score
	if best == TacticalGrid.NO_CELL:
		return false
	_aim_at(best)
	if pad != null:
		pad.cursor = best  # A on the pad confirms it
	return true


## Turns toward one of the four board directions while aiming, and aims that way. Returns false when not aiming or it cannot turn.
func aim_direction(dir: Vector2i) -> bool:
	if not mode in [Mode.AIM, Mode.CONFIRM] or battle.current == null:
		return false
	var i := TURN_ORDER.find(dir)
	var now := TURN_ORDER.find(battle.current.facing)
	if i < 0 or now < 0:
		return false
	return turn_current(i - now)


## A tap on one of the four tiles beside the unit turns it that way.
func face_cell(c: Vector2i) -> bool:
	var bu := battle.current
	if bu == null or mode != Mode.IDLE or not highlights.shown(TileHighlights.Kind.FACE).has(c):
		return false
	if not battle.face(bu, c - bu.cell):
		return false
	if animate:
		CombatAudio.play(self, "turn_face")
	var v: UnitView3D = views.get(bu)
	if v:
		v.face(board.screen_dir(bu.facing, bu.cell))
	highlights.clear(TileHighlights.Kind.AIM)
	highlights.show_cells(TileHighlights.Kind.AIM, [bu.cell + bu.facing])
	hud.card.show_unit(bu)
	return true


# ---------- taps ----------

## What a tap on a board cell does in the current mode.
func tap_cell(c: Vector2i) -> void:
	if rt != null and rt.tap(c):  # a real-time turn: a run to the tile, or the facing after the action
		return
	var me := battle.current
	if me != null and me.team == 0 and c == me.cell and mode in [Mode.IDLE, Mode.MOVE, Mode.AIM, Mode.CONFIRM] \
			and not (mode in [Mode.AIM, Mode.CONFIRM] and highlights.shown(TileHighlights.Kind.REACH).has(c)):  # a tap on the unit turns it (a self-target is aimed instead)
		if turn_current(1):
			return
	match mode:
		Mode.MOVE:
			if highlights.shown(TileHighlights.Kind.MOVE).has(c):
				walk(battle.current, c)
				return
		Mode.AIM, Mode.CONFIRM:
			if highlights.shown(TileHighlights.Kind.REACH).has(c):
				if mode == Mode.CONFIRM and c == aim:
					_perform()
				elif _turn_for_aim(c):
					_aim_at(c)
				return
			cancel()
			return
		Mode.IDLE:
			if face_cell(c):
				return
	var o = grid.occupant(c)
	if o is BattleUnit:
		select(o)


func walk(bu: BattleUnit, c: Vector2i) -> void:
	var path := battle.move_range(bu).path_to(c)
	var from := bu.cell
	if not battle.move(bu, c):
		return
	highlights.clear(TileHighlights.Kind.MOVE)
	var v: UnitView3D = views.get(bu)
	if animate and v:
		_set_mode(Mode.BUSY)
		# long moves run; each tile step faces its own screen direction (eight-way sheets pick the drawn
		# direction). The step time matches the cycle so the feet do not slide.
		var gait := "run" if path.size() >= RUN_FROM and v.has_anim("run") else "walk"
		v.play(gait)
		if gait == "run":
			v.spawn_fx("smoke", v.position + Vector3(0, 0.05, 0), 0.5)  # dust kicked up at the start of a run
		# the whole walk is ONE tween (a step's callback, then its slide, for every tile): a tween per tile, each awaited, cost the frame
		# between two tweens every step (the unit stood still for it), which showed as a stutter on every tile of a walk
		var prev := from
		var tw := create_tween()
		for step in path:
			var from_tile := prev
			var to_tile: Vector2i = step
			tw.tween_callback(func():
				if not is_instance_valid(v):
					return
				focus_cell(to_tile)  # the camera goes along with the walk
				CombatAudio.play(self, SkillSound.step(grid, to_tile), randf_range(0.95, 1.05))
				v.face(board.screen_dir(to_tile - from_tile, from_tile)))
			tw.tween_property(v, "position", board.top_point(step.x, step.y), RUN_STEP if gait == "run" else WALK_STEP)
			prev = step
		await tw.finished
		v.play("idle")
		_face_view(bu)  # the walk ends looking at the nearest enemy (BattleController.move)
	_place(bu)
	if battle.current == bu and bu.team == 0:
		_player_commands()


## Seconds per tile when walking / running, and the path length from which a unit runs.
const WALK_STEP := 0.3
const BOLT_HEIGHT := 0.8  ## tiles above the ground a line spell's beam runs
const BOLT_SECONDS := 0.55
const BOLT_THICK := 2.4  ## a charged line spell's beam: thick enough to read at the battle camera
const RUN_STEP := 0.17
const RUN_FROM := 4


## The animation for an action: the weapon Attack is the melee combo, physical skills the heavy attack,
## everything else a cast.
static func action_anim(a: BattleAction) -> String:
	if a.skill != null and a.skill.animation != "":
		return a.skill.animation
	if a.item != null:
		return "cast"  # handing over or throwing an item: the cast pose
	if a.is_attack():
		return "attack"
	return "heavy" if a.category() == Proficiency.Category.PHYSICAL else "cast"


func _on_action_chosen(a: BattleAction) -> void:
	var bu := battle.current
	action = a
	highlights.clear(TileHighlights.Kind.MOVE)
	_show_aim_choices()
	_set_mode(Mode.AIM)
	if a.item != null:
		hud.palette.show_aiming("%s  ·  %s  ·  %d left. Click a glowing tile to aim, click it again to confirm." % [a.display_name(), a.item.effect_text(), battle.bag.count(a.item.id) if battle.bag else 0])
		return
	hud.palette.show_aiming("%s  ·  %s. Click a glowing tile to aim, click it again to confirm. Pick any direction." % [a.display_name(), "free" if a.sp_cost() == 0 else "%d SP" % a.sp_cost()])


## What the picture of a unit faces: its facing, except that a character with all eight directions (`dirs8`) looks straight at the
## nearest enemy when that enemy lies the way it faces, diagonals included (the logic still faces one of the four).
func _face_view(bu: BattleUnit) -> void:
	var v: UnitView3D = views.get(bu)
	if v == null:
		return
	var look := bu.facing
	if v.animator.dirs8():
		var foe := battle.nearest_foe(bu)
		if foe != null and foe.cell != bu.cell and BattleController.dir_toward(bu.cell, foe.cell) == bu.facing:
			look = foe.cell - bu.cell
	v.face(board.screen_dir(look, bu.cell))


func _aim_at(c: Vector2i) -> void:
	var av: UnitView3D = views.get(battle.current) if battle.current != null else null
	if av != null and av.animator.dirs8() and c != battle.current.cell:  # the picture turns to the aimed tile, diagonals included
		av.face(board.screen_dir(c - battle.current.cell, battle.current.cell))
	aim = c
	if battle.current != null:
		focus(float(battle.current.cell.y + c.y) / 2.0 + 0.5)  # keep the user and the aimed tile in view
	var p := battle.preview(battle.current, action, c)
	highlights.show_cells(TileHighlights.Kind.AREA, p.area.tiles, p.area.tiles if wants_curtain(action) else [])
	highlights.show_cells(TileHighlights.Kind.AIM, [c])
	_clear_previews()
	for h in p.hits:
		_float(h.target, ("+%d" % h.amount) if h.heal else ("-%d%s" % [h.amount, "  KO" if h.knocked_out else ""]), HudStyle.HP if h.heal else Color.WHITE, false)
	hud.show_forecast(DamageForecast.make(battle, battle.current, action, c))  # the prediction slides out off the HUD's side
	var hurt: BattleUnit = null
	for h in p.hits:  # the one on the aimed tile, else the first one hurt (a real-time blow can land on a foe that ran in beside the user)
		if not h.heal and h.target != battle.current and (hurt == null or h.tile == c):
			hurt = h.target
	angle_guide.show_for(battle, battle.current, hurt)  # where it stands against the target's facing, and the height
	_set_mode(Mode.CONFIRM)
	var o = grid.occupant(c)
	if o is BattleUnit:
		select(o)


func _perform() -> void:
	var bu := battle.current
	var r := await _resolve(bu, action, aim)
	action = null
	if not r.ok:
		hud.say(r.error.capitalize())
		CombatAudio.play(self, "ui_error")
		_player_commands()
		return
	if _check_end():
		return
	if rt != null and battle.current == bu and battle.is_charging(bu):  # a real-time charge ends the caster's turn, facing its spell
		hud.say("%s is charging. The turn ends." % bu.data.display_name)
		if animate:
			await get_tree().create_timer(0.5).timeout
		if is_inside_tree() and battle.current == bu and mode != Mode.OVER:
			end_turn()
		return
	_player_commands()


## Performs an action through the BattleController and shows it: the user's attack or cast animation,
## the numbers, hits and knockouts, a message. Used for the player and for enemies.
func _resolve(bu: BattleUnit, a: BattleAction, at: Vector2i) -> ActionResult:
	hud.hide_forecast()
	if angle_guide != null:
		angle_guide.hide_guide()
	_clear_previews()
	var foe := rt.clash_target(bu, a, at) if rt != null and battle.action_error(bu, a, at) == "" else null
	if foe != null:  # a real-time Clash: two units facing each other trade a frontal blow
		var c := await rt.clash(bu, foe)
		if not is_inside_tree() or mode == Mode.OVER:
			return ActionResult.refused("the battle is over")
		if c.get("dodged", false):
			return await _resolve_clash(bu, a, at, c)
	battle.no_counter = foe  # a clashed blow that landed: the clash was the counter, the Counter reaction does not fire on top
	var r := battle.perform(bu, a, at)
	battle.no_counter = null
	highlights.clear(TileHighlights.Kind.REACH)
	highlights.clear(TileHighlights.Kind.AREA)
	highlights.clear(TileHighlights.Kind.AIM)
	if not r.ok:
		return r
	_record(bu, r)
	var v: UnitView3D = views.get(bu)
	var anim := action_anim(a)
	if v:
		var look_at := bu.facing
		if v.animator.dirs8() and at != bu.cell:  # a character with all eight directions swings toward what it hits, diagonals included
			look_at = at - bu.cell
		v.face(board.screen_dir(look_at, bu.cell))
		v.act(anim)
		if animate:
			feedback.anticipate(bu, a, anim, at)  # the wind-up and the swing sound; the impact itself waits for the strike frame
			voice.on_strike(bu)  # an enemy's battle cry
	# units pushed back by the action slide to their new tile (or are placed at once without animation)
	for p in r.pushed:
		var pv: UnitView3D = views.get(p.unit)
		if animate and pv:
			create_tween().tween_property(pv, "position", board.top_point(p.to.x, p.to.y), WALK_STEP)
		else:
			_place(p.unit)
	if animate and v:
		# the numbers, hurt and knockouts show on the attacker's strike frame (the visible impact)
		var shown := [false]
		var show := func(_a = ""):
			if shown[0] or not is_inside_tree():
				return
			shown[0] = true
			_show_hits(bu, r, anim, at)
		v.struck.connect(show, CONNECT_ONE_SHOT)
		get_tree().create_timer(1.6).timeout.connect(show)  # in case the animation is interrupted
	else:
		_show_hits(bu, r, anim, at)
	var names := r.hits.map(func(h): return h.target.data.display_name)
	hud.say("%s used %s%s." % [bu.data.display_name, a.display_name(), (" on " + ", ".join(names)) if not names.is_empty() else ""]
		+ "".join(r.followups.map(func(f): return "  %s %s%s." % [f.unit.data.display_name, "counters" if f.label != "" else "follows up", " and misses" if f.hit.missed else ""]))
		+ ("  %s gained a skill level." % bu.data.display_name if r.skill_levels_gained > 0 else "")
		+ ("  %s learned %s for good!" % [bu.data.display_name, r.skill_learned.display_name] if r.skill_learned != null else "")
		+ ("  The %s breaks: the skill is %s's to keep." % [r.relic_broken.display_name, bu.data.display_name] if r.relic_broken != null else ""))
	_skill_training(bu, r)
	if not _fled_queue.is_empty():
		await _play_flees()
	return r


## The end of a Clash whose first blow was dodged: that blow is spent and misses (SP, the turn's action), and the last counter that was not
## dodged lands: its striker swings at the one who failed to dodge (a basic attack, cut by the front guard).
func _resolve_clash(bu: BattleUnit, a: BattleAction, at: Vector2i, c: Dictionary) -> ActionResult:
	battle.force_miss = c.first_defender
	var r := battle.perform(bu, a, at)
	battle.force_miss = null
	highlights.clear(TileHighlights.Kind.REACH)
	highlights.clear(TileHighlights.Kind.AREA)
	highlights.clear(TileHighlights.Kind.AIM)
	if not r.ok:
		return r
	_record(bu, r)
	_skill_training(bu, r)
	var by: BattleUnit = c.last_attacker
	var to: BattleUnit = c.last_defender
	var fu := battle.reaction_strike(by, to, 100, "Counter!")
	if fu != null:
		var bv: UnitView3D = views.get(by)
		if bv:
			bv.face(board.screen_dir(BattleController.dir_toward(by.cell, to.cell), by.cell))
			bv.act("attack")
		var fr := ActionResult.new()
		fr.ok = true
		fr.action = BattleAction.attack()
		fr.hits.append(fu.hit)
		hud.say("%s lands the blow on %s!" % [by.data.display_name, to.data.display_name])
		if animate and feedback != null:
			await get_tree().create_timer(0.18).timeout
			feedback.play_hits(by, fr, "attack", to.cell)
			await get_tree().create_timer(0.7).timeout
		elif fu.hit.knocked_out and views.has(to):
			views[to].play("ko")
			views[to].set_gray(0.45)
	if not _fled_queue.is_empty():
		await _play_flees()
	return r


## A telegraphed attack lands (BattleController.land_telegraphs): the marked tiles flash and everyone standing on them takes the blow.
func _land_telegraphs(bu: BattleUnit) -> void:
	var due: Array = battle.telegraphs.filter(func(t): return t.user == bu)
	var aims: Array = due.map(func(t): return t.aim)
	var results := battle.land_telegraphs(bu)
	show_warnings()  # the other casters' marks stay
	if not bu.is_down():
		for t in due:
			line_bolt(t)
			square_blast(t)
	for i in results.size():
		var r: ActionResult = results[i]
		if not r.ok:
			continue
		var v: UnitView3D = views.get(bu)
		if v:
			v.act("cast")
		_show_hits(bu, r, "heavy", aims[i] if i < aims.size() else bu.cell)
		hud.say("%s's judgment falls!" % bu.data.display_name)
	if animate:
		await get_tree().create_timer(1.2).timeout


## A line spell going off (Lightning Lance): its look's beam runs from where it was cast to the far end of the marked line, whether or not
## anyone is still standing on it. Returns whether a beam was drawn.
func line_bolt(t: Dictionary) -> bool:
	var a: BattleAction = t.action
	if a.skill == null or a.skill.is_physical() or SkillFx.num(a.skill, "line") <= 0 or feedback == null or feedback.fx_root == null or board == null:
		return false
	var look := SkillLook.art(a.skill)
	var from_cell: Vector2i = t.get("origin", t.user.cell)
	var end := from_cell
	for c in t.tiles:
		if (c - from_cell).length_squared() > (end - from_cell).length_squared():
			end = c
	if look == "" or end == from_cell:
		return false
	var up := Vector3(0, BOLT_HEIGHT, 0)
	var from := board.to_global(board.top_point(from_cell.x, from_cell.y)) + up
	var to := board.to_global(board.top_point(end.x, end.y)) + up
	EffectLibrary.beam(feedback.fx_root, look, from, to, BOLT_SECONDS, BOLT_THICK)
	EffectLibrary.burst(feedback.fx_root, look, to, 0.8)
	return true


## A square spell going off: its look bursts across the marked tiles, whether or not anyone is still on them. Returns whether it did.
func square_blast(t: Dictionary) -> bool:
	var a: BattleAction = t.action
	if a.skill == null or (SkillFx.num(a.skill, "square") <= 0 and not SkillShape.has_shape(a.skill)) or feedback == null or feedback.fx_root == null or board == null or t.tiles.is_empty():
		return false
	var look := SkillLook.art(a.skill)
	if look == "":
		return false
	var middle := Vector3.ZERO
	for i in t.tiles.size():
		var c: Vector2i = t.tiles[i]
		var at := board.to_global(board.top_point(c.x, c.y)) + Vector3(0, 0.45, 0)
		middle += at
		if i % 3 == 0:  # every third tile: enough to fill the square without crowding out the hit effects
			EffectLibrary.burst(feedback.fx_root, look, at, 1.0)
	EffectLibrary.burst(feedback.fx_root, look, middle / t.tiles.size() + Vector3(0, 0.3, 0), 2.6)
	return true


## Every charge still waiting marks its tiles.
func show_warnings() -> void:
	var tiles := []
	var curtained := []
	var next_wave := {}  ## caster -> its soonest mark: only that one gets the curtain of light; the waves after it show as plain red tiles
	for t in battle.telegraphs:
		if not next_wave.has(t.user):
			next_wave[t.user] = t
	for t in battle.telegraphs:
		for c in t.tiles:
			if not tiles.has(c):
				tiles.append(c)
			if wants_curtain(t.get("action")) and next_wave[t.user] == t and not curtained.has(c):
				curtained.append(c)
	highlights.show_cells(TileHighlights.Kind.WARNING, tiles, curtained)


## The fire on the board follows BattleController.fires (made when the first tile is lit).
func _sync_fire() -> void:
	if board == null:
		return
	if fire_trail == null:
		fire_trail = FireTrail.new()
		board.add_child(fire_trail)
	if animate and battle.fires.size() > _fires_heard:
		CombatAudio.play(self, "fire_ignite")
	_fires_heard = battle.fires.size()
	fire_trail.sync(board, battle.fires)


## Whether an action's damage tiles get the curtain of light: every skill's do (owner, Nov 28 2026); the basic attack and items keep the
## plain columns.
static func wants_curtain(a: BattleAction) -> bool:
	return a != null and a.skill != null and SkillFx.num(a.skill, "footsteps") <= 0


## A real-time charge whose countdown ran out lands now, whoever's turn it is (RealtimeBurst): everything waits while it plays.
func land_charge(t: Dictionary) -> void:
	var bu: BattleUnit = t.user
	var r := battle.land_charge(t)
	show_warnings()
	if (r.ok or r.error == "no valid target there") and not bu.is_down():
		if animate:
			CombatAudio.play(self, "charge_release")
		line_bolt(t)
		square_blast(t)
	if not r.ok:
		if r.error == "no valid target there" and not bu.is_down():  # everyone stepped off the marked tiles
			var cv: UnitView3D = views.get(bu)
			if cv:
				cv.act("cast")
			hud.say("%s's %s hits nothing." % [bu.data.display_name, t.action.display_name()])
		return
	var v: UnitView3D = views.get(bu)
	if v:
		v.act("cast")
	focus_cell(t.aim)
	hud.say("%s's %s goes off!" % [bu.data.display_name, t.action.display_name()])
	if animate:
		hud.callouts.callout("RELEASE", Color("#ffb070"), 44)
	_show_hits(bu, r, "cast", t.aim)
	if animate:
		await get_tree().create_timer(1.1).timeout
	if is_inside_tree() and not _fled_queue.is_empty():
		await _play_flees()


## A fleeing unit (Vesper at 40% HP): after the blow has shown, it throws a smoke bomb, says its line and is gone from the field.
func _play_flees() -> void:
	var queue := _fled_queue.duplicate()
	_fled_queue.clear()
	if animate:
		await get_tree().create_timer(1.1).timeout
	for bu in queue:
		var v: UnitView3D = views.get(bu)
		var yields := setup != null and setup.flee_style == "yield"  # the King: no smoke, he stays in view while he speaks
		if v != null and animate:
			if yields:
				v.hold("ko", 2)
			else:
				v.spawn_fx("smoke", v.position + Vector3(0, 0.1, 0), 1.6)
				v.spawn_fx("burst", v.position + Vector3(0, 0.5, 0), 1.3)
			if setup != null and not setup.flee_line.is_empty():
				bark.say(setup.flee_line[0], setup.flee_line[1], setup.flee_line[2], 2.2)
			if yields:
				await get_tree().create_timer(2.6).timeout
			var tw := create_tween()
			tw.tween_method(v.set_alpha, 1.0, 0.0, 0.8)
			await tw.finished
			if setup != null and not setup.flee_line.is_empty():
				await get_tree().create_timer(3.0).timeout
		if v != null:
			v.visible = false
	hud.turn_order.show_turns(battle.turns)


## Reinforcements whose round has come (BattleSetup.waves): they step out of the smoke on their cells (or the nearest free ones).
func _arrivals() -> void:
	if setup == null:
		return
	for i in setup.waves.size():
		var w: Dictionary = setup.waves[i]
		if _waves_done.has(i) or round < int(w.round):
			continue
		_waves_done[i] = true
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		var arrived: Array[BattleUnit] = []
		for e in w.enemies:
			var c := _free_near(e[1])
			if c == TacticalGrid.NO_CELL:
				continue
			if not setup.fixed_styles:
				EnemyStyles.assign(e[0], rng)
			var bu := add_enemy(e[0], c)
			if bu != null:
				arrived.append(bu)
				var v: UnitView3D = views[bu]
				v.face(board.screen_dir(bu.facing, bu.cell))
				if animate:
					v.set_alpha(0.0)
					v.spawn_fx("smoke", v.position + Vector3(0, 0.1, 0), 1.2)
					var tw := create_tween()
					tw.tween_method(v.set_alpha, 0.0, 1.0, 0.7)
		hud.turn_order.show_turns(battle.turns)
		if String(w.banner) != "":
			hud.say(String(w.banner))
		if animate and not arrived.is_empty():
			focus_cell(arrived[0].cell)
			var line: Array = w.line
			if not line.is_empty():
				await bark.say(line[0], line[1], line[2])
			else:
				await get_tree().create_timer(0.9).timeout


## A reinforcement (a war standard's soldier, the Hollow Heart's echo) steps out of the smoke on the free tile nearest `c`.
func spawn_enemy_near(data: EnemyData, c: Vector2i) -> BattleUnit:
	var cell := _free_near(c)
	if cell == TacticalGrid.NO_CELL:
		return null
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	EnemyStyles.assign(data, rng)
	var bu := add_enemy(data, cell)
	if bu != null:
		var v: UnitView3D = views[bu]
		v.face(board.screen_dir(bu.facing, bu.cell))
		if animate:
			v.set_alpha(0.0)
			v.spawn_fx("smoke", v.position + Vector3(0, 0.1, 0), 1.0)
			var tw := create_tween()
			tw.tween_method(v.set_alpha, 0.0, 1.0, 0.6)
		hud.turn_order.show_turns(battle.turns)
	return bu


## `c` itself when it can be stood on, else the nearest free tile within three.
func _free_near(c: Vector2i) -> Vector2i:
	for r in 4:
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if absi(dx) + absi(dy) != r:
					continue
				var n := c + Vector2i(dx, dy)
				if grid.in_bounds(n) and grid.can_stand(n) and not grid.is_occupied(n):
					return n
	return TacticalGrid.NO_CELL


## What an action did, shown on the board: effects from the attacker's sheet at the aimed tile (heavy:
## a ground eruption, cast: a magic circle and a burst, melee: a slash), the numbers, hurt and knockouts.
func _show_hits(bu: BattleUnit, r: ActionResult, anim: String, at: Vector2i) -> void:
	focus(float(bu.cell.y + at.y) / 2.0 + 0.5)
	for h in r.hits:  # a Phoenix Down: the fallen ally gets up (its picture leaves the knocked-out pose and the gray)
		if h.revived and views.has(h.target):
			(views[h.target] as UnitView3D).animator.revive()
			(views[h.target] as UnitView3D).set_gray(0.0)
	var v: UnitView3D = views.get(bu)
	if v and animate and board.in_bounds(at):
		var p := board.top_point(at.x, at.y)
		var own := r.action.skill.effect if r.action != null and r.action.skill != null else ""
		var dressed: bool = r.action != null and r.action.skill != null and r.action.category() != Proficiency.Category.PHYSICAL and SkillLook.art(r.action.skill) != "" and feedback != null
		if own != "" and not dressed:  # the skill's own effect replaces the default one for its animation
			v.spawn_fx(own, p + Vector3(0, 0.3, 0), 0.8)
		match "" if (own != "" or dressed) else anim:
			"heavy":
				v.spawn_fx("eruption", p)
				v.spawn_fx("smoke", p + Vector3(0, 0.05, 0), 0.7)  # dust thrown up by the impact
			"cast":
				v.spawn_fx("circle", p + Vector3(0, 0.02, 0))
				v.spawn_fx("burst", p + Vector3(0, 0.4, 0))
			"attack":
				if not v.slash_in_frames():
					v.spawn_fx("slash", p + Vector3(0, 0.3, 0), 0.8)
	if animate and feedback != null:  # hitstop, recoil, flash, particles, shake, numbers and sounds, all on this one instant
		feedback.play_hits(bu, r, anim, at)
		_juice(bu, r)
		_show_followups(r)
		return
	for h in r.hits:
		var tv: UnitView3D = views.get(h.target)
		if h.missed:
			_float(h.target, "Resisted" if h.resisted else "Miss", Color(0.75, 0.75, 0.8), true)
			continue
		var text := ""
		if h.amount > 0:
			text = ("+%d" % h.amount) if h.heal else str(h.amount)
		for n in h.notes:  # a cure, poison, a buff: named on screen (Chance! names its stat)
			text = n if text == "" else text + "  " + n
		if text != "":
			_float(h.target, text, (HudStyle.HP if h.heal else Color("#ffd27a")) if h.amount > 0 else Color(0.9, 0.9, 1.0), true)
		if tv == null:
			continue
		if h.knocked_out:
			tv.play("ko")
			tv.set_gray(0.45)
	for fu in r.followups:
		var ftv: UnitView3D = views.get(fu.hit.target)
		if fu.hit.knocked_out and ftv != null:
			ftv.play("ko")
			ftv.set_gray(0.45)


## The pincer's follow-ups, one after the other a beat after the blow: each ally across from the attacker turns to the target (the picture only),
## swings its basic attack, and the half-damage hit is shown like any other. Then it looks the way it did before.
func _show_followups(r: ActionResult) -> void:
	for fu in r.followups:
		await get_tree().create_timer(0.24).timeout
		if not is_inside_tree():
			return
		var fv: UnitView3D = views.get(fu.unit)
		var t: BattleUnit = fu.hit.target
		if fv != null:
			var d := Vector2i(signi(t.cell.x - fu.unit.cell.x), signi(t.cell.y - fu.unit.cell.y))
			fv.face(board.screen_dir(d, fu.unit.cell))
			fv.act("attack")
		feedback.number(fu.unit, fu.label if fu.label != "" else "Follow-up!", "note")
		CombatAudio.play(self, "swing_sword", 1.1)
		await get_tree().create_timer(0.18).timeout
		if not is_inside_tree():
			return
		var fr := ActionResult.new()
		fr.ok = true
		fr.action = BattleAction.attack()
		fr.hits.append(fu.hit)
		feedback.play_hits(fu.unit, fr, "attack", t.cell)
		await get_tree().create_timer(0.25).timeout
		if is_inside_tree() and fv != null and not fu.unit.is_down():
			fv.face(board.screen_dir(fu.unit.facing, fu.unit.cell))


## An enemy's turn, played by EnemyAI: walk, show the area it is about to hit, strike, end the turn.
func _enemy_turn(bu: BattleUnit) -> void:
	if rt != null and bu.team == 0 and bu.is_unruly():  # real time: it sprints by itself while the player bends its run, then acts
		await rt.rush(bu)
		if not is_inside_tree() or battle.current != bu or mode == Mode.OVER:
			return
		if bu.is_down():
			end_turn()
			return
	var p: EnemyAI.Plan = await EnemyAI.plan_async(battle, bu)  # time-sliced: the picture keeps moving while it thinks
	if not is_inside_tree() or battle.current != bu or mode == Mode.OVER:
		return
	if enemy_delay > 0.0:
		await get_tree().create_timer(enemy_delay * 0.5).timeout
	if p.moves():
		if rt != null:
			await rt.enemy_walk(bu, p.move_to)  # real time: it runs, the clock ticks, the party tracks it and may strike first
		else:
			await walk(bu, p.move_to)
	if not is_inside_tree() or battle.current != bu or mode == Mode.OVER:
		return
	if bu.is_down():  # struck down on the way (a charge that went off mid-run)
		end_turn()
		return
	if p.face != Vector2i.ZERO and battle.face(bu, p.face):  # it turns toward its target before striking
		var ev: UnitView3D = views.get(bu)
		if ev:
			ev.face(board.screen_dir(bu.facing, bu.cell))
		if enemy_delay > 0.0:
			await get_tree().create_timer(enemy_delay * 0.3).timeout
	if p.acts():
		if enemy_delay > 0.0:
			var area := battle.preview(bu, p.action, p.aim).area
			highlights.show_cells(TileHighlights.Kind.AREA, area.tiles, area.tiles if wants_curtain(p.action) else [])
			highlights.show_cells(TileHighlights.Kind.AIM, [p.aim])
			await get_tree().create_timer(enemy_delay).timeout
			if not is_inside_tree() or battle.current != bu:
				return
		EnemyAI._remember(bu, p.action)
		await _resolve(bu, p.action, p.aim)
		if _check_end():
			return
		# a skill that reopens the walk (Quick Jab): walk again with the move points left
		if battle.walk_budget >= 0 and not battle.moved and battle.current == bu:
			var again: EnemyAI.Plan = await EnemyAI.plan_async(battle, bu)
			if again.moves():
				if rt != null:
					await rt.enemy_walk(bu, again.move_to)
				else:
					await walk(bu, again.move_to)
			if not is_inside_tree() or battle.current != bu:
				return
	elif p.defend and battle.defend(bu):
		if views.has(bu):
			views[bu].set_guard(true)
		hud.say("%s takes a defensive stance." % bu.data.display_name)
		if animate:
			CombatAudio.play(self, "st_guard")
		if enemy_delay > 0.0:
			await get_tree().create_timer(enemy_delay * 0.5).timeout
		if _check_end():
			return
		next_turn()
		return
	else:
		hud.say("%s %s." % [bu.data.display_name, "advances" if p.moves() else "waits"])
	if enemy_delay > 0.0:
		await get_tree().create_timer(enemy_delay).timeout
	if is_inside_tree() and battle.current == bu and mode != Mode.OVER:
		end_turn()








## Shows a unit on the Target card (bottom left); the acting unit stays on the right card. null, or the
## acting unit itself, hides the Target card.
func select(bu: BattleUnit) -> void:
	_show_reach_of(bu)
	selected = bu
	hud.target_card.show_unit(bu if bu != battle.current else null)
	if bu != null and bu == battle.current:
		hud.card.show_unit(bu)


## A click on an enemy on the player's turn lights every tile it could strike next turn (its walk, then its attack); another click on it,
## or on anyone else, puts the overlay back to what it was.
func _show_reach_of(bu: BattleUnit) -> void:
	if battle == null or highlights == null:
		return
	if bu != null and bu.team != 0 and not bu.is_down() and mode in [Mode.MOVE, Mode.IDLE] and bu != reach_of:
		_refresh_threat()
		reach_of = bu
		highlights.show_cells(TileHighlights.Kind.THREAT, battle.threat_cells_of(bu))
		hud.say("%s can reach the red tiles next turn (click it again to clear)." % bu.data.display_name)
	elif reach_of != null:
		_refresh_threat()


# ---------- the end ----------

func _check_end() -> bool:
	if battle.outcome == BattleController.Outcome.ONGOING:
		return false
	_set_mode(Mode.OVER)
	highlights.clear_all()
	hud.bars.current = null
	var won := battle.outcome == BattleController.Outcome.WON
	if won:  # the grade, and the bonus XP it adds to the pool before the pool is handed out
		rating.finish(battle.summary, battle.enemies.size(), round, momentum.best_chain)
		battle.summary.rating = rating
		battle.summary.exp_bonus = rating.bonus_for(battle.summary.exp_pool)
		battle.summary.exp_pool += battle.summary.exp_bonus
		if setup != null and setup.map_id != "":
			battle.summary.new_best = game.campaign.record_grade(setup.map_id, rating.grade)
	commit_story_win(game, setup, battle.outcome)  # a story mission won: the map, its unlocks and the story it still owes, before the autosave
	if battle.outcome != BattleController.Outcome.LOST and bond_table != null:
		battle.summary.chassis_learned = chassis_field.learned.duplicate() if chassis_field != null else []
		battle.summary.bond_ups = bond_table.commit(game.campaign, won)  # what fighting side by side earned (a lost battle gives it back anyway)
	battle.summary.collection_have = SkillCollection.collected(game)
	battle.summary.collection_total = SkillCollection.total()
	summary = CampaignFlow.finish_battle(game, battle)  # a replay earns and saves like any battle
	if battle.outcome == BattleController.Outcome.LOST:
		# a lost battle earns nothing (owner, Nov 2026): the skill progress, XP and relics made in it are taken back, whether the player retries or leaves
		var back := SaveCodec.decode(_start_snapshot)
		if back.ok:
			game = back.game
			GameSession.game = game
			SaveSystem.save_slot(SaveSystem.AUTOSAVE, game)
	Codex.record(game.campaign, battle.enemies, _place_name())  # the foes met go into the codex, won or lost
	SaveSystem.save_slot(SaveSystem.AUTOSAVE, game)  # with them
	if setup != null:
		var lost := "World map" if setup.world else "Try again"
		hud.return_button.text = "Continue" if won else lost
	else:
		hud.return_button.text = "Return to the barracks"
	if animate:
		_end_show(won)  # the last blow is seen, then the fanfare and the results
	else:
		hud.show_result(summary)
		for bu in views:
			if not bu.is_down() and bu.team == 0 and won:
				views[bu].play("victory")
	return true


## The end of the battle, played out: the music stops on the last blow, a beat for it to land, the party's victory pose and the
## fanfare (or the defeat sting), then the results.
func _end_show(won: bool) -> void:
	music.stop(0.4)
	hud.palette.hide_palette()
	await get_tree().create_timer(RESULT_DELAY if won else RESULT_DELAY * 1.3, true, false, true).timeout
	if not is_inside_tree():
		return
	end_slowmo()
	if speed != 1.0:
		Engine.time_scale = 1.0  # the results play at their own pace
	for bu in views:
		if not bu.is_down() and bu.team == 0 and won:
			views[bu].play("victory")
	if won:
		music.play("victory_fanfare", false, "results_loop", 0.0)
	else:
		music.play("defeat_sting", false, "", 0.0)
	hud.show_result(summary)


const RESULT_DELAY := 1.5  ## seconds (real time) between the last blow and the results


## A story step won (not a replay): clears the map and opens what it unlocks, before the autosave (CampaignFlow.finish_battle). The story maps
## (map_1 to map_11) are started as skirmish replays while the new story is unwritten, so they count by their id: winning one is its first clear
## (without this chapters two and three could never open, and the base never grew past its first upgrade).
static func commit_story_win(g: SaveGame, s: BattleSetup, outcome: BattleController.Outcome) -> void:
	if g == null or s == null or outcome != BattleController.Outcome.WON or s.map_id == "":
		return
	if s.replay and not s.map_id.begins_with("map_"):
		return
	WorldData.clear_map(g.campaign, s.map_id)


## The result panel's button: a battle won goes on to `on_win`; one lost goes back to the world map, or is fought again.
func _after_battle() -> void:
	if setup != null and battle.outcome == BattleController.Outcome.WON and setup.on_win != "":
		GameSession.game = game
		SceneFade.go(get_tree(), setup.on_win)
	elif setup != null and battle.outcome == BattleController.Outcome.LOST and setup.world:
		SceneFade.go(get_tree(), "res://scenes/world_map.tscn")
	elif setup != null and battle.outcome == BattleController.Outcome.LOST:
		pending_game = game
		pending_setup = setup
		get_tree().reload_current_scene()
	else:
		SceneFade.go(get_tree(), "res://scenes/barracks.tscn")


# ---------- drawing ----------

func _build_world() -> void:
	var map := Terrain.load_map(map_path)
	map_data = map
	board = Board3D.new()
	board.name = "Board"
	add_child(board)
	board.setup(map)
	grid = TacticalGrid.from_map(map)
	highlights = TileHighlights.new(board)
	highlights.name = "Highlights"
	add_child(highlights)
	angle_guide = AngleGuide.new(board)
	add_child(angle_guide)
	fx = Node3D.new()
	fx.name = "Numbers"
	add_child(fx)
	feedback = HitFeedback.new()
	feedback.name = "HitFeedback"
	add_child(feedback)
	feedback.setup(board, fx, views)
	voice = EnemyVoice.new()
	voice.views = views
	add_child(voice)
	feedback.landed.connect(func(h: ActionResult.Hit): voice.on_hit(h, battle.all_units()))


const GHOST_ALLY := Color(0.45, 0.78, 1.0, 0.55)  ## the see-through silhouette of a hidden unit: blue for Alaric's side
const GHOST_FOE := Color(1.0, 0.42, 0.36, 0.55)  ## ... red for the enemy


func _add_view(bu: BattleUnit) -> void:
	if views.has(bu):
		return
	var v := UnitView3D.new()
	board.add_child(v)
	v.setup(UnitLook.sheet_for(bu.data), UnitLook.tint_for(bu.data))
	v.set_chassis_look(ChassisLook.worn(bu.data))  # the chassis's colours and hat
	board.add_upright(v)
	v.set_ghost(GHOST_ALLY if bu.team == 0 else GHOST_FOE)  # seen through the ground when it hides the unit
	views[bu] = v
	_place(bu)
	battle.face_nearest_foe(bu)
	v.face(board.screen_dir(bu.facing, bu.cell))


func _place(bu: BattleUnit) -> void:
	var v: UnitView3D = views.get(bu)
	if v:
		v.position = board.top_point(bu.cell.x, bu.cell.y)
		v.set_wading(grid.terrain(bu.cell) == "w")




## A sword where an enemy fell: the owner's sword sprite, slightly transparent, bobbing a little with a faint glow, tagged with the
## style and stance it carries. Height SWORD_HEIGHT world units (the King is about 1.9, a tile is 1): shorter than the King and about
## 0.4 of a tile wide (the tile rule).
const SWORD_HEIGHT := 1.1
const SWORD_ALPHA := 0.7
var sword_views := {}  ## cell -> Node3D


## An enemy fell and left a relic (RelicDrop): said under the turn bar and floated over where it stood.
func _on_relic_dropped(relic: RelicItem, from: BattleUnit) -> void:
	hud.say("%s dropped %s. It is in the inventory: equip it at the base." % [from.data.display_name, relic.display_name])
	if animate and views.has(from):
		_float(from, "Relic: %s" % relic.skill.display_name, Color("#8fd4ff"), true)


func _on_sword_dropped(cell: Vector2i, geometry: int, stance: int) -> void:
	var n := Node3D.new()
	n.position = board.top_point(cell.x, cell.y)
	board.add_child(n)
	var sw := Sprite3D.new()
	sw.texture = load("res://assets/props/sword_drop.png")
	sw.pixel_size = SWORD_HEIGHT / sw.texture.get_height()
	sw.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sw.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sw.transparency = 0.0
	sw.shaded = false
	sw.modulate = Color(1, 1, 1, SWORD_ALPHA)
	sw.offset = Vector2(0, sw.texture.get_height() / 2.0)
	sw.position.y = 0.12
	sw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(sw)
	var light := OmniLight3D.new()
	light.light_color = Color(0.5, 0.75, 1.0)
	light.light_energy = 0.9
	light.omni_range = 1.6
	light.position.y = 0.5
	n.add_child(light)
	var tag := Label3D.new()
	tag.text = "%s · %s" % [StanceRules.style_name(geometry), StanceRules.stance_name(stance)]
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.font = Typography.ui("semibold")  # the world labels use the same Inter as the HUD
	tag.pixel_size = 0.0055
	tag.font_size = 34
	tag.outline_size = 12
	tag.modulate = Color(0.8, 0.9, 1.0)
	tag.position.y = SWORD_HEIGHT + 0.3
	n.add_child(tag)
	sword_views[cell] = n
	if animate:
		sw.modulate.a = 0.0
		var tw := sw.create_tween()
		tw.tween_property(sw, "modulate:a", SWORD_ALPHA, 0.4)
		var bob := sw.create_tween().set_loops()
		bob.tween_property(sw, "position:y", 0.24, 1.2).set_trans(Tween.TRANS_SINE)
		bob.tween_property(sw, "position:y", 0.12, 1.2).set_trans(Tween.TRANS_SINE)


var glint_views := {}  ## cell -> the glint marking a hidden find (BattleController.treasures)


## A faint gold twinkle over a hidden find: something lies there; what, the unit that ends its turn on it finds out.
func _add_glint(cell: Vector2i) -> void:
	var n := Node3D.new()
	n.position = board.top_point(cell.x, cell.y)
	board.add_child(n)
	var star := Label3D.new()
	star.text = "✦"
	star.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	star.font_size = 120
	star.pixel_size = 0.0065
	star.outline_size = 18
	star.outline_modulate = Color(1.0, 0.55, 0.1, 0.55)
	star.modulate = Color(1.0, 0.9, 0.55, 0.95)
	star.position.y = 0.55
	n.add_child(star)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.82, 0.45)
	light.light_energy = 0.6
	light.omni_range = 1.3
	light.position.y = 0.4
	n.add_child(light)
	glint_views[cell] = n
	if animate:
		var tw := star.create_tween().set_loops()
		tw.tween_property(star, "modulate:a", 0.35, 0.9).set_trans(Tween.TRANS_SINE)
		tw.tween_property(star, "modulate:a", 0.95, 0.9).set_trans(Tween.TRANS_SINE)
		var bob := star.create_tween().set_loops()
		bob.tween_property(star, "position:y", 0.75, 1.3).set_trans(Tween.TRANS_SINE)
		bob.tween_property(star, "position:y", 0.55, 1.3).set_trans(Tween.TRANS_SINE)


## A party unit ended its turn on a hidden find: the item is named over it and the glint flies off.
func _on_treasure_found(bu: BattleUnit, cell: Vector2i, it: ConsumableItem) -> void:
	hud.say("%s found a %s!" % [bu.data.display_name, it.display_name])
	if views.has(bu):
		_float(bu, "Found: %s" % it.display_name, Color(1.0, 0.86, 0.45), true)
	if animate:
		CombatAudio.play(self, "treasure")
	var n: Node3D = glint_views.get(cell)
	glint_views.erase(cell)
	if n == null:
		return
	if animate:
		var tw := n.create_tween()
		tw.tween_property(n, "position:y", n.position.y + 2.0, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(n.queue_free)
	else:
		n.queue_free()


## A player unit ended its turn on the sword: it rises quickly above the unit, fading, and is gone; the style and stance are that unit's now.
func _on_sword_collected(bu: BattleUnit, cell: Vector2i, geometry: int, stance: int, is_new: bool) -> void:
	var n: Node3D = sword_views.get(cell)
	sword_views.erase(cell)
	var what := "%s · %s" % [StanceRules.style_name(geometry), StanceRules.stance_name(stance)]
	hud.say("%s took the sword: %s%s" % [bu.data.display_name, what, " is unlocked for %s!" % bu.data.display_name if is_new else " (already known)."])
	if n == null:
		return
	if animate:
		CombatAudio.play(self, "sword_get")
		var sw := n.get_child(0) as Sprite3D
		var tw := n.create_tween().set_parallel(true)
		tw.tween_property(n, "position:y", n.position.y + 2.6, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(sw, "modulate:a", 0.0, 0.45)
		tw.chain().tween_callback(n.queue_free)
	else:
		n.queue_free()




func _float(bu: BattleUnit, text: String, col: Color, rises: bool) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = HudStyle.font(true)
	l.font_size = 44
	l.outline_size = 12
	l.modulate = col
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.pixel_size = 0.011
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = false
	l.render_priority = 10
	l.position = board.top_point(bu.cell.x, bu.cell.y) + Vector3(0, 2.3, 0)
	l.set_meta("preview", not rises)
	fx.add_child(l)
	if rises and animate:
		var tw := l.create_tween().set_parallel()
		tw.tween_property(l, "position:y", l.position.y + 0.6, 0.8)
		tw.tween_property(l, "modulate:a", 0.0, 0.8).set_delay(0.4)
		tw.chain().tween_callback(l.queue_free)
	elif rises:
		l.queue_free()


func _clear_previews() -> void:
	for l in fx.get_children():
		if l.get_meta("preview", false):
			l.queue_free()


## Centres the battlefield in the screen space the HUD leaves free at the fixed camera (lock_camera). The camera
## stays there for the whole battle.
func frame_board() -> void:
	if board == null or board.cam == null:
		return
	var view := get_viewport().get_visible_rect().size
	board.target = Vector3(board.map.w / 2.0, 0.6, board.map.d / 2.0)  # a scrolled view leaves the target off centre
	lock_camera(board, view)
	scroll_range = board.scroll_range(free_rect(view), view)
	scroll_range_x = board.scroll_range(free_rect(view), view, 0)
	scrolling = _z_scrolls() or _x_scrolls()
	if scrolling:  # a map bigger than the screen: the camera follows the action over it (same lens, angle and distance)
		if not _scroll_started:
			_scroll_started = true
			var k := battle.deployment.king if battle != null and battle.deployment != null else null
			_goal_z = float(k.cell.y) + 0.5 if k != null else board.map.d / 2.0
			_goal_x = float(k.cell.x) + 0.5 if k != null else board.map.w / 2.0
			_cam_z = _goal_z
			_cam_x = _goal_x
		if _z_scrolls():
			_goal_z = clampf(_goal_z, scroll_range.x, scroll_range.y)
			_cam_z = clampf(_cam_z, scroll_range.x, scroll_range.y)
		if _x_scrolls():
			_goal_x = clampf(_goal_x, scroll_range_x.x, scroll_range_x.y)
			_cam_x = clampf(_cam_x, scroll_range_x.x, scroll_range_x.y)
		board.scroll_to(_cam_z, scroll_range, free_rect(view), view, _cam_x, scroll_range_x)


## Turns the view a quarter-turn around the board (Z / C; owner, Nov 2026): the same lens, angle and distance, only the side the
## board is seen from changes. Nothing in the battle changes: every unit keeps its tile and the way it faces, and its sprite
## shows that same facing as seen from the new side. A long map scrolls along whichever way its long side now runs.
func turn_view(steps: int) -> void:
	if board == null or board.cam == null:
		return
	board.rotate_view(steps)
	frame_board()
	refresh_facings()
	hud.say("View %d of 4  ·  Z / C turn the view." % (posmod(board.rot - 1, 4) + 1))


## Re-shows every unit's facing for the current view (after a turn of the camera). Only the drawing changes.
func refresh_facings() -> void:
	for bu in views:
		var v: UnitView3D = views[bu]
		if is_instance_valid(v) and bu.on_field:
			v.face(board.screen_dir(bu.facing, bu.cell))


## A map wider than the screen scrolls along its long side (owner, Nov 2026: the one exception to the static camera besides the base).
## `scroll_range` is the (min, max) camera position along it (Board3D.scroll_range), `scrolling` is false for a map that fits.
var scroll_range := Vector2(INF, -INF)
var scroll_range_x := Vector2(INF, -INF)  ## the same for the depth (board x): boards deeper than the screen (owner, Nov 2026: up to 30 x 30)
var scrolling := false  ## either axis scrolls
var _cam_x := 0.0
var _goal_x := 0.0
var _scroll_started := false
var _cam_z := 0.0  ## where the camera is aimed along the long side now
var _goal_z := 0.0  ## where it is heading (the acting unit, the walk, the aimed tile, the keys)
var _mouse_seen := false  ## the mouse has moved, so its position means something (edge scrolling)
const SCROLL_EASE := 7.0  ## how fast the camera catches up with its goal (per second)
const SCROLL_KEYS := 14.0  ## tiles per second with the arrow keys or A / D
const SCROLL_EDGE := 28.0  ## pixels from the side of the screen where the mouse scrolls it (at 1080p)


## Sends the camera toward the tile column `z` (clamped to the board). A no-op on a map that fits.
func focus(z: float) -> void:
	if _z_scrolls():
		_goal_z = clampf(z, scroll_range.x, scroll_range.y)


func focus_cell(c: Vector2i) -> void:
	focus(float(c.y) + 0.5)
	if _x_scrolls():
		_goal_x = clampf(float(c.x) + 0.5, scroll_range_x.x, scroll_range_x.y)


func _z_scrolls() -> bool:
	return scroll_range.x <= scroll_range.y


func _x_scrolls() -> bool:
	return scroll_range_x.x <= scroll_range_x.y


var _status_clock := 0.0
var fire_trail: FireTrail  ## the burning tiles on the board
var _fires_heard := 0  ## how many tiles burned when the fire last sounded


## What every unit shows of its statuses (the floating marks): fed from the units' own state, a few times a second.
func _sync_statuses() -> void:
	for bu in views:
		var v: UnitView3D = views[bu]
		if is_instance_valid(v) and v.status_fx != null:
			v.status_fx.set_statuses(bu.statuses if bu.on_field and bu.hp > 0 else {})


func _process(delta: float) -> void:
	_status_clock -= delta
	if _status_clock <= 0.0:
		_status_clock = 0.12
		_sync_statuses()
	if not scrolling or board == null or board.cam == null:
		return
	if rt != null and rt.phase == RealtimeBurst.Phase.BURST:  # WASD and the arrows steer the runner; the camera follows it
		var k := 1.0 - exp(-SCROLL_EASE * delta)
		var was := Vector2(_cam_z, _cam_x)
		_cam_z = lerpf(_cam_z, _goal_z, k) if _z_scrolls() else _cam_z
		_cam_x = lerpf(_cam_x, _goal_x, k) if _x_scrolls() else _cam_x
		if was.distance_to(Vector2(_cam_z, _cam_x)) > 0.0005:
			var vw := get_viewport().get_visible_rect().size
			board.scroll_to(_cam_z, scroll_range, free_rect(vw), vw, _cam_x, scroll_range_x)
		return
	# the keys and the mouse at the screen's edge move the view the way they point on screen: left / right (arrows, A / D) and
	# up / down (arrows, W / S), each moving whichever board axis runs that way on screen in this view, if that axis scrolls
	var across := board.scroll_across()  # the long side (z) runs across the screen; the depth (x) then runs up it
	var h := 0.0
	var v := 0.0
	var aiming := rt != null and (mode in [Mode.AIM, Mode.CONFIRM] or rt.phase == RealtimeBurst.Phase.RUSH)  # there the same keys steer
	if Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A):
		h -= 1.0
	if Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D):
		h += 1.0
	if Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W):
		v -= 1.0
	if Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S):
		v += 1.0
	if aiming:
		h = 0.0
		v = 0.0
	var view := get_viewport().get_visible_rect().size
	if _mouse_seen and h == 0.0 and v == 0.0:
		var mp := get_viewport().get_mouse_position()
		var edge := SCROLL_EDGE * view.y / 1080.0
		if mp.y >= 0.0 and mp.y <= view.y and mp.x >= 0.0 and mp.x <= view.x:
			h = -1.0 if mp.x < edge else (1.0 if mp.x > view.x - edge else 0.0)
			v = -1.0 if mp.y < edge else (1.0 if mp.y > view.y - edge else 0.0)
	var zs := board.z_on_screen()
	var xs := board.x_on_screen()
	var zstep := (h * signf(zs.x)) if across else (v * signf(zs.y))  # which way +z runs on screen in this view
	var xstep := (v * signf(xs.y)) if across else (h * signf(xs.x))
	if zstep != 0.0 and _z_scrolls():
		_goal_z = clampf(_goal_z + zstep * SCROLL_KEYS * delta, scroll_range.x, scroll_range.y)
	if xstep != 0.0 and _x_scrolls():
		_goal_x = clampf(_goal_x + xstep * SCROLL_KEYS * delta, scroll_range_x.x, scroll_range_x.y)
	var moved := false
	if _z_scrolls() and absf(_goal_z - _cam_z) > 0.004:
		_cam_z = lerpf(_cam_z, _goal_z, 1.0 - exp(-SCROLL_EASE * delta))
		if absf(_goal_z - _cam_z) <= 0.004:
			_cam_z = _goal_z
		moved = true
	if _x_scrolls() and absf(_goal_x - _cam_x) > 0.004:
		_cam_x = lerpf(_cam_x, _goal_x, 1.0 - exp(-SCROLL_EASE * delta))
		if absf(_goal_x - _cam_x) <= 0.004:
			_cam_x = _goal_x
		moved = true
	if moved:
		board.scroll_to(_cam_z, scroll_range, free_rect(view), view, _cam_x, scroll_range_x)


## The one camera position (the owner's rule): the fixed lens, angle and distance, the board centred in the
## screen space between the battle HUD's top and bottom bands. Story scenes use it too, so the view does not
## move when a scene turns into a battle. It never pans, zooms or turns.
static func lock_camera(b: Board3D, view: Vector2) -> void:
	b.frame_rect(free_rect(view), view)


## The screen space between the battle HUD's top and bottom bands (and a margin at the sides): where the board is framed.
static func free_rect(view: Vector2) -> Rect2:
	var scale := view.y / 1080.0  # the HUD is laid out at 1080p and scales with the screen
	return Rect2(Vector2(80, BattleHud.TOP_BAND) * scale, Vector2(view.x - 160 * scale, view.y - (BattleHud.TOP_BAND + BattleHud.BOTTOM_BAND) * scale))


func _set_mode(m: Mode) -> void:
	mode = m
	if m != Mode.IDLE and highlights != null:
		highlights.clear(TileHighlights.Kind.FACE)  # the facing tiles belong to the idle moment after a move
	if m != Mode.CONFIRM and hud != null:
		hud.hide_forecast()  # the prediction stays only while a tile is aimed
		angle_guide.hide_guide()


# ---------- camera and taps ----------

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		_mouse_seen = true
		if hud != null and board != null:
			hud.show_tile(BattleHud.tile_text(grid, board.pick(e.position)) if mode != Mode.OVER else "")
	if e is InputEventKey and e.pressed:
		match e.keycode:
			KEY_ESCAPE: back_or_pause()
			KEY_P: open_pause()
			KEY_Q: turn_current(-1)
			KEY_E: turn_current(1)
			KEY_Z: turn_view(-1)
			KEY_C: turn_view(1)
			KEY_F: toggle_surge()
			KEY_T: toggle_threat()
			KEY_TAB: cycle_speed()
			KEY_M:  # music on or off
				music.set_muted(not BattleMusic.muted)
				hud.say("Music %s." % ("off" if BattleMusic.muted else "on"))
			KEY_N:  # sound effects on or off
				CombatAudio.muted = not CombatAudio.muted
				BattleMusic.save_settings()
				hud.say("Sound effects %s." % ("off" if CombatAudio.muted else "on"))
			KEY_F6:  # accessibility: camera shake on or off
				HitFeedback.reduce_shake = not HitFeedback.reduce_shake
				HitFeedback.save_settings()
				hud.say("Camera shake %s." % ("off" if HitFeedback.reduce_shake else "on"))
			KEY_F8:  # graphics quality: Low, Medium, High (the full look)
				Board3D.quality = (Board3D.quality + 1) % 3
				Board3D.save_quality()
				board.apply_quality()
				LookPost.apply_to(self)
				hud.say("Graphics: %s (F8 changes it)." % Board3D.QUALITY_NAMES[Board3D.quality])
			KEY_F7:  # accessibility: white hit flashes on or off
				HitFeedback.reduce_flash = not HitFeedback.reduce_flash
				HitFeedback.save_settings()
				hud.say("Hit flashes %s." % ("off" if HitFeedback.reduce_flash else "on"))
	elif e is InputEventScreenTouch:
		if e.pressed:
			_touches[e.index] = e.position
			if _touches.size() == 1:
				_drag = e.position
				_moved_finger = false
			elif _touches.size() == 2:
				_moved_finger = true  # a second finger is never a tap
		else:
			_touches.erase(e.index)
			if _touches.is_empty():
				if _drag != null and not _moved_finger:
					_tap(e.position)
				_drag = null
	elif e is InputEventScreenDrag:
		_touches[e.index] = e.position
		if _drag != null and _touches.size() == 1:
			var dv: Vector2 = e.position - _drag
			if not _moved_finger and absf(dv.x) + absf(dv.y) > 10:
				_moved_finger = true
			# a drag is never a tap; it does not move the camera (the camera is static)




func _tap(screen_pos: Vector2) -> void:
	if mode == Mode.BUSY or mode == Mode.OVER or mode == Mode.ENEMY:
		return
	var c := board.pick(screen_pos)
	if c != TacticalGrid.NO_CELL:
		tap_cell(c)


# ---------- Momentum, Surge, the grade, and the moments that make a blow count ----------

## Takes a performed action into the Momentum gauge and the battle's rating (the rules side: it runs with or without animation).
func _record(bu: BattleUnit, r: ActionResult) -> void:
	momentum.on_action(bu, r, bu.team == 0 and not bu.is_unruly())
	rating.on_action(bu, r)
	if r.surged:
		_surge_aura(bu, false)
		_surge_for = null
	_refresh_gauge()


func _refresh_gauge() -> void:
	if hud == null or hud.gauge == null or battle == null:
		return
	hud.gauge.show_state(momentum, _can_surge(), _surge_for != null)


func _can_surge() -> bool:
	var bu := battle.current
	return bu != null and bu.team == 0 and not bu.is_unruly() and not battle.acted and momentum.is_full() \
		and mode in [Mode.IDLE, Mode.MOVE, Mode.AIM, Mode.CONFIRM]


func _on_momentum_full() -> void:
	if not animate:
		return
	CombatAudio.play(self, "surge_ready")
	hud.callouts.callout("MOMENTUM MAX", Color("#ffd86a"), 46, 0.9)


## SURGE (F or the button): the acting player unit spends the full gauge; its next damaging action this turn cannot miss and is
## critical on every target (BattleController.surge_unit). Pressed again before attacking, the Surge is called off and the gauge
## comes back; so does it when the turn ends unused. Returns true when something changed.
func toggle_surge() -> bool:
	var bu := battle.current
	if bu == null or bu.team != 0 or bu.is_unruly() or not (mode in [Mode.IDLE, Mode.MOVE, Mode.AIM, Mode.CONFIRM]):
		return false
	if _surge_for == bu:
		battle.surge_unit = null
		_surge_for = null
		momentum.refund()
		_surge_aura(bu, false)
		hud.say("Surge called off.")
		if animate:
			CombatAudio.play(self, "ui_back")
	elif _can_surge() and momentum.spend():
		battle.surge_unit = bu
		_surge_for = bu
		_surge_aura(bu, true)
		hud.say("%s surges: the next attack cannot miss and is critical!" % bu.data.display_name)
		if animate:
			CombatAudio.play(self, "surge")
			hud.callouts.callout("SURGE", Color("#ff9a3d"), 64)
			hud.callouts.flash(Color(1.0, 0.7, 0.3, 0.3), 0.35)
	else:
		return false
	_refresh_gauge()
	if mode == Mode.CONFIRM and aim != TacticalGrid.NO_CELL:
		_aim_at(aim)  # the forecast follows: 100% to hit, a sure critical
	return true


## The glow on a unit a Surge is armed on: embers rising round it and a warm light, until the blow is struck or the Surge is called off.
func _surge_aura(bu: BattleUnit, on: bool) -> void:
	var v: UnitView3D = views.get(bu)
	if v == null or not is_instance_valid(v):
		return
	var old := v.get_node_or_null("SurgeAura")
	if old != null:
		old.queue_free()
	if not on or not animate:
		return
	var n := Node3D.new()
	n.name = "SurgeAura"
	v.add_child(n)
	var ps := CPUParticles3D.new()
	ps.amount = 20
	ps.lifetime = 0.8
	ps.mesh = HitFeedback._quad_mesh(0.11)
	ps.material_override = HitFeedback._material("magic")
	ps.color = Color(1.0, 0.55, 0.15)
	ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	ps.emission_sphere_radius = 0.5
	ps.direction = Vector3.UP
	ps.spread = 12.0
	ps.gravity = Vector3(0, 1.2, 0)
	ps.initial_velocity_min = 0.8
	ps.initial_velocity_max = 1.6
	ps.scale_amount_min = 0.6
	ps.scale_amount_max = 1.3
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 1))
	ramp.set_color(1, Color(1, 1, 1, 0))
	ps.color_ramp = ramp
	ps.position.y = 0.3
	n.add_child(ps)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.6, 0.25)
	light.light_energy = 0.45
	light.omni_range = 1.4
	light.position.y = 0.9
	n.add_child(light)


## What makes a blow count, at the moment it lands (presentation only; BattleController has already decided everything): the
## callouts (SURGE, CRITICAL, PINCER, DOUBLE KO), a beat of slow motion and a shake on a knockout, the XP an enemy was worth
## rising off it, and the finishing blow of the battle: a longer slow motion, a white flash and its own callout.
func _juice(bu: BattleUnit, r: ActionResult) -> void:
	var ours := bu.team == 0
	var crit := false
	var kos := 0
	var ally_fell := false
	var heavy := false
	for h in r.hits:
		if h.heal or h.missed or h.amount <= 0:
			continue
		crit = crit or h.crit
		heavy = heavy or h.amount * 5 >= h.target.max_hp() * 2  # 40% of its life in one blow
		if h.knocked_out:
			if h.target.team != bu.team:
				kos += 1
			ally_fell = ally_fell or h.target.team == 0
			_xp_pop(h.target)
	var pincer := false
	for f in r.followups:
		if f.hit.missed or f.hit.amount <= 0:
			continue
		pincer = pincer or f.label == ""  # a Counter (real-time reaction) is not a pincer: no PINCER callout for it
		if f.hit.knocked_out:
			kos += 1
			ally_fell = ally_fell or f.hit.target.team == 0
			_xp_pop(f.hit.target, 0.9)
	var final_blow := battle.outcome != BattleController.Outcome.ONGOING
	var said := false
	if final_blow and battle.outcome == BattleController.Outcome.WON:
		hud.callouts.callout("FINISHING BLOW", Color("#ffe27a"), 72, 1.1)
		hud.callouts.flash(Color(1, 1, 1, 0.6), 0.5)
		feedback.shake(Vector2(1, 0.4), 0.12, 0.3)
		slowmo(0.22, 0.75)
		said = true
	else:
		if r.surged:
			hud.callouts.callout("SURGE!", Color("#ff9a3d"), 66)
			hud.callouts.flash(Color(1.0, 0.75, 0.35, 0.4), 0.3)
			feedback.shake(Vector2(1, 0.3), 0.1, 0.24)
			said = true
		elif crit:
			hud.callouts.callout("CRITICAL!", Color("#ff6a3d") if ours else Color("#ff4a4a"), 58)
			said = true
		if pincer:
			hud.callouts.callout("PINCER!", Color("#7fe6ff"), 54)
			said = true
		if kos >= 2:
			hud.callouts.callout(["", "", "DOUBLE KO!", "TRIPLE KO!"][kos] if kos <= 3 else "RAMPAGE!", Color("#ffe27a"), 62)
			said = true
		if kos > 0 or ally_fell:
			feedback.shake(Vector2(1, 0.3), 0.07 if not r.surged else 0.1, 0.2)
			slowmo(0.35, 0.22 if kos < 2 else 0.34)
		elif heavy:
			feedback.shake(Vector2(1, 0.2), 0.045)
	if said:
		CombatAudio.play(self, "callout")


## "+N XP" rising off a beaten enemy, in gold, a moment after it falls.
func _xp_pop(target: BattleUnit, delay := 0.55) -> void:
	if not (target.data is EnemyData) or target.team == 0:
		return
	var xp := (target.data as EnemyData).exp_reward
	if xp <= 0:
		return
	await get_tree().create_timer(delay, true, false, true).timeout
	if is_inside_tree() and feedback != null:
		var l := feedback.number(target, "+%d XP" % xp, "note", 1.1)
		if l != null:
			l.modulate = HudStyle.XP


## A beat of slow motion: the whole picture runs at `factor` for `secs` of real time, then at its own speed again.
func slowmo(factor: float, secs: float) -> void:
	if not animate:
		return
	_slow_id += 1
	var id := _slow_id
	if not _slowed:
		_slow_base = Engine.time_scale
		_slowed = true
	Engine.time_scale = _slow_base * factor
	await get_tree().create_timer(secs, true, false, true).timeout
	if id == _slow_id:
		end_slowmo()


func end_slowmo() -> void:
	if _slowed:
		_slowed = false
		_slow_id += 1
		Engine.time_scale = _slow_base


## Tab or the SPEED button: the next battle speed (1x, 2x, 3x). Kept for the next battles (user://settings.cfg).
func cycle_speed() -> void:
	var i := SPEEDS.find(speed)
	speed = SPEEDS[(i + 1) % SPEEDS.size()]
	end_slowmo()
	if mode != Mode.OVER:
		Engine.time_scale = speed
	hud.gauge.set_speed(speed)
	hud.say("Battle speed %dx." % int(speed))
	var cf := ConfigFile.new()
	cf.load(HitFeedback.SETTINGS_PATH)
	cf.set_value("battle", "speed", speed)
	cf.save(HitFeedback.SETTINGS_PATH)


static func _load_speed() -> void:
	if _speed_loaded:
		return
	_speed_loaded = true
	var cf := ConfigFile.new()
	if cf.load(HitFeedback.SETTINGS_PATH) == OK:
		var s := float(cf.get_value("battle", "speed", 1.0))
		speed = s if SPEEDS.has(s) else 1.0


func _exit_tree() -> void:
	if _slowed:
		end_slowmo()
	if animate and speed != 1.0 and is_equal_approx(Engine.time_scale, speed):
		Engine.time_scale = 1.0  # the battle's speed stays in the battle


# ---------- skills: training made visible, the mastery card, the journal ----------

## After a player unit used a skill: the progress strip, and when the skill reached level 1 the SKILL MASTERED card and the journal entry.
func _skill_training(bu: BattleUnit, r: ActionResult) -> void:
	if bu.team != 0 or r.action == null or r.action.skill == null:
		return
	var skill := r.action.skill
	if not r.skill_before.is_empty() and r.skill_after != r.skill_before:
		hud.feed.progress(bu.data.display_name, skill, r.skill_before, r.skill_after, animate)
		if animate and r.skill_learned == null and int(r.skill_after[0]) > int(r.skill_before[0]):
			_float(bu, "%s  Lv %d" % [skill.display_name, int(r.skill_after[0])], Color(1.0, 0.9, 0.5), true)
			CombatAudio.play(self, "reward")
	if r.skill_learned == null:
		return
	game.campaign.record_skill(skill.display_name, bu.data.display_name, _skill_source(bu, skill, r), _place_name())
	hud.feed.mastered(bu.data.display_name, skill, mastery_note(bu, skill, r), "", animate)
	if animate:
		CombatAudio.play(self, "level_up")
		hud.callouts.flash(Color(1.0, 0.9, 0.5, 0.25), 0.4)
		var v: UnitView3D = views.get(bu)
		if v != null:
			feedback._burst(v, "magic", Color(1.0, 0.85, 0.4), 20, Vector3.ZERO)
			feedback._burst(v, "heal", Color(1.0, 0.95, 0.7), 14, Vector3.ZERO)
		feedback.number(bu, "Mastered!", "note", 1.2)


## What mastering `skill` means for `bu`: it keeps it for good, and the relic that carried it breaks.
func mastery_note(bu: BattleUnit, skill: SkillData, r: ActionResult = null) -> String:
	var broke := "  The %s breaks." % r.relic_broken.display_name if r != null and r.relic_broken != null else ""
	return "Learned for good: %s can use it in every battle, with or without a relic, and it keeps levelling with use.%s" % [bu.data.display_name, broke]


## Where a mastered skill came from, for the journal.
func _skill_source(bu: BattleUnit, skill: SkillData, r: ActionResult = null) -> String:
	if r != null and r.relic_broken != null:
		return "the relic %s" % r.relic_broken.display_name
	if bu.data.loadout != null:
		for relic in bu.data.loadout.relics():
			if relic.skill == skill:
				return "the relic %s" % relic.display_name
	return "practice"


## The map's name on the world map ("" for a battle that is not on it).
func _place_name() -> String:
	if setup == null or setup.map_id == "":
		return ""
	return String(WorldData.map(setup.map_id).get("name", ""))
