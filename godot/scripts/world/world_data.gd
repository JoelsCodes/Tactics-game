class_name WorldData
extends RefCounted
## The world map's places and their maps (data only; WorldMapScreen draws it). A place has maps; a map has levels; a level is a battle.
##
## The old story was removed (Nov 2026): the new one is being written from scratch. A map with "skirmish": true is open for play as soon as
## its place is. A map with "mission": true is a story step: it can be started once the map named in "after" is cleared, and winning it
## clears it. UNLOCKED_BY_CLEARING says which places a cleared map opens.

const BASE := &"base"
const OPEN_FROM_START: Array[StringName] = [&"base", &"chapter_one", &"proving"]
const UNLOCKED_BY_CLEARING := {"map_4": [&"chapter_two"], "map_7": [&"chapter_three"]}  ## each chapter's last map opens the next

const LEVEL_NAMES: Array = ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]

## The places. `pos` is where the place is painted on the world map picture (0..1 of its width and height: the cliff garden, the city's
## square, the station, the wharf, the arena; WorldMapArt); `kind` sizes its pin; `links` are the routes to other places.
const PLACES := [
	{"id": &"base", "name": "The Hollow Base", "pos": Vector2(0.138, 0.575), "kind": "base", "links": [&"chapter_one", &"proving"],
		"blurb": "Walk about, and use the altar to change your party's loadout.", "maps": []},
	{"id": &"chapter_one", "name": "Chapter One", "pos": Vector2(0.304, 0.331), "kind": "keep", "links": [&"base", &"chapter_two"],
		"blurb": "The new story starts here.",
		"maps": [
			{"id": "map_1", "name": "Map 1: Story's Beginning", "skirmish": true, "blurb": "A walled yard between two rows of town houses, with a raised walk on each side.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "map_2", "name": "Map 2: Giltworks Alley", "skirmish": true, "blurb": "A narrow lane between the gilders' workshops: a raised loading walk along one wall, and a freight wagon stopped in the lane.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "map_3", "name": "Map 3: Guild Exchange Square", "skirmish": true, "blurb": "The traders' square: a fountain and market stalls below, the exchange's terrace above, a flight of steps either side of the notice desk.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "map_4", "name": "Map 4: The Broken Aqueduct", "skirmish": true, "blurb": "Three stone terraces climbing a metre at a time, cut through by a deep canal and its three bridges.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
		]},
	# the owner's Chapter Two (Nov 30 2026: gallery maps 8, 6, 7 in that order; the same scenes as Proving Grounds 11, 9, 10); clearing Map 4 opens it
	{"id": &"chapter_two", "name": "Chapter Two", "pos": Vector2(0.479, 0.175), "kind": "keep", "links": [&"chapter_one", &"chapter_three"],
		"blurb": "The story goes on here.",
		"maps": [
			{"id": "map_5", "name": "Map 5: Hollowmark Station", "skirmish": true, "blurb": "A cast-iron platform under a glass vault, the night train waiting: two stairs up from the cobbled yard, a ticket office.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "map_6", "name": "Map 6: The Night Express", "skirmish": true, "blurb": "A walnut-panelled passenger car at night: booths either side of a narrow aisle, luggage racks, crates by the door.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "map_7", "name": "Map 7: The Dining Car", "skirmish": true, "blurb": "Linen tables, a candle chandelier and a long walnut bar: a crowded dining car with room to move between the tables.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
		]},
	# the owner's Chapter Three (Nov 30 2026: gallery maps 11-14; the same scenes as Proving Grounds 14-17); clearing Map 7 opens it
	{"id": &"chapter_three", "name": "Chapter Three", "pos": Vector2(0.796, 0.212), "kind": "keep", "links": [&"chapter_two"],
		"blurb": "The story goes on here.",
		"maps": [
			{"id": "map_8", "name": "Map 8: The Rat's Wharf", "skirmish": true, "blurb": "A smugglers' warehouse on a canal: piers and a moored barge below the quay, climbable cargo stacks and a loft where the gang keeps its loot.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "map_9", "name": "Map 9: The Crooked Cellar", "skirmish": true, "blurb": "A thieves' den under the city: down the street stair, over the sewer channel's bridges, past the betting pit to the boss's gallery.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "map_10", "name": "Map 10: Blackrock Quarry", "skirmish": true, "blurb": "An outlaw camp in an abandoned quarry: a campfire on the floor, cut benches up to a timber scaffold, a crane and a lookout on the rim.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "map_11", "name": "Map 11: The Crow's Roost", "skirmish": true, "blurb": "A gang's rooftop on an old guildhall: a low tiled annex, a stair up to the main roof, a catwalk and a deck on the flanks, and the boss's water tower at the far end.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
		]},
	# Claude's draft (Nov 2026, the owner's "smaller map class"): optional skirmishes on compact maps; opens with the base (CampaignState.OPEN_WITH).
	{"id": &"proving", "name": "The Proving Grounds", "pos": Vector2(0.638, 0.294), "kind": "keep", "links": [&"base"],
		"blurb": "Small fields near the base where the Watch trains. Short, sharp fights on compact ground, at whatever strength you choose.",
		"maps": [
			{"id": "pg_1", "name": "Thistle Rise", "skirmish": true, "blurb": "A rolling moor: a knoll, a shallow stream with sand banks, thorn trees.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_2", "name": "The Sunken Span", "skirmish": true, "blurb": "Two snowy cliffs over a river canyon: a plank bridge, a narrow walkway and a ford.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_3", "name": "Cinder Shrine", "skirmish": true, "blurb": "A ruined shrine on a terraced hill: stone stairs, cinder slopes, a carved dais.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_4", "name": "The Last Benediction", "skirmish": true, "blurb": "A ruined gothic cathedral overtaken by violet crystal: a raised nave, a blocked altar and fallen stone.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_6", "name": "Sacred Canal Bridge", "skirmish": true, "blurb": "A processional stone bridge over a sunlit canal: a long narrow span with parapets, opening onto the landing before the gate.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_7", "name": "The Drowned Reliquary", "skirmish": true, "blurb": "A flooded vault under the city: a round arena on an arcaded drum ringed by jade water, three bridges and a throne under two sluice gates.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_8", "name": "The Last Terrace Garden", "skirmish": true, "blurb": "A ruined cathedral's garden terraces on a cliff above the clouds: a stream cascading between levels, a bastion and a knoll with an old tree.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_9", "name": "The Night Express", "skirmish": true, "blurb": "A walnut-panelled passenger car at night: booths either side of a narrow aisle, luggage racks, crates by the door.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_10", "name": "The Dining Car", "skirmish": true, "blurb": "Linen tables, a candle chandelier and a long walnut bar: a crowded dining car with room to move between the tables.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_11", "name": "Hollowmark Station", "skirmish": true, "blurb": "A cast-iron platform under a glass vault, the night train waiting: two stairs up from the cobbled yard, a ticket office.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_12", "name": "The Colosseum", "skirmish": true, "blurb": "A torch-lit sand arena inside a ruined colosseum: broken columns, spiked barricades and rubble break up the fighting floor.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_13", "name": "The Star-Watcher's Orrery", "skirmish": true, "blurb": "A ruined cliffside observatory under the night sky: a glass floor over a great brass gear train, stepped rings and a library platform beneath a glowing orrery.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_14", "name": "The Rat's Wharf", "skirmish": true, "blurb": "A smugglers' warehouse on a canal: piers and a moored barge below the quay, climbable cargo stacks and a loft where the gang keeps its loot.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_15", "name": "The Crooked Cellar", "skirmish": true, "blurb": "A thieves' den under the city: down the street stair, over the sewer channel's bridges, past the betting pit to the boss's gallery.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_16", "name": "Blackrock Quarry", "skirmish": true, "blurb": "An outlaw camp in an abandoned quarry: a campfire on the floor, cut benches up to a timber scaffold, a crane and a lookout on the rim.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_17", "name": "The Crow's Roost", "skirmish": true, "blurb": "A gang's rooftop on an old guildhall: a low tiled annex, a stair up to the main roof, a catwalk and a deck on the flanks, and the boss's water tower at the far end.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_18", "name": "The Drowned Chapel", "skirmish": true, "blurb": "Three ways east through a foggy bog (a boardwalk, a graveyard mound, the slow water) to a half-sunk chapel with three ways in and a bell-tower stump that overlooks them.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_19", "name": "Hangman's Fen", "skirmish": true, "blurb": "A gallows hill in a foggy fen whose terrace has only two ways up, fast boardwalks round its foot, and an old lookout platform on stilts as the far side's high ground.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_20", "name": "The Stilt Hollows", "skirmish": true, "blurb": "The bare stilts of a drowned village, now a nest: walkways high over the bog are the fast way, the bog the slow one, stairs the only ways up, and the hag keeps the highest deck.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_21", "name": "The Sunken Causeway", "skirmish": true, "blurb": "An old stone road through a foggy mire: slow shoulders beside it, a raised shrine plaza everyone must cross, two breaches, and a ruined gatehouse with a throne of skulls (steps in front, a ramp on its flank).",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_22", "name": "The Bog Sanctum", "skirmish": true, "blurb": "A boss arena in a foggy bog: a stone road from the south ridge, a slow mud ring round a raised sanctum, its altar on the high ground, two flanking hummocks and boardwalks over the black water.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_23", "name": "The Broken Stair", "skirmish": true, "blurb": "A chain of islands adrift in the sky, climbing to a summit shrine: rope bridges are the only ways between them, a north and a south way that meet at a ruined plaza.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_24", "name": "The Windward Colonnade", "skirmish": true, "blurb": "A broad sky island crowned by a ruined temple whose floor has fallen through to the sky: a stair up each side, a colonnade round its rim, and a crack only two bridges cross to the east dais.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_25", "name": "The Sky Harbor", "skirmish": true, "blurb": "A harbour on the rim of a sky island, taken by sky pirates: piers run out over the open sky, every way a narrow deck, and their ship is moored at the end, one gangplank up.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_26", "name": "The Crystal Spire", "skirmish": true, "blurb": "A round sky island whose terraces climb in a spiral to a crystal sanctum: each ring a step up, its ramps on different sides, crystals grown through every ring.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_27", "name": "The Ashen Throne", "skirmish": true, "blurb": "The final boss arena: a fortress throne hall at dusk, sealed on every side. Through a walled court and a pillared hall of tombs, up the stair doors to the throne room, where Vesper waits on the dais.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_28", "name": "The Sundered Ward", "skirmish": true, "blurb": "The final battle, another way: a marble terrace climbing high over Hollowmark at twilight, from the plaza to a summoning dais ten levels up. Stairs between cliffs are the chokepoints: the west galleries, the processional between the pools, the east terraces; then a glowing spirit ward torn open in three breaches.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
			{"id": "pg_29", "name": "The Unmade Reach", "skirmish": true, "blurb": "The final boss's own domain outside the world: torn pieces of Hollowmark hung in a violet void under a black sun, climbing twelve levels from a street to the throne. Floating stones, a broken causeway or chained isles to the summit, then a ring of cliffs round the dais.",
				"levels": ["Level 1 (foes level 3)", "Level 2 (foes level 10)", "Level 3 (foes level 20)", "Level 4 (foes level 35)", "Level 5 (foes level 55)"]},
		]},
]


static func place(id: StringName) -> Dictionary:
	for p in PLACES:
		if p.id == id:
			return p
	return {}


## The place a map is in.
static func place_of(map_id: String) -> Dictionary:
	for p in PLACES:
		for m in p.maps:
			if m.id == map_id:
				return p
	return {}


static func map(map_id: String) -> Dictionary:
	for p in PLACES:
		for m in p.maps:
			if m.id == map_id:
				return m
	return {}


## The map `map_id` was won: the map opens for replays and what it unlocks opens. Returns the places that were new.
static func clear_map(campaign: CampaignState, map_id: String) -> Array[StringName]:
	campaign.mark_cleared(map_id)
	var opened: Array[StringName] = []
	for id in UNLOCKED_BY_CLEARING.get(map_id, []):
		if campaign.unlock_area(id):
			opened.append(id)
	return opened


## "locked" (its story mission has not been done), "mission" (a story step, startable from here) or "cleared"
## (it can be replayed).
static func map_state(campaign: CampaignState, map_id: String) -> String:
	var p := place_of(map_id)
	if p.is_empty() or not campaign.is_area_unlocked(p.id):
		return "locked"
	if campaign.is_map_cleared(map_id):
		return "cleared"
	var m := map(map_id)
	if m.get("skirmish", false):
		return "cleared"  # a skirmish has no story: open for play as soon as its place is
	if m.get("mission", false) and (String(m.get("after", "")) == "" or campaign.is_map_cleared(String(m.after))):
		return "mission"
	return "locked"




## The battle for a level (1-based) of a map: as a replay (the default) or as a story step (`replay` false), which clears the map
## when it is won.
static func setup_for(map_id: String, level: int, replay := true) -> BattleSetup:
	if not Skirmish.is_skirmish(map_id):
		return null
	var s := Skirmish.setup(map_id, level)
	s.map_id = map_id
	s.level = level
	s.replay = replay
	s.world = true
	s.on_win = "res://scenes/world_map.tscn"
	return s


## Starts a level from the world map, with the real game (what it earns is kept). Returns false when the map is locked.
static func start(tree: SceneTree, game: SaveGame, map_id: String, level: int) -> bool:
	var state := map_state(game.campaign, map_id)
	if state != "cleared" and state != "mission":
		return false
	var s := setup_for(map_id, level, state == "cleared")
	if s == null:
		return false
	BattleStage.pending_game = game
	BattleStage.pending_setup = s
	SceneFade.go(tree, "res://scenes/battle.tscn")
	return true
