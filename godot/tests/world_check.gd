extends Node
## Headless: the world map. The base, chapter one and the Proving Grounds are open from the start; the framework for story steps
## (a "mission" map that opens after another) stays for the new story.
## godot --headless --path godot res://tests/world_check.tscn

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
	SaveSystem.dir = "user://test_saves_world"
	data()
	new_game()
	await screen()
	print("world checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)


func data() -> void:
	eq(WorldData.PLACES.map(func(p): return p.id), [&"base", &"chapter_one", &"chapter_two", &"chapter_three", &"proving"], "five places")
	eq(WorldData.place_of("map_1").id, &"chapter_one", "map one is in chapter one")
	for p in WorldData.PLACES:
		for m in p.maps:
			var s := WorldData.setup_for(String(m.id), 1)
			ok(s != null and FileAccess.file_exists(s.map_path) and not s.enemies.is_empty(), "%s builds a battle" % m.id)
	ok(WorldData.setup_for("nowhere", 1) == null, "an unknown map builds nothing")
	var one := WorldData.setup_for("map_1", 3)
	ok(one.map_id == "map_1" and one.level == 3 and one.replay and one.world and one.on_win == "res://scenes/world_map.tscn", "map one: flags, back to the world map")
	var c := CampaignState.new()
	eq(WorldData.map_state(c, "map_1"), "locked", "a closed place's maps are locked")
	c.unlock_area(&"chapter_one")
	eq(WorldData.map_state(c, "map_1"), "cleared", "map one is open for play once its place is")
	ok(WorldData.clear_map(c, "map_1").is_empty() and c.is_map_cleared("map_1"), "winning can mark a map cleared; it opens no place yet")
	ok(not c.is_area_unlocked(&"chapter_two"), "chapter two starts closed")
	eq(WorldData.clear_map(c, "map_4"), [&"chapter_two"], "clearing map four opens chapter two")
	ok(c.is_area_unlocked(&"chapter_two") and WorldData.clear_map(c, "map_4").is_empty(), "and only once")
	eq(WorldData.clear_map(c, "map_7"), [&"chapter_three"], "clearing map seven opens chapter three")
	var res := SaveCodec.decode(SaveCodec.encode(NewGame.make()))
	ok(res.ok and res.game.campaign.is_area_unlocked(&"chapter_one"), "the open places are saved")
	# a story map won from the world map (started as a skirmish replay) still clears it and opens what it unlocks; a Proving Grounds win does not
	var g := NewGame.make()
	BattleStage.commit_story_win(g, WorldData.setup_for("pg_1", 1), BattleController.Outcome.WON)
	ok(not g.campaign.is_map_cleared("pg_1"), "a Proving Grounds win clears nothing")
	BattleStage.commit_story_win(g, WorldData.setup_for("map_4", 1), BattleController.Outcome.LOST)
	ok(not g.campaign.is_map_cleared("map_4"), "a lost story map is not cleared")
	BattleStage.commit_story_win(g, WorldData.setup_for("map_4", 1), BattleController.Outcome.WON)
	ok(g.campaign.is_map_cleared("map_4") and g.campaign.is_area_unlocked(&"chapter_two"), "winning map four opens chapter two")


func new_game() -> void:
	var g := NewGame.make()
	eq(g.roster.king.display_name, "Alaric", "a new game is led by Alaric")
	eq(g.roster.co_captains.map(func(v): return v.display_name), ["Bram", "Lyra", "Rex"], "with Bram, Lyra and Rex")
	ok(not WorldData.start(get_tree(), g, "nowhere", 1), "an unknown map cannot be started")
	GameSession.game = null
	SaveSystem.dir = "user://test_saves_world_empty"
	var cur := GameSession.current()
	ok(cur != null and WorldData.OPEN_FROM_START.all(func(id): return cur.campaign.is_area_unlocked(id)), "the session's game has today's places open")


func screen() -> void:
	var w: WorldMapScreen = load("res://scenes/world_map.tscn").instantiate()
	w.go_on = false
	w.game = NewGame.make()
	add_child(w)
	await get_tree().process_frame
	eq(w.open_places().size(), 3, "the three places are on the chart")
	w.select(&"chapter_one")
	await get_tree().process_frame
	var buttons := w.body.get_children().filter(func(n): return n is Button and not n.is_queued_for_deletion())
	ok(buttons.size() == 4 and buttons.all(func(b): return not b.disabled), "chapter one lists maps one to four, open")
	eq(WorldData.PLACES[1].maps.map(func(m): return m.id), ["map_1", "map_2", "map_3", "map_4"], "the story's maps in order")
	eq(WorldData.PLACES[2].maps.map(func(m): return m.id), ["map_5", "map_6", "map_7"], "chapter two: the station, the express, the dining car")
	eq(WorldData.PLACES[3].maps.map(func(m): return m.id), ["map_8", "map_9", "map_10", "map_11"], "chapter three: the wharf, the cellar, the quarry, the roost")
	w.open_map("map_1")
	await get_tree().process_frame
	w.start_level("map_1", 2)
	eq(w.start_requests, [["map_1", 2]], "choosing a level starts it")
	# the painted map and the party's marker (WorldMapArt)
	var art := w.art
	ok(art.picture != null, "the painted world map is loaded")
	art.size = Vector2(1920, 1080)
	for p in WorldData.PLACES:
		var c := art.center_of(p)
		ok(Rect2(Vector2.ZERO, art.size).has_point(c) and art.pick(c) == p.id, "%s is on the screen and can be clicked (%s)" % [p.id, c])
	ok(art.center_of(WorldData.place(&"base")).x < art.size.x - WorldMapArt.PANEL, "the base is clear of the panel")
	eq(art.token_place, &"chapter_one", "the marker stands at the place picked")
	eq(art.route(&"chapter_one", &"proving"), [&"chapter_one", &"base", &"proving"] as Array[StringName], "the road to the Proving Grounds goes by the base")
	ok(art.route(&"base", &"chapter_two").is_empty(), "no road into a place not yet reached")
	w.select(&"proving")
	ok(art.traveling() and art.token_place == &"proving", "picking another place sends the marker walking")
	await get_tree().create_timer(2.0).timeout
	ok(not art.traveling() and art.token_point().distance_to(art.center_of(WorldData.place(&"proving"))) < 1.0, "and it arrives")
	w.queue_free()
