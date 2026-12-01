extends Node
## Headless checks for the bonds (Dec 2026, Bonds): ranks by points, earning by standing side by side, tending and the victory, the per-battle
## cap, the damage boost beside a bonded ally (and none apart), the forecast note, the campaign commit with its rank-ups, and the save.
## godot --headless --path godot res://tests/bond_check.tscn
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
	ranks()
	await battle()
	ok(count >= 22, "every check ran (%d)" % count)
	print("bond checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)


func ranks() -> void:
	eq(Bonds.rank_name(0), "", "no bond yet")
	eq(Bonds.rank_name(8), "C", "rank C")
	eq(Bonds.rank_name(20), "B", "rank B")
	eq(Bonds.rank_name(55), "A", "rank A just under S")
	eq(Bonds.rank_name(500), "S", "rank S is the top")
	eq(Bonds.to_next(5), 3, "points to the next rank")
	eq(Bonds.key("b", "a"), Bonds.key("a", "b"), "a pair is the same either way round")


func _board() -> TacticalGrid:
	var rows := []
	var row := []
	row.resize(8)
	row.fill("g0")
	for y in 8:
		rows.append(" ".join(PackedStringArray(row)))
	return TacticalGrid.from_rows(rows)


func battle() -> void:
	var b := BattleController.new()
	add_child(b)
	b.setup(_board())
	var g := TestBattles.game()
	var king := b.deployment.deploy_king(g.roster.king, Vector2i(2, 2))
	var cap := SampleParty.make().co_captains[0]
	var mate := b.deployment.deploy_co_captain(cap, Vector2i(2, 3))
	var ed := TestBattles.squire(3)
	ed.stats.speed = 1
	var foe := b.add_enemy(ed, Vector2i(3, 2))
	king.data.stats.speed = 30
	b.start()
	b.next_turn()
	ok(Bonds.who(king) != "" and Bonds.who(mate) != "" and Bonds.who(foe) == "", "party members have a name in the table, foes none")
	var k := Bonds.key(Bonds.who(king), Bonds.who(mate))
	var bonds := Bonds.new(b, {})
	ok(b.bonds == bonds, "the battle knows its bonds")
	eq(bonds.beside(king), [mate] as Array[BattleUnit], "the ally beside the king")
	# no bond yet: no boost
	var plain := b.preview(king, BattleAction.attack(), foe.cell).hits[0].amount
	eq(bonds.bonus_percent(king), 0, "no bond, no boost")
	# side by side at the end of a turn
	b.turn_ended.emit(king)
	eq(int(bonds.gained.get(k, 0)), Bonds.SIDE, "standing beside an ally when the turn ends earns a point")
	for i in 30:
		b.turn_ended.emit(king)
	eq(int(bonds.gained[k]), Bonds.PER_BATTLE, "a pair earns at most %d in one battle" % Bonds.PER_BATTLE)
	# a bond from before the battle boosts the damage beside the partner
	var strong := Bonds.new(b, {k: 20})
	eq(strong.bonus_percent(king), 2 * Bonds.BOOST_PER_RANK, "rank B beside the partner: +%d%%" % (2 * Bonds.BOOST_PER_RANK))
	var boosted := b.preview(king, BattleAction.attack(), foe.cell).hits[0].amount
	ok(boosted >= plain and boosted == plain * (100 + 2 * Bonds.BOOST_PER_RANK) / 100, "the attack hits harder beside a bonded ally (%d -> %d)" % [plain, boosted])
	var f := DamageForecast.make(b, king, BattleAction.attack(), foe.cell)
	ok(f.aimed.notes.any(func(n): return n.begins_with("Bond B with")), "the forecast says so (%s)" % [f.aimed.notes])
	b.grid.move_occupant(mate, Vector2i(6, 6))
	mate.cell = Vector2i(6, 6)
	eq(strong.bonus_percent(king), 0, "apart, the bond gives nothing")
	eq(b.preview(king, BattleAction.attack(), foe.cell).hits[0].amount, plain, "and the attack is plain again")
	# commit: a victory adds its share, ranks reached are reported, the campaign keeps the points
	var camp := g.campaign
	camp.bonds.clear()
	var fresh := Bonds.new(b, camp.bonds)
	fresh.earn(king, mate, 6)
	var ups := fresh.commit(camp, true)
	eq(int(camp.bonds[k]), 6 + Bonds.WON, "the victory adds its share")
	ok(ups.size() == 1 and ups[0].rank == "C", "and the pair reaches rank C (%s)" % [ups])
	var again := Bonds.new(b, camp.bonds)
	again.earn(king, mate, 1)
	eq(again.commit(camp, false).size(), 0, "no new rank, nothing to announce")
	# saved
	var res := SaveCodec.decode(SaveCodec.encode(g))
	ok(res.ok and int(res.game.campaign.bonds.get(k, 0)) == int(camp.bonds[k]), "the bonds are saved")
	b.queue_free()
	await get_tree().process_frame
