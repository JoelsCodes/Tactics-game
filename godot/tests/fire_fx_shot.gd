extends Node
## Records one skill on map 1 (Fireball, or the first harmful skill of `look=`), the classic effect or the layered trial (LayeredFx), for comparing them. Needs a real window; record with
## Godot's movie maker so every frame is kept at a steady rate:
##   godot --path godot --resolution 960x540 --fixed-fps 30 --write-movie <dir>/f.png res://tests/fire_fx_shot.tscn -- mode=old|new [look=ice]
## It prints "TRIGGER <frame>" when the cast starts.

var mode := "old"
var look := "fire"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("mode="):
			mode = a.trim_prefix("mode=")
		if a.begins_with("look="):
			look = a.trim_prefix("look=")
	LayeredFx.enabled = mode == "new"
	SaveSystem.dir = "user://test_saves_fire_fx_shot"
	BattleStage.show_intro = false
	BattleStage.pending_game = NewGame.make()
	BattleStage.pending_setup = WorldData.setup_for("map_1", 1)
	var s: BattleStage = load("res://scenes/battle.tscn").instantiate()
	s.enemy_delay = 0.0
	add_child(s)
	var n := 0
	while (s.rt == null or s.rt.phase != RealtimeBurst.Phase.BURST) and n < 900:
		await get_tree().process_frame
		n += 1
	var att: BattleUnit = s.battle.current
	var foe: BattleUnit = s.battle.enemies[0]
	# the foe three tiles from the caster, on a free tile, the two facing each other
	var spot := TacticalGrid.NO_CELL
	for d in [Vector2i(3, 0), Vector2i(-3, 0), Vector2i(0, 3), Vector2i(0, -3), Vector2i(2, 1), Vector2i(-2, 1), Vector2i(2, -1), Vector2i(-2, -1)]:
		var c: Vector2i = att.cell + d
		if s.grid.in_bounds(c) and s.grid.can_stand(c) and s.grid.occupant(c) == null:
			spot = c
			break
	if spot != TacticalGrid.NO_CELL:
		s.grid.move_occupant(foe, spot)
		foe.cell = spot
		s.views[foe].position = s.board.top_point(spot.x, spot.y)
	s.views[att].face(s.board.screen_dir(foe.cell - att.cell, att.cell))
	s.views[foe].face(s.board.screen_dir(att.cell - foe.cell, foe.cell))
	s.focus_cell(Vector2i((att.cell.x + foe.cell.x) / 2, (att.cell.y + foe.cell.y) / 2))
	if s.hud != null:
		s.hud.visible = false
	s.highlights.visible = false  # the move tiles would cover the ground the effect lights
	await get_tree().create_timer(1.0).timeout
	var cam := get_viewport().get_camera_3d()
	print("SCREEN ", cam.unproject_position(s.views[att].global_position), " ", cam.unproject_position(s.views[foe].global_position))
	var skill := SkillLibrary.find("Fireball")
	if look != "fire":  # the first harmful skill drawn with that look
		for sk in SkillLibrary.all():
			if SkillLook.art(sk) == look and sk.base_power > 0 and (sk.category != Proficiency.Category.HEALING or SkillLook.POISON_HEALS.has(sk.support)):
				skill = sk
				break
	var a := BattleAction.use(skill)
	print("SKILL ", skill.display_name)
	var h := ActionResult.Hit.new()
	h.target = foe
	h.tile = foe.cell
	h.amount = 14
	var r := ActionResult.new()
	r.ok = true
	r.action = a
	r.hits.append(h)
	print("TRIGGER ", Engine.get_frames_drawn(), " mode ", mode, " look ", HitFeedback.profile_for(a, "cast", false, 3).get("look", "-"))
	s.views[att].act("cast")
	s.feedback.anticipate(att, a, "cast", foe.cell)
	await get_tree().create_timer(0.5).timeout
	s._show_hits(att, r, "cast", foe.cell)
	await get_tree().create_timer(3.0).timeout
	get_tree().quit()
