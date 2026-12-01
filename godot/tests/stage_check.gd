extends Node
## Headless checks for the battle screen (scenes/battle.tscn): HUD contents, taps, highlights, the chosen party,
## the end of the battle. godot --headless --path godot res://tests/stage_check.tscn

var fails := 0
var count := 0


func ok(cond: bool, what: String) -> void:
	count += 1
	if not cond:
		fails += 1
		printerr("FAIL ", what)


func eq(a, b, what: String) -> void:
	ok(a == b, "%s: got %s, want %s" % [what, a, b])


func _ready() -> void:
	SaveSystem.dir = "user://test_saves_stage"
	for f in DirAccess.get_files_at(SaveSystem.dir) if DirAccess.dir_exists_absolute(SaveSystem.dir) else PackedStringArray():
		DirAccess.remove_absolute(SaveSystem.dir + "/" + f)
	edge_flags()
	looks()
	await stage()
	await eight_way_look()
	print("stage checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)


func edge_flags() -> void:
	# a 2x1 region: the shared edge is inside, the rest is border (grid space: r -y, g +x, b +y, a -x)
	var region := {Vector2i(1, 1): true, Vector2i(2, 1): true}
	eq(TileHighlights.edge_flags(region, Vector2i(1, 1)), Color(1, 0, 1, 1), "the +x neighbour is shared")
	eq(TileHighlights.edge_flags(region, Vector2i(2, 1)), Color(1, 1, 1, 0), "the other tile: its -x edge is shared")
	eq(TileHighlights.edge_flags({Vector2i(0, 0): true}, Vector2i(0, 0)), Color(1, 1, 1, 1), "a lone tile is all border")


func looks() -> void:
	var p := SampleParty.make()
	eq(UnitLook.sheet_for(p.king), "king", "the King is the king sheet")
	ok(UnitLook.portrait("king") != null and UnitLook.portrait("king").get_width() > 64, "the King's painted portrait")
	eq(UnitLook.sheet_for(p.co_captains[0]), "sorc", "the Sorceress has her own sheet")
	eq(UnitLook.sheet_for(SampleParty.lyra()), "mira", "Lyra has her own sheet")
	var other := CoCaptainData.new()
	other.id = &"someone"
	eq(UnitLook.sheet_for(other), "squire", "a Co-Captain without a sheet is drawn as an Ashen Squire")
	var stray := CoCaptainData.new()
	stray.display_name = "Stray"
	eq(UnitLook.sheet_for(stray), "squire", "a companion without a sheet is drawn as an Ashen Squire")
	eq(UnitLook.tint_for(p.king).a, 0.0, "no tint on the King")
	var e := EnemyData.new()
	e.display_name = "Grimkin"
	ok(UnitLook.ENEMY_SHEETS.has(UnitLook.sheet_for(e)) and UnitLook.tint_for(e) == UnitLook.ENEMY_TINT, "enemy look")
	var por := UnitLook.portrait("squire")
	ok(por != null and por.get_width() > 30, "a sheet's painted portrait")


func make_stage() -> BattleStage:
	var s: BattleStage = load("res://scenes/battle.tscn").instantiate()
	s.enemy_delay = 0.0
	s.animate = false
	add_child(s)
	s.battle.miss_chance = 0.0  # every hit lands: these checks read the damage
	s.battle.crit_scale = 0.0  # exact damage: no random critical hits
	return s


## The same view: the same turn, and the same place unless the map scrolls (a wide map's camera may still be gliding to whoever acted).
func same_view(s: BattleStage, a: Transform3D, b: Transform3D) -> bool:
	if not a.basis.is_equal_approx(b.basis):
		return false
	return true if s.scrolling else a.origin.is_equal_approx(b.origin)


func until_player(s: BattleStage) -> void:
	var n := 0
	while s.battle.current != null and s.battle.current.team != 0 and n < 3000:
		await get_tree().process_frame
		n += 1


func stage() -> void:
	var s := make_stage()
	await get_tree().process_frame
	await until_player(s)
	var b := s.battle
	var cur := b.current
	ok(cur != null and cur.team == 0, "a player unit acts")
	# HUD: turn order, status card, palette
	var bar := s.hud.turn_order
	eq(bar.entries, b.turns.upcoming(bar.count), "the turn order shows TurnManager.upcoming")
	eq(bar.entries[0], cur, "the acting unit first")
	ok(bar.entries.any(func(u): return u.data is EnemyData), "enemies are in the queue")
	var card := s.hud.card
	eq(card.unit, cur, "the status card shows the acting unit")
	eq(card.name_label.text, cur.data.display_name, "card name")
	ok(card.class_label.text.begins_with(UnitStatusCard._class_name(cur.data)), "card title starts with the role: %s" % card.class_label.text)
	ok(card.portrait.texture != null, "card portrait")
	eq(card.level_label.text, "Lv %d" % cur.data.level, "card level")
	ok(not s.hud.target_card.visible, "no target card at the start of a turn")
	eq(card.hp_text.text, "%d / %d" % [cur.hp, cur.max_hp()], "card HP")
	eq(card.sp_text.text, "%d / %d" % [cur.sp, cur.max_sp()], "card SP")
	eq(card.xp_text.text, "%d / %d" % [cur.data.exp, cur.data.exp_to_next_level], "card XP")
	ok(s.hud.result_panel.material is ShaderMaterial, "HUD panels are frosted glass")
	# the Objectives never reach the turn order bar, however long the text (owner, Dec 1 2026)
	var was_objective := s.hud.objective_label.text.trim_prefix("◆  ")
	s.hud.set_objective("Escort the grain wagons across the whole length of the old market road before the watch closes every gate")
	for i in 3:
		await get_tree().process_frame
	ok(s.hud.objective_panel.get_global_rect().end.x <= bar.get_global_rect().position.x, "a long objective stops short of the turn order bar")
	ok(s.hud.objective_label.get_line_count() > 1, "it wraps instead")
	s.hud.set_objective(was_objective)
	ok(s.board.env.ssao_enabled and s.board.env.volumetric_fog_enabled and s.board.env.adjustment_color_correction == null, "SSAO, volumetric light, natural grade by default")
	ok(s.board.get_node_or_null("Dust") is GPUParticles3D and s.board.get_node_or_null("Mist") != null, "dust motes and floor mist")
	# the owner's rule: a static camera, one lens, angle and distance, as in the intro; it never pans or zooms
	var cam_start := s.board.cam.global_transform
	ok(is_equal_approx(s.board.cam.fov, Board3D.CAMERA_FOV), "the camera keeps its lens")
	var cam_d := s.board.cam.global_position.distance_to(s.board.global_position + s.board.target)
	ok(is_equal_approx(s.board.pitch, -50.0) and absf(cam_d - Board3D.CAMERA_DISTANCE) < 0.01, "the camera keeps its angle and distance (%.2f)" % cam_d)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	s._unhandled_input(wheel)
	ok(absf(s.board.cam.global_position.distance_to(s.board.global_position + s.board.target) - Board3D.CAMERA_DISTANCE) < 0.01, "the mouse wheel does not zoom")
	var pal := s.hud.palette
	# the pause menu holds the battle still and lets go of it again (the Dec 2026 polish pass)
	ok(s.open_pause() and s.pause_menu.is_open() and get_tree().paused, "P pauses the battle")
	s.pause_menu.close()
	var kit: Dictionary = s.battle.bag.counts.duplicate()
	var first: StringName = kit.keys()[0]
	s.battle.bag.counts[first] = 0
	s.give_items_back()
	eq(s.battle.bag.counts, kit, "a restarted or abandoned fight hands its items back")
	ok(not s.pause_menu.is_open() and not get_tree().paused, "Resume lets it go")
	ok(BattleHud.tile_text(s.grid, s.battle.current.cell).begins_with("Height "), "the tile readout names the height")
	eq(BattleHud.tile_text(s.grid, TacticalGrid.NO_CELL), "", "off the board it says nothing")
	# a click on an enemy lights its reach; again, and it goes
	var watcher: BattleUnit = s.battle.enemies[0]
	s.select(watcher)
	ok(s.reach_of == watcher and not s.highlights.shown(TileHighlights.Kind.THREAT).is_empty(), "an enemy's reach is lit")
	s.select(watcher)
	ok(s.reach_of == null and s.highlights.shown(TileHighlights.Kind.THREAT).is_empty(), "and cleared")
	eq(pal.state, CommandPalette.State.COMMANDS, "commands shown")
	eq(pal.end_button.text, "Wait", "nothing done yet: Wait")
	ok(not pal.cancel_button.visible, "no Cancel at the start of a turn")
	eq(s.hud.turn_label.text, "TURN 1", "the TURN banner")
	ok(s.hud.objective_label.text.contains("Defeat all enemies"), "the objective")
	for btn in [pal.attack_button, pal.abilities_button, pal.items_button, pal.defend_button, pal.end_button, pal.move_button]:
		ok(btn.visible and btn.icon != null, "command slot %s" % btn.text)
	ok(pal.defend_button.visible and not "summon_button" in pal, "everyone, the King too, has DEFEND; there is no Summon")
	ok(pal.items_button.disabled == not pal._item_entries(s.battle.current, s.battle).any(func(e): return not e[3]) and not pal.attack_button.disabled,
		"Items greyed out unless something in the bag can be used; Attack ready")
	eq(s.hud.turn_order.now_frame != null, true, "the acting portrait is marked")
	pal.move_pressed.emit()
	eq(pal.state, CommandPalette.State.AIMING, "MOVE shows the walk hint")
	ok(not s.highlights.shown(TileHighlights.Kind.MOVE).is_empty(), "MOVE shows the walkable tiles")
	pal.cancel_button.pressed.emit()
	# moving: the walkable tiles glow; tapping one walks there
	eq(s.mode, BattleStage.Mode.MOVE, "move mode")
	var move := s.highlights.shown(TileHighlights.Kind.MOVE)
	var reach := b.move_range(cur).cells().filter(func(c): return c != cur.cell)
	eq(move.size(), reach.size(), "move highlight = movement range minus the unit's own tile")
	var hl: MeshInstance3D = s.highlights.meshes[TileHighlights.Kind.MOVE]
	ok(hl.mesh != null and hl.mesh.get_faces().size() == move.size() * 6, "one floor quad per highlighted tile")
	ok(hl.mesh.get_faces()[0].y > s.board.top_point(move[0].x, move[0].y).y - 2.0, "the overlay lies on the tile tops")
	var dest: Vector2i = move[move.size() - 1]
	s.tap_cell(dest)
	await get_tree().process_frame
	eq(cur.cell, dest, "tapped tile: walked there")
	ok(b.moved and s.highlights.shown(TileHighlights.Kind.MOVE).is_empty(), "moved; no more move tiles")
	eq(pal.end_button.text, "End turn", "after moving: End Turn")
	var v: UnitView3D = s.views[cur]
	eq(v.position, s.board.top_point(dest.x, dest.y), "the unit stands on the tile's top")
	ok(v.sprite.billboard == BaseMaterial3D.BILLBOARD_FIXED_Y or v._use_orient, "upright billboard (or oriented upright by the board)")
	eq(s.board.pick(s.board.cam.unproject_position(s.board.top_point(dest.x, dest.y))), dest, "clicking the tile on screen picks it")
	# after the move: the four tiles beside the unit glow, a tap turns the unit that way (owner, Nov 2026)
	var faces := s.highlights.shown(TileHighlights.Kind.FACE)
	ok(faces.size() >= 2 and faces.all(func(c): return absi(c.x - dest.x) + absi(c.y - dest.y) == 1), "after moving, the tiles beside the unit are offered for facing")
	var want := Vector2i(1, 0) if cur.facing != Vector2i(1, 0) else Vector2i(-1, 0)
	if faces.has(dest + want):
		ok(s.face_cell(dest + want) and cur.facing == want, "tapping a tile beside the unit turns it that way")
		ok(s.highlights.shown(TileHighlights.Kind.AIM) == [dest + want], "the faced tile is marked")
		ok(not s.face_cell(dest + Vector2i(5, 5)), "a tile that is not beside it does nothing")
	pal.attack_button.pressed.emit()
	ok(s.highlights.shown(TileHighlights.Kind.FACE).is_empty(), "choosing a command takes the facing tiles away")
	# turning while an attack is selected (owner: not just after movement): Q / E and the unit's own tile, the reach redrawn for the new direction
	eq(s.mode, BattleStage.Mode.AIM, "attack selected: aiming")
	var face0 := cur.facing
	ok(s.turn_current(1) and cur.facing != face0, "E turns the unit while an attack is selected")
	eq(lit(s.highlights.shown(TileHighlights.Kind.REACH)), lit(s.aim_choices(cur, BattleAction.attack()).keys()), "all four directions stay lit after a turn")
	eq(s.mode, BattleStage.Mode.AIM, "still aiming; no old aim or preview is left")
	ok(s.turn_current(-1) and cur.facing == face0, "Q turns it back")
	var own_in_reach := s.highlights.shown(TileHighlights.Kind.REACH).has(cur.cell)
	if not own_in_reach:
		s.tap_cell(cur.cell)
		ok(cur.facing != face0, "a click on the unit itself turns it a quarter")
		s.turn_current(-1)
	s.cancel()
	ok(not s.highlights.shown(TileHighlights.Kind.FACE).is_empty(), "back at the commands they are offered again (nothing was done)")
	# abilities: the ABILITIES slot opens its list above the bar
	pal.open_list("abilities")
	eq(pal.state, CommandPalette.State.LIST, "list open")
	ok(pal.menu.visible and pal.back_button.visible, "the list panel with Back")
	ok(not pal.list_actions.any(func(a): return a is BattleAction and a.is_attack()), "the Attack is its own button, not in the list")
	ok(not pal.list_actions.any(func(a): return a is CoCaptainData), "no summons in ABILITIES")
	ok(pal.columns.get_child_count() >= 1, "headings and entries (or a 'no skills' note)")
	pal.back_button.pressed.emit()
	eq(pal.state, CommandPalette.State.COMMANDS, "Back closes the list")
	# aim the attack at the nearest thing in reach, or anywhere (the Rook only uses the way it faces: face a way with a line)
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
		cur.facing = d
		if not b.highlights(cur, BattleAction.attack()).is_empty():
			break
	pal.attack_button.pressed.emit()
	eq(s.mode, BattleStage.Mode.AIM, "aiming")
	eq(lit(s.highlights.shown(TileHighlights.Kind.REACH)), lit(s.aim_choices(cur, BattleAction.attack()).keys()), "the footprint glows, all four directions")
	ok(b.highlights(cur, BattleAction.attack()).all(func(c): return s.highlights.shown(TileHighlights.Kind.REACH).has(c)), "the faced footprint is part of it")
	# picking a tile that lies another way turns the unit there and aims it (owner, Dec 1 2026)
	var faced := cur.facing
	var elsewhere: Array = s.highlights.shown(TileHighlights.Kind.REACH).filter(func(c): return not b.highlights(cur, BattleAction.attack()).has(c))
	ok(not elsewhere.is_empty(), "tiles in other directions can be picked")
	if not elsewhere.is_empty():
		var pick: Vector2i = elsewhere[0]
		s.tap_cell(pick)
		ok(cur.facing != faced and s.aim == pick and s.mode == BattleStage.Mode.CONFIRM, "picking it turns the unit that way and aims there")
		s.cancel()
		cur.facing = faced
		pal.attack_button.pressed.emit()
	eq(pal.state, CommandPalette.State.AIMING, "palette shows the hint")
	ok(pal.cancel_button.visible, "Cancel shown")
	pal.cancel_button.pressed.emit()
	eq(pal.state, CommandPalette.State.COMMANDS, "cancel goes back")
	ok(s.highlights.shown(TileHighlights.Kind.REACH).is_empty(), "footprint cleared")

	# a planted foe next to the unit: aim, preview, confirm
	var foe_cell := Vector2i.ZERO
	var ft := b.highlights(cur, BattleAction.attack())
	for c in ft:
		if b.grid.can_stand(c):
			foe_cell = c
			break
	var ed := EnemyData.new()
	ed.display_name = "Target Dummy"
	ed.stats = CharacterStats.new()
	ed.stats.speed = 1
	ed.loadout = EquipmentLoadout.make(WeaponItem.new(), WeaponStyle.new())
	ed.exp_reward = 0
	var foe := s.add_enemy(ed, foe_cell)
	ok(foe != null and s.views.has(foe), "a planted foe is drawn")
	s._on_action_chosen(BattleAction.attack())
	s.tap_cell(foe_cell)
	eq(s.mode, BattleStage.Mode.CONFIRM, "first tap aims")
	eq(s.aim, foe_cell, "aim")
	ok(s.highlights.shown(TileHighlights.Kind.AREA).has(foe_cell) and s.highlights.shown(TileHighlights.Kind.AIM) == ([foe_cell] as Array[Vector2i]), "area and aim glow")
	ok(s.fx.get_children().any(func(l): return l.get_meta("preview", false)), "damage preview over the target")
	eq(s.hud.target_card.unit, foe, "the Target card shows the target")
	ok(s.hud.target_card.visible, "Target card shown")
	eq(s.hud.card.unit, cur, "the acting card keeps the acting unit")
	var hp := foe.hp
	s.tap_cell(foe_cell)
	ok(foe.hp < hp, "second tap: attacked (%d -> %d)" % [hp, foe.hp])
	ok(b.acted, "acted")
	ok(not s.fx.get_children().any(func(l): return is_instance_valid(l) and not l.is_queued_for_deletion() and l.get_meta("preview", false)), "previews cleared")
	eq(pal.state, CommandPalette.State.COMMANDS, "back to the commands")
	ok(pal.attack_button.disabled and pal.defend_button.disabled, "Attack and Defend greyed out after acting")
	# enemy turns are played by EnemyAI: after a round, enemies have walked or struck
	var starts := {}
	for e in b.enemies:
		starts[e] = e.cell
	var party_hp := 0
	for u in b.deployment.field_units():
		party_hp += u.hp
	# ending turns until the King's, then summon
	var king := b.deployment.king
	var cam_before := s.board.cam.global_transform
	pal.end_button.pressed.emit()
	await until_player(s)
	var guard := 0
	while b.current != king and guard < 50:
		s.end_turn()
		await until_player(s)
		guard += 1
	eq(b.current, king, "the King's turn")
	ok(same_view(s, s.board.cam.global_transform, cam_before), "the camera stayed put through the other units' turns (static camera; a wide map only slides along its long side)")
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = Vector2(400, 400)
	var touch := InputEventScreenTouch.new()
	touch.index = 0
	touch.pressed = true
	touch.position = Vector2(300, 300)
	s._unhandled_input(touch)
	s._unhandled_input(drag)
	touch.pressed = false
	s._unhandled_input(touch)
	ok(same_view(s, s.board.cam.global_transform, cam_before), "dragging does not pan the camera")
	var moved_enemies := b.enemies.filter(func(e): return starts.has(e) and e.cell != starts[e]).size()
	var hp_now := 0
	for u in b.deployment.field_units():
		hp_now += u.hp
	ok(moved_enemies > 0 or hp_now < party_hp, "enemies engaged (%d walked, party HP %d -> %d)" % [moved_enemies, party_hp, hp_now])
	# the chosen party stands beside the King, nobody is summoned
	var party_units := b.deployment.field_units().filter(func(u): return u != king)
	ok(party_units.size() == mini(PartyRoster.PARTY_SIZE, s.game.roster.company().size()), "the chosen party is on the field (%d)" % party_units.size())
	if not party_units.is_empty():
		var pv: BattleUnit = party_units[0]
		ok(s.views.has(pv), "a party member is drawn")
		s.select(pv)
		var tc := s.hud.target_card
		ok(tc.chips.get_children().all(func(c): return not c.get_child(0).text.begins_with("Fade")), "no Fade Clock on a party member's card")
		s.select(king)
		ok(not tc.visible, "selecting the acting unit hides the Target card")
	# the camera is locked: Q / E do not turn it and there is no Rotate button
	s._player_commands()
	var cam_locked := s.board.cam.global_transform
	for key in [KEY_Q, KEY_E]:
		var k := InputEventKey.new()
		k.keycode = key
		k.pressed = true
		s._unhandled_input(k)
	await get_tree().process_frame
	ok(same_view(s, s.board.cam.global_transform, cam_locked) and s.board.rot == 1, "Q / E do not turn the camera")
	ok(not "rotate_button" in s.hud, "no Rotate view button")
	eq(s.board.pick(s.board.cam.unproject_position(s.board.top_point(king.cell.x, king.cell.y))), king.cell, "picking a tile on screen")
	# DEFEND: the acting unit guards and its turn ends; a shield shows over it
	await until_player(s)
	var tries := 0
	while b.current.is_king() and tries < 20:  # (a unit other than the King defends here)
		s.end_turn()
		await until_player(s)
		tries += 1
	var guard_unit := b.current
	ok(pal.defend_button.visible, "DEFEND is there")
	pal.defend_button.pressed.emit()
	ok(guard_unit.guarding, "Defend: guarding")
	ok(s.views.has(guard_unit) and s.views[guard_unit].guard_icon != null and s.views[guard_unit].guard_icon.visible, "a shield over the guarding unit")
	ok(b.current != guard_unit, "Defend ended the turn")
	# the end: knock out every enemy
	for e in b.enemies:
		e.hp = 1
	var last := b.enemies[0]
	for e in b.enemies:
		if e != last:
			e.hp = 0
	b._check_outcome()
	ok(b.outcome == BattleController.Outcome.ONGOING, "one enemy left")
	last.hp = 0
	b._check_outcome()
	ok(s._check_end(), "victory ends the battle")
	eq(s.mode, BattleStage.Mode.OVER, "over")
	ok(s.hud.result_panel.visible and s.hud.result_title.text == "Victory", "result panel")
	ok(s.summary != null and SaveSystem.exists(SaveSystem.AUTOSAVE), "finished through CampaignFlow (autosaved)")
	ok(not s.hud.palette.visible, "palette hidden")
	s.tap_cell(king.cell)
	eq(s.mode, BattleStage.Mode.OVER, "taps do nothing after the end")
	s.queue_free()
	SaveSystem.delete_slot(SaveSystem.AUTOSAVE)


## A character with all eight directions looks straight at the nearest enemy (diagonals included) when that enemy lies the way it faces, and
## turns to an aimed tile; the logic keeps its four-way facing.
func eight_way_look() -> void:
	var s := make_stage()
	await get_tree().process_frame
	await until_player(s)
	var cur := s.battle.current
	var foe: BattleUnit = null
	for u in s.views:
		if u.team != cur.team and foe == null:
			foe = u
	var v := UnitView3D.new()
	s.board.add_child(v)
	v.setup("alaric_v2")
	s.views[cur] = v
	foe.cell = cur.cell + Vector2i(3, 2)
	s.battle.face(cur, BattleController.dir_toward(cur.cell, foe.cell))
	s._face_view(cur)
	var want := SpriteAnimator.dir8_of(s.board.screen_dir(foe.cell - cur.cell, cur.cell))
	eq(String(v.sprite.animation), "idle_" + want, "an eight-direction unit looks straight at the nearest enemy")
	ok(want.length() == 2, "...which is a diagonal here (%s)" % want)
	ok(cur.facing.x * cur.facing.y == 0, "the logic facing stays one of the four")
	s.battle.face(cur, -cur.facing)  # turned away on purpose: the picture follows the facing, not the enemy
	s._face_view(cur)
	eq(String(v.sprite.animation), "idle_" + SpriteAnimator.dir8_of(s.board.screen_dir(cur.facing, cur.cell)), "turned away from the enemy it looks the way it faces")
	s.queue_free()


func lit(cells: Array) -> Array:
	var out := cells.duplicate()
	out.sort()
	return out
