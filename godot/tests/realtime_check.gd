extends Node
## Headless checks for the real-time turn experiment (RealtimeRules, the real-time parts of BattleController, RealtimeBurst on the battle screen).
## godot --headless --path godot res://tests/realtime_check.tscn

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
	SaveSystem.dir = "user://test_saves_realtime"
	rules()
	controller()
	await lines()
	await footsteps()
	await burst()
	await unruly()
	await pad_realtime()
	await pad_classic()
	await clash()
	print("realtime checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)


func unit_with(speed: int, rank := TacticalMath.Rank.C) -> BattleUnit:
	var d := EnemyData.new()
	d.display_name = "Dummy"
	d.stats = CharacterStats.new()
	d.stats.speed = speed
	d.stats.physical_rank = rank
	var bu := BattleUnit.new(d, 1)
	bu.on_field = true
	bu.hp = 10
	return bu


func rules() -> void:
	ok(absf(RealtimeRules.seconds_per_tile(unit_with(6)) - 0.5) < 0.001, "average Speed runs a tile in 0.5 s (owner)")
	ok(absf(RealtimeRules.seconds_per_tile(unit_with(12)) - 0.25) < 0.001, "twice the Speed, twice as fast")
	ok(absf(RealtimeRules.seconds_per_tile(unit_with(2)) - RealtimeRules.SLOWEST_TILE) < 0.001, "the slowest pace is capped")
	var hasted := unit_with(6)
	hasted.statuses[BattleUnit.HASTE] = 2
	eq(RealtimeRules.seconds_per_tile(hasted), 0.5, "Haste runs no faster a tile")
	eq(RealtimeRules.clock_seconds(hasted), 8.5, "it runs longer: 8.5 s against 6")
	ok(hasted.stat(StatModifier.Stat.SPEED) > 6, "and its turns still come sooner")
	var slowed := unit_with(6)
	slowed.statuses[BattleUnit.SLOWED] = 2
	eq(RealtimeRules.clock_seconds(slowed), 3.5, "Slowed squeezes the clock to 3.5 s")
	eq(RealtimeRules.seconds_per_tile(slowed), 0.5, "at the same pace")
	eq([RealtimeRules.run_tiles(hasted), RealtimeRules.run_tiles(unit_with(6)), RealtimeRules.run_tiles(slowed)], [17, 12, 7], "so the reach goes 17 / 12 / 7 tiles")
	slowed.statuses[BattleUnit.HASTE] = 2
	eq(RealtimeRules.clock_seconds(slowed), 6.0, "both cancel out")
	var bend := 0.0
	for i in 100:
		bend = RealtimeRules.nudge(bend, Vector2(0, 1), Vector2(0, -1) + Vector2(0.01, 0), 0.05)
	ok(absf(absf(bend) - deg_to_rad(RealtimeRules.NUDGE_MAX)) < 0.001, "the stick only bends a run so far, even held backwards")
	ok(absf(RealtimeRules.nudge(0.0, Vector2(0, 1), Vector2(1, 0), 0.1) - deg_to_rad(-RealtimeRules.NUDGE_RATE * 0.1)) < 0.001, "and it builds up, toward the held side")
	for i in 100:
		bend = RealtimeRules.nudge(bend, Vector2(0, 1), Vector2.ZERO, 0.05)
	eq(bend, 0.0, "letting go straightens it")
	ok(RealtimeRules.turn_rate(unit_with(3)) < RealtimeRules.turn_rate(unit_with(9)), "a slow unit turns slower")
	var fire := SkillData.new()
	fire.category = Proficiency.Category.ELEMENTAL
	fire.rank = SkillData.Rank.A
	ok(RealtimeRules.charges(fire), "a rank A elemental spell charges")
	eq(RealtimeRules.charge_seconds(fire), 4.5, "rank A charges 4.5 s")
	fire.rank = SkillData.Rank.D
	ok(not RealtimeRules.charges(fire), "a weak spell goes off at once")
	var slash := SkillData.new()
	slash.category = Proficiency.Category.PHYSICAL
	slash.rank = SkillData.Rank.S
	ok(not RealtimeRules.charges(slash), "physical skills never charge")
	var front := RealtimeRules.angle_from(Vector2(0, 2), Vector2(0, 0), Vector2(0, 1))
	eq(front, BattleController.Angle.FRONT, "in front of where it looks")
	eq(RealtimeRules.angle_from(Vector2(0, -2), Vector2(0, 0), Vector2(0, 1)), BattleController.Angle.BACK, "behind")
	eq(RealtimeRules.angle_from(Vector2(2, 0), Vector2(0, 0), Vector2(0, 1)), BattleController.Angle.SIDE, "beside")
	eq(RealtimeRules.angle_from(Vector2(2, 1), Vector2(0, 0), Vector2(1, 1).normalized()), BattleController.Angle.FRONT, "a turned unit's front follows its look")
	eq(RealtimeRules.snap(Vector2(0.9, 0.3)), Vector2i(1, 0), "snap to the nearest of four")
	var turned := RealtimeRules.turn_toward(Vector2(0, 1), Vector2(0, -1), 90.0)
	ok(absf(turned.angle_to(Vector2(0, 1))) > deg_to_rad(89.0) and absf(turned.angle_to(Vector2(0, 1))) < deg_to_rad(91.0), "turns at most its rate")
	eq(RealtimeRules.reactions(unit_with(6, TacticalMath.Rank.C)), ["guard"] as Array[String], "rank C: the guard only")
	eq(RealtimeRules.reactions(unit_with(6, TacticalMath.Rank.B)), ["guard", "counter"] as Array[String], "rank B: Counter too")
	eq(RealtimeRules.reactions(unit_with(6, TacticalMath.Rank.S)), ["guard", "counter"] as Array[String], "rank A and S: the same, no First Strike")
	var banner := unit_with(6, TacticalMath.Rank.S)
	banner.on_field = true
	ok(RealtimeRules.can_react(banner) == (not banner.loses_turn() and not banner.is_down()), "a fighter on the field can react")
	(banner.data as EnemyData).behavior = "standard"
	ok(not RealtimeRules.can_react(banner), "a war standard never turns, guards or counters")
	var pg := BattleSetup.new()
	pg.map_id = "pg_1"
	ok(RealtimeRules.enabled(pg), "Proving Grounds use real-time turns")
	var story := BattleSetup.new()
	story.map_id = "rf_1"
	ok(RealtimeRules.enabled(story), "and so does every other battle: the game has one battle system")
	RealtimeRules.on_for_all = false
	ok(not RealtimeRules.enabled(story), "the switch brings the classic turns back")
	story.realtime = true
	ok(RealtimeRules.enabled(story), "unless a setup asks")
	RealtimeRules.on_for_all = true


func make_stage(animate: bool) -> BattleStage:
	var s: BattleStage = load("res://scenes/battle.tscn").instantiate()
	s.enemy_delay = 0.0
	s.animate = animate
	add_child(s)
	s.battle.miss_chance = 0.0
	s.battle.crit_scale = 0.0
	return s


## Puts `bu` on a free tile next to `other` (returns the tile, or NO_CELL).
func next_to(s: BattleStage, bu: BattleUnit, other: BattleUnit) -> Vector2i:
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
		var c: Vector2i = other.cell + d
		if s.grid.in_bounds(c) and s.grid.can_stand(c):
			s.grid.move_occupant(bu, c)
			bu.cell = c
			return c
	return TacticalGrid.NO_CELL


func controller() -> void:
	var s := make_stage(false)
	var b := s.battle
	b.realtime = true
	var king := b.deployment.king
	var foe: BattleUnit = null
	for e in b.enemies:
		if not e.is_down():
			foe = e
			break
	ok(king != null and foe != null, "a king and a foe")
	if king == null or foe == null:
		s.queue_free()
		return
	var spot := next_to(s, king, foe)
	ok(spot != TacticalGrid.NO_CELL, "the king stands next to the foe")
	var toward := Vector2(king.cell - foe.cell)
	foe.look = toward
	eq(BattleController.angle_of(king, foe), BattleController.Angle.FRONT, "a foe that has turned to the king sees him in front")
	foe.look = -toward
	eq(BattleController.angle_of(king, foe), BattleController.Angle.BACK, "turned away: the king is behind it")
	foe.look = Vector2(-toward.y, toward.x)
	eq(BattleController.angle_of(king, foe), BattleController.Angle.SIDE, "turned aside")
	# no hit chance: the guard by direction cuts the damage instead
	eq(b.hit_percent_for(king, foe, BattleAction.attack()), 100.0, "every blow lands")
	var same_level := absf(s.grid.height(king.cell) - s.grid.height(foe.cell)) < BattleController.HEIGHT_MIN
	foe.look = toward
	if same_level:
		eq(RealtimeRules.damage_percent(s.grid, king, foe, BattleAction.attack()), 100 - RealtimeRules.FRONT_GUARD, "from the front: the guard cuts 30%")
	var front_dmg := b.preview(king, BattleAction.attack(), foe.cell).hits
	foe.look = -toward
	if same_level:
		eq(RealtimeRules.damage_percent(s.grid, king, foe, BattleAction.attack()), 100, "from behind: all of it")
	var back_dmg := b.preview(king, BattleAction.attack(), foe.cell).hits
	foe.look = Vector2(-toward.y, toward.x)
	if same_level:
		eq(RealtimeRules.damage_percent(s.grid, king, foe, BattleAction.attack()), 100 - RealtimeRules.SIDE_GUARD, "from the side: 15% off")
	var foe_hits := func(hs): return hs.filter(func(x): return x.target == foe)
	if not foe_hits.call(front_dmg).is_empty() and not foe_hits.call(back_dmg).is_empty():
		ok(foe_hits.call(back_dmg)[0].amount > foe_hits.call(front_dmg)[0].amount, "a blow in the back does more than one in the face")
	foe.look = toward
	foe.statuses[BattleUnit.SLEEP] = 2
	if same_level:
		eq(RealtimeRules.damage_percent(s.grid, king, foe, BattleAction.attack()), 100, "a sleeper guards nothing")
	foe.statuses.erase(BattleUnit.SLEEP)
	king.statuses[BattleUnit.BLIND] = 2
	ok(RealtimeRules.damage_percent(s.grid, king, foe, BattleAction.attack()) < 100 - RealtimeRules.FRONT_GUARD or not same_level, "a blinded attacker does less")
	king.statuses.erase(BattleUnit.BLIND)
	# Counter: a rank B fighter struck in melee hits back
	foe.data.stats.physical_rank = TacticalMath.Rank.B
	var r := ActionResult.new()
	var h := ActionResult.Hit.new()
	h.target = foe
	h.amount = 1
	r.hits.append(h)
	var king_hp := king.hp
	b._counters(king, BattleAction.attack(), r)
	eq(r.followups.size(), 1, "the foe counters")
	if r.followups.size() == 1:
		eq(r.followups[0].label, "Counter!", "named on screen")
		ok(king.hp < king_hp or r.followups[0].hit.missed, "the counter hurts")
	foe.data.stats.physical_rank = TacticalMath.Rank.C
	var r2 := ActionResult.new()
	r2.hits.append(h)
	b._counters(king, BattleAction.attack(), r2)
	eq(r2.followups.size(), 0, "rank C has no Counter")
	foe.look = Vector2.ZERO
	# a charge counts down in burst time and lands on time, whoever's turn it is
	foe.facing = BattleController.dir_toward(foe.cell, king.cell)
	var aim := TacticalGrid.NO_CELL
	for c in b.highlights(foe, BattleAction.attack()):  # a tile the foe's (randomly styled) attack really hits: the king stands there
		if c != king.cell and not s.grid.can_stand(c):
			continue
		if c != king.cell:
			s.grid.move_occupant(king, c)
			king.cell = c
		if b.preview(foe, BattleAction.attack(), c).hits.any(func(x): return x.target == king):
			aim = c
			break
	ok(aim != TacticalGrid.NO_CELL, "a tile the foe's attack reaches")
	var t := {"user": foe, "action": BattleAction.attack(), "aim": aim, "tiles": [king.cell], "time": 1.0, "total": 1.0}
	b.telegraphs.append(t)
	eq(b.tick_charges(0.4).size(), 0, "not yet")
	eq(b.tick_charges(0.7), [t], "due after a second")
	var before_hp := king.hp
	var was_acted := b.acted
	var lr := b.land_charge(t)
	ok(lr.ok, "it lands " + lr.error)
	ok(king.hp < before_hp, "on the king")
	eq(b.acted, was_acted, "the turn in progress keeps what it did")
	ok(b.telegraphs.is_empty(), "gone from the list")
	# a run step is the turn's walk
	b.current = king
	b.moved = false
	var free := TacticalGrid.NO_CELL
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
		var c: Vector2i = king.cell + d
		if s.grid.in_bounds(c) and s.grid.can_stand(c) and s.grid.step_cost(king.cell, c, 3) >= 0:
			free = c
			break
	if free != TacticalGrid.NO_CELL:
		ok(b.run_step(king, free), "a run step")
		eq(king.cell, free, "the king is on the new tile")
		ok(b.moved, "it counts as moving for the turn order")
	ok(b.lock_facing(king, Vector2i(1, 0)), "the end-of-turn facing")
	eq(king.facing, Vector2i(1, 0), "faces that way")
	s.queue_free()
	await get_tree().process_frame


## The test duel's straight-line skills (RealtimeTest.line_skills): Lightning Lance charges 4 s down a 6-tile line, Piercing Thrust hits 3 tiles at once.
func lines() -> void:
	var s := make_stage(false)
	var b := s.battle
	b.realtime = true
	var king := b.deployment.king
	var foe: BattleUnit = null
	for e in b.enemies:
		if not e.is_down():
			foe = e
			break
	var skills := RealtimeTest.line_skills()
	var lance: SkillData = skills[0]
	var thrust: SkillData = skills[1]
	b.extra_skills = skills
	ok(b.skills_of(king).has(lance) and b.skills_of(king).has(thrust), "the king has both line skills")
	ok(b.skills_of(foe).has(lance) and b.skills_of(foe).has(thrust), "so does the foe")
	ok(RealtimeRules.charges(lance), "the lance charges")
	eq(RealtimeRules.charge_seconds(lance), 4.0, "for 4 seconds")
	ok(not RealtimeRules.charges(thrust), "the thrust goes off at once")
	# a flat, open stretch of 6 tiles: the king at one end, the foe 2 tiles down it
	var start := TacticalGrid.NO_CELL
	var dir := Vector2i.ZERO
	for x in s.grid.width:
		for y in s.grid.depth:
			var c := Vector2i(x, y)
			for d in TacticalMath.ORTHOGONAL:
				var good := true
				for i in 7:
					var t: Vector2i = c + d * i
					if not s.grid.in_bounds(t) or (not s.grid.can_stand(t) and s.grid.occupant(t) != king and s.grid.occupant(t) != foe) or absf(s.grid.height(t) - s.grid.height(c)) > 0.01:
						good = false
						break
				if good:
					start = c
					dir = d
					break
			if start != TacticalGrid.NO_CELL:
				break
		if start != TacticalGrid.NO_CELL:
			break
	ok(start != TacticalGrid.NO_CELL, "an open stretch of 7 tiles")
	if start == TacticalGrid.NO_CELL:
		s.queue_free()
		return
	s.grid.move_occupant(king, start)
	king.cell = start
	s.grid.move_occupant(foe, start + dir * 2)
	foe.cell = start + dir * 2
	var aims := b.highlights(king, BattleAction.use(thrust))
	ok(aims.has(start + dir * 3), "the thrust reaches 3 tiles, past the foe")
	ok(not aims.has(start + dir * 4), "and no further")
	ok(not aims.has(start + dir + Vector2i(dir.y, dir.x)), "never diagonally")
	var pr := b.preview(king, BattleAction.use(thrust), start + dir)
	ok(pr.hits.any(func(x): return x.target == foe), "aimed at the near tile, the thrust still runs through to the foe")
	eq(pr.area.tiles.size(), 3, "3 tiles on the line")
	ok(b.highlights(king, BattleAction.use(lance)).has(start + dir * 6), "the lance reaches 6 tiles")
	# nobody strikes with their back turned: a blow turns the striker, and so does a reaction blow
	b.current = king
	b.acted = false
	king.facing = -dir
	var full_hp := foe.hp
	ok(b.perform(king, BattleAction.use(thrust), start + dir).ok, "a thrust aimed behind the king")
	eq(king.facing, dir, "he turns to strike")
	foe.hp = full_hp
	king.sp = 30
	foe.facing = dir
	var king_hp := king.hp
	b.reaction_strike(foe, king, 10, "Counter!", false)
	eq(foe.facing, -dir, "a counter turns to its target")
	king.hp = king_hp
	# the enemy's own square spell
	var square := RealtimeTest.square_skill()
	b.enemy_extra_skills = [square]
	ok(b.skills_of(foe).has(square) and not b.skills_of(king).has(square), "only the enemy has the square spell")
	eq(RealtimeRules.charge_seconds(square), 6.0, "it charges for 6 seconds")
	ok(RealtimeRules.charges(square), "so it is a charged spell")
	var sq := b.preview(foe, BattleAction.use(square), king.cell)
	ok(sq.hits.any(func(x): return x.target == king), "it can be put on the king")
	var xs := sq.area.tiles.map(func(t): return t.x)
	var ys := sq.area.tiles.map(func(t): return t.y)
	ok(xs.max() - xs.min() <= 3 and ys.max() - ys.min() <= 3, "never wider than 4 x 4 (%d tiles open here)" % sq.area.tiles.size())
	var most := 0
	for gx in s.grid.width:
		for gy in s.grid.depth:
			most = maxi(most, b.square_tiles(Vector2i(gx, gy), 4).size())
	eq(most, 16, "all 16 tiles on open ground")
	eq(SkillLook.art(square), "void", "drawn as void")
	# the enemy chooses it, and how long it thinks
	var was_turn := b.current
	var was_acted := b.acted
	var was_moved := b.moved
	b.current = foe
	b.acted = false
	b.moved = false
	var used: Array = [foe.ai_used.duplicate(), foe.ai_last, foe.sp]
	b.extra_skills = []
	var began := Time.get_ticks_msec()
	var plan := EnemyAI.plan(b, foe)
	print("enemy plan with the square spell: ", Time.get_ticks_msec() - began, " ms, chose ", plan.action.display_name() if plan.action else "nothing")
	ok(plan.acts() and plan.action.skill == square, "the computer uses its square spell")
	b.extra_skills = skills
	b.current = was_turn
	b.acted = was_acted
	b.moved = was_moved
	foe.ai_used = used[0]
	foe.ai_last = used[1]
	b.enemy_extra_skills = []
	# the lance charges, then lands on its marked line
	b.current = king
	b.acted = false
	king.sp = 30
	king.facing = -dir
	var cast := b.perform(king, BattleAction.use(lance), start + dir * 5)
	ok(cast.ok and cast.hits.is_empty(), "casting only marks the line " + cast.error)
	eq(king.facing, dir, "the caster turns to its spell")
	ok(not b.lock_facing(king, -dir), "and cannot turn away while it charges")
	eq(king.facing, dir, "still facing the spell")
	eq(b.telegraphs.size(), 1, "one charge")
	if b.telegraphs.size() == 1:
		var t: Dictionary = b.telegraphs[0]
		eq(float(t.time), 4.0, "4 seconds on its timer")
		ok(t.tiles.has(foe.cell), "the foe stands on the marked line")
		eq(b.tick_charges(3.9).size(), 0, "not at 3.9 s")
		# the caster is locked on its tile while it charges
		ok(b.is_charging(king), "the king is charging")
		eq(b.move_budget(king), 0, "no walking while charging")
		var side := start + Vector2i(dir.y, dir.x)
		b.moved = false
		ok(not b.run_step(king, side), "cannot run while charging")
		ok(not b.move(king, side), "cannot walk while charging")
		eq(king.cell, start, "still on its tile")
		eq(b.tick_charges(0.2).size(), 1, "due at 4 s")
		var hp := foe.hp
		var lr := b.land_charge(t)
		ok(lr.ok and foe.hp < hp, "it lands on the foe " + lr.error)
		ok(not b.is_charging(king) and b.move_budget(king) > 0, "released: free to move again")
	# a foe that steps off the line dodges it
	b.acted = false
	s.grid.move_occupant(king, start)
	king.cell = start
	b.perform(king, BattleAction.use(lance), start + dir * 5)
	if b.telegraphs.size() == 1:
		var off := foe.cell + Vector2i(dir.y, dir.x)
		if s.grid.can_stand(off):
			s.grid.move_occupant(foe, off)
			foe.cell = off
			var hp2 := foe.hp
			var miss := b.land_charge(b.telegraphs[0])
			ok(not miss.ok and foe.hp == hp2, "stepped off the line: nothing hit")
	# still charging when its next turn comes: it goes off first, then the turn is played as usual
	b.telegraphs.clear()
	b.acted = false
	s.grid.move_occupant(foe, start + dir * 2)
	foe.cell = start + dir * 2
	b.perform(king, BattleAction.use(lance), start + dir * 5)
	ok(b.is_charging(king), "charging into its next turn")
	b.acted = false  # the caster's next turn
	b.moved = false
	var hp3 := foe.hp
	var landed := b.land_telegraphs(king)
	ok(landed.size() == 1 and landed[0].ok and foe.hp < hp3, "it goes off at the start of the turn")
	ok(not b.acted and not b.is_charging(king) and b.move_budget(king) > 0, "and the caster acts and moves as normal")
	s.queue_free()
	await get_tree().process_frame


## The battle screen with real-time turns (animated, as in the game).
func burst() -> void:
	RealtimeRules.force = true
	BattleStage.show_intro = false
	var s := make_stage(true)
	RealtimeRules.force = false
	ok(s.rt != null, "the burst is on")
	if s.rt == null:
		s.queue_free()
		return
	var n := 0
	while (s.battle.current == null or s.battle.current.team != 0 or s.rt.phase == RealtimeBurst.Phase.NONE) and n < 3000 and s.mode != BattleStage.Mode.OVER:
		await get_tree().process_frame
		n += 1
	var bu := s.battle.current
	ok(bu != null and bu.team == 0, "a player turn")
	if bu == null or bu.team != 0:
		s.queue_free()
		return
	eq(s.rt.phase, RealtimeBurst.Phase.BURST, "it starts with the run")
	ok(s.rt.ring.visible, "the clock ring shows")
	ok(s.rt.ring.position.distance_to(s.views[bu].position + Vector3(0, ClockRing.LIFT, 0)) < 0.01, "under the active unit's feet")
	eq(ClockRing.tint_for(1.0), ClockRing.CALM, "calm with a full clock")
	eq(ClockRing.tint_for(0.0), ClockRing.URGENT, "red as it runs out")
	eq(s.battle.move_budget(bu), RealtimeRules.run_tiles(bu), "no stamina: the clock alone sets the reach")
	ok(s.battle.move_budget(bu) > bu.stat(StatModifier.Stat.MOVE), "further than the Move stat")
	var targets := s.highlights.shown(TileHighlights.Kind.MOVE)
	ok(not targets.is_empty(), "tiles to run to")
	var goal := TacticalGrid.NO_CELL
	for c in targets:
		if absi(c.x - bu.cell.x) + absi(c.y - bu.cell.y) == 1:
			goal = c
			break
	if goal == TacticalGrid.NO_CELL and not targets.is_empty():
		goal = targets[0]
	var t0 := s.rt.time_left
	s.tap_cell(goal)
	n = 0
	while bu.cell != goal and n < 600 and s.rt.phase == RealtimeBurst.Phase.BURST:
		await get_tree().process_frame
		n += 1
	eq(bu.cell, goal, "the click ran there")
	ok(s.rt.time_left < t0, "the clock ran")
	ok(s.battle.moved, "the run counts as the turn's move")
	# once it has moved, the clock keeps running in a menu (owner, Nov 30 2026); the unit stands
	s.rt.time_left = maxf(s.rt.time_left, 3.0)
	var at_cell := bu.cell
	s._on_action_chosen(BattleAction.attack())
	var frozen := s.rt.time_left
	for i in 20:
		await get_tree().process_frame
	ok(s.rt.time_left < frozen, "time passes while aiming after the first step")
	ok(s.rt.ring.visible and not s.rt.ring.paused, "the ring stays lit while the clock runs")
	eq(bu.cell, at_cell, "the unit stands while aiming")
	# time runs out while aiming: it stands, and the aim is left alone
	s.rt.time_left = 0.02
	for i in 5:
		await get_tree().process_frame
	eq(s.rt.phase, RealtimeBurst.Phase.STILL, "time up while aiming: it stands")
	ok(s.mode in [BattleStage.Mode.AIM, BattleStage.Mode.CONFIRM], "still aiming")
	s.cancel()
	s.rt.phase = RealtimeBurst.Phase.BURST  # back to the run for the checks below
	s.rt.time_left = 3.0
	s._player_commands()
	frozen = s.rt.time_left
	# turning is enough to choose where it goes
	var toward := BattleController.dir_toward(bu.cell, s.battle.nearest_foe(bu).cell)
	var thrust_t: SkillData = RealtimeTest.line_skills()[1]
	s.cancel()
	var extra := s.battle.extra_skills
	s.battle.extra_skills = [thrust_t]
	var sp_was := bu.sp
	bu.sp = 30
	s._on_action_chosen(BattleAction.use(thrust_t))
	for d in [toward, -toward]:
		if not s.battle.line_tiles(bu.cell, d, 3).is_empty():
			ok(s.aim_direction(d), "turn while aiming")
			eq(bu.facing, d, "it faces that way")
			eq(s.mode, BattleStage.Mode.CONFIRM, "and the attack is aimed, ready to confirm")
			eq(BattleController.dir_toward(bu.cell, s.aim), d, "aimed that way")
	s.cancel()
	s.battle.extra_skills = extra
	bu.sp = sp_was
	s._on_action_chosen(BattleAction.attack())
	s.cancel()
	for i in 5:
		await get_tree().process_frame
	ok(s.rt.time_left < frozen, "the clock runs again after Cancel (mode %s phase %s palette %s action %s busy %s)" % [s.mode, s.rt.phase, s.hud.palette.state, s.action, s.rt._busy])
	# time runs out: the unit stands and may still act
	s.rt.time_left = 0.02
	for i in 10:
		await get_tree().process_frame
	eq(s.rt.phase, RealtimeBurst.Phase.STILL, "time up: it stands")
	ok(not s.rt.ring.visible, "the ring is spent")
	eq(s.mode, BattleStage.Mode.IDLE, "the commands are open")
	# casting a charged spell ends the turn at once, the caster facing the spell
	var lance: SkillData = RealtimeTest.line_skills()[0]
	s.battle.extra_skills = [lance]
	bu.sp = 30
	var lance_aims := s.battle.highlights(bu, BattleAction.use(lance))
	ok(not lance_aims.is_empty(), "somewhere to cast the lance")
	if not lance_aims.is_empty():
		var at: Vector2i = lance_aims[-1]
		var want := BattleController.dir_toward(bu.cell, at)
		s.action = BattleAction.use(lance)
		s.aim = at
		await s._perform()
		for i in 3:
			await get_tree().process_frame
		ok(s.battle.current != bu or s.mode == BattleStage.Mode.OVER, "casting the charge ended the turn")
		eq(bu.facing, want, "facing the spell")
		if s.battle.is_charging(bu) and not s.battle.telegraphs.is_empty():
			ok(s.board.curtain("warning") != null, "the charging lance stands in a curtain of light")
		ok(BattleStage.wants_curtain(BattleAction.use(RealtimeTest.line_skills()[1])), "every skill gets the curtain")
		ok(not BattleStage.wants_curtain(BattleAction.attack()), "the basic attack keeps the plain columns")
		eq(AreaCurtain.outline([Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)]).size(), 8, "one wall round a line, none between its tiles")
		ok(s.battle.is_charging(bu) or s.mode == BattleStage.Mode.OVER, "still charging into the next turns")
		# the turn-order fuse: a charge's seconds on its caster's cards (checked on a shown card with a made-up charge)
		var bar := s.hud.turn_order
		ok(bar.entries.size() >= 3, "cards in the turn order")
		if bar.entries.size() >= 3:
			var who: BattleUnit = bar.entries[1]
			var other: BattleUnit = bar.entries[2] if bar.entries[2] != who else bar.entries[0]
			bar.show_fuses([{"user": who, "time": 2.4, "total": 3.0}, {"user": who, "time": 3.6, "total": 4.2}])
			var parts: Array = bar._fuses[who][0]
			eq(parts[0].text, "2.4s", "the card shows the soonest charge's seconds")
			ok(parts[0].visible and parts[1].visible, "badge and fuse line shown")
			ok(absf(parts[1].anchor_right - 0.8) < 0.001, "the line has drained by the share spent")
			ok(not bar._fuses[other][0][0].visible, "a unit not charging has no fuse")
			bar.show_fuses([{"user": who, "time": 0.6, "total": 3.0}])
			eq(parts[0].get_theme_color("font_color"), TurnOrderBar.FUSE_HOT, "red in the last second")
			bar.show_fuses([])
			ok(not parts[0].visible and not parts[1].visible, "gone once it has landed")
		eq(SkillLook.art(lance), "spark", "the lance is drawn as lightning")
		var charge := {"user": bu, "action": BattleAction.use(lance), "origin": bu.cell, "aim": at, "tiles": [bu.cell + want, at]}
		var made := s.feedback.fx_root.get_child_count()
		ok(s.line_bolt(charge), "the lance draws its bolt down the line")
		ok(s.feedback.fx_root.get_child_count() > made, "the bolt is on the board")
	else:
		s.end_turn()
		for i in 3:
			await get_tree().process_frame
	ok(s.battle.current != bu or s.mode == BattleStage.Mode.OVER, "the turn ended")
	ok(not s.rt.ring.visible or s.battle.current.team == 0, "the ring goes with the turn")
	s.queue_free()
	await get_tree().process_frame


# ---------- Elemental Footsteps: the trail of fire ----------

func footsteps() -> void:
	RealtimeRules.force = true
	BattleStage.show_intro = false
	var s := make_stage(true)
	RealtimeRules.force = false
	var skill := RealtimeTest.footsteps_skill()
	s.battle.ally_extra_skills = [skill]
	var n := 0
	while (s.battle.current == null or s.battle.current.team != 0 or s.rt.phase == RealtimeBurst.Phase.NONE) and n < 3000 and s.mode != BattleStage.Mode.OVER:
		await get_tree().process_frame
		n += 1
	var bu := s.battle.current
	ok(bu != null and bu.team == 0, "a player turn")
	if bu == null or bu.team != 0:
		s.queue_free()
		return
	var foe := s.battle.nearest_foe(bu)
	ok(s.battle.skills_of(bu).has(skill) and not s.battle.skills_of(foe).has(skill), "only the party has the footsteps")
	ok(not RealtimeRules.charges(skill), "they are not charged")
	bu.sp = 30
	s.action = BattleAction.use(skill)
	s.aim = bu.cell
	await s._perform()
	eq(s.battle.current, bu, "casting them does not end the turn")
	eq(s.rt.phase, RealtimeBurst.Phase.BURST, "the run goes on")
	ok(s.battle.laying_fire(bu) and s.battle.acted, "the cast was the turn's action")
	eq(bu.sp, 26, "4 SP")
	ok(s.battle.fires.is_empty(), "nothing burns before a step")
	var start := bu.cell
	var goal := TacticalGrid.NO_CELL
	var came := s.rt._reach()
	for c in came:
		if absi(c.x - start.x) + absi(c.y - start.y) == 3:
			goal = c
			break
	ok(goal != TacticalGrid.NO_CELL, "somewhere to run")
	s.tap_cell(goal)
	n = 0
	while bu.cell != goal and n < 900 and s.rt.phase == RealtimeBurst.Phase.BURST:
		await get_tree().process_frame
		n += 1
	ok(s.battle.fires.has(start) and not s.battle.fires.has(bu.cell), "the tiles behind burn, not the one underfoot")
	ok(s.battle.fires.size() >= 3, "a trail (%d tiles)" % s.battle.fires.size())
	ok(s.fire_trail != null and s.fire_trail.cells.size() == s.battle.fires.size(), "and it is drawn")
	ok(s.grid.burns(start, foe.team) and not s.grid.burns(start, bu.team), "shut to the other side only")
	var reach := s.grid.reachable(foe.cell, 400, 9, foe.team)
	ok(s.battle.fires.keys().all(func(c): return not reach.can_reach(c)), "no enemy walk goes into the flames")
	ok(not s.grid.reachable(bu.cell, 400, 9, bu.team).path_to(start).is_empty(), "its own side walks through")
	s.queue_free()
	await get_tree().process_frame

	# the wall itself, and how long it lasts, on a bare grid
	var g := make_stage(false)
	var caster := g.battle.next_turn()
	var wall: Array[Vector2i] = []
	for x in g.grid.width:
		wall.append(Vector2i(x, g.grid.depth / 2))
	var low := Vector2i(g.grid.width / 2, 0)
	for c in wall:
		g.battle.light_fire(c, caster, 2)
	var other := 1 - caster.team
	var across := g.grid.reachable(wall[0] + Vector2i(0, -1), 400, 9, other).cells()
	ok(across.all(func(c): return c.y < g.grid.depth / 2), "a full line seals the way across")
	var count_lit := g.battle.fires.size()
	ok(count_lit > 0, "lit")
	g.battle._age_fires(caster)
	eq(g.battle.fires.size(), count_lit, "still burning at the caster's next turn")
	g.battle._age_fires(caster)
	ok(g.battle.fires.is_empty() and g.grid.fire_teams.is_empty(), "out after 2 turn cycles")
	eq(FireTrail.sheets({Vector2i(0, 0): {}, Vector2i(1, 0): {}}).size(), 8, "four flame sheets a tile")
	g.queue_free()
	await get_tree().process_frame


# ---------- confused and berserk: the run that is only half the player's ----------

func unruly() -> void:
	RealtimeRules.force = true
	BattleStage.show_intro = false
	var s := make_stage(true)
	RealtimeRules.force = false
	var n := 0
	while (s.battle.current == null or s.battle.current.team != 0 or s.rt.phase == RealtimeBurst.Phase.NONE) and n < 3000 and s.mode != BattleStage.Mode.OVER:
		await get_tree().process_frame
		n += 1
	var bu := s.battle.current
	ok(bu != null and bu.team == 0, "a player turn")
	if bu == null or bu.team != 0:
		s.queue_free()
		return
	# the test keys: on from the next turn, Haste and Slow replacing each other
	s.rt.toggle_status(BattleUnit.HASTE)
	s.rt.toggle_status(BattleUnit.SLOWED)
	ok(not bu.has_status(BattleUnit.SLOWED), "not in the middle of a turn")
	s.rt._apply_pending(bu)
	ok(bu.has_status(BattleUnit.SLOWED) and not bu.has_status(BattleUnit.HASTE), "the later one wins")
	s.rt.begin(bu)
	ok(absf(s.rt.clock_full - RealtimeRules.burst_seconds * RealtimeRules.SLOW_SECONDS / 6.0) < 0.001, "a slowed turn has the short clock")
	ok(absf(s.rt.ring.remaining - s.rt.time_left / s.rt.clock_full) < 0.001, "which is a whole ring")
	bu.statuses.erase(BattleUnit.SLOWED)
	# berserk: it runs at the nearest unit by itself
	bu.statuses[BattleUnit.BERSERK] = 3
	s.rt.phase = RealtimeBurst.Phase.NONE
	s.rt._start_clock(bu)
	for u in s.battle.all_units():  # its own side stands aside, so the run has somewhere to go
		if u != bu and u.team == bu.team:
			s.grid.remove(u)
			u.on_field = false
	var foe := s.rt.rush_target(bu)
	ok(foe != null and foe != bu and foe.team != bu.team and not s.rt.arrived(bu, foe), "it picks someone to run at")
	var before := Vector2(foe.cell - bu.cell).length()
	var from := bu.cell
	var got := [false]
	var run := func():
		await s.rt.rush(bu)
		got[0] = true
	run.call()
	eq(s.rt.phase, RealtimeBurst.Phase.RUSH, "it takes off by itself")
	ok(s.rt.ring.visible, "the ring still counts down")
	n = 0
	while not got[0] and n < 4000:
		await get_tree().process_frame
		n += 1
	ok(got[0], "the run ends")
	ok(bu.cell != from and Vector2(foe.cell - bu.cell).length() < before, "closer to the target, with nothing held")
	ok(s.battle.moved or s.battle.current != bu, "the walk is spent")
	# the whole turn: confused, it runs, acts by itself and the turn passes on without any input
	if s.battle.current == bu and s.mode != BattleStage.Mode.OVER:
		bu.statuses.erase(BattleUnit.BERSERK)
		bu.statuses[BattleUnit.CONFUSE] = 3
		s.battle.moved = false
		s._set_mode(BattleStage.Mode.ENEMY)
		s._enemy_turn(bu)
		n = 0
		while s.battle.current == bu and s.mode != BattleStage.Mode.OVER and n < 4000:
			await get_tree().process_frame
			n += 1
		ok(s.battle.current != bu or s.mode == BattleStage.Mode.OVER, "a confused turn plays itself to the end")
	s.queue_free()
	await get_tree().process_frame


# ---------- the controller (BattlePad), with simulated pad input ----------

func press(b: int) -> void:
	var e := InputEventJoypadButton.new()
	e.device = 0
	e.button_index = b
	e.pressed = true
	Input.parse_input_event(e)
	var up := InputEventJoypadButton.new()
	up.device = 0
	up.button_index = b
	up.pressed = false
	Input.parse_input_event(up)
	await get_tree().process_frame
	await get_tree().process_frame


func stick(x: float, y: float) -> void:
	for a in [[JOY_AXIS_LEFT_X, x], [JOY_AXIS_LEFT_Y, y]]:
		var e := InputEventJoypadMotion.new()
		e.device = 0
		e.axis = a[0]
		e.axis_value = a[1]
		Input.parse_input_event(e)
	await get_tree().process_frame


func wait_player(s: BattleStage) -> bool:
	var n := 0
	while (s.battle.current == null or s.battle.current.team != 0 or not s.mode in [BattleStage.Mode.MOVE, BattleStage.Mode.IDLE]) and n < 3000 and s.mode != BattleStage.Mode.OVER:
		await get_tree().process_frame
		n += 1
	return s.battle.current != null and s.battle.current.team == 0


## A real-time turn on the pad: the stick runs, the D-pad picks a command, A opens it, B cancels, A ends the turn after acting.
func pad_realtime() -> void:
	RealtimeRules.force = true
	var s := make_stage(true)
	RealtimeRules.force = false
	ok(s.pad != null, "the controller layer is there")
	if not await wait_player(s):
		ok(false, "a player turn for the pad")
		s.queue_free()
		return
	var bu := s.battle.current
	var t0 := s.rt.time_left
	var from := bu.cell
	var moved := false
	for dir in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:  # some way is open
		await stick(dir.x, dir.y)
		for i in 45:
			await get_tree().process_frame
		await stick(0, 0)
		if bu.cell != from:
			moved = true
			break
	ok(moved, "the left stick runs the unit")
	ok(s.rt.time_left < t0, "and spends clock")
	ok(s.pad.active, "the pad is the active input")
	var menu: SteelMenu = s.hud.palette._commands
	var first := menu.selected
	await press(JOY_BUTTON_DPAD_DOWN)
	ok(menu.selected != first, "the D-pad moves the lit command")
	await press(JOY_BUTTON_DPAD_UP)
	eq(menu.selected, first, "and back")
	eq(menu.selected, s.hud.palette.attack_button, "Attack is lit")
	await press(JOY_BUTTON_A)
	ok(s.mode in [BattleStage.Mode.AIM, BattleStage.Mode.CONFIRM], "A opens the Attack aim")
	ok(s.pad.cursor != TacticalGrid.NO_CELL, "a tile cursor to aim with")
	var t := s.rt.time_left
	await press(JOY_BUTTON_DPAD_RIGHT)
	ok(s.rt.time_left < t, "the clock runs on while aiming on the pad after the first step")
	await press(JOY_BUTTON_B)
	eq(s.mode, BattleStage.Mode.MOVE, "B cancels back to the run")
	await press(JOY_BUTTON_START)
	for i in 3:
		await get_tree().process_frame
	ok(s.battle.current != bu or s.mode == BattleStage.Mode.OVER, "Start ends the turn")
	s.queue_free()
	await get_tree().process_frame


## A classic turn on the pad: the stick moves the cursor, A walks there.
func pad_classic() -> void:
	var s := make_stage(false)
	if not await wait_player(s):
		ok(false, "a classic player turn for the pad")
		s.queue_free()
		return
	var bu := s.battle.current
	var from := bu.cell
	s.pad.device = 0
	s.pad.active = true
	await stick(1, 0)
	await get_tree().process_frame
	await stick(0, 0)
	await get_tree().process_frame
	ok(s.pad.on_board, "the stick moved the tile cursor")
	var target := s.pad.cursor
	var walkable := s.highlights.shown(TileHighlights.Kind.MOVE).has(target)
	await press(JOY_BUTTON_A)
	if walkable:
		eq(bu.cell, target, "A walks to the cursor")
	else:
		eq(bu.cell, from, "A on a tile it cannot walk to does nothing")
	s.queue_free()
	await get_tree().process_frame


# ---------- the Clash (frontal blows between units facing each other) ----------

func clash() -> void:
	RealtimeRules.force = true
	var s := make_stage(true)
	RealtimeRules.force = false
	if not await wait_player(s):
		ok(false, "a player turn for the clash")
		s.queue_free()
		return
	var b := s.battle
	var me := b.current
	var foe: BattleUnit = null
	for e in b.enemies:
		if not e.is_down():
			foe = e
			break
	# stand next to the foe on a tile the attack really hits, the two facing each other
	var aim := TacticalGrid.NO_CELL
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
		var c: Vector2i = foe.cell + d
		if not s.grid.in_bounds(c) or not s.grid.can_stand(c):
			continue
		s.grid.move_occupant(me, c)
		me.cell = c
		me.facing = -d
		foe.facing = d
		foe.look = Vector2.ZERO
		if b.preview(me, BattleAction.attack(), foe.cell).hits.any(func(h): return h.target == foe):
			aim = foe.cell
			break
	if aim == TacticalGrid.NO_CELL:
		ok(true, "no tile where this attack style reaches the foe: clash checks skipped")
		s.queue_free()
		return
	eq(s.rt.clash_target(me, BattleAction.attack(), aim), foe, "facing each other: a clash")
	foe.facing = -foe.facing
	eq(s.rt.clash_target(me, BattleAction.attack(), aim), null, "a foe turned away: no clash")
	foe.facing = -foe.facing
	foe.statuses[BattleUnit.STUN] = 1
	eq(s.rt.clash_target(me, BattleAction.attack(), aim), null, "a stunned foe cannot clash")
	foe.statuses.erase(BattleUnit.STUN)
	# a round: the player (attacker) picks, the foe picks by itself
	var seen := []
	get_tree().create_timer(0.2).timeout.connect(func():
		seen.append(s.rt.clash_open and s.rt.clash_ui.visible)
		seen.append(s.rt.clash_ui.player_side)
		s.rt.clash_ui.choose_dir(ClashOverlay.directions(me, foe)[1]))
	var picks: Array = await s.rt._clash_round(me, foe)
	ok(seen.size() == 2 and seen[0], "the bars and the prompt show")
	ok(seen.size() == 2 and seen[1] == 0, "the player is the attacker")
	eq(picks[0], ClashOverlay.directions(me, foe)[1], "the player's pick (a side)")
	ok(ClashOverlay.directions(me, foe).has(picks[1]), "the foe picked one of the three")
	var dd := ClashOverlay.directions(me, foe)
	eq(dd[0], BattleController.dir_toward(me.cell, foe.cell), "the attacker's forward is the defender's back (one board direction)")
	ok(not s.rt.clash_open, "the prompt closes")
	# the outcome: the first blow dodged, the foe's counter lands
	var foe_hp := foe.hp
	var my_hp := me.hp
	var r: ActionResult = await s._resolve_clash(me, BattleAction.attack(), aim, {"dodged": true, "first_defender": foe, "last_attacker": foe, "last_defender": me})
	ok(r.ok, "the dodged blow is still the turn's action")
	eq(foe.hp, foe_hp, "the dodged blow misses")
	ok(me.hp < my_hp, "the counter lands")
	ok(b.acted, "the attacker has acted")
	s.queue_free()
	await get_tree().process_frame
