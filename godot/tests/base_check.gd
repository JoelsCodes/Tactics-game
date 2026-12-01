extends Node
## Headless: the base, Terrace Haven (the sky garden's twin that grows from one old house to a village in five upgrades). Alaric walks freely (not
## tile by tile): buildings, deep water, the open sky and cliffs block him, a click finds a path, the Keeper's House and the way down can be used
## and the townsfolk talk. Stage 5 is walked in full; every stage is checked for walled-off ground, its spots and its townsfolk.
## godot --headless --path godot res://tests/base_check.tscn
var fails := 0
var count := 0


func ok(cond: bool, what: String) -> void:
	count += 1
	if not cond:
		fails += 1
		printerr("FAIL ", what)


func eq(a, b, what: String) -> void:
	ok(a == b, "%s (got %s, want %s)" % [what, a, b])


func _ready() -> void:
	GameSession.game = TestBattles.chamber_game(TestBattles.game())
	BaseArea.preview_stage = 5
	var s: BaseArea = load("res://scenes/base_area.tscn").instantiate()
	s.go_on = false
	add_child(s)
	await get_tree().process_frame
	eq([s.board.map.w, s.board.map.d], [18, 22], "the settlement keeps the garden's size")
	eq(String(s.board.map.scenery), "terrace_haven@5", "drawn as its own scenery, not the battle garden's")
	ok(BaseArea.map_path(5) != Skirmish.MAPS["pg_8"], "the battle garden is a separate map")
	# free movement
	var start := s.pos
	ok(s.can_stand(start, s.level_at(s.cell_of(start))), "Alaric starts on open ground inside the gate")
	ok(not s.step(Vector2.ZERO, 0.1), "no direction, no move")
	var moved := s.step(Vector2(1, 0), 0.1)
	ok(moved and s.pos.x > start.x and absf(s.pos.y - start.y) < 0.001, "he moves a fraction of a tile, not a whole one (%s)" % [s.pos])
	# blocked things
	var blocked := Vector2i(-1, -1)
	var water := Vector2i(-1, -1)
	var sky := Vector2i(-1, -1)
	for y in 22:
		for x in 18:
			var tile: Dictionary = s.board.map.tiles[y][x]
			if blocked.x < 0 and String(tile.f).contains("!"):
				blocked = Vector2i(x, y)
			if water.x < 0 and tile.t == "W":
				water = Vector2i(x, y)
			if sky.x < 0 and tile.t == "v":
				sky = Vector2i(x, y)
	ok(blocked.x >= 0 and not s.tile_open(blocked), "a building's tile is blocked (%s)" % blocked)
	ok(water.x >= 0 and not s.tile_open(water), "the stream is blocked (%s)" % water)
	ok(sky.x >= 0 and not s.tile_open(sky), "the open sky is blocked (%s)" % sky)
	# the hotspots can be reached, and every townsperson stands on a tile of their own
	for id in s.spots:
		var c := s.cell_of(s.spots[id].at)
		if s.spots[id].kind == "talk":
			ok(not s.tile_open(c), "%s stands on their own tile" % id)
			ok(s.tile_open(s._beside(c)), "%s can be walked up to" % id)
		else:
			ok(s.tile_open(c), "%s stands on open ground (%s)" % [id, c])
	# every open tile can be reached from the gate (nothing is walled off)
	s.pos = BaseArea.START
	var shut: Array[Vector2i] = []
	var open := 0
	for y in 22:
		for x in 18:
			var c := Vector2i(x, y)
			if s.tile_open(c):
				open += 1
				if s.path_to(c).is_empty() and c != s.cell_of(s.pos):
					shut.append(c)
	ok(open > 180 and shut.is_empty(), "no open tile is walled off from the gate (%d of %d shut: %s)" % [shut.size(), open, shut.slice(0, 8)])
	# the way to the Guild Hall: across a bridge or along the square, up two flights
	var door := s.cell_of(s.spots["hall"].at)
	var p := s.path_to(door)
	ok(p.size() >= 5 and s.level_at(door) == 2, "the Keeper's House stands on the middle terrace, up the stairs (%d tiles)" % p.size())
	ok(s.walk_to(door), "a click at the hall's door starts a walk")
	for i in 3000:
		await get_tree().process_frame
		if s.nearest == "hall":
			break
	ok(s.nearest == "hall" or s.pos.distance_to(s.spots["hall"].at) < 3.0, "walking there brings him to the hall (%s)" % [s.pos])
	ok(is_equal_approx(s.board.pitch, -50.0) and is_equal_approx(s.board.distance, Board3D.CAMERA_DISTANCE) and is_equal_approx(s.board.cam.fov, Board3D.CAMERA_FOV), "same angle, distance and lens")
	# things to use
	s.pos = s.spots["hall"].at
	s._update_nearest()
	eq(s.nearest, "hall", "at the hall it can be used")
	s.interact("hall")
	eq(s.last_action, "barracks", "the Keeper's House opens the barracks")
	s.pos = s.spots["gate"].at
	s._update_nearest()
	eq(s.nearest, "gate", "at the gate")
	s.interact("gate")
	eq(s.last_action, "world_map", "the gate opens the world map")
	s.interact("folk_1")
	eq(s.last_action, "talk", "a townsperson talks")
	s.queue_free()
	await _stages()
	BaseArea.preview_stage = -1
	print("base checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)


## Every stage: the right objects (its own scenery key), nothing walled off, the spots on open ground, the townsfolk who have arrived.
func _stages() -> void:
	var c := CampaignState.new()
	eq(BaseArea.stage_for(c), 0, "no map won: the old house alone")
	var thresholds: Array[int] = [2, 4, 6, 8, 11]
	eq(BaseArea.STAGE_AT, thresholds, "the five upgrades come after 2, 4, 6, 8 and 11 maps")
	for n in 11:
		c.record_grade("map_%d" % (n + 1), "B")
		var want := 0
		for need in BaseArea.STAGE_AT:
			if n + 1 >= need:
				want += 1
		eq(BaseArea.stage_for(c), want, "%d maps won: stage %d" % [n + 1, want])
	c.record_grade("pg_8", "S")
	eq(BaseArea.stage_for(c), 5, "the Proving Grounds do not count")
	var folk_before := -1
	for st in 6:
		BaseArea.preview_stage = st
		var s: BaseArea = load("res://scenes/base_area.tscn").instantiate()
		s.go_on = false
		add_child(s)
		await get_tree().process_frame
		eq(s.stage, st, "stage %d is shown" % st)
		eq(String(s.board.map.scenery), "terrace_haven@%d" % st, "stage %d draws its own objects" % st)
		eq(s._folk.size(), mini(st, BaseArea.TOWNSFOLK.size()), "stage %d: the townsfolk who have arrived" % st)
		ok(s._folk.size() >= folk_before, "nobody leaves as the village grows")
		folk_before = s._folk.size()
		s.pos = BaseArea.START
		ok(s.tile_open(s.cell_of(BaseArea.START)), "stage %d: Alaric starts on open ground" % st)
		var shut: Array[Vector2i] = []
		var open := 0
		for y in 22:
			for x in 18:
				var cell := Vector2i(x, y)
				if s.tile_open(cell):
					open += 1
					if s.path_to(cell).is_empty() and cell != s.cell_of(s.pos):
						shut.append(cell)
		ok(open > 150 and shut.is_empty(), "stage %d: no open tile is walled off (%d of %d shut: %s)" % [st, shut.size(), open, shut.slice(0, 6)])
		for id in s.spots:
			var at: Vector2i = s.cell_of(s.spots[id].at)
			if s.spots[id].kind == "talk":
				ok(s.tile_open(s._beside(at)), "stage %d: %s can be walked up to" % [st, id])
			else:
				ok(s.tile_open(at) and not s.path_to(at).is_empty() or at == s.cell_of(s.pos), "stage %d: %s stands on open ground that can be reached (%s)" % [st, id, at])
		s.queue_free()
		await get_tree().process_frame
