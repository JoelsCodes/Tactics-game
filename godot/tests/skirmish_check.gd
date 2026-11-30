extends Node
## Headless: the Proving Grounds (Skirmish): compact maps, five levels each, open with the base. godot --headless --path godot res://tests/skirmish_check.tscn
var fails := 0
var count := 0


func ok(cond: bool, what: String) -> void:
	count += 1
	if not cond:
		fails += 1
		printerr("FAIL ", what)


func _ready() -> void:
	var c := CampaignState.new()
	ok(WorldData.map_state(c, "pg_1") == "locked", "closed before the base opens")
	c.unlock_area(&"base")
	ok(c.is_area_unlocked(&"proving"), "the Proving Grounds open with the base")
	c.unlock_area(&"chapter_one")
	c.unlock_area(&"chapter_two")
	c.unlock_area(&"chapter_three")
	for id in Skirmish.MAPS:
		ok(WorldData.map_state(c, id) == "cleared", "%s can be played at once" % id)
		var m := Terrain.load_map(Skirmish.MAPS[id])
		var g := TacticalGrid.from_map(m)
		var tiles := 0
		for y in g.depth:
			for x in g.width:
				if not g.is_void(Vector2i(x, y)):
					tiles += 1
		var owner_map := m.has("scenery")  # the owner's own GLB maps (the Last Benediction 11 x 11, Emberwell Village 20 x 20) set their own size
		if owner_map:
			print("%s is an owner's scenery map (%d tiles, %d x %d): its size and foes come from its own file" % [id, tiles, g.width, g.depth])
		else:
			ok(tiles >= 100 and tiles <= 220, "%s is FFT-sized (%d tiles)" % [id, tiles])
			ok(g.width <= 16, "%s: depth within the screen" % id)
		var foes: int = JSON.parse_string(FileAccess.get_file_as_string(Skirmish.MAPS[id])).spawns.enemies.size()
		for lv in range(1, 6):
			var s := WorldData.setup_for(id, lv, true)
			ok(s != null and s.enemies.size() == foes, "%s level %d builds with its %d foes" % [id, lv, foes])
			if s == null:
				continue
			ok(s.enemies.all(func(e): return e[0].stats.level == Skirmish.LEVELS[lv - 1]), "%s level %d: foes at level %d" % [id, lv, Skirmish.LEVELS[lv - 1]])
			ok(g.can_stand(s.king_cell) and s.enemies.all(func(e): return g.can_stand(e[1])), "%s: everyone starts on ground they can stand on" % id)
			var r := g.reachable(s.king_cell, 999, 1)
			ok(s.enemies.all(func(e): return TacticalMath.ORTHOGONAL.any(func(d): return r.costs.has(e[1] + d))), "%s: Alaric can walk to every foe" % id)
	print("skirmish checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)
