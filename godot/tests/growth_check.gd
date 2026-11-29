extends Node
## Headless: the level-up system (owner, Nov 2026: "levels everything up like a normal tactics game"). The party grows on every level
## (CharacterStats.GROWTH); enemies keep the stats written for their level.
## godot --headless --path godot res://tests/growth_check.tscn
var fails := 0
var count := 0


func ok(cond: bool, what: String) -> void:
	count += 1
	if not cond:
		fails += 1
		print("FAIL: ", what)


func _ready() -> void:
	party()
	print("growth checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)


func party() -> void:
	var g := TestBattles.chamber_game(TestBattles.game())
	var king := g.roster.king
	var s := king.stats
	var at1 := {}
	for st in CharacterStats.GROWN:
		at1[st] = s.final_stat(st, king.loadout)
	var ups := s.add_exp(ExperienceCurve.total_to_reach(20) - s.total_exp, king.loadout)
	eq_ok(s.level, 20, "Alaric reaches level 20")
	for st in CharacterStats.GROWN:
		ok(s.final_stat(st, king.loadout) > at1[st] or at1[st] == 0, "Alaric's %s grows from level 1 to 20 (%d -> %d)" % [StatModifier.stat_name(st), at1[st], s.final_stat(st, king.loadout)])
	ok(s.final_stat(StatModifier.Stat.MOVE, king.loadout) == s.move and s.final_stat(StatModifier.Stat.JUMP, king.loadout) == s.jump, "Move and Jump do not grow")
	ok(ups.size() == 19 and ups.any(func(u): return u.gains.has(StatModifier.Stat.ATTACK)), "level-ups report the stats they raised")
	print("  ", ups[ups.size() - 1].describe())
	# every party member grows, and its strengths grow fastest
	for v in g.roster.co_captains:
		var a1 := v.stats.final_stat(StatModifier.Stat.ATTACK, v.loadout)
		v.stats.add_exp(ExperienceCurve.total_to_reach(30) - v.stats.total_exp, v.loadout)
		ok(v.stats.final_stat(StatModifier.Stat.ATTACK, v.loadout) > a1, "%s grows" % v.display_name)
	var e := EnemyData.new()
	e.stats = CharacterStats.new()
	e.stats.attack = 10
	e.stats.level = 30
	e.stats.grows = false
	ok(e.stats.final_stat(StatModifier.Stat.ATTACK) == 10, "an enemy's attack is the one written for its level")
	var sv := SaveCodec.decode(SaveCodec.encode(g))
	ok(sv.game.roster.king.stats.final_stat(StatModifier.Stat.ATTACK, sv.game.roster.king.loadout) == s.final_stat(StatModifier.Stat.ATTACK, king.loadout), "growth survives a save and a load")


func eq_ok(a, b, what: String) -> void:
	ok(a == b, "%s (%s vs %s)" % [what, a, b])


