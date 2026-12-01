extends Node
## Headless checks for the codex (Dec 2026, Codex): a battle's foes are written down (met, beaten, first place, stats, skills, role), they are
## saved, the page lists foes, places (unplayed maps hidden) and people with their bonds, and the Company Headquarters has the tab.
## godot --headless --path godot res://tests/codex_check.tscn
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
	SaveSystem.dir = "user://test_saves_codex"
	await record()
	await page()
	print("codex checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)


func _board() -> TacticalGrid:
	var rows := []
	var row := []
	row.resize(6)
	row.fill("g0")
	for y in 6:
		rows.append(" ".join(PackedStringArray(row)))
	return TacticalGrid.from_rows(rows)


var g: SaveGame


func record() -> void:
	g = TestBattles.game()
	var b := BattleController.new()
	add_child(b)
	b.setup(_board())
	b.deployment.deploy_king(g.roster.king, Vector2i(0, 0))
	var a := b.add_enemy(TestBattles.squire(3), Vector2i(3, 3))
	var c := b.add_enemy(TestBattles.squire(3), Vector2i(4, 4))
	a.hp = 0
	Codex.record(g.campaign, b.enemies, "Map 1: Story's Beginning")
	var n := a.data.display_name
	ok(g.campaign.codex_foes.has(n), "the foe is in the codex (%s)" % n)
	var e: Dictionary = g.campaign.codex_foes.get(n, {})
	eq(int(e.get("seen", 0)), 2, "two of them were met")
	eq(int(e.get("defeated", 0)), 1, "one was beaten")
	eq(String(e.get("first", "")), "Map 1: Story's Beginning", "where it was first met")
	ok(e.get("stats", {}).has("HP") and int(e.stats.HP) == c.max_hp(), "its stats are kept")
	Codex.record(g.campaign, b.enemies, "Map 2: Giltworks Alley")
	eq(String(g.campaign.codex_foes[n].first), "Map 1: Story's Beginning", "the first place stays the first")
	var lines := Codex.foe_lines(g.campaign.codex_foes[n])
	ok(lines[0] == "Met 4  ·  Beaten 2" and lines.any(func(l): return l.begins_with("Level ")), "its page: met and beaten, level and stats (%s)" % [lines])
	var res := SaveCodec.decode(SaveCodec.encode(g))
	ok(res.ok and int(res.game.campaign.codex_foes.get(n, {}).get("defeated", 0)) == 2, "the codex is saved")
	b.queue_free()
	await get_tree().process_frame


func page() -> void:
	var cx := Codex.new(g)
	add_child(cx)
	await get_tree().process_frame
	eq(cx.tab, "Foes", "it opens on the foes")
	eq(cx.list.item_count, g.campaign.codex_foes.size(), "one row per kind of foe met")
	ok(cx.detail.get_child_count() > 2, "the first foe's page is shown")
	cx.show_tab("Places")
	ok(cx.list.item_count >= WorldData.PLACES.size(), "the places and their maps are listed (%d rows)" % cx.list.item_count)
	var unplayed := 0
	for i in cx.list.item_count:
		if cx.list.get_item_text(i).strip_edges() == "???":
			unplayed += 1
	ok(unplayed > 0, "maps not played yet are hidden (%d)" % unplayed)
	cx.show_tab("People")
	eq(cx.list.item_count, 1 + g.roster.company().size(), "the king and the company")
	ok(Codex.bond_lines(g, g.roster.king)[0].begins_with("No bonds yet"), "no bonds yet: it says how to build one")
	if not g.roster.company().is_empty():
		var o: UnitData = g.roster.company()[0]
		var me := String(g.roster.king.id) if String(g.roster.king.id) != "" else g.roster.king.display_name
		var them := String(o.id) if String(o.id) != "" else o.display_name
		g.campaign.bonds[Bonds.key(me, them)] = 21
		ok(Codex.bond_lines(g, g.roster.king)[0].contains("Bond B"), "a bond shows its rank (%s)" % Codex.bond_lines(g, g.roster.king)[0])
	cx.queue_free()
	ok(BarracksScreen.SECTIONS.has("Codex") and BarracksScreen.PAGES.has("Codex"), "the Company Headquarters has a Codex tab")
	ok(FileAccess.get_file_as_string("res://scripts/stage/battle_stage.gd").contains("Codex.record(game.campaign"), "every battle writes its foes down")
