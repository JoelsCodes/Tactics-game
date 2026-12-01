extends Node
## Headless: skill shapes (SkillShape: a skill's reach is its own, not the weapon's), the enemies' charged arts (EnemyArts): their marks and
## waves, a countdown that runs only on the threatened side's time, the rest between uses, breaking a charge from behind, the tiers by chapter,
## and the AI stepping off marked ground.
## godot --headless --path godot res://tests/arts_check.tscn

var count := 0
var fails := 0


func ok(cond: bool, what: String) -> void:
	count += 1
	if not cond:
		fails += 1
		print("FAIL ", what)


func eq(a, b, what: String) -> void:
	ok(a == b, "%s (got %s, want %s)" % [what, a, b])


func _ready() -> void:
	shapes()
	ranges()
	data()
	spread()
	bands()
	waves_and_clock()
	rest_and_break()
	ai()
	print("arts checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)


func board(n := 16) -> TacticalGrid:
	var rows := []
	var row := []
	row.resize(n)
	row.fill("g0")
	for y in n:
		rows.append(" ".join(PackedStringArray(row)))
	return TacticalGrid.from_rows(rows)


func make(cls, name: String, speed := 6) -> UnitData:
	var u: UnitData = cls.new()
	u.display_name = name
	u.stats = CharacterStats.new()
	u.stats.speed = speed
	u.stats.base_max_hp = 400
	var w := WeaponItem.new()
	w.base_power = 8
	var st := WeaponStyle.new()
	st.geometry = TacticalMath.Geometry.KING
	st.reach = 1
	u.loadout = EquipmentLoadout.make(w, st)
	if u.is_human():
		u.skill_tree = SkillTree.new()
	return u


func battle() -> BattleController:
	var b := BattleController.new()
	add_child(b)
	b.setup(board())
	b.miss_chance = 0.0
	b.crit_scale = 0.0
	return b


func shapes() -> void:
	var g := board()
	var c := Vector2i(8, 8)
	eq(SkillShape.tiles(g, {"shape": "diamond", "size": 2}, c, c).size(), 13, "a diamond of radius 2 is 13 tiles")
	var ring := SkillShape.tiles(g, {"shape": "ring", "inner": 1, "size": 3}, c, c)
	ok(not ring.has(c) and not ring.has(c + Vector2i(1, 0)) and ring.has(c + Vector2i(2, 0)) and ring.has(c + Vector2i(0, 3)), "a ring leaves its eye safe")
	eq(SkillShape.tiles(g, {"shape": "box", "size": 1}, c, c).size(), 9, "a box of radius 1 is 3x3")
	eq(SkillShape.tiles(g, {"shape": "boxring", "inner": 1, "size": 2}, c, c).size(), 16, "a square ring 2 out is the 16 tiles round a 3x3")
	eq(SkillShape.tiles(g, {"shape": "cross", "size": 2}, c, c).size(), 9, "a cross with arms of 2 is 9 tiles")
	eq(SkillShape.tiles(g, {"shape": "star", "size": 2}, c, c).size(), 17, "a star with arms of 2 is 17 tiles")
	var a := SkillShape.tiles(g, {"shape": "checker", "size": 1, "parity": 0}, c, c)
	var b := SkillShape.tiles(g, {"shape": "checker", "size": 1, "parity": 1}, c, c)
	ok(a.size() == 5 and b.size() == 4 and a.has(c) and not b.has(c), "a 3x3 checkerboard: 5 of one colour, 4 of the other")
	ok(a.all(func(t): return not b.has(t)), "the two colours never share a tile")
	var beam := SkillShape.tiles(g, {"shape": "beam", "size": 4, "width": 3}, c, c + Vector2i(0, -2))
	eq(beam.size(), 12, "a beam 4 long and 3 wide, aimed north")
	ok(beam.all(func(t): return t.y < c.y), "all of it ahead of the user")
	var band := SkillShape.tiles(g, {"shape": "band", "width": 1}, c, Vector2i(8, 3))
	ok(band.size() == 16 and band.all(func(t): return t.y == 3), "a band aimed north runs the whole row through the aim")
	var self_ring := SkillShape.tiles(g, {"shape": "diamond", "size": 1, "centre": "self"}, c, Vector2i(0, 0))
	ok(self_ring.has(c + Vector2i(1, 0)) and self_ring.size() == 5, "a shape on the user sits on the user, wherever it is aimed")
	# a wall stops a beam; a high cliff shelters from a shape
	var rows := []
	for y in 10:
		var r := []
		for x in 10:
			r.append("t0" if x == 5 and y == 2 else ("s4" if x == 7 and y == 7 else "g0"))
		rows.append(" ".join(PackedStringArray(r)))
	var g2 := TacticalGrid.from_rows(rows)
	var bm := SkillShape.tiles(g2, {"shape": "beam", "size": 6, "width": 1}, Vector2i(2, 2), Vector2i(3, 2))
	ok(bm.has(Vector2i(4, 2)) and not bm.has(Vector2i(6, 2)), "a tree stops the beam")
	ok(not SkillShape.tiles(g2, {"shape": "box", "size": 2}, Vector2i(7, 6), Vector2i(7, 6)).has(Vector2i(7, 7)), "a cliff 4 levels up is out of a ground shape's reach")


func ranges() -> void:
	var jab := SkillLibrary.find("Quick Jab")
	var fire := SkillLibrary.find("Fireball")
	var meteor := SkillLibrary.find("Meteor Fall")
	eq(SkillShape.range_of(jab), 2, "a physical skill reaches 2 steps, whatever the weapon")
	eq(SkillShape.range_of(fire), 3, "a rank D spell 3")
	eq(SkillShape.range_of(meteor), 5, "a rank A spell 5")
	var b := battle()
	var king := b.deployment.deploy_king(make(KingData, "King") as KingData, Vector2i(8, 8))
	b.add_enemy(make(EnemyData, "Foe") as EnemyData, Vector2i(8, 6))
	b.start()
	var rook_aims := b.highlights(king, BattleAction.use(jab))
	king.data.loadout.weapon_style.geometry = TacticalMath.Geometry.ROOK
	king.data.loadout.weapon_style.reach = 8
	eq(b.highlights(king, BattleAction.use(jab)), rook_aims, "changing the weapon does not change where a skill reaches")
	var hl := b.highlights(king, BattleAction.use(jab))
	ok(hl.has(Vector2i(8, 6)) and hl.has(Vector2i(10, 8)) and hl.has(Vector2i(7, 7)) and not hl.has(Vector2i(8, 8)), "any tile within 2 steps ahead or beside it, never its own")
	ok(not hl.has(Vector2i(8, 9)) and not hl.has(Vector2i(9, 9)) and not hl.has(Vector2i(8, 10)), "never behind it: facing matters (it looks north)")
	king.facing = Vector2i(0, 1)
	ok(b.highlights(king, BattleAction.use(jab)).has(Vector2i(8, 10)) and not b.highlights(king, BattleAction.use(jab)).has(Vector2i(8, 6)), "turned round, the other half")
	ok(SkillShape.describe(jab).contains("front and sides"), "and the menus say so")
	ok(b.highlights(king, BattleAction.use(fire)).has(Vector2i(8, 6)), "a spell reaches every way")
	king.facing = Vector2i(0, -1)
	ok(SkillShape.describe(fire).contains("range 3"), "the menus say how far a skill reaches (%s)" % SkillShape.describe(fire))


func data() -> void:
	var arts := EnemyArts.all()
	ok(arts.size() >= 18, "every kind has an art per tier (%d)" % arts.size())
	for s in arts:
		ok(SkillShape.waves(s).size() <= EnemyArts.MAX_REGULAR_WAVES, "%s: a regular art has at most two waves (the busy patterns are for bosses)" % s.display_name)
		ok(SkillShape.has_shape(s) and float(s.fx.get("charge", 0.0)) > 0.0 and SkillFx.num(s, "cooldown") >= 2 and s.enemies_only and s.sp_cost == 0, "%s: a charged shape with a rest, free, never on its own side" % s.display_name)
		ok(SkillLibrary.find(s.display_name) == null, "%s is the enemies' alone (no relic or party skill)" % s.display_name)
	for kind in ["brute", "scout", "alpha", "mage"]:
		var boss := EnemyArts.for_boss(kind)
		ok(boss != null and SkillShape.waves(boss).size() >= 3 and boss.rank == SkillData.Rank.S, "%s: a boss art with three or more waves is kept for boss fights" % kind)
		ok(not arts.has(boss) and not EnemyArts.for_kind(kind, 3).has(boss), "%s: and no regular enemy gets it" % kind)
	eq(EnemyArts.tier_of("map_2", 1), 1, "chapter one: tier 1")
	eq(EnemyArts.tier_of("map_6", 1), 2, "chapter two: tier 2")
	eq(EnemyArts.tier_of("map_9", 1), 3, "chapter three: tier 3")
	eq(EnemyArts.tier_of("map_2", 4), 2, "a replay at level 4 brings the next tier")
	eq(EnemyArts.tier_of("map_9", 5), 3, "never past 3")
	eq(EnemyArts.tier_of("pg_3", 1), 1, "Proving Grounds by level: 1")
	eq(EnemyArts.tier_of("pg_3", 5), 3, "... up to 3")
	# each tier is bigger, quicker and stronger than the one before
	for kind in ["watchman", "brute", "scout", "hound", "slime", "mage", "alpha"]:
		var t1: SkillData = EnemyArts.for_kind(kind, 1)[0]
		var t2: SkillData = EnemyArts.for_kind(kind, 2)[0]
		var t3: SkillData = EnemyArts.for_kind(kind, 3)[0]
		var g := board(32)
		var c := Vector2i(16, 16)
		var n1 := SkillShape.all_tiles(g, t1, c, c + Vector2i(0, -2)).size()
		var n2 := SkillShape.all_tiles(g, t2, c, c + Vector2i(0, -2)).size()
		var n3 := SkillShape.all_tiles(g, t3, c, c + Vector2i(0, -2)).size()
		ok(n1 < n2 and n2 < n3, "%s: each tier covers more ground (%d, %d, %d)" % [kind, n1, n2, n3])
		ok(t1.rank < t2.rank and t2.rank < t3.rank, "%s: and is a higher rank" % kind)
		ok(float(t1.fx.charge) >= float(t2.fx.charge) and float(t2.fx.charge) >= float(t3.fx.charge), "%s: and charges no slower" % kind)
	var sk := Skirmish.setup("map_9", 1)
	var with_art := 0
	for e in sk.enemies:
		if (e[0] as EnemyData).skills.any(func(s): return EnemyArts.is_art(s) and s.display_name in ["Bolt Storm", "Earthsplitter", "Iron Tide", "Acid Flood"]):
			with_art += 1
	ok(with_art >= 4, "chapter three's enemies carry tier 3 arts (%d)" % with_art)


func waves_and_clock() -> void:
	var b := battle()
	b.realtime = true
	var king := b.deployment.deploy_king(make(KingData, "King", 6) as KingData, Vector2i(8, 6))
	var foe_d := make(EnemyData, "Sergeant", 20) as EnemyData
	var quake: SkillData = EnemyArts.for_boss("brute")  # Quake Ripple: three rings (a boss art), the wave rules in full
	foe_d.skills_only = true
	foe_d.skills.append(quake)
	var foe := b.add_enemy(foe_d, Vector2i(8, 8))
	var mate := b.add_enemy(make(EnemyData, "Mate", 1) as EnemyData, Vector2i(9, 8))
	b.start()
	b.current = foe
	b.acted = false
	b.moved = false
	var hp := king.hp
	var r := b.perform(foe, BattleAction.use(quake), foe.cell)
	ok(r.ok and king.hp == hp, "the art is cast: nothing is hit yet")
	eq(b.telegraphs.size(), 3, "three waves, three marks")
	ok(b.telegraphs.all(func(t): return t.foe_clock), "each counts down on its foes' time only")
	ok(float(b.telegraphs[1].time) > float(b.telegraphs[0].time) and float(b.telegraphs[2].time) > float(b.telegraphs[1].time), "the waves land one after another")
	ok(b.is_charging(foe), "the caster is locked while it charges")
	ok(not (b.telegraphs[0].tiles as Array).has(foe.cell), "no mark on the caster's own tile")
	eq(b.tick_charges(10.0, mate).size(), 0, "its own side's running does not bring it closer")
	var due := b.tick_charges(float(b.telegraphs[0].time) + 0.01, king)
	eq(due.size(), 1, "the party's running brings the first wave down")
	b.land_charge(due[0])
	eq(king.hp, hp, "the first wave (radius 1) misses a king 2 tiles away")
	var due2 := b.tick_charges(1.0, king)
	eq(due2.size(), 1, "a second later, the next ring")
	var r2 := b.land_charge(due2[0])
	ok(r2.ok and king.hp < hp, "the ring 2 to 3 out strikes him")
	ok(r2.hits.all(func(h): return h.target.team == 0), "an art never strikes its own side")
	var hp2 := king.hp
	b.grid.move_occupant(king, Vector2i(8, 7))  # he steps in behind the ring that has passed
	king.cell = Vector2i(8, 7)
	var due3 := b.tick_charges(1.0, king)
	b.land_charge(due3[0])
	eq(king.hp, hp2, "stepping into ground a wave has already passed is safe from the next one")
	ok(not b.is_charging(foe), "every wave down: the caster is free")


func rest_and_break() -> void:
	var b := battle()
	b.realtime = true
	var king := b.deployment.deploy_king(make(KingData, "King", 6) as KingData, Vector2i(8, 4))
	var foe_d := make(EnemyData, "Watchman", 20) as EnemyData
	var thrust: SkillData = EnemyArts.for_kind("watchman", 1)[0]
	foe_d.skills_only = true
	foe_d.skills.append(thrust)
	var foe := b.add_enemy(foe_d, Vector2i(8, 8))
	b.start()
	b.current = foe
	b.acted = false
	b.moved = false
	ok(b.highlights(foe, BattleAction.use(thrust)).has(Vector2i(8, 6)), "a beam can be aimed down any of the four lines")
	ok(b.perform(foe, BattleAction.use(thrust), Vector2i(8, 6)).ok, "the watchman charges his thrust north")
	eq(foe.facing, Vector2i(0, -1), "he turns to it and holds")
	ok((b.telegraphs[0].tiles as Array).has(Vector2i(8, 4)) and not (b.telegraphs[0].tiles as Array).has(Vector2i(8, 3)), "the beam is 4 long")
	b.end_turn()
	# the King runs round behind him and strikes his back
	b.current = king
	b.acted = false
	b.moved = false
	b.grid.move_occupant(king, Vector2i(8, 9))
	king.cell = Vector2i(8, 9)
	var broke := [false]
	b.charge_broken.connect(func(u): broke[0] = u == foe)
	var r := b.perform(king, BattleAction.attack(), foe.cell)
	ok(r.ok and broke[0] and b.telegraphs.is_empty(), "a blow on the back of a charging foe breaks its charge")
	ok(r.hit_on(foe).notes.has("Charge broken!"), "and says so")
	b.end_turn()
	eq(b.resting(foe, thrust), 2, "the art rests after use")
	foe.cooldowns[thrust.id] = 1
	b.current = foe
	b.acted = false
	ok(b.action_error(foe, BattleAction.use(thrust), Vector2i(8, 6)).begins_with("resting"), "a resting art cannot be used")
	foe.cooldowns.clear()
	eq(b.action_error(foe, BattleAction.use(thrust), Vector2i(8, 6)), "", "rested: ready again")
	# from the front it is only a blow
	var b2 := battle()
	var k2 := b2.deployment.deploy_king(make(KingData, "King", 6) as KingData, Vector2i(8, 6))
	var f2_d := make(EnemyData, "Watchman", 20) as EnemyData
	f2_d.skills_only = true
	f2_d.skills.append(thrust)
	var f2 := b2.add_enemy(f2_d, Vector2i(8, 8))
	b2.start()
	b2.current = f2
	b2.perform(f2, BattleAction.use(thrust), Vector2i(8, 6))
	b2.end_turn()
	b2.current = k2
	b2.acted = false
	b2.grid.move_occupant(k2, Vector2i(8, 7))
	k2.cell = Vector2i(8, 7)
	b2.perform(k2, BattleAction.attack(), f2.cell)
	eq(b2.telegraphs.size(), 1, "struck from the front, the charge holds")


func ai() -> void:
	# the party's side (as the playtests play it) steps off a foe's marks
	var b := battle()
	var king := b.deployment.deploy_king(make(KingData, "King", 6) as KingData, Vector2i(8, 6))
	var foe_d := make(EnemyData, "Sergeant", 1) as EnemyData
	foe_d.skills_only = true
	var foe := b.add_enemy(foe_d, Vector2i(8, 12))
	b.start()
	var mark := []
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			mark.append(Vector2i(8 + dx, 6 + dy))
	b.telegraphs.append({"user": foe, "action": BattleAction.use(EnemyArts.for_kind("brute", 1)[0]), "aim": foe.cell, "tiles": mark, "origin": foe.cell, "time": 3.0, "total": 3.0, "foe_clock": true})
	b.current = king
	b.acted = false
	b.moved = false
	var p := EnemyAI.plan(b, king)
	var end := p.move_to if p.moves() else king.cell
	ok(not mark.has(end), "the AI ends its turn off the marked tiles (%s)" % end)
	ok(EnemyAI.marked(b, foe, king.cell) == 0, "a caster's own side ignores marks that never hit it")
	# an enemy with a ready art and a foe to catch uses it
	var b2 := battle()
	var k2 := b2.deployment.deploy_king(make(KingData, "King", 1) as KingData, Vector2i(8, 6))
	var e_d := make(EnemyData, "Scout", 20) as EnemyData
	e_d.skills_only = true
	e_d.skills.append(EnemyArts.for_kind("scout", 1)[0])
	var e := b2.add_enemy(e_d, Vector2i(8, 11))
	b2.start()
	e.add_status(BattleUnit.ROOT, 1)  # it cannot walk up to strike: the art is its way to reach him
	b2.current = e
	b2.acted = false
	b2.moved = false
	var p2 := EnemyAI.plan(b2, e)
	ok(p2.acts() and p2.action.skill != null and EnemyArts.is_art(p2.action.skill), "an enemy with a ready art throws it (%s)" % (p2.action.display_name() if p2.acts() else "nothing"))


## An enemy's many-tile skill lands softer than its single-target blow, and softer the more tiles it covers (SpreadRules).
func spread() -> void:
	eq(SpreadRules.percent(1), 100, "one tile: no cap")
	ok(SpreadRules.percent(4) < 100 and SpreadRules.percent(9) < SpreadRules.percent(4) and SpreadRules.percent(30) < SpreadRules.percent(9), "more tiles, softer")
	for s in EnemyArts.all():
		ok(SpreadRules.tiles_of(s) > 1, "%s counts as many tiles" % s.display_name)
	var b := battle()
	var mine := b.deployment.deploy_king(make(KingData, "King", 6) as KingData, Vector2i(8, 6))
	var foe := b.add_enemy(make(EnemyData, "Sergeant", 6) as EnemyData, Vector2i(8, 8))
	var one := TargetArea.new()
	one.tiles = [mine.cell]
	one.aim = mine.cell
	var blow := DamageFormula.amount(foe, mine, BattleAction.attack(), 1, one, mine.cell)
	for s in EnemyArts.all():
		if not s.is_physical():
			continue
		var cut := SpreadRules.limit(foe, mine, BattleAction.use(s), mine.cell, 1, blow * 3)
		ok(cut < blow or blow <= 1, "%s lands softer than the plain attack (%d against %d)" % [s.display_name, cut, blow])
		ok(SpreadRules.limit(mine, foe, BattleAction.use(s), foe.cell, 1, 999) < 999, "the party pays the price of many tiles too (%s)" % s.display_name)
		eq(SpreadRules.limit(foe, mine, BattleAction.use(s), mine.cell, 1, 1), 1, "a cap never raises a blow")


## Every damaging skill in the game, used on one target: more than the plain attack, never much more (SpreadRules, the band).
func bands() -> void:
	var b := battle()
	var mine := b.deployment.deploy_king(make(KingData, "King", 6) as KingData, Vector2i(8, 6))
	var foe := b.add_enemy(make(EnemyData, "Sergeant", 6) as EnemyData, Vector2i(8, 7))
	var one := TargetArea.new()
	one.origin = mine.cell
	one.aim = foe.cell
	one.tiles = [foe.cell]
	var blow := DamageFormula.amount(mine, foe, BattleAction.attack(), 1, one, foe.cell)
	var seen := 0
	var off: Array[String] = []
	for sk in SkillLibrary.all():
		if DamageFormula.effect_of(sk.category) != DamageFormula.Effect.DAMAGE or (sk.base_power <= 0 and not sk.is_physical()) or sk.spare or sk.fx.has("pct_hp") or SupportRules.is_support(sk):
			continue
		seen += 1
		var raw := DamageFormula.amount(mine, foe, BattleAction.use(sk), 1, one, foe.cell)
		var held := SpreadRules.band(mine, foe, BattleAction.use(sk), one, foe.cell, raw)
		if held <= blow or held > ceili(blow * 1.46):
			off.append("%s %d (attack %d)" % [sk.display_name, held, blow])
	ok(seen > 40, "the damaging skills are looked at (%d)" % seen)
	ok(off.is_empty(), "each hits more than the attack and no more than about 45%% over it: %s" % [off.slice(0, 8)])
	var low := SkillData.new()
	low.rank = SkillData.Rank.E
	var high := SkillData.new()
	high.rank = SkillData.Rank.S
	ok(SpreadRules.band_of(high).x > SpreadRules.band_of(low).x, "a higher rank hits harder")
