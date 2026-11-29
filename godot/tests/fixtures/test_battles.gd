class_name TestBattles
extends RefCounted
## Test fixtures only: the small fights and field layouts (tests/fixtures/maps) the battle checks were written against, and spare party
## members. Nothing in the game uses these.

const MAPS_DIR := "res://tests/fixtures/maps/"
const MAP := MAPS_DIR + "intro_ruins.json"  ## a long hall
const CHAMBER := MAPS_DIR + "ruins_chamber.json"
const ENTRANCE := Vector2i(0, 4)
const HALFWAY := Vector2i(7, 4)
const WALL_SPOT := Vector2i(10, 5)
const SQUIRES_TO: Array[Vector2i] = [Vector2i(1, 3), Vector2i(1, 5)]
const BRAM_CELL := Vector2i(10, 6)
const LYRA_CELL := Vector2i(10, 3)
## Per field: enemy level and a toughness trim (hp multiplies base HP, atk / mag are added, drop leaves enemies out).
const FIELD_LEVEL := [0, 2, 3, 4, 4, 6]
const FIELD_TUNE := {1: {"hp": 0.55, "atk": -3, "drop": 1}, 2: {"hp": 0.55, "atk": -3, "drop": 1}, 3: {"hp": 0.55, "atk": -3, "drop": 1}, 4: {"hp": 0.5, "atk": -3, "drop": 1},
	5: {"hp": 0.5, "atk": -3, "mag": -2, "drop": 1, "wave_drop": 1}}


## Alaric alone at level 1.
static func game() -> SaveGame:
	var g := NewGame.make()
	g.roster.co_captains.clear()
	return g


## `g` with Bram and Lyra beside him (once).
static func chamber_game(g: SaveGame) -> SaveGame:
	var owned: Array[CoCaptainData] = g.roster.co_captains
	for name in ["Bram", "Lyra"]:
		if not owned.any(func(v): return v.display_name == name):
			owned.append(SampleParty.bram() if name == "Bram" else SampleParty.lyra())
	return g


static func ally(name: String) -> CoCaptainData:
	return Companions.make(name, StringName(name.to_lower().replace(" ", "_")), {"hp": 60, "atk": 7, "def": 6, "mag": 4, "res": 5, "spd": 6, "will": 10, "move": 4, "jump": 2},
		"Training Blade", [["First Charm", "Quick Jab"], ["Second Charm", "Stunning Blow"]])


## `g` with each named spare member (once), one level below Alaric.
static func with_allies(g: SaveGame, names: Array) -> SaveGame:
	var owned: Array[CoCaptainData] = g.roster.co_captains
	for name in names:
		if not owned.any(func(v): return v.display_name == name):
			owned.append(Companions.join_at_level(ally(name), g))
	return g


static func squire(n: int) -> EnemyData:
	var e := EnemyData.new()
	e.display_name = "Ashen Squire"
	e.id = StringName("ashen_squire_%d" % n)
	e.basic_attack_only = true
	e.stats = CharacterStats.new()
	e.stats.display_name = e.display_name
	e.stats.level = 1
	e.stats.base_max_hp = 14
	e.stats.attack = 3
	e.stats.speed = 4
	e.exp_reward = 30
	e.loadout = EquipmentLoadout.make(WeaponItem.new(), WeaponStyle.new())
	return e


static func setup(king_cell: Vector2i, squire_cell: Vector2i) -> BattleSetup:
	var s := BattleSetup.new()
	s.map_path = MAP
	s.king_cell = king_cell
	s.enemies = [[squire(1), squire_cell]]
	s.fixed_styles = true
	s.map_id = "hallway"
	return s


static func chamber_setup(king_cell: Vector2i, squire_cells: Array[Vector2i]) -> BattleSetup:
	var s := BattleSetup.new()
	s.map_path = CHAMBER
	s.king_cell = king_cell
	s.captain_cell = BRAM_CELL
	s.fixed_cells = [BRAM_CELL, LYRA_CELL]
	s.objective = "Defeat both Ashen Squires"
	s.fixed_styles = true
	for i in squire_cells.size():
		s.enemies.append([squire(2 + i), squire_cells[i]])
	s.map_id = "chamber"
	return s


static func hallway_replay() -> BattleSetup:
	var s := setup(HALFWAY, ENTRANCE)
	s.captain_cell = Vector2i(6, 5)
	return s


static func chamber_replay() -> BattleSetup:
	var s := chamber_setup(WALL_SPOT, SQUIRES_TO)
	s.captain_cell = Vector2i(9, 5)
	return s


static func field_path(n: int) -> String:
	return MAPS_DIR + "riverford_%d.json" % n


## Field `n` (1-5): a big board whose enemies come from the map file's "spawns" (with waves).
static func field(n: int) -> BattleSetup:
	var sp: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(field_path(n)))["spawns"]
	var s := BattleSetup.new()
	s.map_path = field_path(n)
	s.king_cell = EnemyKinds.cell(sp["king"])
	s.captain_cell = EnemyKinds.cell(sp["captain"])
	var tune: Dictionary = FIELD_TUNE[n]
	var first: Array = sp["enemies"].duplicate()
	for k in int(tune.get("drop", 0)):
		var at := first.size() - 1
		while at > 0 and first[at].kind == "vesper":
			at -= 1
		if first.size() > 2:
			first.remove_at(at)
	var i := 0
	for e in first:
		i += 1
		s.enemies.append([field_enemy(String(e["kind"]), n, i), EnemyKinds.cell(e["at"])])
	for w in sp.get("waves", []):
		var wave := {"round": int(w["round"]), "enemies": [], "line": [], "banner": String(w.get("banner", ""))}
		var members: Array = w["enemies"].duplicate()
		for k in int(tune.get("wave_drop", 0)):
			if members.size() > 1:
				members.pop_back()
		for e in members:
			i += 1
			wave.enemies.append([field_enemy(String(e["kind"]), n, i), EnemyKinds.cell(e["at"])])
		s.waves.append(wave)
	return s


static func field_enemy(kind: String, n: int, i: int) -> EnemyData:
	var e := Skirmish.enemy(kind, "field_%d" % n, i, FIELD_LEVEL[n])
	var tune: Dictionary = FIELD_TUNE[n]
	e.stats.base_max_hp = maxi(20, roundi(e.stats.base_max_hp * float(tune.get("hp", 1.0))))
	e.stats.attack = maxi(2, e.stats.attack + int(tune.get("atk", 0)))
	if e.stats.magic > 0:
		e.stats.magic = maxi(1, e.stats.magic + int(tune.get("mag", 0)))
	return e
