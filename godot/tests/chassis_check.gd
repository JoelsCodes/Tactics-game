extends Node
## Headless checks for the chassis system (Dec 2026, Chassis / ChassisField / ChassisPage): levels from CP, wearing and unlocking, story chassis,
## rank shifts and the body's stats, passives learned and slotted, mastery for good, the save, and in a battle: a support passive's damage,
## a turn-mode Counter, Last Prayer, Second Wind, Heavy Step and the CP an action earns (with the allies' share).
## godot --headless --path godot res://tests/chassis_check.tscn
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
	SaveSystem.dir = "user://test_saves_chassis"
	rules()
	save()
	await battle()
	await page()
	ok(count >= 40, "every check ran (%d)" % count)
	print("chassis checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)


func _stats(name := "Tester") -> CharacterStats:
	var s := CharacterStats.new()
	s.display_name = name
	s.defense = 6
	s.move = 4
	s.jump = 2
	return s


func rules() -> void:
	eq(Chassis.level_for(0), 0, "no CP, level 0")
	eq(Chassis.level_for(60), 1, "60 CP is level 1")
	eq(Chassis.level_for(1499), 4, "just under mastery")
	eq(Chassis.level_for(1500), 5, "mastery")
	var s := _stats()
	ok(s.chassis == null and s.rank_of(Proficiency.Category.PHYSICAL) == s.base_rank_of(Proficiency.Category.PHYSICAL), "no chassis, no change")
	eq(String(Chassis.state(s).id), "squire", "everyone starts as a Squire")
	var def0 := s.final_stat(StatModifier.Stat.DEFENSE)
	var move0 := s.final_stat(StatModifier.Stat.MOVE)
	ok(Chassis.wear(s, "knight"), "the Knight is open from the start")
	eq(s.rank_of(Proficiency.Category.PHYSICAL), TacticalMath.Rank.B, "a Knight's Physical is one rank better (C to B)")
	eq(s.rank_of(Proficiency.Category.ELEMENTAL), TacticalMath.Rank.D, "and Elemental one worse")
	eq(s.base_rank_of(Proficiency.Category.PHYSICAL), TacticalMath.Rank.C, "the own rank is untouched")
	s.physical_rank = TacticalMath.Rank.S
	eq(s.rank_of(Proficiency.Category.PHYSICAL), TacticalMath.Rank.S, "never past S")
	s.physical_rank = TacticalMath.Rank.C
	ok(s.final_stat(StatModifier.Stat.DEFENSE) > def0, "a Knight's body: more Defense while worn")
	eq(s.final_stat(StatModifier.Stat.MOVE), move0 - 1, "and Move -1")
	ok(not Chassis.wear(s, "spellblade"), "the Spellblade is locked at first")
	ok(Chassis.lock_text(s, "spellblade").contains("Knight 3"), "and says what opens it: %s" % Chassis.lock_text(s, "spellblade"))
	ok(not Chassis.shown_for(s).has("crown") and not Chassis.is_open(s, "crown"), "someone else's story chassis is not listed")
	var king := _stats("Alaric")
	ok(Chassis.shown_for(king).has("crown") and Chassis.is_open(king, "crown") and not Chassis.shown_for(king).has("brawler"), "Alaric has the Crown, not Rex's Brawler")
	# learning by CP
	var got := Chassis.earn(s, 60)
	eq(got, ["counter"] as Array[String], "level 1 as a Knight teaches Counter")
	ok(Chassis.equip(s, "reaction", "counter"), "Counter goes in the reaction slot")
	ok(not Chassis.equip(s, "support", "counter"), "not in the support slot")
	ok(not Chassis.equip(s, "support", "shield_wall"), "a passive not learned yet cannot be slotted")
	Chassis.state(s).add_cp(&"knight", 400)
	Chassis.state(s).add_cp(&"mage", 200)
	ok(Chassis.is_open(s, "spellblade") and Chassis.wear(s, "spellblade"), "Knight 3 and Mage 2 open the Spellblade")
	ok(Chassis.active(Chassis.state(s)).has("counter"), "a passive stays slotted in another chassis")
	# movement passive and mastery
	Chassis.wear(s, "squire")
	var mg1 := s.final_stat(StatModifier.Stat.MOVE)
	Chassis.state(s).add_cp(&"scout", 460)
	ok(Chassis.equip(s, "movement", "fleet"), "Fleet learned at Scout 3")
	eq(s.final_stat(StatModifier.Stat.MOVE), mg1 + 1, "Fleet: +1 Move")
	var hp0 := s.max_hp()
	Chassis.state(s).add_cp(&"squire", 1500)
	ok(Chassis.mastered(Chassis.state(s)).has("squire") and s.max_hp() > hp0, "mastering the Squire adds HP (%d -> %d)" % [hp0, s.max_hp()])
	Chassis.wear(s, "knight")
	ok(Chassis.modifiers(Chassis.state(s)).any(func(m): return m.stat == StatModifier.Stat.MAX_HP and m.percent == 5), "and keeps it in the Knight")
	# growth: each level is grown in the chassis worn then, and kept (Final Fantasy Tactics' model)
	var kn1 := CoCaptainData.new()
	kn1.stats = CharacterStats.new()
	Chassis.state(kn1.stats).id = &"knight"
	var mageu := CoCaptainData.new()
	mageu.stats = CharacterStats.new()
	Chassis.state(mageu.stats).id = &"mage"
	kn1.stats.add_exp(ExperienceCurve.to_next(1) * 30)
	mageu.stats.add_exp(ExperienceCurve.to_next(1) * 30)
	ok(kn1.stats.level == mageu.stats.level and kn1.stats.level > 5, "both levelled the same (%d)" % kn1.stats.level)
	ok(kn1.stats.growth(StatModifier.Stat.DEFENSE) > mageu.stats.growth(StatModifier.Stat.DEFENSE) and mageu.stats.growth(StatModifier.Stat.MAGIC) > kn1.stats.growth(StatModifier.Stat.MAGIC), "a Knight grows Defense faster, a Mage Magic")
	var kept := kn1.stats.growth(StatModifier.Stat.DEFENSE)
	Chassis.state(kn1.stats).id = &"mage"
	ok(is_equal_approx(kn1.stats.growth(StatModifier.Stat.DEFENSE), kept), "changing chassis keeps the growth already earned")
	var even := CoCaptainData.new()
	even.stats = CharacterStats.new()
	even.stats.level = 21
	ok(is_equal_approx(even.stats.growth(StatModifier.Stat.ATTACK), (Chassis.EVEN_C + 21.0) / (Chassis.EVEN_C + 1.0)), "a Squire career grows (C + level) / (C + 1)")
	var lines := ChassisPage.lines(s, "knight")
	ok(lines.any(func(l): return l.contains("Physical +1")) and lines.any(func(l): return l.contains("Counter")), "the page lists the ranks and passives")


func save() -> void:
	var g := TestBattles.game()
	var st := g.roster.king.stats
	Chassis.state(st).add_cp(&"knight", 250)
	Chassis.wear(st, "knight")
	Chassis.equip(st, "reaction", "counter")
	var base := st.base_rank_of(Proficiency.Category.PHYSICAL)
	var res := SaveCodec.decode(SaveCodec.encode(g))
	var s2: CharacterStats = res.game.roster.king.stats if res.ok else null
	ok(s2 != null and s2.chassis != null, "the chassis is saved")
	if s2 == null or s2.chassis == null:
		return
	eq(String(s2.chassis.id), "knight", "the worn chassis")
	eq(s2.chassis.cp(&"knight"), 250, "the points")
	eq(String(s2.chassis.equipped.reaction), "counter", "the slotted passive")
	eq(s2.base_rank_of(Proficiency.Category.PHYSICAL), base, "the own rank is saved, not the shifted one")


func _board() -> TacticalGrid:
	var rows := []
	var row := []
	row.resize(8)
	row.fill("g0")
	for y in 8:
		rows.append(" ".join(PackedStringArray(row)))
	return TacticalGrid.from_rows(rows)


func _hit(target: BattleUnit, amount: int) -> ActionResult:
	var r := ActionResult.new()
	r.ok = true
	r.action = BattleAction.attack()
	var h := ActionResult.Hit.new()
	h.target = target
	h.tile = target.cell
	h.amount = amount
	r.hits.append(h)
	return r


func battle() -> void:
	var b := BattleController.new()
	add_child(b)
	b.setup(_board())
	b.miss_chance = 0.0
	b.crit_scale = 0.0
	var g := TestBattles.game()
	var king := b.deployment.deploy_king(g.roster.king, Vector2i(2, 2))
	var cap := SampleParty.make().co_captains[0]
	var mate := b.deployment.deploy_co_captain(cap, Vector2i(2, 4))
	var ed := TestBattles.squire(3)
	ed.stats.speed = 1
	var foe := b.add_enemy(ed, Vector2i(3, 2))
	king.data.stats.speed = 30
	b.start()
	b.next_turn()
	var cf := ChassisField.new(b)
	ok(b.chassis == cf, "the battle knows its chassis field")
	var st := king.data.stats
	st.chassis = null
	Chassis.state(st)
	var plain := b.preview(king, BattleAction.attack(), foe.cell).hits[0].amount
	Chassis.state(st).add_cp(&"scout", 200)
	ok(Chassis.equip(st, "support", "opportunist"), "Opportunist slotted")
	eq(b.preview(king, BattleAction.attack(), foe.cell).hits[0].amount, plain, "Opportunist does nothing while the foe is above half HP")
	foe.hp = foe.max_hp() / 3
	eq(b.preview(king, BattleAction.attack(), foe.cell).hits[0].amount, maxi(1, plain * 115 / 100), "and +15% once it is under half")
	foe.hp = foe.max_hp()
	# Counter in a turn battle: only with the passive
	var r0 := _hit(king, 5)
	b._counters(foe, BattleAction.attack(), r0)
	ok(r0.followups.is_empty(), "no Counter without the passive in a turn battle")
	Chassis.state(st).add_cp(&"knight", 60)
	Chassis.equip(st, "reaction", "counter")
	var r1 := _hit(king, 5)
	b._counters(foe, BattleAction.attack(), r1)
	ok(r1.followups.size() == 1 and r1.followups[0].label == "Counter!", "with Counter the King strikes back")
	ok(RealtimeRules.has_reaction(king, "counter"), "and in real time too")
	# Last Prayer
	Chassis.state(st).add_cp(&"pilgrim", 60)
	Chassis.equip(st, "reaction", "last_prayer")
	var r2 := _hit(king, king.hp + 50)
	r2.hits[0].knocked_out = true
	cf.before_apply(foe, BattleAction.attack(), r2)
	ok(r2.hits[0].amount == king.hp - 1 and not r2.hits[0].knocked_out, "Last Prayer leaves 1 HP")
	var r3 := _hit(king, king.hp + 50)
	cf.before_apply(foe, BattleAction.attack(), r3)
	ok(r3.hits[0].amount == king.hp + 50, "only once a battle")
	# Second Wind
	Chassis.state(st).add_cp(&"squire", 200)
	ok(Chassis.equip(st, "reaction", "second_wind"), "Second Wind learned at Squire 2")
	king.hp = king.max_hp() / 5
	var low := king.hp
	cf.after_hits(foe, BattleAction.attack(), _hit(king, 1))
	ok(king.hp > low, "Second Wind heals under 30%% HP (%d -> %d)" % [low, king.hp])
	# Heavy Step
	ok(ChassisField.pushable(king), "pushable without Heavy Step")
	Chassis.state(st).add_cp(&"knight", 400)
	Chassis.equip(st, "movement", "heavy_step")
	ok(not ChassisField.pushable(king), "Heavy Step: cannot be pushed")
	# CP for an action, and the allies' share
	var k0 := Chassis.state(st).cp(Chassis.state(st).id)
	var ms := Chassis.state(mate.data.stats)
	var m0 := ms.cp(ms.id)
	b.current = king
	var act := _hit(foe, 1)
	b.action_performed.emit(act)
	eq(Chassis.state(st).cp(Chassis.state(st).id) - k0, Chassis.ACTION_CP, "an action earns its CP")
	eq(ms.cp(ms.id) - m0, Chassis.ACTION_CP * Chassis.SPILL_PERCENT / 100, "and an ally on the field a share")
	b.queue_free()
	await get_tree().process_frame


func page() -> void:
	var g := TestBattles.game()
	var p := ChassisPage.new(g)
	add_child(p)
	await get_tree().process_frame
	ok(p.list.item_count >= 10 and p.member == g.roster.king, "the page lists the chassis for the King (%d)" % p.list.item_count)
	var i := p._ids.find("knight")
	p.list.select(i)
	p._show(i)
	ok(p.wear("knight") and String(Chassis.state_of(g.roster.king).id) == "knight", "wearing from the page")
	ok(not p.wear("warden"), "a locked chassis cannot be worn")
	p.queue_free()
	await get_tree().process_frame
